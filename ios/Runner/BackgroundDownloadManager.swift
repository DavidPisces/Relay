import Flutter
import Foundation
import UIKit

/// Runs the photo downloads in an iOS background `URLSession`.
///
/// The system daemon keeps transfers alive after the app is suspended, wakes
/// the app when a download finishes, and lets this manager save the file to the
/// photo library before the app is suspended again.
///
/// Dart enqueues the batch up front (`prime`). From then on this manager owns
/// the queue: when a transfer completes it starts the next planned photo and
/// renews its background assertion, so a suspended Flutter isolate cannot stall
/// the import. Transient camera-Wi-Fi failures are retried instead of ending the
/// batch with an error, and the Live Activity keeps publishing progress.
final class BackgroundDownloadManager: NSObject {
  static let shared = BackgroundDownloadManager()

  private static let sessionIdentifier = "com.reiraku.relay.photo-sync"
  static let channelName = "iem/background_download"

  /// Stop retrying after this many attempts for one photo.
  private static let maxAttempts = 3

  /// No byte for this long and the card says the camera is not answering
  /// (DESIGN_LANGUAGE.md §7.6.1).
  private static let stallThreshold: TimeInterval = 3.5

  /// Batches that end within this window merge into one card.
  private static let batchGrace: TimeInterval = 2.5

  /// Backoff before each retry, in seconds.
  private static let retryDelays: [TimeInterval] = [1.5, 4.0]

  /// How long the app may keep running after it leaves the foreground. iOS
  /// grants roughly this much; the assertion is renewed on every callback.
  private static let backgroundTaskRenewal: TimeInterval = 18

  private final class Record {
    let taskId: String
    let url: URL
    let fileName: String
    let profile: String

    var expectedBytes: Int64 = 0
    var receivedBytes: Int64 = 0
    var localFileURL: URL?
    var transferFinished = false
    var saveStarted = false
    var finished = false
    var attempts = 0
    var retryWorkItem: DispatchWorkItem?
    var lastProgressEmit = Date.distantPast

    init(
      taskId: String,
      url: URL,
      fileName: String,
      profile: String
    ) {
      self.taskId = taskId
      self.url = url
      self.fileName = fileName
      self.profile = profile
    }
  }

  /// A photo Dart handed over but native has not started yet.
  private struct PlannedTask {
    let taskId: String
    let url: URL
    let fileName: String
    let profile: String
  }

  private final class Batch {
    /// The denominator the card shows; monotonic inside one batch.
    var total = 0
    var completed = 0
    var failed = 0
    /// Stopped by the user rather than by an error.
    var canceled = 0
    var received: Int64 = 0
    var finished = false
    var finalizeWorkItem: DispatchWorkItem?
  }

  private struct BatchSnapshot: Codable {
    var total: Int
    var completed: Int
    var failed: Int
    var updatedAt: Date
  }

  private var session: URLSession!
  private var channel: FlutterMethodChannel?
  private var records: [String: Record] = [:]
  private var taskIdsByTaskIdentifier: [Int: String] = [:]
  private var planned: [PlannedTask] = []
  private var startedIds: Set<String> = []
  /// Results for photos the manager finished before Dart asked for them.
  private var cachedResults: [String: [String: Any]] = [:]
  private var currentTaskId: String?
  /// File name of the photo the card names (the most recently started one).
  private var activityPhotoName = ""

  private var batch = Batch()
  private var maxConcurrent = 3
  private var lastPercent = 0
  private var speedSamples: [(Date, Int64)] = []
  private var measuredBytesPerSecond: Double = 0
  /// Last time a transfer made progress (a byte arrived, or one (re)started).
  /// More than `stallThreshold` without either is the "等待相机" state.
  private var lastTransferActivity = Date.distantPast
  /// Re-evaluates the card once a second while photos are in flight, so a
  /// stalled link turns into "等待相机" without waiting for a callback that
  /// will not come.
  private var activityTicker: Timer?

  private var backgroundCompletionHandler: (() -> Void)?
  private var sessionEventsFinished = false
  private var completionWatchdog: DispatchWorkItem?
  private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
  private var backgroundTaskStartedAt: Date?
  private var isInBackground = false
  private var lifecycleObservers: [NSObjectProtocol] = []

  override init() {
    super.init()

    let configuration = URLSessionConfiguration.background(
      withIdentifier: Self.sessionIdentifier
    )
    configuration.sessionSendsLaunchEvents = true
    // The user explicitly asked for these photos, so do not let the system
    // postpone the transfer until a convenient moment.
    configuration.isDiscretionary = false
    configuration.waitsForConnectivity = false
    configuration.httpMaximumConnectionsPerHost = 4
    configuration.timeoutIntervalForRequest = 25
    configuration.timeoutIntervalForResource = 900

    let queue = OperationQueue()
    queue.maxConcurrentOperationCount = 1
    queue.name = "com.reiraku.relay.background-download.delegate"

    // The session keeps a strong reference to its delegate, so `self` must be
    // fully initialised first; the properties are implicitly unwrapped because
    // every entry point below runs after this initializer returns.
    session = URLSession(
      configuration: configuration,
      delegate: self,
      delegateQueue: queue
    )

    restoreBatchSnapshot()
    observeLifecycle()
    restoreExistingTasks()
  }

