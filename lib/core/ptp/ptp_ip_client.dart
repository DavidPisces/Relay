import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../camera/camera_client.dart';
import '../dlna/dd.dart';
import '../dlna/models.dart';
import 'ptp_ip.dart';
import 'ptp_registry.dart';

/// A [CameraClient] backed by Nikon's PTP/IP transport.
///
/// The album layer still consumes [DlnaObject] values. Nikon objects are mapped
/// to that shape with `ptp://thumb/<handle>` and `ptp://object/<handle>` URLs;
/// the thumbnail and download layers dispatch on those URLs instead of making an
/// HTTP request to the camera.
class PtpIpClient implements CameraClient, PtpMediaSource {
  PtpIpClient(Uri endpoint)
    : host = endpoint.host,
      port = endpoint.hasPort && endpoint.port > 0 ? endpoint.port : 15740;

  final String host;
  final int port;

  final PtpIpSession _session = PtpIpSession();
  List<DlnaObject>? _storageContainers;
  final Map<String, List<DlnaObject>> _objectsByStorage = {};

  @override
  Future<DeviceDescription> connect() async {
    final cameraName = await _session.connect(host, port);
    final description = DeviceDescription(
      friendlyName: cameraName,
      udn: 'ptp://$host:$port',
      manufacturer: 'Nikon',
      modelName: cameraName,
      modelNumber: '',
      serialNumber: '',
      deviceType: 'urn:schemas-upnp-org:device:Basic:1',
      extra: const <String, String>{'transport': 'ptpip', 'port': '15740'},
      services: const <DdService>[],
    );
    PtpRegistry.activate(this);
    return description;
  }

  @override
  Future<List<DlnaObject>> browseAll(String objectId, {int limit = 500}) async {
    if (objectId.isEmpty || objectId == '0') {
      return _storages();
    }
    if (objectId.startsWith('storage:')) {
      return _objectsForStorage(objectId, limit);
    }
    return const <DlnaObject>[];
  }

  @override
  Future<void> ping() => _session.probe();

  /// Drops the storage/object caches so a pull-to-refresh sees new captures.
  void invalidate() {
    _storageContainers = null;
    _objectsByStorage.clear();
  }

  @override
  void close() {
    PtpRegistry.deactivate(this);
    unawaited(_session.close());
  }

  Future<List<DlnaObject>> _storages() async {
    final cached = _storageContainers;
    if (cached != null) return cached;
    final ids = await _session.getStorageIds();
    final containers = <DlnaObject>[];
    for (var index = 0; index < ids.length; index++) {
      final id = ids[index];
      PtpIpStorageInfo? info;
      try {
        info = await _session.getStorageInfo(id);
      } catch (_) {
        // A camera may reject GetStorageInfo for an empty slot; the storage ID
        // is still usable for GetObjectHandles.
      }
      final title = info?.title ?? '相机存储卡 ${index + 1}';
      containers.add(
        DlnaObject(
          kind: 'container',
          id: 'storage:${_hex32(id)}',
          parentId: '0',
          title: title,
          objectClass: 'object.container.storageFolder',
          childCount: null,
          res: const <DlnaRes>[],
        ),
      );
    }
    _storageContainers = List<DlnaObject>.unmodifiable(containers);
    return _storageContainers!;
  }

