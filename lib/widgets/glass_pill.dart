import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../app/app_theme.dart';
import 'motion_widgets.dart';

/// Shared glass surface and press feedback for import and header controls.
class GlassPill extends StatelessWidget {
  const GlassPill({
    super.key,
    required this.child,
    this.onTap,
    this.semanticLabel,
    this.height = AppSizes.transferPillHeight,
    this.padding = const EdgeInsets.fromLTRB(10, 0, 16, 0),
  });

  static const labelStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w600,
    color: AppColors.ink,
    fontFeatures: AppText.tabular,
  );
  static const countStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w500,
    color: AppColors.ink3,
    fontFeatures: AppText.tabular,
  );

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final double height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(height / 2);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      onTap: onTap,
      child: Pressable(
        onTap: onTap,
        scale: 0.96,
        child: ClipRRect(
          borderRadius: radius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
            child: Container(
              height: height,
              padding: padding,
              decoration: BoxDecoration(
                color: AppColors.glass,
                borderRadius: radius,
                border: Border.all(color: AppColors.ink.withValues(alpha: 0.1)),
              ),
              child: Center(widthFactor: 1, child: child),
            ),
          ),
        ),
      ),
    );
  }
}
