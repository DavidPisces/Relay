import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../app/app_theme.dart';

class AppSectionHead extends StatelessWidget {
  const AppSectionHead({
    super.key,
    required this.title,
    this.hint,
    this.trailing,
    this.large = false,
    this.padding,
    this.titleColor,
    this.hintColor,
  });

  final String title;

  /// Small muted count that trails the heading, e.g. "12 张".
  final String? hint;
  final Widget? trailing;

  /// Overrides for a heading that sits on a photo instead of the page white.
  final Color? titleColor;
  final Color? hintColor;

  /// Overrides the default vertical rhythm (used by the first section directly
  /// under the page header).
  final EdgeInsetsGeometry? padding;

  /// Uses the larger workbench heading (19/700) instead of the default
  /// section label (15/600).
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          padding ?? EdgeInsets.fromLTRB(0, large ? 10 : 22, 0, large ? 8 : 12),
      child: Row(
        children: [
          // Expanded, not Flexible: a loose flex child keeps its own width and
          // the leftover space piles up after the trailing link, which pushed
          // 查看全部 off the gutter.
          Expanded(
            // The heading and its count share one baseline. Laying them out as
            // two centre-aligned boxes leaves the 12pt count visibly low
            // against the 19pt heading.
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: large ? 19 : 15,
                      fontWeight: large ? FontWeight.w700 : FontWeight.w600,
                      letterSpacing: large ? -0.2 : 0.1,
                      color: titleColor ?? AppColors.ink,
                    ),
                  ),
                ),
                if (hint != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: Text(
                      hint!,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0,
                        color: hintColor ?? AppColors.faint,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// A bordered card whose children are separated by hairlines.
class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.children,
    this.padding = const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
  });

  final List<Widget> children;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(const Divider(height: 1, thickness: 1, color: AppColors.line));
      }
      rows.add(children[i]);
    }
    return Container(
      padding: padding,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: rows,
      ),
    );
  }
}

class InfoRow extends StatelessWidget {
  const InfoRow({
    super.key,
    required this.label,
    this.value,
    this.valueWidget,
    this.valueStyle,
    this.onTap,
  });

  final String label;
  final String? value;
  final Widget? valueWidget;
  final TextStyle? valueStyle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final textStyle =
        valueStyle ??
        const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.ink,
        );
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Text(
              label,
              style: const TextStyle(fontSize: 13, color: AppColors.muted),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child:
                    valueWidget ??
                    Text(
                      value ?? '—',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: textStyle,
                    ),
              ),
            ),
          ],
        ),
      ),
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: AppColors.accent.withValues(alpha: 0.045),
        highlightColor: AppColors.accent.withValues(alpha: 0.03),
        child: content,
      ),
    );
  }
}

class SettingRow extends StatelessWidget {
  const SettingRow({
    super.key,
    required this.title,
    this.subtitle,
    required this.trailing,
    this.onTap,
    this.minHeight = 64,
  });

  final String title;
  final String? subtitle;
  final Widget trailing;
  final VoidCallback? onTap;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: minHeight),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      color: AppColors.ink,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 5),
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        fontSize: 11,
                        height: 1.35,
                        color: AppColors.faint,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            trailing,
          ],
        ),
      ),
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        splashColor: AppColors.accent.withValues(alpha: 0.045),
        highlightColor: AppColors.accent.withValues(alpha: 0.03),
        child: content,
      ),
    );
  }
}

enum PillTone { neutral, online, pending, error }

class StatusPill extends StatelessWidget {
  const StatusPill({
    super.key,
    required this.text,
    this.tone = PillTone.neutral,
  });

  final String text;
  final PillTone tone;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (tone) {
      PillTone.neutral => (AppColors.disabledBg, const Color(0xFF777777)),
      PillTone.online => (AppColors.greenSoft, AppColors.green),
      PillTone.pending => (AppColors.accentSoft, AppColors.accent),
      PillTone.error => (AppColors.redSoft, AppColors.red),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: foreground,
          height: 1.2,
        ),
      ),
    );
  }
}

