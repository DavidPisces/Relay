import 'package:flutter/widgets.dart';

/// Motion tokens (design/DESIGN_GUIDELINES.md §5.2).
///
/// Every duration and curve in the app comes from here. Durations scale with
/// [timeDilation] like the rest of Flutter's animations, so a slow-motion
/// review only needs `timeDilation = 5`.
abstract final class Motion {
  // Durations
  static const tap = Duration(milliseconds: 100);
  static const fast = Duration(milliseconds: 160);
  static const base = Duration(milliseconds: 240);
  static const move = Duration(milliseconds: 320);
  static const shared = Duration(milliseconds: 380);
  static const slow = Duration(milliseconds: 480);
  static const develop = Duration(milliseconds: 560);

  /// Fade-through halves: the outgoing view leaves, then the incoming one
  /// arrives.
  static const fadeOut = Duration(milliseconds: 90);
  static const fadeIn = Duration(milliseconds: 210);

  /// Confirmation marks popping in (ticks, the download check, step marks).
  static const confirm = Duration(milliseconds: 320);

  /// The opacity-only replacement for movement under reduced motion.
  static const reducedFade = Duration(milliseconds: 150);

  /// Sheets leave a little faster than they arrive.
  static const sheetExit = Duration(milliseconds: 220);

  /// The pause between a focus-lock and the photograph developing in.
  static const lockHold = Duration(milliseconds: 560);

  // Staggers
  static const staggerList = Duration(milliseconds: 24);
  static const staggerCollapse = Duration(milliseconds: 30);
  static const staggerGrid = Duration(milliseconds: 36);
  static const staggerMeta = Duration(milliseconds: 60);
  static const staggerCap = 14;

  // Curves
  /// Default enter / move.
  static const settle = Cubic(0.2, 0.8, 0.2, 1);

  /// Leaving the screen.
  static const exit = Cubic(0.4, 0, 1, 1);

  /// In-place state changes and colour.
  static const swap = Cubic(0.65, 0, 0.35, 1);

  /// Large spatial moves: sheets, the shared photo, sliding indicators.
  static const emph = Cubic(0.05, 0.7, 0.1, 1);

  /// Confirmation marks only (ticks, check icons).
  static const pop = Cubic(0.34, 1.56, 0.64, 1);

  /// Snap-back after an aborted gesture, switch thumbs.
  static const spring = Cubic(0.3, 1.25, 0.5, 1);

  /// Gesture releases that carry velocity (ζ ≈ 0.88).
  static const releaseSpring = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 36,
  );

  /// Whether the platform asked for reduced motion.
  static bool reduced(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// Reduced motion keeps opacity changes but caps them at 150 ms; spatial
  /// motion is dropped by the callers that use [reduced].
  static Duration of(BuildContext context, Duration duration) {
    if (!reduced(context)) return duration;
    const cap = reducedFade;
    return duration > cap ? cap : duration;
  }
}
