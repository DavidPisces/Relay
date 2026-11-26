import Foundation

/// Persists the running batch's counters, so a Live Activity adopted after
/// the process was relaunched keeps the right denominator.
///
/// Only the app reads this file: the Live Activity shows the photo's file name
/// from its content state and needs no shared container, so neither target
/// carries an App Group entitlement (re-signing tools often strip it).
enum PhotoSyncBatchStore {
  private static let fileName = "photo-sync-batch.json"

  private static var fileURL: URL? {
    guard
      let support = FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
      ).first
    else { return nil }
    try? FileManager.default.createDirectory(
      at: support,
      withIntermediateDirectories: true
    )
    return support.appendingPathComponent(fileName)
  }

  static func write(_ data: Data) {
    guard let url = fileURL else { return }
    try? data.write(to: url, options: .atomic)
  }

  static func read() -> Data? {
    guard let url = fileURL else { return nil }
    return try? Data(contentsOf: url)
  }

  static func clear() {
    guard let url = fileURL else { return }
    try? FileManager.default.removeItem(at: url)
  }
}
