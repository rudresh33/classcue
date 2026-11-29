# ClassCue — Final Independent QA Report (Pre-Viva Freeze)

**Prepared by:** Independent Viva Examiner & QA Verifier (`qa-verifier`)  
**Workspace:** `D:\projects\classcue` (branch `feat/coverage-and-smart-slots`)  
**Target Milestone:** Pre-Viva Freeze (Dec 1)  
**Audit Scope:** Stage 0.5 Baseline → Stage 1 (`supabase/migrations/008_tba_electives_curriculum.sql`) → Stage 2 (Flutter Features & Audit Fixes) → Stage 3 (KYUJUSAN 93 Editorial UI & 360px/SafeArea Hardening)

---

## 1. Executive Summary & Overall Verdict

| Stage | Scope | Checkpoint | QA Verdict |
|---|---|---|---|
| **Stage 0.5** | Baseline capture & 30-item audit triage | Pre-change HEAD | **PASSED** (`flutter analyze`: 0 issues; `flutter test`: 6/6; `flutter build web`: exit 0) |
| **Stage 1** | `supabase/migrations/008_tba_electives_curriculum.sql` (4,974 lines) | `ckpt-1-sql-008` | **GO** (after 3 High defects + 3 polish items patched & verified in Postgres 16) |
| **Stage 2** | Flutter TBA, Electives, Guided 3-Step Rollover, Realtime & Audit Fixes | `ckpt-2-features` | **GO** (21/21 RPC contracts matched; 15/15 unit/widget tests; both minor notes resolved) |
| **Stage 3** | KYUJUSAN 93 Palette, Brand Logo, SafeArea & 360px Mobile Hardening | Pending Checkpoint 3 | **GO (Static & Diff)** — pending human local PowerShell build/test run |

### Overall Gate Recommendation: **GO** (for Checkpoint 3 after local PowerShell verification)
- **Zero blocking defects** found across all 28 Stage 3 files (27 modified + 1 added) and all untouched Stage 1/Stage 2 layers.
- **Zero indigo/purple remnants** (`primaryIndigo`, `secondarySlate`, `Colors.indigo`, `Colors.purple`, `Colors.deepPurple`, `ColorScheme.fromSeed`, or legacy hex values) anywhere in `lib/`.
- **Zero Stage 2 logic drift**: All RPC signatures, RLS role gates, C1/C2/C5/C6/C8 guards, TBA Admin-only protections, 7-second Undo snackbars, and `ConfirmActionDialog` flows remain intact. Moreover, both minor non-blocking notes from Stage 2 (`reschedule_sheet.dart:228-231` primary `facultyId` check on covered sessions, and `admin_rollover_section.dart:320-329, 1047-1056` active-faculty code guard) were cleanly resolved.
- **All 6 modal bottom sheets** (`ProfileSheet`, `ElectivePickerSheet`, `LectureDetailSheet`, `CreatePollSheet`, `RescheduleSheet`, `AdminEditUserSheet`) use `AppTheme.sheetBottomPadding(context, ...)` (`max(viewPadding.bottom, viewInsets.bottom) + extra`), protecting against Android 3-button / gesture navigation bars and soft keyboard overlaps.
- **Note on local commands:** Per orchestrator guardrails, `flutter analyze`, `flutter test`, and `flutter build web` were not executed from the sandboxed subagent during Stage 3; exact verification commands for the human operator are listed in **Section 6**.

---

## 2. Stage-by-Stage Verification Progression

### Stage 0.5 — Baseline Capture
- **Baseline metrics recorded:** `flutter analyze` (0 issues), `flutter test` (6 passed), `flutter build web` (exit 0).
- **Audit triage:** Mapped all 30 High/Medium items (16 High, 14 Medium; 2 Low tracked separately) from `docs/VIVA_AUDIT_AND_TEST_SCENARIOS.md` into Bucket 1 (SQL), Bucket 2 (Flutter Feature), and Bucket 3 (UI/Responsive).

