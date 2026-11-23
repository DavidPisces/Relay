import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var appInfoChannel: FlutterMethodChannel?
  private var galleryChannel: FlutterMethodChannel?
  private var downloadChannel: FlutterMethodChannel?
  private var pairingChannel: PairingChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Create the background URLSession before iOS delivers a background
    // download event, so this process can act as its delegate even when the
    // Flutter engine has not been created yet.
    _ = BackgroundDownloadManager.shared
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    let messenger = engineBridge.applicationRegistrar.messenger()

    let appInfo = FlutterMethodChannel(name: "relay/app_info", binaryMessenger: messenger)
    appInfo.setMethodCallHandler { call, result in
      guard call.method == "read" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let hash = Bundle.main.url(forResource: "relay-build-hash", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
      let nativeVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
      let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
      let release = Bundle.main.url(forResource: "relay-release-version", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .split(separator: "+", maxSplits: 1)
      var version = nativeVersion
      if let release, release.count == 2, release[1] == buildNumber,
         release[0].split(separator: "-", maxSplits: 1).first == Substring(nativeVersion) {
        version = String(release[0])
      }
      result([
        "buildHash": hash ?? "",
        "version": version,
        "buildNumber": buildNumber,
      ])
    }
    appInfoChannel = appInfo

    let gallery = FlutterMethodChannel(
      name: "iem/gallery",
      binaryMessenger: messenger
    )
    gallery.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handleGalleryCall(call, result: result)
    }
    galleryChannel = gallery

    let download = FlutterMethodChannel(
      name: BackgroundDownloadManager.channelName,
      binaryMessenger: messenger
    )
    download.setMethodCallHandler { call, result in
      BackgroundDownloadManager.shared.handle(call: call, result: result)
    }
    BackgroundDownloadManager.shared.attach(channel: download)
    downloadChannel = download

    pairingChannel = PairingChannel(messenger: messenger)
  }

  override func application(
    _ application: UIApplication,
    handleEventsForBackgroundURLSession identifier: String,
    completionHandler: @escaping () -> Void
  ) {
    BackgroundDownloadManager.shared.handleEventsForBackgroundURLSession(
      identifier: identifier,
      completionHandler: completionHandler
    )
  }

  private func handleGalleryCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "saveImage" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard
      let arguments = call.arguments as? [String: Any],
      let sourcePath = arguments["sourcePath"] as? String,
      let fileName = arguments["fileName"] as? String
    else {
      result(FlutterError(code: "bad_args", message: "缺少照片路径或文件名", details: nil))
      return
    }

    PhotoLibraryWriter.shared.saveImage(
      sourceURL: URL(fileURLWithPath: sourcePath),
      fileName: fileName
    ) { outcome in
      switch outcome {
      case .success(let payload):
        result(payload)
      case .failure(let error):
        let code: String
        switch error {
        case .permissionDenied:
          code = "permission_denied"
        case .missingFile:
          code = "missing_file"
        case .saveFailed:
          code = "save_failed"
        }
        result(FlutterError(code: code, message: error.message, details: nil))
      }
    }
  }
}
