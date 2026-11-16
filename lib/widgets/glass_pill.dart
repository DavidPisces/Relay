import 'dart:ui';

import 'package:flutter/material.dart';

import '../app/app_theme.dart';

/// A frosted floating control meant to sit *inside* a photo.
///
/// A blurred, translucent fill and soft shadow keep the control legible on
/// both bright and dark frames, without a border or an inner rim.
class GlassPill extends StatelessWidget {
  const GlassPill({
    super.key,
    required this.child,
    this.onTap,
    this.height = 40,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.borderRadius = AppRadius.md,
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
              highlightColor: AppColors.ink.withValues(alpha: 0.10),
              child: Container(
                height: height,
                padding: padding,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  color: const Color(0x66151311),
                  border: Border.all(
                    color: AppColors.ink.withValues(alpha: 0.12),
                  ),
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
