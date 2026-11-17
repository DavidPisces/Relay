import Flutter
import Security
import UIKit

#if canImport(CoreNFC)
import CoreNFC
#endif

/// iOS side of camera pairing.
///
/// iOS cannot join a Wi-Fi network from inside the app without the Hotspot
/// Configuration entitlement, so `joinWifi` reports `UNSUPPORTED` and the UI
/// guides the user to Settings. NFC NDEF reading is compiled in but the NFC
/// Tag Reading entitlement is intentionally not requested by default (the
/// default provisioning profile does not include it, which makes device
/// signing fail). When the capability is absent, the CoreNFC session reports
/// an error and the UI falls back to manual pairing. Credentials are stored in
/// the Keychain, never in the Dart settings file.
final class PairingChannel: NSObject {
  static let pairingChannelName = "iem/pairing"
  static let nfcChannelName = "iem/nfc"

  private let keychainService = "com.reiraku.relay.pairing"
  /// Set to `true` in Info.plist only after the NFC Tag Reading capability is
  /// enabled for this build. Defaults to false so the UI does not offer a
  /// button that cannot start a CoreNFC session.
  private var nfcEnabledInBuild: Bool {
    (Bundle.main.object(forInfoDictionaryKey: "IEMNFCPairingEnabled") as? Bool)
      ?? false
  }
  private var pairingChannel: FlutterMethodChannel?
  private var nfcChannel: FlutterMethodChannel?
  private var pendingNfcResult: FlutterResult?

  #if canImport(CoreNFC)
    private var nfcSession: NFCNDEFReaderSession?
  #endif

  init(messenger: FlutterBinaryMessenger) {
    super.init()

    let pairing = FlutterMethodChannel(
      name: Self.pairingChannelName,
      binaryMessenger: messenger
    )
    pairing.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handlePairing(call, result: result)
    }
    pairingChannel = pairing