  deinit {
    for observer in lifecycleObservers {
      NotificationCenter.default.removeObserver(observer)
    }
  }

  // MARK: - Flutter bridge

  func attach(channel: FlutterMethodChannel) {
    self.channel = channel
    if !records.isEmpty || !planned.isEmpty {
      updateActivity()
    }
  }

  func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "cancel":
      guard
        let arguments = call.arguments as? [String: Any],
        let taskId = arguments["taskId"] as? String
      else {
        result(
          FlutterError(code: "bad_args", message: "缺少后台下载任务参数", details: nil)
        )
        return
      }
      cancel(taskId: taskId)
      result(nil)

    case "prime":
      handlePrime(call: call, result: result)

    case "enqueue":
      handleEnqueue(call: call, result: result)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  /// Dart hands over the whole remaining queue. Keeping the list here is what
  /// lets a suspended Flutter isolate stop mattering: the manager starts the
  /// next photo itself, and `enqueue` only attaches a future to a task that may
  /// already be running or even finished.
  private func handlePrime(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let arguments = call.arguments as? [String: Any] else {
      result(
        FlutterError(code: "bad_args", message: "缺少后台下载参数", details: nil)
      )
      return
    }
    let items = arguments["items"] as? [[String: Any]] ?? []
    let declaredTotal = arguments["total"] as? Int ?? 0
    let concurrency = arguments["concurrency"] as? Int ?? 3

    let parsed = items.compactMap(Self.plannedTask(from:))
    maxConcurrent = min(max(concurrency, 1), 6)

    // Ask for photo access before anything starts: a permission prompt cannot
    // be shown once the app is suspended and the system wakes it to save.
    PhotoLibraryWriter.shared.withAddOnlyAccess { [weak self] granted in
      guard let self else { return }
      DispatchQueue.main.async {
        guard granted else {
          // Nothing may start without photo access; the awaited `enqueue` for
          // each photo reports the permission error to the queue.
          self.planned = []
          return
        }
        self.applyPlan(parsed, declaredTotal: declaredTotal)
      }
    }
    result(nil)
  }

  private func applyPlan(_ items: [PlannedTask], declaredTotal: Int) {
    // A batch with no transfers left is over, even while the dismissal grace
    // period runs: a new import must not inherit its counters.
    if batch.finished || (records.isEmpty && planned.isEmpty) {
      batch = Batch()
      speedSamples = []
      measuredBytesPerSecond = 0
      lastPercent = 0
      cachedResults.removeAll()
      startedIds.removeAll()
    }

    let incoming = Dictionary(
      items.map { ($0.taskId, $0) },
      uniquingKeysWith: { first, _ in first }
    )
    // The plan is a snapshot of "what is still queued", so anything Dart no
    // longer lists was paused, canceled or removed.
    planned = planned.filter { incoming[$0.taskId] != nil }
    var plannedIds = Set(planned.map { $0.taskId })
    for item in items {
      if startedIds.contains(item.taskId) { continue }
      if records[item.taskId] != nil { continue }
      if plannedIds.contains(item.taskId) { continue }
      planned.append(item)
      plannedIds.insert(item.taskId)
    }

    batch.total = max(batch.total, declaredTotal)
    refreshTotal()
    persistBatchState()
    pump()
  }

  private func handleEnqueue(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let arguments = call.arguments as? [String: Any],
      let taskId = arguments["taskId"] as? String,
      let urlString = arguments["url"] as? String,
      let fileName = arguments["fileName"] as? String
    else {
      result(
        FlutterError(
          code: "bad_args",
          message: "缺少后台下载任务参数",
          details: nil
        )
      )
      return
    }
    guard
      let url = URL(string: urlString),
      let scheme = url.scheme?.lowercased(),
      scheme == "http" || scheme == "https"
    else {
      result(
        FlutterError(code: "invalid_url", message: "照片地址无效，无法下载。", details: nil)
      )
      return
    }

    let profile = arguments["profile"] as? String ?? "ORG"
    let safeName = Self.safeFileName(fileName)
    let item = PlannedTask(
      taskId: taskId,
      url: url,
      fileName: safeName,
      profile: profile
    )

    // Already running (started by `pump`) or already finished (Dart asked after
    // a background wake): answer with what this manager already knows.
    if records[taskId] != nil {
      result(nil)
      return
    }
    if let cached = cachedResults.removeValue(forKey: taskId) {
      result(nil)
      DispatchQueue.main.async { [weak self] in
        self?.emitPayload(cached)
      }
      return
    }

    PhotoLibraryWriter.shared.withAddOnlyAccess { [weak self] granted in
      guard let self else { return }
      guard granted else {
        result(
          FlutterError(
            code: "permission_denied",
            message: "没有相册写入权限，请在系统设置中允许「Relay」访问照片。",
            details: nil
          )
        )
        return
      }
      DispatchQueue.main.async {
        self.planned.removeAll { $0.taskId == taskId }
        self.start(item)
        result(nil)
      }
    }
  }

