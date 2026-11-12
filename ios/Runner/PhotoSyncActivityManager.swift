import Foundation
import ActivityKit

/// Owns the single Live Activity that mirrors the camera photo sync.
///
/// The activity is started while the app is in the foreground (ActivityKit
/// requires that) and remains on the Lock Screen and in the Dynamic Island
/// after the user leaves the app, where it continues to show the latest
/// progress that the background URLSession reports.
@available(iOS 16.1, *)
final class PhotoSyncActivityManager {
  static let shared = PhotoSyncActivityManager()

  private var activity: Activity<PhotoSyncActivityAttributes>?
  private var lastUpdate = Date.distantPast

  private init() {}

  func update(
    state: PhotoSyncActivityAttributes.ContentState,
    force: Bool
  ) {
    let now = Date()
    if !force, now.timeIntervalSince(lastUpdate) < 1.0 { return }
    lastUpdate = now

    // After a relaunch the activity from the previous process may still be on
    // screen; adopt it instead of stacking a second one.
    if activity == nil {
      activity = Activity<PhotoSyncActivityAttributes>.activities.first
    }
    if let activity {
      Task {
        await activity.update(using: state)
      }
      return
    }

    guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
    do {
      activity = try Activity.request(
        attributes: PhotoSyncActivityAttributes(batchId: UUID().uuidString),
        contentState: state,
        pushType: nil
      )
    } catch {
      // The user may have disabled Live Activities, or the app may already be
      // in the background. Progress still reaches the Flutter download page.
      activity = nil
    }
  }

  func end(state: PhotoSyncActivityAttributes.ContentState) {
    guard let activity else { return }
    self.activity = nil
    Task {
      await activity.end(
        using: state,
        dismissalPolicy: .after(Date().addingTimeInterval(10))
      )
    }
  }
}
