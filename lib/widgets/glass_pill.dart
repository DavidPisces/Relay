import 'dart:ui';

import 'package:flutter/material.dart';

/// A frosted floating control meant to sit *inside* a photo.
///
/// A solid white surface reads as a sticker glued on top of the picture; a
/// blurred tint lets the photo pass through while the border and the inner
/// highlight keep the edge legible on both bright and dark frames.
///
/// The contrast comes from the border, not from the fill: a plain dark tint
/// disappears into a night shot without it.
class GlassPill extends StatelessWidget {
  const GlassPill({
    super.key,
    required this.child,
    this.onTap,
    this.height = 38,
    this.padding = const EdgeInsets.symmetric(horizontal: 15),
    this.borderRadius = 13,
    this.blur = 22,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double height;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const [
          BoxShadow(
            color: Color(0x2E000000),
            blurRadius: 20,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onTap,
              splashFactory: NoSplash.splashFactory,
              splashColor: Colors.transparent,
              highlightColor: Colors.white.withValues(alpha: 0.10),
              child: Container(
                height: height,
                padding: padding,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  color: const Color(0x57141414),
                  border: Border.all(color: const Color(0x45FFFFFF)),
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