class StatusDot extends StatelessWidget {
  const StatusDot({super.key, required this.color, this.size = 8});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.secondary = false,
    this.busy = false,
    this.leading,
    this.height = 46,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool secondary;
  final bool busy;
  final Widget? leading;
  final double height;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final background = secondary
        ? AppColors.disabledBg
        : (enabled ? AppColors.accent : AppColors.disabledBg);
    final foreground = secondary
        ? AppColors.body
        : (enabled ? Colors.white : AppColors.disabledFg);

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: Material(
          color: background,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onPressed : null,
            splashColor: Colors.white.withValues(alpha: 0.16),
            highlightColor: Colors.white.withValues(alpha: 0.08),
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (busy)
                      SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(foreground),
                        ),
                      )
                    else if (leading != null)
                      leading!,
                    if (busy || leading != null) const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: foreground,
                          height: 1.2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Progressive blur band painted behind the app header.
///
/// Uses the package's [ProgressiveBlur]: one backdrop pass that is strongest
/// at the top and eases to sharp at the bottom. A light white scrim sits on
/// top so the dark title stays readable while photos scroll underneath.
///
/// This is the only remaining backdrop-blur surface in the app; the rest of
/// the chrome is plain Material.
class HeaderBackdrop extends StatelessWidget {
  const HeaderBackdrop({
    super.key,
    required this.solidHeight,
    this.fadeHeight = 32,
    this.sigma = 18,
  });

  /// Status bar plus app-bar height: the part of the band that stays frosted.
  final double solidHeight;

  /// Extra height below the bar over which the blur fades out.
  final double fadeHeight;

  /// Blur strength at the top edge, in logical pixels.
  final double sigma;

  @override
  Widget build(BuildContext context) {
    final height = solidHeight + fadeHeight;
    final hold = (solidHeight / height).clamp(0.0, 1.0);

    // Hold the frost behind the bar, then ease to clear with a smoothstep so
    // the hand-off has no slope break (a straight ramp reads as a band edge).
    final stops = <double>[0, hold];
    final colors = <Color>[
      Colors.white.withValues(alpha: 0.82),
      Colors.white.withValues(alpha: 0.55),
    ];
    for (var i = 1; i <= 4; i++) {
      final u = i / 4;
      final eased = u * u * (3 - 2 * u);
      stops.add(hold + (1 - hold) * u);
      colors.add(Colors.white.withValues(alpha: 0.55 * (1 - eased)));
    }

    return IgnorePointer(
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ProgressiveBlur(
              maxSigma: sigma,
              direction: ProgressiveBlurDirection.topToBottom,
              falloff: 1.15,
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: colors,
                  stops: stops,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact secondary action, e.g. "恢复默认" or "全部日期".
///
/// App-owned compact text/capsule action. No glass material: the tinted
/// variant is a flat accent-soft pill, the flat variant is only ink.
class AppTextButton extends StatelessWidget {
  const AppTextButton({
    super.key,
    required this.label,
    this.onPressed,
    this.color = AppColors.accent,
    this.fontSize = 12,
    this.fontWeight = FontWeight.w600,
    this.height = 32,
    this.padding = const EdgeInsets.symmetric(horizontal: 10),
    this.tinted = false,
    this.flat = false,
    this.child,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color color;
  final double fontSize;
  final FontWeight fontWeight;
  final double height;
  final EdgeInsetsGeometry padding;

  /// Tints the compact pill blue, for key actions such as "一键同步".
  final bool tinted;

  /// Renders a borderless text action, for navigation-style links such as
  /// "切换设备".
  final bool flat;

  /// Overrides the default text label, for actions with a leading glyph.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final foreground = enabled ? color : AppColors.disabledFg;
    final background = flat
        ? Colors.transparent
        : (tinted ? AppColors.accentSoft : AppColors.surface);

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      onTap: enabled ? onPressed : null,
      child: Material(
        color: background,
        borderRadius: BorderRadius.circular(9),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onPressed : null,
          borderRadius: BorderRadius.circular(9),
          splashColor: Colors.transparent,
          highlightColor: enabled
              ? foreground.withValues(alpha: flat ? 0.06 : 0.04)
              : Colors.transparent,
          child: SizedBox(
            height: height,
            child: Padding(
              padding: padding,
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: foreground),
                  child: IconTheme.merge(
                    data: IconThemeData(color: foreground),
                    child:
                        child ??
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: fontSize,
                            fontWeight: fontWeight,
                            color: foreground,
                            height: 1.2,
                          ),
                        ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AppSwitch extends StatelessWidget {
  const AppSwitch({
    super.key,
    required this.value,
    this.onChanged,
    this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    return Semantics(
      label: semanticLabel,
      toggled: value,
      enabled: enabled,
      child: IgnorePointer(
        ignoring: !enabled,
        child: GlassSwitch(
          // The app no longer wraps pages in a glass scaffold, so the switch
          // must own its liquid-glass layer.
          useOwnLayer: true,
          value: value,
          onChanged: onChanged ?? (_) {},
          semanticLabel: semanticLabel,
          activeColor: AppColors.accent,
          inactiveColor: AppColors.switchOff,
          width: 42,
          height: 24,
        ),
      ),
    );
  }
}

class AppRadio extends StatelessWidget {
  const AppRadio({super.key, required this.selected});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: 22,
      height: 22,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? AppColors.accent : AppColors.switchOff,
          width: 1.5,
        ),
        color: Colors.white,
      ),
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: selected ? 11 : 0,
          height: selected ? 11 : 0,
          decoration: const BoxDecoration(
            color: AppColors.accent,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

class PageHeading extends StatelessWidget {
  const PageHeading({
    super.key,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 21,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppColors.faint,
                  ),
                ),
              ],
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 10),
            Padding(padding: const EdgeInsets.only(top: 2), child: trailing!),
          ],
        ],
      ),
    );
  }
}

class CircleIconButton extends StatefulWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.busy = false,
    this.size = 38,
    this.iconSize,
    this.badgeCount = 0,
    this.backgroundColor,
    this.foregroundColor,
    this.borderColor,
    this.semanticLabel,
  });

