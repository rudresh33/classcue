# ClassCue: Team Handoff & December 1st Viva Guide

**Course:** IMC-704: Design Thinking for Data-Driven App Development  
**Team:** KYUJUSAN 93 (Goa Business School, Goa University)  
**Target Event:** December 1st Live Viva Examination  
**Release Tag:** `ckpt-4-brand-ui-v2` (`be5b248`)  

---

## 1. Seeded Demo Accounts & Role Test Matrix

> Security Reminder: Passwords are NEVER stored in Git or documentation. Use the collapsible **Quick Demo Accounts** picker on the Login screen to pre-fill an email, then enter the team's privately shared demo password.

| Role | Display Name | Cohort / Scope | Email | Primary Viva Scenarios to Demonstrate |
| --- | --- | --- | --- | --- |
| **Admin** | GBS Programme Admin | Full Campus Scope | `admin@classcue.app` | Action Hub (4 cards), 3-Step Rollover Wizard (Visual Builder + `+ New course` + `Faculty TBA` + `Provisional` + Dry Run + Confirm Publish), Assign TBA Faculty, Users & Roles (`Accounts`/`Cohorts` promotion), System Health (`admin_overview_counts`, `Expire Stale Polls`). |
| **CR** | Meera Desai | MSc IDS Sem VII (`IDS-SEM7`, `ALL`) | `cr.sem7@classcue.app` | Sees both `B1` and `B2` labs plus all electives; creates replacement-slot polls using Smart Free Slots (`CreatePollSheet`); closes polls via `Cancelled (Fallback)`; cannot confirm poll winners or directly cancel lectures. |
| **Student (`B1`)** | Aarav Naik | MSc IDS Sem VII (`IDS-SEM7`, `B1`) | `student.b1@classcue.app` | Today's Commute Snapshot, `LIVE NOW` / `NEXT` IST cues, Weekly day-pill slide, sees `B1` labs only (never `B2`), "My Electives" picker (`ProfileSheet` -> `ElectivePickerSheet`) with clash prevention, anonymous poll voting. |
| **Student (`B2`)** | Priya Naik | MSc IDS Sem VII (`IDS-SEM7`, `B2`) | `student.b2@classcue.app` | Proves strict lab isolation vs Aarav (`B1`): sees `IMC-703` on Mon afternoon and `IMC-701` on Tue afternoon (opposite of `B1`), cannot vote on a `B1`-only poll. |
| **Student (Sem IX)** | Nisha Kamat | MSc IDS Sem IX (`IDS-SEM9`, `B1`) | `student.sem9@classcue.app` | Proves shared-course coverage isolation: when shared elective `IMC-716` is covered by a Sem VII-only course (`IMC-701`), Sem VII sees `Covered` while Sem IX sees `Cancelled for your cohort · Slot taken by another cohort`. |
| **Faculty (Visiting)** | Mr. Venkatesh Prabhu (`VP`) | `IMC-704` Design Thinking | `venkatesh@classcue.app` | Primary faculty demo: 48h Non-Routine Reminder, cancel/reschedule with live conflict preview, Pre-Publish Confirmation Dialog, 7-second atomic `UNDO`, opening a slot for faculty coverage, confirming poll winner. |
| **Faculty (Permanent)** | Mr. Tanmay Parab (`TN`) | `IMC-701` AI Search | `tanmay@classcue.app` | Coverage opt-in demo: opens **Open Slots**, claims full or 1h partial coverage on a cancelled Sem VII slot using `IMC-701`, then tests `Give Slot Back` (`withdraw_coverage`) restoring original cancellation reason. |
| **Faculty (Permanent)** | Mr. Dnyandev Khadapkar (`DK`) | `IMC-703` Deep Learning | `dnyandev@classcue.app` | Lab reschedule (`B1`/`B2` batch checks) and Smart Free Slots showing freed 1h remainder after partial coverage. |
| **Faculty (Permanent)** | Dr. Teja Khandolkar (`TK`) | `IMC-702` Research Methodology | `teja@classcue.app` | Conflict-check demonstration (attempting to move onto an occupied room or cohort slot). |
| **Faculty (Contributory)** | Dr. Madhusudhan Lanjewar (`ML`) | `IMC-716` IoT (Shared Sem VII & IX) | `madhusudhan@classcue.app` | Shared cross-cohort elective cancellation/coverage demo (`Shared · Sem VII & IX` badge). |
| **Faculty (Visiting)** | Mr. Saurabh Borkar (`SB`) | `IMC-717` Numerical Methods | `saurabh@classcue.app` | Sem IX schedule and future-dated faculty handover target (`reassign_course_faculty`). |
| **Faculty (Visiting)** | Mr. Shaunak Perni (`SP`) | `IMC-911` Sequential Decision Making | `shaunak@classcue.app` | Sem IX elective / parallel-elective demo. |
| **Faculty (Visiting)** | Mr. Amogh Parwatkar (`AP`) | `IMC-611` Cloud Computing | `amogh@classcue.app` | Sem IX schedule and coverage opt-in demo. |

