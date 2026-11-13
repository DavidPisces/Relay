import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/dlna/models.dart';
import 'package:iem_app/core/storage/gallery_saver_base.dart';
import 'package:iem_app/core/storage/photo_downloader_base.dart';
import 'package:iem_app/core/storage/photo_downloader_io.dart';

class _FakeGallerySaver implements GallerySaver {
  final saves = <_SavedFile>[];
  GallerySaveException? failure;

  @override
  Future<SavedPhoto> saveImage({
    required String sourcePath,
    required String fileName,
    String album = 'Relay',
  }) async {
    final bytes = await File(sourcePath).readAsBytes();
    if (failure != null) throw failure!;
    saves.add(_SavedFile(fileName, album, bytes));
    return SavedPhoto(
      uri: 'gallery://$fileName',
      displayPath: '相册/$album/$fileName',
    );
  }
}

class _SavedFile {
  const _SavedFile(this.fileName, this.album, this.bytes);

  final String fileName;
  final String album;
  final Uint8List bytes;
}

void main() {
  late HttpServer server;
  late Directory temp;
  late Uint8List payload;

  setUp(() async {
    payload = Uint8List.fromList(
      List<int>.generate(256 * 1024, (index) => index % 251),
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    unawaited(
      server.forEach((request) async {
        final response = request.response;
        try {
          if (request.uri.path == '/photo.jpg') {
            response.headers.contentType = ContentType('image', 'jpeg');
            response.contentLength = payload.length;
            for (var offset = 0; offset < payload.length; offset += 64 * 1024) {
              final end = (offset + 64 * 1024).clamp(0, payload.length);
              response.add(payload.sublist(offset, end));
              await response.flush();
              await Future<void>.delayed(const Duration(milliseconds: 90));
            }
          } else {
            response.statusCode = 404;
          }
        } catch (_) {
          // The client may cancel mid-transfer; the test asserts cleanup.
        } finally {
          try {
            await response.close();
          } catch (_) {}
        }
      }),
    );
    temp = await Directory.systemTemp.createTemp('iem_download_test_');
  });

  tearDown(() async {
    await server.close(force: true);
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test(
    'downloads on a worker isolate, reports progress and publishes to album',
    () async {
      final gallery = _FakeGallerySaver();
      final downloader = IoPhotoDownloader(
        temporaryDirectoryProvider: () async => temp,
        gallerySaver: gallery,
      );
      addTearDown(downloader.dispose);
      final progress = <int>[];

      final result = await downloader.download(
        DlnaRes(
          url: 'http://127.0.0.1:${server.port}/photo.jpg',
          protocolInfo: 'http-get:*:image/jpeg:*',
          size: payload.length,
        ),
        fileName: 'DSC0001.JPG',
        profile: 'ORG',
        onProgress: (received, total) {
          expect(total, payload.length);
          progress.add(received);
        },
      );

      expect(result.displayPath, '相册/Relay/DSC0001.JPG');
      expect(result.path, 'gallery://DSC0001.JPG');
      expect(result.bytes, payload.length);
      expect(result.profile, 'ORG');
      expect(result.fileName, 'DSC0001.JPG');
      expect(gallery.saves, hasLength(1));
      expect(gallery.saves.single.fileName, 'DSC0001.JPG');
      expect(gallery.saves.single.album, 'Relay');
      expect(gallery.saves.single.bytes, payload);
      expect(progress, isNotEmpty);
      expect(await _stagingEntries(temp), isEmpty);
    },
  );

  test(
    'parallel downloads of the same name publish independent copies',
    () async {
      final gallery = _FakeGallerySaver();
      final downloader = IoPhotoDownloader(
        temporaryDirectoryProvider: () async => temp,
        gallerySaver: gallery,
      );
      addTearDown(downloader.dispose);
      final res = DlnaRes(
        url: 'http://127.0.0.1:${server.port}/photo.jpg',
        protocolInfo: 'http-get:*:image/jpeg:*',
        size: payload.length,
      );

      final results = await Future.wait([
        downloader.download(res, fileName: 'SAME.JPG', profile: 'ORG'),
        downloader.download(res, fileName: 'SAME.JPG', profile: 'ORG'),
      ]);

      expect(results.map((result) => result.fileName).toSet(), {'SAME.JPG'});
      expect(gallery.saves, hasLength(2));
      for (final save in gallery.saves) {
        expect(save.fileName, 'SAME.JPG');
        expect(save.bytes, payload);
      }
      expect(await _stagingEntries(temp), isEmpty);
    },
  );

  test('cancellation aborts the worker isolate and cleans staging', () async {
    final gallery = _FakeGallerySaver();
    final downloader = IoPhotoDownloader(
      temporaryDirectoryProvider: () async => temp,
      gallerySaver: gallery,
    );
    addTearDown(downloader.dispose);
    final cancellation = DownloadCancellation();

    final future = downloader.download(
      DlnaRes(
        url: 'http://127.0.0.1:${server.port}/photo.jpg',
        protocolInfo: 'http-get:*:image/jpeg:*',
        size: payload.length,
      ),
      fileName: 'DSC0003.JPG',
      profile: 'ORG',
      cancellation: cancellation,
    );
    await Future<void>.delayed(const Duration(milliseconds: 120));
    cancellation.cancel();

    await expectLater(future, throwsA(isA<DownloadCanceledException>()));
    expect(gallery.saves, isEmpty);
    expect(await _stagingEntries(temp), isEmpty);
  });

  test('http failures leave nothing in the gallery or staging area', () async {
    final gallery = _FakeGallerySaver();
    final downloader = IoPhotoDownloader(
      temporaryDirectoryProvider: () async => temp,
      gallerySaver: gallery,
    );
    addTearDown(downloader.dispose);

    await expectLater(
      downloader.download(
        DlnaRes(
          url: 'http://127.0.0.1:${server.port}/missing.jpg',
          protocolInfo: 'http-get:*:image/jpeg:*',
        ),
        fileName: 'MISSING.JPG',
        profile: 'ORG',
      ),
      throwsA(isA<PhotoDownloadException>()),
    );

    expect(gallery.saves, isEmpty);
    expect(await _stagingEntries(temp), isEmpty);
  });

  test(
    'gallery failures surface the permission message and clean up',
    () async {
      final gallery = _FakeGallerySaver()
        ..failure = const GallerySaveException(
          '没有相册写入权限，请在系统设置中允许「Relay」访问照片。',
          permissionDenied: true,
        );
      final downloader = IoPhotoDownloader(
        temporaryDirectoryProvider: () async => temp,
        gallerySaver: gallery,
      );
      addTearDown(downloader.dispose);

      await expectLater(
        downloader.download(
          DlnaRes(
            url: 'http://127.0.0.1:${server.port}/photo.jpg',
            protocolInfo: 'http-get:*:image/jpeg:*',
            size: payload.length,
          ),
          fileName: 'DSC0002.JPG',
          profile: 'ORG',
        ),
        throwsA(
          isA<PhotoDownloadException>().having(
            (error) => error.message,
            'message',
            contains('没有相册写入权限'),
          ),
        ),
      );

      expect(await _stagingEntries(temp), isEmpty);
    },
  );
}

/// Lists files left under the downloader's staging root, ignoring the root
/// directory itself.
Future<List<FileSystemEntity>> _stagingEntries(Directory temp) async {
  final root = Directory('${temp.path}${Platform.pathSeparator}iem_photos');
  if (!await root.exists()) return const [];
  return root.list().toList();
}
