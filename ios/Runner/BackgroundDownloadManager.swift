import Flutter
import Foundation
import UIKit

/// Runs the photo downloads in an iOS background `URLSession`.
///
/// The system daemon keeps transfers alive after the app is suspended, wakes
/// the app when a download finishes, and lets this manager save the file to the
/// photo library before the app is suspended again. Dart only enqueues work and
/// listens for progress/results, so a paused Flutter isolate cannot break a
/// transfer.
final class BackgroundDownloadManager: NSObject {
  static let shared = BackgroundDownloadManager()

  private static let sessionIdentifier = "com.reiraku.relay.photo-sync"
  static let channelName = "iem/background_download"

  private final class Record {
    let taskId: String
    let fileName: String
    let profile: String
    var expectedBytes: Int64 = 0
    var receivedBytes: Int64 = 0
    var localFileURL: URL?
    var transferFinished = false
    var saveStarted = false
    var finished = false
    var lastProgressEmit = Date.distantPast

    init(taskId: String, fileName: String, profile: String) {
      self.taskId = taskId
      self.fileName = fileName
      self.profile = profile
    }
  }

  private final class Batch {
    var total = 0
    var completed = 0
    var failed = 0
    var active = 0
    var finished = false
    var finalizeWorkItem: DispatchWorkItem?
  }

  private var session: URLSession!
  private var channel: FlutterMethodChannel?
  private var records: [String: Record] = [:]
  private var taskIdsByTaskIdentifier: [Int: String] = [:]
  private var batch = Batch()
  private var backgroundCompletionHandler: (() -> Void)?
  private var sessionEventsFinished = false
  private var completionWatchdog: DispatchWorkItem?
  private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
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
    configuration.timeoutIntervalForRequest = 30
    configuration.timeoutIntervalForResource = 600