  private static func plannedTask(from raw: [String: Any]) -> PlannedTask? {
    guard
      let taskId = raw["taskId"] as? String,
      let urlString = raw["url"] as? String,
      let url = URL(string: urlString),
      let scheme = url.scheme?.lowercased(),
      scheme == "http" || scheme == "https"
    else { return nil }
    let fileName = safeFileName(raw["fileName"] as? String ?? "photo.jpg")
    let profile = raw["profile"] as? String ?? "ORG"
    return PlannedTask(
      taskId: taskId,
      url: url,
      fileName: fileName,
      profile: profile
    )
  }

  private func cancel(taskId: String) {
    planned.removeAll { $0.taskId == taskId }
    startedIds.remove(taskId)
    cachedResults.removeValue(forKey: taskId)
    guard let record = records[taskId] else {
      persistBatchState()
      return
    }
    record.retryWorkItem?.cancel()
    record.retryWorkItem = nil
    if let entry = taskIdsByTaskIdentifier.first(where: { $0.value == taskId }) {
      session.getTasksWithCompletionHandler { _, _, downloads in
        if let task = downloads.first(where: { $0.taskIdentifier == entry.key }) {
          task.cancel()
        }
      }
    }
    fail(record, message: "已取消", canceled: true)
  }

  // MARK: - Queue

  private func start(_ item: PlannedTask) {
    guard records[item.taskId] == nil else { return }

    if batch.finished || (records.isEmpty && planned.isEmpty) {
      batch = Batch()
      speedSamples = []
      measuredBytesPerSecond = 0
      lastPercent = 0
    }
    batch.finalizeWorkItem?.cancel()
    batch.finalizeWorkItem = nil
    batch.finished = false

    let record = Record(
      taskId: item.taskId,
      url: item.url,
      fileName: item.fileName,
      profile: item.profile
    )
    records[item.taskId] = record
    startedIds.insert(item.taskId)
    currentTaskId = item.taskId
    // A suspended process cannot save, start the next photo or update the
    // card; the silent audio session keeps it scheduled for the whole batch.
    BackgroundAudioKeepAlive.shared.begin()
    activityPhotoName = item.fileName

    beginBackgroundTaskIfNeeded()
    resume(record)
    refreshTotal()
    persistBatchState()
    updateActivity()
  }

  private func resume(_ record: Record) {
    record.attempts += 1
    record.retryWorkItem?.cancel()
    record.retryWorkItem = nil
    record.receivedBytes = 0
    record.transferFinished = false
    lastTransferActivity = Date()
    startActivityTicker()

    let request = URLRequest(
      url: record.url,
      cachePolicy: .reloadIgnoringLocalCacheData,
      timeoutInterval: 25
    )
    let task = session.downloadTask(with: request)
    task.taskDescription = Self.encodeMetadata([
      "taskId": record.taskId,
      "fileName": record.fileName,
      "profile": record.profile,
    ])
    taskIdsByTaskIdentifier[task.taskIdentifier] = record.taskId
    task.resume()
  }

  /// Starts planned photos until the concurrency limit is reached. Called after
  /// every completion, so the queue keeps moving while Flutter is suspended.
  private func pump() {
    guard !batch.finished else { return }
    while records.count < maxConcurrent, !planned.isEmpty {
      let next = planned.removeFirst()
      guard records[next.taskId] == nil else { continue }
      if cachedResults[next.taskId] != nil { continue }
      start(next)
    }
    refreshTotal()
    if !records.isEmpty {
      beginBackgroundTaskIfNeeded()
      updateActivity()
    } else if planned.isEmpty {
      scheduleBatchFinish()
    }
    maybeFinishBackgroundEvents()
  }

  private func refreshTotal() {
    batch.total = max(
      batch.total,
      batch.completed + batch.failed + batch.canceled + records.count
        + planned.count
    )
  }

  // MARK: - Background session lifecycle

