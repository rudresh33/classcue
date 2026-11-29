# ClassCue (by Team KYUJUSAN 93)

Real-time academic timetable, conflict-free lecture rescheduling, course-aware faculty coverage, anonymous replacement-slot polling, and split-elective management for **Goa Business School (GBS), Goa University**.

Built for **IMC-704: Design Thinking for Data-Driven App Development** (M.Sc. Integrated Data Science, Goa Business School, Goa University; Course Instructor: **Mr. Venkatesh Prabhu**).

---

## 1. Project Overview & Problem Solved

Commuting students, Class Representatives (CRs), permanent/visiting/contributory faculty, and programme administrators at Goa Business School traditionally coordinate timetable changes through fragmented WhatsApp forwards and verbal announcements. ClassCue replaces informal messaging with a single, privacy-preserving, conflict-free source of truth across Web and Android.

Key operational outcomes:
- **Zero wasted commutes:** Today's Commute Snapshot, live IST clock cues (`LIVE NOW`, `NEXT · IN X MIN`), semantic status pills, and original-vs-updated slot strikethroughs give instant clarity before leaving home.
- **Zero double-bookings:** A unified PostgreSQL 16 advisory lock (`pg_advisory_xact_lock(704000, 1)`) and database overlap triggers enforce room, faculty, cohort, lab-batch (`ALL`/`B1`/`B2`), and parallel-elective constraints atomically.
- **Built for real academic transitions:** Supports OB-32 outgoing cohorts, NEP 2020 incoming cohorts (inline `+ New Course` creation and unrestricted split electives), TBA/unassigned visiting faculty, and Provisional semester timetables.

---

## 2. Role-Based Capabilities (PostgreSQL 16 RLS + 28 SECURITY DEFINER RPCs)

All access control is enforced at the database layer across **15 RLS-protected tables** (plus the `profile_directory` view) and **28 `SECURITY DEFINER` RPCs / helpers** (`SET search_path = public, pg_temp`, active-user `is_active IS TRUE` enforcement, least-privilege column grants, and zero direct client mutations on `lecture_sessions` or `student_electives`).

| Role | Core Capabilities | Enforced Security Boundaries |
| --- | --- | --- |
| **Student** | Today/Weekly timetable filtered by cohort, lab batch (`B1`/`B2`), and enrolled electives; Commute Snapshot; "My Electives" self-selection with 3-way clash prevention; anonymous poll voting; notifications and change log; self sign-up and display-name updates. | Cannot view other cohorts or opposite lab batches; cannot view other students' poll votes or elective choices; cannot probe faculty calendars (`check_slot_conflicts` / `get_available_slots` blocked); self sign-up always forces `role = 'student'`. |
| **Class Representative (CR)** | Full cohort visibility across all lab batches and electives; creates replacement-slot polls using Smart Free Slots; closes polls via Cancelled (Fallback); tracks real-time vote tallies via `get_poll_results()`. | Scoped to assigned cohort(s); cannot directly edit/cancel lectures or confirm poll winners; CR visibility on `student_electives` is strictly scoped to own cohort via `is_student_in_current_cohort()`. |
| **Faculty** | Non-Routine 48-hour Reminder banner; temporary or permanent cancel/move/room-change/restore via live conflict checks and Smart Free Slots; mandatory pre-publish confirmation + 7-second atomic `UNDO`; course-aware full or partial coverage opt-in and withdrawal; poll winner confirmation for primary lectures. | Can modify only own assigned lectures (covering faculty cannot overwrite primary lectures or confirm polls); cannot modify `Faculty TBA` slots; deactivated faculty lose write access immediately and are signed out on refresh/resume. |
| **Programme Admin** | Simplified 4-card Action Hub (`Publish or update timetable`, `Assign faculty`, `Users & roles`, `System health`); Guided 3-Step Semester Rollover Wizard (Visual Builder + Paste CSV + Dry Run + Confirm Publish); TBA faculty assignment and future-dated faculty handover; user/role/cohort management (promotion, `Official`/`Provisional` status, curriculum tags); exact server-side `admin_overview_counts()`, session generation, and stale-poll expiry. | Active `admin` role verified inside every admin RPC; destructive rollover actions require explicit confirmation sheets restating scope and flags; future-dated faculty handovers retain outgoing faculty access until effective date. |

---

## 3. Institutional & Curriculum Readiness (OB-32 + NEP)

