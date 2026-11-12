import 'package:flutter/material.dart';

/// Design tokens mirrored from the UI prototype (`camera_connect_prototype.html`).
abstract final class AppColors {
  static const ink = Color(0xFF171717);
  static const body = Color(0xFF333333);
  static const muted = Color(0xFF888888);
  static const faint = Color(0xFF999999);
  static const accent = Color(0xFF1677FF);
  static const accentSoft = Color(0xFFEAF2FF);
  static const surface = Color(0xFFF7F8FA);
  static const surfaceAlt = Color(0xFFF5F6F8);
  static const line = Color(0xFFEEEEEE);
  static const lineStrong = Color(0xFFE5E7EB);
  static const switchOff = Color(0xFFD1D5DB);
  static const green = Color(0xFF16A34A);
  static const greenSoft = Color(0xFFE9F8EF);
  static const red = Color(0xFFDC2626);
  static const redSoft = Color(0xFFFEF2F2);
  static const pageBackdrop = Color(0xFFF3F4F6);
  static const thumbBackdrop = Color(0xFFF2F3F5);
  static const disabledBg = Color(0xFFF0F1F3);
  static const disabledFg = Color(0xFFA3A7AE);
  static const chevron = Color(0xFFC4C7CE);
}

abstract final class AppSizes {
  /// Height of the app header's toolbar row. It leaves room for the title,
  /// the subtitle line and the album progress bar at the maximum supported
  /// text scale; the status-bar inset is added by [contentTopInset].
  static const headerHeight = 88.0;

  /// Size of the round actions in the tab header. Kept as one token so the
  /// connect, album and settings headers cannot drift apart again.
  static const headerActionSize = 40.0;

  /// Download page title bar. Shorter than the tab header because it sits
  /// above a route with no subtitle/progress row.
  static const downloadHeaderHeight = 76.0;
  static const downloadBatchBarHeight = 104.0;

  /// Gap between the app bar and the first content row on the connect tab.
  static const contentTopGap = 40.0;

  /// The album starts a little closer to its title than the other tabs.
  static const albumContentTopGap = 24.0;

  /// Settings already gets 22dp of top padding from its first section head,
  /// so the list itself starts closer to the title bar.
  static const settingsContentTopGap = 10.0;

  /// Shared horizontal gutter for page content and the header. The large
  /// title and its right-hand actions must line up with the content below.
  static const pageHorizontalPadding = 18.0;

  static const pagePadding = EdgeInsets.fromLTRB(
    pageHorizontalPadding,
    20,
    pageHorizontalPadding,
    18,
  );

  /// Height taken by the overlaid app header, including the status bar.
  /// Pages use this as their initial top padding and let content scroll under
  /// the bar afterwards.
  static double contentTopInset(BuildContext context) =>
      MediaQuery.paddingOf(context).top + headerHeight;

  /// Height of the app-owned floating navigation capsule.
  static const floatingNavHeight = 70.0;

  /// Floating margins around [floatingNavHeight]. The capsule is inset from
  /// the window edges instead of touching them, so pages can scroll behind it.
  static const floatingNavSideMargin = 18.0;
  static const floatingNavTopGap = 8.0;
  static const floatingNavBottomGap = 10.0;

  /// Space the floating tab bar occupies over the page.
  ///
  /// The bar is an overlay, not a `Scaffold.bottomNavigationBar`, so it does
  /// not inset the body for us: pages add this themselves. The reserve covers
  /// the capsule plus its gaps, a small allowance for the shadow, and the
  /// system gesture inset on top.
  static double bottomNavInset(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom +
      floatingNavTopGap +
      floatingNavHeight +
      floatingNavBottomGap +
      4;
}

ThemeData buildAppTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AppColors.accent,
      brightness: Brightness.light,
    ),
    scaffoldBackgroundColor: Colors.white,
  );

  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(
      primary: AppColors.accent,
      surface: Colors.white,
      onSurface: AppColors.ink,
    ),
    textTheme: base.textTheme.apply(
      bodyColor: AppColors.ink,
      displayColor: AppColors.ink,
    ),
    dividerColor: AppColors.line,
    splashColor: AppColors.accent.withValues(alpha: 0.06),
    highlightColor: Colors.transparent,
    hoverColor: Colors.transparent,
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: Colors.white,
      modalBarrierColor: Color(0x66000000),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      hintStyle: const TextStyle(fontSize: 14, color: AppColors.faint),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.accent, width: 1.4),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.ink,
      contentTextStyle: const TextStyle(
        fontSize: 13,
        color: Colors.white,
        height: 1.4,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      insetPadding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
    ),
  );
}
