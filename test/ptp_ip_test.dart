import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/ptp/ptp_ip.dart';
import 'package:iem_app/core/ptp/ptp_ip_client.dart';
import 'package:iem_app/core/ptp/ptp_registry.dart';
import 'package:iem_app/core/pairing/pairing_models.dart';
import 'package:iem_app/state/app_settings.dart';
import 'package:iem_app/state/camera_controller.dart';

import 'test_helpers.dart';

void main() {
  test('ptp endpoints pass camera address validation', () {
    expect(CameraController.validateDdUrl('ptp://192.168.1.1:15740'), isNull);
    expect(CameraController.validateDdUrl('ptp://'), isNotNull);
  });

  test(
    'index parser reports truncation instead of reading past the buffer',
    () {
      final data = <int>[];
      writeU32(data, 0);
      writeU32(data, 2); // claims two entries
      writeU32(data, 0x10);
      writeU32(data, 64);
      const name = 'DSC_0001.JPG';
      data.add(name.length);
      for (final unit in name.codeUnits) {
        data.add(unit & 0xff);
        data.add((unit >> 8) & 0xff);
      }
      data.add(0);
      data.add(0);
      data.add(0);

      expect(
        () => parsePtpIpObjectIndex(Uint8List.fromList(data)),
        throwsA(isA<PtpIpException>()),
      );
    },
  );

  test(
    'init handshake carries the initiator name with its length byte',
    () async {
      final server = await _FakePtpServer.start();
      addTearDown(server.stop);
      final client = PtpIpClient(server.uri);
      addTearDown(client.close);

      final description = await client.connect();
      expect(description.friendlyName, 'Nikon Z 8');
      // PTP/IP Init Command Request is [GUID][u8 length][UTF-16 name][u32 version].
      // Without the length byte a body reads the first name unit as the length
      // and the whole handshake is off by one.
      expect(server.initiatorName, 'Relay');
      expect(server.initiatorProtocolVersion, 0x00010000);
    },
  );

  test('OpenSession uses no data phase and reads use data-in', () async {
    final server = await _FakePtpServer.start();
    addTearDown(server.stop);
    final client = PtpIpClient(server.uri);
    addTearDown(client.close);
    await client.connect();
    await client.browseAll('0');

    expect(server.phaseFor(PtpIpOperation.openSession), 0);
    final invalid = server.requests.where(
      (request) =>
          request.opcode != PtpIpOperation.openSession && request.phase != 2,
    );
    expect(
      invalid,
      isEmpty,
      reason: 'data-in operations must advertise phase 2',
    );
    expect(server.phaseFor(PtpIpOperation.getStorageIds), 2);
  });

  test('PTP/IP handshake, storage listing and object resources', () async {
    final server = await _FakePtpServer.start();
    addTearDown(server.stop);
    final client = PtpIpClient(server.uri);
    addTearDown(client.close);

    final description = await client.connect();
    expect(description.friendlyName, 'Nikon Z 8');
    expect(description.manufacturer, 'Nikon');
    expect(PtpRegistry.active, same(client));

    final storages = await client.browseAll('0');
    expect(storages, hasLength(1));
    expect(storages.single.title, 'SD Card');

    final items = await client.browseAll(storages.single.id);
    expect(items, hasLength(2));
    final jpeg = items.firstWhere((item) => item.title.endsWith('.JPG'));
    final nef = items.firstWhere((item) => item.title.endsWith('.NEF'));
    expect(jpeg.resFor('JPEG_SM'), isNotNull);
    expect(jpeg.resFor('ORG')?.url, startsWith('ptp://object/'));
    expect(nef.resFor('ORG')?.protocolInfo, contains('image/x-nikon-nef'));
    expect(nef.dateText, '2026-11-27');

    final thumb = await client.fetchThumbnail(0x10);
    expect(thumb, server.jpegBytes);
  });

  test('traverses Nikon DCIM folder associations', () async {
    final server = await _FakePtpServer.start(nested: true);
    addTearDown(server.stop);
    final client = PtpIpClient(server.uri);
    addTearDown(client.close);
    await client.connect();

    final storages = await client.browseAll('0');
    final items = await client.browseAll(storages.single.id);
    expect(
      items.map((item) => item.title),
      containsAll(['DSC_0001.JPG', 'DSC_0001.NEF']),
    );
  });

  test("lists the whole card through Nikon's gallery index", () async {
    final server = await _FakePtpServer.start(supportIndex: true);
    addTearDown(server.stop);
    final client = PtpIpClient(server.uri);
    addTearDown(client.close);
    await client.connect();

    final storages = await client.browseAll('0');
    // The index covers the whole camera in one call, so the album exposes one
    // card container instead of one per storage slot (which would repeat every
    // photo once per card).
    expect(storages, hasLength(1));
    expect(storages.single.id, PtpIpClient.indexContainerId);
    expect(storages.single.title, '相机存储卡');

    final items = await client.browseAll(storages.single.id);
    expect(items.map((item) => item.title), ['DSC_0001.NEF', 'DSC_0001.JPG']);
    expect(server.indexRequests, 1);
    // SnapBridge mode answers GetObjectInfo with no data, so an indexed album
    // must not touch it at all.
    expect(server.objectInfoRequests, 0);
    final nef = items.first;
    expect(nef.resFor('ORG')?.size, server.nefBytes.length);
    expect(nef.dateText, isNull);
  });

  test('index enumeration is not limited to the single browse page', () async {
    final server = await _FakePtpServer.start(
      supportIndex: true,
      indexCount: 520,
    );
    addTearDown(server.stop);
    final client = PtpIpClient(server.uri);
    addTearDown(client.close);
    await client.connect();

    final storages = await client.browseAll('0');
    final items = await client.browseAll(storages.single.id);
    // The album used to show only the first 500 objects; an index reply is a
    // complete snapshot, so one page would hide older photos for good.
    expect(items, hasLength(520));
    expect(items.map((item) => item.title).toSet(), hasLength(520));
  });

  test('downloads an object through GetPartialObject in chunks', () async {
    final server = await _FakePtpServer.start();
    addTearDown(server.stop);
    final client = PtpIpClient(server.uri);
    addTearDown(client.close);
    await client.connect();

    final directory = await Directory.systemTemp.createTemp('ptp-download');
    addTearDown(() => directory.delete(recursive: true));
    final target = File('${directory.path}/DSC_0001.NEF');

    final progress = <int>[];
    await client.downloadObject(
      0x11,
      target.path,
      onProgress: (received, total) => progress.add(received),
    );

    expect(await target.readAsBytes(), server.nefBytes);
    expect(progress.last, server.nefBytes.length);
    expect(server.partialRequests, greaterThanOrEqualTo(1));
    // 0x101B is [handle, offset, maxBytes] - three parameters, not four.
    expect(server.partialOffsets.first, 0);
  });

  test('resumes a partial file at the recorded offset', () async {
    final server = await _FakePtpServer.start();
    addTearDown(server.stop);
    final client = PtpIpClient(server.uri);
    addTearDown(client.close);
    await client.connect();

    final directory = await Directory.systemTemp.createTemp('ptp-resume');
    addTearDown(() => directory.delete(recursive: true));
    final target = File('${directory.path}/DSC_0001.NEF');
    await target.writeAsBytes(server.nefBytes.sublist(0, 80));

    final progress = <int>[];
    await client.downloadObject(
      0x11,
      target.path,
      size: server.nefBytes.length,
      startOffset: 80,
      onProgress: (received, total) => progress.add(received),
    );

    expect(await target.readAsBytes(), server.nefBytes);
    expect(server.partialOffsets.first, 80);
    expect(progress.first, 80);
  });

  test("switches to Nikon's 0x9431 read when 0x101B is refused", () async {
    final server = await _FakePtpServer.start(
      partialRefusalCode: PtpIpResponse.accessDenied,
      supportNikonRead: true,
    );
    addTearDown(server.stop);
    final client = PtpIpClient(server.uri);
    addTearDown(client.close);
    await client.connect();

    final directory = await Directory.systemTemp.createTemp('ptp-nikon-read');
    addTearDown(() => directory.delete(recursive: true));
    final target = File('${directory.path}/DSC_0001.NEF');

    await client.downloadObject(0x11, target.path);

    expect(await target.readAsBytes(), server.nefBytes);
    expect(server.nikonReadRequests, greaterThan(0));
    expect(server.nikonOffsets.first, 0);
  });

  test(
    'falls back to GetObject when GetPartialObject is unsupported',
    () async {
      final server = await _FakePtpServer.start(supportPartial: false);
      addTearDown(server.stop);
      final client = PtpIpClient(server.uri);
      addTearDown(client.close);
      await client.connect();

      final directory = await Directory.systemTemp.createTemp('ptp-fallback');
      addTearDown(() => directory.delete(recursive: true));
      final target = File('${directory.path}/DSC_0001.JPG');

      await client.downloadObject(
        0x10,
        target.path,
        size: server.jpegBytes.length,
      );

      expect(await target.readAsBytes(), server.jpegBytes);
      expect(server.partialRequests, 1);
      expect(server.getObjectRequests, 1);
    },
  );

  test('a PTP session failure is reported as a transport failure', () async {
    final server = await _FakePtpServer.start(
      storageIdsFailureCode: PtpIpResponse.sessionNotOpen,
    );
    addTearDown(server.stop);
    final client = PtpIpClient(server.uri);
    addTearDown(client.close);
    await client.connect();

    // 0x2003 means the PTP session is gone even though the socket is alive:
    // the caller must rebuild instead of retrying operations on it.
    await expectLater(
      client.browseAll('0'),
      throwsA(isA<PtpIpConnectionException>()),
    );
  });

  test('controller connects to a PTP/IP camera and loads its album', () async {
    final server = await _FakePtpServer.start();
    addTearDown(server.stop);
    final endpoint = server.uri.toString();
    final controller = buildTestController(
      settings: AppSettings(
        ddUrl: endpoint,
        cameras: [
          PairedCamera(
            ssid: 'NIKON-WIFI',
            ddUrl: endpoint,
            source: PairingSource.manual,
            pairedAt: DateTime(2026, 11, 27),
            modelName: 'Nikon Z 8',
            adapterId: 'nikon_ptp',
          ),
        ],
        activeCameraSsid: 'NIKON-WIFI',
      ),
      wifiNameService: const FakeWifiNameService('NIKON-WIFI'),
    );
    addTearDown(controller.dispose);

    await controller.connectCamera();
    expect(controller.isConnected, isTrue);
    await controller.loadAlbum();
    expect(controller.photos, hasLength(2));
    expect(
      controller.photos.map((photo) => photo.filename),
      contains('DSC_0001.NEF'),
    );
  });

  test('probe completes through the event channel', () async {
    final server = await _FakePtpServer.start();
    addTearDown(server.stop);
    final client = PtpIpClient(server.uri);
    addTearDown(client.close);
    await client.connect();

    await client.ping();
  });
}