    let nfc = FlutterMethodChannel(
      name: Self.nfcChannelName,
      binaryMessenger: messenger
    )
    nfc.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.handleNfc(call, result: result)
    }
    nfcChannel = nfc
  }

  private func handlePairing(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "capabilities":
      result([
        "wifiJoin": false,
        "secureStorage": true,
        // No public URL opens the Wi-Fi list; see openSystemSettings().
        "wifiSettings": false,
      ])
    case "currentWifi":
      result([
        "linkUp": false,
        "wifiEnabled": true,
        "vpnActive": false,
      ])
    case "joinWifi":
      result([
        "ok": false,
        "errorCode": "UNSUPPORTED",
        "message": "iOS 需要在系统设置中手动连接相机 Wi-Fi。",
      ])
    case "disconnectWifi":
      result(nil)
    case "openWifiSettings":
      openSystemSettings()
      result(nil)
    case "openSettingsHome":
      openSettingsHome(result: result)
    case "saveSecret":
      guard
        let arguments = call.arguments as? [String: Any],
        let ssid = arguments["ssid"] as? String,
        let password = arguments["password"] as? String,
        !ssid.isEmpty
      else {
        result(false)
        return
      }
      result(saveSecret(ssid: ssid, password: password))
    case "loadSecret":
      guard
        let arguments = call.arguments as? [String: Any],
        let ssid = arguments["ssid"] as? String,
        !ssid.isEmpty
      else {
        result(nil)
        return
      }
      result(loadSecret(ssid: ssid))
    case "deleteSecret":
      guard
        let arguments = call.arguments as? [String: Any],
        let ssid = arguments["ssid"] as? String,
        !ssid.isEmpty
      else {
        result(false)
        return
      }
      result(deleteSecret(ssid: ssid))
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleNfc(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isSupported":
      #if canImport(CoreNFC)
        result(nfcEnabledInBuild && NFCNDEFReaderSession.readingAvailable)
      #else
        result(false)
      #endif
    case "readTag":
      startNfcReading(result: result)
    case "cancel":
      let pending = pendingNfcResult
      pendingNfcResult = nil
      stopNfcReading()
      pending?(["ok": false, "cancelled": true])
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startNfcReading(result: @escaping FlutterResult) {
    #if canImport(CoreNFC)
      guard nfcEnabledInBuild && NFCNDEFReaderSession.readingAvailable else {
        result([
          "ok": false,
          "errorCode": "NFC_UNSUPPORTED",
          "message":
            "这台设备不支持 NFC 配对，或当前构建未启用 NFC 能力。请手动输入相机 Wi-Fi。",
        ])
        return
      }
      if pendingNfcResult != nil {
        result([
          "ok": false,
          "errorCode": "NFC_BUSY",
          "message": "正在读取 NFC 标签，请稍候。",
        ])
        return
      }
      pendingNfcResult = result
      let session = NFCNDEFReaderSession(
        delegate: self,
        queue: nil,
        invalidateAfterFirstRead: true
      )
      session.alertMessage = "请将手机靠近相机的 NFC 标记"
      nfcSession = session
      session.begin()
    #else
      result([
        "ok": false,
        "errorCode": "NFC_UNSUPPORTED",
        "message": "当前平台不支持 NFC 配对，请手动输入相机 Wi-Fi。",
      ])
    #endif
  }

  private func stopNfcReading() {
    #if canImport(CoreNFC)
      nfcSession?.invalidate()
      nfcSession = nil
    #endif
  }

  /// Opens this app's page in Settings (Settings › App › Relay), where the
  /// Local Network permission lives.
  ///
  /// iOS has no public URL for the Wi-Fi list. The private `App-Prefs:` /
  /// `prefs:` schemes are undocumented, risk App Review, and on current iOS
  /// fall through to the「App」list instead of Wi-Fi, so they are not used.
  /// `capabilities` reports `wifiSettings: false` and the Flutter side shows
  /// the user how to reach Wi-Fi themselves instead.
  private func openSystemSettings() {
    guard let url = URL(string: UIApplication.openSettingsURLString) else {
      return
    }
    UIApplication.shared.open(url, options: [:], completionHandler: nil)
  }

  /// Opens the Settings app at its main screen, from where「无线局域网」is
  /// one tap away.
  ///
  /// iOS has no public URL for this: `UIApplication.openSettingsURLString`
  /// always lands on this app's page under「App」. The bare `App-prefs:`
  /// scheme (no path) opens Settings' root instead. It is undocumented, so
  /// when iOS refuses it this reports `false` and does NOT fall back to the
  /// app page; the Flutter side then tells the user to open Settings.
  private func openSettingsHome(result: @escaping FlutterResult) {
    guard let url = URL(string: "App-prefs:") else {
      result(false)
      return
    }
    UIApplication.shared.open(url, options: [:]) { opened in
      DispatchQueue.main.async { result(opened) }
    }
  }

  // MARK: - Keychain

  private func keychainQuery(ssid: String) -> [String: Any] {
    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keychainService,
      kSecAttrAccount as String: ssid,
    ]
  }

  private func saveSecret(ssid: String, password: String) -> Bool {
    guard let data = password.data(using: .utf8) else { return false }
    let query = keychainQuery(ssid: ssid)
    SecItemDelete(query as CFDictionary)
    var attributes = query
    attributes[kSecValueData as String] = data
    attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    return SecItemAdd(attributes as CFDictionary, nil) == errSecSuccess
  }

  private func loadSecret(ssid: String) -> String? {
    var query = keychainQuery(ssid: ssid)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
      let data = item as? Data
    else {
      return nil
    }
    return String(data: data, encoding: .utf8)
  }

  private func deleteSecret(ssid: String) -> Bool {
    let status = SecItemDelete(keychainQuery(ssid: ssid) as CFDictionary)
    return status == errSecSuccess || status == errSecItemNotFound
  }
}

