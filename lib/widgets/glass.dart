import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Rounded frosted panel used by floating cards, sheets and dialogs.
///
/// Thin adapter over the package's [GlassContainer]: call sites keep the
/// radius/padding vocabulary they had, while the material itself is rendered
/// by `liquid_glass_widgets` instead of a hand-rolled `BackdropFilter`.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(24)),
    this.blurSigma = 22,
    this.tint = Colors.white,
    this.opacity = 0.74,
    this.borderColor = const Color(0x66FFFFFF),
    this.padding = EdgeInsets.zero,
    this.boxShadow,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blurSigma;
  final Color tint;
  final double opacity;

  /// Kept for call-site compatibility; the package draws its own rim.
  final Color borderColor;

  final EdgeInsetsGeometry padding;
  final List<BoxShadow>? boxShadow;

  @override
  Widget build(BuildContext context) {
    final panel = GlassContainer(
      shape: _shapeFor(borderRadius),
      settings: LiquidGlassSettings(
        blur: blurSigma,
        glassColor: tint.withValues(alpha: opacity.clamp(0.0, 1.0)),
      ),
      padding: padding,
      child: child,
    );

    if (boxShadow == null) return panel;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: boxShadow,
      ),
      child: panel,
    );
  }
}

/// A full-width frosted bar, used by floating action areas such as the
/// download page's batch controls.
class FrostedBar extends StatelessWidget {
  const FrostedBar({
    super.key,
    required this.child,
    this.blurSigma = 24,
    this.tint = Colors.white,
    this.opacity = 0.82,
    this.borderColor = const Color(0x73FFFFFF),
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final double blurSigma;
  final Color tint;
  final double opacity;

  /// Kept for call-site compatibility; the package draws its own rim.
  final Color borderColor;

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return GlassContainer(
      shape: const LiquidRoundedRectangle(borderRadius: 0),
      settings: LiquidGlassSettings(
        blur: blurSigma,
        glassColor: tint.withValues(alpha: opacity.clamp(0.0, 1.0)),
      ),
      padding: padding,
      child: child,
    );
  }
}

LiquidShape _shapeFor(BorderRadius radius) {
  final top = radius.topLeft;
  final bottom = radius.bottomLeft;
  final uniform =
      radius.topRight == top &&
      radius.bottomRight == bottom &&
      top == bottom;
  if (uniform) {
    return LiquidRoundedSuperellipse(borderRadius: top.x);
  }
  return LiquidVerticalRoundedRectangle(
    topRadius: top.x,
    bottomRadius: bottom.x,
  );
}
