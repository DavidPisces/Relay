import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/dlna/models.dart';
import 'package:iem_app/core/storage/background_photo_downloader.dart';
import 'package:iem_app/core/storage/photo_downloader_base.dart';

import 'test_helpers.dart';

DlnaRes _photoRes() => const DlnaRes(
  url: 'http://camera/ORG_DSC03233.JPG',
  protocolInfo: 'http-get:*:image/jpeg:*',
  size: 6356992,
  resolution: '6000x4000',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel(backgroundDownloadChannelName);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return null;
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  Future<void> sendNativeEvent(String method, Map<String, Object?> arguments) {
    return messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec().encodeMethodCall(
        MethodCall(method, arguments),
      ),
      null,
    );
  }

  test(
    'enqueues on iOS and resolves from native progress/result events',
    () async {
      final downloader = IosBackgroundPhotoDownloader();
      final progress = <({int received, int? total})>[];

      final future = downloader.download(
        _photoRes(),
        fileName: 'DSC03233.JPG',
        profile: 'ORG',
        onProgress: (received, total) {
          progress.add((received: received, total: total));
        },
      );
      await Future<void>.delayed(Duration.zero);

      expect(calls, hasLength(1));
      expect(calls.single.method, 'enqueue');
      final taskId = (calls.single.arguments as Map)['taskId'] as String;
      expect(taskId, startsWith('ios-'));
      expect(calls.single.arguments, {
        'taskId': taskId,
        'url': 'http://camera/ORG_DSC03233.JPG',
        'fileName': 'DSC03233.JPG',
        'profile': 'ORG',
      });

      await sendNativeEvent('onProgress', {
        'taskId': taskId,
        'received': 1024,
        'total': 4096,
      });
      await sendNativeEvent('onProgress', {
        'taskId': taskId,
        'received': 2048,
        'total': 0,
      });

      expect(progress, [
        (received: 1024, total: 4096),
        (received: 2048, total: null),
      ]);

      await sendNativeEvent('onResult', {
        'taskId': taskId,
        'ok': true,
        'path': 'ph://asset-id',
        'displayPath': '照片/DSC03233.JPG',
        'bytes': 4096,
        'fileName': 'DSC03233.JPG',
        'profile': 'ORG',
      });

      final result = await future;
      expect(result.path, 'ph://asset-id');
      expect(result.displayPath, '照片/DSC03233.JPG');
      expect(result.bytes, 4096);
      expect(result.fileName, 'DSC03233.JPG');
      expect(result.profile, 'ORG');
    },
  );

  test('native failure becomes a user-facing photo error', () async {
    final downloader = IosBackgroundPhotoDownloader();
    final future = downloader.download(
      _photoRes(),
      fileName: 'DSC03233.JPG',
      profile: 'ORG',
    );
    await Future<void>.delayed(Duration.zero);

    final taskId = ((calls.single.arguments as Map)['taskId'] as String);
    final expectation = expectLater(
      future,
      throwsA(
        isA<PhotoDownloadException>().having(
          (error) => error.message,
          'message',
          '下载中断，请确认相机 Wi-Fi 仍然连接。',
        ),
      ),
    );
    await sendNativeEvent('onResult', {
      'taskId': taskId,
      'ok': false,
      'message': '下载中断，请确认相机 Wi-Fi 仍然连接。',
    });
    await expectation;
  });

  test(
    'falls back to the isolate downloader without a native handler',
    () async {
      messenger.setMockMethodCallHandler(channel, null);
      final fallback = CompletingDownloader();
      final downloader = IosBackgroundPhotoDownloader(fallback: fallback);
      final progress = <int>[];

      final result = await downloader.download(
        _photoRes(),
        fileName: 'DSC03233.JPG',
        profile: 'ORG',
        onProgress: (received, total) => progress.add(received),
      );

      expect(result.displayPath, '相册/Relay/DSC03233.JPG');
      expect(result.bytes, 6356992);
      expect(progress, [6356992]);
    },
  );
}
