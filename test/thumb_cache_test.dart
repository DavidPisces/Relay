import 'dart:io';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/cache/thumb_cache_io.dart';
import 'package:iem_app/core/images/thumb_image.dart';

void main() {
  test('thumbnails round-trip through the file cache', () async {
    final directory = await Directory.systemTemp.createTemp('iem-thumb-cache');
    addTearDown(() => directory.delete(recursive: true));

    final cache = FileThumbCache(directory: directory);
    final bytes = Uint8List.fromList(List<int>.generate(2048, (i) => i % 251));

    expect(await cache.read('04_02_0001|JPEG_SM'), isNull);

    await cache.write('04_02_0001|JPEG_SM', bytes);
    expect(await cache.read('04_02_0001|JPEG_SM'), bytes);

    final files = directory.listSync().whereType<File>().toList(
      growable: false,
    );
    expect(files, hasLength(1));
    expect(files.single.path, endsWith('.jpg'));

    // A fresh cache instance must resolve the same file name after a restart.
    final reopened = FileThumbCache(directory: directory);
    expect(await reopened.read('04_02_0001|JPEG_SM'), bytes);
    expect(await reopened.read('05_02_9999|JPEG_SM'), isNull);
  });

  test('thumbnail request pool never exceeds its limit', () async {
    final pool = ThumbRequestPool(maxConcurrent: 3);
    final gate = Completer<void>();
    var active = 0;
    var peak = 0;

    final requests = [
      for (var i = 0; i < 7; i++)
        pool.run(() async {
          active++;
          if (active > peak) peak = active;
          await gate.future;
          active--;
        }),
    ];

    await Future<void>.delayed(Duration.zero);
    expect(peak, 3);
    expect(active, 3);

    gate.complete();
    await Future.wait(requests);
    expect(peak, 3);
    expect(active, 0);
  });

  test('disk key follows the photo, not the changing Sony URL token', () {
    const first = ThumbImage(
      url: 'http://camera/SM_A.JPG?token=1',
      cacheKey: '04_02_0001|JPEG_SM',
    );
    const renewedToken = ThumbImage(
      url: 'http://camera/SM_A.JPG?token=2',
      cacheKey: '04_02_0001|JPEG_SM',
    );

    // Same file on disk after the camera hands out a new token...
    expect(first.cacheKey, renewedToken.cacheKey);
    // ...while the in-memory provider still tracks the URL it was built for.
    expect(first, isNot(equals(renewedToken)));
  });

  test('grid providers are equal for the same photo and profile', () {
    final first = thumbImageFor(
      id: '04_02_0001',
      profile: 'JPEG_SM',
      url: 'http://camera/SM_A.JPG',
    );
    final same = thumbImageFor(
      id: '04_02_0001',
      profile: 'JPEG_SM',
      url: 'http://camera/SM_A.JPG',
    );
    final otherProfile = thumbImageFor(
      id: '04_02_0001',
      profile: 'JPEG_TN',
      url: 'http://camera/SM_A.JPG',
    );

    expect(first, equals(same));
    expect(first, isNot(equals(otherProfile)));
  });
}