#if canImport(CoreNFC)
  extension PairingChannel: NFCNDEFReaderSessionDelegate {
    func readerSession(
      _ session: NFCNDEFReaderSession,
      didDetectNDEFs messages: [NFCNDEFMessage]
    ) {
      let records = messages.flatMap { $0.records }
      let text = records
        .compactMap(decode(record:))
        .filter { !$0.isEmpty }
        .joined(separator: "\n")
      let pmmHex = records
        .first { mimeType(record: $0) == "application/x-sony-pmm" }
        .map { hexString($0.payload) }
      guard !text.isEmpty || pmmHex != nil else {
        finishNfc([
          "ok": false,
          "errorCode": "NFC_NO_NDEF",
          "message": "这个 NFC 标签里没有可读的相机 Wi-Fi 信息，请手动配对。",
        ])
        return
      }
      var payload: [String: Any] = [
        "ok": true,
        "text": text,
        "mimeTypes": records.compactMap(mimeType(record:)),
      ]
      if let pmmHex = pmmHex {
        payload["pmmHex"] = pmmHex
      }
      finishNfc(payload)
    }

    func readerSession(
      _ session: NFCNDEFReaderSession,
      didInvalidateWithError error: Error
    ) {
      let nsError = error as NSError
      #if canImport(CoreNFC)
        if nsError.code == NFCReaderError.readerSessionInvalidationErrorUserCanceled.rawValue {
          finishNfc(["ok": false, "cancelled": true])
          return
        }
        if nsError.code
          == NFCReaderError.readerSessionInvalidationErrorSessionTerminatedUnexpectedly.rawValue
        {
          finishNfc([
            "ok": false,
            "errorCode": "NFC_ENTITLEMENT",
            "message":
              "NFC 读取会话无法启动。当前签名可能没有开启 NFC Tag Reading capability，请手动输入相机 Wi-Fi，或在 Xcode 中开启该 capability 后重新构建。",
          ])
          return
        }
        if nsError.code == NFCReaderError.readerSessionInvalidationErrorSessionTimeout.rawValue {
          finishNfc([
            "ok": false,
            "errorCode": "NFC_TIMEOUT",
            "message": "NFC 读取超时，请把手机贴近相机 NFC 标记后重试。",
          ])
          return
        }
      #endif
      finishNfc([
        "ok": false,
        "errorCode": "NFC_FAILED",
        "message": error.localizedDescription,
      ])
    }

    private func finishNfc(_ payload: [String: Any]) {
      guard let result = pendingNfcResult else { return }
      pendingNfcResult = nil
      nfcSession = nil
      DispatchQueue.main.async {
        result(payload)
      }
    }

    private func mimeType(record: NFCNDEFPayload) -> String? {
      switch record.typeNameFormat {
      case .media:
        return String(data: record.type, encoding: .utf8)
      case .nfcExternal:
        return String(data: record.type, encoding: .utf8)
      default:
        return nil
      }
    }

    private func hexString(_ data: Data) -> String {
      data.map { String(format: "%02x", $0) }.joined()
    }

    private func decode(record: NFCNDEFPayload) -> String? {
      switch record.typeNameFormat {
      case .nfcWellKnown:
        if record.type == Data([0x54]) {
          return decodeText(record.payload)
        }
        if record.type == Data([0x55]) {
          return decodeUri(record.payload)
        }
        return decodeBestEffort(record.payload)
      case .absoluteURI, .media, .nfcExternal, .unknown:
        return decodeBestEffort(record.payload)
      default:
        return decodeBestEffort(record.payload)
      }
    }

    private func decodeText(_ payload: Data) -> String? {
      guard let status = payload.first else { return nil }
      let languageLength = Int(status & 0x3F)
      guard payload.count > 1 + languageLength else { return nil }
      let body = payload.subdata(in: (1 + languageLength)..<payload.count)
      let encoding: String.Encoding = (status & 0x80) != 0 ? .utf8 : .utf16
      return String(data: body, encoding: encoding)
    }

    private func decodeUri(_ payload: Data) -> String? {
      guard let prefixByte = payload.first else { return nil }
      let prefixes = [
        "", "http://www.", "https://www.", "http://", "https://", "tel:",
        "mailto:", "ftp://anonymous:anonymous@", "ftp://ftp.", "ftps://",
        "sftp://", "smb://", "nfs://", "ftp://", "dav://", "news:",
        "telnet://", "imap:", "rtsp://", "urn:", "pop:", "sip:", "sips:",
        "tftp:", "btspp://", "btl2cap://", "btgoep://", "tcpobex://",
        "irdaobex://", "file://", "urn:epc:id:", "urn:epc:tag:",
        "urn:epc:pat:", "urn:epc:raw:", "urn:epc:", "urn:nfc:",
      ]
      let index = Int(prefixByte)
      let prefix = index < prefixes.count ? prefixes[index] : ""
      let body = payload.dropFirst()
      return prefix + (String(data: Data(body), encoding: .utf8) ?? "")
    }

    private func decodeBestEffort(_ payload: Data) -> String? {
      let encodings: [String.Encoding] = [
        .utf8, .isoLatin1, .utf16LittleEndian, .utf16BigEndian,
      ]
      return encodings
        .compactMap { String(data: payload, encoding: $0) }
        .max { printableScore($0) < printableScore($1) }
    }

    private func printableScore(_ value: String) -> Int {
      var score = 0
      for scalar in value.unicodeScalars {
        if scalar == "\n" || scalar == "\r" || scalar == "\t" {
          score += 1
        } else if scalar.value >= 0x20 && scalar.value <= 0x7E {
          score += 2
        }
      }
      return score
    }
  }
#endif