### Stage 1 — SQL Migration (`008_tba_electives_curriculum.sql`)
- **Zero modifications** to `001`–`007`; all schema, data, RLS, and RPC evolutions isolated in idempotent migration `008` (4,974 lines).
- **Independent Adversarial Audit caught & verified fixes for 6 items:**
  1. *(High — Fixed)* Cross-cohort & non-student leak in `courses_conflict_for_cohort()` and `import_semester_timetable()` when joining `student_electives` → scoped strictly to `p.role = 'student'` and cohort membership.
  2. *(High — Fixed)* Missing 3rd clash check (`lecture_sessions` vs unmaterialized `base_timetable`) and unclamped past date range in `_apply_student_electives()` → fixed with planner-safe clamped future bounds and complete 3-way clash verification.
  3. *(High — Fixed)* Premature `course_faculty` pruning in `import_semester_timetable()` Step 2d (`>= p_effective_from` → `>= v_today`).
  4. *(Polish — Fixed)* `get_my_elective_options()` `SELECT DISTINCT` deduplication and valid SQL `ORDER BY` inside `string_agg`.
  5. *(Polish — Fixed)* `get_available_slots()` `COALESCE(..., FALSE)` null guard.
  6. *(Security — Fixed)* `is_student_in_current_cohort()` restricted to CR/Admin with `SET search_path = public, pg_temp`, `is_active IS TRUE`, and strict `REVOKE`/`GRANT`.
- **Verified invariants:** 43 core + 16 elective = 59 OB-32 curriculum courses seeded idempotently; TBA `faculty_id IS NULL` safe across all triggers, overlap checks, and RPCs; Smart Parallel-Elective Overlap Rule active; all 28 `SECURITY DEFINER` / helper functions enforce `SET search_path = public, pg_temp`, `is_active IS TRUE`, and explicit `REVOKE`/`GRANT`; Realtime publication expanded to `poll_votes`, `courses`, `cohorts`, `course_cohorts`, `course_faculty`, `profiles`, and `student_electives`.

### Stage 2 — Flutter Features, RPC Parity & Audit Fixes (`ckpt-2-features`)
- **21/21 RPC signatures & response keys** verified verbatim against `008_tba_electives_curriculum.sql` (`get_my_elective_options`, `set_student_electives`, `admin_set_student_electives`, `admin_overview_counts`, `admin_list_users`, `admin_update_user_profile`, `admin_manage_cohort`, `import_semester_timetable`, `reassign_course_faculty`, `update_lecture_session`, `undo_last_lecture_change`, `opt_in_coverage`, `withdraw_coverage`, `check_slot_conflicts`, `get_available_slots`, `create_poll_with_options`, `get_poll_results`, `confirm_poll_option`, `close_poll_as_fallback`, `expire_stale_polls`, `generate_lecture_sessions`).
- **Automated test suite expanded:** 6 → 15 unit/widget tests in `test/widget_test.dart` covering CSV parser hardening (unclosed quotes, mid-field quotes, duplicate headers, TBA/`mentoring`/`is_elective`), nullable `facultyId` TBA models, provisional `Cohort` metadata, `ElectiveOption`, `AdminOverviewCounts`, `TimetableImportResult`, and live `PollViewData.isVotingOpen`.

### Stage 3 — KYUJUSAN 93 Editorial UI & Mobile Hardening (Current Diff)
- **KYUJUSAN 93 Visual Identity:** Warm Ivory canvas (`#FAF9F6`), Pure White cards (`#FFFFFF`), Warm Border (`#E8E5DF`), Soft Charcoal primary ink & actions (`#242321`), Warm Stone muted ink (`#6E6A63`), restrained Champagne Gold accents (`#C5A46D` / `#8C6D3B` / `#F6F1E7`), and accessible semantic status tones.
- **Brand Logo (`lib/core/widgets/brand_logo.dart`):** Renders `assets/images/kyujusan_logo.png` (registered in `pubspec.yaml:65-66`) with a graceful `'93'` fallback via `errorBuilder`; integrated into `LoginScreen`, `StudentOnboardingScreen`, `EnvSetupErrorScreen`, `RoleShellScreen` AppBar, and `ProfileSheet` footer.
- **Android SafeArea & 360px Layout Audit:** All 6 modal sheets protected with `AppTheme.sheetBottomPadding(context, ...)`; `SystemUiOverlayStyle` applied globally (`lib/main.dart:19`) and via `AnnotatedRegion` on top-level screens; all 5 guaranteed 360px overflow widgets + Stage 2 admin/elective layouts hardened with `Wrap`, `Flexible`, `ConstrainedBox`, and compact iconless `SegmentedButton`s.