  Future<List<DlnaObject>> _objectsForStorage(
    String objectId,
    int limit,
  ) async {
    final cached = _objectsByStorage[objectId];
    if (cached != null) return cached.take(limit).toList(growable: false);

    final storageId = _parseStorageId(objectId);
    List<int> handles;
    try {
      handles = await _session.getObjectHandles(storageId);
    } catch (_) {
      // Some responders reject UINT32_MAX and use 0 for the storage root.
      handles = await _session.getObjectHandles(storageId, parentHandle: 0);
    }
    if (handles.isEmpty) {
      handles = await _session.getObjectHandles(storageId, parentHandle: 0);
    }

    final items = <DlnaObject>[];
    final pending = <int>[...handles.reversed];
    final visited = <int>{};
    final maxInspected = max(limit * 6, 2000);
    var inspected = 0;

    // Nikon stores photos inside DCIM/<folder> associations. Start with the
    // storage root and append children until the page budget is exhausted;
    // treating the first response as a flat photo list returns no images.
    for (
      var index = 0;
      index < pending.length && inspected < maxInspected;
      index++
    ) {
      final handle = pending[index];
      if (!visited.add(handle)) continue;
      inspected++;
      final PtpIpObjectInfo info;
      try {
        info = await _session.getObjectInfo(handle);
      } catch (_) {
        continue;
      }
      if (info.isAssociation) {
        try {
          final children = await _session.getObjectHandles(
            storageId,
            parentHandle: handle,
          );
          pending.addAll(
            children.reversed.where((child) => !visited.contains(child)),
          );
        } catch (_) {
          // A single unreadable folder must not hide the rest of the card.
        }
        continue;
      }
      if (!info.isImage) continue;
      items.add(_toDlnaObject(handle, storageId, info));
      if (items.length >= limit + 100) break;
    }

    items.sort((a, b) {
      final aDate = a.dateText ?? '';
      final bDate = b.dateText ?? '';
      final byDate = bDate.compareTo(aDate);
      if (byDate != 0) return byDate;
      return b.title.toLowerCase().compareTo(a.title.toLowerCase());
    });
    final result = List<DlnaObject>.unmodifiable(items);
    _objectsByStorage[objectId] = result;
    return result.take(limit).toList(growable: false);
  }

  DlnaObject _toDlnaObject(int handle, int storageId, PtpIpObjectInfo info) {
    final objectUrl = 'ptp://object/$handle';
    final thumbUrl = 'ptp://thumb/$handle';
    return DlnaObject(
      kind: 'item',
      id: 'ptp:${_hex32(handle)}',
      parentId: 'storage:${_hex32(storageId)}',
      title: info.filename.isEmpty
          ? 'DSC_${_hex32(handle)}.JPG'
          : info.filename,
      objectClass: info.isRaw
          ? 'object.item.imageItem.raw'
          : 'object.item.imageItem.photo',
      childCount: null,
      res: <DlnaRes>[
        DlnaRes(
          url: thumbUrl,
          protocolInfo: 'ptp-get:*:image/jpeg:DLNA.ORG_PN=JPEG_SM',
          size: info.thumbSize > 0 ? info.thumbSize : null,
        ),
        DlnaRes(
          url: objectUrl,
          protocolInfo: 'ptp-get:*:${info.mimeType}:*',
          size: info.size > 0 ? info.size : null,
        ),
      ],
      dateText: info.dateToken,
    );
  }

  int _parseStorageId(String objectId) {
    final raw = objectId.substring('storage:'.length);
    return int.tryParse(raw.replaceFirst('0x', ''), radix: 16) ?? 0;
  }

  static String _hex32(int value) =>
      '0x${value.toRadixString(16).padLeft(8, '0').toUpperCase()}';

  @override
  Future<Uint8List> fetchThumbnail(int handle) => _session.getThumb(handle);

  @override
  Future<Uint8List> fetchObjectBytes(int handle, {int? maxBytes}) {
    return _session.getObjectBytes(
      handle,
      maxBytes: maxBytes ?? 32 * 1024 * 1024,
    );
  }

  @override
  Future<void> downloadObject(
    int handle,
    String filePath, {
    int? size,
    void Function(int received, int? total)? onProgress,
    bool Function()? isCanceled,
  }) {
    return _session.downloadObject(
      handle,
      filePath,
      size: size,
      onProgress: onProgress,
      isCanceled: isCanceled,
    );
  }
}

/// The socket-level PTP/IP session.
///
/// Command transactions are serialized. The event socket has exactly one
/// reader; it answers camera probes and completes the client's probe wait.
class PtpIpSession {
  Socket? _command;
  Socket? _event;
  PtpIpPacketReader? _commandReader;
  PtpIpPacketReader? _eventReader;
  Future<void>? _eventLoop;
  final _AsyncLock _commandLock = _AsyncLock();
  Completer<void>? _probeCompleter;
  Object? _eventError;
  bool _closed = false;
  int _transactionId = 1;

  static const Duration _handshakeTimeout = Duration(seconds: 12);
  static const Duration _commandTimeout = Duration(seconds: 12);
  static const Duration _dataTimeout = Duration(seconds: 60);

