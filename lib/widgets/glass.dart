import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:progressive_background_blur/progressive_background_blur.dart';

import '../app/app_theme.dart';

/// Frosted material painted behind a title bar.
///
/// Three regions, all joined with a smoothstep so no hand-off has a slope
/// break (a straight ramp is what makes the material read as a band with a
/// hard edge):
///
/// 1. a denser cap over the status bar, so the content scrolling underneath the
///    system bar cannot be made out through the material;
/// 2. the base material behind the title;
/// 3. the fade-out under the bar.
LinearGradient glassScrimGradient({
  required double holdEnd,
  required double opacity,
  required double capEnd,
  required double capAlpha,
}) {
  final base = Colors.white.withValues(alpha: opacity.clamp(0.0, 1.0));
  final top = Colors.white.withValues(alpha: capAlpha.clamp(0.0, 1.0));
  const samples = 6;

  final stops = <double>[];
  final colors = <Color>[];

  void add(double stop, Color color) {
    final clamped = stop.clamp(0.0, 1.0);
    if (stops.isNotEmpty && clamped <= stops.last) return;
    stops.add(clamped);
    colors.add(color);
  }

  if (capAlpha > opacity && capEnd > 0) {
    for (var i = 0; i <= samples; i++) {
      final u = i / samples;
      final eased = u * u * (3 - 2 * u);
      add(capEnd * u, Color.lerp(top, base, eased)!);
    }
  } else {
    add(0, base);
  }

  add(holdEnd, base);

  for (var i = 1; i <= samples; i++) {
    final u = i / samples;
    final eased = u * u * (3 - 2 * u);
    add(
      holdEnd + (1 - holdEnd) * u,
      base.withValues(alpha: base.a * (1 - eased)),
    );
  }

  return LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: colors,
    stops: stops,
  );
}

/// The continuous blur + white scrim pair used by every title bar.
///
/// The layer is laid out from `-AppSizes.glassTopOverhang` by [GlassHeader] so
/// the top rows of the window are always covered; this widget itself paints
/// the complete band, including the status-bar cap and the fade below the bar.
class ProgressiveGlassLayer extends StatelessWidget {
  const ProgressiveGlassLayer({
    super.key,
    required this.statusBarHeight,
    required this.contentHeight,
    required this.fadeHeight,
    required this.blurSigma,
    required this.scrimOpacity,
    this.overhang = AppSizes.glassTopOverhang,
    this.blurKey,
    this.scrimKey,
  });

  /// Height of the system status bar inset.
  final double statusBarHeight;

  /// Height of the solid part of the bar, excluding the status bar.
  final double contentHeight;

  /// Height of the blur/scrim fade below the bar.
  final double fadeHeight;

  /// Blur strength in physical pixels (the library's unit).
  final double blurSigma;

  /// Opacity of the frosted white material.
  final double scrimOpacity;

  /// Extra rows painted above the bar so the very top of the window is never
  /// left without material.
  final double overhang;

  final Key? blurKey;
  final Key? scrimKey;

  @override
  Widget build(BuildContext context) {
    final solidHeight = statusBarHeight + contentHeight;
    final layerHeight = solidHeight + fadeHeight + overhang;
    final solidStop = (solidHeight + overhang) / layerHeight;

    // The part of the layer that sits behind the system status bar gets a
    // denser white: the base material is deliberately light, and over moving
    // photos that reads as content showing through the system bar.
    final capEnd = statusBarHeight > 0
        ? (statusBarHeight + overhang) / layerHeight
        : 0.0;
    final capAlpha = statusBarHeight > 0
        ? (scrimOpacity + AppSizes.glassStatusCapBoost).clamp(0.0, 0.92)
        : scrimOpacity;

    // Start the blur ramp a little above the bar's bottom edge. The point where
    // the blur stops being constant is a slope break, so it is kept inside the
    // part of the bar that the scrim still covers; otherwise it lines up with
    // the content edge and reads as a horizontal seam.
    final blurBegin = (solidStop - 0.10).clamp(0.0, solidStop);

    return SizedBox.expand(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ProgressiveBlur(
            key: blurKey,
            // Above `begin` the gradient clamps to sigmaStart, so the bar
            // stays uniformly frosted and only the lower part fades out.
            begin: Alignment(0, blurBegin * 2 - 1),
            end: Alignment.bottomCenter,
            sigmaStart: blurSigma,
            sigmaEnd: 0,
          ),
          // The frosted material is painted independently of the shader, so the
          // title keeps its contrast on every renderer, including the platforms
          // where progressive_background_blur degrades to no blur at all.
          DecoratedBox(
            key: scrimKey,
            decoration: BoxDecoration(
              gradient: glassScrimGradient(
                holdEnd: solidStop,
                opacity: scrimOpacity,
                capEnd: capEnd,
                capAlpha: capAlpha,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A title bar backed by continuous progressive blur.
///
/// The header is overlaid on the page: content scrolls behind the blur and
/// fades out through [fadeHeight]. [contentHeight] excludes the status bar; the
/// total header height therefore is `status + contentHeight + fadeHeight`.
class GlassHeader extends StatelessWidget {
  const GlassHeader({
    super.key,
    required this.contentHeight,
    required this.fadeHeight,
    required this.blurSigma,
    required this.scrimOpacity,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(
      18,
      AppSizes.headerTitleTopGap,
      18,
      0,
    ),
    this.overhang = AppSizes.glassTopOverhang,
    this.blurKey,
    this.scrimKey,
  });

  final double contentHeight;
  final double fadeHeight;
  final double blurSigma;
  final double scrimOpacity;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double overhang;
  final Key? blurKey;
  final Key? scrimKey;

  /// Total height of the header box, including the status bar and the fade.
  static double heightOf(
    BuildContext context, {
    required double contentHeight,
    required double fadeHeight,
  }) => MediaQuery.paddingOf(context).top + contentHeight + fadeHeight;

  @override
  Widget build(BuildContext context) {
    final statusBarHeight = MediaQuery.paddingOf(context).top;
    final mainHeight = statusBarHeight + contentHeight;
    final totalHeight = mainHeight + fadeHeight;
    final layerHeight = totalHeight + overhang;

    return SizedBox(
      height: totalHeight,
      child: Stack(
        // The material is intentionally painted above the top edge.
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: -overhang,
            left: 0,
            right: 0,
            height: layerHeight,
            child: IgnorePointer(
              child: ProgressiveGlassLayer(
                statusBarHeight: statusBarHeight,
                contentHeight: contentHeight,
                fadeHeight: fadeHeight,
                blurSigma: blurSigma,
                scrimOpacity: scrimOpacity,
                overhang: overhang,
                blurKey: blurKey,
                scrimKey: scrimKey,
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: mainHeight,
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                height: contentHeight,
                child: Padding(padding: padding, child: child),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A rounded frosted panel for floating cards, sheets and dialogs.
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
  final Color borderColor;
  final EdgeInsetsGeometry padding;
  final List<BoxShadow>? boxShadow;

  @override
  Widget build(BuildContext context) {
    final panel = ClipRRect(
      borderRadius: borderRadius,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tint.withValues(alpha: opacity.clamp(0.0, 1.0)),
            borderRadius: borderRadius,
            border: Border.all(color: borderColor),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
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
  final Color borderColor;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                tint.withValues(alpha: (opacity + 0.06).clamp(0.0, 1.0)),
                tint.withValues(alpha: opacity.clamp(0.0, 1.0)),
              ],
            ),
            border: Border(top: BorderSide(color: borderColor)),
          ),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}
