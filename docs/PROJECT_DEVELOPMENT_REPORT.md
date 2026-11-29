# ClassCue: Comprehensive Project Development Report

**Project:** ClassCue (by Team KYUJUSAN 93)  
**Course:** IMC-704: Design Thinking for Data-Driven App Development  
**Institution:** Goa Business School (GBS), Goa University  
**Course Instructor:** Mr. Venkatesh Prabhu  
**Repository Branch:** `feat/coverage-and-smart-slots`  
**Release Checkpoint:** `ckpt-4-brand-ui-v2` (Commit `be5b248`, 30 Nov 2026)  

---

## 1. Executive Summary & Verified Release Metrics

ClassCue is a production-grade Flutter (Web + Android) and Supabase (PostgreSQL 16) academic scheduling platform built for Goa Business School, Goa University. Over four distinct product versions, ClassCue progressed from early paper prototypes and exploratory low-code experiments into a hardened, RLS-enforced multi-role system supporting commuting students, Class Representatives (CRs), permanent/visiting/contributory faculty, and programme administrators across both outgoing OB-32 cohorts and incoming NEP 2020 batches.

### Verified Repository & Quality Metrics (as of `be5b248`)

| Metric | Verified Value | Evidence Source |
| --- | --- | --- |
| **Total Git Commits** | `20` commits (`d844544` to `be5b248`, 22 Nov - 30 Nov 2026) | `git log` |
| **Release & Checkpoint Tags** | `6` tags (`v1.1-working-baseline`, `backup/pre-agents-007`, `ckpt-1-sql-008`, `ckpt-2-features`, `ckpt-3-brand-ui-v1`, `ckpt-4-brand-ui-v2`) | `git tag -n` |
| **SQL Migrations** | `8` sequential migrations (`001`-`008`, `12,916` lines of PostgreSQL 16 SQL) + `seed.sql` (`202` lines) | `supabase/migrations/` |
| **Database Objects** | `15` RLS-protected tables + `profile_directory` view, `28` `SECURITY DEFINER` RPCs/helpers, `11` Realtime-enabled tables | `001`-`008`, `docs/FINAL_QA_REPORT.md` |
| **OB-32 Curriculum Catalog** | `59` pre-seeded courses (`43` core Sem I-X + `16` electives) + unrestricted NEP inline course creation | `008_tba_electives_curriculum.sql` |
| **Flutter Application Code** | `58` Dart files in `lib/` (`21` shared widgets, `3` theme/token/motion files, `9` model files, `1` unified Supabase service, `8` feature modules) | `lib/` |
| **Static Analysis & Tests** | `flutter analyze`: `0` issues; `flutter test`: `15/15` passing (up from `6/6` baseline) | `docs/FINAL_QA_REPORT.md`, `test/widget_test.dart` |
| **Pre-Viva Audit Closure** | `32` findings audited (`16` High, `14` Medium, `2` Low); all `16/16` High findings resolved; `0` blocking QA defects in Stage 4 v2 | `docs/VIVA_AUDIT_AND_TEST_SCENARIOS.md`, `docs/FINAL_QA_REPORT.md` |
| **CI/CD Pipeline** | Automated GitHub Actions release Android APK workflow (`build_apk.yml`) with static analysis gate | `.github/workflows/build_apk.yml` |

---

## 2. Product Evolution Across 4 Versions

### Version 1 (Sep 2026): Empathize, Paper Prototyping & HTML/FlutterFlow Pivot
- **Field Discovery:** Student interviews, commuter observations, CR consultations, and faculty interviews revealed the root problem: lecture cancellations, room swaps, B1/B2 lab splits, and shared cross-semester electives (such as `IMC-716 Internet of Things`) were communicated via unstructured WhatsApp forwards, causing wasted commutes and double-booked classrooms.
- **Paper Prototype v1.0 Testing:** Early prototype tests surfaced two pivotal behavioral findings:
  1. Commuting students needed an immediate at-a-glance status summary before leaving home rather than reading chat threads.
  2. One-tap cancel toggles on faculty cards caused accidental cancellations and erroneous student notifications, proving the need for explicit conflict previews, confirmation dialogs, and an atomic undo safety net.
