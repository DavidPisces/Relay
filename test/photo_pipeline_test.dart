import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/app_theme.dart';
import 'package:iem_app/core/cache/thumb_cache.dart';
import 'package:iem_app/core/cache/thumb_cache_io.dart';
import 'package:iem_app/core/dlna/models.dart';
import 'package:iem_app/features/album/album_page.dart';
import 'package:iem_app/features/album/photo_preview_page.dart';
import 'package:iem_app/features/connect/poster_page.dart';
import 'package:iem_app/state/album_photo.dart';
import 'package:iem_app/state/camera_controller.dart';

import 'test_helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory directory;
  late HttpServer camera;
  late Uint8List jpeg;
  late HttpOverrides? httpOverrides;
  final requests = <String, int>{};

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('relay-photo-pipeline');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (call) async => directory.path);
    // Open the shared cache outside a widget test's fake time zone so later
    // tests can reuse its directory Future.
    await thumbCache.read('init');
    httpOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    jpeg = await File('test/fixtures/DSC03235_sm.jpg').readAsBytes();
    camera = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    camera.listen((request) async {
      requests.update(
        request.uri.path,
        (count) => count + 1,
        ifAbsent: () => 1,
      );
      request.response
        ..persistentConnection = false
        ..contentLength = jpeg.length
        ..add(jpeg);
      await request.response.close();
    });
  });

  tearDownAll(() async {
    await camera.close(force: true);
    HttpOverrides.global = httpOverrides;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
    await directory.delete(recursive: true);
  });

  AlbumPhoto makePhoto(String name) {
    final base = 'http://127.0.0.1:${camera.port}';
    return testPhoto(
      filename: '$name.jpg',
      res: [
        DlnaRes(
          url: '$base/$name/thumb',
          protocolInfo: 'http-get:*:image/jpeg:JPEG_SM',
        ),
        DlnaRes(
          url: '$base/$name/original',
          protocolInfo: 'http-get:*:image/jpeg:*',
        ),
      ],
    );
  }

  Future<void> showPage(
    WidgetTester tester,
    List<AlbumPhoto> photos,
    Widget Function(CameraController) page,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = buildTestController();
    addTearDown(controller.dispose);
    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: photos,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: Scaffold(body: page(controller)),
      ),
    );
  }

  Future<RenderImage> waitForImage(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 100; i++) {
      if (finder.evaluate().length == 1) {
        final render = tester.renderObject<RenderImage>(finder);
        if (render.image != null) return render;
      }
      // Socket, file IO and the engine decoder complete outside fake time.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    throw StateError('Image did not decode: $finder. Requests: $requests');
  }

  testWidgets(
    'a corrupt cache is repaired and the grid tile survives an original preview',
    (tester) async {
      final photo = makePhoto('album');
      final preview = photo.preview!;
      final key = '${photo.id}|${preview.profile}';
      final disk = FileThumbCache(
        directory: Directory('${directory.path}/thumbnails'),
      );
      await tester.runAsync(
        () => disk.write(key, Uint8List.fromList([1, 2, 3])),
      );

      await showPage(
        tester,
        [photo],
        (controller) =>
            AlbumPage(controller: controller, onConnectRequested: () {}),
      );
      final tile = find.byKey(ValueKey('album-photo-${photo.id}'));
      final thumbnail = find.descendant(
        of: tile,
        matching: find.byType(RawImage),
      );
      final gridImage = (await waitForImage(tester, thumbnail)).image!.clone();
      addTearDown(gridImage.dispose);
      final cache = PaintingBinding.instance.imageCache;
      final originalKey = NetworkImage(photo.original!.url);

      await tester.tap(tile);
      await tester.pump();
      final original = await waitForImage(
        tester,
        find.byKey(const ValueKey('photo-preview-original')),
      );
      expect(original.image!.width, greaterThan(gridImage.width));
      expect(cache.statusForKey(originalKey).untracked, isTrue);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('关闭预览'));
      await tester.pumpAndSettle();
      expect(
        tester.renderObject<RenderImage>(thumbnail).image!.isCloneOf(gridImage),
        isTrue,
      );
      expect(requests['/album/thumb'], 1);
      expect(requests['/album/original'], 1);
      // Cache persistence is deliberately asynchronous with respect to paint.
      Uint8List? repaired;
      for (var i = 0; i < 100; i++) {
        repaired = await tester.runAsync<Uint8List?>(() => disk.read(key));
        if (repaired?.lengthInBytes == jpeg.length) break;
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(repaired?.lengthInBytes, jpeg.length);
    },
  );

  testWidgets(
    'the recent strip keeps the first batch decoded and releases later tiles',
    (tester) async {
      final photos = List.generate(12, (i) => makePhoto('strip-$i'));
      final disk = FileThumbCache(
        directory: Directory('${directory.path}/thumbnails'),
      );
      await tester.runAsync(() async {
        for (final photo in photos) {
          await disk.write('${photo.id}|${photo.preview!.profile}', jpeg);
        }
      });
      await showPage(
        tester,
        photos,
        (controller) => PosterPage(controller: controller),
      );
      final strip = find.byKey(const ValueKey('recent-strip'));
      final tile = find.byKey(const ValueKey('recent-photo-0'));
      final thumbnail = find.descendant(
        of: tile,
        matching: find.byType(RawImage),
      );
      final first = (await waitForImage(tester, thumbnail)).image!.clone();
      addTearDown(first.dispose);
      expect(first.width, 160);
      final firstElement = tester.element(thumbnail);
      final scroller = tester.widget<ListView>(strip).controller!;
      final pager = tester
          .widget<PageView>(find.byKey(const ValueKey('poster-pages')))
          .controller!;

      await tester.drag(strip, const Offset(-240, 0));
      await tester.pumpAndSettle();
      expect(scroller.offset, greaterThan(0));
      expect(pager.page, 0);

      scroller.jumpTo(scroller.position.maxScrollExtent - 60);
      await tester.pumpAndSettle();
      await tester.drag(strip, const Offset(-95, 0));
      await tester.pumpAndSettle();
      scroller.jumpTo(scroller.position.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(tile.hitTestable(), findsNothing);
      final lastTile = find.byKey(const ValueKey('recent-photo-11'));
      await waitForImage(
        tester,
        find.descendant(of: lastTile, matching: find.byType(RawImage)),
      );
      PaintingBinding.instance.imageCache.clear();
      scroller.jumpTo(0);
      await tester.pumpAndSettle();

      expect(lastTile, findsNothing);
      expect(identical(tester.element(thumbnail), firstElement), isTrue);
      expect(
        tester.renderObject<RenderImage>(thumbnail).image!.isCloneOf(first),
        isTrue,
      );
    },
  );

  testWidgets('the viewer loads JPEG_LRG first and ORG only after a zoom', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final base = 'http://127.0.0.1:${camera.port}';
    final photo = testPhoto(
      filename: 'tiered.jpg',
      res: [
        DlnaRes(
          url: '$base/tiered/lrg',
          protocolInfo: 'http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_LRG',
        ),
        DlnaRes(
          url: '$base/tiered/thumb',
          protocolInfo: 'http-get:*:image/jpeg:DLNA.ORG_PN=JPEG_SM',
        ),
        DlnaRes(
          url: '$base/tiered/original',
          protocolInfo: 'http-get:*:image/jpeg:*',
        ),
      ],
    );
    final controller = buildTestController();
    addTearDown(controller.dispose);
    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [photo],
    );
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
                  photos: [photo],
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    // Do not pumpAndSettle here: the loading badge's indeterminate ring
    // schedules frames while the real HTTP request is still in flight.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // The fast pass paints the large JPEG; the original is not requested just
    // because the page has settled.
    final view = await waitForImage(
      tester,
      find.byKey(const ValueKey('photo-preview-view')),
    );
    final viewWidth = view.image!.width;
    expect(requests['/tiered/lrg'], 1);
    expect(requests['/tiered/original'], isNull);

    // A zoom gesture asks for the original in the background and swaps it in
    // when it arrives.
    await tester.sendKeyEvent(LogicalKeyboardKey.equal);
    await tester.pump();
    final original = await waitForImage(
      tester,
      find.byKey(const ValueKey('photo-preview-original')),
    );
    expect(original.image!.width, greaterThanOrEqualTo(viewWidth));
    expect(requests['/tiered/lrg'], 1);
    expect(requests['/tiered/original'], 1);
  });
}
