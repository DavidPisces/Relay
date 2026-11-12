import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Builds the frosted slice that fills the poster date.
///
/// A plain "blur, then mix 40% white" recipe only works on a bright photo: on
/// a night shot the slice is dark, the milk barely lifts it, and the date
/// lands as flat grey that carries none of the picture's colour. So the slice
/// is auto-levelled: measure its mean, then scale it until the glyph fill sits
/// at [targetMean]. The hue survives the gain, so the date still reads as
/// "made of this photo" — it just cannot go dark any more.
class FrostedFill {
  FrostedFill._();

  /// Mean luminance the glyph fill is levelled to, 0..1.
  static const double targetMean = 0.66;

  /// How much of the levelled slice is replaced by white at the end.
  static const double milk = 0.34;

  /// Extra saturation on top of the gain, so a warm photo stays warm.
  static const double saturation = 1.0;

  static const double _maxWidth = 480;

  /// Luminance of the slice before levelling, 0..1.
  static Future<double> meanOf(ui.Image image) async {
    final scratch = await _downscale(image, 4);
    try {
      final data = await scratch.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return 0;
      final bytes = data.buffer.asUint8List();
      var total = 0.0;
      for (var i = 0; i < 16; i++) {
        total +=
            0.2126 * bytes[i * 4] +
            0.7152 * bytes[i * 4 + 1] +
            0.0722 * bytes[i * 4 + 2];
      }
      return total / 16 / 255;
    } finally {
      scratch.dispose();
    }
  }

  /// Blurs, levels and milks the photo into the glyph fill.
  static Future<ui.Image> compose(ui.Image source) async {
    final mean = await meanOf(source);
    final gain = (targetMean / math.max(mean, 0.04)).clamp(1.0, 8.0);
    final ratio = math.min(1.0, _maxWidth / source.width);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(ratio, ratio);
    canvas.drawImage(
      source,
      Offset.zero,
      Paint()
        ..colorFilter = _levelledMatrix(gain)
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: 26,
          sigmaY: 26,
          tileMode: TileMode.clamp,
        ),
    );
    canvas.drawRect(
      Rect.fromLTWH(
        0,
        0,
        source.width.toDouble(),
        source.height.toDouble(),
      ),
      Paint()..color = Colors.white.withValues(alpha: milk),
    );
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(
        (source.width * ratio).round(),
        (source.height * ratio).round(),
      );
    } finally {
      picture.dispose();
    }
  }

  /// Saturation around the luma axis, then a gain applied to every channel.
  static ColorFilter _levelledMatrix(double gain) {
    final inv = 1 - saturation;
    const lr = 0.2126;
    const lg = 0.7152;
    const lb = 0.0722;
    return ColorFilter.matrix(<double>[
      (lr * inv + saturation) * gain, lg * inv * gain, lb * inv * gain, 0, 0,
      lr * inv * gain, (lg * inv + saturation) * gain, lb * inv * gain, 0, 0,
      lr * inv * gain, lg * inv * gain, (lb * inv + saturation) * gain, 0, 0,
      0, 0, 0, 1, 0,
    ]);
  }

  static Future<ui.Image> _downscale(ui.Image image, int size) {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Rect.fromLTWH(0, 0, size.toDouble(), size.toDouble()),
      Paint()..filterQuality = FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    return picture.toImage(size, size).whenComplete(picture.dispose);
  }
}
