import Foundation

#if canImport(ActivityKit)
import ActivityKit

/// The Live Activity shown while photos are syncing from the camera.
///
/// This file is included in both the app target and the widget extension, so
/// the attributes and content state stay byte-for-byte identical.
@available(iOS 16.1, *)
struct PhotoSyncActivityAttributes: ActivityAttributes {
  public struct ContentState: Codable, Hashable {
    /// Photos that were saved to the photo library.
    var completed: Int
    /// Photos in the current sync session.
    var total: Int
    /// Photos that failed to download or save.
    var failed: Int
    /// Overall progress, 0...100.
    var percent: Int
    /// Short status line, e.g. "正在同步照片" or "照片同步完成".
    var status: String
    /// Last update time, used by the widget for subtle freshness hints.
    var updatedAt: Date
  }

  /// Identifies one sync session; a new batch starts a new activity.
  var batchId: String
}
#endif
