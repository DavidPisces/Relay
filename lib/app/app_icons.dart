import 'package:flutter/material.dart';

import 'app_theme.dart';

enum CameraGlyphVariant { detail, compact, navigation }

/// Hand-drawn camera/album marks matching the line-art icons in the prototype.
class CameraGlyph extends StatelessWidget {
  const CameraGlyph({
    super.key,
    this.size = 66,
    this.color = AppColors.ink,
    this.variant = CameraGlyphVariant.detail,
    this.strokeWidth,
  });

  final double size;
  final Color color;
  final CameraGlyphVariant variant;
  final double? strokeWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _CameraGlyphPainter(
          color: color,
          variant: variant,
          strokeWidth:
              strokeWidth ?? (variant == CameraGlyphVariant.detail ? 1.7 : 1.8),
        ),
      ),
    );
  }
}

class _CameraGlyphPainter extends CustomPainter {
  _CameraGlyphPainter({
    required this.color,
    required this.variant,
    required this.strokeWidth,
  });

  final Color color;
  final CameraGlyphVariant variant;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final viewBox = variant == CameraGlyphVariant.detail ? 64.0 : 24.0;
    canvas.save();
    canvas.scale(size.width / viewBox, size.height / viewBox);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final body = Path();
    if (variant == CameraGlyphVariant.detail) {
      body
        ..moveTo(7, 19)
        ..lineTo(19, 19)
        ..lineTo(24, 12)
        ..lineTo(41, 12)
        ..lineTo(46, 19)
        ..lineTo(57, 19)
        ..lineTo(57, 52)
        ..lineTo(7, 52)
        ..close();
      canvas.drawPath(body, paint);
      canvas.drawCircle(const Offset(32, 35), 11, paint);
      canvas.drawLine(const Offset(48, 25), const Offset(51, 25), paint);
    } else {
      if (variant == CameraGlyphVariant.compact) {
        body
          ..moveTo(3, 7)
          ..lineTo(7, 7)
          ..lineTo(8.5, 5)
          ..lineTo(15.5, 5)
          ..lineTo(17, 7)
          ..lineTo(21, 7)
          ..lineTo(21, 20)
          ..lineTo(3, 20)
          ..close();
        canvas.drawPath(body, paint);
        canvas.drawCircle(const Offset(12, 13), 4, paint);
      } else {
        body
          ..moveTo(3, 7)
          ..lineTo(7, 7)
          ..lineTo(9, 4)
          ..lineTo(15, 4)
          ..lineTo(17, 7)
          ..lineTo(21, 7)
          ..lineTo(21, 20)
          ..lineTo(3, 20)
          ..close();
        canvas.drawPath(body, paint);
        canvas.drawCircle(const Offset(12, 13), 4, paint);
      }
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CameraGlyphPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.variant != variant ||
      oldDelegate.strokeWidth != strokeWidth;
}

/// A detailed line-art Sony Alpha-style mirrorless camera for the connect page.
class SonyCameraGlyph extends StatelessWidget {
  const SonyCameraGlyph({
    super.key,
    this.size = 104,
    this.color = AppColors.ink,
    this.accentColor = AppColors.accent,
    this.strokeWidth = 1.6,
  });

  final double size;
  final Color color;
  final Color accentColor;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _SonyCameraGlyphPainter(
          color: color,
          accentColor: accentColor,
          strokeWidth: strokeWidth,
        ),
      ),
    );
  }
}

class _SonyCameraGlyphPainter extends CustomPainter {
  _SonyCameraGlyphPainter({
    required this.color,
    required this.accentColor,
    required this.strokeWidth,
  });

