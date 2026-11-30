import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/app_theme.dart';
import 'package:iem_app/core/notifications/download_notifier.dart';
import 'package:iem_app/core/storage/settings_store.dart';
import 'package:iem_app/core/transfer/foreground_transfer.dart';
import 'package:iem_app/core/wifi/wifi_name_service_base.dart';
import 'package:iem_app/features/album/download_flow.dart';
import 'package:iem_app/state/app_settings.dart';
import 'package:iem_app/state/camera_controller.dart';

import 'test_helpers.dart';

void main() {
  testWidgets('large batches offer latest 20 and can be switched to all', (
    tester,
  ) async {
    final controller = CameraController(
      settings: const AppSettings(),
      settingsStore: MemorySettingsStore(),
      downloader: NoopDownloader(),
      downloadNotifier: const NoopDownloadNotifier(),
      wifiNameService: const NoopWifiNameService(),
      pairingService: FakePairingService(),
      clientFactory: (_) => FakeDlnaClient(),
      foregroundTransfer: const NoopForegroundTransfer(),
    );
    addTearDown(controller.dispose);
    await controller.connect();
    expect(controller.isConnected, isTrue);

    // Day 1 is the oldest, so "latest" must drop the first five.
    final photos = [
      for (var index = 0; index < 25; index++)
        testPhoto(
          filename: 'DSC_${(index + 1).toString().padLeft(4, '0')}.JPG',
          bucketTitle: '2026-11-${index + 1}',
        ),
    ];

    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              key: const ValueKey('open-flow'),
              onPressed: () =>
                  startPhotoDownloadFlow(context, controller, photos),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-flow')));
    await tester.pumpAndSettle();

    // Above the threshold the sheet opens on "latest 20", not on the whole card.
    expect(find.text('下载 20 张照片'), findsOneWidget);
    expect(find.text('最新 20 张'), findsOneWidget);
    expect(find.text('全部 25 张'), findsOneWidget);

    await tester.tap(find.text('全部 25 张'));
    await tester.pumpAndSettle();
    expect(find.text('下载 25 张照片'), findsOneWidget);

    await tester.tap(find.text('开始下载'));
    await tester.pumpAndSettle();
    expect(controller.downloadTasks, hasLength(25));
  });
}
