# STAGE 4 (v2): KYUJUSAN 93 "Tactile Editorial" UI, Motion and Branded Startup

You are running `ui-artisan`, then `qa-verifier`, on `D:\projects\classcue`
(branch `feat/coverage-and-smart-slots`).

GOAL: turn the bordered, Material-default look into a warm, tactile, art-directed 360x800
experience with smooth motion and a branded startup, keeping 100% of the 008 backend logic,
RPC calls, role guards and tests intact. Identity is original: warm ivory, soft charcoal,
champagne gold and the KYUJUSAN "93" logo. Do not imitate any other app's colours or fonts.

PHASES (list the files touched after each):
P1 tokens + components + brand + splash | P2 shell + auth + timetable |
P3 polls + alerts + profile + empty states | P4 admin tools

## 0. GUARDRAILS
1. NEVER read, print, edit or stage `env.json`.
2. NEVER modify `supabase/**`, `lib/core/services/**`, `lib/core/models/**`,
   `lib/core/utils/**`, `lib/core/router/**`, any `*_provider.dart`, or any controller,
   notifier or repository file. Reading them is fine.
3. NEVER run `flutter` or `dart` commands; NEVER commit or push. The human does that.
   Read-only `git diff` and `rg` (or PowerShell `Select-String`) are allowed.
4. ALLOW-LIST, edit or create only: `lib/core/theme/**`, `lib/core/widgets/**`,
   `lib/features/**` (UI files only), `assets/brand/**`, `assets/fonts/**`, the `assets:`
   and `fonts:` sections of `pubspec.yaml`, `web/index.html` (startup splash only), and the
   single `builder:` argument of `MaterialApp.router` (wrap it, never replace it).
   No new runtime dependencies.
5. Keep `import 'package:material_ui/material_ui.dart';` everywhere, zero indigo/purple,
   full 360x800 and Android 3-button/gesture SafeArea compliance.
6. Do not rename widgets or change existing public constructor parameters. The additive
   optional `KSelectField` parameters explicitly specified in Section 4 are the only
   exception. Run
   `rg "find\.(text|byType|byKey)" test/` first and keep every string, type and key it uses.

## 1. READ FIRST (no edits yet)
`app_theme.dart`, `role_shell_screen.dart`, `test/widget_test.dart`, `pubspec.yaml`, `assets/`.
List every hard-coded `Colors.*`, `Color(0x`, `fontSize:` and `Duration(` in `lib/features`
and `lib/core/widgets`; all of them move to tokens.

## 2. BRAND ASSETS + STARTUP (P1)
The human supplies these (if missing, STOP and say which):
  assets/brand/kyujusan_lockup.png  full logo (93, ring, KYUJUSAN, gold rule), transparent
  assets/brand/kyujusan_emblem.png  93 + ring only, square, transparent (+ 2.0x/ and 3.0x/)
If a PNG still has a white background, draw it with `color: canvas` and
`colorBlendMode: BlendMode.multiply` so the white vanishes on ivory.
RULES: emblem for anything <= 96px (app bar 28, profile 44, login 72). Lockup only when
>= 200px wide (splash); smaller, the KYUJUSAN wordmark turns to dots. Pass `cacheWidth`
(size x devicePixelRatio) so the large source image is not decoded for a 28px icon, and
`precacheImage` the splash assets.
Create `lib/core/widgets/brand_mark.dart`: `BrandMark.emblem(size)`, `BrandMark.lockup(width)`.
Create `lib/core/widgets/brand_splash_gate.dart`: `BrandSplashGate({child, bool? enabled})`. Resolve the default at runtime as
`enabled ?? !WidgetsBinding.instance.runtimeType.toString().contains('TestWidgetsFlutterBinding')`
(do not use this non-constant expression directly as a Dart optional-parameter default). A dedicated
splash test must still be able to pass `BrandSplashGate(enabled: true)`.
  - Stack: app underneath, ivory splash overlay on top (also hides auth-redirect flicker).
  - ONE AnimationController; no Timer or Future.delayed (they break `flutter test`):
      0-600ms      lockup fades in, scale .96 -> 1, easeOutCubic
      300-750ms    "ClassCue" wordmark (serif, 34) rises 12px and fades in
      750-1300ms   hold
      1300-1600ms  overlay fades out (easeInCubic), then leaves the widget tree
  - Plays once per process (static flag), not on resume. Absorbs touches only while visible.
    Wrap the fading overlay in `IgnorePointer(ignoring: _fadingOut)` so touches pass through
    immediately once dismissal begins.
  - If `MediaQuery.disableAnimationsOf` is true: 400ms static, then fade.
  - Wired only via `MaterialApp.router(builder: ...)`. Never read or await a provider.
