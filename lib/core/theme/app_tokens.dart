import 'package:material_ui/material_ui.dart';

/// KYUJUSAN 93 "Tactile Editorial" design tokens for ClassCue.
///
/// All colour, shape, elevation, spacing, sizing, and typography values live
/// here so presentation widgets never hardcode hex colours or raw font sizes.
class AppTokens {
  const AppTokens._();

  // ---------------------------------------------------------------------------
  // Colour tokens
  // ---------------------------------------------------------------------------

  /// Scaffold canvas — a step deeper than tint so pure white cards lift cleanly
  /// without borders.
  static const Color canvas = Color(0xFFF6F3EC);

  /// Warm ivory tint for app bars and modal bottom sheets.
  static const Color tint = Color(0xFFFAF9F6);

  /// Pure white elevated surface for cards, dialogs, and the floating dock.
  static const Color surface = Color(0xFFFFFFFF);

  /// Warm stone fill for inputs, inactive pills, and secondary buttons.
  static const Color stone = Color(0xFFEFECE6);

  /// Slightly deeper warm stone used for shimmer highlights and drag handles.
  static const Color stoneDeep = Color(0xFFE5E0D7);

  /// Primary text and primary filled controls (Soft Charcoal).
  static const Color ink = Color(0xFF242321);

  /// Warm graphite secondary ink for legacy compatibility.
  static const Color inkSecondary = Color(0xFF4A4741);

  /// Metadata and secondary text (>= 4.5:1 on canvas, surface, and stone).
  static const Color inkSoft = Color(0xFF6E6A63);

  /// Champagne gold — SHAPES ONLY (bars, dots, rings, icons on ink).
  /// Never use as text on light surfaces (2.4:1 on white).
  static const Color gold = Color(0xFFC5A46D);

  /// Deep champagne gold for text and focus rings (>= 5:1 on every surface).
  static const Color goldDeep = Color(0xFF7D5E22);

  /// Soft warm gold wash for avatar circles, icon badges, and role pills.
  static const Color goldWash = Color(0xFFF5EFE2);

  /// Delicate warm gold hairline for legacy badges.
  static const Color goldBorder = Color(0xFFE3D4B7);

  /// Modal backdrop scrim.
  static const Color scrim = Color(0x66242321);

  /// Subtle 8% ink hairline (0.5px scroll under-bar, sticky bar divider).
  static const Color hairline = Color(0x14242321);

  /// Warm editorial border tokens (dashed empty queue + legacy compatibility).
  static const Color borderSubtle = Color(0xFFE8E5DF);
  static const Color borderStrong = Color(0xFFD9D4CA);

  /// Gold @ 8% Material ink splash tint.
  static const Color splashGold = Color(0x14C5A46D);

  // Semantic pairs (each text-on-wash pair >= 5:1, warm & teal editorial tones)
  static const Color success = Color(0xFF2F6B4F);
  static const Color successWash = Color(0xFFE7F1EC);
  static const Color successBorder = Color(0xFFC5E5D5);

  static const Color warn = Color(0xFF8A5A00);
  static const Color warnWash = Color(0xFFFBEFD5);
  static const Color warnBorder = Color(0xFFF5DC9E);

  static const Color danger = Color(0xFFA23B32);
  static const Color dangerWash = Color(0xFFF8E4E1);
  static const Color dangerBorder = Color(0xFFEDC4BE);

  /// Teal info semantic tone (no blue/violet hues).
  static const Color info = Color(0xFF2B6B6B);
  static const Color infoWash = Color(0xFFE3F0EF);
  static const Color infoBorder = Color(0xFFBEDBD9);

  // Warm terracotta accent for Admin role cues
  static const Color terracotta = Color(0xFF8A3B12);
  static const Color terracottaWash = Color(0xFFFFF5ED);
  static const Color terracottaBorder = Color(0xFFF5C9A8);

  // Shadow colour tokens
  static const Color shadowAmbient = Color(0x14242321);
  static const Color shadowKey = Color(0x0A242321);
  static const Color shadowElev2 = Color(0x1F242321);
  static const Color shadowFrame = Color(0x18242321);