ClassCue ships with an ordinance-agnostic curriculum model introduced in `supabase/migrations/008_tba_electives_curriculum.sql`:
- **Pre-Seeded OB-32 Catalog (`curriculum_tag = 'OB-32'`):** **59 M.Sc. Integrated (Data Science) courses** idempotently upserted (`ON CONFLICT (code) DO UPDATE`) covering **43 core courses** (Sem I-X: `IMC-101` to `IMC-106`, `IMC-201` to `IMC-206`, `IMC-301` to `IMC-306`, `IMC-401` to `IMC-406`, `IMC-501` to `IMC-506`, `IMC-601`, `IMC-602`, `IMC-651`, `IMC-652`, `IMC-701` to `IMC-704`, `IMC-801` to `IMC-803`, `IMC-1051`, `IMC-1052`) and **16 electives** (`IMC-610`, `IMC-611`, `IMC-710` to `IMC-717`, `IMC-910` to `IMC-915`), with `default_semester` and `has_lab` metadata.
- **NEP 2020 Ready:** No hardcoded elective count caps; admins can define new NEP courses inline (`+ New course` inside the Rollover Visual Builder Course picker) and tag cohorts freely (`curriculum_tag`).
- **Smart Parallel-Elective Overlap Rule:** Two distinct `is_elective = TRUE` courses in the same cohort may run in parallel in different rooms with different faculty, unless an active student in an overlapping cohort matching both batches is enrolled in both courses in `student_electives`.
- **TBA Faculty & Provisional Semesters:** `base_timetable.faculty_id` and `lecture_sessions.faculty_id` allow `NULL` (`Faculty TBA`) so provisional schedules (`timetable_status = 'provisional'` + `timetable_version_label`) can be published before visiting faculty contracts finalize, and assigned later via `reassign_course_faculty(p_old_faculty_id => NULL)`.

---

## 4. KYUJUSAN 93 Tactile Editorial Design System (v2)

ClassCue uses an original warm editorial visual language built on Flutter 3.50+ / Dart 3.14+ (`package:material_ui/material_ui.dart`) with zero runtime font fetching and zero indigo/purple defaults:

| Token | Value | Usage & Accessibility |
| --- | --- | --- |
| **Warm Ivory (`canvas`)** | `#F6F3EC` | Primary scaffold backdrop so pure-white cards lift cleanly without heavy outlines |
| **Pure White (`surface`)** | `#FFFFFF` | Borderless elevated `KCard` surfaces (`elev1`) and floating capsule dock (`elev2`) |
| **Warm Tint (`tint`)** | `#FAF9F6` | Modal sheet canvas and light editorial surfaces |
| **Warm Stone (`stone`)** | `#EFECE6` | Filled `KField` inputs, inactive `KPill` / `KSegmented` tracks, disabled `KButton` fills |
| **Soft Charcoal (`ink`)** | `#242321` | Primary typography, primary buttons, active dock/pill thumbs |
| **Warm Stone Ink (`inkSoft`)** | `#6E6A63` | Secondary metadata (>= 4.5:1 contrast across `canvas`, `surface`, and `stone`) |
| **Champagne Gold (`gold`)** | `#C5A46D` | **Shapes only** (accent bars, dots, rings, icons on charcoal; 2.4:1 on white, never used for text) |
| **Deep Gold (`goldDeep`)** | `#7D5E22` | Gold text, eyebrows, focus rings (>= 5:1 contrast on light surfaces) |
| **Gold Wash (`goldWash`)** | `#F5EFE2` | Soft editorial icon circles, role badges, selected highlights |
| **Semantic Pairs (>= 5:1)** | Success `#2F6B4F` / `#E7F1EC`, Warn `#8A5A00` / `#FBEFD5`, Danger `#A23B32` / `#F8E4E1`, Info `#2B6B6B` / `#E3F0EF` | Status pills, validation banners, alerts, and soft-danger actions |