- **Architectural Pivot (Low-Code to Custom Flutter + PostgreSQL 16):** Early UI planning explored static HTML mockups and FlutterFlow, but low-code platforms could not cleanly enforce database-level Row-Level Security (RLS), transactional advisory locks across concurrent faculty bookings, strict `B1`/`B2` lab batch isolation, or anonymous poll vote privacy. The project pivoted to a clean-slate Flutter + Supabase PostgreSQL 16 architecture.

### Version 2 (22 Nov - 28 Nov 2026): Core Flutter Client & Migrations `001`-`006`
- **`d844544` (22 Nov 2026):** Initialized the ClassCue Flutter workspace (`com.kyujusan93.classcue`) with Material 3 (`package:material_ui/material_ui.dart`) and Android/Web targets.
- **`501e208` & `5fbffe6` (23 Nov 2026):** Authored core PostgreSQL 16 migrations:
  - `001_initial_schema.sql` (`278` lines): Core academic tables, IST timezone helpers (`today_ist()`, `now_ist()`), constraints, and initial 4-table Realtime publication.
  - `002_rls_policies.sql` (`561` lines): Strict RLS scoping across all roles and least-privilege column grants (revoking direct `UPDATE`/`DELETE` on `lecture_sessions`).
  - `003_conflict_rpc_and_triggers.sql` (`1,776` lines): Unified advisory lock (`pg_advisory_xact_lock(704000, 1)`), overlap triggers, conflict-checking RPC, and reschedule/undo RPCs.
  - `004_poll_notifications_and_session_generator.sql` (`189` lines): Materialized session generator (`generate_lecture_sessions`) and poll notification triggers.
  - `supabase/seed.sql` (`202` lines): Re-runnable GBS M.Sc. IDS Sem VII & Sem IX Term I timetable seed (2 cohorts, 8 courses, 7 GBS rooms, 13 accounts, 25 weekly base slots).
- **`a61f8a1` (`v1.1-working-baseline`, 23 Nov 2026):** Delivered the full role-scoped Flutter client (Student, CR, Faculty, Admin) with Today/Weekly views, Commute Snapshot, Non-Routine 48h Reminder, conflict-checked Reschedule Sheet, anonymous Polls, and Alerts/Change Log.
- **`94f7a12` (28 Nov 2026) & `ed9e751` (28 Nov 2026):** Extended scheduling intelligence with:
  - `005_course_aware_coverage.sql` (`1,584` lines): Course-aware faculty coverage (`covering_course_id`) so replacement faculty teach their own assigned course to the shared cohort, plus `withdraw_coverage()`.
  - `006_smart_slot_finder.sql` (`1,991` lines): Partial-duration coverage (e.g., 1h of a 2h cancelled slot), `get_available_slots()` Smart Free-Slot Finder surfacing freed remainders, and atomic permanent `base_timetable` split undo (`undo_last_lecture_change()`).

### Version 3 (23 Nov - 29 Nov 2026): Migration `007` Rollover, Self Sign-Up & CI APK
- **`fe369d3` & `7ac31d5` (23 Nov 2026):** Added Android `INTERNET` permission, GitHub Actions release APK workflow (`.github/workflows/build_apk.yml`), and NDK pinning for reliable CI builds.
- **`aa89295` (29 Nov 2026):** Authored `007_admin_rollover_and_signup.sql` (`1,563` lines) and paired Flutter workflows:
  - Student-only self sign-up (`handle_new_auth_user` forcing `role = 'student'` regardless of client metadata) and onboarding.
  - Admin CSV semester rollover (`import_semester_timetable` with dry-run validation), mid-term faculty reassignment (`reassign_course_faculty`), cohort/user management (`admin_manage_cohort`, `admin_list_users`, `admin_update_user_profile`), and `is_active` deactivation guards across key RPCs.

#### Scoped Attribution: Intermediate V3 Review Feedback (Mohal Gawas, Roll No. 2315)
During review of the intermediate V3 build, **Mohal Gawas (Roll No. 2315)** provided targeted UX and feature review suggestions specifically focused on that build:
1. Requesting clearer visibility of the **"Timetable updated"** timestamp so students can immediately see freshness.
2. Highlighting usability friction in the **student account sign-up** workflow.
3. Recommending **UI simplification** for dense screens.
4. Surfacing **poll and interface friction points** observed during V3 walkthroughs.

