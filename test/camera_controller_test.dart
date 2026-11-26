import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/dlna/client.dart';
import 'package:iem_app/core/dlna/dd.dart';
import 'package:iem_app/core/dlna/models.dart';
import 'package:iem_app/core/format.dart';
import 'package:iem_app/core/pairing/pairing_models.dart';
import 'package:iem_app/core/notifications/download_notifier.dart';
import 'package:iem_app/core/storage/photo_downloader.dart';
import 'package:iem_app/core/storage/settings_store.dart';
import 'package:iem_app/core/wifi/wifi_name_service_base.dart';
import 'package:iem_app/state/app_settings.dart';
import 'package:iem_app/state/camera_controller.dart';
import 'package:iem_app/state/download_task.dart';

import 'test_helpers.dart';

class _FakeDownloader implements PhotoDownloader {
  final calls = <String>[];

  @override
  Future<DownloadResult> download(
    DlnaRes res, {
    required String fileName,
    required String profile,
    DownloadTicket? ticket,
    void Function(int received, int? total)? onProgress,
    DownloadCancellation? cancellation,
  }) async {
    calls.add(res.url);
    onProgress?.call(50, 100);
    onProgress?.call(100, 100);
    return DownloadResult(
      path: '/tmp/$fileName',
      displayPath: '相册/Relay/$fileName',
      bytes: 100,
      fileName: fileName,
      profile: profile,
    );
  }

  @override
  Future<void> dispose() async {}
}

/// Connects successfully, then drops every album request the way a camera
/// leaving the Wi-Fi would.
class _DroppingAlbumClient extends DlnaClient {
  _DroppingAlbumClient() : super(Uri.parse('http://camera/DmsDesc.xml'));

  @override
  Future<DeviceDescription> connect() async => testDevice();

  @override
  Future<List<DlnaObject>> browseAll(String objectId, {int limit = 500}) async {
    throw Exception('SocketException: Connection reset by peer');
  }

  @override
  Future<void> ping() async {}

  @override
  void close() {}
}

class _HangingDownloader implements PhotoDownloader {
  final Map<String, Completer<DownloadResult>> pending = {};
  final List<DownloadCancellation?> cancellations = [];

  @override
  Future<DownloadResult> download(
    DlnaRes res, {
    required String fileName,
    required String profile,
    DownloadTicket? ticket,
    void Function(int received, int? total)? onProgress,
    DownloadCancellation? cancellation,
  }) {
    cancellations.add(cancellation);
    final completer = Completer<DownloadResult>();
    pending[fileName] = completer;
    if (cancellation != null) {
      cancellation.whenCanceled.then((_) {
        if (!completer.isCompleted) {
          completer.completeError(const DownloadCanceledException());
        }
      });
    }
    return completer.future;
  }

  void complete(String fileName) {
    final completer = pending.remove(fileName);
    if (completer == null || completer.isCompleted) return;
    completer.complete(
      DownloadResult(
        path: '/tmp/$fileName',
        displayPath: '相册/Relay/$fileName',
        bytes: 100,
        fileName: fileName,
        profile: 'ORG',
      ),
    );
  }

  @override
  Future<void> dispose() async {}
}

class _RecordingDownloadNotifier implements DownloadNotifier {
  final progress = <({int completed, int total, int percent, int failed})>[];
  final completions = <({int completed, int total, int failed})>[];

  @override
  void showProgress({
    required int completed,
    required int total,
    required int percent,
    required int failed,
  }) {
    progress.add((
      completed: completed,
      total: total,
      percent: percent,
      failed: failed,
    ));
  }

  @override
  void complete({
    required int completed,
    required int total,
    required int failed,
  }) {
    completions.add((completed: completed, total: total, failed: failed));
  }

  @override
  void cancel() {}
}

