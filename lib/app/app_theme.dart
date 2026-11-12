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
  static const maxContentWidth = 480.0;

  /// Shared large-title header height for every tab. It leaves room for the
  /// title outset, the title/subtitle lines, and the album progress bar even at
  /// the maximum supported text scale, without the extra blank band the
  /// prototype header used to reserve below the subtitle.
  static const headerHeight = 100.0;
  static const navHeight = 76.0;

  /// Space above every tab's large title.
  ///
  /// The bar is a floating overlay, so the title starts close to the system
  /// bar instead of being pushed down by a prototype-style app header.
  static const headerTitleTopGap = 24.0;

  /// Compact title bar reached when the album/settings page is scrolled.
  static const compactHeaderHeight = 64.0;
  static const compactTitleTopGap = 16.0;
  static const compactTitleFontSize = 20.0;
  static const compactGlassFadeHeight = 16.0;

  /// Download page title bar. It is shorter than the tab headers because it
  /// sits above a full-screen route instead of the tab shell.
  static const downloadHeaderHeight = 76.0;
  static const downloadHeaderFadeHeight = 24.0;
  static const downloadHeaderBlurSigma = 18.0;
  static const downloadBatchBarHeight = 104.0;

  /// Scroll distance over which the large title collapses to the compact bar.
  static const headerCollapseDistance = 72.0;

  // The glass title bar's blur strength, fade height and frosted opacity are
  // user settings now; see AppSettings.glassBlurSigma / glassFadeHeight /
  // glassScrimOpacity for their defaults and bounds.

  /// How far the glass layer is painted above the header box.
  ///
  /// The material is drawn from `-glassTopOverhang` so the very top rows of the
  /// screen are always covered: with an edge-to-edge window the status-bar
  /// inset and the system bar are measured slightly differently, and without
  /// this overlap those rows can show the page content with no material over
  /// them at all.
  static const glassTopOverhang = 24.0;

  /// Extra white on the status-bar band of the glass layer, on top of the
  /// user's scrim opacity. The base material is thin by design; without this
  /// the content scrolling behind the system bar stays faintly readable.
  static const glassStatusCapBoost = 0.22;

  /// Gap between the title bar and the first content row on the connect tab.
  ///
  /// Matches the default `glassFadeHeight`, so the first content starts exactly
  /// where the material has faded out and is never washed by it. It is a fixed
  /// layout value, not tied to the user's fade setting: content above this gap
  /// is expected to scroll under the header.
  static const contentTopGap = 40.0;

  /// The album starts a little closer to its title than the other tabs.
  static const albumContentTopGap = 24.0;

  /// Settings already gets 22dp of top padding from its first section head,
  /// so the list itself starts closer to the title bar.
  static const settingsContentTopGap = 10.0;

  static const pagePadding = EdgeInsets.fromLTRB(18, 20, 18, 18);

  /// Height taken by the overlaid header, including the status-bar inset.
  /// Pages use this as their initial top padding and let content scroll under
  /// the header afterwards.
  static double contentTopInset(BuildContext context) =>
      MediaQuery.paddingOf(context).top + headerHeight;

  /// Space the floating tab bar occupies over the page.
  ///
  /// `GlassTabBar` is an overlay, not a `Scaffold.bottomNavigationBar`, so it
  /// no longer insets the body for us: pages add this themselves. It covers
  /// the 64dp pill, its floating margin, and the system gesture inset.
  static double bottomNavInset(BuildContext context) =>
      MediaQuery.paddingOf(context).bottom + 84;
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