All engineering design, SQL architecture, audit hardening, and Flutter implementation addressing those V3 observations (and the broader V4 transformation below) were executed by **Rudresh Achari (Roll No. 2330)**.

### Version 4 Final (29 Nov - 30 Nov 2026): Pre-Viva Audit, Migration `008`, KYUJUSAN 93 Design System (v1 & v2) & Verified Release APK
- **`6668eeb` (`backup/pre-agents-007`, 29 Nov 2026):** Conducted an adversarial pre-viva static audit (`docs/VIVA_AUDIT_AND_TEST_SCENARIOS.md`) documenting **32 findings** (`16` High, `14` Medium, `2` Low) across Auth, Realtime, Coverage/Polls, Rollover, OB-32/NEP readiness, and 360px/Android SafeArea geometry, plus 10 Viva Examiner Stress Scenarios.
- **`4409909` (`ckpt-1-sql-008`, 29 Nov 2026):** Authored and independently verified `008_tba_electives_curriculum.sql` (`4,974` lines):
  - Nullable `faculty_id` (`Faculty TBA`) across `base_timetable`, `base_timetable_history`, `lecture_sessions`, triggers, and RPCs.
  - Provisional cohort metadata (`timetable_status`, `timetable_version_label`, `curriculum_tag`).
  - Split Electives (`student_electives` table, `get_my_elective_options()`, `set_student_electives()`, `admin_set_student_electives()`, Smart Parallel-Elective Overlap Rule, and filtered student RLS/notifications).
  - Idempotent 59-course OB-32 catalog seed (`43` core + `16` electives) with zero elective count caps for NEP readiness.
  - High/Medium SQL audit fixes (A2, B1, C1, C7, D1, D2, D3, D6, D7) including `admin_overview_counts()` and 7-table Realtime expansion.
  - Static adversarial audit caught 3 subtle High SQL edge cases (cross-cohort/non-student elective conflict leak, unmaterialized session-vs-base clash + date clamping, premature `course_faculty` pruning on future rollovers) and 3 polish items; all 6 were patched and verified GO on PostgreSQL 16.
- **`93b92ad` (`ckpt-2-features`, 29 Nov 2026):** Implemented all Stage 2 Flutter features and Bucket 2 High/Medium audit fixes:
  - Guided 3-Step Admin Rollover (`AdminRolloverSection`: Visual Builder with catalog suggestions + inline `+ New Course` + `TBA` + `mentoring` + Paste CSV with copyable codes + Dry Run/Publish).
  - Student Elective Picker (`ElectivePickerSheet` + Timetable prompt + Profile quick-access), Provisional Timetable banner, TBA faculty assignment (`oldFacultyId: null`), `admin_overview_counts()`, hardened RFC-4180 CSV parser, auth startup race/deactivation sign-out fixes (A1/A2/A3/A4), Realtime `poll_votes` + reference cache refresh (B1/B2/B3), and poll/coverage guards (C1/C2/C3/C4/C5/C6/C8).
  - Expanded automated tests in `test/widget_test.dart` from `6` to `15` passing tests.