---

## 2. Five-Minute Structured Live Viva Demonstration Script

Keep two devices (or one Android phone + one Chrome desktop browser in 480px mobile frame) signed in so realtime updates are visible side-by-side without constant sign-out delays.

### Minute 0:00 - 1:00: Student Commuter Clarity & Split Electives (`student.b1@classcue.app`)
1. Launch app cleanly to show the **KYUJUSAN 93 branded startup splash** (emblem + Fraunces `ClassCue` wordmark) transitioning smoothly without blocking interaction.
2. On **Timetable**, highlight **Today's Commute Snapshot** (active vs cancelled counts), build-time IST cues (`LIVE NOW` / `NEXT · IN X MIN` with 3px gold bar), and clean cards without redundant "Scheduled" noise.
3. Tap **Weekly** (`KSegmented`) and tap across **Mon-Sat** day pills to show the directional slide transition and `B1`-only lab filtering.
4. Tap the **AppBar Role Badge** (`Student · Sem VII · B1`) -> `ProfileSheet` -> tap **My Electives** -> toggle electives in `ElectivePickerSheet` to show weekly slot previews and server-side clash protection.

### Minute 1:00 - 2:15: Faculty Error Prevention, Coverage & Atomic Undo (`venkatesh@classcue.app` + `tanmay@classcue.app`)
1. Sign in as **Mr. Venkatesh Prabhu (`VP`)** (or use Device 2). Point out the **48-hour Non-Routine Reminder** if any rescheduled/covered session is upcoming.
2. Tap an upcoming **IMC-704** card -> `LectureDetailSheet` -> tap **Update / Reschedule**.
3. Select **Cancel** -> toggle **Open for faculty coverage = ON** -> enter a short reason -> tap **Review & Confirm Update** -> show the **Pre-Publish Confirmation Dialog** (prevents accidental 1-tap cancellations).
4. Publish -> immediately point out the **7-second `UNDO` snackbar** (`undo_last_lecture_change()`). Optionally tap `UNDO` once to prove atomic rollback, then re-cancel with coverage open.
5. Switch to **Mr. Tanmay Parab (`TN`)** -> tap **Open Slots** in the floating capsule dock -> tap **Offer to Cover** -> select `IMC-701` and choose **First 1h (Partial Coverage)** -> confirm. Show both devices updating via Supabase Realtime (`Partial Cover · 1h of 2h` teal pill + struck original timing).

### Minute 2:15 - 3:15: CR Anonymous Replacement-Slot Polling (`cr.sem7@classcue.app`)
1. Sign in as **Meera Desai (`cr.sem7@classcue.app`)** -> tap **Polls** -> tap the floating **`+ New Poll`** pill FAB (cleared 16px above the dock).
2. Choose an eligible lecture -> inspect **Smart Free Slots** (`get_available_slots()`) -> tap **`+ Add`** on two conflict-free suggestions (watch `+ Add` morph to a gold check) -> pick duration (`KPillGroup`) -> tap **Publish Reschedule Poll**.
3. Note two security highlights while on **Polls**:
   - Students vote anonymously (`poll_votes` RLS hides individual student choices; everyone sees aggregate counts via `get_poll_results()`).
   - Only the **primary faculty** (or Admin) can confirm a winning slot (Audit C1 explicitly blocks CRs and covering faculty from confirming polls).