Typography, Motion & Ergonomics:
- **Bundled Typography (`assets/fonts/`):** `Fraunces` (`Fraunces_72pt-SemiBold.ttf`, w600) for screen titles, wordmarks, empty-state headlines, and large stat figures; `Manrope` (`Medium`, `SemiBold`, `Bold`) for all UI copy, with tabular figures on times, dates, and counts.
- **Motion (`AppMotion`) & Branded Startup:** Standardized timings (`120ms` press, `180ms` fast, `260ms` base, `360ms` emphasized, `200ms` exit, `40ms` stagger capped at 6 items), full `MediaQuery.disableAnimationsOf` compliance, CSS-only pre-Flutter splash in `web/index.html`, and one-shot `BrandSplashGate` (single `AnimationController`, zero timers, auto-disabled in widget tests).
- **Mobile Hardening:** Verified for `360x800` viewports (1.0x and 1.3x text scale), >= 48px touch targets, Android 3-button and gesture navigation `SafeArea` clearance (floating capsule dock + `showKSheet` keyboard/nav inset padding), and updated Android mipmap launcher icons.

---

## 5. Repository Structure

```text
classcue/
├── .github/workflows/
│   └── build_apk.yml                          # GitHub Actions CI: analyze + release Android APK
├── assets/
│   ├── brand/                                 # kyujusan_lockup.png, kyujusan_emblem.png (+ 2.0x, 3.0x)
│   ├── fonts/                                 # Bundled Fraunces & Manrope TTFs + OFL licenses
│   └── images/                                # kyujusan_logo.png
├── docs/
│   ├── AGENT_ORCHESTRATION_PLAN.md            # Sequential multi-agent execution blueprint
│   ├── FINAL_QA_REPORT.md                     # Pre-viva independent QA & audit resolution ledger
│   ├── PROJECT_DEVELOPMENT_REPORT.md          # Chronological V1-V4 engineering & design report
│   ├── STAGE4_VISUAL_POLISH_V2.md             # KYUJUSAN 93 Tactile Editorial v2 specification
│   ├── TEAM_HANDOFF_AND_VIVA_GUIDE.md         # Dec 1 viva script, demo accounts, clean reset guide
│   └── VIVA_AUDIT_AND_TEST_SCENARIOS.md       # 32-item pre-viva audit & 10 examiner stress scenarios
├── lib/
│   ├── main.dart                              # Startup config, MultiProvider, BrandSplashGate builder
│   ├── core/
│   │   ├── config/env.dart                    # Dart-define Supabase environment bindings
│   │   ├── models/                            # 9 strongly-typed data models (Session, Cohort, Course, Polls, Admin)
│   │   ├── router/app_router.dart             # GoRouter auth/onboarding/role-shell routing
│   │   ├── services/supabase_service.dart     # PostgREST queries, 21 RPC wrappers, Realtime subscriptions
│   │   ├── theme/                             # app_tokens.dart, app_motion.dart, app_theme.dart
│   │   ├── utils/                             # csv_timetable_parser.dart (RFC-4180), date_time_utils.dart (IST)
│   │   └── widgets/                           # 21 shared components (BrandMark, BrandSplashGate, KCard, KButton,
│   │                                          #   KField, KSelectField, KSegmented, KPillGroup, KStatusPill,
│   │                                          #   showKSheet, showKSnack, KSkeleton, LectureCard, etc.)
│   └── features/
│       ├── admin/                             # Action Hub, 3-Step Rollover Wizard, User/Cohort sheets
│       ├── auth/                              # AuthProvider, LoginScreen, OnboardingScreen, ProfileSheet
│       ├── coverage/                          # OpenSlotsTab (full & partial coverage opt-in)
│       ├── notifications/                     # NotificationsProvider, AlertsLogTab (Alerts + Change Log)
│       ├── polls/                             # PollsProvider, PollsTab, CreatePollSheet
│       ├── reschedule/                        # RescheduleSheet (conflict preview + coverage warnings)
│       ├── shell/                             # RoleShellScreen (floating capsule dock + scroll hairline AppBar)
│       └── timetable/                         # TimetableProvider, TimetableTab, LectureDetailSheet, ElectivePickerSheet
├── supabase/
│   ├── migrations/
│   │   ├── 001_initial_schema.sql             # Core tables, constraints, IST helpers, base Realtime
│   │   ├── 002_rls_policies.sql               # Row-Level Security policies & column-level privileges
│   │   ├── 003_conflict_rpc_and_triggers.sql  # Advisory locks, overlap triggers, conflict & reschedule RPCs
│   │   ├── 004_poll_notifications_and_session_generator.sql
│   │   ├── 005_course_aware_coverage.sql      # Course-aware coverage opt-in & withdrawal RPCs
│   │   ├── 006_smart_slot_finder.sql          # Partial coverage, Smart Free-Slot Finder, atomic permanent undo
│   │   ├── 007_admin_rollover_and_signup.sql  # Self sign-up, CSV rollover, faculty reassignment, is_active guards
│   │   └── 008_tba_electives_curriculum.sql   # TBA faculty, split electives, 59-course OB-32 catalog, audit fixes
│   └── seed.sql                               # Re-runnable GBS MSc IDS Sem VII & IX timetable seed
├── test/
│   └── widget_test.dart                       # 15 unit & widget regression tests
├── web/
│   └── index.html                             # Ivory pre-Flutter CSS startup splash
├── env.json.example                           # Environment template (never commit env.json)
└── pubspec.yaml                               # Dependencies, brand/font asset declarations
```

