import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/dlna/client.dart';
import 'package:iem_app/core/dlna/dd.dart';
import 'package:iem_app/core/dlna/models.dart';
import 'package:iem_app/core/storage/settings_store.dart';
import 'package:iem_app/core/wifi/wifi_name_service_base.dart';
import 'package:iem_app/features/connect/poster_page.dart';
import 'package:iem_app/main.dart';
import 'package:iem_app/state/app_settings.dart';
import 'package:iem_app/state/camera_controller.dart';

import 'test_helpers.dart';

/// A camera with a configurable number of photos per date folder.
class _AlbumClient extends DlnaClient {
  _AlbumClient({
    this.days = 5,
    this.emptyDays = const {},
    this.photosPerDay = 1,
  }) : super(Uri.parse('http://camera/DmsDesc.xml'));

  /// Day numbers whose folder answers with no items.
  final Set<int> emptyDays;
  final int days;
  final int photosPerDay;

  /// When set, bucket browses wait for it. Discovery always answers, so a
  /// refresh can be inspected while the old grid is still on screen.
  Completer<void>? gate;
  int bucketBrowses = 0;

  @override
  Future<DeviceDescription> connect() async => testDevice();

  @override
  Future<List<DlnaObject>> browseAll(String objectId, {int limit = 500}) async {
    if (objectId.startsWith('bucket-')) {
      bucketBrowses++;
      final pending = gate;
      if (pending != null) await pending.future;
      final day = int.parse(objectId.split('-').last);
      if (emptyDays.contains(day)) return const <DlnaObject>[];
      return [
        for (var i = 0; i < photosPerDay; i++)
          _item(
            i == 0 ? 'item-$objectId' : 'item-$objectId-$i',
            'DSC${(day + 100 * i).toString().padLeft(4, '0')}.JPG',
          ),
      ];
    }
    return switch (objectId) {
      '0' => [_container('PhotoRoot', '0', 'PhotoRoot')],
      'PhotoRoot' => [_container('Date', 'PhotoRoot', 'Date')],
      'Date' => [
        for (var day = days; day >= 1; day--)
          _container('bucket-2026-11-$day', 'Date', '2026-11-$day'),
      ],
      _ => const <DlnaObject>[],
    };
  }

  @override
  Future<void> ping() async {}

  @override
  void close() {}

  static DlnaObject _container(String id, String parent, String title) =>
      DlnaObject(
        kind: 'container',
        id: id,
        parentId: parent,
        title: title,
        objectClass: 'object.container.storageFolder',
        childCount: 1,
        res: const [],
      );

  static DlnaObject _item(String id, String title) => DlnaObject(
    kind: 'item',
    id: id,
    parentId: 'Date',
    title: title,
    objectClass: 'object.item.imageItem.photo',
    childCount: null,
    res: const [
      DlnaRes(
        url: 'http://camera/SM_DSC0001.JPG',
        protocolInfo: 'http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_SM',
        size: 86000,
      ),
    ],
  );
}

CameraController _controllerFor(_AlbumClient client) {
  return CameraController(
    settings: const AppSettings(),
    settingsStore: MemorySettingsStore(),
    downloader: CompletingDownloader(),
    clientFactory: (_) => client,
    wifiNameService: const NoopWifiNameService(),
  );
}