    let queue = OperationQueue()
    queue.maxConcurrentOperationCount = 1
    queue.name = "com.reiraku.relay.background-download.delegate"
    session = URLSession(
      configuration: configuration,
      delegate: self,
      delegateQueue: queue
    )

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
    if !records.isEmpty {
      updateActivity(status: statusText, force: true)
    }
  }

  func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    if call.method == "cancel" {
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
      return
    }
    guard call.method == "enqueue" else {
      result(FlutterMethodNotImplemented)
      return
    }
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

    // Ask before the transfer starts: a permission prompt cannot be shown once
    // the app is suspended and the system wakes it to deliver a file.
    PhotoLibraryWriter.shared.withAddOnlyAccess { granted in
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
      self.start(
        taskId: taskId,
        url: url,
        fileName: safeName,
        profile: profile
      )
      result(nil)
    }
  }

  private func cancel(taskId: String) {
    guard let record = records[taskId] else { return }
    if let entry = taskIdsByTaskIdentifier.first(where: { $0.value == taskId }) {
      session.getTasksWithCompletionHandler { _, _, downloads in
        if let task = downloads.first(where: { $0.taskIdentifier == entry.key }) {
          task.cancel()
        }
      }
    }
    fail(record, message: "已取消", canceled: true)
  }

  private func start(
    taskId: String,
    url: URL,
    fileName: String,
    profile: String
  ) {
    guard records[taskId] == nil else { return }

    if batch.finished {
      batch = Batch()
    }
    batch.finalizeWorkItem?.cancel()
    batch.finalizeWorkItem = nil

    let record = Record(taskId: taskId, fileName: fileName, profile: profile)
    records[taskId] = record
    batch.total += 1
    batch.active += 1
    batch.finished = false

    let task = session.downloadTask(with: url)
    task.taskDescription = Self.encodeMetadata([
      "taskId": taskId,
      "fileName": fileName,
      "profile": profile,
    ])
    taskIdsByTaskIdentifier[task.taskIdentifier] = taskId
    task.resume()

    updateActivity(status: statusText, force: true)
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
      self.scheduleCompletionWatchdog()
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
      records.isEmpty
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
        if !tasks.isEmpty {
          self.updateActivity(status: self.statusText, force: true)
        }
        self.maybeFinishBackgroundEvents()
      }
    }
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

    let record = Record(
      taskId: taskId,
      fileName: Self.safeFileName(metadata["fileName"] ?? "photo.jpg"),
      profile: metadata["profile"] ?? "ORG"
    )
    records[taskId] = record
    taskIdsByTaskIdentifier[task.taskIdentifier] = taskId
    batch.total += 1
    batch.active += 1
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
    record.receivedBytes = max(record.receivedBytes, totalBytesWritten)

    let now = Date()
    guard now.timeIntervalSince(record.lastProgressEmit) >= 0.2 else { return }
    record.lastProgressEmit = now
    emitProgress(record)
    updateActivity(status: statusText, force: false)
  }

  private func saveToPhotoLibrary(_ record: Record) {
    guard !record.saveStarted, let sourceURL = record.localFileURL else { return }
    record.saveStarted = true
    beginBackgroundTaskIfNeeded()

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
      fail(record, message: describe(error))
      return
    }
    if record.transferFinished {
      saveToPhotoLibrary(record)
    } else {
      fail(record, message: "下载中断，请确认相机 Wi-Fi 仍然连接。")
    }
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
    records.removeValue(forKey: record.taskId)
    batch.active = max(0, batch.active - 1)

    if let saved {
      batch.completed += 1
      var payload: [String: Any] = [
        "taskId": record.taskId,
        "ok": true,
        "path": saved["uri"] ?? "",
        "displayPath": saved["displayPath"] ?? "照片/\(record.fileName)",
        "bytes": Int(record.receivedBytes),
        "fileName": record.fileName,
        "profile": record.profile,
      ]
      if payload["displayPath"] as? String == "" {
        payload["displayPath"] = "照片/\(record.fileName)"
      }
      emit("onResult", payload)
    } else {
      batch.failed += 1
      emit("onResult", [
        "taskId": record.taskId,
        "ok": false,
        "canceled": canceled,
        "message": message ?? "下载失败，请重试。",
      ])
    }

    updateActivity(status: statusText, force: true)
    if batch.active == 0 {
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
    batch.finalizeWorkItem?.cancel()
    let work = DispatchWorkItem { [weak self] in
      self?.completeBatch()
    }
    batch.finalizeWorkItem = work
    // A short grace period lets a new batch continue the same Live Activity
    // instead of flashing a completion state between two syncs.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
  }

  private func completeBatch() {
    guard batch.active == 0, !batch.finished else { return }
    batch.finished = true
    if #available(iOS 16.1, *) {
      PhotoSyncActivityManager.shared.end(state: activityState(final: true))
    }
    endBackgroundTask()
    batch = Batch()
  }

  // MARK: - Live Activity

  private var statusText: String {
    if batch.active > 0 {
      return isInBackground ? "后台同步中" : "正在同步照片"
    }
    if batch.failed > 0 {
      return "照片同步结束"
    }
    return "照片同步完成"
  }

  @available(iOS 16.1, *)
  private func activityState(final: Bool) -> PhotoSyncActivityAttributes.ContentState {
    let total = batch.total
    let processed = batch.completed + batch.failed
    var fraction = 0.0
    for record in records.values where record.expectedBytes > 0 {
      fraction += min(
        1.0,
        Double(record.receivedBytes) / Double(record.expectedBytes)
      )
    }

    let percent: Int
    if total <= 0 {
      percent = final ? 100 : 0
    } else if final {
      percent = Int(
        (Double(processed) / Double(total) * 100).rounded()
      ).clamped(to: 0...100)
    } else {
      percent = Int(
        ((Double(processed) + fraction) / Double(total) * 100).rounded()
      ).clamped(to: 0...100)
    }

    return PhotoSyncActivityAttributes.ContentState(
      completed: batch.completed,
      total: total,
      failed: batch.failed,
      percent: percent,
      status: statusText,
      updatedAt: Date()
    )
  }

  private func updateActivity(status: String, force: Bool) {
    guard batch.total > 0 else { return }
    guard #available(iOS 16.1, *) else { return }
    PhotoSyncActivityManager.shared.update(
      state: activityState(final: false),
      force: force
    )
  }

  // MARK: - Flutter events

  private func emitProgress(_ record: Record) {
    emit("onProgress", [
      "taskId": record.taskId,
      "received": Int(record.receivedBytes),
      "total": record.expectedBytes > 0 ? Int(record.expectedBytes) : 0,
    ])
  }

  private func emit(_ method: String, _ arguments: [String: Any]) {
    guard let channel else { return }
    channel.invokeMethod(method, arguments: arguments)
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
        guard !self.records.isEmpty else { return }
        self.updateActivity(status: self.statusText, force: true)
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
        guard !self.records.isEmpty else { return }
        self.updateActivity(status: self.statusText, force: true)
      }
    )
  }

  private func beginBackgroundTaskIfNeeded() {
    guard backgroundTask == .invalid else { return }
    backgroundTask = UIApplication.shared.beginBackgroundTask(
      withName: "IEM photo sync"
    ) { [weak self] in
      self?.endBackgroundTask()
    }
  }

  private func endBackgroundTask() {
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

  private func describe(_ error: Error) -> String {
    if (error as NSError).code == NSURLErrorCancelled {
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