### Minute 3:15 - 4:30: Programme Admin Action Hub & OB-32/NEP Rollover (`admin@classcue.app`)
1. Sign in as **GBS Programme Admin (`admin@classcue.app`)** -> tap **Admin** in the floating dock -> show the clean **4-card Action Hub** (`Publish or update timetable`, `Assign faculty`, `Users & roles`, `System health`).
2. Tap **Publish or update timetable**:
   - **Step 1 (Scope):** Select cohort pill, date, and `Official | Provisional`. Point out the collapsed **Advanced options** panel with its live one-line safety summary (`Replaces current slots · Prune off · 21 days`).
   - **Step 2 (Schedule):** Open the grouped **Course** `KSelectField` showing `Suggested for <cohort>`, `All 59 OB-32 courses`, and **`+ New course`** as row 1 (NEP inline creation). Show **Faculty: TBA - Unassigned** and `Session type: Mentoring`.
   - **Step 3 (Publish):** Tap **Validate (dry run)** to show server-side validation (`tba_slots`, `pruned_course_cohorts`, warnings/errors) without mutating live data, and show how **Publish timetable** requires an explicit destructive confirmation sheet before committing.
3. Press back (`PopScope` returns cleanly to the hub) -> open **Assign faculty** (show assigning a professor to TBA slots via `oldFacultyId: null`) -> open **System health** (show natural-height `2x2` stat cards powered by `admin_overview_counts()`).

### Minute 4:30 - 5:00: Security & Engineering Closer
- Summarize the architecture: **15 RLS-protected tables**, **28 `SECURITY DEFINER` RPCs**, unified `pg_advisory_xact_lock(704000, 1)` double-booking lock, **15/15 passing tests**, `0` analyzer issues, and automated GitHub Actions release Android APK builds.

---

## 3. Anticipated Viva Examiner Questions & Crisp Defenses

### Q1: Why did you build a custom Flutter + Supabase PostgreSQL 16 app instead of using FlutterFlow or a simple HTML/Firebase prototype?
**Defense:** Low-code builders and client-side rule engines cannot guarantee atomic scheduling invariants when two faculty members tap "Confirm Coverage" or "Reschedule" in the same millisecond, nor can they cleanly enforce multi-layered academic isolation (cohort + `B1`/`B2` lab batch + enrolled electives + anonymous poll privacy) without leaking data to the client. Moving to PostgreSQL 16 gave us transactional `pg_advisory_xact_lock(704000, 1)` serialization, database-enforced overlap triggers, column-level write revocation, and 28 `SECURITY DEFINER` RPCs where even a hostile PostgREST client cannot spoof roles or double-book a classroom.

### Q2: Why does the Admin interface have more controls than the Student interface?
**Defense:** Each role's UI complexity matches its real cognitive load and frequency of use. Students check their schedule multiple times a day on a phone while commuting, so their view is intentionally calm (Commute Snapshot, Today/Weekly cards, single-tap details). Programme Admins perform high-stakes semester rollovers once or twice a term. To keep Admin screens clean on `360x800` mobile devices without losing institutional power, Stage 4 v2 applied **progressive disclosure**: a 4-card Action Hub and a 3-step Rollover Wizard that reduced ~14 simultaneous inputs down to 5 visible controls per step, while always displaying a live one-line summary of collapsed destructive flags and requiring a confirmation sheet before publishing.

### Q3: How does ClassCue handle Goa University's transition from OB-32 to NEP 2020 batches without schema rewrites?
**Defense:** Migration `008_tba_electives_curriculum.sql` is ordinance-agnostic. It pre-seeds all 59 OB-32 M.Sc. IDS courses (`43` core + `16` electives, tagged `curriculum_tag = 'OB-32'`) for immediate Sem I-X readiness, imposes **zero hardcoded elective count caps**, supports `curriculum_tag` per cohort/course, accepts `'mentoring'` slots, lets admins define brand-new NEP courses inline (`+ New course` in the Rollover Visual Builder), supports `Faculty TBA` for uncontracted visiting instructors, and supports `Provisional` timetables with version labels.

