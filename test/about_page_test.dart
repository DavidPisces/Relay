import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/app_theme.dart';
import 'package:iem_app/core/cache/thumb_cache_base.dart';
import 'package:iem_app/core/dlna/dd.dart';
import 'package:iem_app/core/exif/photo_meta_service.dart';
import 'package:iem_app/features/about/about_page.dart';
import 'package:iem_app/features/settings/settings_page.dart';
import 'package:iem_app/state/camera_controller.dart';

import 'test_helpers.dart';

void main() {
  testWidgets('reports installed metadata and copies the full build hash', (
    tester,
  ) async {
    const appInfo = MethodChannel('relay/app_info');
    const hash = '43ace1c1234567890abcdef1234567890abcdef12-dirty';
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(appInfo, (call) async {
      expect(call.method, 'read');
      return {'version': '9.4.1', 'buildNumber': '73', 'buildHash': hash};
    });
    String? copied;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String;
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(appInfo, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    final controller = buildTestController();
    addTearDown(controller.dispose);

    await _openAbout(
      tester,
      controller,
      size: const Size(320, 568),
      scale: 1.3,
    );
    final copy = find.byTooltip('复制完整构建哈希');
    await tester.ensureVisible(copy);
    await tester.pumpAndSettle();
    expect(find.text('9.4.1 (73)'), findsOneWidget);
    expect(find.text('Android'), findsOneWidget);
    expect(find.text('43ace1c12345-dirty'), findsOneWidget);
    await tester.tap(copy);
    await tester.pumpAndSettle();
    expect(copied, hash);
    expect(tester.takeException(), isNull);
  }, variant: const TargetPlatformVariant({TargetPlatform.android}));

  testWidgets(
    'uses recent EXIF and discards a previous camera’s pending result',
    (tester) async {
      const appInfo = MethodChannel('relay/app_info');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(appInfo, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(appInfo, null));
      final preview = File('test/fixtures/DSC03235_sm.jpg').readAsBytesSync();
      final otherCameraRequest = Completer<Uint8List?>();
      final requested = <String>[];
      final meta = PhotoMetaService(
        cache: const NoopThumbCache(),
        loader: (key, url) async {
          requested.add(key);
          if (key.contains('second-camera')) return otherCameraRequest.future;
          return url.endsWith('DSC03235.JPG') ? preview : null;
        },
      );
      final controller = buildTestController(photoMeta: meta);
      addTearDown(controller.dispose);
      final photos = [testPhoto(), testPhoto(filename: 'DSC03235.JPG')];
      controller.debugSeed(
        phase: ConnectionPhase.connected,
        device: const DeviceDescription(
          friendlyName: '',
          modelName: 'ILCE-6000',
          udn: 'uuid:test-camera',
          extra: {},
          services: [],
        ),
        photos: photos,
      );

      await _openAbout(tester, controller);
      expect(find.text('iOS'), findsOneWidget);
      expect(find.text('ILCE-6000'), findsOneWidget);
      expect(find.text('E PZ 16-50mm F3.5-5.6 OSS'), findsOneWidget);
      expect(requested, hasLength(2));

      controller.debugSeed(
        device: const DeviceDescription(
          friendlyName: 'Alpha 7C',
          modelName: 'ILCE-7C',
          udn: 'uuid:second-camera',
          extra: {},
          services: [],
        ),
        photos: photos,
      );
      await tester.pumpAndSettle();
      expect(find.text('Alpha 7C'), findsOneWidget);
      expect(find.text('ILCE-7C'), findsNothing);
      expect(find.text('E PZ 16-50mm F3.5-5.6 OSS'), findsNothing);
      expect(find.text('读取中…'), findsOneWidget);

      controller.disconnect();
      otherCameraRequest.complete(preview);
      await tester.pumpAndSettle();
      expect(find.text('未连接'), findsOneWidget);
      expect(find.text('Alpha 7C'), findsNothing);
      expect(find.text('E PZ 16-50mm F3.5-5.6 OSS'), findsNothing);
      expect(requested, hasLength(3));
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );

  testWidgets(
    'edge swipe and release share one About transition',
    (tester) async {
      const size = Size(390, 844);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final controller = buildTestController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(body: SettingsPage(controller: controller)),
        ),
      );
      final entry = find.text('关于我们');
      await tester.scrollUntilVisible(entry, 200);
      await tester.pumpAndSettle();
      await tester.tap(entry);
      await tester.pumpAndSettle();

      final page = find.byType(AboutPage);
      final route = ModalRoute.of(tester.element(page))!;
      final android =
          Theme.of(tester.element(page)).platform == TargetPlatform.android;

      Future<TestGesture?> start(double fraction) async {
        if (android) {
          route.handleStartBackGesture(progress: 1);
          route.handleUpdateBackGestureProgress(progress: 1 - fraction);
          await tester.pump();
          return null;
        }
        final gesture = await tester.startGesture(const Offset(3, 400));
        await gesture.moveBy(Offset(size.width * fraction, 0));
        await tester.pump();
        return gesture;
      }

      final short = await start(.25);
      expect(route.animation!.value, closeTo(.75, .01));
      if (short == null) {
        route.handleCancelBackGesture();
      } else {
        await short.up();
      }
      await tester.pumpAndSettle();
      expect(route.animation!.value, 1);
      expect(page, findsOneWidget);

      final long = await start(.60);
      expect(route.animation!.value, closeTo(.40, .01));
      if (long == null) {
        route.handleCommitBackGesture();
      } else {
        await long.up();
      }
      await tester.pump();
      expect(route.animation!.value, closeTo(.40, .02));
      await tester.pumpAndSettle();
      expect(page, findsNothing);
      expect(entry.hitTestable(), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
}

Future<void> _openAbout(
  WidgetTester tester,
  CameraController controller, {
  Size size = const Size(390, 844),
  double scale = 1,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: scale,
        maxScaleFactor: scale,
        child: child!,
      ),
      home: AboutPage(controller: controller),
    ),
  );
  await tester.pumpAndSettle();
}
