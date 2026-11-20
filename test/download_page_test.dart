import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:iem_app/app/app_theme.dart';
import 'package:iem_app/core/dlna/client.dart';
import 'package:iem_app/core/dlna/dd.dart';
import 'package:iem_app/core/dlna/models.dart';
import 'package:iem_app/core/storage/photo_downloader.dart';
import 'package:iem_app/core/storage/settings_store.dart';
import 'package:iem_app/core/wifi/wifi_name_service_base.dart';
import 'package:iem_app/features/download/download_page.dart';
import 'package:iem_app/state/app_settings.dart';
import 'package:iem_app/state/camera_controller.dart';
import 'package:iem_app/state/download_task.dart';
import 'package:iem_app/widgets/app_widgets.dart';

import 'test_helpers.dart';

class _FakeCameraClient extends DlnaClient {
  _FakeCameraClient(this.items) : super(Uri.parse('http://fake/DmsDesc.xml'));

  final List<DlnaObject> items;

  @override
  Future<DeviceDescription> connect() async => testDevice();

  @override
  Future<List<DlnaObject>> browseAll(String objectId, {int limit = 500}) async {
    return objectId == '0' ? items : const [];
  }

  @override
  Future<void> ping() async {}

  @override
  void close() {}
}

class _ControlledDownloader implements PhotoDownloader {
  final List<Completer<DownloadResult>> _pending = [];
  final List<String> calls = [];

  @override
  Future<DownloadResult> download(
    DlnaRes res, {
    required String fileName,
    required String profile,
    void Function(int received, int? total)? onProgress,
    DownloadCancellation? cancellation,
  }) {
    calls.add(res.url);
    onProgress?.call(1, 2);
    final completer = Completer<DownloadResult>();
    _pending.add(completer);
    return completer.future;
  }

  void completeNext() {
    final completer = _pending.removeAt(0);
    completer.complete(
      const DownloadResult(
        path: '/tmp/photo.jpg',
        displayPath: '相册/Relay/photo.jpg',
        bytes: 100,
        fileName: 'photo.jpg',
        profile: 'ORG',
      ),
    );
  }

  @override
  Future<void> dispose() async {}
}

DownloadTask _seedTask(String id, String filename, DownloadStatus status) {
  final photo = testPhoto(filename: filename);
  return DownloadTask(id: id, photo: photo, res: photo.original!)
    ..status = status
    ..error = status == DownloadStatus.failed ? '下载失败，请重试。' : null;
}