  bool get isConnected =>
      !_closed && _command != null && _event != null && _eventError == null;

  Future<String> connect(String host, int port) async {
    if (host.trim().isEmpty) throw const PtpIpException('相机 IP 地址为空');
    _closed = false;
    _eventError = null;
    _transactionId = 1;
    try {
      final command = await Socket.connect(
        host,
        port,
        timeout: _handshakeTimeout,
      );
      command.setOption(SocketOption.tcpNoDelay, true);
      _command = command;
      _commandReader = PtpIpPacketReader(
        StreamIterator<Uint8List>(command),
        label: 'PTP/IP command',
      );

      final guid = _randomGuid();
      final initPayload = <int>[
        ...guid,
        ..._utf16('Relay'),
        0,
        0,
        ..._u32Bytes(0x00010000),
      ];
      await _send(command, PtpIpType.initCommandRequest, initPayload);
      final ack = await _readWithTimeout(
        _commandReader!,
        _handshakeTimeout,
        '等待 PTP/IP 握手',
      );
      if (ack.type != PtpIpType.initCommandAck || ack.payload.length < 4) {
        throw const PtpIpException('相机返回了无效的 PTP/IP 握手响应');
      }
      final connectionNumber = readU32(ack.payload, 0);
      final cameraName = ack.payload.length > 20
          ? _decodeUtf16(ack.payload, 20)
          : 'PTP/IP Camera';

      final event = await Socket.connect(
        host,
        port,
        timeout: _handshakeTimeout,
      );
      event.setOption(SocketOption.tcpNoDelay, true);
      _event = event;
      _eventReader = PtpIpPacketReader(
        StreamIterator<Uint8List>(event),
        label: 'PTP/IP event',
      );
      await _send(
        event,
        PtpIpType.initEventRequest,
        _u32Bytes(connectionNumber),
      );
      final eventAck = await _readWithTimeout(
        _eventReader!,
        _handshakeTimeout,
        '等待 PTP/IP 事件握手',
      );
      if (eventAck.type != PtpIpType.initEventAck) {
        throw const PtpIpException('相机拒绝了 PTP/IP 事件通道');
      }

      _eventLoop = _runEventLoop();
      await _openSession();
      return cameraName.trim().isEmpty ? 'PTP/IP Camera' : cameraName.trim();
    } catch (error) {
      await close();
      if (error is PtpIpException) rethrow;
      if (error is SocketException) {
        throw PtpIpException('无法连接相机 PTP/IP（$host:$port）：${error.message}');
      }
      throw PtpIpException('PTP/IP 连接失败：$error');
    }
  }

  Future<void> _openSession() async {
    await _commandLock.synchronized(() async {
      await _sendRequest(
        opcode: PtpIpOperation.openSession,
        transaction: 0,
        params: const <int>[1],
        dataPhase: 1,
      );
      final response = await _readWithTimeout(
        _commandReader!,
        _commandTimeout,
        '等待 OpenSession',
      );
      _checkResponse(response, 0, expectOk: true);
    });
    _transactionId = 1;
  }

  Future<void> _runEventLoop() async {
    final reader = _eventReader;
    if (reader == null) return;
    try {
      while (!_closed) {
        final packet = await reader.readPacket();
        switch (packet.type) {
          case PtpIpType.probeRequest:
            final event = _event;
            if (event != null) {
              await _send(event, PtpIpType.probeResponse, const <int>[]);
            }
            break;
          case PtpIpType.probeResponse:
            final completer = _probeCompleter;
            _probeCompleter = null;
            if (completer != null && !completer.isCompleted) {
              completer.complete();
            }
            break;
          case PtpIpType.event:
            // ObjectAdded/DevicePropChanged are not required for the first
            // transfer milestone; the album re-enumerates explicitly.
            break;
        }
      }
    } catch (error) {
      if (_closed) return;
      _eventError = error;
      final completer = _probeCompleter;
      _probeCompleter = null;
      if (completer != null && !completer.isCompleted) {
        completer.completeError(const PtpIpException('PTP/IP 事件通道已断开'));
      }
    }
  }

