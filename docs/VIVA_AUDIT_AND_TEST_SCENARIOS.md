# ClassCue — Viva Examiner QA Audit & Stress-Test Playbook

**Audit Scope:** `supabase/migrations/001`–`007`, `supabase/seed.sql`, `lib/`, and `android/app/`  
**Target Milestone:** Pre-Viva Freeze (Dec 1)  
**Methodology:** Static code audit of RLS/RPC invariants, Flutter state/Realtime lifecycle, OB-32 & NEP programme readiness, and 360px Android mobile layout geometry.

---

## 1. Confirmed Bugs & Flaws (High / Medium / Low)

### A. Auth, Self Sign-Up, Deactivated Users & Profile-Load Race Conditions

| Sev | Issue & Impact | Exact Location |
|---|---|---|
| **HIGH** | **Unhandled async error & concurrent profile-load race on startup/auth events:** `_onAuthChange` (`lib/features/auth/auth_provider.dart:59-64`) calls `_loadAuthenticatedState().then((_) => notifyListeners())` with **no `.catchError()`**. If a deactivated user triggers `tokenRefreshed` or an email-confirm `signedIn` deep-link, `_loadAuthenticatedState()` throws (`line 80`) as an unhandled exception, leaving `_error` unset. Additionally, `_bootstrap()` (`lines 40-51`) does not set `_isBusy = true`, while `onAuthStateChange` is subscribed before `_bootstrap()` (`line 16`), allowing two concurrent `_loadAuthenticatedState()` runs on cold start. | `lib/features/auth/auth_provider.dart:16, 40-65, 76-83` |
| **HIGH** | **Mid-session deactivation does not sign users out & leaves `profiles`/`notifications` writable:** `007` correctly blocks deactivated users from `current_user_role()` and the 10 key RPCs (`007:63-74, 1512-1546`). However, `read_own_profile_or_admin` and `update_own_safe_profile` (`002:213-220`) check only `id = auth.uid()` without `is_active`, and `AuthProvider` never subscribes to `profiles` or re-validates `is_active`. A user deactivated while logged in stays stuck inside `RoleShellScreen` with empty timetables and confusing RLS errors while still able to edit their own `full_name` and `notifications`. | `supabase/migrations/002_rls_policies.sql:213-220, 520-532`; `lib/features/auth/auth_provider.dart:68-97` |
| **MEDIUM** | **Live role/cohort/batch changes ignored until re-login:** `TimetableProvider.bindProfile` (`timetable_provider.dart:130`), `PollsProvider.bindProfile` (`polls_provider.dart:62`), and `NotificationsProvider.bindProfile` (`notifications_provider.dart:34`) only compare `id` and `role` (ignoring `cohortId`, `labBatch`, `isActive`), and `AuthProvider` never refreshes `profiles` after sign-in. Promoting a student to CR or moving their batch/cohort takes no effect until manual sign-out. | `lib/features/timetable/timetable_provider.dart:130`; `lib/features/polls/polls_provider.dart:62`; `lib/features/notifications/notifications_provider.dart:34` |
| **MEDIUM** | **Self sign-up cohort fetch failure leaves Create Account submit clickable with null cohort & loose email check:** In `LoginScreen`, `_emailCtrl` validation (`line 340`) accepts spaces/malformed domains (`!v.contains('@') || !v.contains('.')`), and the `Create Student Account` button (`line 525`) only disables on `_loadingCohorts`, not `_selectedCohortId == null` (falls back to snackbar on tap). | `lib/features/auth/login_screen.dart:94-99, 340, 525` |

---

### B. Realtime Sync, IST Timezone Boundaries & "Timetable Updated" Bar