---

## 3. Complete Audit Resolution Ledger (All 30 High/Medium Items + 2 Low)

Cross-referenced against `docs/VIVA_AUDIT_AND_TEST_SCENARIOS.md` Section 1:

### Section A — Auth, Self Sign-Up, Deactivation & Profile Races
| ID | Sev | Finding | Status | Verified Implementation |
|---|---|---|---|---|
| **A1** | HIGH | Unhandled async error & concurrent `_bootstrap()` / `_onAuthChange` profile-load race | **RESOLVED** (Stage 2) | `lib/features/auth/auth_provider.dart` serialized load guard + `try/catch` error capture |
| **A2** | HIGH | Mid-session deactivation fails to sign out & leaves `profiles`/`notifications` writable | **RESOLVED** (Stages 1 & 2) | `008`: `is_active IS TRUE` on `update_own_safe_profile` & `mark_own_notifications_read` (read kept for clean sign-out); `AuthProvider` Realtime `profiles` subscription + resume refresh auto-signs out inactive users |
| **A3** | MEDIUM | Live role/cohort/batch changes ignored until re-login | **RESOLVED** (Stage 2) | `TimetableProvider`, `PollsProvider`, `NotificationsProvider` compare full profile key (`id`, `role`, `cohortId`, `labBatch`, `isActive`) + `RoleShellScreen` refreshes profile on resume |
| **A4** | MEDIUM | Loose email validation & clickable signup submit when cohort is null | **RESOLVED** (Stages 2 & 3) | `lib/features/auth/login_screen.dart` strict email regex + submit disabled while `_loadingCohorts || _selectedCohortId == null` |

### Section B — Realtime Sync, IST Timezone & "Timetable Updated" Bar
| ID | Sev | Finding | Status | Verified Implementation |
|---|---|---|---|---|
| **B1** | HIGH | Realtime publication omits `poll_votes`, `courses`, `cohorts`, `course_cohorts`, `course_faculty`, `profiles` | **RESOLVED** (Stages 1 & 2) | `008` idempotently adds all 7 missing tables (including `student_electives`) to `supabase_realtime`; `PollsProvider` subscribes to `poll_votes`; `TimetableProvider` refreshes reference cache on unknown IDs & metadata events |
| **B2** | MEDIUM | "Timetable updated" bar jumps across weeks & triggers on batch generation | **RESOLVED** (Stage 2) | Anchored strictly to `change_history` (`timetable.latestPublishedChangeAt` + `notifications.history`) in `lib/features/timetable/timetable_tab.dart:29-42, 75-78` |
| **B3** | MEDIUM | IST midnight rollover drift & non-reactive Today state | **RESOLVED** (Stage 2) | `TimetableProvider.onAppResumed()` detects IST date change and refreshes today/week bounds (`lib/features/shell/role_shell_screen.dart:66`) |