  Future<void> probe({Duration timeout = const Duration(seconds: 3)}) async {
    final event = _event;
    final error = _eventError;
    if (event == null || _closed) {
      throw const PtpIpException('PTP/IP 尚未连接');
    }
    if (error != null) {
      throw const PtpIpException('PTP/IP 事件通道已断开');
    }
    final completer = Completer<void>();
    _probeCompleter = completer;
    try {
      await _send(event, PtpIpType.probeRequest, const <int>[]);
      await completer.future.timeout(timeout);
    } on TimeoutException {
      throw const PtpIpException('PTP/IP 心跳超时');
    } finally {
      if (identical(_probeCompleter, completer)) _probeCompleter = null;
    }
  }

  Future<List<int>> getStorageIds() async {
    final data = await dataRequest(PtpIpOperation.getStorageIds, const <int>[]);
    return parseU32Array(data);
  }

  Future<PtpIpStorageInfo> getStorageInfo(int storageId) async {
    final data = await dataRequest(PtpIpOperation.getStorageInfo, <int>[
      storageId,
    ]);
    return parsePtpIpStorageInfo(storageId, data);
  }

  Future<List<int>> getObjectHandles(
    int storageId, {
    int parentHandle = 0xffffffff,
  }) async {
    final data = await dataRequest(PtpIpOperation.getObjectHandles, <int>[
      storageId,
      0,
      parentHandle,
    ]);
    return parseU32Array(data);
  }

  Future<PtpIpObjectInfo> getObjectInfo(int handle) async {
    final data = await dataRequest(PtpIpOperation.getObjectInfo, <int>[handle]);
    return parsePtpIpObjectInfo(data);
  }

  Future<Uint8List> getThumb(int handle) {
    return dataRequest(PtpIpOperation.getThumb, <int>[
      handle,
    ], maxBytes: 8 * 1024 * 1024);
  }

  Future<Uint8List> getPartialObject(int handle, int offset, int maxBytes) {
    return dataRequest(
      PtpIpOperation.getPartialObject,
      <int>[handle, offset & 0xffffffff, (offset >> 32) & 0xffffffff, maxBytes],
      maxBytes: maxBytes + 4096,
      timeout: _dataTimeout,
    );
  }

  Future<Uint8List> getObjectBytes(int handle, {required int maxBytes}) async {
    try {
      final builder = BytesBuilder(copy: false);
      var offset = 0;
      while (offset < maxBytes) {
        final chunk = await getPartialObject(
          handle,
          offset,
          min(4 * 1024 * 1024, maxBytes - offset),
        );
        if (chunk.isEmpty) break;
        builder.add(chunk);
        offset += chunk.length;
      }
      if (builder.length > 0) return builder.takeBytes();
    } on PtpIpResponseException catch (error) {
      if (!error.isUnsupported) rethrow;
    }
    return dataRequest(
      PtpIpOperation.getObject,
      <int>[handle],
      maxBytes: maxBytes,
      timeout: _dataTimeout,
    );
  }

  Future<void> downloadObject(
    int handle,
    String filePath, {
    int? size,
    void Function(int received, int? total)? onProgress,
    bool Function()? isCanceled,
  }) async {
    final total = size ?? (await getObjectInfo(handle)).size;
    if (total <= 0) {
      throw const PtpIpException('相机没有返回文件大小');
    }
    final file = File(filePath);
    final sink = file.openWrite();
    var offset = 0;
    var usePartial = true;
    try {
      while (offset < total) {
        if (isCanceled?.call() ?? false) {
          throw const PtpIpCanceledException();
        }
        if (usePartial) {
          try {
            final remaining = total - offset;
            final chunk = await getPartialObject(
              handle,
              offset,
              min(4 * 1024 * 1024, remaining),
            );
            if (chunk.isEmpty) break;
            sink.add(chunk);
            offset += chunk.length;
            onProgress?.call(offset, total);
            continue;
          } on PtpIpResponseException catch (error) {
            if (error.isUnsupported) {
              usePartial = false;
              continue;
            }
            if (error.isDeviceBusy) {
              await _retryBusy(isCanceled: isCanceled);
              continue;
            }
            rethrow;
          }
        }

        var received = offset;
        try {
          final code = await _dataIn(
            PtpIpOperation.getObject,
            <int>[handle],
            timeout: const Duration(minutes: 3),
            maxBytes: total + 1024,
            onData: (data) {
              if (isCanceled?.call() ?? false) {
                throw const PtpIpCanceledException();
              }
              received += data.length;
              if (received > total) {
                throw const PtpIpException('相机返回的数据超过文件大小');
              }
              sink.add(data);
              onProgress?.call(received, total);
            },
          );
          if (code != PtpIpResponse.ok) {
            throw PtpIpResponseException(code);
          }
          offset = received;
          break;
        } on PtpIpResponseException catch (error) {
          // Only retry when the camera rejected the request before sending
          // bytes; a partially written object cannot be restarted safely.
          if (error.isDeviceBusy && received == offset) {
            await _retryBusy(isCanceled: isCanceled);
            continue;
          }
          rethrow;
        }
      }
      await sink.flush();
      await sink.close();
      if (offset != total) {
        throw PtpIpException('下载不完整：$offset / $total 字节');
      }
    } on PtpIpCanceledException {
      try {
        await sink.close();
      } catch (_) {}
      if (await file.exists()) await file.delete();
      await close();
      rethrow;
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {}
      if (await file.exists()) await file.delete();
      rethrow;
    }
  }

