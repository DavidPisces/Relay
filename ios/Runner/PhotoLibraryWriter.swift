import Foundation
import Photos

enum PhotoLibraryWriteError: Error {
  case permissionDenied
  case missingFile
  case saveFailed(String?)

  var message: String {
    switch self {
    case .permissionDenied:
      return "没有相册写入权限，请在系统设置中允许「Relay」访问照片。"
    case .missingFile:
      return "照片文件已丢失，请重试。"
    case .saveFailed(let detail):
      if let detail, !detail.isEmpty { return detail }
      return "保存到系统相册失败，请重试。"
    }
  }
}

/// Adds files to the user's photo library. Shared by the Flutter gallery
/// channel and the background URLSession, so both paths ask for the same
/// add-only authorization and produce the same result shape.
final class PhotoLibraryWriter {
  static let shared = PhotoLibraryWriter()

  private var pendingAccessCompletions: [(Bool) -> Void] = []
  private var requestingAccess = false

  private init() {}

  func saveImage(
    sourceURL: URL,
    fileName: String,
    completion: @escaping (Result<[String: String], PhotoLibraryWriteError>) -> Void
  ) {
    guard FileManager.default.fileExists(atPath: sourceURL.path) else {
      completion(.failure(.missingFile))
      return
    }

    withAddOnlyAccess { granted in
      guard granted else {
        completion(.failure(.permissionDenied))
        return
      }

      var localIdentifier: String?
      PHPhotoLibrary.shared().performChanges {
        let request = PHAssetCreationRequest.forAsset()
        let options = PHAssetResourceCreationOptions()
        options.originalFilename = fileName
        request.addResource(with: .photo, fileURL: sourceURL, options: options)
        localIdentifier = request.placeholderForCreatedAsset?.localIdentifier
      } completionHandler: { success, error in
        DispatchQueue.main.async {
          if success {
            completion(
              .success([
                "uri": localIdentifier.map { "ph://\($0)" } ?? "",
                "displayPath": "照片/\(fileName)",
              ])
            )
          } else {
            completion(.failure(.saveFailed(error?.localizedDescription)))
          }
        }
      }
    }
  }

  func withAddOnlyAccess(_ completion: @escaping (Bool) -> Void) {
    let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
    switch status {
    case .authorized, .limited:
      completion(true)
    case .denied, .restricted:
      completion(false)
    case .notDetermined:
      // Parallel gallery saves and background tasks share one system prompt;
      // every waiter continues with the same answer.
      pendingAccessCompletions.append(completion)
      guard !requestingAccess else { return }
      requestingAccess = true
      PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] newStatus in
        DispatchQueue.main.async {
          guard let self else { return }
          self.requestingAccess = false
          let granted = newStatus == .authorized || newStatus == .limited
          let completions = self.pendingAccessCompletions
          self.pendingAccessCompletions.removeAll()
          for completion in completions {
            completion(granted)
          }
        }
      }
    @unknown default:
      completion(false)
    }
  }
}