| Sev | Issue & Impact | Exact Location |
|---|---|---|
| **HIGH** | **Realtime publication omits `poll_votes`, `courses`, `cohorts`, `course_cohorts`, `course_faculty`, `profiles`:** Only 4 tables (`base_timetable`, `lecture_sessions`, `notifications`, `reschedule_polls`) are added to `supabase_realtime` (`001:264`). Consequently: (1) live poll vote counts never update in `PollsTab` across devices until manual pull-to-refresh (`polls_provider.dart:142-154`); (2) after an Admin CSV rollover or faculty reassignment, other signed-in clients receive new `lecture_sessions` referencing unseen `course_id`s not in `SupabaseService._courses` cache (`supabase_service.dart:248-320`), rendering fallback `"Course"` / `"Scheduled Lecture"` labels until full app restart/re-login. | `supabase/migrations/001_initial_schema.sql:264`; `lib/features/polls/polls_provider.dart:142-154`; `lib/features/timetable/timetable_provider.dart:262-279`; `lib/core/services/supabase_service.dart:248-320` |
| **MEDIUM** | **"Timetable updated" bar shows misleading / jumping timestamps:** `latestSessionUpdatedAt` (`timetable_provider.dart:62-75`) scans only `_todaySessions` + `_weekSessions` (the currently viewed week). Navigating to a future/empty week makes the timestamp jump backward or disappear. Worse, `generate_lecture_sessions()` sets `lecture_sessions.updated_at = NOW()` (`001:142`), so the bar advertises `"Timetable updated · <IST>"` even when zero real changes exist—tapping it opens Change Log which then shows `"No timetable changes logged"`. | `lib/features/timetable/timetable_provider.dart:62-75`; `lib/features/timetable/timetable_tab.dart:28-39, 246-248`; `supabase/migrations/001_initial_schema.sql:142` |
| **MEDIUM** | **IST midnight rollover drift & non-reactive Today state:** `TimetableProvider` initializes `_selectedWeekMonday` and `_selectedDay` once in its constructor (`timetable_provider.dart:22-25`). Leaving the app open past `00:00 IST` leaves Today's view, Commute Snapshot, and Weekly day highlight pinned to yesterday until manual refresh. Also `DateTimeUtils.nowIst()` (`date_time_utils.dart:12-14`) encodes IST wall-clock inside a UTC-flagged `DateTime` (safe for `DateFormat`, risky if ever passed to `.toUtc()`). | `lib/features/timetable/timetable_provider.dart:22-25, 165-177`; `lib/core/utils/date_time_utils.dart:11-25` |

---

### C. Coverage, Partial Coverage, Withdrawal, Undo & Polls

| Sev | Issue & Impact | Exact Location |
|---|---|---|
| **HIGH** | **Covering faculty can still confirm a poll & overwrite primary faculty's slot:** `update_lecture_session` (`006:376-380`) correctly blocks covering faculty from modifying a covered slot, **but `confirm_poll_option` (`006:648-652`) and `_PollCard._canConfirm` (`polls_tab.dart:400-403`) still permit `covering_faculty_id = auth.uid()` to confirm polls.** If a CR/Admin opens a poll on a covered session, the covering faculty can confirm it—wiping coverage and moving the primary faculty's lecture! | `supabase/migrations/006_smart_slot_finder.sql:648-652, 669-686`; `lib/features/polls/polls_tab.dart:400-403` |
| **HIGH** | **Primary faculty can silently cancel/move a `covered` session without warning:** `LectureDetailSheet._canEditAsOwnerOrAdmin` (`lecture_detail_sheet.dart:88-94`) returns `true` for the primary faculty even while `session.isCovered == true`. Opening `RescheduleSheet` gives no warning that another faculty is actively covering the slot; publishing wipes `covering_faculty_id` and `covering_course_id`. | `lib/features/timetable/lecture_detail_sheet.dart:88-94`; `lib/features/reschedule/reschedule_sheet.dart:78-115, 309-345` |
| **HIGH** | **Stale `isVotingOpen` snapshot causes late-vote RLS errors & broken early-confirm UX:** `PollViewData.isVotingOpen` (`polls_provider.dart:30-31`) caches the server boolean from `get_poll_results` instead of comparing `poll.closesAt` against current time. A student leaving Polls open past `closes_at` still sees active vote cards and hits a raw RLS error on tap; a faculty confirming right after `closes_at` is falsely forced to check "Close voting early". | `lib/features/polls/polls_provider.dart:30-31`; `lib/features/polls/polls_tab.dart:51-60, 128-144` |
| **HIGH** | **`PollsProvider.refreshAll()` unbounded N+1 storm & single-poll crash blast radius:** `fetchPolls()` has no `.limit()` (`supabase_service.dart:728-735`), and `refreshAll()` fires `2 * N` parallel requests inside one `Future.wait` (`polls_provider.dart:87-99`). A single deleted/errored session crashes the entire Polls tab. | `lib/features/polls/polls_provider.dart:84-103`; `lib/core/services/supabase_service.dart:728-735` |
| **HIGH** | **`CreatePollSheet` allows publishing options with confirmed conflicts & includes past-today/covered sessions:** `Publish Reschedule Poll` (`create_poll_sheet.dart:1161`) checks only `_options.length < 2`, ignoring `opt.conflict?.hasConflict == true` on manual options. Also `_loadEligibleSessions` (`lines 130-141`) fetches from `today` without filtering out already-ended morning slots or `covered` sessions. | `lib/features/polls/create_poll_sheet.dart:130-141, 1160-1163` |
| **MEDIUM** | **Confirming a poll corrupts the `"Original slot"` display on closed poll cards & `reasonCtrl` disposed prematurely:** `_PollCard` (`polls_tab.dart:469`) renders `session.sessionDate` as `"Original slot:"` even after confirmation (when `sessionDate` is now the *new* date; should use `session.originalDate ?? session.sessionDate`). Also `reasonCtrl.dispose()` is called immediately after `showDialog` resolves (`polls_tab.dart:81, 211, 237`), risking `"TextEditingController used after being disposed"` during dialog exit animation. | `lib/features/polls/polls_tab.dart:81, 211, 237, 467-473` |
| **MEDIUM** | **`withdraw_coverage()` overwrites original cancellation reason & partial-coverage remainders cannot be claimed via Open Slots:** Calling `withdraw_coverage` (`006:297`) replaces `reason` with `'Replacement faculty withdrew; slot is open again'` instead of restoring the original cancellation reason (unlike `undo_last_lecture_change`). Also, after 1h partial coverage of a 2h slot, `is_open_for_coverage` becomes `FALSE` (`006:213`): the unused 1h remainder appears in `get_available_slots()` for rescheduling (`006:1346-1369`) but is invisible in `OpenSlotsTab`. | `supabase/migrations/006_smart_slot_finder.sql:213, 297, 1346-1369`; `lib/features/timetable/lecture_detail_sheet.dart:96-102, 556-575` |
| **MEDIUM** | **`RescheduleSheet` opens Restore mode without running conflict check:** On a cancelled/pending session, `initState()` selects `_FacultyActionMode.restoreScheduled` (`reschedule_sheet.dart:99-101`) without calling `_runConflictCheck()`. Because `_conflictResult == null`, the submit button (`line 1039`) is enabled immediately before checking whether another lecture now occupies the restored slot. | `lib/features/reschedule/reschedule_sheet.dart:97-115, 1036-1042` |
| **LOW** | **Shared course (`IMC-716`) single-cohort CR can cancel a cross-cohort poll:** Because `can_manage_session_poll` grants any CR whose cohort is in `course_cohorts` write access (`002:471-487`), a Sem VII CR can create and cancel-fallback a poll on `IMC-716` affecting Sem IX students as well (by design, but worth clarifying in viva). B1/B2 lab isolation is verified clean across `lecture_sessions`, `poll_votes`, `get_poll_results`, and `notifications`. | `supabase/migrations/002_rls_policies.sql:471-506` |

