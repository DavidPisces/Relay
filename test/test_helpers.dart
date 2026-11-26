import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:iem_app/core/dlna/client.dart';
import 'package:iem_app/core/dlna/dd.dart';
import 'package:iem_app/core/dlna/models.dart';
import 'package:iem_app/core/exif/photo_meta_service.dart';
import 'package:iem_app/core/pairing/pairing_models.dart';
import 'package:iem_app/core/pairing/pairing_service_base.dart';
import 'package:iem_app/core/storage/photo_downloader.dart';
import 'package:iem_app/core/storage/settings_store.dart';
import 'package:iem_app/core/wifi/wifi_name_service_base.dart';
import 'package:iem_app/state/album_photo.dart';
import 'package:iem_app/state/app_settings.dart';
import 'package:iem_app/state/camera_controller.dart';

/// A DlnaClient that returns a device description without any HTTP request,
/// so widget tests can exercise connected-only UI with a real client object.
class FakeDlnaClient extends DlnaClient {
  FakeDlnaClient({DeviceDescription? device})
    : _device = device ?? testDevice(),
      super(Uri.parse('http://camera/DmsDesc.xml'));

  final DeviceDescription _device;

  @override
  Future<DeviceDescription> connect() async => _device;

  @override
  Future<(List<DlnaObject>, int)> browse(
    String objectId, {
    String flag = 'BrowseDirectChildren',
    int start = 0,
    int count = 0,
  }) async => (<DlnaObject>[], 0);

  @override
  Future<void> ping() async {}

  @override
  void close() {}
}

/// A client whose first album browse never settles, so tests can exercise the
/// album's ten-second slow-load hint without network timing.
class StalledDlnaClient extends DlnaClient {
  StalledDlnaClient() : super(Uri.parse('http://camera/DmsDesc.xml'));

  @override
  Future<DeviceDescription> connect() async => testDevice();

  @override
  Future<List<DlnaObject>> browseAll(String objectId, {int limit = 500}) {
    return Completer<List<DlnaObject>>().future;
  }

  @override
  Future<void> ping() async {}

  @override
  void close() {}
}

class FakeWifiNameService implements WifiNameService {
  const FakeWifiNameService(this.name);

  final String? name;

  @override
  Future<String?> currentWifiName() async => name;
}

class NoopDownloader implements PhotoDownloader {
  @override
  Future<DownloadResult> download(
    DlnaRes res, {
    required String fileName,
    required String profile,
    DownloadTicket? ticket,
    void Function(int received, int? total)? onProgress,
    DownloadCancellation? cancellation,
  }) {
    throw UnsupportedError('downloads are disabled in this test');
  }

  @override
  Future<void> dispose() async {}
}

/// Marks downloads complete immediately so tests can inspect the queue without
/// waiting on network or isolate workers.
class CompletingDownloader implements PhotoDownloader {
  @override
  Future<DownloadResult> download(
    DlnaRes res, {
    required String fileName,
    required String profile,
    DownloadTicket? ticket,
    void Function(int received, int? total)? onProgress,
    DownloadCancellation? cancellation,
  }) async {
    final total = res.size ?? 0;
    onProgress?.call(total, total > 0 ? total : null);
    return DownloadResult(
      path: '/tmp/$fileName',
      displayPath: '相册/Relay/$fileName',
      bytes: total,
      fileName: fileName,
      profile: profile,
    );
  }

  @override
  Future<void> dispose() async {}
}

CameraController buildTestController({
  AppSettings? settings,
  SettingsStore? store,
  PhotoDownloader? downloader,
  WifiNameService? wifiNameService,
  PairingService? pairingService,
  PhotoMetaService? photoMeta,
}) {
  return CameraController(
    settings: settings ?? const AppSettings(),
    settingsStore: store ?? MemorySettingsStore(),
    downloader: downloader ?? NoopDownloader(),
    wifiNameService: wifiNameService ?? const NoopWifiNameService(),
    pairingService: pairingService ?? FakePairingService(),
    photoMeta: photoMeta,
  );
}