`web/index.html`: CSS-only pre-Flutter splash (ivory, emblem 112px centred), removed with a
300ms fade on the `flutter-first-frame` event. Set `pointer-events: none` on the splash element
immediately when `flutter-first-frame` triggers the CSS opacity fade.

## 3. TOKENS (P1) in `lib/core/theme/app_tokens.dart` and `app_motion.dart`
COLOUR
  canvas #F6F3EC  scaffold (a step deeper than v1's #FAF9F6 so white cards lift sans borders)
  tint #FAF9F6 (app bar, sheets)   surface #FFFFFF (cards)
  stone #EFECE6 (inputs, inactive pills, secondary buttons)
  ink #242321 (text, primary)      inkSoft #6E6A63 (meta; >= 4.5:1 on canvas, surface, stone)
  gold #C5A46D  SHAPES ONLY: bars, dots, rings, icons on ink. 2.4:1 on white, never text.
  goldDeep #7D5E22  gold text + focus ring (>= 5:1 on every surface)   goldWash #F5EFE2
  semantic text on wash, each pair >= 5:1:
    success #2F6B4F on #E7F1EC    warn #8A5A00 on #FBEFD5
    danger #A23B32 on #F8E4E1     info #2B6B6B on #E3F0EF (teal; no blue/violet hues)