---

### D. Admin CSV Rollover, Parser Edge Cases, Cohort Promotion & Faculty Reassignment Traps

| Sev | Issue & Impact | Exact Location |
|---|---|---|
| **HIGH** | **Future-dated `reassign_course_faculty` immediately revokes old faculty's `course_faculty` membership:** `reassign_course_faculty` (`007:822-824`) deletes `(p_course_id, p_old_faculty_id)` from `course_faculty` immediately even when `p_effective_from` is weeks in the future. Until the handover date arrives, the outgoing faculty loses coverage eligibility (`can_faculty_cover_session`, `007:92`), permanent-edit permission (`reschedule_sheet.dart:90`), and `enforce_faculty_role` validation for that course. | `supabase/migrations/007_admin_rollover_and_signup.sql:754-831`; `lib/features/reschedule/reschedule_sheet.dart:88-93` |
| **HIGH** | **CSV rollover rejects `'mentoring'` slots & traps single-cohort rollovers of shared courses:** `base_timetable` permits `session_type IN ('theory', 'practical', 'mentoring')` (`001:89`), yet `import_semester_timetable` rejects `'mentoring'` (`007:1051`). Furthermore, if a shared course (`IMC-716`) links `IDS-SEM7` and `IDS-SEM9`, rolling over ONLY `IDS-SEM7` with `replace_existing = true` hard-fails (`007:1180-1201`)—even after `IDS-SEM7` is promoted to `IDS-SEM8`—because `course_cohorts` still retains the old Sem VII link! | `supabase/migrations/001_initial_schema.sql:89`; `supabase/migrations/007_admin_rollover_and_signup.sql:1051-1054, 1180-1201, 1437-1448` |
| **HIGH** | **Cohort promotion retains stale `course_cohorts` links forever:** `admin_manage_cohort('update')` (`007:618-625`) updates `cohorts.code/name/semester` in place (good: students stay attached), **but** `import_semester_timetable` only *warns* about old `course_cohorts` rows (`007:1437-1448`) without pruning them. After promoting Sem VII → Sem VIII, all Sem VII courses stay linked to the Sem VIII cohort, polluting `cohortsForCourse`, `sharedCourseLabel`, and future shared-course rollover guards. | `supabase/migrations/007_admin_rollover_and_signup.sql:618-625, 1437-1448` |
| **MEDIUM** | **CSV parser silently swallows unclosed quotes, mid-field quotes & duplicate headers:** `_splitCsvRecords` (`csv_timetable_parser.dart:133-176`) never checks `if (inQuotes)` at EOF—an unclosed `"` silently merges all subsequent CSV lines into one cell with zero local error. A literal `"` mid-field (e.g., `24" Lab`) enters quoted mode and corrupts the row. Duplicate column headers silently overwrite earlier columns (`lines 81-86`). | `lib/core/utils/csv_timetable_parser.dart:81-86, 133-176` |
| **MEDIUM** | **Admin Faculty Reassignment UI cannot assign an unassigned course or detect conflicts before submit:** If a course has zero `course_faculty` rows (or `_service.courses` changed after CSV import), `_reassignCourseId` initialized once in `initState` (`admin_tools_tab.dart:79-82`) becomes stale and `Reassign Faculty` is permanently disabled (`line 1153`). No pre-flight conflict check runs before `reassign_course_faculty`, so an overlap aborts the transaction after confirmation. | `lib/features/admin/admin_tools_tab.dart:79-82, 264-277, 1079, 1149-1156` |
| **MEDIUM** | **`AdminEditUserSheet` hides current `faculty_type` & blocks editing users in inactive cohorts:** `admin_list_users()` (`007:331-370`) and `AdminUserEntry` (`admin_models.dart:23-46`) omit `faculty_type`, so editing an existing faculty cannot display their type and defaults new faculty to `'permanent'` (`007:510`). Also editing a user whose cohort was deactivated pre-selects that inactive cohort (`admin_user_cohort_sheets.dart:56-58`), causing `admin_update_user_profile` (`007:453-458`) to fail even when only toggling `is_active`. | `supabase/migrations/007_admin_rollover_and_signup.sql:331-370, 453-458, 510`; `lib/features/admin/admin_user_cohort_sheets.dart:42, 56-58, 254-280` |
| **MEDIUM** | **`fetchAdminOverviewCounts()` full-table scan hits PostgREST 1,000-row cap:** Fetches all rows of `lecture_sessions`, `reschedule_polls`, and `base_timetable` client-side (`supabase_service.dart:895-905`). Past 1,000 sessions (~2 semesters), counts silently truncate at `1000`. | `lib/core/services/supabase_service.dart:895-927` |
| **LOW** | **Cohort auto-promote regex misses non-trailing semester numbers & Change Log UX gaps:** `_promoteOneSemester()` (`admin_user_cohort_sheets.dart:434-441`) only updates codes ending with `SEM<n>` or `<n>` (e.g., `NEP-DS-S1-2026` stays unchanged). In `AlertsLogTab`, tapping a notification only marks it read without opening the session (`alerts_log_tab.dart:117`), `cover_opt_in` history displays the cancelled course instead of `covering_course_id` (`line 161`), and no filter chip exists for `'status_update'` (`lines 126-134`). | `lib/features/admin/admin_user_cohort_sheets.dart:420-448`; `lib/features/notifications/alerts_log_tab.dart:117, 126-134, 161-164` |

