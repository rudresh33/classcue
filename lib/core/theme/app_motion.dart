import 'package:material_ui/material_ui.dart';

/// KYUJUSAN 93 motion tokens and reduced-motion helpers.
///
/// Every animation duration and curve in ClassCue comes from this file.
/// Nothing exceeds 400ms except the one-shot startup splash and skeleton loop.
class AppMotion {
  const AppMotion._();

  // ---------------------------------------------------------------------------
  // Standard durations
  // ---------------------------------------------------------------------------

  static const Duration press = Duration(milliseconds: 120);
  static const Duration spinnerSwap = Duration(milliseconds: 150);
  static const Duration fast = Duration(milliseconds: 180);
  static const Duration exit = Duration(milliseconds: 200);
  static const Duration base = Duration(milliseconds: 260);
  static const Duration emphasized = Duration(milliseconds: 360);

  /// Single-controller shimmer cycle for skeleton placeholders.
  static const Duration shimmer = Duration(milliseconds: 1200);

  /// Default floating snackbar display duration.
  static const Duration snackDuration = Duration(seconds: 4);

  /// Extended floating snackbar window for immediate UNDO actions.
  static const Duration undoSnackDuration = Duration(seconds: 7);

  /// Standard scheduling picker horizons.
  static const Duration pollDefaultCloseOffset = Duration(hours: 6);
  static const Duration oneDay = Duration(days: 1);
  static const Duration twentyDays = Duration(days: 20);
  static const Duration threeWeeks = Duration(days: 21);
  static const Duration thirtyDays = Duration(days: 30);
  static const Duration rescheduleHorizon = Duration(days: 120);
  static const Duration sixMonths = Duration(days: 180);
  static const Duration oneYear = Duration(days: 365);

  /// Stagger offset per item for the first [staggerMaxItems] items only.
  static const Duration staggerStep = Duration(milliseconds: 40);
  static const int staggerMaxItems = 6;

  /// Total duration of a full staggered group (`base + 5 * staggerStep = 460ms`
  /// across the group; each individual item still animates in `base` 260ms).
  static const Duration staggerGroupTotal = Duration(milliseconds: 460);

  // ---------------------------------------------------------------------------
  // Branded startup splash timeline (single AnimationController)
  // ---------------------------------------------------------------------------

  static const Duration splashTotal = Duration(milliseconds: 1600);
  static const double splashLockupStart = 0.0; // 0ms
  static const double splashLockupEnd = 600 / 1600; // 600ms
  static const double splashWordmarkStart = 300 / 1600; // 300ms
  static const double splashWordmarkEnd = 750 / 1600; // 750ms
  static const double splashFadeOutStart = 1300 / 1600; // 1300ms
  static const double splashFadeOutEnd = 1.0; // 1600ms

  /// Reduced-motion splash: 400ms static hold followed by 200ms fade out.
  static const Duration splashReducedTotal = Duration(milliseconds: 600);
  static const double splashReducedFadeStart = 400 / 600;

  // ---------------------------------------------------------------------------
  // Curves (no bounce or elastic)
  // ---------------------------------------------------------------------------

  static const Curve pressCurve = Curves.easeOut;
  static const Curve fastCurve = Curves.easeOutCubic;
  static const Curve baseCurve = Curves.easeOutCubic;
  static const Curve emphasizedCurve = Curves.easeInOutCubicEmphasized;
  static const Curve exitCurve = Curves.easeInCubic;

  // ---------------------------------------------------------------------------
  // Motion geometry constants
  // ---------------------------------------------------------------------------

  static const double pressScale = 0.97;
  static const double enterScaleStart = 0.96;
  static const double enterRisePx = 12;
  static const double daySlidePx = 16;

  // ---------------------------------------------------------------------------
  // Reduced-motion helpers
  // ---------------------------------------------------------------------------

  /// Returns true when the platform or accessibility settings disable motion.
  static bool isReduced(BuildContext context) {
    return MediaQuery.disableAnimationsOf(context);
  }

  /// Resolves [normal] to [Duration.zero] when animations are disabled.
  static Duration duration(BuildContext context, Duration normal) {
    return isReduced(context) ? Duration.zero : normal;
  }

  /// Sheet transition style: [emphasized] on enter, [exit] on dismiss,
  /// or instantaneous when animations are disabled.
  static AnimationStyle sheetAnimationStyle(BuildContext context) {
    if (isReduced(context)) {
      return const AnimationStyle(
        duration: Duration.zero,
        reverseDuration: Duration.zero,
      );
    }
    return const AnimationStyle(
      duration: emphasized,
      reverseDuration: exit,
      curve: emphasizedCurve,
      reverseCurve: exitCurve,
    );
  }
}