  final IconData icon;
  final String tooltip;

  /// Spoken label when it differs from the short tooltip.
  final String? semanticLabel;
  final VoidCallback? onPressed;
  final bool busy;
  final double size;
  final double? iconSize;
  final int badgeCount;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? borderColor;

  @override
  State<CircleIconButton> createState() => _CircleIconButtonState();
}

class _CircleIconButtonState extends State<CircleIconButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.busy;
    final foreground = !enabled && widget.foregroundColor != null
        ? widget.foregroundColor!.withValues(alpha: 0.4)
        : widget.foregroundColor ?? (enabled ? AppColors.ink : AppColors.faint);
    final background =
        widget.backgroundColor ??
        (enabled ? AppColors.surface : AppColors.disabledBg);
    final border = widget.borderColor ?? AppColors.lineStrong;
    // A 44dp title-bar action needs a slightly larger glyph than the
    // compact 32-38dp inline buttons.
    final iconSize =
        widget.iconSize ?? (widget.size * 0.5).clamp(18.0, 22.0).toDouble();
    final glyph = widget.busy
        ? SizedBox(
            width: 15,
            height: 15,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(foreground),
            ),
          )
        : Icon(widget.icon, size: iconSize, color: foreground);

    return Tooltip(
      message: widget.tooltip,
      // The explicit Semantics node below owns the spoken label.
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: enabled,
        label: widget.semanticLabel ?? widget.tooltip,
        onTap: enabled ? widget.onPressed : null,
        excludeSemantics: true,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedScale(
              scale: _pressed ? 0.94 : 1,
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOut,
              child: Material(
                color: background,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: enabled ? widget.onPressed : null,
                  onHighlightChanged: (pressed) {
                    if (_pressed == pressed) return;
                    setState(() => _pressed = pressed);
                  },
                  // Flat, app-owned feedback instead of the glass library's
                  // capsule/ripple chrome.
                  splashFactory: NoSplash.splashFactory,
                  splashColor: Colors.transparent,
                  highlightColor: Colors.transparent,
                  child: Container(
                    width: widget.size,
                    height: widget.size,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: enabled ? border : border.withValues(alpha: 0.5),
                      ),
                    ),
                    child: Center(child: glyph),
                  ),
                ),
              ),
            ),
            if (widget.badgeCount > 0)
              Positioned(
                top: -3,
                right: -3,
                child: Container(
                  constraints: const BoxConstraints(minWidth: 18),
                  height: 18,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: AppColors.red,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: Center(
                    child: Text(
                      widget.badgeCount > 9 ? '9+' : '${widget.badgeCount}',
                      style: const TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        height: 1,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class AppSkeleton extends StatelessWidget {
  const AppSkeleton({
    super.key,
    required this.height,
    this.width,
    this.radius = 12,
  });

  final double height;
  final double? width;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: AppColors.thumbBackdrop,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

class Chevron extends StatelessWidget {
  const Chevron({super.key, this.size = 18, this.color = AppColors.chevron});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      '›',
      style: TextStyle(
        fontSize: size,
        height: 1,
        fontWeight: FontWeight.w400,
        color: color,
      ),
    );
  }
}

Future<T?> showAppSheet<T>(BuildContext context, {required Widget child}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x4D000000),
    builder: (sheetContext) {
      final media = MediaQuery.of(sheetContext);
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
          boxShadow: [
            BoxShadow(
              color: Color(0x1A111111),
              blurRadius: 30,
              offset: Offset(0, -8),
            ),
          ],
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            10,
            20,
            20 + media.padding.bottom + media.viewInsets.bottom,
          ),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.lineStrong.withValues(alpha: 0.8),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  child,
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

enum AppSnackType { info, success, error }

/// Shows a short floating Material snack above the current screen.
VoidCallback? showAppSnack(
  BuildContext context,
  String message, {
  AppSnackType type = AppSnackType.info,
  Duration duration = const Duration(seconds: 2),
  Widget? icon,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (!context.mounted) return null;
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return null;

  final effectiveIcon =
      icon ??
      switch (type) {
        AppSnackType.info => const Icon(
          Icons.info_outline_rounded,
          size: 18,
          color: Color(0xFFB9C0CA),
        ),
        AppSnackType.success => const Icon(
          Icons.check_circle_outline_rounded,
          size: 18,
          color: AppColors.green,
        ),
        AppSnackType.error => const Icon(
          Icons.error_outline_rounded,
          size: 18,
          color: Color(0xFFFF8A80),
        ),
      };

  // One message at a time, matching the previous toast behaviour.
  messenger.clearSnackBars();
  final controller = messenger.showSnackBar(
    SnackBar(
      content: Row(
        children: [
          effectiveIcon,
          const SizedBox(width: 9),
          Expanded(child: Text(message)),
        ],
      ),
      duration: duration,
      margin: EdgeInsets.fromLTRB(
        18,
        0,
        18,
        AppSizes.bottomNavInset(context) + 8,
      ),
      action: (actionLabel != null && onAction != null)
          ? SnackBarAction(
              label: actionLabel,
              textColor: const Color(0xFF9CC4FF),
              onPressed: onAction,
            )
          : null,
    ),
  );
  return () => controller.close();
}

/// A floating, centered message dialog. Unlike an inline error row it stays
/// visible regardless of how far the underlying list is scrolled.
Future<void> showAppDialog(
  BuildContext context, {
  required String title,
  required String message,
  String actionLabel = '知道了',
  IconData icon = Icons.info_outline_rounded,
  Color tone = AppColors.accent,
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
      contentPadding: const EdgeInsets.fromLTRB(22, 12, 22, 4),
      actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          height: 1.3,
          color: AppColors.ink,
        ),
      ),
      content: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: tone),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 13,
                height: 1.5,
                color: AppColors.muted,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(actionLabel),
        ),
      ],
    ),
  );
}

/// A confirmation dialog with an optional destructive action. Returns `true`
/// only when [confirmLabel] is pressed.
Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确认',
  String cancelLabel = '取消',
  bool destructive = false,
  IconData icon = Icons.help_outline_rounded,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titlePadding: const EdgeInsets.fromLTRB(22, 22, 22, 0),
      contentPadding: const EdgeInsets.fromLTRB(22, 12, 22, 4),
      actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      title: Text(
        title,
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          height: 1.3,
          color: AppColors.ink,
        ),
      ),
      content: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: 20,
            color: destructive ? AppColors.red : AppColors.accent,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 13,
                height: 1.5,
                color: AppColors.muted,
              ),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(cancelLabel),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: destructive
              ? TextButton.styleFrom(foregroundColor: AppColors.red)
              : null,
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}