---

### E. Readiness Gaps for Outgoing OB-32 Batches & New NEP Batches

1. **No TBA / Unassigned Faculty Support (`HIGH`):** `base_timetable.faculty_id` (`001:83`) and `lecture_sessions.faculty_id` (`001:119`) are `NOT NULL`, `enforce_faculty_role` requires an active `faculty` profile (`007:119-128`), and `import_semester_timetable` rejects unknown `faculty_code` (`007:1058-1069`). New NEP semesters frequently publish timetables before visiting/contributory faculty are hired; admins currently have no way to publish a slot with `TBA` faculty without creating dummy auth accounts.
2. **No Split Electives / Per-Student Course Enrollment (`HIGH`):** Student visibility and overlap prevention are strictly cohort-wide (`course_cohorts` + `batch IN ('ALL','B1','B2')`, `002:332-343`, `006:1687-1721`, `007:1163-1173`). Under NEP (Major/Minor, AEC, SEC, VAC, MDC, parallel electives), two `ALL`-batch electives **cannot be scheduled in the same time slot for the same cohort**—both CSV import and DB overlap triggers block them, and `courses.is_elective` (`001:55`) is never wired into scheduling or student enrollment.
3. **No Admin Room Management or Course Archival UI (`MEDIUM`):** `import_semester_timetable` rejects unknown `room_number` (`007:1076-1084`), yet there is no Admin UI/RPC to create new classrooms/labs (e.g., new NEP lecture halls) or deactivate obsolete OB-32 courses / unlink them from promoted cohorts.
4. **Hardcoded `B1`/`B2` Lab Batches & Missing NEP Session Types (`MEDIUM`):** `B1`/`B2` is hardcoded in DB `CHECK` constraints (`001:33, 88, 126`), `handle_new_auth_user` (`007:230`), and Flutter `SegmentedButton`s (`login_screen.dart:470-479`, `onboarding_screen.dart:196-205`, `admin_user_cohort_sheets.dart:223-232`). Larger NEP intakes needing `B3`/`B4` or cohorts without lab splits cannot be represented, and `'mentoring'`/`'tutorial'`/`'fieldwork'` cannot be imported via CSV (`007:1051`).