  // ---------------------------------------------------------------------------
  // Shape & elevation tokens
  // ---------------------------------------------------------------------------

  static const double rCard = 22;
  static const double rHero = 26;
  static const double rSheetTop = 28;
  static const double rDock = 28;
  static const double rInput = 14;
  static const double rSnack = 16;
  static const double rChip = 10;
  static const double rStadium = 999;

  /// Card elevation on warm ivory canvas.
  static const List<BoxShadow> elev1 = [
    BoxShadow(color: shadowAmbient, blurRadius: 24, offset: Offset(0, 8)),
    BoxShadow(color: shadowKey, blurRadius: 2, offset: Offset(0, 1)),
  ];

  /// Elevated floating dock and sheet shadow.
  static const List<BoxShadow> elev2 = [
    BoxShadow(color: shadowElev2, blurRadius: 32, offset: Offset(0, 12)),
  ];

  // ---------------------------------------------------------------------------
  // Spacing & ergonomic size tokens (4pt grid)
  // ---------------------------------------------------------------------------

  static const double s4 = 4;
  static const double s6 = 6;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double s28 = 28;
  static const double s32 = 32;
  static const double s40 = 40;
  static const double s48 = 48;

  static const double screenPadding = 20;
  static const double touchMin = 48;
  static const double buttonHeight = 52;
  static const double inputHeight = 52;
  static const double segmentedHeight = 48;
  static const double pillVisualHeight = 40;
  static const double statusPillHeight = 24;
  static const double dockHeight = 64;
  static const double dockMarginHorizontal = 16;
  static const double dockMarginBottom = 10;
  static const double dockScrimHeight = 28;
  static const double snackBottomMargin = dockHeight + s24;
  static const double spinnerSize = 18;
  static const double spinnerStroke = 2;
  static const double focusBorderWidth = 1.5;
  static const double hairlineWidth = 0.5;
  static const double accentBarWidth = 3;
  static const double dotSm = 4;
  static const double dividerDotSize = 5;
  static const double dotMd = 6;
  static const double dragHandleWidth = 36;
  static const double dragHandleHeight = 4;
  static const double emptyCircleSize = 88;
  static const double emptyIconSize = 34;
  static const double emptyMaxTextWidth = 280;
  static const double emptyShiftUp = 24;
  static const double splashLockupWidth = 220;
  static const double appBarEmblemSize = 28;
  static const double authEmblemSize = 72;
  static const double authEmblemCompactSize = 48;
  static const double weekNavButtonSize = 40;
  static const double dayPillHeight = 64;
  static const double rDayPill = 16;
  static const double dayPillPopScale = 1.04;
  static const double avatarLg = 48;
  static const double avatarMd = 36;
  static const double hubIconCircleSize = 44;
  static const double progressBarHeight = 5;
  static const double footerEmblemSize = 20;
  static const double fabClearance = 84;

  // ---------------------------------------------------------------------------
  // Typography tokens (Fraunces + Manrope bundled in assets/fonts)
  // ---------------------------------------------------------------------------

  static const String fontDisplay = 'Fraunces';
  static const String fontBody = 'Manrope';

  /// Splash / login wordmark (Fraunces 34/38 w600 -0.6).
  static const TextStyle display = TextStyle(
    fontFamily: fontDisplay,
    fontSize: 34,
    height: 38 / 34,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.6,
    color: ink,
  );