### Section C — Coverage, Partial Coverage, Withdrawal, Undo & Polls
| ID | Sev | Finding | Status | Verified Implementation |
|---|---|---|---|---|
| **C1** | HIGH | Covering faculty can confirm polls & overwrite primary faculty's slot | **RESOLVED** (Stages 1 & 2) | `008`: `confirm_poll_option` requires active primary faculty or Admin; `lib/features/polls/polls_tab.dart:260-274` restricts `_canConfirm` to Admin or matching primary `facultyId` |
| **C2** | HIGH | Primary faculty can silently cancel/move an actively `covered` session without warning | **RESOLVED** (Stage 2) | `lib/features/reschedule/reschedule_sheet.dart:789-790, 840-898, 1183` red coverage warning banner + mandatory acknowledgment checkbox + ConfirmActionDialog warning |
| **C3** | HIGH | Stale `isVotingOpen` snapshot causes late-vote RLS errors & broken early-confirm UX | **RESOLVED** (Stage 2) | `PollViewData.isVotingOpen` dynamically checks `poll.isOpen && poll.closesAt.isAfter(DateTime.now().toUtc())`; verified by unit test in `test/widget_test.dart:319-359` |
| **C4** | HIGH | `PollsProvider.refreshAll()` unbounded N+1 storm & single-poll crash blast radius | **RESOLVED** (Stage 2) | `fetchPolls(limit: 50)` + per-poll isolated `try/catch` in `PollsProvider.refreshAll()` |
| **C5** | HIGH | `CreatePollSheet` allows publishing conflicted options & past-today/covered sessions | **RESOLVED** (Stage 2) | `lib/features/polls/create_poll_sheet.dart:138-139, 381-405, 1264-1267` filters out `isCovered` and ended sessions; blocks publish if `_hasConflictedOption \|\| _isCheckingAnyOption` |
| **C6** | MEDIUM | Confirmed poll corrupts `"Original slot"` display & premature `reasonCtrl.dispose()` | **RESOLVED** (Stage 2) | `lib/features/polls/polls_tab.dart:339` uses `originalDate`/`originalStartTime`/`originalEndTime`; stateful `_ConfirmPollOptionDialog` (`polls_tab.dart:595-741`) owns and disposes `_reasonCtrl` safely |
| **C7** | MEDIUM | `withdraw_coverage()` overwrites original cancellation reason & partial-cover remainder visibility | **RESOLVED (Reason) / BY DESIGN (Remainder)** (Stage 1) | `008`: `withdraw_coverage()` restores original cancellation reason from `change_history`; unused partial-cover remainder surfaces as a `Freed Slot` in `get_available_slots()` for rescheduling |
| **C8** | MEDIUM | `RescheduleSheet` opens Restore mode without running conflict check | **RESOLVED** (Stage 2) | `lib/features/reschedule/reschedule_sheet.dart:119-123, 132-135, 791-795` auto-runs `_runConflictCheck()` in `initState()` and blocks submit while checking or conflicted |
| *(Low)* | LOW | Shared-course CR cross-cohort poll cancellation | **DOCUMENTED** | By design for shared courses (`course_cohorts` membership); B1/B2 lab isolation verified clean |