---

### F. Mobile Layout Flaws (360px Overflow, Android 3-Button / Gesture Nav, SafeArea & Keyboard Insets)

| Sev | Flaw & Trigger Condition | Exact Location |
|---|---|---|
| **HIGH** | **`ProfileSheet` vertical overflow when keyboard opens on 360px phones:** `ProfileSheet` (`profile_sheet.dart:75-85`) uses a non-scrollable `Column` inside `Padding(bottom: 20 + MediaQuery.viewInsetsOf(context).bottom)`. Focusing the `Display Name` field brings up a ~300px Android keyboard and causes immediate vertical `RenderFlex overflow`. | `lib/features/auth/profile_sheet.dart:75-86, 167-173` |
| **HIGH** | **Modal bottom sheets lack bottom `SafeArea` / `viewPadding.bottom` (Android 3-button & gesture nav overlap):** On Android 15+ edge-to-edge (`targetSdk = flutter.targetSdkVersion` in `android/app/build.gradle.kts:23`), `showModalBottomSheet(useSafeArea: true)` only protects the *top* status bar; when the keyboard is closed, `MediaQuery.viewInsetsOf(context).bottom == 0`. Every sheet below omits `SafeArea(top: false)` or `viewPaddingOf(context).bottom`, causing primary bottom CTA buttons (`Save Changes`, `Review & Confirm Update`, `Publish Reschedule Poll`, `Sign Out`, `Give Slot Back`) to sit behind Android's 3-button nav bar or gesture pill. | `lib/features/reschedule/reschedule_sheet.dart:750-756`; `lib/features/polls/create_poll_sheet.dart:969-975`; `lib/features/auth/profile_sheet.dart:75-81`; `lib/features/admin/admin_user_cohort_sheets.dart:110-116`; `lib/features/timetable/lecture_detail_sheet.dart:334` |
| **HIGH** | **Guaranteed 360px horizontal overflows in 5 widgets:**<br>1. `PollsTab` option subtitle `Row` (`polls_tab.dart:614-646`): `room.displayLabel` + `'· Your vote'` + `'· Confirmed Winner'` has no `Expanded`/`Wrap` → overflows 360px.<br>2. `RescheduleSheet` 4-segment `SegmentedButton` (`reschedule_sheet.dart:726-748, 789`): 4 icons + 4 labels (`Cancel`, `Move`, `Room`, `Restore`) in 320px → overflows/clips.<br>3. `AdminToolsTab` Rollover date `Row` (`admin_tools_tab.dart:597-667`, two `OutlinedButton.icon` + clear `IconButton`) and action `Row` (`lines 751-786`, `Validate (Dry Run)` + `Publish Timetable`) inside ~298px card → wraps/overflows.<br>4. `AdminToolsTab` Cohort `ListTile` (`lines 1364-1413`): `Row([Expanded(name), InfoPill(code), InfoPill('Inactive')])` + `trailing: TextButton('Edit / Promote')` crushes cohort name to ~3 chars.<br>5. `AlertsLogTab` `_HistoryCard` header `Row` (`alerts_log_tab.dart:334-367`) & `LectureDetailSheet` history `Row` (`lecture_detail_sheet.dart:658-685`): `'Permanent Update'` + `'Reverted'` + `'29 Nov, 14:30 IST'` has no `Wrap`/`Flexible` → overflows 360px. | `lib/features/polls/polls_tab.dart:614-646`; `lib/features/reschedule/reschedule_sheet.dart:726-748, 789`; `lib/features/admin/admin_tools_tab.dart:597-667, 751-786, 1364-1413`; `lib/features/notifications/alerts_log_tab.dart:56-76, 334-367`; `lib/features/timetable/lecture_detail_sheet.dart:658-685` |
| **MEDIUM** | **AppBar `RoleBadge` & `PollsTab` FAB tight spacing on 360px / scaled fonts:** `RoleShellScreen` AppBar (`role_shell_screen.dart:90-120`) renders `ClassCue` + `RoleBadge` (`Student · Sem VII · B1`) without `Flexible`, crowding at `textScaleFactor >= 1.15`. In `PollsTab` (`polls_tab.dart:357-367`), the `New Poll` FAB sits at `Positioned(right: 16, bottom: 16)` while the `ListView` pads `bottom: 92` (fine above `NavigationBar`, though the FAB can overlap the bottom-most poll action button on short viewports when only 1–2 cards fill the screen). | `lib/features/shell/role_shell_screen.dart:90-120`; `lib/features/polls/polls_tab.dart:357-367` |