- **`f795585` (`ckpt-3-brand-ui-v1`, 30 Nov 2026):** Applied KYUJUSAN 93 Editorial Design System v1 across 28 files (removing all indigo/purple styling, adding `BrandLogo` and Android launcher icons in `android/app/src/main/res/mipmap-*`, fixing F1-F4 360px overflows and modal SafeArea insets), bundled Fraunces & Manrope fonts and transparent brand assets (`assets/brand/`), and produced `docs/FINAL_QA_REPORT.md`.
- **`000fb88`, `1d3de0e`, `a5c8fc1`, `be5b248` (`ckpt-4-brand-ui-v2`, 30 Nov 2026):** Executed the 4-phase KYUJUSAN 93 "Tactile Editorial" v2 visual & motion upgrade (`docs/STAGE4_VISUAL_POLISH_V2.md`) touching 37 strictly allow-listed UI/theme/config files with zero changes to `supabase/`, `services/`, `models/`, `utils/`, `router/`, `*_provider.dart`, or `test/`:
  - **P1 (`000fb88`):** `AppTokens`, `AppMotion`, purple-free `ColorScheme`, `BrandMark`, one-shot `BrandSplashGate`, CSS-only `web/index.html` splash, and 11 shared `K*` components (`KCard`, `KButton`, `KField`, `KSelectField`, `KSegmented`, `KPillGroup`, `KStatusPill`, `showKSheet`/`showKSnack`, `KSkeleton`, `PressableScale`/`StaggerIn`/`BrandDivider`).
  - **P2 (`1d3de0e`):** Floating capsule dock with morphing ink active pill and keyboard slide-away, scroll-reactive AppBar hairline, keyboard-compressing Auth hero, `KSegmented` Today/Weekly + directional day-pill slide, and build-time IST `LIVE`/`NEXT`/`CANCELLED` `LectureCard` variants (eliminating noisy green bars and default "Scheduled" pills).
  - **P3 (`a5c8fc1`):** Polls, Create Poll sheet, Alerts/Change Log, Open Slots, Profile sheet, Elective Picker, Lecture Detail sheet (preserving 7s `UNDO`), and Reschedule sheet migrated to `showKSheet` and `K*` primitives.
  - **P4 (`be5b248`):** Replaced the dense 4-tab Admin strip with a 4-card Action Hub (`PopScope` back navigation), 3-segment Rollover progress bar with collapsed live summaries and destructive confirm sheets, grouped Course picker with inline `+ New course`, natural-height `2x2` System Health stat cards, and `Expire Stale Polls` confirmation sheet.
  - Passed all 9 Section 12 static/diff QA checks (`GO`, `0` defects), `flutter analyze` (`0` issues), `15/15` unit/widget tests, Web build, and verified release Android APK.

---

## 3. Engineering Architecture & Security Deep Dive

### A. Row-Level Security & Least-Privilege Grants
- **Zero Direct Sensitive Writes:** Direct client `INSERT`/`UPDATE`/`DELETE` is revoked on `lecture_sessions` and `student_electives`. `profiles` restricts client `UPDATE` strictly to `full_name` (and requires `is_active IS TRUE` via `008`), while `notifications` restricts client `UPDATE` strictly to `is_read` for active users.
- **No Upsert Privilege Traps:** `poll_votes` separates `.insert()` and `.update({'option_id': ...})` so RLS `WITH CHECK` policies cannot be bypassed or broken by PostgreSQL upsert semantics.
- **Deactivation Enforcement (Audit A2):** `current_user_role()` and all 17+ client-callable `SECURITY DEFINER` RPCs enforce `is_active IS TRUE` and `SET search_path = public, pg_temp`. `read_own_profile_or_admin` remains intentionally readable so `AuthProvider` (via Realtime `profiles` subscription and app-resume refresh) detects `is_active = false` and immediately executes a clean sign-out.
- **Scoped Elective Privacy:** `student_electives` restricts students to their own rows and restricts CRs strictly to students inside the CR's own cohort via `is_student_in_current_cohort()` (preventing cross-cohort student UUID probing on shared courses like `IMC-716`).

### B. Concurrency, Overlap Prevention & Smart Parallel-Elective Engine
- **Unified Advisory Lock:** All mutating scheduling and enrollment RPCs acquire `pg_advisory_xact_lock(704000, 1)` at transaction start, serializing concurrent coverage opt-ins, reschedules, poll confirmations, permanent undos, rollovers, and elective enrollments without deadlocks.
- **TBA Null-Safety:** `enforce_faculty_role()`, `enforce_base_timetable_no_overlap()`, `enforce_lecture_session_no_overlap()`, `check_slot_conflicts()`, and `get_available_slots()` skip faculty overlap checks when target or existing effective faculty is `NULL` (`Faculty TBA`) while strictly enforcing room and cohort+batch overlap rules. Only active `admin` can modify, cancel, restore, undo, or confirm polls on TBA sessions; `opt_in_coverage()` cleanly rejects TBA slots.
- **3-Way Parallel-Elective Clash Engine (`008`):**
  1. **Scheduling Side (`courses_conflict_for_cohort()` & `import_semester_timetable()`):** Core vs Core, Core vs Elective, and same-Elective overlaps in the same cohort/batch are strictly blocked. Two distinct electives (`is_elective = TRUE`) in the same cohort may run in parallel in different rooms with different faculty, UNLESS an active `role = 'student'` in an overlapping cohort matching both batches is enrolled in both in `student_electives`.
  2. **Enrollment Side (`_apply_student_electives()`):** Validates three simultaneous matrices before saving student picks: (a) future-clamped `base_timetable` vs `base_timetable`, (b) upcoming active `lecture_sessions` vs `lecture_sessions`, and (c) upcoming active `lecture_sessions` vs unmaterialized `base_timetable` slots, raising a clear clash error naming both courses and the overlapping time window.
  3. **Zero-Selection Fallback:** Students who have chosen 0 electives for their cohort see all cohort electives so their schedule is never silently blank; once >= 1 elective is chosen, `read_sessions_scoped` and notification triggers filter electives to enrolled courses only (CRs, Faculty, and Admins always see all electives).