  final Color color;
  final Color accentColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 96, size.height / 96);

    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final detail = Paint()
      ..color = color.withValues(alpha: 0.42)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth * 0.72
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final accent = Paint()
      ..color = accentColor.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth * 0.9
      ..strokeCap = StrokeCap.round;

    // Body with the A6000-style central viewfinder hump and a rounded right
    // shoulder.
    final body = Path()
      ..moveTo(10, 39)
      ..lineTo(25, 39)
      ..lineTo(30, 31)
      ..lineTo(52, 31)
      ..lineTo(57, 39)
      ..lineTo(86, 39)
      ..quadraticBezierTo(90, 39, 90, 43)
      ..lineTo(90, 78)
      ..quadraticBezierTo(90, 82, 86, 82)
      ..lineTo(12, 82)
      ..quadraticBezierTo(8, 82, 8, 78)
      ..lineTo(8, 43)
      ..quadraticBezierTo(8, 39, 10, 39)
      ..close();
    canvas.drawPath(body, line);

    // Hot shoe, shutter button and mode dial.
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(36, 25, 12, 6),
        const Radius.circular(1.4),
      ),
      detail,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(14, 33.5, 10, 5.5),
        const Radius.circular(2.6),
      ),
      line,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(73, 33.5, 10, 5.5),
        const Radius.circular(2.6),
      ),
      line,
    );
    canvas.drawLine(const Offset(78, 36.3), const Offset(78, 38.8), detail);

    // Grip seam on the left shoulder.
    final grip = Path()
      ..moveTo(18, 44)
      ..quadraticBezierTo(22, 56, 19, 71)
      ..quadraticBezierTo(18, 76, 14, 78);
    canvas.drawPath(grip, detail);
    canvas.drawLine(const Offset(13, 46), const Offset(13, 72), detail);

    // Lens barrel: outer mount, focus ring and the glass element.
    const lensCenter = Offset(49, 62);
    canvas.drawCircle(lensCenter, 17.5, line);
    canvas.drawCircle(lensCenter, 13, detail);
    canvas.drawCircle(lensCenter, 8.5, line);

    // A small cool highlight makes the glass read as glass.
    canvas.drawArc(
      Rect.fromCircle(center: lensCenter, radius: 10.8),
      -2.85,
      0.85,
      false,
      accent,
    );

    // Lens-release button and the Sony alpha mark. The mark is a path rather
    // than text so it renders identically on every platform and in tests.
    canvas.drawCircle(const Offset(78, 67), 2.2, detail);
    final alpha = Path()
      ..moveTo(81.5, 45)
      ..cubicTo(77.5, 42.5, 71.5, 45, 71.5, 50.8)
      ..cubicTo(71.5, 55.8, 76, 58.2, 80, 55.4)
      ..cubicTo(82, 54, 82.8, 50.2, 82.8, 45.6)
      ..moveTo(82.8, 45.6)
      ..lineTo(81.8, 57.4);
    canvas.drawPath(alpha, accent);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SonyCameraGlyphPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.accentColor != accentColor ||
      oldDelegate.strokeWidth != strokeWidth;
}

class AlbumGlyph extends StatelessWidget {
  const AlbumGlyph({
    super.key,
    this.size = 23,
    this.color = AppColors.ink,
    this.strokeWidth = 1.8,
  });

  final double size;
  final Color color;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _AlbumGlyphPainter(color: color, strokeWidth: strokeWidth),
      ),
    );
  }
}

class _AlbumGlyphPainter extends CustomPainter {
  _AlbumGlyphPainter({required this.color, required this.strokeWidth});

  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(3, 4, 18, 16),
        const Radius.circular(2),
      ),
      paint,
    );
    canvas.drawCircle(const Offset(8.5, 9), 1.5, paint);
    final mountain = Path()
      ..moveTo(21, 15)
      ..lineTo(16, 10)
      ..lineTo(5, 20);
    canvas.drawPath(mountain, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _AlbumGlyphPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.strokeWidth != strokeWidth;
}

class SettingsGlyph extends StatelessWidget {
  const SettingsGlyph({super.key, this.size = 23, this.color = AppColors.ink});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Icon(Icons.settings_outlined, size: size, color: color);
  }
}