### Section D — Admin Rollover, CSV Parser, Cohort Promotion & Faculty Reassignment
| ID | Sev | Finding | Status | Verified Implementation |
|---|---|---|---|---|
| **D1** | HIGH | Future-dated `reassign_course_faculty` immediately revokes old faculty's `course_faculty` membership | **RESOLVED** (Stages 1 & 2) | `008`: keeps outgoing faculty attached (non-primary) when `p_effective_from > today_ist()`; `lib/features/admin/admin_tools_tab.dart:674-692` surfaces clear future-handover notice |
| **D2** | HIGH | Rollover rejects `'mentoring'` slots & traps single-cohort rollovers of shared courses | **RESOLVED** (Stages 1 & 2) | `008`: accepts `session_type IN ('theory', 'practical', 'mentoring')` and supports `p_prune_stale_course_cohorts` before shared-course check; wired in `admin_rollover_section.dart:856-881` |
| **D3** | HIGH | Cohort promotion retains stale `course_cohorts` links forever | **RESOLVED** (Stages 1 & 2) | `008` `p_prune_stale_course_cohorts` unlinks stale courses cleanly on rollover; `admin_rollover_section.dart` exposes toggle & displays pruned count in dry-run/confirm dialog |
| **D4** | MEDIUM | CSV parser silently swallows unclosed quotes, mid-field quotes & duplicate headers | **RESOLVED** (Stage 2) | `lib/core/utils/csv_timetable_parser.dart` strict RFC-4180 validation; 3 dedicated regression tests in `test/widget_test.dart:114-148` |
| **D5** | MEDIUM | Admin Faculty Reassignment UI cannot assign unassigned courses & stale dropdown selection | **RESOLVED** (Stage 2) | `lib/features/admin/admin_tools_tab.dart:91-140, 500-516` dynamically syncs live courses/faculty and supports `TBA — Unassigned slots / course` (`oldFacultyId: null`) |
| **D6** | MEDIUM | `AdminEditUserSheet` hides `faculty_type` & blocks editing users in inactive cohorts | **RESOLVED** (Stages 1 & 2) | `008`: `admin_list_users()` returns `faculty_type` and `admin_update_user_profile()` allows keeping existing inactive cohort; `admin_user_cohort_sheets.dart:66, 114-126` wired cleanly |
| **D7** | MEDIUM | `fetchAdminOverviewCounts()` client-side scan hits PostgREST 1,000-row cap | **RESOLVED** (Stages 1 & 2) | `008`: server-side `admin_overview_counts()` RPC (exact counts + TBA & provisional counts); wired in `admin_tools_tab.dart:266, 1069-1100` |
| *(Low)* | LOW | Change Log UX gaps (`cover_opt_in` course label, `status_update` filter chip) | **PARTIALLY RESOLVED** (Stages 2 & 3) | `alerts_log_tab.dart:147, 177-179` now displays `covering_course_id` for `cover_opt_in` and includes `'Restored / Status'` (`status_update`) filter chip; non-trailing cohort auto-promote regex remains editable manually in dialog |

### Section E — OB-32 & NEP Programme Readiness
| ID | Sev | Finding | Status | Verified Implementation |
|---|---|---|---|---|
| **E1** | HIGH | No TBA / Unassigned Faculty support | **RESOLVED** (Stages 1, 2 & 3) | Nullable `faculty_id` across schema/triggers/RPCs (`008`), TBA support in Visual Builder & CSV, `Faculty TBA` pill & `Icons.person_off_outlined` in `LectureCard`/`TimetableTab`/`LectureDetailSheet`, Admin-only TBA mutation/poll/coverage guards, and TBA assignment in `AdminToolsTab` |
| **E2** | HIGH | No Split Electives / Per-Student Course Enrollment | **RESOLVED** (Stages 1 & 2) | `student_electives` table + Smart Parallel-Elective Overlap Rule + 3-way clash guard (`008`); `ElectivePickerSheet` + Timetable prompt + Profile quick-access + unenrolled elective coverage copy |
| **E3** | MEDIUM | No Admin Room Management or Course Archival UI | **DEFERRED (Post-Viva)** | Explicitly scoped out of Pre-Viva Freeze; existing campus rooms & OB-32 catalog (59 courses) + ad-hoc NEP course creation via Rollover Wizard cover immediate rollout |
| **E4** | MEDIUM | Hardcoded `B1`/`B2` Lab Batches & Missing NEP Session Types | **PARTIALLY RESOLVED / DEFERRED** | `'mentoring'` session type **RESOLVED** across SQL, CSV parser, and Visual Builder; expanding beyond `B1`/`B2` (to `B3`/`B4`) deferred to post-viva schema release |