---

## 2. 10 Viva Examiner Stress Scenarios

### Scenario 1: Cohort Promotion (OB-32 Sem VII → Sem VIII) + New NEP Subjects CSV Rollover
1. Sign in as **Admin** (`admin.gbs@unigoa.ac.in`), open **Admin → Users**, tap **Edit / Promote** on `IDS-SEM7`, tap **Promote Sem VII → Sem VIII** (`IDS-SEM8`), and save.
2. Open **Admin → Rollover**, paste a CSV for **only** `IDS-SEM8` containing brand-new NEP course codes (`NEP-DS801`, `NEP-AEC802`) with `Replace existing active slots = ON`, and tap **Validate (Dry Run)**.
3. **Expected trap to watch:** Because `IMC-716` is still linked in `course_cohorts` to both the promoted cohort (`IDS-SEM8`) and `IDS-SEM9`, dry-run **fails** with *"Shared course IMC-716 is also taken by cohort(s) not included in this CSV (IDS-SEM9)"*. Even if both cohorts are included and published, verify `Warnings` lists stale Sem VII courses still attached to `IDS-SEM8`, and check a live student session to see whether newly created course codes render `"Course"` until app reload.

### Scenario 2: TBA / Visiting Faculty & Unregistered New NEP Room in CSV Rollover
1. As **Admin**, paste a CSV row containing `faculty_code = TBA` (visiting instructor not yet hired) and `room_number = NEP-LH1` (new lecture hall), plus a `mentoring` row.
2. Tap **Validate (Dry Run)**.
3. **Expected result & examiner probe:** Dry-run rejects all three (`active faculty_code "TBA" not found`, `room_number "NEP-LH1" not found`, `session_type must be theory or practical`). Examiner asks: *"How does GBS publish next semester's NEP timetable before visiting faculty sign contracts or when a new room is allotted?"*

### Scenario 3: Parallel Split NEP Electives in the Same Slot
1. As **Admin**, paste two CSV rows for the **same cohort** (`IDS-SEM7`), same day/time (`Thu 10:30–12:30`), `batch = ALL`, different rooms (`FF13`, `FF14`), different faculty (`VP`, `ML`), representing **Elective A (`NEP-EL1`)** and **Elective B (`NEP-EL2`)**.
2. Tap **Validate (Dry Run)**.
3. **Expected result:** Hard-blocked with *"cohort/batch overlap between NEP-EL1 and NEP-EL2"*. Confirms the schema currently enforces cohort-exclusive `ALL`-batch slots and cannot model parallel NEP electives without a student-enrollment table or elective-group key.

### Scenario 4: Concurrent Double-Booking & Advisory-Lock Race Test
1. Sign in as **Faculty A (`VP`)** on Device 1 and **Faculty B (`ML`)** on Device 2. Cancel a Sem VII lecture (`IMC-704`) and toggle **Open for faculty coverage**.
2. On both devices, open **Open Slots**, select an eligible Sem VII course, and tap **Confirm Coverage** simultaneously (or fire two concurrent `opt_in_coverage` / `update_lecture_session` RPCs targeting the same room & time).
3. **Expected result:** `pg_advisory_xact_lock(704000, 1)` serializes both transactions—exactly one succeeds (`200 OK`) and the second receives a clean conflict/already-covered exception with zero overlapping rows in `lecture_sessions`.

### Scenario 5: Adversarial Role-Spoofing & Privilege Escalation Audit
1. **Self sign-up spoofing:** Call `supabase.auth.signUp` with `data: { signup_source: 'app', role: 'admin', full_name: 'Attacker', cohort_id: '<valid>', lab_batch: 'B1' }`. Verify `profiles.role` is forced to `'student'` (`007:235-239`).
2. **Student probing faculty calendar:** Authenticate as Student (`B1`), directly call `rpc('check_slot_conflicts', ...)` and `rpc('get_available_slots', ...)` → must be rejected (`Only CRs, faculty, and admins...`).
3. **Direct table bypass:** As Faculty or CR, attempt direct `UPDATE lecture_sessions SET status='cancelled'` or `UPDATE profiles SET role='admin'` via PostgREST → must be blocked by column/table privileges & RLS (`002`).
4. **Poll vote snooping & upsert trap:** As Student B1, attempt `SELECT * FROM poll_votes` (must return only own rows), attempt voting on a `B2`-only lab poll (must fail RLS), and verify UI uses `.insert()`/`.update({'option_id'})` (never `.upsert()`).

