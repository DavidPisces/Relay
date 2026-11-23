import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/dlna/client.dart';
import 'package:iem_app/core/dlna/dd.dart';
import 'package:iem_app/core/pairing/pairing_models.dart';
import 'package:iem_app/core/pairing/pairing_parser.dart';
import 'package:iem_app/core/storage/settings_store_base.dart';
import 'package:iem_app/core/wifi/wifi_name_service_base.dart';
import 'package:iem_app/state/app_settings.dart';
import 'package:iem_app/state/camera_controller.dart';

import 'test_helpers.dart';

void main() {
  test('NFC text payload yields SSID, password and model', () {
    final credentials = PairingParser.parseTagPayload(
      'SSID\nDIRECT-7A2B:ILCE-6000\n'
      'Password\nA1B2C3D4',
    );

    expect(credentials, isNotNull);
    expect(credentials!.ssid, 'DIRECT-7A2B:ILCE-6000');
    expect(credentials.password, 'A1B2C3D4');
    expect(credentials.modelName, 'ILCE-6000');
    expect(credentials.source, PairingSource.nfc);
  });

  test('binary Sony payload keeps its printable credential runs', () {
    const raw =
        '\u0002\u0000Version\u0001.0\u0000DIRECT-4C7B:ILCE-6000'
        '\u0000A1B2C3D4\u0000IPAddress\u000010.0.0.1';
    final credentials = PairingParser.parseTagPayload(raw);

    expect(credentials, isNotNull);
    expect(credentials!.ssid, 'DIRECT-4C7B:ILCE-6000');
    expect(credentials.password, 'A1B2C3D4');
  });

  test('Sony PMM TLV recovers numeric passwords and the DD URL', () {
    final bytes = _sonyPmmPayload(
      ssid: 'DIRECT-7A2B:ILCE-6000',
      password: '12345678',
      ddHost: 'DmsDesc',
    );
    final credentials = PairingParser.parseTagPayload(
      '',
      pmmHex: _pmmHex(bytes),
    );

    expect(credentials, isNotNull);
    expect(credentials!.ssid, 'DIRECT-7A2B:ILCE-6000');
    expect(credentials.password, '12345678');
    expect(credentials.modelName, 'ILCE-6000');
    expect(credentials.ddUrl, 'http://10.0.0.1:64321/DmsDesc.xml');
  });

  test('Sony PMM TLV accepts an all-letter password', () {
    final bytes = _sonyPmmPayload(
      ssid: 'DIRECT-4C7B:ILCE-7M4',
      password: 'ABCDEFGH',
    );
    final credentials = PairingParser.parseTagPayload(
      '',
      pmmHex: _pmmHex(bytes),
    );

    expect(credentials, isNotNull);
    expect(credentials!.ssid, 'DIRECT-4C7B:ILCE-7M4');
    expect(credentials.password, 'ABCDEFGH');
  });

  test('plain text NFC payload accepts an all-digit password', () {
    final credentials = PairingParser.parseTagPayload(
      'DIRECT-1234:ILCE-6000\n12345678',
    );

    expect(credentials, isNotNull);
    expect(credentials!.password, '12345678');
  });

  test('malformed PMM hex falls back to decoded text', () {
    final credentials = PairingParser.parseTagPayload(
      'DIRECT-1234:ILCE-6000\nABCD1234',
      pmmHex: 'zz',
    );

    expect(credentials, isNotNull);
    expect(credentials!.ssid, 'DIRECT-1234:ILCE-6000');
    expect(credentials.password, 'ABCD1234');
  });

  test('JSON tag payload is accepted', () {
    final credentials = PairingParser.parseTagPayload(
      '{"ssid":"DIRECT-1234:ILCE-7M4","password":"pass1234",'
      '"model":"ILCE-7M4","ddUrl":"http://10.0.0.1:64321/DmsDesc.xml"}',
    );

    expect(credentials, isNotNull);
    expect(credentials!.ssid, 'DIRECT-1234:ILCE-7M4');
    expect(credentials.password, 'pass1234');
    expect(credentials.modelName, 'ILCE-7M4');
    expect(credentials.ddUrl, 'http://10.0.0.1:64321/DmsDesc.xml');
  });

  test('full-width punctuation and quotes are normalized', () {
    expect(
      PairingParser.normalizeSsid('“DIRECT－1234：ILCE－6000”'),
      'DIRECT-1234:ILCE-6000',
    );
    final credentials = PairingParser.parseTagPayload(
      'ＳＳＩＤ：DIRECT-1234:ILCE-6000\n密码：ABCD1234',
    );
    expect(credentials, isNotNull);
    expect(credentials!.password, 'ABCD1234');
  });

  test('manual SSID validation rejects empty values', () {
    expect(PairingParser.validateSsid('   '), isNotNull);
    expect(PairingParser.validateSsid('DIRECT-1234:ILCE-6000'), isNull);
  });

  test(
    'multiple cameras and the active camera survive settings JSON roundtrip',
    () {
      final first = PairedCamera(
        ssid: 'DIRECT-7A2B:ILCE-6000',
        ddUrl: 'http://10.0.0.1:64321/DmsDesc.xml',
        source: PairingSource.nfc,
        pairedAt: DateTime(2026, 11, 6),
        modelName: 'ILCE-6000',
      );
      final second = PairedCamera(
        ssid: 'DIRECT-4C7B:ILCE-7M4',
        ddUrl: 'http://10.0.0.1:64321/DmsDesc.xml',
        source: PairingSource.manual,
        pairedAt: DateTime(2026, 11, 7),
        modelName: 'ILCE-7M4',
      );
      final settings = AppSettings(
        cameras: [first, second],
        activeCameraSsid: second.ssid,
      );

      final restored = AppSettings.fromJson(settings.toJson());

      expect(restored.cameras, [first, second]);
      expect(restored.activeCamera, second);
      expect(restored.activeCameraSsid, second.ssid);
      expect(restored.ddUrl, second.ddUrl);
      expect(
        restored
            .copyWith(cameras: const [], activeCameraSsid: null)
            .activeCamera,
        isNull,
      );
    },
  );

  test('legacy single paired camera is migrated to the device list', () {
    final legacy = PairedCamera(
      ssid: 'DIRECT-7A2B:ILCE-6000',
      ddUrl: 'http://10.0.0.1:64321/DmsDesc.xml',
      source: PairingSource.connection,
      pairedAt: DateTime(2026, 11, 6),
      modelName: 'ILCE-6000',
    );

    final restored = AppSettings.fromJson({
      'pairedCamera': legacy.toJson(),
      'ddUrl': legacy.ddUrl,
    });

    expect(restored.cameras, [legacy]);
    expect(restored.activeCamera, legacy);
    expect(restored.activeCameraSsid, legacy.ssid);
  });

  test('saving a device remembers its password without connecting', () async {
    final pairing = FakePairingService();
    final controller = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: NoopDownloader(),
      clientFactory: (_) => FakeDlnaClient(),
      wifiNameService: const NoopWifiNameService(),
      pairingService: pairing,
    );
    addTearDown(controller.dispose);

    await controller.pairWithCredentials(
      const CameraCredentials(
        ssid: 'DIRECT-7A2B:ILCE-6000',
        password: 'A1B2C3D4',
        source: PairingSource.manual,
      ),
    );

    expect(controller.isConnected, isFalse);
    expect(controller.isPaired, isTrue);
    expect(controller.pairingPhase, PairingPhase.paired);
    expect(controller.activeCamera?.ssid, 'DIRECT-7A2B:ILCE-6000');
    expect(pairing.joins, isEmpty);
    expect(pairing.savedPasswords['DIRECT-7A2B:ILCE-6000'], 'A1B2C3D4');
    expect(controller.hasSavedPasswordFor(controller.activeCamera!), isTrue);

    await controller.connectCamera();

    expect(controller.isConnected, isTrue);
    expect(controller.pairingPhase, PairingPhase.paired);
    expect(pairing.joins, hasLength(1));
    expect(pairing.joins.single.ssid, 'DIRECT-7A2B:ILCE-6000');
    expect(pairing.joins.single.password, 'A1B2C3D4');

    await controller.forgetPairedCamera();

    expect(controller.isPaired, isFalse);
    expect(pairing.wifiDisconnected, isTrue);
    expect(pairing.savedPasswords, isEmpty);
  });

  test('devices switch and each connects with its own saved Wi-Fi', () async {
    final pairing = FakePairingService();
    final clientUrls = <Uri>[];
    final controller = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: NoopDownloader(),
      clientFactory: (url) {
        clientUrls.add(url);
        return FakeDlnaClient();
      },
      wifiNameService: const NoopWifiNameService(),
      pairingService: pairing,
    );
    addTearDown(controller.dispose);

    await controller.pairWithCredentials(
      const CameraCredentials(
        ssid: 'DIRECT-A:ILCE-6000',
        password: 'AAAA1111',
        ddUrl: 'http://camera-a/DmsDesc.xml',
        modelName: 'ILCE-6000',
      ),
    );
    await controller.pairWithCredentials(
      const CameraCredentials(
        ssid: 'DIRECT-B:ILCE-7M4',
        password: 'BBBB2222',
        ddUrl: 'http://camera-b/DmsDesc.xml',
        modelName: 'ILCE-7M4',
      ),
    );

    expect(controller.cameraCount, 2);
    expect(controller.activeCamera?.ssid, 'DIRECT-B:ILCE-7M4');
    expect(controller.ddUrl, 'http://camera-b/DmsDesc.xml');
    expect(pairing.joins, isEmpty);

    final first = controller.cameras.first;
    expect(controller.selectCamera(first), isTrue);
    expect(controller.activeCamera?.ssid, 'DIRECT-A:ILCE-6000');
    expect(controller.ddUrl, 'http://camera-a/DmsDesc.xml');

    await controller.connectCamera();

    expect(controller.isConnected, isTrue);
    expect(pairing.joins.single.ssid, 'DIRECT-A:ILCE-6000');
    expect(pairing.joins.single.password, 'AAAA1111');
    expect(clientUrls.single.toString(), 'http://camera-a/DmsDesc.xml');

    await controller.forgetCamera(first);

    expect(controller.cameraCount, 1);
    expect(controller.activeCamera?.ssid, 'DIRECT-B:ILCE-7M4');
    expect(controller.ddUrl, 'http://camera-b/DmsDesc.xml');
    expect(pairing.savedPasswords.containsKey('DIRECT-A:ILCE-6000'), isFalse);
    expect(controller.isConnected, isFalse);
  });

  test('NFC pairing saves the tag credentials without connecting', () async {
    final pairing = FakePairingService();
    final controller = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: NoopDownloader(),
      clientFactory: (_) => FakeDlnaClient(),
      wifiNameService: const NoopWifiNameService(),
      pairingService: pairing,
    );
    addTearDown(controller.dispose);

    await controller.startNfcPairing();

    expect(pairing.nfcRead, isTrue);
    expect(controller.isConnected, isFalse);
    expect(controller.isPaired, isTrue);
    expect(controller.activeCamera?.source, PairingSource.nfc);
    expect(controller.hasSavedPasswordFor(controller.activeCamera!), isTrue);
    expect(pairing.joins, isEmpty);

    await controller.connectCamera();

    expect(controller.isConnected, isTrue);
    expect(pairing.joins.single.password, 'A1B2C3D4');
  });

  test('NFC pairing uses raw PMM bytes for a numeric password', () async {
    final pairing = FakePairingService(
      nfcPayload: NfcTagPayload(
        text: '',
        pmmHex: _pmmHex(
          _sonyPmmPayload(
            ssid: 'DIRECT-7A2B:ILCE-6000',
            password: '12345678',
            ddHost: 'DmsDesc',
          ),
        ),
      ),
    );
    final controller = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: NoopDownloader(),
      clientFactory: (_) => FakeDlnaClient(),
      wifiNameService: const NoopWifiNameService(),
      pairingService: pairing,
    );
    addTearDown(controller.dispose);

    await controller.startNfcPairing();
    expect(pairing.nfcRead, isTrue);
    expect(controller.isConnected, isFalse);
    expect(controller.activeCamera?.ddUrl, 'http://10.0.0.1:64321/DmsDesc.xml');

    await controller.connectCamera();

    expect(controller.isConnected, isTrue);
    expect(pairing.joins.single.ssid, 'DIRECT-7A2B:ILCE-6000');
    expect(pairing.joins.single.password, '12345678');
  });

  test('a failed Wi-Fi join surfaces a readable pairing error', () async {
    final pairing = FakePairingService(
      joinSucceeds: false,
      joinErrorCode: 'AUTH_FAILED',
    );
    final controller = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: NoopDownloader(),
      clientFactory: (_) => FakeDlnaClient(),
      wifiNameService: const NoopWifiNameService(),
      pairingService: pairing,
    );
    addTearDown(controller.dispose);

    await controller.pairWithCredentials(
      const CameraCredentials(
        ssid: 'DIRECT-7A2B:ILCE-6000',
        password: 'WRONG123',
      ),
    );
    expect(controller.isPaired, isTrue);

    await controller.connectCamera();

    expect(controller.pairingPhase, PairingPhase.error);
    expect(controller.pairingError, contains('密码可能不正确'));
    expect(controller.isConnected, isFalse);
  });

  test('Wi-Fi security failures point at the actual cause', () async {
    const cases = <String, String>{
      'NETWORK_STATE_PERMISSION_DENIED': '安装最新版本',
      'LOCATION_DISABLED': '定位服务',
      'LOCATION_PERMISSION_DENIED': '精确位置',
      'NEARBY_PERMISSION_DENIED': '附近的设备',
    };

    for (final entry in cases.entries) {
      final pairing = FakePairingService(
        joinSucceeds: false,
        joinErrorCode: entry.key,
      );
      final controller = CameraController(
        settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
        settingsStore: MemorySettingsStore(),
        downloader: NoopDownloader(),
        clientFactory: (_) => FakeDlnaClient(),
        wifiNameService: const NoopWifiNameService(),
        pairingService: pairing,
      );
      addTearDown(controller.dispose);

      await controller.addCamera(
        const CameraCredentials(
          ssid: 'DIRECT-7A2B:ILCE-6000',
          password: 'A1B2C3D4',
        ),
      );
      await controller.connectCamera();

      expect(controller.pairingPhase, PairingPhase.error, reason: entry.key);
      expect(controller.pairingError, contains(entry.value), reason: entry.key);
    }
  });

  test('a readable Wi-Fi name is never turned into a camera', () async {
    final pairing = FakePairingService(currentSsid: 'DIRECT-HOME:ILCE-6000');
    final controller = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: NoopDownloader(),
      clientFactory: (_) => FakeDlnaClient(),
      wifiNameService: const FakeWifiNameService('DIRECT-HOME:ILCE-6000'),
      pairingService: pairing,
    );
    addTearDown(controller.dispose);

    await controller.connect();

    expect(controller.isConnected, isTrue);
    expect(controller.cameras, isEmpty);
    expect(controller.activeCamera, isNull);
    expect(controller.isPaired, isFalse);
  });

  test(
    'cancelling during Wi-Fi join releases the native request so retry succeeds',
    () async {
      final pairing = _CancelableJoinPairingService();
      final controller = CameraController(
        settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
        settingsStore: MemorySettingsStore(),
        downloader: NoopDownloader(),
        clientFactory: (_) => FakeDlnaClient(),
        wifiNameService: const NoopWifiNameService(),
        pairingService: pairing,
      );
      addTearDown(controller.dispose);

      await controller.addCamera(
        const CameraCredentials(
          ssid: 'DIRECT-7A2B:ILCE-6000',
          password: 'A1B2C3D4',
        ),
      );

      final firstAttempt = controller.connectCamera();
      await pairing.firstJoinStarted.future;
      expect(controller.pairingPhase, PairingPhase.joiningWifi);

      controller.cancelConnection();
      await firstAttempt;

      expect(controller.pairingPhase, PairingPhase.idle);
      expect(pairing.disconnectCalls, 1);

      await controller.connectCamera();

      expect(controller.isConnected, isTrue);
      expect(controller.pairingPhase, PairingPhase.paired);
      expect(controller.pairingError, isNull);
      expect(pairing.joins, hasLength(2));
    },
  );

  test(
    'cancelling during DLNA probe closes the in-flight client and allows retry',
    () async {
      final pairing = FakePairingService(currentSsid: 'DIRECT-7A2B:ILCE-6000');
      final firstClient = _BlockingDlnaClient();
      var clientIndex = 0;
      final controller = CameraController(
        settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
        settingsStore: MemorySettingsStore(),
        downloader: NoopDownloader(),
        clientFactory: (_) =>
            clientIndex++ == 0 ? firstClient : FakeDlnaClient(),
        wifiNameService: const FakeWifiNameService('DIRECT-7A2B:ILCE-6000'),
        pairingService: pairing,
      );
      addTearDown(controller.dispose);

      await controller.addCamera(
        const CameraCredentials(
          ssid: 'DIRECT-7A2B:ILCE-6000',
          password: 'A1B2C3D4',
        ),
      );

      final firstAttempt = controller.connectCamera();
      await firstClient.connectStarted.future;
      expect(controller.pairingPhase, PairingPhase.connectingCamera);

      controller.cancelConnection();
      expect(firstClient.closed, isTrue);
      firstClient.fail(Exception('aborted'));
      await firstAttempt;

      expect(controller.pairingPhase, PairingPhase.idle);
      expect(controller.phase, ConnectionPhase.idle);

      await controller.connectCamera();
      expect(controller.isConnected, isTrue);
      expect(controller.pairingError, isNull);
    },
  );
}