### Section F — Mobile Layout, 360px Overflow & Android SafeArea
| ID | Sev | Finding | Status | Verified Implementation |
|---|---|---|---|---|
| **F1** | HIGH | `ProfileSheet` vertical overflow when keyboard opens on 360px phones | **RESOLVED** (Stage 3) | `lib/features/auth/profile_sheet.dart:81-93` wrapped in `SingleChildScrollView` + `AppTheme.sheetBottomPadding(context, extra: 20)` |
| **F2** | HIGH | Modal bottom sheets lack bottom `SafeArea` / `viewPadding.bottom` (Android 3-button & gesture nav overlap) + System UI chrome | **RESOLVED** (Stage 3) | `AppTheme.sheetBottomPadding(context, ...)` (`app_theme.dart:67-71`) applied to all 6 sheets (`ProfileSheet`, `ElectivePickerSheet`, `LectureDetailSheet`, `CreatePollSheet`, `RescheduleSheet`, `AdminEditUserSheet`) + `AppTheme.systemUiOverlayStyle` (`app_theme.dart:56-63`, `main.dart:19`, `AnnotatedRegion` on top-level screens) |
| **F3** | HIGH | Guaranteed 360px horizontal overflows in 5 widgets (+ Stage 2 rollover/elective widgets) | **RESOLVED** (Stage 3) | 1. `polls_tab.dart:498-529` (`Wrap`)<br>2. `reschedule_sheet.dart:747-785, 902-911` (compact iconless 4-segment `SegmentedButton`)<br>3. `admin_rollover_section.dart:585-625, 708-774, 982-1000, 1544-1591, 1697-1722` & `admin_tools_tab.dart:401-447, 951-1044` (`Wrap`, stacked full-width buttons, custom Cohort card layout, compact segments)<br>4. `alerts_log_tab.dart:56-90, 358-401` (`Wrap` header & ellipsized segments)<br>5. `lecture_detail_sheet.dart:692-732` (`Wrap` header) |
| **F4** | MEDIUM | AppBar `RoleBadge` & `PollsTab` FAB tight spacing on 360px / scaled fonts | **RESOLVED** (Stage 3) | `role_shell_screen.dart:109-145` clamps `RoleBadge` width to `(width * 0.52).clamp(130, 210)` + `Flexible` ellipsis inside `RoleBadge`; `polls_tab.dart:157` increases `ListView` bottom clearance to `108px` |

---

## 4. Stage 3 Boundary & Static Hygiene Verification

- **Strict Layer Isolation Verified (`git status --short` against `ckpt-2-features`):**
  - **Untouched:** `lib/core/config/**`, `lib/core/models/**`, `lib/core/router/**`, `lib/core/services/**`, `lib/core/utils/**`, all `lib/features/*/*_provider.dart`, `supabase/**`, `test/**`, `env.json`.
  - **Removed Legacy Symbols:** `AppTheme.primaryIndigo` and `AppTheme.secondarySlate` were removed from `lib/core/theme/app_theme.dart`; independent line-by-line inspection of all 28 Stage 3 files plus `lib/core/router/app_router.dart` and `lib/main.dart` confirms **zero** dangling references.
- **Test String Compatibility (`test/widget_test.dart`):**
  - `EnvSetupErrorScreen` preserves `'Supabase Environment Required'`, `'--dart-define-from-file=env.json'`, and `'KYUJUSAN 93'`.
  - `StatusBadge.lecture(...)` preserves `'Scheduled'`, `'Cancelled'`, `'Rescheduling Pending'`, `'Rescheduled'`, and `'Covered'`.
- **Stage 2 Minor Notes Closed in Stage 3:**
  - `lib/features/reschedule/reschedule_sheet.dart:228-231` now passes `widget.session.facultyId` (primary faculty) instead of `effectiveFacultyId` when Admin checks conflicts on a covered session.
  - `lib/features/admin/admin_rollover_section.dart:320-329, 1047-1056` now validates `_draftFacultyCode` against `validFacultyCodes` (falling back to `'TBA'`) so deactivating a faculty mid-session cannot trigger a `DropdownButtonFormField` assertion.

---

## 5. Stage 3 Changed Files Inventory (28 Files Total)

### Added (1)
1. `lib/core/widgets/brand_logo.dart`