### Scenario 6: Mid-Term Faculty Reassignment Conflict & Future-Handover Trap
1. As **Admin → Faculty**, pick a course (`IMC-704`) taught by `VP`, choose `Effective From = 7 days in the future`, select `ML` (who already teaches at that slot on one upcoming day, OR is covering a session), and submit.
2. **Expected results:**
   - If `ML` is covering an `IMC-704` session, DB cleanly rejects (`007:728-737`).
   - If `ML` has a conflicting lecture, DB rolls back atomically with overlap error.
   - If `ML` is free and reassignment succeeds for *next week*, immediately sign in as `VP` today and try to cover another Sem VII open slot or make a permanent edit to today's `IMC-704` lecture → **exposes the premature `course_faculty` deletion bug (`007:822-824`)**.

### Scenario 7: Partial-Duration Coverage (`1h` of `2h`) + Smart Slot Remainder + Withdraw
1. As **Faculty A**, cancel a 2-hour Sem VII slot (`10:30–12:30`) with **Open for coverage = ON** and reason `"Conference travel"`.
2. As **Faculty B** (teaching Sem VII), open **Open Slots**, select **First 1h (`10:30–11:30`)**, and confirm.
3. Verify cards show teal `Partial Cover · 1h of 2h` pill and struck-through `10:30–12:30`.
4. As **Faculty C**, open **Update / Reschedule → Move** on a 1-hour lecture → verify **Smart Free Slots** surfaces `11:30–12:30` as a green **`Freed Slot`** (`006:1346-1369`).
5. As **Faculty B**, tap the covered session → **Give Slot Back**. Verify the slot restores to `10:30–12:30` and re-opens, **and note** that the original `"Conference travel"` reason was overwritten (`006:297`).

### Scenario 8: Shared Course (`IMC-716` Sem VII + Sem IX) Covered by Sem VII-Only Course (`IMC-701`)
1. Cancel `IMC-716` (shared by Sem VII & Sem IX) and mark **Open for coverage**.
2. Have a Sem VII-only faculty member opt in to cover using `IMC-701` (Sem VII only).
3. Inspect the exact same session simultaneously as:
   - **Sem VII Student:** Must see purple `Covered`, title `IMC-701`, subtitle `Taking cancelled IMC-716 slot`, and Commute Snapshot counting it as **active**.
   - **Sem IX Student & Sem IX CR:** Must see red `Cancelled`, struck-through `IMC-716`, banner `"Cancelled for your cohort · Slot taken by another cohort"`, and Commute Snapshot counting it as **cancelled**.
   - **Primary `IMC-716` Faculty:** Check whether tapping **Update / Reschedule** warns that it is currently covered (exposes Bug C.2).

### Scenario 9: Poll Lifecycle Torture Test (Late Vote, Early Confirm, Stale Version, 48h Expiry & Atomic Permanent Undo)
1. As **CR**, create a poll on a lecture with `closes_at = now + 2 min`. Add one Smart Free Slot and one manual slot with a known conflict → note whether `CreatePollSheet` lets the conflicted option publish (exposes Bug C.5).
2. As **Student**, open Polls tab and wait 3 minutes without refreshing, then tap an option → exposes stale `isVotingOpen` RLS error (Bug C.3).
3. On a second poll, before `closes_at`, have **Primary Faculty** edit the session directly (bumping `version`), then try to confirm the poll → must fail cleanly (`poll is stale`).
4. On a third poll, confirm early (`Close voting early`), verify closed poll card's `"Original slot:"` label (exposes Bug C.6).
5. Perform a **Permanent** room/time move on a recurring session, verify future sessions shift, then tap **UNDO** in the 7-second snackbar → verify `base_timetable` split and shifted sessions atomically revert (`006:709-890`).

### Scenario 10: Mid-Session Account Deactivation + 360px Android Viewport & Keyboard Torture Test
1. Keep **Student A** logged in on a `360×800` Android device (with 3-button nav bar enabled).
2. As **Admin** on another device, deactivate **Student A** (`Account Active = OFF`).
3. On Student A's device: pull to refresh Timetable (shows empty/broken state instead of signing out), open **ProfileSheet**, tap **Display Name** to raise the soft keyboard → observe vertical `RenderFlex overflow` and bottom `Sign Out` button colliding with the 3-button nav bar.
4. Also test **Admin → Rollover** (date buttons + Validate/Publish row), **Admin → Users** (Cohort tile), **RescheduleSheet** on a cancelled lecture (4-segment toggle), and **PollsTab** (confirmed option row) at `360px` width to verify zero yellow/black overflow stripes.

