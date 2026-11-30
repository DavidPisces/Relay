import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/dlna/models.dart';
import 'package:iem_app/core/notifications/download_notifier.dart';
import 'package:iem_app/core/storage/photo_downloader_base.dart';
import 'package:iem_app/core/storage/settings_store.dart';
import 'package:iem_app/core/transfer/foreground_transfer.dart';
import 'package:iem_app/core/wifi/wifi_name_service_base.dart';
import 'package:iem_app/state/app_settings.dart';
import 'package:iem_app/state/camera_controller.dart';

import 'test_helpers.dart';

void main() {
  testWidgets('foreground service covers the queue and stops after it drains', (
    tester,
  ) async {
    final transfer = _FakeForegroundTransfer();
    final downloader = _BlockingDownloader();
    final controller = CameraController(
      settings: const AppSettings(),
      settingsStore: MemorySettingsStore(),
      downloader: downloader,
      downloadNotifier: const NoopDownloadNotifier(),
      wifiNameService: const NoopWifiNameService(),
      pairingService: FakePairingService(),
      clientFactory: (_) => FakeDlnaClient(),
      foregroundTransfer: transfer,
    );
    addTearDown(controller.dispose);
    await controller.connect();
    await tester.pumpWidget(const SizedBox());

    controller.enqueueDownloads([testPhoto()]);
    await tester.pump();
    expect(transfer.starts, 1);
    expect(transfer.stops, 0);

    // The service tracks the queue directly: once the only task is done it is
    // released without a timer that could outlive the controller.
    downloader.complete();
    await tester.pump();
    await tester.pump();
    expect(transfer.stops, 1);
  });
}

class _FakeForegroundTransfer implements ForegroundTransfer {
  int starts = 0;
  int stops = 0;

  @override
  Future<void> start() async {
    starts++;
  }

  @override
  Future<void> stop() async {
    stops++;
  }
}

class _BlockingDownloader implements PhotoDownloader {
  final Completer<void> _gate = Completer<void>();

  void complete() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<DownloadResult> download(
    DlnaRes res, {
    required String fileName,
    required String profile,
    DownloadTicket? ticket,
    void Function(int received, int? total)? onProgress,
    DownloadCancellation? cancellation,
  }) async {
    await _gate.future;
    return DownloadResult(
      path: 'file:///fake/$fileName',
      displayPath: '相册/Relay/$fileName',
      bytes: 1,
      fileName: fileName,
      profile: profile,
    );
  }

  @override
  Future<void> dispose() async {}
}