/// Pairing bridge used by widget/controller tests. It never touches a platform
/// channel and keeps the stored passwords in memory.
class FakePairingService implements PairingService {
  FakePairingService({
    PairingCapabilities capabilities = const PairingCapabilities(
      nfc: true,
      wifiJoin: true,
      secureStorage: true,
      wifiSettings: true,
    ),
    this.nfcPayload = const NfcTagPayload(
      text: 'SSID\nDIRECT-7A2B:ILCE-6000\nPassword\nA1B2C3D4',
    ),
    this.nfcCancelled = false,
    this.joinSucceeds = true,
    this.joinErrorCode,
    this.currentSsid,
  }) : _capabilities = capabilities;

  final PairingCapabilities _capabilities;
  NfcTagPayload? nfcPayload;
  bool nfcCancelled;
  bool joinSucceeds;
  String? joinErrorCode;
  String? currentSsid;
  final Map<String, String> savedPasswords = {};
  bool nfcRead = false;
  bool wifiJoined = false;
  bool wifiDisconnected = false;
  bool wifiSettingsOpened = false;
  final List<CameraCredentials> joins = [];

  @override
  Future<PairingCapabilities> capabilities() async => _capabilities;

  @override
  Future<NfcTagPayload?> readNfcTag() async {
    nfcRead = true;
    if (nfcCancelled) return null;
    return nfcPayload;
  }

  @override
  Future<void> cancelNfcRead() async {}

  @override
  Future<WifiJoinResult> joinCameraWifi({
    required String ssid,
    required String password,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    joins.add(CameraCredentials(ssid: ssid, password: password));
    if (!joinSucceeds) {
      return WifiJoinResult(
        ok: false,
        errorCode: joinErrorCode ?? 'JOIN_FAILED',
        message: '测试连接失败',
      );
    }
    wifiJoined = true;
    currentSsid = ssid;
    return WifiJoinResult.success;
  }

  @override
  Future<CameraWifiStatus> currentWifiStatus() async =>
      CameraWifiStatus(linkUp: currentSsid != null, ssid: currentSsid);

  @override
  Future<void> disconnectCameraWifi() async {
    wifiDisconnected = true;
    currentSsid = null;
  }

  @override
  Future<void> openWifiSettings() async {
    wifiSettingsOpened = true;
  }

  bool settingsHomeOpened = false;
  bool settingsHomeAvailable = true;

  @override
  Future<bool> openSettingsHome() async {
    settingsHomeOpened = true;
    return settingsHomeAvailable;
  }

  @override
  Future<bool> savePassword(String ssid, String password) async {
    savedPasswords[ssid] = password;
    return true;
  }

  @override
  Future<String?> loadPassword(String ssid) async => savedPasswords[ssid];

  @override
  Future<bool> deletePassword(String ssid) async {
    return savedPasswords.remove(ssid) != null;
  }
}

DeviceDescription testDevice() => const DeviceDescription(
  friendlyName: 'ILCE-6000',
  udn: 'uuid:test-camera',
  manufacturer: 'Sony',
  modelName: 'ILCE-6000',
  extra: {'X_DLNADOC': 'DMS-1.50'},
  services: [],
);

AlbumPhoto testPhoto({
  String filename = 'DSC03230.JPG',
  String bucketTitle = '2026-11-2',
  int? orgSize = 6356992,
  String? resolution = '6000x4000',
  List<DlnaRes>? res,
}) {
  final resources =
      res ??
      [
        DlnaRes(
          url: 'http://camera/ORG_$filename',
          protocolInfo: 'http-get:*:image/jpeg:*',
          size: orgSize,
          resolution: resolution,
        ),
        DlnaRes(
          url: 'http://camera/SM_$filename',
          protocolInfo: 'http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_SM',
          size: 86000,
        ),
      ];
  return AlbumPhoto(
    object: DlnaObject(
      kind: 'item',
      id: 'item-$filename',
      parentId: 'bucket-1',
      title: filename,
      objectClass: 'object.item.imageItem.photo',
      childCount: null,
      res: resources,
    ),
    bucketId: 'bucket-1',
    bucketTitle: bucketTitle,
    bucketDate: AlbumPhoto.dateFromBucketTitle(bucketTitle),
  );
}

class MockCameraServer {
  late HttpServer _server;
  late String base;