---

## 3. Top 5 High-Impact Fixes to Bundle Before Dec 1 Viva

1. **Fix All 360px Overflows, Keyboard Overflow & Android 3-Button Nav SafeArea (Highest Live-Demo Risk)**
   - Wrap `ProfileSheet` body in `SingleChildScrollView` + `SafeArea(top: false)` (`lib/features/auth/profile_sheet.dart:75-86`).
   - Add `SafeArea(top: false)` (or `math.max(20.0, MediaQuery.viewPaddingOf(context).bottom)`) to all 5 modal sheets: `RescheduleSheet`, `CreatePollSheet`, `ProfileSheet`, `AdminEditUserSheet`, and `LectureDetailSheet`.
   - Fix horizontal overflows at 360px: change `PollsTab` option subtitle `Row` (`polls_tab.dart:614-646`) and History header `Row`s (`alerts_log_tab.dart:334-367`, `lecture_detail_sheet.dart:658-685`) to `Wrap`; remove icons from `RescheduleSheet`'s 4-segment `SegmentedButton` (`reschedule_sheet.dart:726-748`); stack or compact the Rollover action buttons and Cohort tile (`admin_tools_tab.dart:597-667, 751-786, 1364-1413`).

2. **Harden Poll & Coverage Safety Guards (DB + Flutter)**
   - In `confirm_poll_option` (`006:648-652`) and `polls_tab.dart:400-403`: block covering faculty from confirming polls (`v_session.faculty_id IS DISTINCT FROM auth.uid()`).
   - In `PollViewData.isVotingOpen` (`polls_provider.dart:30-31`): compute live `poll.isOpen && poll.closesAt.isAfter(DateTime.now().toUtc())`; show `session.originalDate ?? session.sessionDate` as `"Original slot"` (`polls_tab.dart:469`); avoid disposing `reasonCtrl` before dialog exit animation finishes.
   - In `CreatePollSheet` (`create_poll_sheet.dart:1161`): disable Publish when any option has `conflict?.hasConflict == true`, and warn primary faculty in `RescheduleSheet` before overwriting an actively `covered` session; run `_runConflictCheck()` in `initState()` when opening in `restoreScheduled` mode.

3. **Fix Auth Startup Race, Mid-Session Deactivation & Stale Reference Cache After Admin Rollover**
   - In `AuthProvider` (`auth_provider.dart:40-65`): guard `_bootstrap()` with `_isBusy`, attach `.catchError()` to `_onAuthChange`'s `_loadAuthenticatedState()`, and re-check `fetchCurrentProfile()` on app resume/refresh (signing out cleanly if `!profile.isActive`, and syncing updated `cohortId`/`labBatch`/`role`).
   - Add `poll_votes` to `supabase_realtime` and subscribe in `PollsProvider` so live votes update in real time; trigger `_service.loadReferenceData(force: true)` when `TimetableProvider` encounters an unknown `courseId` or on `base_timetable` Realtime events so other clients never show `"Course"` after CSV rollover.

4. **Patch Admin Rollover & Reassignment Traps (OB-32 → NEP Readiness)**
   - In `import_semester_timetable` (`007:1051, 1437-1448`): allow `'mentoring'` in `session_type`, add an optional `p_prune_stale_course_cohorts` flag (so promoting Sem VII → Sem VIII cleanly unlinks finished Sem VII courses and avoids the `IMC-716` shared-course deadlock), and validate unclosed quotes in `CsvTimetableParser._splitCsvRecords` (`csv_timetable_parser.dart:133-176`).
   - In `reassign_course_faculty` (`007:822-824`): only delete `p_old_faculty_id` from `course_faculty` when `v_eff_from <= public.today_ist()` (keep them attached as non-primary until a future handover date), and include `faculty_type` in `admin_list_users()`.

5. **Fix Scalability & Signal Integrity (`PollsProvider`, `fetchAdminOverviewCounts`, & "Timetable Updated" Bar)**
   - Add `.limit(50)` + per-poll `try/catch` isolation in `PollsProvider.refreshAll()` (`polls_provider.dart:87-99`) so one bad/deleted session never breaks the entire Polls tab.
   - Replace client-side full-table counts in `fetchAdminOverviewCounts()` (`supabase_service.dart:895-927`) with a tiny `admin_overview_counts()` SQL RPC (eliminating the 1,000-row PostgREST cap).
   - Anchor the `"Timetable updated"` bar (`timetable_tab.dart:28-39`) to `change_history` (real published changes) instead of `lecture_sessions.updated_at` (which fires on batch session generation and jumps across weeks).