void main() {
  testWidgets(
    'pending photos become queued and active on the same download page',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final photos = [
        testPhoto(filename: 'DSC03233.JPG'),
        testPhoto(filename: 'DSC03232.JPG'),
      ];
      final downloader = _ControlledDownloader();
      final controller = CameraController(
        settings: const AppSettings(parallelDownloads: 1),
        settingsStore: MemorySettingsStore(),
        downloader: downloader,
        clientFactory: (_) =>
            _FakeCameraClient(photos.map((photo) => photo.object).toList()),
        wifiNameService: const NoopWifiNameService(),
      );
      addTearDown(controller.dispose);

      await controller.connect();
      await controller.waitForAlbum();
      expect(controller.photos, hasLength(2));

      controller.setPhotosSelection(controller.photos, selected: true);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: DownloadPage(controller: controller),
        ),
      );
      await tester.pump();

      expect(find.text('下载'), findsOneWidget);
      expect(find.text('待下载'), findsOneWidget);
      expect(find.text('待确认下载'), findsNWidgets(2));
      expect(controller.downloadTasks, isEmpty);

      final page = tester.state(find.byType(DownloadPage));
      final start = find.byKey(const ValueKey('queue-download'));
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(find.text('下载 2 张照片'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(controller.selectedCount, 2);
      expect(downloader.calls, isEmpty);

      await tester.tap(start);
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始下载'));
      await tester.pumpAndSettle();

      expect(tester.state(find.byType(DownloadPage)), same(page));
      expect(controller.selectedCount, 0);
      expect(find.text('待下载'), findsNothing);
      expect(find.byType(ProgressiveBlur), findsOneWidget);
      expect(find.text('DSC03233.JPG'), findsOneWidget);
      expect(find.text('DSC03232.JPG'), findsOneWidget);
      expect(find.text('排队等待下载'), findsOneWidget);
      expect(find.textContaining('正在接收'), findsOneWidget);

      downloader.completeNext();
      await tester.pump();
      await tester.pump();

      expect(find.text('排队等待下载'), findsNothing);
      expect(find.textContaining('正在接收'), findsOneWidget);
      expect(find.text('下载完成'), findsOneWidget);

      downloader.completeNext();
      await tester.pumpAndSettle();

      expect(find.text('下载完成'), findsNWidgets(2));
      expect(find.text('已保存到 相册/Relay/photo.jpg'), findsNWidgets(2));
      expect(controller.pendingDownloadCount, 0);
    },
  );

  testWidgets('batch selection retries, pauses and cancels tasks', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final controller = buildTestController();
    addTearDown(controller.dispose);
    final failed = _seedTask('task-1', 'DSC03233.JPG', DownloadStatus.failed);
    final paused = _seedTask('task-2', 'DSC03232.JPG', DownloadStatus.paused);
    final downloading = _seedTask(
      'task-3',
      'DSC03231.JPG',
      DownloadStatus.downloading,
    )..progress = 0.4;
    controller.debugSeedDownloadTasks([failed, paused, downloading]);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: DownloadPage(controller: controller),
      ),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('download-batch-bar')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('download-manage-toggle')));
    await tester.pump();

    expect(find.byKey(const ValueKey('download-batch-bar')), findsOneWidget);
    expect(find.text('已选 0 项'), findsOneWidget);

    AppTextButton batchButton(String key) => tester.widget<AppTextButton>(
      find.descendant(
        of: find.byKey(ValueKey(key)),
        matching: find.byType(AppTextButton),
      ),
    );
    expect(batchButton('download-retry-selected').onPressed, isNull);
    expect(batchButton('download-pause-selected').onPressed, isNull);
    expect(batchButton('download-cancel-selected').onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('download-select-all')));
    await tester.pump();
    expect(find.text('已选 3 项'), findsOneWidget);
    expect(batchButton('download-retry-selected').onPressed, isNotNull);
    expect(batchButton('download-pause-selected').onPressed, isNotNull);
    expect(batchButton('download-cancel-selected').onPressed, isNotNull);

    await tester.tap(find.byKey(const ValueKey('download-deselect-all')));
    await tester.pump();
    expect(find.text('已选 0 项'), findsOneWidget);
    expect(batchButton('download-retry-selected').onPressed, isNull);

    await tester.tap(find.byKey(const ValueKey('download-select-all')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('download-cancel-selected')));
    await tester.pump();

    expect(failed.status, DownloadStatus.failed);
    expect(paused.status, DownloadStatus.canceled);
    expect(downloading.status, DownloadStatus.canceled);
    expect(batchButton('download-pause-selected').onPressed, isNull);
    expect(batchButton('download-cancel-selected').onPressed, isNull);
    expect(batchButton('download-retry-selected').onPressed, isNotNull);

    await tester.tap(find.byKey(const ValueKey('download-manage-toggle')));
    await tester.pump();
    expect(find.byKey(const ValueKey('download-batch-bar')), findsNothing);
  });

  testWidgets('parallel downloads run the configured number at once', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final photos = [
      testPhoto(filename: 'DSC03233.JPG'),
      testPhoto(filename: 'DSC03232.JPG'),
      testPhoto(filename: 'DSC03231.JPG'),
    ];
    final downloader = _ControlledDownloader();
    final controller = CameraController(
      settings: const AppSettings(parallelDownloads: 2),
      settingsStore: MemorySettingsStore(),
      downloader: downloader,
      clientFactory: (_) =>
          _FakeCameraClient(photos.map((photo) => photo.object).toList()),
      wifiNameService: const NoopWifiNameService(),
    );
    addTearDown(controller.dispose);

    await controller.connect();
    await controller.waitForAlbum();
    expect(controller.photos, hasLength(3));

    controller.enqueueDownloads(controller.photos);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: DownloadPage(controller: controller),
      ),
    );
    await tester.pump();

    expect(find.textContaining('正在接收'), findsNWidgets(2));
    expect(find.text('排队等待下载'), findsOneWidget);
    expect(downloader.calls, hasLength(2));

    downloader.completeNext();
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('正在接收'), findsNWidgets(2));
    expect(find.text('排队等待下载'), findsNothing);
    expect(downloader.calls, hasLength(3));

    downloader.completeNext();
    downloader.completeNext();
    await tester.pumpAndSettle();

    expect(find.text('下载完成'), findsNWidgets(3));
    expect(controller.pendingDownloadCount, 0);
  });

  testWidgets('header status covers empty, active, paused and finished queues', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final controller = buildTestController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: DownloadPage(controller: controller),
      ),
    );
    await tester.pump();

    String status() => tester
        .widget<Text>(find.byKey(const ValueKey('download-header-status')))
        .data!;

    // Nothing queued: the header says so instead of the old "queue idle" line.
    expect(status(), '暂无下载任务');
    expect(find.textContaining('并行'), findsNothing);

    // A transfer in flight without a completed sampling window yet.
    controller.debugSeedDownloadTasks([
      _seedTask('task-1', 'DSC03233.JPG', DownloadStatus.downloading),
    ]);
    await tester.pump();
    expect(status(), '正在下载…');

    // Work waiting for a worker slot.
    controller.debugSeedDownloadTasks([
      _seedTask('task-2', 'DSC03232.JPG', DownloadStatus.queued),
    ]);
    await tester.pump();
    expect(status(), '队列中 1 张 · 等待下载');

    controller.debugSeedDownloadTasks([
      _seedTask('task-3', 'DSC03231.JPG', DownloadStatus.paused),
    ]);
    await tester.pump();
    expect(status(), '已暂停 1 张');

    controller.debugSeedDownloadTasks([
      _seedTask('task-4', 'DSC03230.JPG', DownloadStatus.completed),
    ]);
    await tester.pump();
    expect(status(), '下载已结束');
  });
}