  /// Object IDs that answer with HTTP 500 once, then succeed on the next
  /// request. Used to exercise on-demand date retries.
  final Set<String> failOnce = <String>{};

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${_server.port}';
    _server.listen(_handle);
  }

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    try {
      if (request.uri.path == '/DmsDesc.xml') {
        response.headers.contentType = ContentType(
          'text',
          'xml',
          charset: 'utf-8',
        );
        response.write(_ddXml());
      } else if (request.uri.path == '/upnp/control/ContentDirectory') {
        final body = await utf8.decoder.bind(request).join();
        final match = RegExp(r'<ObjectID>(.*?)</ObjectID>').firstMatch(body);
        final objectId = match?.group(1) ?? '0';
        if (failOnce.remove(objectId)) {
          response.statusCode = 500;
          return;
        }
        final didl = _didl(objectId);
        final count = _childCount(objectId);
        response.headers.contentType = ContentType(
          'text',
          'xml',
          charset: 'utf-8',
        );
        response.write('''<?xml version="1.0"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
  <s:Body>
    <u:BrowseResponse xmlns:u="urn:schemas-upnp-org:service:ContentDirectory:1">
      <Result>${_escape(didl)}</Result>
      <NumberReturned>$count</NumberReturned>
      <TotalMatches>$count</TotalMatches>
      <UpdateID>1</UpdateID>
    </u:BrowseResponse>
  </s:Body>
</s:Envelope>''');
      } else {
        response.statusCode = 404;
      }
    } catch (_) {
      response.statusCode = 500;
    } finally {
      await response.close();
    }
  }

  String _ddXml() => '''<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <friendlyName>ILCE-6000</friendlyName>
    <UDN>uuid:mock-camera</UDN>
    <manufacturer>Sony</manufacturer>
    <modelName>ILCE-6000</modelName>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:ContentDirectory:1</serviceType>
        <controlURL>/upnp/control/ContentDirectory</controlURL>
        <eventSubURL>/upnp/event/ContentDirectory</eventSubURL>
      </service>
    </serviceList>
    <X_DLNADOC>DMS-1.50</X_DLNADOC>
  </device>
</root>''';

  int _childCount(String objectId) => switch (objectId) {
    '0' => 1,
    'PhotoRoot' => 1,
    'Date' => 2,
    'bucket-2026-11-2' => 2,
    'bucket-2026-9-25' => 1,
    _ => 0,
  };

  String _didl(String objectId) {
    final children = switch (objectId) {
      '0' => [_container('PhotoRoot', '0', 'PhotoRoot', 1)],
      'PhotoRoot' => [_container('Date', 'PhotoRoot', 'Date', 2)],
      'Date' => [
        _container('bucket-2026-11-2', 'Date', '2026-11-2', 2),
        _container('bucket-2026-9-25', 'Date', '2026-9-25', 1),
      ],
      'bucket-2026-11-2' => [
        _item('04_01_1', 'DSC03233.JPG'),
        _item('04_01_2', 'DSC03232.JPG'),
      ],
      'bucket-2026-9-25' => [_item('04_01_3', 'DSC03230.JPG')],
      _ => <String>[],
    };
    return '''<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/"
  xmlns:dc="http://purl.org/dc/elements/1.1/"
  xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">
${children.join('\n')}
</DIDL-Lite>''';
  }

  String _container(String id, String parent, String title, int count) =>
      '<container id="$id" parentID="$parent" childCount="$count">'
      '<dc:title>$title</dc:title>'
      '<upnp:class>object.container.storageFolder</upnp:class>'
      '</container>';

  String _item(String id, String title) =>
      '<item id="$id" parentID="bucket" restricted="1">'
      '<dc:title>$title</dc:title>'
      '<upnp:class>object.item.imageItem.photo</upnp:class>'
      '<res protocolInfo="http-get:*:image/jpeg:*" size="6356992" resolution="6000x4000">$base/ORG_$title?token</res>'
      '<res protocolInfo="http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_LRG" size="2400000">$base/LRG_$title</res>'
      '<res protocolInfo="http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_SM" size="86000">$base/SM_$title</res>'
      '<res protocolInfo="http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_TN" size="8000">$base/TN_$title</res>'
      '</item>';

  String _escape(String value) => value
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}
