# ClassCue Master Sequential Multi-Agent Execution Plan

You are the Main Orchestrator (`default` agent) for ClassCue (Goa Business School, Goa University) on branch `feat/coverage-and-smart-slots`.
Execute ONLY the phase requested by the user using our workspace subagents (`db-architect`, `flutter-builder`, `ui-artisan`, `qa-verifier`) strictly **one writer at a time** (never run `flutter-builder` and `ui-artisan` concurrently).

## NON-NEGOTIABLE GUARDRAILS
1. NEVER read, print, edit, or stage `env.json`.
2. NEVER run `git push`, `git checkout`, `git switch`, `git merge`, `git rebase`, `git reset`, `git clean`, `git add .`, or `git add -A`.
3. Subagents NEVER run Git mutating commands or execute SQL against hosted Supabase.
4. Keep Flutter 3.50+ / Dart 3.14+ conventions (`import 'package:material_ui/material_ui.dart';`, `Supabase.initialize(url: ..., publishableKey: ...)`, Web + Android compatible packages only).
5. Always read `docs/VIVA_AUDIT_AND_TEST_SCENARIOS.md` first and address its High and Medium findings in the appropriate stage.

---

## PHASE A: Baseline Capture + Stage 1 (`008_tba_electives_curriculum.sql`)

### Stage 0.5 — Baseline Capture (`qa-verifier`)
1. Run `flutter analyze`, `flutter test`, and `flutter build web --dart-define=SUPABASE_URL=https://example.supabase.co --dart-define=SUPABASE_ANON_KEY=dummy`.
2. Summarize the baseline results and list the High/Medium items from `docs/VIVA_AUDIT_AND_TEST_SCENARIOS.md` grouped into SQL, Flutter Feature, and UI/Responsive buckets.

### Stage 1 — Database Migration `008_tba_electives_curriculum.sql` (`db-architect` -> `qa-verifier`)
Delegate to `db-architect` to author a complete, idempotent, re-runnable `supabase/migrations/008_tba_electives_curriculum.sql` on top of `001`–`007` covering:
1. **Unassigned ("TBA") Faculty & Provisional Semesters:**
   - Alter `public.base_timetable` and `public.lecture_sessions` to allow `faculty_id UUID NULL`.
   - Update `enforce_faculty_role()`, `enforce_base_timetable_no_overlap()`, `enforce_lecture_session_no_overlap()`, `check_slot_conflicts()`, `get_available_slots()`, `update_lecture_session()`, `handle_lecture_session_update()`, and `opt_in_coverage()` so `faculty_id IS NULL` ("TBA") works safely without null-comparison bugs:
     - Room and cohort overlap checks remain enforced; faculty overlap checks skip when target or existing effective faculty is NULL.
     - Only active `admin` can modify/cancel a TBA session; `opt_in_coverage()` rejects TBA slots cleanly with a helpful message unless assigned.
   - Update `reassign_course_faculty()` to accept `p_old_faculty_id UUID DEFAULT NULL`: when `NULL`, assigns `p_new_faculty_id` to all active TBA (`faculty_id IS NULL`) `base_timetable` slots and future `lecture_sessions` for that course from `p_effective_from` onward, updates `course_faculty`, and notifies the cohort.
   - Update `import_semester_timetable()` so blank or `'TBA'` `faculty_code` inserts `faculty_id = NULL`, supports row-level optional `is_elective`, and accepts optional `p_timetable_status TEXT DEFAULT NULL` and `p_timetable_version_label TEXT DEFAULT NULL` to update affected cohorts cleanly.
   - Add `timetable_status TEXT NOT NULL DEFAULT 'official' CHECK (timetable_status IN ('official', 'provisional'))`, `timetable_version_label TEXT`, and `curriculum_tag TEXT DEFAULT 'OB-32'` to `public.cohorts`, and expose them in `admin_manage_cohort()`.
2. **Split Electives (Student Self-Selection + Parallel Elective Overlap Rule):**
   - Create `public.student_electives (student_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE, course_id UUID REFERENCES public.courses(id) ON DELETE CASCADE, enrolled_at TIMESTAMPTZ NOT NULL DEFAULT NOW(), PRIMARY KEY (student_id, course_id))` with RLS enabled.
   - Revoke direct client writes on `student_electives` and provide `SECURITY DEFINER` RPCs (with `is_active IS TRUE` checks):
     - `get_my_elective_options()` (Student): returns active `is_elective = TRUE` courses linked to the student's cohort, with `is_enrolled` and weekly slot summary.
     - `set_student_electives(p_course_ids UUID[])` (Student) and `admin_set_student_electives(p_student_id UUID, p_course_ids UUID[])` (Admin): validates every course is an active elective linked to that student's cohort and rejects overlapping electives in active `base_timetable` or upcoming `lecture_sessions` with a clear clash message.
   - **Smart Parallel-Elective Overlap Rule** across `enforce_base_timetable_no_overlap()`, `enforce_lecture_session_no_overlap()`, `check_slot_conflicts()`, and `get_available_slots()`:
     - Core vs Core and Core vs Elective in the same cohort: strictly blocked.
     - Two different `is_elective = TRUE` courses in the same cohort: ALLOWED in parallel in different rooms with different faculty, UNLESS at least one active student is enrolled in BOTH courses in `student_electives`.
   - **Filtered Student View & Notifications:**
     - Update `read_sessions_scoped` RLS policy on `lecture_sessions` and `handle_lecture_session_update()` notification queries: core courses (`is_elective = FALSE`) always show to cohort students (matching batch); elective courses (`is_elective = TRUE`) filter to enrolled electives once the student has chosen at least one elective for their cohort, and show all cohort electives when the student has 0 selections so their schedule is never silently empty.
     - CRs, Faculty, and Admins always see all electives.