  func handleEventsForBackgroundURLSession(
    identifier: String,
    completionHandler: @escaping () -> Void
  ) {
    guard identifier == Self.sessionIdentifier else { return }
    DispatchQueue.main.async {
      self.backgroundCompletionHandler = completionHandler
      self.sessionEventsFinished = false
      // The wake is short; keep the process alive long enough to save whatever
      // the daemon just delivered and to start the next photo.
      self.beginBackgroundTaskIfNeeded(force: true)
      self.scheduleCompletionWatchdog()
      self.pump()
      self.maybeFinishBackgroundEvents()
    }
  }

  private func scheduleCompletionWatchdog() {
    completionWatchdog?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.finishBackgroundEvents()
    }
    completionWatchdog = work
    // Saving to Photos is asynchronous; give it a generous window, then let
    // the system suspend the app even if something never called back.
    DispatchQueue.main.asyncAfter(deadline: .now() + 25, execute: work)
  }

  private func maybeFinishBackgroundEvents() {
    guard
      backgroundCompletionHandler != nil,
      sessionEventsFinished,
      records.isEmpty,
      planned.isEmpty
    else { return }
    finishBackgroundEvents()
  }

  private func finishBackgroundEvents() {
    guard let handler = backgroundCompletionHandler else { return }
    backgroundCompletionHandler = nil
    completionWatchdog?.cancel()
    completionWatchdog = nil
    handler()
  }

  private func restoreExistingTasks() {
    session.getAllTasks { [weak self] tasks in
      DispatchQueue.main.async {
        guard let self else { return }
        for task in tasks {
          if let record = self.record(for: task) {
            record.expectedBytes = max(
              record.expectedBytes,
              task.countOfBytesExpectedToReceive
            )
            record.receivedBytes = max(
              record.receivedBytes,
              task.countOfBytesReceived
            )
          }
        }
        self.refreshTotal()
        if !tasks.isEmpty {
          // Adopted after a relaunch: the transfers are still running.
          BackgroundAudioKeepAlive.shared.begin()
          self.beginBackgroundTaskIfNeeded(force: true)
          self.updateActivity()
        } else if self.records.isEmpty, self.planned.isEmpty,
          self.batch.completed + self.batch.failed < self.batch.total
        {
          // The process died mid-batch and nothing was restored: the queue
          // lived in the previous process. Close the card instead of leaving it
          // claiming to be syncing.
          self.finishInterruptedBatch()
        }
        self.maybeFinishBackgroundEvents()
      }
    }
  }

  private func finishInterruptedBatch() {
    let total = batch.total
    let completed = batch.completed
    let failed = batch.failed
    batch.finished = true
    batch.total = max(total, completed + failed)
    batch.failed = max(failed, batch.total - completed)
    // Nothing is left to process, but the missing photos failed rather than
    // finished: the card should close on what was actually saved.
    lastPercent = 0
    stopActivityTicker()
    if #available(iOS 16.1, *) {
      PhotoSyncActivityManager.shared.endOrphans(
        state: activityState(final: true, interrupted: true)
      )
    }
    PhotoSyncBatchStore.clear()
    BackgroundAudioKeepAlive.shared.end()
    endBackgroundTask()
    batch = Batch()
    startedIds.removeAll()
  }

  // MARK: - Download callbacks

  private func record(for task: URLSessionTask) -> Record? {
    if let taskId = taskIdsByTaskIdentifier[task.taskIdentifier],
      let record = records[taskId]
    {
      return record
    }
    guard
      let metadata = Self.decodeMetadata(task.taskDescription),
      let taskId = metadata["taskId"]
    else { return nil }

    if let existing = records[taskId] { return existing }
    // A cancelled or finished transfer still delivers its late callbacks.
    // Rebuilding a record for it would report the same photo twice.
    if cachedResults[taskId] != nil { return nil }
    guard let url = task.originalRequest?.url else { return nil }

    let record = Record(
      taskId: taskId,
      url: url,
      fileName: Self.safeFileName(metadata["fileName"] ?? "photo.jpg"),
      profile: metadata["profile"] ?? "ORG"
    )
    records[taskId] = record
    taskIdsByTaskIdentifier[task.taskIdentifier] = taskId
    startedIds.insert(taskId)
    currentTaskId = taskId
    activityPhotoName = record.fileName
    // Adopted after a relaunch: give the link the same grace a fresh start
    // gets before the card calls it stalled.
    lastTransferActivity = Date()
    startActivityTicker()
    refreshTotal()
    return record
  }

  private func handleProgress(
    task: URLSessionDownloadTask,
    totalBytesWritten: Int64,
    totalBytesExpectedToWrite: Int64
  ) {
    guard let record = record(for: task) else { return }
    if totalBytesExpectedToWrite > 0 {
      record.expectedBytes = totalBytesExpectedToWrite
    }
    let previous = record.receivedBytes
    record.receivedBytes = max(record.receivedBytes, totalBytesWritten)
    let delta = record.receivedBytes - previous
    if delta > 0 {
      batch.received += delta
      lastTransferActivity = Date()
    }
    noteSpeedSample()
    // Every callback is a chance to stretch the background assertion; the app
    // has to stay awake long enough to start the next photo.
    beginBackgroundTaskIfNeeded()

    let now = Date()
    guard now.timeIntervalSince(record.lastProgressEmit) >= 0.2 else { return }
    record.lastProgressEmit = now
    emitProgress(record)
    updateActivity()
  }

  private func saveToPhotoLibrary(_ record: Record) {
    guard !record.saveStarted, let sourceURL = record.localFileURL else { return }
    record.saveStarted = true
    beginBackgroundTaskIfNeeded(force: true)

    PhotoLibraryWriter.shared.saveImage(
      sourceURL: sourceURL,
      fileName: record.fileName
    ) { [weak self] result in
      guard let self else { return }
      DispatchQueue.main.async {
        self.cleanup(record)
        switch result {
        case .success(let saved):
          self.finish(record, saved: saved)
        case .failure(let error):
          self.finish(record, message: error.message)
        }
      }
    }
  }

  private func handleCompletion(task: URLSessionTask, error: Error?) {
    guard let record = record(for: task) else { return }
    if let error {
      if record.transferFinished && record.saveStarted { return }
      if Self.isCancellation(error) {
        fail(record, message: "已取消", canceled: true)
        return
      }
      if Self.isTransient(error), record.attempts < Self.maxAttempts {
        scheduleRetry(record)
        return
      }
      fail(record, message: describe(error))
      return
    }
    if record.transferFinished {
      saveToPhotoLibrary(record)
    } else {
      // The delegate queue delivered a completion without a file: treat it as
      // a dropped connection and let the retry policy decide.
      if record.attempts < Self.maxAttempts {
        scheduleRetry(record)
      } else {
        fail(record, message: "下载中断，请确认相机 Wi-Fi 仍然连接。")
      }
    }
  }

  private func scheduleRetry(_ record: Record) {
    let index = min(record.attempts - 1, Self.retryDelays.count - 1)
    let delay = Self.retryDelays[max(0, index)]
    record.retryWorkItem?.cancel()
    let work = DispatchWorkItem { [weak self] in
      guard let self, let live = self.records[record.taskId], !live.finished
      else { return }
      self.beginBackgroundTaskIfNeeded()
      self.resume(live)
      self.updateActivity()
    }
    record.retryWorkItem = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    updateActivity()
  }

  private func fail(
    _ record: Record,
    message: String,
    canceled: Bool = false
  ) {
    cleanup(record)
    finish(record, message: message, canceled: canceled)
  }

  private func finish(
    _ record: Record,
    saved: [String: String]? = nil,
    message: String? = nil,
    canceled: Bool = false
  ) {
    guard !record.finished else { return }
    record.finished = true
    record.retryWorkItem?.cancel()
    record.retryWorkItem = nil
    records.removeValue(forKey: record.taskId)
    if currentTaskId == record.taskId {
      currentTaskId = nil
    }

    let payload: [String: Any]
    if let saved {
      batch.completed += 1
      var values: [String: Any] = [
        "taskId": record.taskId,
        "ok": true,
        "path": saved["uri"] ?? "",
        "displayPath": saved["displayPath"] ?? "照片/\(record.fileName)",
        "bytes": Int(record.receivedBytes),
        "fileName": record.fileName,
        "profile": record.profile,
      ]
      if values["displayPath"] as? String == "" {
        values["displayPath"] = "照片/\(record.fileName)"
      }
      payload = values
    } else {
      if canceled {
        batch.canceled += 1
      } else {
        batch.failed += 1
      }
      payload = [
        "taskId": record.taskId,
        "ok": false,
        "canceled": canceled,
        "message": message ?? "下载失败，请重试。",
      ]
    }

    // Keep the result in case Dart has not asked for this photo yet: it can
    // have been suspended while the transfer ran to completion.
    cachedResults[record.taskId] = payload
    trimCachedResults()
    emitPayload(payload)

    refreshTotal()
    persistBatchState()
    updateActivity()
    pump()
    if records.isEmpty && planned.isEmpty {
      scheduleBatchFinish()
    }
    maybeFinishBackgroundEvents()
  }

  private func cleanup(_ record: Record) {
    guard let fileURL = record.localFileURL else { return }
    let directory = fileURL.deletingLastPathComponent()
    try? FileManager.default.removeItem(at: directory)
    record.localFileURL = nil
  }

  private func scheduleBatchFinish() {
    guard !batch.finished else { return }
    batch.finalizeWorkItem?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.completeBatch()
    }
    batch.finalizeWorkItem = work
    // A short grace period lets a new batch continue the same Live Activity
    // instead of flashing a completion state between two syncs.
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.batchGrace, execute: work)
  }

  private func completeBatch() {
    guard records.isEmpty, planned.isEmpty, !batch.finished else { return }
    batch.finished = true
    stopActivityTicker()
    if #available(iOS 16.1, *) {
      PhotoSyncActivityManager.shared.end(state: activityState(final: true))
    }
    PhotoSyncBatchStore.clear()
    BackgroundAudioKeepAlive.shared.end()
    endBackgroundTask()
    batch = Batch()
    lastPercent = 0
    speedSamples = []
    measuredBytesPerSecond = 0
    startedIds.removeAll()
    cachedResults.removeAll()
    activityPhotoName = ""
  }

  // MARK: - Live Activity

  /// Mirrors `PhotoSyncActivityAttributes.Phase`, kept local so this class can
  /// stay available below iOS 16.1 (the card is not).
  private enum SyncPhase: String {
    case preparing
    case syncing
    case waiting
    case saving
    case finished
  }

  private var phase: SyncPhase {
    if records.isEmpty { return planned.isEmpty ? .finished : .preparing }
    let transferring = records.values.filter { !$0.transferFinished }
    guard !transferring.isEmpty else { return .saving }
    let quiet = Date().timeIntervalSince(lastTransferActivity) > Self.stallThreshold
    let allRetrying = transferring.allSatisfy { $0.retryWorkItem != nil }
    if quiet || allRetrying { return .waiting }
    return batch.received > 0 ? .syncing : .preparing
  }

  /// The §7.6.1 status word (≤ 4 characters). An interrupted batch counts
  /// its missing photos as failed, so it closes as "未完成".
  private func statusWord(for phase: SyncPhase) -> String {
    switch phase {
    case .preparing: return "准备中"
    case .syncing: return "同步中"
    case .waiting: return "等待相机"
    case .saving: return "保存中"
    case .finished:
      if batch.failed > 0 { return "未完成" }
      if batch.canceled > 0 || batch.completed < batch.total { return "已停止" }
      return "已完成"
    }
  }

  @available(iOS 16.1, *)
  private func activityState(
    final: Bool,
    interrupted: Bool = false
  ) -> PhotoSyncActivityAttributes.ContentState {
    let total = max(batch.total, batch.completed + batch.failed + batch.canceled)
    let processed = interrupted ? batch.completed : batch.completed + batch.failed
    var running = 0.0
    for record in records.values where record.expectedBytes > 0 && !record.transferFinished {
      running += min(1.0, Double(record.receivedBytes) / Double(record.expectedBytes))
    }

    var percent: Int
    if total <= 0 {
      percent = final ? 100 : 0
    } else if final {
      percent = Int((Double(processed) / Double(total) * 100).rounded())
    } else {
      percent = Int(((Double(processed) + running) / Double(total) * 100).rounded())
    }
    percent = percent.clamped(to: 0...100)
    // A retry restarts one photo from zero; the card must not walk backwards.
    if !final {
      percent = max(percent, min(lastPercent, 99))
      lastPercent = percent
    }

    let phase: SyncPhase = final ? .finished : self.phase
    return PhotoSyncActivityAttributes.ContentState(
      completed: batch.completed,
      total: total,
      failed: batch.failed,
      canceled: batch.canceled,
      percent: percent,
      status: statusWord(for: phase),
      bytesPerSecond: phase == .syncing ? currentSpeed : 0,
      // A finished card states the outcome; no single photo is "current".
      photoName: phase == .finished ? "" : activityPhotoName,
      phaseRaw: phase.rawValue,
      updatedAt: Date()
    )
  }

  /// Bytes per second over the last few samples of the batch's monotonic
  /// byte counter, so finishing one photo cannot make the rate dip.
  private var currentSpeed: Double {
    guard records.values.contains(where: { !$0.transferFinished }) else { return 0 }
    // No callback for a few seconds means the link stalled (or a retry is
    // waiting): report nothing rather than the rate from before the gap.
    guard let last = speedSamples.last, Date().timeIntervalSince(last.0) < 3.5
    else { return 0 }
    return measuredBytesPerSecond
  }

  private func noteSpeedSample() {
    let now = Date()
    speedSamples.append((now, batch.received))
    speedSamples.removeAll { now.timeIntervalSince($0.0) > 3.0 }
    guard let first = speedSamples.first, let last = speedSamples.last else {
      return
    }
    let span = last.0.timeIntervalSince(first.0)
    guard span >= 0.4 else { return }
    measuredBytesPerSecond = max(0, Double(last.1 - first.1) / span)
  }

  private func updateActivity(force: Bool = false) {
    guard batch.total > 0 else { return }
    guard #available(iOS 16.1, *) else { return }
    PhotoSyncActivityManager.shared.update(
      state: activityState(final: false),
      force: force
    )
  }

  private func startActivityTicker() {
    guard activityTicker == nil else { return }
    let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
      guard let self else { return }
      if self.records.isEmpty {
        self.stopActivityTicker()
        return
      }
      self.updateActivity()
    }
    RunLoop.main.add(timer, forMode: .common)
    activityTicker = timer
  }

  private func stopActivityTicker() {
    activityTicker?.invalidate()
    activityTicker = nil
  }

  // MARK: - Flutter events

  private func emitProgress(_ record: Record) {
    emit("onProgress", [
      "taskId": record.taskId,
      "received": Int(record.receivedBytes),
      "total": record.expectedBytes > 0 ? Int(record.expectedBytes) : 0,
    ])
  }

  private func emitPayload(_ payload: [String: Any]) {
    emit("onResult", payload)
  }

  private func emit(_ method: String, _ arguments: [String: Any]) {
    guard let channel else { return }
    channel.invokeMethod(method, arguments: arguments)
  }

  private func trimCachedResults() {
    let limit = 2048
    guard cachedResults.count > limit else { return }
    // Results are only useful until Dart asks for them; drop the oldest keys.
    let overflow = cachedResults.count - limit
    for key in Array(cachedResults.keys).prefix(overflow) {
      cachedResults.removeValue(forKey: key)
    }
  }

  // MARK: - Persistence

  private func persistBatchState() {
    guard batch.total > 0, !batch.finished else {
      PhotoSyncBatchStore.clear()
      return
    }
    let snapshot = BatchSnapshot(
      total: batch.total,
      completed: batch.completed,
      failed: batch.failed,
      updatedAt: Date()
    )
    guard let data = try? JSONEncoder().encode(snapshot) else { return }
    PhotoSyncBatchStore.write(data)
  }

  private func restoreBatchSnapshot() {
    guard
      let data = PhotoSyncBatchStore.read(),
      let snapshot = try? JSONDecoder().decode(BatchSnapshot.self, from: data),
      snapshot.total > 0
    else { return }

    if snapshot.completed + snapshot.failed < snapshot.total {
      batch.total = snapshot.total
      batch.completed = snapshot.completed
      batch.failed = snapshot.failed
      lastPercent = 0
    } else {
      PhotoSyncBatchStore.clear()
      if #available(iOS 16.1, *) {
        let state = PhotoSyncActivityAttributes.ContentState(
          completed: snapshot.completed,
          total: snapshot.total,
          failed: snapshot.failed,
          canceled: 0,
          percent: 100,
          status: snapshot.failed > 0 ? "未完成" : "已完成",
          bytesPerSecond: 0,
          photoName: "",
          phaseRaw: PhotoSyncActivityAttributes.Phase.finished.rawValue,
          updatedAt: Date()
        )
        PhotoSyncActivityManager.shared.endOrphans(state: state)
      }
    }
  }

  // MARK: - App lifecycle

  private func observeLifecycle() {
    let center = NotificationCenter.default
    lifecycleObservers.append(
      center.addObserver(
        forName: UIApplication.didEnterBackgroundNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        guard let self else { return }
        self.isInBackground = true
        guard !self.records.isEmpty || !self.planned.isEmpty else { return }
        // Ask for the grace period *before* the app is suspended.
        self.beginBackgroundTaskIfNeeded(force: true)
        self.updateActivity(force: true)
      }
    )
    lifecycleObservers.append(
      center.addObserver(
        forName: UIApplication.willEnterForegroundNotification,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        guard let self else { return }
        self.isInBackground = false
        guard !self.records.isEmpty || !self.planned.isEmpty else { return }
        self.pump()
        self.updateActivity()
      }
    )
  }

  private func beginBackgroundTaskIfNeeded(force: Bool = false) {
    if !force, backgroundTask != .invalid,
      let started = backgroundTaskStartedAt,
      Date().timeIntervalSince(started) < Self.backgroundTaskRenewal
    {
      return
    }
    endBackgroundTask()
    backgroundTaskStartedAt = Date()
    backgroundTask = UIApplication.shared.beginBackgroundTask(
      withName: "IEM photo sync"
    ) { [weak self] in
      guard let self else { return }
      // The app is about to be suspended: publish the last known numbers.
      self.updateActivity(force: true)
      self.endBackgroundTask()
    }
  }

  private func endBackgroundTask() {
    backgroundTaskStartedAt = nil
    guard backgroundTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(backgroundTask)
    backgroundTask = .invalid
  }

  // MARK: - Metadata

  private static func encodeMetadata(_ values: [String: String]) -> String? {
    guard
      let data = try? JSONSerialization.data(withJSONObject: values),
      let text = String(data: data, encoding: .utf8)
    else { return nil }
    return text
  }

  private static func decodeMetadata(_ raw: String?) -> [String: String]? {
    guard
      let raw,
      let data = raw.data(using: .utf8),
      let object = try? JSONSerialization.jsonObject(with: data),
      let values = object as? [String: String]
    else { return nil }
    return values
  }

  private static func safeFileName(_ raw: String) -> String {
    let name = (raw as NSString).lastPathComponent
    if name.isEmpty || name == "." || name == ".." {
      return "photo.jpg"
    }
    return String(name.prefix(120))
  }

  private static func safeDirectoryName(_ raw: String) -> String {
    let allowed = CharacterSet.alphanumerics.union(
      CharacterSet(charactersIn: "-_")
    )
    let sanitized = raw.unicodeScalars.map { scalar in
      allowed.contains(scalar) ? Character(scalar) : "_"
    }
    let name = String(sanitized)
    return name.isEmpty ? UUID().uuidString : String(name.prefix(80))
  }

  private static func isCancellation(_ error: Error) -> Bool {
    let nsError = error as NSError
    return nsError.domain == NSURLErrorDomain
      && nsError.code == NSURLErrorCancelled
  }

  /// Camera Wi-Fi drops and timeouts are worth retrying; a broken URL or a
  /// refused permission is not.
  private static func isTransient(_ error: Error) -> Bool {
    guard let urlError = error as? URLError else { return false }
    switch urlError.code {
    case .timedOut, .networkConnectionLost, .cannotConnectToHost,
      .cannotFindHost, .notConnectedToInternet, .dnsLookupFailed,
      .dataNotAllowed, .resourceUnavailable, .internationalRoamingOff:
      return true
    default:
      return false
    }
  }

  private func describe(_ error: Error) -> String {
    if Self.isCancellation(error) {
      return "下载已取消。"
    }
    if let urlError = error as? URLError {
      switch urlError.code {
      case .timedOut:
        return "下载超时，请保持相机 Wi-Fi 连接后重试。"
      case .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet:
        return "下载中断，请确认相机 Wi-Fi 仍然连接。"
      default:
        break
      }
    }
    return "下载失败：\(error.localizedDescription)"
  }
}