  Future<void> _retryBusy({bool Function()? isCanceled}) async {
    final deadline = DateTime.now().add(const Duration(seconds: 20));
    var delay = 300;
    while (DateTime.now().isBefore(deadline)) {
      if (isCanceled?.call() ?? false) {
        throw const PtpIpCanceledException();
      }
      await Future<void>.delayed(Duration(milliseconds: delay));
      delay = min(delay * 2, 4000);
    }
  }

  Future<int> commandRequest(int opcode, List<int> params, {int? transaction}) {
    return _commandLock.synchronized(() async {
      final tx = transaction ?? _nextTransaction();
      await _sendRequest(
        opcode: opcode,
        transaction: tx,
        params: params,
        dataPhase: 1,
      );
      final response = await _readWithTimeout(
        _commandReader!,
        _commandTimeout,
        '等待 PTP 响应',
      );
      return _checkResponse(response, tx);
    });
  }

  Future<Uint8List> dataRequest(
    int opcode,
    List<int> params, {
    int maxBytes = 32 * 1024 * 1024,
    Duration timeout = _commandTimeout,
  }) async {
    final builder = BytesBuilder(copy: false);
    final code = await _dataIn(
      opcode,
      params,
      timeout: timeout,
      maxBytes: maxBytes,
      onData: builder.add,
    );
    if (code != PtpIpResponse.ok) {
      throw PtpIpResponseException(code);
    }
    return builder.takeBytes();
  }

  Future<int> _dataIn(
    int opcode,
    List<int> params, {
    required FutureOr<void> Function(Uint8List data) onData,
    required int maxBytes,
    required Duration timeout,
  }) {
    return _commandLock.synchronized(() async {
      final tx = _nextTransaction();
      await _sendRequest(
        opcode: opcode,
        transaction: tx,
        params: params,
        dataPhase: 1,
      );
      final first = await _readWithTimeout(
        _commandReader!,
        timeout,
        '等待 PTP 数据阶段',
      );
      if (first.type == PtpIpType.operationResponse) {
        return _checkResponse(first, tx);
      }
      if (first.type != PtpIpType.startData || first.payload.length < 12) {
        throw const PtpIpException('相机返回了无效的 PTP 数据阶段');
      }
      final startTx = readU32(first.payload, 0);
      if (startTx != tx) {
        throw PtpIpException('PTP 数据事务不匹配：$startTx / $tx');
      }
      final declared = readU64(first.payload, 4);
      var received = 0;
      while (true) {
        final packet = await _readWithTimeout(
          _commandReader!,
          timeout,
          '等待 PTP 数据',
        );
        if (packet.type == PtpIpType.data || packet.type == PtpIpType.endData) {
          final data = packet.payload.length > 4
              ? packet.payload.sublist(4)
              : Uint8List(0);
          received += data.length;
          if (received > maxBytes) {
            throw const PtpIpException('相机返回的数据超过安全上限');
          }
          await onData(data);
          if (packet.type == PtpIpType.endData) break;
          continue;
        }
        if (packet.type == PtpIpType.operationResponse) {
          return _checkResponse(packet, tx);
        }
        throw PtpIpException('PTP 数据阶段收到未知包：${packet.type}');
      }

      final response = await _readWithTimeout(
        _commandReader!,
        timeout,
        '等待 PTP 响应',
      );
      final code = _checkResponse(response, tx);
      if (code == PtpIpResponse.ok &&
          declared != 0xffffffffffffffff &&
          received != declared) {
        throw PtpIpException('PTP 数据长度不一致：$received / $declared');
      }
      return code;
    });
  }