---

## 6. Local Setup & Database Provisioning

### A. Environment Configuration
1. Copy the template file (never commit `env.json` to Git):
   ```powershell
   Copy-Item env.json.example env.json
   ```
2. Populate `env.json` with your Supabase project credentials:
   ```json
   {
     "SUPABASE_URL": "https://YOUR_PROJECT_ID.supabase.co",
     "SUPABASE_ANON_KEY": "YOUR_ANON_PUBLIC_KEY"
   }
   ```

### B. Supabase Migration & Seed Order
Run the migrations sequentially in the Supabase SQL Editor (PostgreSQL 16):
1. `supabase/migrations/001_initial_schema.sql`
2. `supabase/migrations/002_rls_policies.sql`
3. `supabase/migrations/003_conflict_rpc_and_triggers.sql`
4. `supabase/migrations/004_poll_notifications_and_session_generator.sql`
5. Create the 13 seeded Auth users in **Authentication -> Users** (see `docs/TEAM_HANDOFF_AND_VIVA_GUIDE.md`), then run `supabase/seed.sql`.
6. `supabase/migrations/005_course_aware_coverage.sql`
7. `supabase/migrations/006_smart_slot_finder.sql`
8. `supabase/migrations/007_admin_rollover_and_signup.sql`
9. `supabase/migrations/008_tba_electives_curriculum.sql` (idempotent; safe to re-run at any time to restore the 59-course OB-32 catalog and `is_elective` flags).

> Note: If re-running `supabase/seed.sql` on a database that already has `007` and `008` applied, follow the clean reset procedure in `docs/TEAM_HANDOFF_AND_VIVA_GUIDE.md` so `cohorts.code NOT NULL` and `008` elective metadata stay intact.

---

## 7. Verification, Local Run & Release Build Commands

```powershell
# Install packages
flutter pub get

# Format, static analysis (0 issues), and unit/widget tests (15/15)
dart format .
flutter analyze
flutter test

# Run locally in Chrome (480px mobile shell preview on desktop viewports)
flutter run -d chrome --dart-define-from-file=env.json

# Verify Web release build
flutter build web --dart-define=SUPABASE_URL=https://example.supabase.co --dart-define=SUPABASE_ANON_KEY=dummy

# Build signed/local Android release APK
flutter build apk --release --dart-define-from-file=env.json
```

---

## 8. GitHub Actions Android APK CI Workflow

`.github/workflows/build_apk.yml` runs automatically on pushes to `main` or `dev` (and via manual `workflow_dispatch`):
1. Sets up Temurin Java 17 and Flutter (`stable`).
2. Runs `flutter pub get` and `flutter analyze`.
3. Builds `build/app/outputs/flutter-apk/app-release.apk` using GitHub repository secrets `SUPABASE_URL` and `SUPABASE_ANON_KEY`.
4. Uploads the `classcue-android-apk` artifact with a 14-day retention window.

---

## 9. Team KYUJUSAN 93 Attribution

- **Rudresh Achari (Roll No. 2330):** Full-stack architecture, PostgreSQL 16 schema and SQL migrations (`001`-`008`), Flutter application implementation, 32-item pre-viva audit, KYUJUSAN 93 Design System (v1 & v2), and GitHub Actions Android APK CI pipeline.
- **Mohal Gawas (Roll No. 2315):** Targeted UX and feature review suggestions on the intermediate V3 build (specifically requesting clearer visibility of the "Timetable updated" timestamp, student self sign-up usability, UI simplification, and surfacing poll/interface friction points for that version).
- **Atmaram Mahale (Roll No. 2322):** Student survey and interview transcript review, and Class Representative (CR) persona reframing.
- **Ayushi Kamrani (Roll No. 2326):** Conducting Student Interviews 1 and 2, and assembling the Engineering Notebook PDF.
