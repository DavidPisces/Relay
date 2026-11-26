import Foundation

#if canImport(ActivityKit)
import ActivityKit

/// The Live Activity shown while photos are syncing from the camera.
///
/// This file is included in both the app target and the widget extension, so
/// the attributes and content state stay byte-for-byte identical.
@available(iOS 16.1, *)
struct PhotoSyncActivityAttributes: ActivityAttributes {
  /// What the card is doing, which drives the status dot, the bar tint and
  /// which footer line is shown. A string keeps the payload small and stays
  /// readable when a future version adds a phase.
  ///
  /// The full table lives in DESIGN_LANGUAGE.md §7.6.1.
  enum Phase: String, Codable, Hashable {
    /// Transfers are queued or started, but no byte has arrived yet.
    case preparing
    /// Bytes are moving from the camera.
    case syncing
    /// A transfer is running but no byte arrived for a while, or it is waiting
    /// for a retry: the camera link is the likely cause.
    case waiting
    /// Every transfer finished; the photos are being written to Photos.
    case saving
    /// The batch is over (successful or not).
    case finished
  }

  public struct ContentState: Codable, Hashable {
    /// Photos that were saved to the photo library.
    var completed: Int
    /// Photos in the current sync session.
    var total: Int
    /// Photos that failed to download or save.
    var failed: Int
    /// Photos the user stopped (pause, cancel, or a dropped connection). They
    /// are not failures, and they keep the card from claiming a clean finish.
    var canceled: Int
    /// Overall progress, 0...100.
    var percent: Int
    /// Status word from the §7.6.1 table (≤ 4 characters), e.g. "同步中".
    var status: String
    /// Aggregate throughput of the running transfers, in bytes per second.
    var bytesPerSecond: Double
    /// File name of the photo being transferred right now; empty once the
    /// batch is over. The card shows the name only, never a preview
    /// (DESIGN_LANGUAGE.md §7.6.3).
    var photoName: String
    /// Raw phase; decoded through ``phase`` so an unknown value degrades to
    /// `.syncing` instead of failing the whole state.
    var phaseRaw: String
    /// Last update time, used by the widget for subtle freshness hints.
    var updatedAt: Date

    var phase: Phase { Phase(rawValue: phaseRaw) ?? .syncing }

    /// Whether the footer should show a live speed or the batch result.
    var isRunning: Bool { phase != .finished }
  }

  /// Identifies one sync session; a new batch starts a new activity.
  var batchId: String
}
#endif
