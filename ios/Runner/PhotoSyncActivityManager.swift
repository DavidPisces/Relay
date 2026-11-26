import ActivityKit
import Foundation

/// Owns the single Live Activity that mirrors the camera photo sync.
///
/// The activity is started while the app is in the foreground (ActivityKit
/// requires that) and remains on the Lock Screen and in the Dynamic Island
/// after the user leaves the app, where it continues to show the latest
/// progress that the background URLSession reports.
@available(iOS 16.1, *)
final class PhotoSyncActivityManager {
  static let shared = PhotoSyncActivityManager()

  /// Coalesces progress updates; a Live Activity is not a debug console and
  /// the system budgets its refreshes (DESIGN_LANGUAGE.md §7.6.5).
  private static let minimumInterval: TimeInterval = 1.0

  /// Identical content is not re-sent, but the stale date still has to move
  /// forward while the batch is alive.
  private static let keepAliveInterval: TimeInterval = 60

  private var activity: Activity<PhotoSyncActivityAttributes>?
  private var lastUpdate = Date.distantPast
  private var lastSent: PhotoSyncActivityAttributes.ContentState?
  /// The newest state the throttle held back; sent on the trailing edge so
  /// the card never stalls on an older number.
  private var pending: PhotoSyncActivityAttributes.ContentState?
  private var trailingWork: DispatchWorkItem?

  private init() {}

  /// How long the system should treat the card as current. A card whose app
  /// went silent has to say so instead of showing a frozen rate forever.
  private static func staleDate(running: Bool) -> Date {
    Date().addingTimeInterval(running ? 120 : 20)
  }

  /// Publishes `state`. `force` bypasses the throttle and is reserved for the
  /// card appearing and for a phase change; everything else coalesces to at
  /// most one update per second with a trailing send.
  func update(
    state: PhotoSyncActivityAttributes.ContentState,
    force: Bool
  ) {
    let now = Date()
    let phaseChanged = lastSent.map { $0.phaseRaw != state.phaseRaw } ?? true
    let elapsed = now.timeIntervalSince(lastUpdate)
    if !force, !phaseChanged, elapsed < Self.minimumInterval {
      pending = state
      scheduleTrailing(after: Self.minimumInterval - elapsed)
      return
    }
    send(state, now: now)
  }

  private func scheduleTrailing(after delay: TimeInterval) {
    guard trailingWork == nil else { return }
    let work = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.trailingWork = nil
      guard let state = self.pending else { return }
      self.send(state, now: Date())
    }
    trailingWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + max(delay, 0.05), execute: work)
  }

  private func send(_ state: PhotoSyncActivityAttributes.ContentState, now: Date) {
    pending = nil
    trailingWork?.cancel()
    trailingWork = nil

    if activity == nil {
      // After a relaunch the activity from the previous process may still be
      // running; adopt it instead of stacking a second one. Ended cards (the
      // summary of an earlier batch) are not adopted: an update cannot revive
      // them.
      activity = Activity<PhotoSyncActivityAttributes>.activities.first {
        $0.activityState == .active
      }
    }
    if let activity {
      // `updatedAt` always differs, so compare the visible content only.
      if let lastSent, Self.sameContent(lastSent, state),
        now.timeIntervalSince(lastUpdate) < Self.keepAliveInterval
      {
        return
      }
      lastUpdate = now
      lastSent = state
      let stale = Self.staleDate(running: state.isRunning)
      if #available(iOS 16.2, *) {
        let content = ActivityContent(state: state, staleDate: stale)
        Task { await activity.update(content) }
      } else {
        Task { await activity.update(using: state) }
      }
      return
    }

    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    // The previous batch's summary stays on the Lock Screen until a new batch
    // starts; then it gives way, so only one Relay card is ever shown.
    dismissEndedCards()
    let attributes = PhotoSyncActivityAttributes(batchId: UUID().uuidString)
    do {
      if #available(iOS 16.2, *) {
        let content = ActivityContent(
          state: state,
          staleDate: Self.staleDate(running: state.isRunning)
        )
        activity = try Activity.request(
          attributes: attributes,
          content: content,
          pushType: nil
        )
      } else {
        activity = try Activity.request(
          attributes: attributes,
          contentState: state,
          pushType: nil
        )
      }
      lastUpdate = now
      lastSent = state
    } catch {
      // The user may have disabled Live Activities, or the app may already be
      // in the background. Progress still reaches the Flutter download page.
      activity = nil
    }
  }

  private static func sameContent(
    _ a: PhotoSyncActivityAttributes.ContentState,
    _ b: PhotoSyncActivityAttributes.ContentState
  ) -> Bool {
    var a = a
    a.updatedAt = b.updatedAt
    return a == b
  }

  private func resetThrottle() {
    trailingWork?.cancel()
    trailingWork = nil
    pending = nil
    lastSent = nil
    lastUpdate = .distantPast
  }

  /// Ends the card with the batch's final numbers and keeps it (§7.6.5): the
  /// summary leaves the Dynamic Island but stays on the Lock Screen until the
  /// user clears it, the next batch starts, or the system retires it (iOS
  /// keeps an ended card for up to four hours).
  func end(state: PhotoSyncActivityAttributes.ContentState) {
    resetThrottle()
    // A relaunched process may never have adopted the card it now closes.
    guard
      let activity = activity
        ?? Activity<PhotoSyncActivityAttributes>.activities.first(where: {
          $0.activityState == .active
        })
    else { return }
    self.activity = nil
    Task {
      if #available(iOS 16.2, *) {
        let content = ActivityContent(state: state, staleDate: nil)
        await activity.end(content, dismissalPolicy: .default)
      } else {
        await activity.end(using: state, dismissalPolicy: .default)
      }
    }
  }

  /// Removes summaries of earlier batches. Only called when a new card is
  /// about to appear.
  private func dismissEndedCards() {
    for ended in Activity<PhotoSyncActivityAttributes>.activities
    where ended.activityState != .active {
      Task {
        if #available(iOS 16.2, *) {
          await ended.end(nil, dismissalPolicy: .immediate)
        } else {
          await ended.end(using: nil, dismissalPolicy: .immediate)
        }
      }
    }
  }

  /// Called when the app learns that no work is left, including on launch after
  /// the process was killed mid-batch. A card that is still running would
  /// claim a sync that no longer exists, so it ends now — with the real final
  /// numbers, and kept on the Lock Screen like any other summary (§7.6.5).
  /// Summaries that already ended are left alone.
  func endOrphans(state: PhotoSyncActivityAttributes.ContentState) {
    activity = nil
    resetThrottle()
    for orphan in Activity<PhotoSyncActivityAttributes>.activities
    where orphan.activityState == .active {
      Task {
        if #available(iOS 16.2, *) {
          let content = ActivityContent(state: state, staleDate: nil)
          await orphan.end(content, dismissalPolicy: .default)
        } else {
          await orphan.end(using: state, dismissalPolicy: .default)
        }
      }
    }
  }
}
