import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Semantic color tuple for high-contrast academic status chips and callouts.
class StatusStyle {
  const StatusStyle({
    required this.label,
    required this.shortLabel,
    required this.foreground,
    required this.background,
    required this.border,
    required this.icon,
  });

  final String label;
  final String shortLabel;
  final Color foreground;
  final Color background;
  final Color border;
  final IconData icon;
}

/// KYUJUSAN 93 warm editorial palette and accessible semantic status tokens for ClassCue.
///
/// Principle: Let the logo carry the gold; let the application carry the warmth.
class AppTheme {
  const AppTheme._();

  // Warm editorial surfaces & borders
  static const Color warmIvory = Color(0xFFFAF9F6);
  static const Color surfaceTint = warmIvory;
  static const Color pureWhite = Color(0xFFFFFFFF);
  static const Color warmSubSurface = Color(0xFFF4F1EA);
  static const Color cardBorder = Color(0xFFE8E5DF);
  static const Color warmBorderStrong = Color(0xFFD9D4CA);

  // Typography & primary ink tokens
  static const Color inkPrimary = Color(0xFF242321); // Soft Charcoal
  static const Color inkSecondary = Color(0xFF4A4741); // Warm Graphite
  static const Color inkMuted = Color(0xFF6E6A63); // Warm Stone

  // Restrained Champagne Gold brand accents
  static const Color champagneGold = Color(0xFFC5A46D);
  static const Color champagneGoldDark = Color(0xFF8C6D3B); // WCAG AA on light
  static const Color champagneGoldSoft = Color(0xFFF6F1E7);
  static const Color champagneGoldBorder = Color(0xFFE3D4B7);

  // Warm terracotta accent for Admin role & permanent scope cues
  static const Color warmTerracotta = Color(0xFF8A3B12);
  static const Color warmTerracottaSoft = Color(0xFFFFF5ED);
  static const Color warmTerracottaBorder = Color(0xFFF5C9A8);