/// Simulates Android's CameraWifiChannel: if an earlier join is still pending
/// when a second join arrives, it rejects with BUSY until disconnected.
class _CancelableJoinPairingService extends FakePairingService {
  final Completer<void> firstJoinStarted = Completer<void>();
  Completer<WifiJoinResult>? _pendingJoin;
  int disconnectCalls = 0;

  @override
  Future<WifiJoinResult> joinCameraWifi({
    required String ssid,
    required String password,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    joins.add(CameraCredentials(ssid: ssid, password: password));
    if (_pendingJoin != null) {
      return const WifiJoinResult(
        ok: false,
        errorCode: 'BUSY',
        message: '正在连接相机 Wi-Fi，请稍候。',
      );
    }
    if (!firstJoinStarted.isCompleted) {
      final pending = Completer<WifiJoinResult>();
      _pendingJoin = pending;
      firstJoinStarted.complete();
      return pending.future;
    }
    wifiJoined = true;
    currentSsid = ssid;
    return WifiJoinResult.success;
  }

  @override
  Future<void> disconnectCameraWifi() async {
    disconnectCalls++;
    final pending = _pendingJoin;
    _pendingJoin = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete(
        const WifiJoinResult(
          ok: false,
          errorCode: 'CANCELLED',
          message: '连接已取消',
        ),
      );
    }
    await super.disconnectCameraWifi();
  }
}

