import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/app_theme.dart';
import 'package:iem_app/features/connect/poster_page.dart';
import 'package:iem_app/features/connect/poster_swipe_shader.dart';
import 'package:iem_app/state/camera_controller.dart';

import 'test_helpers.dart';

void main() {
  test('focus pull: whole-image defocus is light and mirrors by direction', () {
    // At rest nothing is blurred.
    expect(posterSwipeOutgoingBlur(0), 0);
    expect(posterSwipeIncomingBlur(1), 0);
    expect(posterSwipeEnvelope(0), 0);
    expect(posterSwipeEnvelope(1), closeTo(0, 1e-6));

    // Swiping left (p rising) and right (p falling) see the same curves,
    // just with the two photos' roles swapped.
    for (var i = 0; i <= 10; i++) {
      final p = i / 10;
      expect(
        posterSwipeOutgoingBlur(p),
        closeTo(posterSwipeIncomingBlur(1 - p), 1e-9),
      );
      expect(posterSwipeEnvelope(p), closeTo(posterSwipeEnvelope(1 - p), 1e-9));
    }

    // Monotonic: the photo being left only goes softer.
    var prev = 0.0;
    for (var i = 1; i <= 10; i++) {
      final cur = posterSwipeOutgoingBlur(i / 10);
      expect(cur, greaterThanOrEqualTo(prev));
      prev = cur;
    }

    // Away from the seam a photo never goes past a light defocus, so there is
    // always something legible mid-swipe.
    expect(posterSwipeOutgoingBlur(0.5), lessThanOrEqualTo(6));
    expect(posterSwipeIncomingBlur(0.5), lessThanOrEqualTo(6));
    // The heavy blur lives on the seam and peaks mid-swipe.
    expect(
      kPosterSwipeSeamBlurSigma * posterSwipeEnvelope(0.5),
      greaterThan(posterSwipeOutgoingBlur(0.5) * 3),
    );
  });

  test('cross-fade band sits inside the seam blur peak', () {
    // At the edge of the cross-fade the seam blur is still ≥ ~60 % of its
    // peak, so a half-transparent pixel is always a blurred one.
    final halfFeather = kPosterSwipeFeatherRatio / 2;
    final q = halfFeather / kPosterSwipeBlurBandRatio;
    expect(math.exp(-q * q), greaterThan(0.6));
  });

  test('velocity blur is bounded', () {
    expect(posterSwipeVelocityBlur(0), 0);
    expect(posterSwipeVelocityBlur(-1), posterSwipeVelocityBlur(1));
    expect(posterSwipeVelocityBlur(100), kPosterSwipeMaxVelocityBlur);
  });

  test(
    'posterSwipeSeamCenter hides incoming page at 0 and covers fully at 1',
    () {
      const width = 412.0;
      const feather = width * kPosterSwipeFeatherRatio;
      final startCenter = posterSwipeSeamCenter(
        viewportWidth: width,
        featherWidth: feather,
        frac: 0.0,
      );
      expect(startCenter - feather * 0.5, closeTo(width, 1e-6));

      final midCenter = posterSwipeSeamCenter(
        viewportWidth: width,
        featherWidth: feather,
        frac: 0.5,
      );
      expect(midCenter, closeTo(width * 0.5, 1e-6));

      final endCenter = posterSwipeSeamCenter(
        viewportWidth: width,
        featherWidth: feather,
        frac: 1.0,
      );
      expect(endCenter + feather * 0.5, closeTo(0.0, 1e-6));
    },
  );

  testWidgets(
    'swiping either way runs the focus-pull stage and settles back to one sharp photo',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = buildTestController();
      addTearDown(controller.dispose);
      controller.debugSeed(
        phase: ConnectionPhase.connected,
        device: testDevice(),
        photos: [
          testPhoto(filename: 'DSC00001.JPG'),
          testPhoto(filename: 'DSC00002.JPG'),
          testPhoto(filename: 'DSC00003.JPG'),
        ],
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(body: PosterPage(controller: controller)),
        ),
      );
      await tester.pumpAndSettle();

      final stage = find.byKey(const ValueKey('poster-swipe-stage'));
      PosterSwipeFrame frame() =>
          tester.widget<PosterSwipeShaderStage>(stage).frame!;

      // At rest: one sharp photo, no transition stage.
      expect(stage, findsNothing);
      expect(find.byKey(const ValueKey('poster-seam-mask')), findsNothing);

      // Start dragging right-to-left (towards next photo).
      final pagerFinder = find.byKey(const ValueKey('poster-pages'));
      final gesture = await tester.startGesture(tester.getCenter(pagerFinder));
      // The first move past touch slop only claims the drag.
      await gesture.moveBy(const Offset(-20, 0));
      await gesture.moveBy(const Offset(-100, 0));
      await tester.pump();

      // Mid-swipe the stage is up. Tests have no compiled shader, so the
      // widget fallback renders: both photos blurred, joined by the seam mask.
      expect(stage, findsOneWidget);
      expect(find.byKey(const ValueKey('poster-seam-mask')), findsOneWidget);

      // Right-to-left, early: the current photo (A) is still the sharper one,
      // the next (B) is still out of focus, and the seam is entering from
      // the right.
      var f = frame();
      expect(f.frac, inExclusiveRange(0.0, 0.5));
      expect(f.blurA, lessThan(f.blurB));
      expect(f.seamCenter, greaterThan(200));

      final filterA = find.descendant(
        of: find.byKey(const ValueKey('poster-swipe-a')),
        matching: find.byType(ImageFiltered),
      );
      final filterB = find.descendant(
        of: find.byKey(const ValueKey('poster-swipe-b')),
        matching: find.byType(ImageFiltered),
      );
      expect(filterA, findsOneWidget);
      expect(filterB, findsOneWidget);

      // Complete swipe to page 1.
      await gesture.moveBy(const Offset(-220, 0));
      await gesture.up();
      await tester.pumpAndSettle();

      final pager = tester.widget<PageView>(pagerFinder);
      expect(pager.controller?.page, closeTo(1.0, 0.01));
      expect(stage, findsNothing);

      // Now drag left-to-right (back towards previous photo).
      final backGesture = await tester.startGesture(
        tester.getCenter(pagerFinder),
      );
      await backGesture.moveBy(const Offset(20, 0));
      await backGesture.moveBy(const Offset(120, 0));
      await tester.pump();

      expect(stage, findsOneWidget);
      expect(find.byKey(const ValueKey('poster-seam-mask')), findsOneWidget);

      // Left-to-right from page 1: the previous photo is A and the current is
      // B. The current one is now the sharper, about to go soft; the previous
      // one is coming into focus from the left.
      f = frame();
      expect(f.frac, inExclusiveRange(0.5, 1.0));
      expect(f.blurB, lessThan(f.blurA));
      expect(f.seamCenter, lessThan(200));
      expect(filterA, findsOneWidget);
      expect(filterB, findsOneWidget);

      await backGesture.moveBy(const Offset(200, 0));
      await backGesture.up();
      await tester.pumpAndSettle();
      expect(pager.controller?.page, closeTo(0.0, 0.01));
      expect(stage, findsNothing);
    },
  );
}