### Modified (27)
1. `pubspec.yaml`
2. `lib/main.dart`
3. `lib/core/theme/app_theme.dart`
4. `lib/core/widgets/confirm_action_dialog.dart`
5. `lib/core/widgets/empty_state_view.dart`
6. `lib/core/widgets/env_setup_error_screen.dart`
7. `lib/core/widgets/lecture_card.dart`
8. `lib/core/widgets/mobile_shell_frame.dart`
9. `lib/core/widgets/role_badge.dart`
10. `lib/core/widgets/smart_slot_chips.dart`
11. `lib/core/widgets/status_badge.dart`
12. `lib/core/widgets/widgets.dart`
13. `lib/features/admin/admin_rollover_section.dart`
14. `lib/features/admin/admin_tools_tab.dart`
15. `lib/features/admin/admin_user_cohort_sheets.dart`
16. `lib/features/auth/login_screen.dart`
17. `lib/features/auth/onboarding_screen.dart`
18. `lib/features/auth/profile_sheet.dart`
19. `lib/features/coverage/open_slots_tab.dart`
20. `lib/features/notifications/alerts_log_tab.dart`
21. `lib/features/polls/create_poll_sheet.dart`
22. `lib/features/polls/polls_tab.dart`
23. `lib/features/reschedule/reschedule_sheet.dart`
24. `lib/features/shell/role_shell_screen.dart`
25. `lib/features/timetable/elective_picker_sheet.dart`
26. `lib/features/timetable/lecture_detail_sheet.dart`
27. `lib/features/timetable/timetable_tab.dart`

---

## 6. Manual Verification & Pre-Release Checklist (Human Operator)

Run the following steps locally in PowerShell (`D:\projects\classcue`) before tagging/committing **Checkpoint 3** and deploying to production:

### A. Automated Formatting, Static Analysis, Tests & Web Build
```powershell
cd D:\projects\classcue
dart format .
flutter pub get
flutter analyze
flutter test
flutter build web --dart-define=SUPABASE_URL=https://example.supabase.co --dart-define=SUPABASE_ANON_KEY=dummy
```
- **Expected:** `flutter analyze` → `No issues found!`; `flutter test` → `15/15` passed; `flutter build web` → exit `0`.

### B. Android Mobile & 360px Physical/Emulator Visual Check
1. Build debug/release APK with your local `env.json`:
   ```powershell
   flutter build apk --dart-define-from-file=env.json
   ```
2. Verify on a `360×800` Android viewport with **3-button navigation enabled** (and again with gesture pill):
   - Open `ProfileSheet` and focus `Display Name` (confirm zero RenderFlex overflow and `Sign Out` button clears the 3-button nav bar).
   - Open `RescheduleSheet` on a cancelled lecture (confirm 4-segment `Cancel / Move / Room / Restore` fits cleanly and bottom CTA clears nav bar).
   - Open `CreatePollSheet`, `ElectivePickerSheet`, `LectureDetailSheet`, and `AdminEditUserSheet` (confirm zero bottom nav overlap).
   - Inspect `PollsTab` (confirmed option card + FAB clearance), `AlertsLogTab` (`Change Log` with `'Permanent Update'` + `'Reverted'`), `AdminToolsTab` (`Rollover` 3-step wizard + `Users` Cohort cards), and `RoleShellScreen` AppBar (`ClassCue` + `RoleBadge` at 1.15x system font scale).
   - Confirm `assets/images/kyujusan_logo.png` renders crisply across Login, Onboarding, AppBar, and Profile Sheet.

### C. Pre-Release Packaging & Production Deployment
1. **Regenerate Android Adaptive Launcher Icons (Manual Step):** Stage 3 registered `assets/images/kyujusan_logo.png` for in-app branding (`BrandLogo`), but Android launcher mipmaps (`android/app/src/main/res/mipmap-*`) were not auto-regenerated. Run `flutter_launcher_icons` or Android Studio Image Asset Studio using `assets/images/kyujusan_logo.png` on Warm Ivory (`#FAF9F6`) background before cutting the final release APK.
2. **Commit Checkpoint 3:** Stage ONLY verified app/doc files (NEVER `env.json`) and commit as `ckpt-3-ui-kyujusan93`.
3. **Production Supabase Migration (`classcue`):** Apply `supabase/migrations/008_tba_electives_curriculum.sql` to the hosted `classcue` project only after verifying it cleanly on staging (`test`), and confirm `student_electives`, `admin_overview_counts()`, and Realtime publication tables are live.