extension BackgroundDownloadManager: URLSessionDownloadDelegate {
  func urlSession(
    _ session: URLSession,
    downloadTask: URLSessionDownloadTask,
    didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64,
    totalBytesExpectedToWrite: Int64
  ) {
    DispatchQueue.main.async {
      self.handleProgress(
        task: downloadTask,
        totalBytesWritten: totalBytesWritten,
        totalBytesExpectedToWrite: totalBytesExpectedToWrite
      )
    }
  }

  func urlSession(
    _ session: URLSession,
    downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {
    // The system deletes `location` when this callback returns, so move it
    // synchronously here before hopping to the main queue.
    let metadata = Self.decodeMetadata(downloadTask.taskDescription)
    let rawName = metadata?["fileName"] ?? "photo.jpg"
    let fileName = Self.safeFileName(rawName)
    let rawTaskId = metadata?["taskId"] ?? "task-\(downloadTask.taskIdentifier)"
    let taskDirectory = FileManager.default.temporaryDirectory
      .appendingPathComponent("iem-background", isDirectory: true)
      .appendingPathComponent(Self.safeDirectoryName(rawTaskId), isDirectory: true)
    let fileManager = FileManager.default

    let destination: URL
    do {
      try fileManager.createDirectory(
        at: taskDirectory,
        withIntermediateDirectories: true
      )
      let candidate = taskDirectory.appendingPathComponent(fileName)
      if fileManager.fileExists(atPath: candidate.path) {
        try fileManager.removeItem(at: candidate)
      }
      try fileManager.moveItem(at: location, to: candidate)
      destination = candidate
    } catch {
      DispatchQueue.main.async {
        if let record = self.record(for: downloadTask) {
          self.fail(record, message: "无法保存下载的临时文件，请检查本机存储空间。")
        }
      }
      return
    }

    DispatchQueue.main.async {
      if let record = self.record(for: downloadTask) {
        record.localFileURL = destination
        record.transferFinished = true
        if let attributes = try? fileManager.attributesOfItem(
          atPath: destination.path
        ), let size = attributes[.size] as? NSNumber {
          record.receivedBytes = max(record.receivedBytes, size.int64Value)
        }
        self.saveToPhotoLibrary(record)
      }
    }
  }

  func urlSession(
    _ session: URLSession,
    task: URLSessionTask,
    didCompleteWithError error: Error?
  ) {
    DispatchQueue.main.async {
      self.handleCompletion(task: task, error: error)
    }
  }

  func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
    DispatchQueue.main.async {
      self.sessionEventsFinished = true
      self.maybeFinishBackgroundEvents()
    }
  }
}

private extension Comparable {
  func clamped(to range: ClosedRange<Self>) -> Self {
    min(max(self, range.lowerBound), range.upperBound)
  }
}
