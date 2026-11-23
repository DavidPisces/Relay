import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/core/cache/thumb_cache_base.dart';
import 'package:iem_app/core/dlna/models.dart';
import 'package:iem_app/core/exif/photo_meta_service.dart';
import 'package:iem_app/app/app_theme.dart';
import 'package:iem_app/features/album/photo_preview_page.dart';
import 'package:iem_app/features/album/preview_geometry.dart';
import 'package:iem_app/features/connect/frosted_poster_text.dart';
import 'package:iem_app/features/album/album_page.dart';
import 'package:iem_app/state/camera_controller.dart';
import 'package:iem_app/state/album_photo.dart';

import 'test_helpers.dart';

AlbumPhoto photo(int i) => AlbumPhoto(
  object: DlnaObject(
    kind: 'item',
    id: 'photo-$i',
    parentId: 'bucket',
    title: 'photo-$i.jpg',
    objectClass: 'image',
    childCount: null,
    res: const [],
  ),
  bucketId: 'bucket',
  bucketTitle: '2026-11-16',
);

Future<void> openViewer(
  WidgetTester tester, {
  Future<void> Function(String)? onBeforeClose,
}) async {
  await tester.binding.setSurfaceSize(const Size(400, 800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final controller = buildTestController();
  addTearDown(controller.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildAppTheme(),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              PhotoPreviewPage.route(
                context: context,
                controller: controller,
                photos: List.generate(5, photo),
                onBeforeClose: onBeforeClose,
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'double tap zooms immediately and restores pre-tap chrome state',
    (tester) async {
      await openViewer(tester);
      final point = tester.getCenter(find.byType(InteractiveViewer).first);
      Future<void> tap(Duration at) async {
        final gesture = await tester.createGesture();
        await gesture.down(point, timeStamp: at);
        await gesture.up(timeStamp: at + const Duration(milliseconds: 10));
        await tester.pump();
      }

      await tap(const Duration(seconds: 1));
      await tap(const Duration(milliseconds: 1120));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
            .transformationController!
            .value
            .getMaxScaleOnAxis(),
        closeTo(2.5, 0.001),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pumpAndSettle();
      expect(find.byTooltip('关闭预览').hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('outward drag pages a zoomed photo without first resetting fit', (
    tester,
  ) async {
    await openViewer(tester);
    final viewer = tester.widget<InteractiveViewer>(
      find.byType(InteractiveViewer).first,
    );
    viewer.transformationController!.value = previewZoomTransform(
      const Size(400, 800),
      const Offset(-600, 0),
      2.5,
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(InteractiveViewer).first,
      const Offset(-120, 0),
    );
    await tester.pumpAndSettle();
    final counter = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('photo-preview-counter')),
        matching: find.byType(Text),
      ),
    );
    expect(counter.textSpan!.toPlainText(), '2 / 5');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('returning from a distant photo reveals its grid Hero', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = buildTestController();
    addTearDown(controller.dispose);
    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: List.generate(90, photo),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(
          body: AlbumPage(controller: controller, onConnectRequested: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('album-photo-photo-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('photo-preview-counter')));
    await tester.pumpAndSettle();
    final scroll = tester.widget<GridView>(find.byType(GridView)).controller!;
    scroll.jumpTo(scroll.position.maxScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('photo-picker-89')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('关闭预览'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('photo-preview')), findsNothing);
    expect(
      find.byKey(const ValueKey('album-photo-photo-89')).hitTestable(),
      findsOneWidget,
    );
  });

  testWidgets('single tap toggles chrome after double-tap debounce window', (
    tester,
  ) async {
    await openViewer(tester);
    final photoArea = find.byType(InteractiveViewer).first;
    await tester.tapAt(tester.getCenter(photoArea));
    await tester.pump();
    final fade = find.ancestor(
      of: find.byTooltip('关闭预览'),
      matching: find.byType(AnimatedOpacity),
    );
    // Does not flicker chrome immediately before double-tap window elapses.
    expect(tester.widget<AnimatedOpacity>(fade.first).opacity, 1);
    await tester.pump(const Duration(milliseconds: 230));
    expect(tester.widget<AnimatedOpacity>(fade.first).opacity, 0);
    await tester.pump(const Duration(milliseconds: 180));
    expect(find.byTooltip('关闭预览').hitTestable(), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'keyboard zoom hides chrome, fit restores it, arrows change pages',
    (tester) async {
      await openViewer(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.equal);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<InteractiveViewer>(find.byType(InteractiveViewer).first)
            .transformationController!
            .value
            .getMaxScaleOnAxis(),
        greaterThan(1),
      );
      expect(find.byTooltip('关闭预览').hitTestable(), findsNothing);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit0);
      await tester.pumpAndSettle();
      expect(find.byTooltip('关闭预览').hitTestable(), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pumpAndSettle();
      final counter = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('photo-preview-counter')),
          matching: find.byType(Text),
        ),
      );
      expect(counter.textSpan!.toPlainText(), '2 / 5');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('upward swipe opens info and counter opens quick picker', (
    tester,
  ) async {
    await openViewer(tester);
    await tester.drag(
      find.byType(InteractiveViewer).first,
      const Offset(0, -150),
    );
    await tester.pumpAndSettle();
    expect(find.text('照片信息'), findsOneWidget);
    await tester.tap(find.byTooltip('关闭照片信息'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('photo-preview-counter')));
    await tester.pumpAndSettle();
    expect(find.text('快速选择 · 1 / 5'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('photo-picker-4')));
    await tester.pumpAndSettle();
    expect(find.text('快速选择 · 1 / 5'), findsNothing);
    final counter = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('photo-preview-counter')),
        matching: find.byType(Text),
      ),
    );
    expect(counter.textSpan!.toPlainText(), '5 / 5');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'unavailable download explains why instead of silently disabling',
    (tester) async {
      await openViewer(tester);
      await tester.tap(find.byTooltip('无可用下载地址'));
      await tester.pump();
      expect(find.text('这张照片没有可用的下载地址，请刷新相册后重试。'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('close awaits grid destination and Escape returns to album', (
    tester,
  ) async {
    final ready = Completer<void>();
    String? destination;
    await openViewer(
      tester,
      onBeforeClose: (id) {
        destination = id;
        return ready.future;
      },
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(destination, 'photo-1');
    expect(find.byKey(const ValueKey('photo-preview')), findsOneWidget);
    ready.complete();
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('photo-preview')), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('the counter sits on the bar without a pill fill', (
    tester,
  ) async {
    await openViewer(tester);
    final counter = tester.widget<Container>(
      find.byKey(const ValueKey('photo-preview-counter')),
    );
    expect(counter.decoration, isNull);
    expect(counter.color, isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the lens is always shown under the date, in the date serif', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(400, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    // A real ILCE-6000 preview carries the lens the camera does not put in
    // the description.
    final meta = PhotoMetaService(
      cache: _EmptyThumbCache(),
      loader: (key, url) async =>
          File('test/fixtures/DSC03235_sm.jpg').readAsBytesSync(),
    );
    final controller = buildTestController(photoMeta: meta);
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                PhotoPreviewPage.route(
                  context: context,
                  controller: controller,
                  photos: List.generate(
                    3,
                    (i) => testPhoto(filename: 'DSC0323$i.JPG'),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final lens = find.byKey(const ValueKey('photo-preview-lens'));
    expect(lens, findsOneWidget);
    final lensText = tester.widget<FrostedPosterText>(lens);
    expect(lensText.text, 'E PZ 16-50mm F3.5-5.6 OSS');
    // The lens shares the date's serif.
    final dateText = tester.widget<FrostedPosterText>(
      find.byKey(const ValueKey('photo-preview-date')),
    );
    expect(lensText.style.fontFamily, kPosterSerifFamily);
    expect(lensText.style.fontFamilyFallback, kPosterSerifFallback);
    expect(lensText.style.fontFamily, dateText.style.fontFamily);

    final date = tester.getTopLeft(
      find.byKey(const ValueKey('photo-preview-date')),
    );
    expect(tester.getTopLeft(lens).dy, greaterThan(date.dy));
    // Nothing sits between the date and the lens: the lens is the first
    // line under the date row, and the collapsed readout follows it. (Here
    // the original never loads, so that readout is the load notice; the
    // camera settings move into the expanded lines.)
    final dateBottom = tester
        .getBottomLeft(find.byKey(const ValueKey('photo-preview-date')))
        .dy;
    final lensTop = tester.getTopLeft(lens).dy;
    expect(lensTop, greaterThanOrEqualTo(dateBottom - 1));
    final next = find.byKey(const ValueKey('photo-preview-notice'));
    expect(next, findsOneWidget);
    expect(tester.getTopLeft(next).dy, greaterThan(lensTop));
    for (final key in ['photo-preview-camera', 'photo-preview-body']) {
      final line = find.byKey(ValueKey(key));
      if (line.evaluate().isNotEmpty) {
        expect(tester.getTopLeft(line).dy, greaterThan(lensTop));
      }
    }
    await tester.pumpWidget(const SizedBox());
  });
}

/// A cache that never has the preview, so the injected loader is the only
/// source of EXIF in the tests.
class _EmptyThumbCache implements ThumbCache {
  @override
  Future<Uint8List?> read(String key) async => null;

  @override
  Future<void> write(String key, Uint8List bytes) async {}
}