SHAPE
  radius: card 22, login/hero card 26, sheet top 28, dock 28, input 14, snackbar 16,
  buttons and pills stadium.
  elev1 (cards): 0x14242321 blur 24 y8, plus 0x0A242321 blur 2 y1
  elev2 (dock, sheets): 0x1F242321 blur 32 y12  (v1's 0x0A/blur 20 vanishes on ivory)
SPACING  4pt grid (4 8 12 16 20 24 32); screen padding 20.
TYPE  bundle fonts in assets/fonts; no runtime fetching.
  Fraunces: ONLY screen titles, splash/login wordmark, empty-state headlines, big numbers.
  Manrope: everything else.
  display 34/38 w600 -0.6 | title 26/30 w600 -0.3 | emptyTitle 20/26 w600 | cardTitle 17/22 w700
  body 15/22 w500 | meta 13/18 w500 inkSoft | label 13/16 w700 | button 15/20 w700
  eyebrow 11/14 w700 +0.8 tracking UPPERCASE inkSoft (goldDeep for NEXT/LIVE)
  Min text 12 (eyebrows may be 11). Tabular figures on times, dates, counts.
MOTION (AppMotion)
  press 120ms easeOut | fast 180ms easeOutCubic (colour, size, chips) |
  base 260ms easeOutCubic (enter, expand, tab change) |
  emphasized 360ms easeInOutCubicEmphasized (nav pill, sheets, wizard steps) |
  exit 200ms easeInCubic. Stagger: 40ms steps, first 6 items only.

## 4. SHARED COMPONENTS (P1) in `lib/core/widgets/`
- KCard: surface, r22, elev1, padding 16-20, NO border. Max two surface levels per screen;
  never a card inside a card (sub-groups use a stone tint or spacing).
- KButton: primary (ink fill, canvas text) / secondary (stone fill, ink text) / text. Height
  52, stadium. Press = scale .97; `HapticFeedback.lightImpact()` on primary. Loading = label
  swaps to an 18px spinner (150ms), width fixed, taps ignored. Disabled = stone fill + inkSoft
  text (never a faded ink button).
- KField: label ABOVE (13/w700) + filled stone input, r14, height 52, no border at rest.
  Focus: fill -> white + 1.5px goldDeep (animated, fast). Error: 1.5px danger + danger helper
  below. Add `autofillHints` and `textInputAction` on email, password and name fields.
- KSelectField: replaces every DropdownButtonFormField. Looks like KField with a chevron; tap
  opens a KSheet list (search box when > 8 options, gold check on the selected row). Keep the
  existing value / onChanged contract. Add optional `Widget? headerAction` (rendered as the first
  row) and `String? Function(T)? groupBy` (to render labelled sections such as
  `Suggested for <cohort>` and `All N courses`).
- KSegmented: 2-3 mutually exclusive options (Today|Weekly, Open|Closed, Notifications|Change
  Log, Sign in|Create account, Official|Provisional, Visual Builder|Paste CSV, B1|B2). Stone
  track, ink thumb that SLIDES between options (base, AnimatedAlign), equal widths, height 48.
  Replaces every SegmentedButton and tab-strip-as-toggle.
- KPill group: 4+ options or multi-select. Stadium, visual height 40 / hit area 48. Active =
  ink fill + canvas text w700 (+ check icon if multi-select); inactive = stone fill + ink text
  w500; colour animates (fast). Wrap, or a horizontal list with the last pill clipped as a
  scroll hint.
- KStatusPill: wash background + deep text from the semantic pairs, height 24, 12/w700. The
  default state shows NO pill.
- showKSheet: wraps showModalBottomSheet: useSafeArea, isScrollControlled, drag handle, top
  r28, scrim 0x66242321, sheetAnimationStyle (emphasized in, exit out), padding =
  viewInsets.bottom + safe-area bottom + 16, sticky bottom action bar for the primary action.
- showKSnack: floating, ink bg, canvas text, r16, action in gold, bottom margin = dock height
  + 24 so it never hides behind the nav.
- EmptyStateView: 88px goldWash circle + goldDeep icon, serif emptyTitle, 14px inkSoft body
  (max 280 wide, centred), optional secondary KButton. Centred in the free space, shifted up
  24px; enters with fade + scale .96 -> 1 (base). Copy unchanged.
- KSkeleton: stone shimmer blocks shaped like the real cards, rows and stat tiles; one shared
  controller, 1.2s loop, off when animations are disabled. Replaces spinners on first load.
- PressableScale; StaggerIn (single controller + Interval per item); BrandDivider (1px gold
  rule fading out both sides with a 5px gold dot in the centre, echoing the logo's rule).

## 5. THEME WIRING (P1) in `app_theme.dart`
- Fully specified ColorScheme: primary ink, onPrimary canvas, secondary gold, surface white,
  error danger, EVERY surfaceContainer* = surface or stone, surfaceTint transparent, so no M3
  default purple leaks into pickers, dialogs, switches or sheets.
- Scaffold canvas; splash gold @ 8%; highlight transparent. InputDecorationTheme = KField look.
  Button, switch (ink track on, stone off, no outline), chip, datePicker, timePicker, dialog
  (r26), bottomSheet, snackBar, popupMenu and tooltip themes all built from tokens.
- pageTransitionsTheme: Android -> FadeForwardsPageTransitionsBuilder if the installed SDK
  has it, else FadeUpwardsPageTransitionsBuilder; iOS/macOS -> Cupertino builder.
- AppBarTheme: transparent, elevation 0, scrolledUnderElevation 0, no divider. Wrap shell and
  auth screens in AnnotatedRegion<SystemUiOverlayStyle> (transparent bars, dark icons,
  systemNavigationBarContrastEnforced false).
- TextTheme from the type scale; declare Fraunces and Manrope under `fonts:` in pubspec.
  Before writing `pubspec.yaml` `fonts:` entries, inspect the exact filenames inside
  `assets/fonts/`. Google Fonts may provide variable files (e.g.
  `Fraunces-VariableFont_...ttf`, `Manrope-VariableFont_wght.ttf`) or static files in a
  `static/` folder (e.g. `Fraunces_24pt-SemiBold.ttf`, `Manrope-Medium.ttf`); reference the
  actual supplied paths and filenames.

## 6. SHELL (P2) `role_shell_screen.dart`
- Floating capsule dock: surface, r28, height 64, elev2, margin fromLTRB(16, 4, 16, 10) inside
  SafeArea(top: false) (use max(10, bottom inset) so 3-button and gesture nav both clear it).
  Selected tab = ink pill that morphs wider (emphasized) to reveal its label (canvas, 13/w700)
  with a gold icon; unselected = 24px inkSoft icons. 48px hit areas, selectionClick haptic,
  Semantics labels. Dock slides down + fades (fast) while the keyboard is open.
- Content never sits under the dock: tab body bottom space = 64 + 10 + safe-bottom + 16 (tip:
  override MediaQuery padding.bottom for the body so inner SafeAreas inherit it), plus a 28px
  canvas -> transparent scrim behind the dock. "+ New Poll" becomes an extended stadium ink
  FAB, 16px above the dock.
- Tab change: keep each tab's state alive; crossfade + 12px rise (base in, exit out). With
  IndexedStack, animate the active child's opacity/offset; otherwise AnimatedSwitcher keyed
  per tab.
- AppBar: airy; BrandMark.emblem(28) + "ClassCue" (serif 20) + role badge pill (goldWash fill,
  goldDeep text, chevron, opens ProfileSheet). No divider; a 0.5px ink@8% hairline fades in
  once content scrolls under it.

## 7. AUTH (P2) `LoginScreen`, `StudentOnboardingScreen`
- Remove the outer ivory card (the page is the canvas). Centred: BrandMark.emblem(72) ->
  "ClassCue" (display) -> "BY KYUJUSAN 93" eyebrow -> BrandDivider -> ONE white KCard (r26,
  padding 24) holding KSegmented [Sign in | Create account], top-labelled KFields (password
  with show/hide), primary KButton, text-link row. Footer "IMC-704 · Design Thinking &
  Data-Driven App Development" as an 11px eyebrow at the bottom inside SafeArea.
- Sign in <-> Create account: horizontal slide + fade (base) while the card height animates
  (AnimatedSize). The hero compresses when the keyboard opens; no overflow at 360x800 or at
  textScale 1.3.
- Onboarding: Cohort = KSelectField (KPill group if <= 4 cohorts), Lab batch = KSegmented
  [B1|B2], helper text 13 inkSoft.

## 8. TIMETABLE (P2) `timetable_tab.dart`, `lecture_card.dart`
- Today|Weekly = KSegmented. Week row: 40px circular stone chevron buttons, "30 Nov – 5 Dec"
  (w700), a "This week" text pill.
- Day pills, 6 across with 6px gaps (~48x64): DAY eyebrow 11 + date 18/w700 tabular. Selected
  = ink fill, canvas text, scale 1.04 -> 1 (fast). Today (unselected) = 1.5px goldDeep ring.
  "Has sessions" = 4px dot (inkSoft; gold when selected). Changing day: content slides ±16px
  and crossfades (base), direction following day order.
- LectureCard (KCard r22, padding 16): eyebrow `10:30 – 12:30 · FF13 Lab · Batch B1` (time
  in ink, rest inkSoft); title 17/w700, max 2 lines; faculty row (16px icon + name) or
  "Faculty TBA" in warn colour; course code as a small stone chip. Trailing KStatusPill ONLY
  for a non-default status (Cancelled, Rescheduled, Room changed, Coverage open, Live) mapped
  from existing fields; add no model fields.
  Variants computed at build time from existing fields + the clock (no timers):
    NEXT = 3px gold accent bar + "NEXT · IN 25 MIN" eyebrow in goldDeep
    LIVE = bar + 6px gold dot + "LIVE NOW"
    CANCELLED = 60% opacity, struck title, danger pill
  Remove the identical green bars and the "Scheduled" pills.
- First load = KSkeleton cards, then StaggerIn on the first 6 cards.

## 9. POLLS, ALERTS, OPEN SLOTS, PROFILE (P3)
- Open|Closed and Notifications|Change Log = KSegmented with counts in the labels. Items are
  KCards; alerts get a KStatusPill by type (cancellation danger, reschedule warn, room change
  info, coverage goldWash, new poll stone); unread = 6px gold dot. Open-slot actions = stadium
  KButtons. Empty states use EmptyStateView.
- Create-poll sheet: showKSheet at ~0.9 height, sticky bottom bar with the primary button
  (disabled = stone), duration chips = KPill group, suggestion tiles = KCards whose "+ Add"
  pill morphs into a gold check once added.
- ProfileSheet (showKSheet): 48px goldWash initial avatar, name 18/w700, email meta, role
  pill; "Display name" KField with Save as a secondary KButton BELOW it; Sign out = soft
  danger stadium (danger wash fill, danger text, no outline); footer BrandDivider +
  "ClassCue · KYUJUSAN 93" with bottom padding = safe-area + 24 so nothing touches the edge.

## 10. ADMIN TOOLS (P4) `admin_tools_tab.dart`, `admin_rollover_section.dart`, faculty/users/maintenance
- Replace the 4-label tab strip with an ACTION HUB (local state, no router change): four
  KCards, each = 44px goldWash icon circle + title 17/w700 + one plain-English line + chevron:
    Publish or update timetable: Roll a semester schedule out to one or more cohorts.
    Assign faculty: Fill TBA slots or hand a course to another instructor.
    Users & roles: Search accounts and see who has which role.
    System health: Generate sessions, expire stale polls, check database totals.
  A tapped card opens its tool in place (slide + fade, emphasized) under a serif title and a
  "← Admin tools" back chip. Add PopScope so system back returns to the hub first.
- Rollover wizard: replace the 3-tab control with a 3-segment progress bar + "Step 1 of 3 ·
  Scope"; completed segments are tappable, later ones are not. Remove the wrapper cards:
  header + ONE step card. Steps change by horizontal slide + fade (emphasized). Preserve every
  existing state variable and default.
- Step 1 visible: cohort KPills (multi-select), "Effective from" date KField, KSegmented
  [Official | Provisional]. Inside a collapsed "Advanced options" panel (AnimatedSize, chevron
  rotates): end date, version label, Replace existing active slots, Prune stale course links,
  Generate dated sessions (KSelectField). While collapsed, show a one-line summary of the live
  values, e.g. "Replaces current slots · Prune off · 21 days". A destructive default must never
  be invisible.
- Step 2: Visual Builder|Paste CSV = KSegmented. Visible, in order: Course (ONE KSelectField;
  its sheet has "Suggested for <cohort>" and "All N courses" sections and "+ New course" as
  the first row, replacing the filter box + checkbox + dropdown trio with the same suggest/all
  logic), Day pills Mon–Sat (single select), Start/End as two time KFields showing the
  duration ("2 h"), Room and Faculty/TBA (KSelectFields), then "+ Add class". Inside a
  collapsed "Slot details" panel (summary e.g. "ALL · Theory · Core"): Batch KSegmented
  [ALL|B1|B2], Session type KPill group [Theory|Practical|Mentoring], Elective switch.
  Queued slots = compact lecture preview cards grouped by day with a 48px remove control; an
  empty queue = one dashed-outline hint card (the only dashed border in the app).
- Step 3: one KCard summary (cohorts, from-date, status pill, "N classes across D days",
  replace/prune flags, horizon), then stacked full-width KButtons: secondary "Validate (dry
  run)", primary "Publish timetable". Publish first opens a confirm KSheet restating scope
  and destructive flags ("Replaces current slots for IDS-SEM7") with "Publish now" /
  "Cancel", and still calls the SAME existing publish function. Validation output = tinted
  result cards (success / warn / danger) with today's text.
- Faculty: KSelectFields + KField + primary KButton. Users: sticky search KField; rows are
  list tiles (36px goldWash initial, name 16/w700, `email · CODE` meta, role KStatusPill,
  chevron) separated by spacing, not borders. Maintenance: 2x2 stat KCards at natural height
  (serif 28 value on top, 13px label under; fixes the empty gap), one primary KButton per
  action card; "Expire stale polls" confirms via KSheet first.

## 11. GLOBAL RULES
MOTION
- Every duration and curve comes from AppMotion; nothing over 400ms except the splash; no
  bounce or elastic.
- Enter = fade + 12px rise. Exit = fade only, faster. Never animate during scroll; stagger
  only the first screenful, once per screen entry.
- Honour `MediaQuery.disableAnimationsOf` everywhere (durations -> zero; shimmer/pulse off).
- Animate with FadeTransition / SlideTransition / AnimatedScale and friends; no Opacity on big
  subtrees; no Timers or Future.delayed in any widget.
ERGONOMICS
- Hit targets >= 48x48. Gold is never text on a light surface. Icon-only controls get
  Semantics or a tooltip. Selected state = shape + weight, not colour alone.
- Zero RenderFlex overflow at 360x800 for textScale 1.0 AND 1.3; bottom content clears the
  dock, the keyboard and both Android nav modes.
- Haptics: selectionClick on pills, segments, nav; lightImpact on primary CTAs; none on scroll.
- Use `withValues(alpha:)`, not `withOpacity`. No hard-coded colour, radius, size or duration
  outside the token files.

## 12. QA-VERIFIER (read-only; do not run flutter/dart)
1. `git diff --name-only` shows NOTHING under supabase/, lib/core/services|models|utils|router,
   any *_provider.dart or env.json, and nothing outside the allow-list.
2. `rg -n "indigo|purple|6750A4|6200EE" lib/` -> no hits.
3. `rg -n "SegmentedButton|OutlineInputBorder|DropdownButtonFormField" lib/` -> no hits
   (justify any that remain).
4. `rg -n "flutter/material.dart" lib/` -> no hits.
5. `git diff -U0 | rg "^\+.*(Future\.delayed|Timer)"` -> no added lines.
6. `Color(0x`, `fontSize:` and `Duration(milliseconds` appear only inside lib/core/theme/.
7. Provider and RPC call sites in touched files are unchanged (the diff shows only widget-tree
   and style lines).
8. Existing public constructors, strings, keys and types used by `test/` still exist; list
   every visible string you changed. Preserve the `EnvSetupErrorScreen` and `StatusBadge` test
   strings exactly: `Supabase Environment Required`, `--dart-define-from-file=env.json`,
   `KYUJUSAN 93`, and all existing status strings, so all 15 existing unit/widget tests remain
   untouched.
9. Splash plays once, absorbs touches only while visible, leaves the tree after fading, and
   the `enabled: false` path works.
REPORT (max 25 lines): files added or changed per phase, deviations, strings changed, and what
the human should eyeball: each tab at 360x800, login with the keyboard open, admin hub ->
rollover steps 1-3, one bottom sheet, and a real device in both 3-button and gesture nav.