3. **Ordinance-Agnostic Catalog (OB-32 Pre-Seeded + NEP Ready):**
   - Add `default_semester INT`, `has_lab BOOLEAN NOT NULL DEFAULT FALSE`, and `curriculum_tag TEXT` to `public.courses`.
   - Idempotently seed (`ON CONFLICT (code) DO UPDATE`) the Goa University M.Sc. Integrated (Data Science) OB-32 catalog (`curriculum_tag = 'OB-32'`) covering Sem I–X core courses (`IMC-101`..`IMC-106`, `IMC-201`..`IMC-206`, `IMC-301`..`IMC-306`, `IMC-401`..`IMC-406`, `IMC-501`..`IMC-506`, `IMC-601`, `IMC-602`, `IMC-651`, `IMC-652`, `IMC-701`..`IMC-704`, `IMC-801`..`IMC-803`, `IMC-1051`, `IMC-1052`) and all 16 electives (`is_elective = TRUE`: `IMC-610`, `IMC-611`, `IMC-710`..`IMC-717`, `IMC-910`..`IMC-915`). Do NOT hardcode fixed elective count limits so NEP cohorts work freely.
4. **High-Priority SQL Audit Fixes:** Fold in any High-priority SQL defects identified in `docs/VIVA_AUDIT_AND_TEST_SCENARIOS.md` without modifying `001`–`007`.
5. **Independent Gate (`qa-verifier`):** Statically audit `008_tba_electives_curriculum.sql` for grants, `is_active` guards, TBA null handling, elective overlap logic, and `001`–`007` compatibility. If NO-GO, send back to `db-architect` until GO.
6. **STOP AFTER PHASE A** and report the full `008` handoff summary so the human can verify `008` in PostgreSQL 16 / Supabase `test` before Phase B begins.

---

## PHASE B: Stage 2 (Flutter Features) + Stage 3 (KYUJUSAN 93 Editorial UI)
Run ONLY after the user confirms `008` passed database verification.

### Stage 2 — Flutter Features & Audit Fixes (`flutter-builder` -> `qa-verifier`)
1. Update models (`LectureSession.facultyId` and `BaseTimetableEntry.facultyId` nullable + `isFacultyTba`, `Cohort` status/version/curriculum fields, `Course` catalog fields, `ElectiveOption` model) and `SupabaseService` queries/RPCs to match `008` verbatim.
2. Build Guided 3-Step Admin Rollover (`AdminToolsTab`):
   - Step 1: Pick cohort(s), Effective From/To, Official vs Provisional status + optional version label.
   - Step 2: Visual Builder (default — auto-suggests matching catalog courses + inline "+ New Course" for NEP + Faculty dropdown including "TBA - Unassigned") OR "Paste CSV (Advanced)" tab with a copyable valid-codes reference strip.
   - Step 3: Validate (Dry Run) -> Publish Timetable.
   - In Admin -> Faculty, allow assigning a professor to TBA courses (`oldFacultyId: null`).
3. Add Student Electives & Provisional/TBA UI:
   - Slim Provisional Timetable banner when cohort `timetableStatus == 'provisional'`.
   - Prompt for Students with unpicked cohort electives + "My Electives" sheet in Profile calling `set_student_electives` with clear clash feedback.
   - Render `facultyId == null` as `Faculty TBA`, restricting TBA edits to Admins.
4. Fix all High/Medium Flutter functional defects from `docs/VIVA_AUDIT_AND_TEST_SCENARIOS.md`.
5. **Independent Gate (`qa-verifier`):** Independently run `dart format .`, `flutter analyze`, `flutter test`, and `flutter build web`, compare against Stage 0.5 baseline, and verify GO before Stage 3 begins.

### Stage 3 — KYUJUSAN 93 Editorial UI Overhaul & Safe Areas (`ui-artisan` -> `qa-verifier`)
1. Remove all indigo and purple styling across the app and apply the KYUJUSAN 93 warm editorial palette:
   - Warm Ivory `#FAF9F6` canvas, Pure White `#FFFFFF` surfaces with delicate `#E8E5DF` borders, Soft Charcoal `#242321` text & primary buttons, Warm Stone `#6E6A63` secondary text, restrained Champagne Gold `#C5A46D` accents (soft tint `#F6F1E7`), plus accessible semantic status colors.
   - Principle: let the logo carry the gold; let the application carry the warmth.
2. Register `assets/images/` in `pubspec.yaml`, integrate `assets/images/kyujusan_logo.png` cleanly in Auth/AppBar/Profile touchpoints, and update Android launcher icons only if a local image tool is available (otherwise note it cleanly in `docs/FINAL_QA_REPORT.md`).
3. Audit every screen and modal bottom sheet for 360px phone layout, Android 3-button navigation, Android gesture navigation, `SafeArea`, `SystemUiOverlayStyle`, and dynamic keyboard insets (`viewInsets` + `viewPadding`) without changing any scheduling rules, RPC calls, confirmation dialogs, or role permissions.
4. **Independent Final Gate (`qa-verifier`):**
   - Inspect `git diff` to confirm Stage 3 did NOT alter `lib/core/services/**`, `lib/core/models/**`, or `supabase/**`.
   - Run `dart format .`, `flutter analyze` (0 issues), `flutter test` (all pass), and `flutter build web --dart-define=SUPABASE_URL=https://example.supabase.co --dart-define=SUPABASE_ANON_KEY=dummy`.
   - Write `docs/FINAL_QA_REPORT.md` summarizing baseline vs. final results, all resolved audit findings, changed files, and manual release steps left for the human.