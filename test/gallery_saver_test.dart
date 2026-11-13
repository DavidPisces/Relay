import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/storage/gallery_saver_base.dart';
import 'package:iem_app/core/storage/gallery_saver_io.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(galleryChannelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  group('MethodChannelGallerySaver', () {
    test('forwards the save request and parses the native result', () async {
      MethodCall? received;
      messenger.setMockMethodCallHandler(channel, (call) async {
        received = call;
        return <String, Object?>{
          'uri': 'content://media/external/images/media/42',
          'displayPath': '相册/Relay/DSC0001.JPG',
        };
      });

      final saved = await const MethodChannelGallerySaver().saveImage(
        sourcePath: '/tmp/DSC0001.JPG',
        fileName: 'DSC0001.JPG',
      );

      expect(received?.method, 'saveImage');
      expect(received?.arguments, <String, Object?>{
        'sourcePath': '/tmp/DSC0001.JPG',
        'fileName': 'DSC0001.JPG',
        'album': 'Relay',
      });
      expect(saved.uri, 'content://media/external/images/media/42');
      expect(saved.displayPath, '相册/Relay/DSC0001.JPG');
    });

    test('maps permission errors to a user-facing gallery error', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'permission_denied', message: 'no');
      });

      await expectLater(
        const MethodChannelGallerySaver().saveImage(
          sourcePath: '/tmp/DSC0001.JPG',
          fileName: 'DSC0001.JPG',
        ),
        throwsA(
          isA<GallerySaveException>()
              .having(
                (error) => error.permissionDenied,
                'permissionDenied',
                true,
              )
              .having((error) => error.message, 'message', contains('系统设置')),
        ),
      );
    });

    test('maps a missing native implementation to unsupported', () async {
      messenger.setMockMethodCallHandler(channel, null);

      await expectLater(
        const MethodChannelGallerySaver().saveImage(
          sourcePath: '/tmp/DSC0001.JPG',
          fileName: 'DSC0001.JPG',
        ),
        throwsA(
          isA<GallerySaveException>().having(
            (error) => error.message,
            'message',
            contains('不支持'),
          ),
        ),
      );
    });
  });

  group('PicturesFolderGallerySaver', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('iem_gallery_test_');
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    test('copies into ~/Pictures/<album> and keeps the file name', () async {
      final source = File('${temp.path}/source.JPG');
      final bytes = Uint8List.fromList(
        List<int>.generate(1024, (index) => index % 256),
      );
      await source.writeAsBytes(bytes);

      final saved = await PicturesFolderGallerySaver(
        homeDirectory: temp.path,
      ).saveImage(sourcePath: source.path, fileName: 'DSC0001.JPG');

      expect(saved.displayPath, '图片/Relay/DSC0001.JPG');
      final target = File('${temp.path}/Pictures/Relay/DSC0001.JPG');
      expect(await target.readAsBytes(), bytes);
      expect(saved.uri, target.uri.toString());
    });

    test('does not overwrite an existing photo', () async {
      final source = File('${temp.path}/source.JPG');
      await source.writeAsBytes([1, 2, 3]);
      final saver = PicturesFolderGallerySaver(homeDirectory: temp.path);

      final first = await saver.saveImage(
        sourcePath: source.path,
        fileName: 'SAME.JPG',
      );
      final second = await saver.saveImage(
        sourcePath: source.path,
        fileName: 'SAME.JPG',
      );

      expect(first.displayPath, '图片/Relay/SAME.JPG');
      expect(second.displayPath, '图片/Relay/SAME-1.JPG');
    });
  });
}