void main() {
  test(
    'first pass reads the newest dates only, then pages on demand',
    () async {
      final controller = _controllerFor(_AlbumClient());
      addTearDown(controller.dispose);

      await controller.connect();
      await controller.waitForAlbum();

      expect(controller.totalBuckets, 5);
      expect(controller.loadedBuckets, 3);
      expect(controller.photos, hasLength(3));
      expect(controller.albumLoading, isFalse);
      expect(controller.albumHasMore, isTrue);
      expect(controller.photos.first.bucketTitle, '2026-11-5');

      // The date sheet already lists every date; older ones are read on demand.
      final dates = controller.albumDates;
      expect(dates, hasLength(5));
      expect(dates.where((group) => group.loaded), hasLength(3));

      await controller.loadMoreBuckets();

      expect(controller.loadedBuckets, 5);
      expect(controller.photos, hasLength(5));
      expect(controller.albumHasMore, isFalse);
      expect(controller.loadingMoreBuckets, isFalse);
      expect(controller.photos.last.bucketTitle, '2026-11-1');

      // Nothing left: the call is a no-op.
      await controller.loadMoreBuckets();
      expect(controller.photos, hasLength(5));
    },
  );

  testWidgets(
    'recent strip fills its first six across date folders and then waits for a swipe',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final client = _AlbumClient(days: 15);
      final controller = _controllerFor(client);
      addTearDown(controller.dispose);
      await controller.connect();
      await controller.waitForAlbum();
      expect(client.bucketBrowses, 3);

      await tester.pumpWidget(IemApp(controller: controller));
      await tester.pump(kPosterRevealPatience);
      await tester.pumpAndSettle();
      final strip = find.byKey(const ValueKey('recent-strip'));
      int count() =>
          tester.widget<ListView>(strip).childrenDelegate.estimatedChildCount!;
      expect(count(), 6);
      expect(client.bucketBrowses, 6);

      await tester.fling(strip, const Offset(-330, 0), 4500);
      await tester.pumpAndSettle();
      expect(count(), 12);
      expect(client.bucketBrowses, 12);
    },
  );

  test(
    'recent index can page past 30 and ignores the album date filter',
    () async {
      final controller = _controllerFor(
        _AlbumClient(days: 13, photosPerDay: 3),
      );
      addTearDown(controller.dispose);
      await controller.connect();
      await controller.waitForAlbum();
      await controller.selectAlbumDate(DateTime(2026, 11, 13));

      await controller.loadRecentPhotoIndex(36);
      expect(controller.recentPhotos, hasLength(36));
      expect(controller.albumHasMore, isTrue);
      expect(controller.photos, hasLength(3));

      await controller.loadRecentPhotoIndex(42);
      expect(controller.recentPhotos, hasLength(39));
      expect(controller.albumHasMore, isFalse);
      expect(controller.photos, hasLength(3));
    },
  );

  test(
    'empty newest folders are skipped instead of showing an empty album',
    () async {
      final controller = _controllerFor(_AlbumClient(emptyDays: {5, 4, 3}));
      addTearDown(controller.dispose);

      await controller.connect();
      await controller.waitForAlbum();

      expect(controller.photos, isNotEmpty);
      expect(controller.photos.first.bucketTitle, '2026-11-2');
      expect(controller.albumHasMore, isFalse);
      expect(controller.albumError, isNull);
    },
  );

  test('refresh keeps the grid on screen and does not drop photos', () async {
    final client = _AlbumClient();
    final controller = _controllerFor(client);
    addTearDown(controller.dispose);

    await controller.connect();
    await controller.waitForAlbum();
    await controller.loadMoreBuckets();
    expect(controller.photos, hasLength(5));

    final gate = Completer<void>();
    client.gate = gate;
    final refresh = controller.refreshAlbum();

    // The old photos are still there while the camera is being re-read.
    expect(controller.albumLoading, isTrue);
    expect(controller.photos, hasLength(5));
    expect(controller.albumHasMore, isFalse);

    gate.complete();
    await refresh;

    expect(controller.albumLoading, isFalse);
    expect(controller.photos, hasLength(5));
    expect(controller.loadedBuckets, 5);
    expect(controller.albumError, isNull);
  });

  test('download progress does not signal the album view', () async {
    final controller = _controllerFor(_AlbumClient());
    addTearDown(controller.dispose);

    await controller.connect();
    await controller.waitForAlbum();

    var albumSignals = 0;
    var downloadSignals = 0;
    controller.albumViewChanges.addListener(() => albumSignals++);
    controller.transferViewChanges.addListener(() => downloadSignals++);

    controller.enqueueDownloads(controller.photos.take(1));
    await Future<void>.delayed(Duration.zero);

    expect(albumSignals, 0);
    expect(downloadSignals, greaterThan(0));
  });
}