### Q4: How do you allow parallel NEP/OB-32 electives in the same time slot without accidentally double-booking a student?
**Defense:** We implemented a **Smart Parallel-Elective Overlap Rule** backed by a **3-way clash engine**:
1. Core vs Core, Core vs Elective, and same-Elective overlaps in the same cohort/batch remain strictly blocked.
2. Two *different* `is_elective = TRUE` courses in the same cohort may be scheduled in parallel in different rooms with different faculty, UNLESS an active student (`role = 'student'`) in an overlapping cohort matching both batches is enrolled in **both** courses in `student_electives`.
3. When a student updates their picks via `set_student_electives()`, PostgreSQL checks (a) future-clamped `base_timetable` vs `base_timetable`, (b) upcoming active `lecture_sessions` vs `lecture_sessions`, and (c) upcoming `lecture_sessions` vs unmaterialized `base_timetable` slots, rejecting clashes with an exact error naming both courses and the clashing time. If a student has picked 0 electives so far, they see all cohort electives so their schedule is never silently blank.

### Q5: How do you prove `360x800` mobile responsiveness, Android navigation safety, and WCAG accessibility?
**Defense:** Every screen and all 6 modal sheets (`ProfileSheet`, `ElectivePickerSheet`, `LectureDetailSheet`, `CreatePollSheet`, `RescheduleSheet`, `AdminEditUserSheet`) were audited at `360x800` at both `1.0x` and `1.3x` font scale:
- **Contrast (WCAG AA):** Champagne Gold (`#C5A46D`) has `2.4:1` contrast on white, so it is restricted exclusively to shapes (bars, dots, dividers, icons on charcoal). All gold text and focus rings use Deep Gold (`#7D5E22`, ~`6.0:1` on white), muted text uses `#6E6A63` (`>= 4.5:1`), and all 4 semantic status wash pairs exceed `5.0:1`.
- **Android 3-Button & Gesture Navigation:** The floating capsule dock clears `max(10, safeBottom)` and overrides body `MediaQuery` bottom padding (`64 + 10 + safeBottom + 16`) with a gradient scrim; every `showKSheet` pads `max(viewPadding.bottom, viewInsets.bottom) + 16` so primary CTAs never collide with the nav bar or soft keyboard.
- **Reduced Motion & Ergonomics:** All hit targets are `>= 48px`, `AppMotion` honours `MediaQuery.disableAnimationsOf`, and Section 12 static QA verified `0` indigo/purple leaks, `0` legacy `SegmentedButton`/`DropdownButtonFormField` controls, and `0` raw timers in widgets.

### Q6: What prevents a malicious student from signing up as `admin` or continuing to write after deactivation?
**Defense:** During self sign-up, the `handle_new_auth_user()` database trigger ignores any client-supplied `role` metadata and unconditionally sets `profiles.role = 'student'`. If an Admin deactivates an account (`is_active = false`), PostgreSQL immediately blocks all RPCs and `profiles`/`notifications` writes via `is_active IS TRUE` guards, while `AuthProvider`'s Realtime `profiles` subscription and app-resume check detect `isActive == false` and sign the user out cleanly.

---

## 4. 15-Minute Pre-Viva Supabase Clean Reset Checklist

Perform this procedure **15 minutes before the viva** on your demo Supabase project so you start with zero leftover test polls, notifications, cancellations, or experimental rollover slots.

### Step 1 (T-15 min): Choose Your Reset Mode

#### Option A (Recommended, Fastest, Zero Cohort-Code Risk): Reset Operational Tables Only
Keeps the 13 Auth users, `profiles`, `cohorts` (`IDS-SEM7`, `IDS-SEM9`), `rooms`, and 59 OB-32 `courses` intact while cleanly resetting all sessions, polls, coverage, elective selections, and notifications:

```sql
BEGIN;
SET LOCAL classcue.suppress_bt_notif = 'true';

TRUNCATE TABLE
  public.poll_votes,
  public.poll_options,
  public.reschedule_polls,
  public.notifications,
  public.change_history,
  public.base_timetable_history,
  public.student_electives,
  public.lecture_sessions,
  public.base_timetable,
  public.course_faculty,
  public.course_cohorts
RESTART IDENTITY CASCADE;

-- Ensure both demo cohorts are active, official, and clean
UPDATE public.cohorts
SET is_active = TRUE,
    timetable_status = 'official',
    timetable_version_label = 'Term I v8',
    curriculum_tag = 'OB-32'
WHERE code IN ('IDS-SEM7', 'IDS-SEM9');

COMMIT;
```