### C. Realtime Sync & Hardened CSV Parser
- **11-Table Realtime Publication:** Migration `008` idempotently expanded `supabase_realtime` from 4 tables to 11 (`base_timetable`, `lecture_sessions`, `notifications`, `reschedule_polls`, `poll_votes`, `courses`, `cohorts`, `course_cohorts`, `course_faculty`, `profiles`, `student_electives`). `TimetableProvider` automatically triggers `loadReferenceData(force: true)` on metadata events or unseen IDs so newly rolled-over courses never display fallback `"Course"` labels.
- **RFC-4180 CSV Parser (`lib/core/utils/csv_timetable_parser.dart`):** Explicitly detects and rejects unclosed quoted fields at EOF, unexpected mid-field quotes, trailing characters after closing quotes, and duplicate column headers, while supporting `faculty_code = '' / 'TBA'`, `session_type = 'mentoring'`, and optional `is_elective`. Covered by dedicated unit tests in `test/widget_test.dart`.

---

## 4. Design Thinking & Accessibility Justification

### A. Progressive Disclosure in Admin Tools (14 Fields Reduced to 5)
In earlier versions, the Admin Rollover screen exposed up to 14 simultaneous configuration controls (cohorts, effective from/to, status, version label, replace switch, prune switch, session horizon, course search box, suggest checkbox, course dropdown, day, times, room, faculty, batch, type, elective). In Stage 4 v2:
- **Action Hub:** Replaced a cramped 4-segment strip with four plain-English `KCard` destinations (`Publish or update timetable`, `Assign faculty`, `Users & roles`, `System health`) with `PopScope` hardware-back support.
- **Rollover Step Simplification:** Step 1 exposes only 3 core decisions (Cohorts, Effective From, Official/Provisional) while folding 5 advanced flags into a collapsed `Advanced options` panel; Step 2 folds 3 secondary attributes into `Slot details` and consolidates the 3-widget course filter/checkbox/dropdown trio into a single grouped `KSelectField` with `+ New course` as row 1, reducing visible form complexity from ~14 fields to 5 core controls.
- **Safety Invariant ("Never Hide a Destructive Default"):** Both collapsed panels display a live one-line summary (e.g., `"Replaces current slots · Prune off · 21 days"` and `"ALL · Theory · Core"`), and Step 3 forces a dedicated confirmation `showKSheet` restating affected cohorts and destructive flags before calling `import_semester_timetable(..., dryRun: false)`.

### B. WCAG Contrast Engineering (`#C5A46D` vs `#7D5E22`)
A key design-engineering audit finding in Stage 4 v2 was contrast calibration of the KYUJUSAN 93 gold accent:
- **Champagne Gold (`#C5A46D`) on Pure White (`#FFFFFF`)** measures approximately **`2.4:1`** contrast, which fails WCAG AA (`4.5:1` normal text / `3.0:1` large text). Therefore, `#C5A46D` is restricted strictly to **non-text shapes** (3px left `LIVE`/`NEXT` accent bars, 6px unread/live dots, divider rules, and icons rendered on `#242321` charcoal where contrast exceeds `6.5:1`).
- **Deep Gold (`#7D5E22`)** was introduced specifically for **gold typography and focus rings**, delivering approximately **`6.0:1` on Pure White (`#FFFFFF`)**, **`5.5:1` on Warm Ivory (`#F6F3EC`)**, and **`5.3:1` on Gold Wash (`#F5EFE2`)**, comfortably exceeding WCAG AA across every light surface.
- **Body & Semantic Text:** Soft Charcoal (`#242321`) delivers `> 14:1` on light surfaces; Warm Stone Ink (`#6E6A63`) stays `>= 4.5:1` across `canvas`, `surface`, and `stone`; all four semantic wash pairs (`success #2F6B4F/#E7F1EC`, `warn #8A5A00/#FBEFD5`, `danger #A23B32/#F8E4E1`, `info #2B6B6B/#E3F0EF`) exceed `5.0:1`.