  /// Light editorial Android/iOS system bars matching Warm Ivory & Pure White surfaces.
  static const SystemUiOverlayStyle systemUiOverlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: pureWhite,
    systemNavigationBarDividerColor: cardBorder,
    systemNavigationBarIconBrightness: Brightness.dark,
  );

  /// Computes safe bottom padding for modal bottom sheets across Android 3-button nav,
  /// Android gesture nav, edge-to-edge mode, and open soft keyboards without double-padding.
  static double sheetBottomPadding(BuildContext context, {double extra = 20}) {
    final viewPaddingBottom = MediaQuery.viewPaddingOf(context).bottom;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    return math.max(viewPaddingBottom, viewInsetsBottom) + extra;
  }

  // Accessible Semantic Status Styles (zero indigo or purple anywhere)
  static const StatusStyle scheduledStyle = StatusStyle(
    label: 'Scheduled',
    shortLabel: 'Scheduled',
    foreground: Color(0xFF1E6B4B),
    background: Color(0xFFECF7F1),
    border: Color(0xFFC5E5D5),
    icon: Icons.check_circle_outline_rounded,
  );

  static const StatusStyle cancelledStyle = StatusStyle(
    label: 'Cancelled',
    shortLabel: 'Cancelled',
    foreground: Color(0xFFB42318),
    background: Color(0xFFFEF2F2),
    border: Color(0xFFFECACA),
    icon: Icons.cancel_outlined,
  );

  static const StatusStyle pendingStyle = StatusStyle(
    label: 'Rescheduling Pending',
    shortLabel: 'Pending',
    foreground: Color(0xFFB45309),
    background: Color(0xFFFFFBEB),
    border: Color(0xFFFDE68A),
    icon: Icons.schedule_rounded,
  );

  static const StatusStyle rescheduledStyle = StatusStyle(
    label: 'Rescheduled',
    shortLabel: 'Rescheduled',
    foreground: Color(0xFF2B5B84),
    background: Color(0xFFEFF6FB),
    border: Color(0xFFC2DAEE),
    icon: Icons.event_repeat_rounded,
  );

  static const StatusStyle coveredStyle = StatusStyle(
    label: 'Covered',
    shortLabel: 'Covered',
    foreground: Color(0xFF0F766E),
    background: Color(0xFFF0FDFA),
    border: Color(0xFF99F6E4),
    icon: Icons.person_add_alt_1_rounded,
  );

  static StatusStyle statusStyleFor(String status) {
    switch (status) {
      case 'scheduled':
        return scheduledStyle;
      case 'cancelled':
        return cancelledStyle;
      case 'rescheduling_pending':
        return pendingStyle;
      case 'rescheduled':
        return rescheduledStyle;
      case 'covered':
        return coveredStyle;
      default:
        return scheduledStyle;
    }
  }

  static StatusStyle pollStatusStyleFor(
    String status, {
    bool isVotingOpen = false,
  }) {
    switch (status) {
      case 'open':
        return isVotingOpen
            ? const StatusStyle(
                label: 'Voting Open',
                shortLabel: 'Open',
                foreground: Color(0xFF1E6B4B),
                background: Color(0xFFECF7F1),
                border: Color(0xFFC5E5D5),
                icon: Icons.how_to_vote_rounded,
              )
            : const StatusStyle(
                label: 'Awaiting Confirmation',
                shortLabel: 'Closed',
                foreground: Color(0xFFB45309),
                background: Color(0xFFFFFBEB),
                border: Color(0xFFFDE68A),
                icon: Icons.hourglass_bottom_rounded,
              );
      case 'confirmed':
        return const StatusStyle(
          label: 'Confirmed',
          shortLabel: 'Confirmed',
          foreground: Color(0xFF2B5B84),
          background: Color(0xFFEFF6FB),
          border: Color(0xFFC2DAEE),
          icon: Icons.verified_rounded,
        );
      case 'cancelled_fallback':
        return const StatusStyle(
          label: 'Cancelled (Fallback)',
          shortLabel: 'Fallback',
          foreground: Color(0xFFB42318),
          background: Color(0xFFFEF2F2),
          border: Color(0xFFFECACA),
          icon: Icons.event_busy_rounded,
        );
      case 'superseded':
        return const StatusStyle(
          label: 'Superseded',
          shortLabel: 'Superseded',
          foreground: inkMuted,
          background: warmSubSurface,
          border: cardBorder,
          icon: Icons.layers_clear_rounded,
        );
      default:
        return scheduledStyle;
    }
  }

  static ThemeData lightTheme() {
    const colorScheme = ColorScheme.light(
      primary: inkPrimary,
      onPrimary: pureWhite,
      primaryContainer: champagneGoldSoft,
      onPrimaryContainer: inkPrimary,
      secondary: champagneGoldDark,
      onSecondary: pureWhite,
      secondaryContainer: warmSubSurface,
      onSecondaryContainer: inkPrimary,
      tertiary: Color(0xFF0F766E),
      onTertiary: pureWhite,
      tertiaryContainer: Color(0xFFF0FDFA),
      onTertiaryContainer: Color(0xFF0F766E),
      error: Color(0xFFB42318),
      onError: pureWhite,
      errorContainer: Color(0xFFFEF2F2),
      onErrorContainer: Color(0xFFB42318),
      surface: pureWhite,
      onSurface: inkPrimary,
      onSurfaceVariant: inkMuted,
      surfaceContainerLowest: pureWhite,
      surfaceContainerLow: warmIvory,
      surfaceContainer: warmSubSurface,
      surfaceContainerHigh: Color(0xFFECE8DF),
      surfaceContainerHighest: Color(0xFFE4DFD5),
      outline: cardBorder,
      outlineVariant: cardBorder,
      shadow: Color(0x1F242321),
      scrim: Color(0x66242321),
      inverseSurface: inkPrimary,
      onInverseSurface: warmIvory,
      inversePrimary: champagneGold,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: warmIvory,
      appBarTheme: const AppBarTheme(
        backgroundColor: pureWhite,
        foregroundColor: inkPrimary,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: systemUiOverlayStyle,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: inkPrimary,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
      ),
      cardTheme: CardThemeData(
        color: pureWhite,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: cardBorder),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: pureWhite,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: pureWhite,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: pureWhite,
        surfaceTintColor: Colors.transparent,
        indicatorColor: champagneGoldSoft,
        elevation: 0,
        height: 68,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(color: selected ? inkPrimary : inkMuted);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? inkPrimary : inkMuted,
          );
        }),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return inkPrimary;
            return pureWhite;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return pureWhite;
            return inkSecondary;
          }),
          side: const WidgetStatePropertyAll(BorderSide(color: cardBorder)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: pureWhite,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        labelStyle: const TextStyle(color: inkMuted),
        hintStyle: const TextStyle(color: inkMuted),
        prefixIconColor: inkMuted,
        suffixIconColor: inkMuted,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: cardBorder),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: cardBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: champagneGoldDark, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: inkPrimary,
          foregroundColor: pureWhite,
          disabledBackgroundColor: warmSubSurface,
          disabledForegroundColor: inkMuted,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: inkPrimary,
          backgroundColor: pureWhite,
          side: const BorderSide(color: cardBorder),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: inkPrimary,
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: inkPrimary,
        foregroundColor: pureWhite,
        elevation: 2,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: pureWhite,
        selectedColor: champagneGoldSoft,
        secondarySelectedColor: champagneGoldSoft,
        checkmarkColor: inkPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
        side: const BorderSide(color: cardBorder),
        labelStyle: const TextStyle(
          color: inkPrimary,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return inkPrimary;
          return Colors.transparent;
        }),
        checkColor: const WidgetStatePropertyAll(pureWhite),
        side: const BorderSide(color: warmBorderStrong, width: 1.5),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return pureWhite;
          return inkMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return inkPrimary;
          return warmSubSurface;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return inkPrimary;
          return warmBorderStrong;
        }),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: champagneGoldDark,
        linearTrackColor: cardBorder,
      ),
      badgeTheme: const BadgeThemeData(
        backgroundColor: Color(0xFFB42318),
        textColor: pureWhite,
      ),
      dividerTheme: const DividerThemeData(
        color: cardBorder,
        thickness: 1,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: inkPrimary,
        contentTextStyle: const TextStyle(
          color: warmIvory,
          fontSize: 13,
          fontWeight: FontWeight.w500,
        ),
        actionTextColor: champagneGold,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
