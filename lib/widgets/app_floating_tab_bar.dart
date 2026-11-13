import 'dart:ui' show ImageFilter, SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app/app_theme.dart';

/// One destination shown by [AppFloatingTabBar].
///
/// The icon is built with the colour the bar resolves for the item, so the
/// selected/unselected transition can be animated without swapping widgets.
class AppTabItem {
  const AppTabItem({
    required this.label,
    required this.iconBuilder,
    this.semanticLabel,
    this.key,
  });

  final String label;
  final Widget Function(Color color) iconBuilder;

  /// Spoken label when it differs from the visible one.
  final String? semanticLabel;

  /// Key placed on the tappable area, used by tests and tooling.
  final Key? key;
}

/// App-owned floating tab bar.
///
/// A frosted capsule floating above the page: the page keeps scrolling
/// underneath and its colours show through the blur, while the sliding
/// selection pill and a hairline border keep the destinations readable. It
/// deliberately owns no layout outside its own bounds — callers position it and
/// reserve the documented [AppSizes.bottomNavInset] so content can pass below
/// it.
///
/// The frost is app-owned [BackdropFilter] chrome: no liquid-glass renderer, no
/// custom shader. The selected pill is a single [AnimatedAlign], so there is no
/// shader initialisation involved.
class AppFloatingTabBar extends StatelessWidget implements PreferredSizeWidget {
  const AppFloatingTabBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.tabs,
    this.height = AppSizes.floatingNavHeight,
    this.horizontalMargin = AppSizes.floatingNavSideMargin,
    this.topGap = AppSizes.floatingNavTopGap,
    this.bottomGap = AppSizes.floatingNavBottomGap,
    this.showLabels = true,
    this.overPhoto = false,
  }) : assert(tabs.length > 0),
       assert(selectedIndex >= 0 && selectedIndex < tabs.length);

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<AppTabItem> tabs;

  /// Height of the capsule itself, excluding the floating margins and the
  /// bottom safe-area inset.
  final double height;

  /// Horizontal inset from the window edges.
  final double horizontalMargin;

  /// Gap between the top of the capsule and the widget's top edge.
  final double topGap;

  /// Gap between the bottom of the capsule and the safe area.
  final double bottomGap;

  /// Whether each destination spells out its label. When false the icons stay
  /// centered and the semantics label is still exposed to screen readers.
  final bool showLabels;

  /// Whether the bar floats on a photo (the poster tab). The capsule is always
  /// frosted; this only swaps the tint and the ink, so white glyphs stay
  /// readable on a picture and dark glyphs on a light page.
  final bool overPhoto;

  Color get _idle =>
      overPhoto ? Colors.white.withValues(alpha: 0.72) : AppColors.muted;
  Color get _active => overPhoto ? Colors.white : AppColors.accent;
  Color get _pill => overPhoto
      ? Colors.white.withValues(alpha: 0.20)
      : AppColors.accentSoft.withValues(alpha: 0.90);

  Widget _surface({required BorderRadius radius, required Widget child}) {
    // The tint stays low enough that the page's own colours carry the capsule:
    // on the album the thumbnails scrolling behind it are what makes the bar
    // read as glass rather than a white slab.
    return BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 26, sigmaY: 26),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          color: overPhoto
              ? Colors.white.withValues(alpha: 0.12)
              : Colors.white.withValues(alpha: 0.50),
          border: Border.all(
            color: overPhoto
                ? Colors.white.withValues(alpha: 0.30)
                : const Color(0x1F111111),
          ),
        ),
        child: child,
      ),
    );
  }

  @override
  Size get preferredSize => Size.fromHeight(topGap + height + bottomGap);

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // The bar is an overlay in the shell Stack, so it owns the bottom
    // safe-area inset itself (home indicator or Android navigation bar).
    final safeBottom = media.padding.bottom;
    final radius = BorderRadius.circular(height / 2);
    final reduceMotion = media.disableAnimations;
    final selectionDuration = reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 280);

    return Semantics(
      role: SemanticsRole.tabBar,
      container: true,
      explicitChildNodes: true,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          horizontalMargin,
          topGap,
          horizontalMargin,
          bottomGap + safeBottom,
        ),
        child: DecoratedBox(
          // The shadow has to sit outside the clip, otherwise the rounded
          // capsule would cut it off.
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: const [
              BoxShadow(
                color: Color(0x1F111111),
                blurRadius: 28,
                spreadRadius: -6,
                offset: Offset(0, 12),
              ),
              BoxShadow(
                color: Color(0x0F111111),
                blurRadius: 8,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: ClipRRect(
            key: const ValueKey('bottom-nav-surface'),
            borderRadius: radius,
            child: _surface(
              radius: radius,
              child: SizedBox(
                height: height,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final slotWidth =
                        constraints.maxWidth / tabs.length.toDouble();
                    // The Row reverses itself under RTL, so the pill has to
                    // use the visual slot rather than the logical index.
                    final rtl = Directionality.of(context) == TextDirection.rtl;
                    final visualIndex = rtl
                        ? tabs.length - 1 - selectedIndex
                        : selectedIndex;
                    final alignment = tabs.length == 1
                        ? 0.0
                        : -1 + 2 * visualIndex / (tabs.length - 1);

                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        // Single sliding pill: one widget animates between
                        // tab slots instead of fading three backgrounds.
                        AnimatedAlign(
                          alignment: Alignment(alignment, 0),
                          duration: selectionDuration,
                          curve: Curves.easeOutCubic,
                          child: SizedBox(
                            width: slotWidth,
                            height: height,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 6,
                              ),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: _pill,
                                  borderRadius: BorderRadius.circular(
                                    (height - 12) / 2,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            for (var i = 0; i < tabs.length; i++)
                              Expanded(
                                child: _TabItemView(
                                  item: tabs[i],
                                  idleColor: _idle,
                                  activeColor: _active,
                                  selected: i == selectedIndex,
                                  showLabels: showLabels,
                                  reduceMotion: reduceMotion,
                                  selectionDuration: selectionDuration,
                                  borderRadius: height / 2,
                                  onTap: () {
                                    if (i == selectedIndex) return;
                                    HapticFeedback.selectionClick();
                                    onSelected(i);
                                  },
                                ),
                              ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TabItemView extends StatefulWidget {
  const _TabItemView({
    required this.item,
    required this.selected,
    required this.showLabels,
    required this.reduceMotion,
    required this.selectionDuration,
    required this.borderRadius,
    required this.onTap,
    required this.idleColor,
    required this.activeColor,
  });

  final AppTabItem item;
  final Color idleColor;
  final Color activeColor;
  final bool selected;
  final bool showLabels;
  final bool reduceMotion;
  final Duration selectionDuration;
  final double borderRadius;
  final VoidCallback onTap;

  @override
  State<_TabItemView> createState() => _TabItemViewState();
}

class _TabItemViewState extends State<_TabItemView> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final active = widget.selected;
    return Semantics(
      role: SemanticsRole.tab,
      container: true,
      selected: active,
      label: widget.item.semanticLabel ?? widget.item.label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: widget.item.key,
          onTap: widget.onTap,
          onHighlightChanged: (pressed) {
            if (_pressed == pressed) return;
            setState(() => _pressed = pressed);
          },
          borderRadius: BorderRadius.circular(widget.borderRadius),
          // Keep the press-scale feedback but drop the material ripple: a
          // translucent capsule is exactly where an expanding splash reads as
          // a smudge over the content behind it.
          splashFactory: NoSplash.splashFactory,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          child: AnimatedScale(
            scale: _pressed ? 0.94 : 1,
            duration: widget.reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: TweenAnimationBuilder<double>(
              tween: Tween<double>(end: active ? 1 : 0),
              duration: widget.selectionDuration,
              curve: Curves.easeOutCubic,
              builder: (context, selectedAmount, _) {
                final color = Color.lerp(
                  widget.idleColor,
                  widget.activeColor,
                  selectedAmount,
                )!;
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Transform.scale(
                      // Icon-only mode gets a little more presence so the
                      // taller capsule does not read as empty.
                      scale:
                          (1 + 0.05 * selectedAmount) *
                          (widget.showLabels ? 1 : 1.1),
                      child: widget.item.iconBuilder(color),
                    ),
                    if (widget.showLabels) ...[
                      const SizedBox(height: 4),
                      Text(
                        widget.item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.1,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: color,
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
