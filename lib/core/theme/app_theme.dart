import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'app_tokens.dart';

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

/// KYUJUSAN 93 warm editorial theme and backward-compatible token aliases.
///
/// Principle: Let the logo carry the gold; let the application carry the warmth.
class AppTheme {
  const AppTheme._();

  // Warm editorial surfaces & borders (aliased to AppTokens)
  static const Color warmIvory = AppTokens.canvas;
  static const Color surfaceTint = AppTokens.tint;
  static const Color pureWhite = AppTokens.surface;
  static const Color warmSubSurface = AppTokens.stone;
  static const Color cardBorder = AppTokens.borderSubtle;
  static const Color warmBorderStrong = AppTokens.borderStrong;

  // Typography & primary ink tokens
  static const Color inkPrimary = AppTokens.ink;
  static const Color inkSecondary = AppTokens.inkSecondary;
  static const Color inkMuted = AppTokens.inkSoft;

  // Restrained Champagne Gold brand accents
  static const Color champagneGold = AppTokens.gold;
  static const Color champagneGoldDark = AppTokens.goldDeep;
  static const Color champagneGoldSoft = AppTokens.goldWash;
  static const Color champagneGoldBorder = AppTokens.goldBorder;

  // Warm terracotta accent for Admin role & permanent scope cues
  static const Color warmTerracotta = AppTokens.terracotta;
  static const Color warmTerracottaSoft = AppTokens.terracottaWash;
  static const Color warmTerracottaBorder = AppTokens.terracottaBorder;