void main() {
  late MockCameraServer server;
  late MemorySettingsStore store;
  late _FakeDownloader downloader;
  late CameraController controller;

  setUp(() async {
    server = MockCameraServer();
    await server.start();
    store = MemorySettingsStore();
    downloader = _FakeDownloader();
    controller = CameraController(
      settings: AppSettings(ddUrl: '${server.base}/DmsDesc.xml'),
      settingsStore: store,
      downloader: downloader,
      wifiNameService: const NoopWifiNameService(),
    );
  });

  tearDown(() async {
    controller.dispose();
    await server.close();
  });

  test(
    'connect discovers date buckets and sorts newest photos first',
    () async {
      await controller.connect();

      expect(controller.phase, ConnectionPhase.connected);
      expect(controller.deviceModel, 'ILCE-6000');
      expect(controller.cameraTitle, 'ILCE-6000');
      expect(controller.connectionError, isNull);

      await controller.waitForAlbum();

      expect(controller.albumLoading, isFalse);
      expect(controller.albumError, isNull);
      expect(controller.totalBuckets, 2);
      expect(controller.loadedBuckets, 2);
      expect(controller.failedBuckets, 0);
      expect(controller.photos.map((photo) => photo.filename).toList(), [
        'DSC03233.JPG',
        'DSC03232.JPG',
        'DSC03230.JPG',
      ]);
      expect(controller.photos.first.bucketTitle, '2026-11-2');
      expect(controller.photos.last.bucketTitle, '2026-9-25');
      expect(controller.photos.first.resolution, '6000x4000');
    },
  );

  test('album dates group buckets and filter the grid', () async {
    await controller.connect();
    await controller.waitForAlbum();

    final dates = controller.albumDates;
    expect(dates.map((group) => formatDate(group.date)).toList(), [
      '2026-11-2',
      '2026-9-25',
    ]);
    expect(dates.first.photoCount, 2);
    expect(dates.first.loaded, isTrue);
    expect(dates.last.photoCount, 1);
    expect(dates.last.loaded, isTrue);

    await controller.selectAlbumDate(DateTime(2026, 9, 25));

    expect(controller.hasDateFilter, isTrue);
    expect(controller.selectedDate, DateTime(2026, 9, 25));
    expect(controller.photos.map((photo) => photo.filename).toList(), [
      'DSC03230.JPG',
    ]);
    expect(controller.dateFilterLoading, isFalse);
    expect(controller.dateFilterError, isNull);

    controller.enterSelectionMode(controller.photos.first);
    controller.selectAllPhotos();
    expect(controller.selectedCount, 1);

    controller.clearAlbumDateFilter();
    expect(controller.hasDateFilter, isFalse);
    expect(controller.photos, hasLength(3));
  });

  test(
    'pending download selections survive filtering and only submitted photos leave',
    () async {
      await controller.connect();
      await controller.waitForAlbum();
      final newest = controller.recentPhotos.first;
      controller.togglePhotoSelection(newest);
      expect(controller.selectionMode, isFalse);

      await controller.selectAlbumDate(DateTime(2026, 9, 25));
      final older = controller.photos.single;
      expect(controller.recentPhotos.first.id, newest.id);
      controller.enterSelectionMode(older);
      controller.selectAllPhotos();
      controller.exitSelectionMode();
      expect(controller.selectedPhotos.map((photo) => photo.id), [
        newest.id,
        older.id,
      ]);
      controller.setPhotosSelection(controller.photos, selected: false);
      expect(controller.selectedPhotos.single.id, newest.id);

      final unavailable = testPhoto(filename: 'missing.JPG', res: []);
      controller.togglePhotoSelection(unavailable);
      expect(controller.enqueueDownloads(controller.selectedPhotos), isNull);
      expect(controller.selectedPhotos.single.id, unavailable.id);
      final transfer = controller.downloadTasks.single;
      controller.clearPhotoSelection();
      expect(controller.selectedCount, 0);
      expect(controller.taskFor(newest.id), same(transfer));
      await transfer.done;
      expect(transfer.status, DownloadStatus.completed);
    },
  );

  test('a failed date is loaded on demand when selected', () async {
    server.failOnce.add('bucket-2026-9-25');
    await controller.connect();
    await controller.waitForAlbum();

    expect(controller.failedBuckets, 1);
    final group = controller.albumDates.firstWhere(
      (item) => formatDate(item.date) == '2026-9-25',
    );
    expect(group.loaded, isFalse);
    expect(group.photoCount, 0);

    await controller.selectAlbumDate(group.date);

    expect(controller.dateFilterError, isNull);
    expect(controller.photos.map((photo) => photo.filename).toList(), [
      'DSC03230.JPG',
    ]);
    final refreshed = controller.albumDates.firstWhere(
      (item) => formatDate(item.date) == '2026-9-25',
    );
    expect(refreshed.loaded, isTrue);
    expect(refreshed.photoCount, 1);
  });

  test('importPhoto queues and records the downloaded file', () async {
    await controller.connect();
    await controller.waitForAlbum();

    final photo = controller.photos.first;
    await controller.importPhoto(photo);

    expect(controller.taskFor(photo.id)?.status, DownloadStatus.completed);
    expect(controller.pendingDownloadCount, 0);
    expect(controller.downloadTasks, hasLength(1));
    expect(downloader.calls, hasLength(1));
    expect(
      controller.downloadFor(photo.id)?.displayPath,
      '相册/Relay/DSC03233.JPG',
    );
  });

  test('download queue processes selected photos', () async {
    await controller.connect();
    await controller.waitForAlbum();

    final photos = controller.photos.take(2).toList();
    final error = controller.enqueueDownloads(photos);

    expect(error, isNull);
    expect(controller.downloadTasks, hasLength(2));
    expect(controller.pendingDownloadCount, 2);

    await Future.wait([
      for (final photo in photos) controller.taskFor(photo.id)!.done,
    ]);

    expect(
      controller.downloadTasks.map((task) => task.status),
      everyElement(DownloadStatus.completed),
    );
    expect(controller.pendingDownloadCount, 0);
    expect(controller.completedDownloadCount, 2);
    expect(downloader.calls, hasLength(2));
    expect(controller.downloadFor(photos[0].id), isNotNull);
    expect(controller.downloadFor(photos[1].id), isNotNull);
  });

  test('batch pause, resume and cancel drive the download queue', () async {
    final hanging = _HangingDownloader();
    final batch = CameraController(
      settings: AppSettings(
        ddUrl: '${server.base}/DmsDesc.xml',
        parallelDownloads: 2,
      ),
      settingsStore: MemorySettingsStore(),
      downloader: hanging,
      wifiNameService: const NoopWifiNameService(),
    );
    addTearDown(batch.dispose);

    await batch.connect();
    await batch.waitForAlbum();
    final photos = batch.photos.take(3).toList();
    expect(batch.enqueueDownloads(photos), isNull);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(
      batch.downloadTasks.where(
        (task) => task.status == DownloadStatus.downloading,
      ),
      hasLength(2),
    );
    expect(
      batch.downloadTasks.where((task) => task.status == DownloadStatus.queued),
      hasLength(1),
    );

    // Pause everything: the two running isolates are canceled and the queued
    // task simply changes state.
    batch.pauseDownloads(batch.downloadTasks);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      batch.downloadTasks.map((task) => task.status),
      everyElement(DownloadStatus.paused),
    );
    expect(batch.pendingDownloadCount, 0);

    final resumed = batch.downloadTasks.first;
    batch.resumeDownload(resumed);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(resumed.status, DownloadStatus.downloading);
    expect(hanging.cancellations, hasLength(3));

    hanging.complete(resumed.photo.filename);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(resumed.status, DownloadStatus.completed);

    final remaining = batch.downloadTasks
        .where((task) => task.status != DownloadStatus.completed)
        .toList(growable: false);
    batch.cancelDownloads(remaining);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      remaining.map((task) => task.status),
      everyElement(DownloadStatus.canceled),
    );

    batch.retryDownloads(remaining);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      remaining.map((task) => task.status),
      everyElement(isIn([DownloadStatus.queued, DownloadStatus.downloading])),
    );

    // Do not leave isolate-free test futures pending across teardown.
    for (final task in batch.downloadTasks) {
      hanging.complete(task.photo.filename);
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });

  test('download progress is mirrored to the live notification', () async {
    final notifier = _RecordingDownloadNotifier();
    final notified = CameraController(
      settings: AppSettings(ddUrl: '${server.base}/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: CompletingDownloader(),
      downloadNotifier: notifier,
      wifiNameService: const NoopWifiNameService(),
    );
    addTearDown(notified.dispose);

    await notified.connect();
    await notified.waitForAlbum();
    final photos = notified.photos.take(2).toList();

    expect(notified.enqueueDownloads(photos), isNull);
    expect(notifier.progress, isNotEmpty);
    expect(notifier.progress.first.total, 2);
    expect(notifier.progress.first.percent, 0);

    await Future.wait([
      for (final photo in photos) notified.taskFor(photo.id)!.done,
    ]);
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(notifier.completions, isNotEmpty);
    final completion = notifier.completions.last;
    expect(completion.completed, 2);
    expect(completion.total, 2);
    expect(completion.failed, 0);
  });

  test('multi-select toggles, selects all and clears', () async {
    await controller.connect();
    await controller.waitForAlbum();

    final photos = controller.photos;
    controller.enterSelectionMode(photos[0]);
    expect(controller.selectionMode, isTrue);
    expect(controller.selectedCount, 1);
    expect(controller.selectedPhotos.map((photo) => photo.id), [photos[0].id]);

    controller.togglePhotoSelection(photos[1]);
    expect(controller.selectedCount, 2);

    controller.selectAllPhotos();
    expect(controller.selectedCount, photos.length);

    controller.clearPhotoSelection();
    expect(controller.selectedCount, 0);
    expect(controller.selectionMode, isTrue);

    controller.exitSelectionMode();
    expect(controller.selectionMode, isFalse);
    expect(controller.selectedCount, 0);
  });

  test('invalid camera address fails validation without networking', () async {
    final invalid = CameraController(
      settings: const AppSettings(ddUrl: '10.0.0.1'),
      settingsStore: MemorySettingsStore(),
      downloader: _FakeDownloader(),
      wifiNameService: const NoopWifiNameService(),
    );
    addTearDown(invalid.dispose);

    await invalid.connect();

    expect(invalid.phase, ConnectionPhase.error);
    expect(invalid.connectionError, contains('http://'));
  });

  test('unreachable camera produces a friendly connection error', () async {
    final unreachable = CameraController(
      settings: const AppSettings(ddUrl: 'http://127.0.0.1:1/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: _FakeDownloader(),
      wifiNameService: const NoopWifiNameService(),
    );
    addTearDown(unreachable.dispose);

    await unreachable.connect();

    expect(unreachable.phase, ConnectionPhase.error);
    expect(unreachable.connectionError, contains('无法连接'));
  });

  test('a dropped camera connection is reported once for reconnect', () async {
    final dropped = CameraController(
      settings: const AppSettings(ddUrl: 'http://camera/DmsDesc.xml'),
      settingsStore: MemorySettingsStore(),
      downloader: _FakeDownloader(),
      clientFactory: (_) => _DroppingAlbumClient(),
      wifiNameService: const NoopWifiNameService(),
    );
    addTearDown(dropped.dispose);

    await dropped.connect();
    await dropped.waitForAlbum();

    expect(dropped.isConnected, isFalse);
    expect(dropped.connectionLost, isTrue);
    expect(dropped.connectionError, contains('请重新连接'));
    expect(dropped.connectionLostSerial, 1);

    // Without a live client there is nothing left to fail, so retrying must
    // not produce a second alert.
    await dropped.refreshAlbum();
    expect(dropped.connectionLostSerial, 1);
  });

  test('the current Wi-Fi name is not used as the camera identity', () async {
    final named = CameraController(
      settings: const AppSettings(),
      settingsStore: MemorySettingsStore(),
      downloader: _FakeDownloader(),
      wifiNameService: const FakeWifiNameService('DIRECT-7A2B:ILCE-6000'),
    );
    addTearDown(named.dispose);

    await named.refreshWifiName();

    expect(named.wifiName, 'DIRECT-7A2B:ILCE-6000');
    expect(named.deviceDisplayName, 'Sony 相机');
    expect(named.activeCamera, isNull);
    expect(named.cameras, isEmpty);
  });

  test('preference changes are persisted', () async {
    controller.setQuality(TransferQuality.preview);
    controller.setParallelDownloads(5);
    controller.setShowTabLabels(false);
    await Future<void>.delayed(Duration.zero);

    expect(store.value?.quality, TransferQuality.preview);
    expect(store.value?.parallelDownloads, 5);
    expect(store.value?.ddUrl, controller.ddUrl);
    expect(store.value?.showTabLabels, isFalse);
  });

  test('parallel download preference is clamped and persisted', () async {
    controller.setParallelDownloads(20);
    await Future<void>.delayed(Duration.zero);
    expect(controller.parallelDownloads, 8);
    expect(store.value?.parallelDownloads, 8);

    controller.setParallelDownloads(0);
    await Future<void>.delayed(Duration.zero);
    expect(controller.parallelDownloads, 1);
    expect(store.value?.parallelDownloads, 1);
  });

  test('disconnect releases the camera Wi-Fi', () async {
    final pairing = FakePairingService(currentSsid: 'DIRECT-A:ILCE-6000');
    final controller = buildTestController(
      settings: AppSettings(
        ddUrl: 'http://camera/DmsDesc.xml',
        cameras: [
          PairedCamera(
            ssid: 'DIRECT-A:ILCE-6000',
            ddUrl: 'http://camera/DmsDesc.xml',
            source: PairingSource.nfc,
            pairedAt: DateTime(2026, 1, 1),
            modelName: 'ILCE-6000',
          ),
        ],
        activeCameraSsid: 'DIRECT-A:ILCE-6000',
      ),
      pairingService: pairing,
    );
    addTearDown(controller.dispose);

    controller.disconnect();
    await Future<void>.delayed(const Duration(milliseconds: 1));

    expect(pairing.wifiDisconnected, isTrue);
  });

  test('disconnect leaves the home Wi-Fi alone', () async {
    final pairing = FakePairingService(currentSsid: 'HOME-5G');
    final controller = buildTestController(
      settings: AppSettings(
        ddUrl: 'http://camera/DmsDesc.xml',
        cameras: [
          PairedCamera(
            ssid: 'DIRECT-A:ILCE-6000',
            ddUrl: 'http://camera/DmsDesc.xml',
            source: PairingSource.nfc,
            pairedAt: DateTime(2026, 1, 1),
          ),
        ],
        activeCameraSsid: 'DIRECT-A:ILCE-6000',
      ),
      pairingService: pairing,
    );
    addTearDown(controller.dispose);

    controller.disconnect();
    await Future<void>.delayed(const Duration(milliseconds: 1));

    expect(pairing.wifiDisconnected, isFalse);
  });
}