### C. Research-to-Feature Traceability (EDIPT Alignment)

| Research / Interview Insight | Stakeholder Persona | Implemented ClassCue Feature (V4 Final) |
| --- | --- | --- |
| Students commuted 45-90 minutes to campus only to find a morning lecture cancelled in a buried WhatsApp message. | Commuting Students (Interviews 1 & 2) | **Today's Commute Snapshot** card, build-time IST `LIVE NOW` / `NEXT · IN X MIN` cues, `Cancelled` struck cards, and change-history-anchored `"Timetable updated"` bar. |
| CRs spent hours chasing scattered group votes and manually reconciling B1/B2 lab batches and shared Sem VII/IX electives. | Class Representative (CR Persona Reframing) | **Smart Free-Slot Poll Creation** (`CreatePollSheet`), anonymous majority voting (`get_poll_results`), `Cancelled (Fallback)` closure, and strict `B1`/`B2` & cohort RLS isolation. |
| Faculty accidentally triggered cancellations on 1-tap cards and feared forgetting rescheduled/covered lectures. | Permanent & Visiting Faculty | Structured `RescheduleSheet` with live conflict preview, **Pre-Publish Confirmation Dialog**, **7-second atomic `UNDO`**, **48h Non-Routine Reminder**, and **C2 Active-Coverage Overwrite Warning**. |
| Visiting faculty contracts often finalize after term start, and NEP batches introduce parallel split electives. | Programme Admin (GBS) | **Faculty TBA** nullable slots, **Provisional Timetables**, **59-course OB-32 + inline NEP `+ New course`** Rollover Wizard, and **Student "My Electives"** picker with 3-way parallel clash guard. |

---

## 5. Team Contribution & Attribution Ledger

| Team Member | Roll No. | Verified Contribution Scope |
| --- | :---: | --- |
| **Rudresh Achari** | **2330** | Full-stack system architecture; PostgreSQL 16 schema, RLS policies, triggers, and SQL migrations (`001`-`008`, `12,916` lines + `seed.sql`); complete Flutter application implementation (`58` Dart files, `15` automated tests); 32-item pre-viva static & security audit; KYUJUSAN 93 Design System (v1 & Tactile Editorial v2) and Android/Web branding; GitHub Actions release Android APK CI pipeline; QA verification & release documentation. |
| **Mohal Gawas** | **2315** | Targeted UX and feature review suggestions on the **intermediate V3 build** only: specifically requesting clearer visibility of the "Timetable updated" timestamp, student account sign-up workflow usability, UI simplification, and surfacing poll/interface friction points observed on that version. |
| **Atmaram Mahale** | **2322** | Student survey and interview transcript review; Class Representative (CR) persona reframing during the Empathize/Define stage. |
| **Ayushi Kamrani** | **2326** | Conducting Student Interviews 1 and 2; assembling and formatting the course Engineering Notebook PDF. |

---

## 6. Post-Viva Roadmap (Deferred Scope)

The following items were explicitly scoped out of the December 1st Pre-Viva Freeze to protect release stability and form the planned V5 post-viva backlog:
1. **Admin Room Management & Course Archival UI (Audit E3):** Dedicated RPCs and Admin Hub UI to register new campus rooms/labs and deactivate or archive obsolete courses without SQL intervention.
2. **Dynamic Lab Batches Beyond `B1`/`B2` (Audit E4):** Generalizing batch constraints from `('ALL', 'B1', 'B2')` to cohort-configurable batch lists (e.g., `B3`/`B4` for larger NEP intakes).
3. **Weekly Horizontal `PageView` Swipe:** Adding horizontal swipe gestures between days in Weekly Timetable view alongside the existing animated day-pill strip.
4. **Automated Golden Widget Tests:** Adding pixel-level golden tests at `360x800` (1.0x and 1.3x font scale) in CI alongside the 15 existing unit/widget tests.
5. **KYUJUSAN 93 Editorial Dark Theme:** Extending `AppTokens` with a warm obsidian/charcoal dark palette preserving `>= 5:1` contrast ratios.
