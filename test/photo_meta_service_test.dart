import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/cache/thumb_cache_base.dart';
import 'package:iem_app/core/exif/photo_meta_service.dart';

class _MemoryThumbCache implements ThumbCache {
  _MemoryThumbCache([Map<String, Uint8List>? entries])
    : entries = entries ?? <String, Uint8List>{};

  final Map<String, Uint8List> entries;

  @override
  Future<Uint8List?> read(String key) async => entries[key];

  @override
  Future<void> write(String key, Uint8List bytes) async {
    entries[key] = bytes;
  }
}

Uint8List _preview() => File('test/fixtures/DSC03235_sm.jpg').readAsBytesSync();

void main() {
  test('reads a preview once and remembers the result', () async {
    final cache = _MemoryThumbCache();
    var loads = 0;
    final service = PhotoMetaService(
      cache: cache,
      loader: (key, url) async {
        loads++;
        return _preview();
      },
    );
    addTearDown(service.dispose);

    final exif = await service.ensure(
      key: 'item-DSC03235.JPG|JPEG_SM',
      url: 'http://camera/SM_DSC03235.JPG',
    );
    expect(exif?.iso, 400);
    expect(exif?.lensModel, 'E PZ 16-50mm F3.5-5.6 OSS');
    expect(service.isKnown('item-DSC03235.JPG|JPEG_SM'), isTrue);
    expect(loads, 1);
    // The download is persisted so the image pipeline can reuse it.
    expect(cache.entries['item-DSC03235.JPG|JPEG_SM'], isNotNull);

    // A second rebuild is a memory hit, not another request.
    await service.ensure(
      key: 'item-DSC03235.JPG|JPEG_SM',
      url: 'http://camera/SM_DSC03235.JPG',
    );
    expect(loads, 1);
  });

  test('a warm disk cache skips the camera entirely', () async {
    final cache = _MemoryThumbCache({'item-A|JPEG_SM': _preview()});
    var loads = 0;
    final service = PhotoMetaService(
      cache: cache,
      loader: (key, url) async {
        loads++;
        return null;
      },
    );
    addTearDown(service.dispose);

    final exif = await service.ensure(key: 'item-A|JPEG_SM', url: 'x');
    expect(exif?.iso, 400);
    expect(loads, 0);
  });

  test('a failed or EXIF-less preview is cached as no metadata', () async {
    var loads = 0;
    final service = PhotoMetaService(
      cache: _MemoryThumbCache(),
      loader: (key, url) async {
        loads++;
        throw const SocketException('camera went away');
      },
    );
    addTearDown(service.dispose);

    expect(await service.ensure(key: 'item-B|JPEG_SM', url: 'x'), isNull);
    expect(service.isKnown('item-B|JPEG_SM'), isTrue);
    expect(await service.ensure(key: 'item-B|JPEG_SM', url: 'x'), isNull);
    expect(loads, 1);

    // Valid JPEG bytes with no APP1 segment also resolve to null once.
    final plain = PhotoMetaService(
      cache: _MemoryThumbCache(),
      loader: (key, url) async => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xD9]),
    );
    addTearDown(plain.dispose);
    expect(await plain.ensure(key: 'item-C|JPEG_SM', url: 'x'), isNull);
    expect(plain.isKnown('item-C|JPEG_SM'), isTrue);
  });
}
