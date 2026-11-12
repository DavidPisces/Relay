import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../app/app_theme.dart';

class AppSectionHead extends StatelessWidget {
  const AppSectionHead({
    super.key,
    required this.title,
    this.trailing,
    this.large = false,
    this.padding,
  });

  final String title;
  final Widget? trailing;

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
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontSize: large ? 19 : 15,
                fontWeight: large ? FontWeight.w700 : FontWeight.w600,
                letterSpacing: large ? -0.2 : 0.1,
                color: AppColors.ink,
              ),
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
        rows.add(const GlassDivider());
      }
      rows.add(children[i]);
    }
    return GlassContainer.card(
      surfaceStyle: GlassSurfaceStyle.solid,
      padding: padding,
      clipBehavior: Clip.antiAlias,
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
    final foreground = !enabled
        ? AppColors.disabledFg
        : (secondary ? AppColors.body : AppColors.accent);

    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      child: GlassButton.custom(
        height: height,
        enabled: enabled,
        onTap: enabled ? onPressed! : () {},
        label: label,
        shape: const LiquidRoundedSuperellipse(borderRadius: 12),
        settings: _buttonSettings(enabled: enabled, secondary: secondary),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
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
    );
  }

  /// Solid fills for the primary action: the glass material is used for its
  /// press physics and rim, but the body is opaque so the CTA reads as blue
  /// instead of a translucent pane on a white page.
  static LiquidGlassSettings _buttonSettings({
    required bool enabled,
    required bool secondary,
  }) {
    if (secondary) {
      return const LiquidGlassSettings(
        thickness: 0,
        blur: 0,
        glassColor: AppColors.disabledBg,
      );
    }
    if (!enabled) {
      return const LiquidGlassSettings(
        thickness: 0,
        blur: 0,
        glassColor: AppColors.disabledBg,
      );
    }
    // Translucent blue: the glass material shows the page through it, so the
    // CTA reads as tinted glass rather than a flat painted rectangle.
    return LiquidGlassSettings(
      thickness: 0,
      blur: 0,
      refractiveIndex: 1,
      glassColor: AppColors.accent.withValues(alpha: 0.16),
    );
  }
}

/// Progressive blur band painted behind the glass app bar.
///
/// Uses the package's [ProgressiveBlur]: one backdrop pass that is strongest
/// at the top and eases to sharp at the bottom. A light white scrim sits on
/// top so the dark title stays readable while photos scroll underneath.
class GlassHeaderBackdrop extends StatelessWidget {
  const GlassHeaderBackdrop({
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
/// The package has no text-button counterpart, so this wraps
/// [GlassButton.custom] with a compact capsule and the app's label scale.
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

  /// Tints the capsule blue, for key actions such as "一键同步".
  final bool tinted;

  /// Renders a borderless text action instead of a glass capsule, for
  /// navigation-style links such as "切换设备".
  final bool flat;

  /// Overrides the default text label, for actions with a leading glyph.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final foreground = enabled ? color : AppColors.disabledFg;
    return GlassButton.custom(
      height: height,
      enabled: enabled,
      onTap: enabled ? onPressed! : () {},
      label: label,
      shape: const LiquidRoundedSuperellipse(borderRadius: 9),
      style: flat ? GlassButtonStyle.transparent : GlassButtonStyle.filled,
      settings: flat
          ? null
          : LiquidGlassSettings(
              thickness: 10,
              blur: 3,
              glassColor: tinted
                  ? AppColors.accent.withValues(alpha: 0.14)
                  : const Color(0x38FFFFFF),
            ),
      child: Padding(
        padding: padding,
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

class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.busy = false,
    this.size = 38,
    this.badgeCount = 0,
    this.backgroundColor,
    this.foregroundColor,
    this.frosted = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool busy;
  final double size;
  final int badgeCount;
  final Color? backgroundColor;
  final Color? foregroundColor;

  /// Renders a small backdrop blur under the translucent button colour. Used
  /// by title-bar actions, which float over photos and long lists.
  final bool frosted;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null && !busy;
    final activeColor = !enabled && foregroundColor != null
        ? foregroundColor!.withValues(alpha: 0.4)
        : foregroundColor ?? (enabled ? AppColors.ink : AppColors.faint);
    final glyph = busy
        ? SizedBox(
            width: 15,
            height: 15,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              valueColor: AlwaysStoppedAnimation<Color>(activeColor),
            ),
          )
        : Icon(icon, size: 19, color: activeColor);

    return Tooltip(
      message: tooltip,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          GlassIconButton(
            icon: glyph,
            onPressed: enabled ? onPressed : null,
            size: size,
            semanticLabel: tooltip,
          ),
          if (badgeCount > 0)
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
                    badgeCount > 9 ? '9+' : '$badgeCount',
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
  // A content-sized Material sheet rather than the package's detent sheet:
  // these panels are short forms/lists, and the full-height glass sheet left
  // them top-aligned inside a mostly empty card (the misaligned popups).
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x4D000000),
    builder: (sheetContext) {
      final media = MediaQuery.of(sheetContext);
      return GlassContainer(
        shape: const LiquidVerticalRoundedRectangle(
          topRadius: 26,
          bottomRadius: 0,
        ),
        settings: const LiquidGlassSettings(
          blur: 26,
          glassColor: Color(0xD9FFFFFF),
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

VoidCallback? _activeToast;

/// Shows a short floating message above the current screen.
///
/// Replaces the Material SnackBar: glass surfaces are Material-free, so a
/// screen that switches to `GlassScaffold` has no Material `Scaffold` for the
/// `ScaffoldMessenger` to attach a SnackBar to.
VoidCallback? showAppSnack(
  BuildContext context,
  String message, {
  GlassToastType type = GlassToastType.info,
  Duration duration = const Duration(seconds: 2),
  Widget? icon,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  if (!context.mounted) return null;
  // GlassToast lives in the Overlay and does not queue like the messenger, so
  // dismiss the previous one explicitly. Its dismiss callback is unguarded:
  // after the auto-hide duration the entry is already detached, and removing
  // it again throws. Swallow that case rather than leaking a second toast.
  final previous = _activeToast;
  _activeToast = null;
  if (previous != null) {
    try {
      previous();
    } catch (_) {
      // Already dismissed by its own timer.
    }
  }
  final dismiss = GlassToast.show(
    context,
    message: message,
    type: type,
    icon: icon,
    duration: duration,
    action: (actionLabel != null && onAction != null)
        ? GlassToastAction(label: actionLabel, onPressed: onAction)
        : null,
  );
  _activeToast = dismiss;
  return dismiss;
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
  await GlassDialog.show<void>(
    context: context,
    title: title,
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
      GlassDialogAction(
        label: actionLabel,
        isPrimary: true,
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(),
      ),
    ],
  );
}

/// A glass confirmation dialog with an optional destructive action. Returns
/// `true` only when [confirmLabel] is pressed.
Future<bool> showAppConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = '确认',
  String cancelLabel = '取消',
  bool destructive = false,
  IconData icon = Icons.help_outline_rounded,
}) async {
  final result = await GlassDialog.show<bool>(
    context: context,
    title: title,
    message: message,
    barrierDismissible: true,
    actions: [
      GlassDialogAction(
        label: cancelLabel,
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(false),
      ),
      GlassDialogAction(
        label: confirmLabel,
        isPrimary: !destructive,
        isDestructive: destructive,
        onPressed: () => Navigator.of(context, rootNavigator: true).pop(true),
      ),
    ],
  );
  return result ?? false;
}
