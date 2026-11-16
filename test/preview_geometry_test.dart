import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/features/album/preview_geometry.dart';

void main() {
  test('native zoom uses contain fit and physical screen density', () {
    expect(
      previewNativeScale(const Size(6000, 4000), const Size(400, 800), 3),
      5,
    );
    expect(
      previewNativeScale(const Size(4000, 6000), const Size(400, 800), 2),
      5,
    );
    expect(
      previewNativeScale(const Size(200, 100), const Size(400, 800), 3),
      1,
    );
    expect(previewNativeScale(Size.zero, const Size(400, 800), 3), 1);
  });
  test('corner zoom never exposes space outside the viewport child', () {
    const size = Size(400, 800);
    for (final point in [
      Offset.zero,
      const Offset(400, 800),
      const Offset(399, 1),
    ]) {
      final matrix = previewZoomAt(Matrix4.identity(), size, point, 2.5);
      final t = matrix.getTranslation();
      expect(t.x, inInclusiveRange(-600, 0));
      expect(t.y, inInclusiveRange(-1200, 0));
      final reset = previewZoomAt(matrix, size, point, 1);
      expect(reset, Matrix4.identity());
    }
  });
  test('only outward horizontal movement at a boundary requests a page', () {
    const size = Size(400, 800);
    final left = previewZoomTransform(size, Offset.zero, 2.5);
    final right = previewZoomTransform(size, const Offset(-600, 0), 2.5);
    final middle = previewZoomTransform(size, const Offset(-300, 0), 2.5);
    expect(previewOutwardEdge(left, size, 10), 1);
    expect(previewOutwardEdge(left, size, -10), 0);
    expect(previewOutwardEdge(right, size, -10), -1);
    expect(previewOutwardEdge(right, size, 10), 0);
    expect(previewOutwardEdge(middle, size, 10), 0);
    expect(previewOutwardEdge(middle, size, -10), 0);
  });
}