class _FakePtpServer {
  _FakePtpServer({
    required this.supportPartial,
    required this.partialRefusalCode,
    required this.supportNikonRead,
    required this.supportIndex,
    required this.indexCount,
    required this.storageIdsFailureCode,
    required this.nested,
    required this.jpegBytes,
    required this.nefBytes,
  });

  final bool supportPartial;

  /// Response code served for `0x101B` instead of data, when set.
  final int? partialRefusalCode;
  final bool supportNikonRead;
  final bool supportIndex;
  final int indexCount;

  /// Response code served for GetStorageIDs instead of data, when set.
  final int? storageIdsFailureCode;
  final bool nested;
  final List<int> jpegBytes;
  final List<int> nefBytes;
  late final ServerSocket _server;
  Socket? _command;
  Socket? _event;

  /// Every operation request the client sent, in order.
  final List<({int opcode, int phase})> requests =
      <({int opcode, int phase})>[];
  final List<int> partialOffsets = <int>[];
  final List<int> nikonOffsets = <int>[];
  int partialRequests = 0;
  int nikonReadRequests = 0;
  int indexRequests = 0;
  int objectInfoRequests = 0;
  int getObjectRequests = 0;
  String? initiatorName;
  int? initiatorProtocolVersion;

  int? phaseFor(int opcode) {
    for (final request in requests) {
      if (request.opcode == opcode) return request.phase;
    }
    return null;
  }