  /// Transparent edge-to-edge system bars with dark icons across Android
  /// 3-button and gesture navigation.
  static const SystemUiOverlayStyle systemUiOverlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    statusBarBrightness: Brightness.light,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );

  /// Computes safe bottom padding for modal bottom sheets across Android
  /// 3-button nav, gesture nav, edge-to-edge mode, and open soft keyboards
  /// without double-padding.
  static double sheetBottomPadding(
    BuildContext context, {
    double extra = AppTokens.s16,
  }) {
    final viewPaddingBottom = MediaQuery.viewPaddingOf(context).bottom;
    final viewInsetsBottom = MediaQuery.viewInsetsOf(context).bottom;
    return math.max(viewPaddingBottom, viewInsetsBottom) + extra;
  }

  // Accessible Semantic Status Styles (>= 5:1 warm & teal editorial pairs)
  static const StatusStyle scheduledStyle = StatusStyle(
    label: 'Scheduled',
    shortLabel: 'Scheduled',
    foreground: AppTokens.success,
    background: AppTokens.successWash,
    border: AppTokens.successBorder,
    icon: Icons.check_circle_outline_rounded,
  );

  static const StatusStyle cancelledStyle = StatusStyle(
    label: 'Cancelled',
    shortLabel: 'Cancelled',
    foreground: AppTokens.danger,
    background: AppTokens.dangerWash,
    border: AppTokens.dangerBorder,
    icon: Icons.cancel_outlined,
  );

  static const StatusStyle pendingStyle = StatusStyle(
    label: 'Rescheduling Pending',
    shortLabel: 'Pending',
    foreground: AppTokens.warn,
    background: AppTokens.warnWash,
    border: AppTokens.warnBorder,
    icon: Icons.schedule_rounded,
  );

  static const StatusStyle rescheduledStyle = StatusStyle(
    label: 'Rescheduled',
    shortLabel: 'Rescheduled',
    foreground: AppTokens.info,
    background: AppTokens.infoWash,
    border: AppTokens.infoBorder,
    icon: Icons.event_repeat_rounded,
  );

  static const StatusStyle coveredStyle = StatusStyle(
    label: 'Covered',
    shortLabel: 'Covered',
    foreground: AppTokens.info,
    background: AppTokens.infoWash,
    border: AppTokens.infoBorder,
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
                foreground: AppTokens.success,
                background: AppTokens.successWash,
                border: AppTokens.successBorder,
                icon: Icons.how_to_vote_rounded,
              )
            : const StatusStyle(
                label: 'Awaiting Confirmation',
                shortLabel: 'Closed',
                foreground: AppTokens.warn,
                background: AppTokens.warnWash,
                border: AppTokens.warnBorder,
                icon: Icons.hourglass_bottom_rounded,
              );
      case 'confirmed':
        return const StatusStyle(
          label: 'Confirmed',
          shortLabel: 'Confirmed',
          foreground: AppTokens.info,
          background: AppTokens.infoWash,
          border: AppTokens.infoBorder,
          icon: Icons.verified_rounded,
        );
      case 'cancelled_fallback':
        return const StatusStyle(
          label: 'Cancelled (Fallback)',
          shortLabel: 'Fallback',
          foreground: AppTokens.danger,
          background: AppTokens.dangerWash,
          border: AppTokens.dangerBorder,
          icon: Icons.event_busy_rounded,
        );
      case 'superseded':
        return const StatusStyle(
          label: 'Superseded',
          shortLabel: 'Superseded',
          foreground: AppTokens.inkSoft,
          background: AppTokens.stone,
          border: AppTokens.borderSubtle,
          icon: Icons.layers_clear_rounded,
        );
      default:
        return scheduledStyle;
    }
  }

  static ThemeData lightTheme() {
    const colorScheme = ColorScheme.light(
      primary: AppTokens.ink,
      onPrimary: AppTokens.canvas,
      primaryContainer: AppTokens.goldWash,
      onPrimaryContainer: AppTokens.ink,
      secondary: AppTokens.gold,
      onSecondary: AppTokens.ink,
      secondaryContainer: AppTokens.stone,
      onSecondaryContainer: AppTokens.ink,
      tertiary: AppTokens.info,
      onTertiary: AppTokens.surface,
      tertiaryContainer: AppTokens.infoWash,
      onTertiaryContainer: AppTokens.info,
      error: AppTokens.danger,
      onError: AppTokens.surface,
      errorContainer: AppTokens.dangerWash,
      onErrorContainer: AppTokens.danger,
      surface: AppTokens.surface,
      onSurface: AppTokens.ink,
      onSurfaceVariant: AppTokens.inkSoft,
      surfaceContainerLowest: AppTokens.surface,
      surfaceContainerLow: AppTokens.surface,
      surfaceContainer: AppTokens.stone,
      surfaceContainerHigh: AppTokens.stone,
      surfaceContainerHighest: AppTokens.stone,
      surfaceTint: Colors.transparent,
      outline: AppTokens.borderSubtle,
      outlineVariant: AppTokens.borderSubtle,
      shadow: AppTokens.shadowElev2,
      scrim: AppTokens.scrim,
      inverseSurface: AppTokens.ink,
      onInverseSurface: AppTokens.canvas,
      inversePrimary: AppTokens.gold,
    );

    const textTheme = TextTheme(
      displayLarge: AppTokens.display,
      displayMedium: AppTokens.title,
      displaySmall: AppTokens.emptyTitle,
      headlineLarge: AppTokens.title,
      headlineMedium: AppTokens.emptyTitle,
      headlineSmall: AppTokens.cardTitle,
      titleLarge: AppTokens.emptyTitle,
      titleMedium: AppTokens.cardTitle,
      titleSmall: AppTokens.label,
      bodyLarge: AppTokens.body,
      bodyMedium: AppTokens.body,
      bodySmall: AppTokens.meta,
      labelLarge: AppTokens.button,
      labelMedium: AppTokens.label,
      labelSmall: AppTokens.eyebrow,
    );

    final inputRadius = BorderRadius.circular(AppTokens.rInput);

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      fontFamily: AppTokens.fontBody,
      textTheme: textTheme,
      scaffoldBackgroundColor: AppTokens.canvas,
      splashColor: AppTokens.splashGold,
      highlightColor: Colors.transparent,
      hoverColor: AppTokens.splashGold,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: AppTokens.ink,
        surfaceTintColor: Colors.transparent,
        systemOverlayStyle: systemUiOverlayStyle,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppTokens.brandWordmark,
      ),
      cardTheme: CardThemeData(
        color: AppTokens.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.rCard),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AppTokens.surface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: AppTokens.emptyTitle,
        contentTextStyle: AppTokens.body,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.rHero),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AppTokens.tint,
        modalBackgroundColor: AppTokens.tint,
        surfaceTintColor: Colors.transparent,
        modalBarrierColor: AppTokens.scrim,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppTokens.rSheetTop),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: AppTokens.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: AppTokens.goldWash,
        elevation: 0,
        height: AppTokens.dockHeight,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            color: selected ? AppTokens.ink : AppTokens.inkSoft,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return selected
              ? AppTokens.label
              : AppTokens.caption.copyWith(color: AppTokens.inkSoft);
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppTokens.stone,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppTokens.s16,
          vertical: AppTokens.s12,
        ),
        labelStyle: AppTokens.meta,
        hintStyle: AppTokens.body.copyWith(color: AppTokens.inkSoft),
        helperStyle: AppTokens.caption,
        errorStyle: AppTokens.caption.copyWith(color: AppTokens.danger),
        prefixIconColor: AppTokens.inkSoft,
        suffixIconColor: AppTokens.inkSoft,
        border: UnderlineInputBorder(
          borderRadius: inputRadius,
          borderSide: BorderSide.none,
        ),
        enabledBorder: UnderlineInputBorder(
          borderRadius: inputRadius,
          borderSide: BorderSide.none,
        ),
        focusedBorder: UnderlineInputBorder(
          borderRadius: inputRadius,
          borderSide: const BorderSide(
            color: AppTokens.goldDeep,
            width: AppTokens.focusBorderWidth,
          ),
        ),
        errorBorder: UnderlineInputBorder(
          borderRadius: inputRadius,
          borderSide: const BorderSide(
            color: AppTokens.danger,
            width: AppTokens.focusBorderWidth,
          ),
        ),
        focusedErrorBorder: UnderlineInputBorder(
          borderRadius: inputRadius,
          borderSide: const BorderSide(
            color: AppTokens.danger,
            width: AppTokens.focusBorderWidth,
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppTokens.ink,
          foregroundColor: AppTokens.canvas,
          disabledBackgroundColor: AppTokens.stone,
          disabledForegroundColor: AppTokens.inkSoft,
          minimumSize: const Size(0, AppTokens.buttonHeight),
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.s20,
            vertical: AppTokens.s12,
          ),
          shape: const StadiumBorder(),
          textStyle: AppTokens.button,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppTokens.ink,
          backgroundColor: AppTokens.stone,
          disabledForegroundColor: AppTokens.inkSoft,
          disabledBackgroundColor: AppTokens.stone,
          side: BorderSide.none,
          minimumSize: const Size(0, AppTokens.buttonHeight),
          padding: const EdgeInsets.symmetric(
            horizontal: AppTokens.s20,
            vertical: AppTokens.s12,
          ),
          shape: const StadiumBorder(),
          textStyle: AppTokens.button,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AppTokens.ink,
          disabledForegroundColor: AppTokens.inkSoft,
          minimumSize: const Size(AppTokens.touchMin, AppTokens.touchMin),
          shape: const StadiumBorder(),
          textStyle: AppTokens.button,
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: AppTokens.ink,
        foregroundColor: AppTokens.canvas,
        shape: StadiumBorder(),
        elevation: 4,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: AppTokens.stone,
        selectedColor: AppTokens.ink,
        secondarySelectedColor: AppTokens.ink,
        checkmarkColor: AppTokens.canvas,
        shape: const StadiumBorder(),
        side: BorderSide.none,
        labelStyle: AppTokens.pill,
        secondaryLabelStyle: AppTokens.label.copyWith(color: AppTokens.canvas),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.ink;
          return Colors.transparent;
        }),
        checkColor: const WidgetStatePropertyAll(AppTokens.canvas),
        side: const BorderSide(
          color: AppTokens.borderStrong,
          width: AppTokens.focusBorderWidth,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.surface;
          return AppTokens.inkSoft;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.ink;
          return AppTokens.stone;
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        trackOutlineWidth: const WidgetStatePropertyAll(0),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: AppTokens.surface,
        surfaceTintColor: Colors.transparent,
        headerBackgroundColor: AppTokens.tint,
        headerForegroundColor: AppTokens.ink,
        headerHeadlineStyle: AppTokens.title,
        headerHelpStyle: AppTokens.eyebrow,
        weekdayStyle: AppTokens.eyebrow,
        dayStyle: AppTokens.tabular(AppTokens.body),
        yearStyle: AppTokens.tabular(AppTokens.body),
        dayForegroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.canvas;
          if (states.contains(WidgetState.disabled)) {
            return AppTokens.inkSoft.withValues(alpha: 0.45);
          }
          return AppTokens.ink;
        }),
        dayBackgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.ink;
          return Colors.transparent;
        }),
        todayForegroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.canvas;
          return AppTokens.goldDeep;
        }),
        todayBackgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.ink;
          return Colors.transparent;
        }),
        todayBorder: const BorderSide(
          color: AppTokens.goldDeep,
          width: AppTokens.focusBorderWidth,
        ),
        yearForegroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.canvas;
          return AppTokens.ink;
        }),
        yearBackgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.ink;
          return Colors.transparent;
        }),
        dividerColor: AppTokens.hairline,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.rHero),
        ),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: AppTokens.surface,
        dialBackgroundColor: AppTokens.stone,
        dialHandColor: AppTokens.ink,
        dialTextColor: WidgetStateColor.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.canvas;
          return AppTokens.ink;
        }),
        hourMinuteColor: WidgetStateColor.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.goldWash;
          return AppTokens.stone;
        }),
        hourMinuteTextColor: WidgetStateColor.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.ink;
          return AppTokens.inkSoft;
        }),
        dayPeriodColor: WidgetStateColor.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.ink;
          return AppTokens.stone;
        }),
        dayPeriodTextColor: WidgetStateColor.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return AppTokens.canvas;
          return AppTokens.inkSoft;
        }),
        dayPeriodBorderSide: BorderSide.none,
        entryModeIconColor: AppTokens.inkSoft,
        helpTextStyle: AppTokens.eyebrow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.rHero),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: AppTokens.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 4,
        textStyle: AppTokens.body,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.rInput),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: AppTokens.ink,
          borderRadius: BorderRadius.circular(AppTokens.s8),
        ),
        textStyle: AppTokens.caption.copyWith(color: AppTokens.canvas),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: AppTokens.goldDeep,
        linearTrackColor: AppTokens.stone,
      ),
      badgeTheme: const BadgeThemeData(
        backgroundColor: AppTokens.danger,
        textColor: AppTokens.surface,
      ),
      dividerTheme: const DividerThemeData(
        color: AppTokens.hairline,
        thickness: AppTokens.hairlineWidth,
        space: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppTokens.ink,
        contentTextStyle: AppTokens.meta.copyWith(color: AppTokens.canvas),
        actionTextColor: AppTokens.gold,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppTokens.rSnack),
        ),
        insetPadding: const EdgeInsets.fromLTRB(
          AppTokens.s16,
          0,
          AppTokens.s16,
          AppTokens.snackBottomMargin,
        ),
      ),
    );
  }
}
