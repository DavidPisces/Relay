import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/app/app_glyphs.dart';

void main() {
  testWidgets('every glyph path parses and stays inside the 24 grid', (
    tester,
  ) async {
    for (final glyph in AppGlyph.values) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            child: GlyphIcon(glyph, size: 24, color: Colors.white),
          ),
        ),
      );
      // Painting builds the paths; a malformed path throws here.
      expect(tester.takeException(), isNull, reason: glyph.name);
      final painter = tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(GlyphIcon),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter!;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      painter.paint(canvas, const Size.square(24));
      recorder.endRecording().dispose();
    }
  });

  test('the SVG subset parser handles relative and absolute commands', () {
    final path = parseSvgPath('M4 8.6A2.6 2.6 0 0 1 6.6 6h1.5l1.5-2.1V4z');
    final bounds = path.getBounds();
    expect(bounds.left, closeTo(4, 0.01));
    expect(bounds.top, closeTo(3.9, 0.01));
    expect(bounds.right, lessThanOrEqualTo(24));
    expect(
      () => parseSvgPath('M0 0C1 1 2 2 3 3'),
      throwsA(isA<FormatException>()),
    );
  });

  testWidgets('every glyph paints within its box at each design size', (
    tester,
  ) async {
    for (final size in [16.0, 19.0, 20.0, 24.0]) {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Wrap(
            children: [
              for (final glyph in AppGlyph.values)
                GlyphIcon(glyph, size: size, color: Colors.white),
            ],
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      for (final glyph in AppGlyph.values) {
        final box = tester.getSize(
          find.byWidgetPredicate((w) => w is GlyphIcon && w.glyph == glyph),
        );
        expect(box, Size.square(size));
      }
    }
  });

  testWidgets('a glyph keeps its size inside a larger forced box', (
    tester,
  ) async {
    // A disc or button often forces its child to fill it. Material icons
    // stay their size and centre; the glyphs must too.
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 120,
            height: 80,
            child: GlyphIcon(AppGlyph.check, size: 18),
          ),
        ),
      ),
    );
    final paint = find.descendant(
      of: find.byType(GlyphIcon),
      matching: find.byType(CustomPaint),
    );
    expect(tester.getSize(paint), const Size.square(18));
    expect(tester.getCenter(paint), tester.getCenter(find.byType(GlyphIcon)));
  });
}