  static Future<_FakePtpServer> start({
    bool supportPartial = true,
    int? partialRefusalCode,
    bool supportNikonRead = false,
    bool supportIndex = false,
    int indexCount = 2,
    int? storageIdsFailureCode,
    bool nested = false,
  }) async {
    final server = _FakePtpServer(
      supportPartial: supportPartial,
      partialRefusalCode: partialRefusalCode,
      supportNikonRead: supportNikonRead,
      supportIndex: supportIndex,
      indexCount: indexCount,
      storageIdsFailureCode: storageIdsFailureCode,
      nested: nested,
      jpegBytes: List<int>.generate(64, (index) => index),
      nefBytes: List<int>.generate(200, (index) => index % 251),
    );
    await server._bind();
    return server;
  }

  Uri get uri => Uri.parse('ptp://127.0.0.1:${_server.port}');

  Future<void> _bind() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((socket) {
      if (_command == null) {
        _command = socket;
        unawaited(_handleCommand(socket));
      } else {
        _event = socket;
        unawaited(_handleEvent(socket));
      }
    });
  }

  Future<void> stop() async {
    try {
      await _command?.close();
    } catch (_) {}
    try {
      await _event?.close();
    } catch (_) {}
    await _server.close();
  }

  Future<void> _handleCommand(Socket socket) async {
    final reader = PtpIpPacketReader(
      StreamIterator<Uint8List>(socket),
      label: 'fake command',
    );
    try {
      while (true) {
        final packet = await reader.readPacket();
        if (packet.type == PtpIpType.initCommandRequest) {
          _parseInitRequest(packet.payload);
          _send(socket, PtpIpType.initCommandAck, _initAck());
          continue;
        }
        if (packet.type != PtpIpType.operationRequest) continue;
        final dataPhase = readU32(packet.payload, 0);
        final opcode = readU16(packet.payload, 4);
        final transaction = readU32(packet.payload, 6);
        final params = <int>[];
        for (
          var offset = 10;
          offset + 4 <= packet.payload.length;
          offset += 4
        ) {
          params.add(readU32(packet.payload, offset));
        }
        requests.add((opcode: opcode, phase: dataPhase));
        _handleOperation(
          socket,
          opcode: opcode,
          transaction: transaction,
          params: params,
        );
      }
    } catch (_) {
      // The client closed the socket at the end of the test.
    }
  }

  void _parseInitRequest(Uint8List payload) {
    if (payload.length < 18) return;
    final nameLength = payload[16];
    final units = <int>[];
    for (var index = 0; index < nameLength; index++) {
      final offset = 17 + index * 2;
      if (offset + 1 >= payload.length) break;
      units.add(payload[offset] | (payload[offset + 1] << 8));
    }
    initiatorName = String.fromCharCodes(units);
    final versionOffset = 17 + nameLength * 2;
    if (versionOffset + 4 <= payload.length) {
      initiatorProtocolVersion = readU32(payload, versionOffset);
    }
  }

  Future<void> _handleEvent(Socket socket) async {
    final reader = PtpIpPacketReader(
      StreamIterator<Uint8List>(socket),
      label: 'fake event',
    );
    try {
      while (true) {
        final packet = await reader.readPacket();
        if (packet.type == PtpIpType.initEventRequest) {
          _send(socket, PtpIpType.initEventAck, const <int>[]);
          continue;
        }
        if (packet.type == PtpIpType.probeRequest) {
          _send(socket, PtpIpType.probeResponse, const <int>[]);
        }
      }
    } catch (_) {
      // The client closed the socket at the end of the test.
    }
  }

  void _handleOperation(
    Socket socket, {
    required int opcode,
    required int transaction,
    required List<int> params,
  }) {
    switch (opcode) {
      case PtpIpOperation.openSession:
        _response(socket, transaction, PtpIpResponse.ok);
        return;
      case PtpIpOperation.getStorageIds:
        final failure = storageIdsFailureCode;
        if (failure != null) {
          _response(socket, transaction, failure);
          return;
        }
        _dataIn(socket, transaction, _u32Array(const [0x00010001]));
        return;
      case PtpIpOperation.getStorageInfo:
        _dataIn(socket, transaction, _storageInfo());
        return;
      case PtpIpOperation.getObjectHandles:
        if (!nested) {
          _dataIn(socket, transaction, _u32Array(const [0x10, 0x11]));
        } else {
          final parent = params.length >= 3 ? params[2] : 0;
          _dataIn(
            socket,
            transaction,
            parent == 0x20
                ? _u32Array(const [0x21, 0x22])
                : _u32Array(const [0x20]),
          );
        }
        return;
      case PtpIpOperation.nikonObjectIndex:
        indexRequests++;
        if (!supportIndex) {
          _response(socket, transaction, PtpIpResponse.operationNotSupported);
          return;
        }
        _dataIn(socket, transaction, _indexPayload());
        return;
      case PtpIpOperation.getObjectInfo:
        objectInfoRequests++;
        final handle = params.isEmpty ? 0 : params.first;
        if (nested && handle == 0x20) {
          _dataIn(
            socket,
            transaction,
            _objectInfo(
              handle: handle,
              format: 0x3001,
              size: 0,
              filename: '100NIKON',
              thumbSize: 0,
              associationType: 1,
            ),
          );
        } else if (handle == 0x11 || handle == 0x22) {
          _dataIn(
            socket,
            transaction,
            _objectInfo(
              handle: handle,
              format: 0x3000,
              size: nefBytes.length,
              filename: 'DSC_0001.NEF',
              thumbSize: 0,
            ),
          );
        } else {
          _dataIn(
            socket,
            transaction,
            _objectInfo(
              handle: handle,
              format: 0x3801,
              size: jpegBytes.length,
              filename: 'DSC_0001.JPG',
              thumbSize: jpegBytes.length,
            ),
          );
        }
        return;
      case PtpIpOperation.getThumb:
        _dataIn(socket, transaction, jpegBytes);
        return;
      case PtpIpOperation.getPartialObject:
        partialRequests++;
        if (!supportPartial) {
          _response(socket, transaction, PtpIpResponse.operationNotSupported);
          return;
        }
        final refusal = partialRefusalCode;
        if (refusal != null) {
          _response(socket, transaction, refusal);
          return;
        }
        if (params.length < 3) {
          _response(socket, transaction, PtpIpResponse.parameterNotSupported);
          return;
        }
        final handle = params[0];
        final offset = params[1];
        final maxBytes = params[2];
        partialOffsets.add(offset);
        _serveRange(socket, transaction, handle, offset, maxBytes);
        return;
      case PtpIpOperation.nikonPartialRead:
        nikonReadRequests++;
        if (!supportNikonRead) {
          _response(socket, transaction, PtpIpResponse.operationNotSupported);
          return;
        }
        if (params.length < 4) {
          _response(socket, transaction, PtpIpResponse.parameterNotSupported);
          return;
        }
        final handle = params[0];
        final offset = params[1] + (params[2] << 32);
        final maxBytes = params[3];
        nikonOffsets.add(offset);
        _serveRange(socket, transaction, handle, offset, maxBytes);
        return;
      case PtpIpOperation.getObject:
        getObjectRequests++;
        _dataIn(socket, transaction, jpegBytes);
        return;
      default:
        _response(socket, transaction, PtpIpResponse.operationNotSupported);
        return;
    }
  }

  void _serveRange(
    Socket socket,
    int transaction,
    int handle,
    int offset,
    int maxBytes,
  ) {
    final source = handle == 0x11 || handle == 0x22 ? nefBytes : jpegBytes;
    if (offset >= source.length) {
      _dataIn(socket, transaction, const <int>[]);
      return;
    }
    final end = (offset + maxBytes).clamp(0, source.length);
    _dataIn(socket, transaction, source.sublist(offset, end));
  }

  List<int> _initAck() {
    final out = <int>[];
    writeU32(out, 1);
    out.addAll(List<int>.generate(16, (index) => index));
    // FriendlyName is a PTP string in a real ack: length byte then UTF-16.
    const cameraName = 'Nikon Z 8';
    out.add(cameraName.length);
    out.addAll(_utf16(cameraName));
    writeU32(out, 0x00010000);
    return out;
  }

  List<int> _u32Array(List<int> values) {
    final out = <int>[];
    writeU32(out, values.length);
    for (final value in values) {
      writeU32(out, value);
    }
    return out;
  }

  List<int> _indexPayload() {
    final out = <int>[];
    writeU32(out, 0); // preamble, value not used by the client
    writeU32(out, indexCount);
    if (indexCount == 2) {
      _indexEntry(out, 0x10, jpegBytes.length, 'DSC_0001.JPG');
      _indexEntry(out, 0x11, nefBytes.length, 'DSC_0001.NEF');
      return out;
    }
    for (var index = 0; index < indexCount; index++) {
      _indexEntry(
        out,
        0x100 + index,
        1000 + index,
        'DSC_${(index + 1).toString().padLeft(4, '0')}.JPG',
      );
    }
    return out;
  }

  void _indexEntry(List<int> out, int handle, int size, String name) {
    writeU32(out, handle);
    writeU32(out, size);
    // Nikon's index string: a length **without** the NUL, then length + 1
    // UTF-16LE units.
    out.add(name.length);
    for (final unit in name.codeUnits) {
      out.add(unit & 0xff);
      out.add((unit >> 8) & 0xff);
    }
    out.add(0);
    out.add(0);
    out.add(0); // empty secondary name
  }

  List<int> _storageInfo() {
    final out = <int>[];
    writeU16(out, 4);
    writeU16(out, 2);
    writeU16(out, 0);
    writeU64(out, 64 * 1024 * 1024 * 1024);
    writeU64(out, 32 * 1024 * 1024 * 1024);
    writeU32(out, 1000);
    _ptpString(out, 'SD Card');
    _ptpString(out, 'NIKON');
    return out;
  }

  List<int> _objectInfo({
    required int handle,
    required int format,
    required int size,
    required String filename,
    required int thumbSize,
    int associationType = 0,
  }) {
    final out = <int>[];
    writeU32(out, 0x00010001);
    writeU16(out, format);
    writeU16(out, 0);
    writeU32(out, size);
    writeU16(out, 0x3801);
    writeU32(out, thumbSize);
    writeU32(out, 160);
    writeU32(out, 120);
    writeU32(out, 6000);
    writeU32(out, 4000);
    writeU32(out, 24);
    writeU32(out, 0);
    writeU16(out, associationType);
    writeU32(out, 0);
    writeU32(out, handle);
    _ptpString(out, filename);
    _ptpString(out, '20261127T211500');
    _ptpString(out, '20261127T211500');
    _ptpString(out, '');
    return out;
  }

  void _ptpString(List<int> out, String value) {
    final units = value.codeUnits;
    out.add(units.length + 1);
    for (final unit in units) {
      out.add(unit & 0xff);
      out.add((unit >> 8) & 0xff);
    }
    out.add(0);
    out.add(0);
  }

  List<int> _utf16(String value) {
    final out = <int>[];
    for (final unit in value.codeUnits) {
      out.add(unit & 0xff);
      out.add((unit >> 8) & 0xff);
    }
    return out;
  }

  void _response(Socket socket, int transaction, int code) {
    final out = <int>[];
    writeU16(out, code);
    writeU32(out, transaction);
    _send(socket, PtpIpType.operationResponse, out);
  }

  void _dataIn(Socket socket, int transaction, List<int> data) {
    final start = <int>[];
    writeU32(start, transaction);
    writeU64(start, data.length);
    _send(socket, PtpIpType.startData, start);

    if (data.isEmpty) {
      final end = <int>[];
      writeU32(end, transaction);
      _send(socket, PtpIpType.endData, end);
    } else {
      final split = (data.length / 2).ceil();
      final first = data.sublist(0, split);
      final second = data.sublist(split);
      final firstPayload = <int>[];
      writeU32(firstPayload, transaction);
      firstPayload.addAll(first);
      _send(socket, PtpIpType.data, firstPayload);
      final endPayload = <int>[];
      writeU32(endPayload, transaction);
      endPayload.addAll(second);
      // EndData is type 11; 12 is Cancel, and the client treats an incoming 12
      // as a Nikon data fragment rather than an end marker.
      _send(socket, PtpIpType.endData, endPayload);
    }
    _response(socket, transaction, PtpIpResponse.ok);
  }

  void _send(Socket socket, int type, List<int> payload) {
    socket.add(buildPtpIpPacket(type, payload));
  }
}