  /// Big metric numbers on admin stat cards (Fraunces 28/32 w600 tabular).
  static const TextStyle statValue = TextStyle(
    fontFamily: fontDisplay,
    fontSize: 28,
    height: 32 / 28,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.4,
    color: ink,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Screen titles (Fraunces 26/30 w600 -0.3).
  static const TextStyle title = TextStyle(
    fontFamily: fontDisplay,
    fontSize: 26,
    height: 30 / 26,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
    color: ink,
  );

  /// Empty-state headlines & sheet titles (Fraunces 20/26 w600).
  static const TextStyle emptyTitle = TextStyle(
    fontFamily: fontDisplay,
    fontSize: 20,
    height: 26 / 20,
    fontWeight: FontWeight.w600,
    color: ink,
  );

  /// Compact serif brand wordmark for the top AppBar (Fraunces 20/24 w600).
  static const TextStyle brandWordmark = TextStyle(
    fontFamily: fontDisplay,
    fontSize: 20,
    height: 24 / 20,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.3,
    color: ink,
  );

  /// Day pill numbers (Manrope 18/22 w700 tabular).
  static const TextStyle dayNumber = TextStyle(
    fontFamily: fontBody,
    fontSize: 18,
    height: 22 / 18,
    fontWeight: FontWeight.w700,
    color: ink,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Profile sheet display name (Manrope 18/24 w700).
  static const TextStyle profileName = TextStyle(
    fontFamily: fontBody,
    fontSize: 18,
    height: 24 / 18,
    fontWeight: FontWeight.w700,
    color: ink,
  );

  /// Card & section titles (Manrope 17/22 w700).
  static const TextStyle cardTitle = TextStyle(
    fontFamily: fontBody,
    fontSize: 17,
    height: 22 / 17,
    fontWeight: FontWeight.w700,
    color: ink,
  );

  /// List row titles such as user directory rows (Manrope 16/22 w700).
  static const TextStyle listTitle = TextStyle(
    fontFamily: fontBody,
    fontSize: 16,
    height: 22 / 16,
    fontWeight: FontWeight.w700,
    color: ink,
  );

  /// Primary body copy & field input text (Manrope 15/22 w500).
  static const TextStyle body = TextStyle(
    fontFamily: fontBody,
    fontSize: 15,
    height: 22 / 15,
    fontWeight: FontWeight.w500,
    color: ink,
  );

  /// Button labels (Manrope 15/20 w700).
  static const TextStyle button = TextStyle(
    fontFamily: fontBody,
    fontSize: 15,
    height: 20 / 15,
    fontWeight: FontWeight.w700,
    color: ink,
  );

  /// Empty-state subtitle copy (Manrope 14/20 w500 inkSoft).
  static const TextStyle bodySmall = TextStyle(
    fontFamily: fontBody,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w500,
    color: inkSoft,
  );

  /// Secondary metadata (Manrope 13/18 w500 inkSoft).
  static const TextStyle meta = TextStyle(
    fontFamily: fontBody,
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w500,
    color: inkSoft,
  );

  /// Field labels, dock active labels, and emphasized small headers (13/16 w700).
  static const TextStyle label = TextStyle(
    fontFamily: fontBody,
    fontSize: 13,
    height: 16 / 13,
    fontWeight: FontWeight.w700,
    color: ink,
  );

  /// Inactive pill / chip copy (Manrope 13/16 w500).
  static const TextStyle pill = TextStyle(
    fontFamily: fontBody,
    fontSize: 13,
    height: 16 / 13,
    fontWeight: FontWeight.w500,
    color: ink,
  );

  /// Status pills and compact badges (Manrope 12/16 w700).
  static const TextStyle statusPill = TextStyle(
    fontFamily: fontBody,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.1,
    color: ink,
  );

  /// Helper & caption copy (Manrope 12/16 w500 inkSoft).
  static const TextStyle caption = TextStyle(
    fontFamily: fontBody,
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
    color: inkSoft,
  );

  /// Uppercase eyebrows & section micro-headers (Manrope 11/14 w700 +0.8).
  static const TextStyle eyebrow = TextStyle(
    fontFamily: fontBody,
    fontSize: 11,
    height: 14 / 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.8,
    color: inkSoft,
  );

  /// Gold-deep eyebrow for NEXT / LIVE lecture cues (Manrope 11/14 w700 +0.8).
  static const TextStyle eyebrowGold = TextStyle(
    fontFamily: fontBody,
    fontSize: 11,
    height: 14 / 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.8,
    color: goldDeep,
  );

  /// Monospace snippet style for setup diagnostics.
  static const TextStyle monoCode = TextStyle(
    fontFamily: 'monospace',
    fontSize: 12,
    height: 16 / 12,
    fontWeight: FontWeight.w500,
    color: tint,
  );

  /// Applies tabular numerals to any text style (times, dates, counts).
  static TextStyle tabular(TextStyle style) {
    return style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
  }
}
