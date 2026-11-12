import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:iem_app/features/connect/frosted_fill.dart';

/// A solid image of one colour, as raw RGBA.
Future<ui.Image> _solid(int r, int g, int b, {int size = 64}) async {
  final pixels = Uint8List(size * size * 4);
  for (var i = 0; i < size * size; i++) {
    pixels[i * 4] = r;
    pixels[i * 4 + 1] = g;
    pixels[i * 4 + 2] = b;
    pixels[i * 4 + 3] = 255;
  }
  final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
  final descriptor = ui.ImageDescriptor.raw(
    buffer,
    width: size,
    height: size,
    pixelFormat: ui.PixelFormat.rgba8888,
  );
  final codec = await descriptor.instantiateCodec();
  final frame = await codec.getNextFrame();
  return frame.image;
}

Future<double> _meanOf(ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final bytes = data!.buffer.asUint8List();
  var total = 0.0;
  final count = bytes.length ~/ 4;
  for (var i = 0; i < count; i++) {
    total +=
        0.2126 * bytes[i * 4] +
        0.7152 * bytes[i * 4 + 1] +
        0.0722 * bytes[i * 4 + 2];
  }
  return total / count / 255;
}

void main() {
  // The first cut milked a blurred crop with a fixed amount of white. That
  // looked right on a bright frame and turned into flat grey on a night shot —
  // the on-device date measured #7E7671. The fill now levels itself, so the
  // same code has to produce a bright fill from a near-black photo too.
  test('a dark photo still yields a bright glyph fill', () async {
    final source = await _solid(0x26, 0x20, 0x1B);
    final slice = await FrostedFill.compose(source);
    final mean = await _meanOf(slice);
    source.dispose();
    slice.dispose();
    expect(mean, greaterThan(0.60));
    expect(mean, lessThan(0.95));
  });

  test('a bright photo is not blown out', () async {
    final source = await _solid(0xE8, 0xDE, 0xD0);
    final slice = await FrostedFill.compose(source);
    final mean = await _meanOf(slice);
    source.dispose();
    slice.dispose();
    expect(mean, lessThan(0.99));
  });

  test('the fill keeps the photo warm instead of going neutral', () async {
    final source = await _solid(0x3A, 0x24, 0x18);
    final slice = await FrostedFill.compose(source);
    final data = await slice.toByteData(format: ui.ImageByteFormat.rawRgba);
    source.dispose();
    slice.dispose();
    final bytes = data!.buffer.asUint8List();
    expect(bytes[0], greaterThan(bytes[2] + 6));
  });
}
