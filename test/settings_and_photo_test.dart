import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/dlna/models.dart';
import 'package:iem_app/core/format.dart';
import 'package:iem_app/core/storage/photo_downloader_base.dart';
import 'package:iem_app/core/wifi/wifi_name_service_base.dart';
import 'package:iem_app/state/album_photo.dart';
import 'package:iem_app/state/app_settings.dart';

import 'test_helpers.dart';

void main() {
  test('transfer profile follows quality preferences', () {
    const defaults = AppSettings();
    expect(defaults.importProfiles.first, 'ORG');
    expect(
      defaults.copyWith(quality: TransferQuality.standard).importProfiles.first,
      'JPEG_LRG',
    );
    expect(
      defaults.copyWith(quality: TransferQuality.preview).importProfiles.first,
      'JPEG_SM',
    );
  });

  test('settings survive a JSON roundtrip', () {
    const settings = AppSettings(
      quality: TransferQuality.standard,
      parallelDownloads: 5,
      ddUrl: 'http://10.0.0.1:64321/DmsDesc.xml',
      showTabLabels: false,
    );

    final restored = AppSettings.fromJson(settings.toJson());

    expect(restored.quality, TransferQuality.standard);
    expect(restored.parallelDownloads, 5);
    expect(restored.ddUrl, settings.ddUrl);
    expect(restored.showTabLabels, isFalse);
  });

  test('tab labels default to visible for new and old settings files', () {
    expect(AppSettings.defaults.showTabLabels, isTrue);
    expect(AppSettings.fromJson(const {}).showTabLabels, isTrue);
    expect(
      AppSettings.fromJson(const {'showTabLabels': 'not-a-bool'}).showTabLabels,
      isTrue,
    );
  });

  test('parallel download count is clamped to the supported range', () {
    expect(AppSettings.defaults.parallelDownloads, 3);
    expect(AppSettings.clampParallelDownloads(0), 1);
    expect(AppSettings.clampParallelDownloads(9), 8);
    expect(
      AppSettings.fromJson({'parallelDownloads': 99}).parallelDownloads,
      8,
    );
    expect(
      AppSettings.fromJson({'parallelDownloads': -1}).parallelDownloads,
      1,
    );
    expect(
      AppSettings.fromJson({'parallelDownloads': 'x'}).parallelDownloads,
      3,
    );
  });

  test('legacy recent-shot count is ignored', () {
    final restored = AppSettings.fromJson({
      'recentPhotoLimit': 1,
      'parallelDownloads': 5,
    });
    expect(restored.toJson(), isNot(contains('recentPhotoLimit')));
    expect(restored.parallelDownloads, 5);
  });

  test('legacy originalTransfer setting is ignored', () {
    final restored = AppSettings.fromJson({
      'originalTransfer': false,
      'quality': 'preview',
      'ddUrl': 'http://10.0.0.1:64321/DmsDesc.xml',
    });

    expect(restored.quality, TransferQuality.preview);
    expect(restored.parallelDownloads, 3);
    expect(restored.importProfiles.first, 'JPEG_SM');
  });

  test('Wi-Fi names are normalized for platform quirks', () {
    expect(
      normalizeWifiName('"DIRECT-7A2B:ILCE-6000"'),
      'DIRECT-7A2B:ILCE-6000',
    );
    expect(normalizeWifiName('DIRECT-A1B2:ILCE-6000'), 'DIRECT-A1B2:ILCE-6000');
    expect(normalizeWifiName('<unknown ssid>'), isNull);
    expect(normalizeWifiName('Wi-Fi'), isNull);
    expect(normalizeWifiName('WLAN'), isNull);
    expect(normalizeWifiName('0x00'), isNull);
    expect(normalizeWifiName('   '), isNull);
    expect(normalizeWifiName(null), isNull);
  });

  test('date tokens are parsed from bucket titles', () {
    expect(parseDateToken('2026-11-2'), DateTime(2026, 11, 2));
    expect(parseDateToken('2026/09/25'), DateTime(2026, 9, 25));
    expect(parseDateToken('20261102'), DateTime(2026, 11, 2));
    expect(parseDateToken('Date'), isNull);
    expect(parseDateToken('2026-13-2'), isNull);
  });

  test('byte sizes use compact units', () {
    expect(formatBytes(null), '—');
    expect(formatBytes(900), '900 B');
    expect(formatBytes(204800), '200 KB');
    expect(formatBytes(6356992), '6.1 MB');
  });

  test('album photo exposes filename, date, size and transfer labels', () {
    final photo = testPhoto();

    expect(photo.filename, 'DSC03230.JPG');
    expect(photo.stem, 'DSC03230');
    expect(photo.dateLabel, '2026-11-2');
    expect(photo.sizeLabel, '6.1 MB');
    expect(photo.resolutionLabel, '6000×4000');
    expect(photo.metaLabel, '2026-11-2 · 6.1 MB');
    expect(photo.transferLabel(const AppSettings()), '原图 · 6.1 MB');
    expect(photo.preview?.profile, 'JPEG_SM');
  });

  test('raw album photos are recognised by name or UPnP class', () {
    expect(testPhoto().isRaw, isFalse);
    expect(testPhoto(filename: 'DSC03230.ARW').isRaw, isTrue);
    expect(testPhoto(filename: 'DSC_0001.NEF').isRaw, isTrue);
    expect(testPhoto(filename: 'DSC_0001.nrw').isRaw, isTrue);
    expect(testPhoto(filename: 'DSC03230.JPG').isRaw, isFalse);

    final rawClass = AlbumPhoto(
      object: const DlnaObject(
        kind: 'item',
        id: 'raw-class',
        parentId: 'bucket',
        title: 'NO_EXTENSION',
        objectClass: 'object.item.imageItem.raw',
        childCount: null,
        res: [],
      ),
      bucketId: 'bucket-1',
      bucketTitle: '2026-11-2',
      bucketDate: DateTime(2026, 11, 2),
    );
    expect(rawClass.isRaw, isTrue);
  });

  test('Nikon PTP imports always select the original object', () {
    final photo = testPhoto(
      filename: 'DSC_0001.NEF',
      res: const <DlnaRes>[
        DlnaRes(
          url: 'ptp://thumb/17',
          protocolInfo: 'ptp-get:*:image/jpeg:DLNA.ORG_PN=JPEG_SM',
        ),
        DlnaRes(
          url: 'ptp://object/17',
          protocolInfo: 'ptp-get:*:image/x-nikon-nef:*',
          size: 25000000,
        ),
      ],
    );

    const preview = AppSettings(quality: TransferQuality.preview);
    // A PTP object has one downloadable resource; the embedded preview is not
    // importable, so quality preferences cannot select it.
    expect(photo.importResFor(preview)?.url, 'ptp://object/17');
    expect(photo.transferLabel(preview), '原图 · 24 MB');
  });

  test('album photos sort newest bucket and newest filename first', () {
    final older = testPhoto(filename: 'DSC03230.JPG', bucketTitle: '2026-9-25');
    final newerA = testPhoto(filename: 'DSC03233.JPG');
    final newerB = testPhoto(filename: 'DSC03232.JPG');

    final sorted = [older, newerB, newerA]..sort(compareAlbumPhotos);

    expect(sorted.map((photo) => photo.filename).toList(), [
      'DSC03233.JPG',
      'DSC03232.JPG',
      'DSC03230.JPG',
    ]);
  });

  test('download file names are sanitized', () {
    expect(sanitizePhotoFileName('DSC03230.JPG'), 'DSC03230.JPG');
    expect(sanitizePhotoFileName('a/b:c?.JPG'), 'a_b_c_.JPG');
    expect(sanitizePhotoFileName('DSC03230'), 'DSC03230.jpg');
    expect(sanitizePhotoFileName('   '), 'photo.jpg');
  });

  test('a missing preview is handled gracefully', () {
    final photo = AlbumPhoto(
      object: const DlnaObject(
        kind: 'item',
        id: 'empty',
        parentId: 'bucket',
        title: 'RAW_ONLY.ARW',
        objectClass: 'object.item.imageItem.photo',
        childCount: null,
        res: [],
      ),
      bucketId: 'bucket-1',
      bucketTitle: '2026-11-2',
      bucketDate: DateTime(2026, 11, 2),
    );

    expect(photo.preview, isNull);
    expect(photo.sizeLabel, '—');
    expect(photo.resolutionLabel, '—');
    expect(photo.transferLabel(const AppSettings()), '无可用地址');
  });
}