  Future<void> _sendRequest({
    required int opcode,
    required int transaction,
    required List<int> params,
    required int dataPhase,
  }) async {
    final payload = <int>[];
    writeU32(payload, dataPhase);
    writeU16(payload, opcode);
    writeU32(payload, transaction);
    for (final param in params) {
      writeU32(payload, param);
    }
    final command = _command;
    if (command == null) throw const PtpIpException('PTP/IP 尚未连接');
    await _send(command, PtpIpType.operationRequest, payload);
  }

  int _checkResponse(
    PtpIpPacket packet,
    int transaction, {
    bool expectOk = false,
  }) {
    if (packet.type != PtpIpType.operationResponse ||
        packet.payload.length < 6) {
      throw const PtpIpException('相机返回了无效的 PTP 响应');
    }
    final code = readU16(packet.payload, 0);
    final responseTx = readU32(packet.payload, 2);
    if (responseTx != transaction) {
      throw PtpIpException('PTP 事务不匹配：$responseTx / $transaction');
    }
    if (expectOk && code != PtpIpResponse.ok) {
      throw PtpIpResponseException(code);
    }
    return code;
  }

  int _nextTransaction() {
    final value = _transactionId;
    _transactionId = (_transactionId + 1) & 0xffffffff;
    if (_transactionId == 0) _transactionId = 1;
    return value;
  }

  Future<PtpIpPacket> _readWithTimeout(
    PtpIpPacketReader reader,
    Duration timeout,
    String label,
  ) {
    final future = reader.readPacket();
    // The timeout branch leaves the socket read pending; attach a no-op
    // handler so a later socket error is not reported as unhandled.
    unawaited(future.then<void>((_) {}, onError: (_) {}));
    return future.timeout(
      timeout,
      onTimeout: () {
        unawaited(close());
        throw PtpIpException('$label超时');
      },
    );
  }

  Future<void> _send(Socket socket, int type, List<int> payload) async {
    socket.add(buildPtpIpPacket(type, payload));
    await socket.flush();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final probe = _probeCompleter;
    _probeCompleter = null;
    if (probe != null && !probe.isCompleted) {
      probe.completeError(const PtpIpException('PTP/IP 连接已关闭'));
    }
    final eventReader = _eventReader;
    final commandReader = _commandReader;
    _eventReader = null;
    _commandReader = null;
    await eventReader?.cancel();
    await commandReader?.cancel();
    final event = _event;
    final command = _command;
    _event = null;
    _command = null;
    try {
      await event?.close();
    } catch (_) {}
    try {
      await command?.close();
    } catch (_) {}
    await _eventLoop;
  }

  static List<int> _randomGuid() {
    final random = Random.secure();
    return List<int>.generate(16, (_) => random.nextInt(256));
  }

  static List<int> _u32Bytes(int value) {
    final bytes = Uint8List(4);
    ByteData.sublistView(bytes).setUint32(0, value, Endian.little);
    return bytes;
  }

  static List<int> _utf16(String value) {
    final units = <int>[];
    for (final unit in value.codeUnits) {
      units.add(unit & 0xff);
      units.add((unit >> 8) & 0xff);
    }
    return units;
  }

  static String _decodeUtf16(Uint8List data, int offset) {
    final units = <int>[];
    for (var index = offset; index + 1 < data.length; index += 2) {
      final unit = data[index] | (data[index + 1] << 8);
      if (unit == 0) break;
      units.add(unit);
    }
    return String.fromCharCodes(units);
  }
}

class _AsyncLock {
  Future<void> _tail = Future<void>.value();

  Future<T> synchronized<T>(Future<T> Function() action) {
    final result = _tail.then((_) => action());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }
}
