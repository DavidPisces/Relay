import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/app_theme.dart';
import 'package:iem_app/app/motion.dart';
import 'package:iem_app/core/images/thumb_image.dart';
import 'package:iem_app/features/connect/poster_page.dart';
import 'package:iem_app/state/camera_controller.dart';

import 'test_helpers.dart';

/// A poster image whose load the test controls: it resolves only when the
/// test says so, synchronously when [sync] is set (an image already decoded
/// in memory), or fails.
class _GatedImage extends ImageProvider<_GatedImage> {
  _GatedImage(this.id);

  final String id;
  final Completer<ImageInfo> gate = Completer<ImageInfo>();
  ImageInfo? sync;

  @override
  Future<_GatedImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_GatedImage>(this);

  @override
  ImageStreamCompleter loadImage(_GatedImage key, ImageDecoderCallback decode) {
    final ready = sync;
    return OneFrameImageStreamCompleter(
      ready != null ? SynchronousFuture<ImageInfo>(ready) : gate.future,
    );
  }
}

void main() {
  late Map<String, _GatedImage> images;
  late ui.Image picture;

  setUp(() {
    images = {};
    posterImageResolver =
        ({required String id, required String profile, required String url}) =>
            images.putIfAbsent(id, () => _GatedImage(id));
  });

  tearDown(() {
    posterImageResolver = posterImageFor;
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  });

  Future<CameraController> pumpPoster(
    WidgetTester tester, {
    bool reduceMotion = false,
    ValueNotifier<bool>? tickers,
    void Function()? beforePump,
  }) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    picture = (await tester.runAsync(
      () => createTestImage(width: 8, height: 8),
    ))!;
    final controller = buildTestController();
    addTearDown(controller.dispose);
    controller.debugSeed(
      phase: ConnectionPhase.connected,
      device: testDevice(),
      photos: [
        testPhoto(filename: 'DSC00001.JPG'),
        testPhoto(filename: 'DSC00002.JPG'),
      ],
    );
    beforePump?.call();
    final enabled = tickers ?? ValueNotifier<bool>(true);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
          ).copyWith(disableAnimations: reduceMotion),
          child: ValueListenableBuilder<bool>(
            valueListenable: enabled,
            builder: (context, on, child) =>
                TickerMode(enabled: on, child: child!),
            child: Scaffold(body: PosterPage(controller: controller)),
          ),
        ),
      ),
    );
    return controller;
  }

  _GatedImage opening() => images['item-DSC00001.JPG']!;

  Finder reveal() => find.byKey(const ValueKey('poster-reveal'));

  double revealOpacity(WidgetTester tester) =>
      tester.widget<Opacity>(reveal()).opacity;

  double revealScale(WidgetTester tester) => tester
      .widget<Transform>(
        find.descendant(of: reveal(), matching: find.byType(Transform)).first,
      )
      .transform
      .getMaxScaleOnAxis();

  /// Opacity of the details' entrance (the date, lens and import action).
  /// Effective opacity of the details (the entrance rise times the drag
  /// fade), i.e. what the user sees.
  double metaOpacity(WidgetTester tester) => tester
      .widgetList<Opacity>(
        find.ancestor(
          of: find.byKey(const ValueKey('poster-meta')),
          matching: find.byType(Opacity),
        ),
      )
      .fold(1.0, (value, widget) => value * widget.opacity);

  ImageInfo frame() => ImageInfo(image: picture.clone());

  testWidgets('a slow photo stays hidden, then develops in once it decodes', (
    tester,
  ) async {
    await pumpPoster(tester);
    await tester.pump();

    // Mounted, still decoding: nothing has started, nothing has been spent.
    await tester.pump(const Duration(milliseconds: 900));
    expect(revealOpacity(tester), 0);
    expect(revealScale(tester), closeTo(1.05, 1e-9));
    expect(metaOpacity(tester), 0);

    // The details stop waiting after the patience window; the photo does not.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(kPosterEntranceSpan);
    expect(metaOpacity(tester), 1);
    expect(revealOpacity(tester), 0);

    // A long time later the first frame arrives over the camera's Wi-Fi.
    await tester.pump(const Duration(seconds: 3));
    expect(revealOpacity(tester), 0);
    opening().gate.complete(frame());
    await tester.pump(); // stream delivers the frame
    // The decoded frame is painted hidden first; the develop starts after it.
    expect(revealOpacity(tester), 0);
    expect(revealScale(tester), closeTo(1.05, 1e-9));

    await tester.pump(); // post-frame: forward(from: 0)
    await tester.pump(); // the ticker's first frame sets its start time
    await tester.pump(const Duration(milliseconds: 60));
    final early = revealScale(tester);
    expect(early, lessThan(1.05));
    expect(early, greaterThan(1.0));
    expect(revealOpacity(tester), greaterThan(0));
    expect(revealOpacity(tester), lessThan(1));

    // Scale keeps easing down to rest across the whole develop.
    await tester.pump(const Duration(milliseconds: 200));
    final mid = revealScale(tester);
    expect(mid, lessThan(early));
    expect(revealOpacity(tester), 1);

    await tester.pump(Motion.develop);
    await tester.pump();
    // Finished: the reveal wrapper leaves the tree for good.
    expect(reveal(), findsNothing);
    expect(find.byKey(const ValueKey('poster-image')), findsWidgets);
  });

  testWidgets('a photo already in memory still plays the full develop', (
    tester,
  ) async {
    await pumpPoster(
      tester,
      // Decoded before the poster mounts: delivered synchronously.
      beforePump: () =>
          images['item-DSC00001.JPG'] = _GatedImage('item-DSC00001.JPG')
            ..sync = ImageInfo(image: picture),
    );

    // First frame: laid out, hidden, at the starting scale.
    expect(revealOpacity(tester), 0);
    expect(revealScale(tester), closeTo(1.05, 1e-9));

    await tester.pump(); // post-frame: forward(from: 0)
    await tester.pump(); // ticker start
    await tester.pump(const Duration(milliseconds: 100));
    expect(revealScale(tester), lessThan(1.05));
    expect(revealScale(tester), greaterThan(1.0));
    expect(revealOpacity(tester), greaterThan(0));

    // The details follow the photo, not a timer: they are already rising
    // well inside the patience window.
    await tester.pump(const Duration(milliseconds: 400));
    expect(metaOpacity(tester), greaterThan(0));

    await tester.pumpAndSettle();
    expect(reveal(), findsNothing);
    expect(metaOpacity(tester), 1);

    // It plays once: paging away and back is navigation, not an arrival.
    await tester.drag(
      find.byKey(const ValueKey('poster-pages')),
      const Offset(-400, 0),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('poster-pages')),
      const Offset(400, 0),
    );
    await tester.pump();
    expect(reveal(), findsNothing);
    await tester.pumpAndSettle();
  });

  testWidgets('a failed photo releases the details without waiting', (
    tester,
  ) async {
    await pumpPoster(tester);
    await tester.pump();
    opening().gate.completeError(StateError('camera went away'));
    await tester.pump();
    await tester.pump(); // post-frame: the reveal is skipped
    await tester.pump(); // the details' rise starts ticking
    // Well before the patience window would have fired, the details are
    // already on their way in...
    await tester.pump(const Duration(milliseconds: 500));
    expect(metaOpacity(tester), greaterThan(0));
    // ...and they come to rest once the entrance has played.
    await tester.pump(kPosterEntranceSpan);
    expect(metaOpacity(tester), 1);
    expect(reveal(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a photo that lands on a hidden tab develops when it shows', (
    tester,
  ) async {
    final tickers = ValueNotifier<bool>(false);
    addTearDown(tickers.dispose);
    await pumpPoster(tester, tickers: tickers);
    await tester.pump();

    opening().gate.complete(frame());
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    // Not burned in the background.
    expect(revealOpacity(tester), 0);

    tickers.value = true;
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(revealScale(tester), lessThan(1.05));
    expect(revealOpacity(tester), greaterThan(0));
    await tester.pumpAndSettle();
    expect(reveal(), findsNothing);
  });

  testWidgets('reduced motion keeps only a short fade', (tester) async {
    await pumpPoster(tester, reduceMotion: true);
    await tester.pump();
    opening().gate.complete(frame());
    await tester.pump();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(revealScale(tester), 1.0);
    expect(revealOpacity(tester), greaterThan(0));
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump();
    expect(reveal(), findsNothing);
    await tester.pumpAndSettle();
  });
}