class _BlockingDlnaClient extends DlnaClient {
  _BlockingDlnaClient() : super(Uri.parse('http://camera/DmsDesc.xml'));

  final Completer<void> connectStarted = Completer<void>();
  final Completer<DeviceDescription> _connectCompleter =
      Completer<DeviceDescription>();
  bool closed = false;

  @override
  Future<DeviceDescription> connect() {
    if (!connectStarted.isCompleted) connectStarted.complete();
    return _connectCompleter.future;
  }

  void fail(Object error) {
    if (!_connectCompleter.isCompleted) _connectCompleter.completeError(error);
  }

  @override
  void close() {
    closed = true;
  }
}

String _pmmHex(List<int> bytes) =>
    bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();

List<int> _sonyPmmPayload({
  required String ssid,
  required String password,
  String? ddHost,
}) {
  final bytes = <int>[];
  void tlv(int id, List<int> value) {
    bytes.addAll([
      (id >> 8) & 0xFF,
      id & 0xFF,
      value.length ~/ 10,
      value.length % 10,
    ]);
    bytes.addAll(value);
  }

  tlv(0x0001, [0x10]);
  tlv(0x1000, utf8.encode(ssid));
  tlv(0x1001, utf8.encode(password));
  if (ddHost != null) {
    const port = 64321;
    tlv(0x1003, [
      1,
      10,
      0,
      0,
      1,
      (port >> 8) & 0xFF,
      port & 0xFF,
      ddHost.length,
      ...utf8.encode(ddHost),
    ]);
  }
  tlv(0x1004, [0x01]);
  return bytes;
}