Then run **`supabase/seed.sql`** in the SQL Editor (since `cohorts` already exist, `ON CONFLICT (name) DO NOTHING` succeeds cleanly and repopulates `course_cohorts`, `course_faculty`, the 25 weekly `base_timetable` slots, and 3 weeks of fresh `lecture_sessions`).

#### Option B (Full Wipe Including `cohorts` Table): Apply the `cohorts.code` Default Trigger First
Because `supabase/seed.sql` was authored in migration `004` (before migration `007` added `cohorts.code TEXT NOT NULL`), re-running `seed.sql` into an **empty** `public.cohorts` table will fail on `null value in column "code"` unless you attach a lightweight default-code trigger first:

```sql
-- Run ONLY if public.cohorts was truncated and you are re-running supabase/seed.sql after 007/008
CREATE OR REPLACE FUNCTION public._seed_default_cohort_code()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
  IF NEW.code IS NULL OR BTRIM(NEW.code) = '' THEN
    NEW.code := CASE
      WHEN NEW.name ILIKE '%Sem VII%' THEN 'IDS-SEM7'
      WHEN NEW.name ILIKE '%Sem IX%'  THEN 'IDS-SEM9'
      ELSE TRIM(BOTH '-' FROM regexp_replace(UPPER(NEW.name), '[^A-Z0-9]+', '-', 'g'))
    END;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_seed_default_cohort_code ON public.cohorts;
CREATE TRIGGER trg_seed_default_cohort_code
  BEFORE INSERT ON public.cohorts
  FOR EACH ROW
  EXECUTE FUNCTION public._seed_default_cohort_code();
```

Run `supabase/seed.sql`, then drop the temporary helper trigger if desired (`DROP TRIGGER IF EXISTS trg_seed_default_cohort_code ON public.cohorts;`).

### Step 2 (T-10 min): Re-Run `008_tba_electives_curriculum.sql` (Idempotent Catalog Sync)
Because `seed.sql` inserts `IMC-717`, `IMC-911`, and `IMC-611` with `is_elective = false` (`ON CONFLICT (code) DO NOTHING`), re-run **`supabase/migrations/008_tba_electives_curriculum.sql`** once after `seed.sql` (it is 100% idempotent) so all 59 OB-32 courses have exact `is_elective`, `default_semester`, `has_lab`, and `curriculum_tag = 'OB-32'` metadata.

### Step 3 (T-7 min): Run 4 Quick Verification Queries in Supabase SQL Editor
```sql
-- 1. Expect IDS-SEM7 and IDS-SEM9 active & official
SELECT code, name, is_active, timetable_status, curriculum_tag
FROM public.cohorts
ORDER BY semester;

-- 2. Expect false -> 43 core, true -> 16 electives (59 OB-32 courses total)
SELECT is_elective, COUNT(*)
FROM public.courses
WHERE curriculum_tag = 'OB-32'
GROUP BY is_elective
ORDER BY is_elective;

-- 3. Expect 25 active base slots and upcoming generated sessions (> 0)
SELECT
  (SELECT COUNT(*) FROM public.base_timetable WHERE effective_to IS NULL OR effective_to >= public.today_ist()) AS active_base_slots,
  (SELECT COUNT(*) FROM public.lecture_sessions WHERE session_date >= public.today_ist()) AS upcoming_sessions,
  (SELECT COUNT(*) FROM public.reschedule_polls WHERE status = 'open') AS open_polls;

-- 4. Expect 11 Realtime tables
SELECT tablename
FROM pg_publication_tables
WHERE pubname = 'supabase_realtime' AND schemaname = 'public'
ORDER BY tablename;
```

### Step 4 (T-5 min): Device & Network Readiness Check
1. Verify all 13 demo accounts have `is_active = TRUE` (`SELECT email, role, is_active FROM public.profiles ORDER BY role, email;`).
2. Open the release Android APK (and Chrome desktop fallback if presenting on a projector) and sign in once as `student.b1@classcue.app` to confirm Timetable loads cleanly, Realtime connects, and battery/hotspot are ready.
3. Keep `admin@classcue.app` credentials handy on a second browser profile or device for instant switching during the 5-minute demo.
