-- 007_admin_rollover_and_signup.sql (v1.1)
-- ClassCue — Admin CSV Semester Rollover, Mid-Term Faculty Reassignment,
--            Self Sign-Up (Student-Only), and Admin User/Cohort Management.
-- Built on top of 001–004, 005 (v1.1), and 006 (v1.1). Safe to re-run.
-- v1.1 changes vs v1.0 (found by running v1.0 on Postgres 16 against the real schema):
--   * FIX sign-up: profiles.email is NOT NULL/UNIQUE; the sign-up trigger and onboarding RPC never set it.
--   * FIX admin_manage_cohort('create'): cohorts.program and cohorts.semester are NOT NULL.
--   * FIX reassign_course_faculty / import_semester_timetable: uq_one_primary_faculty_per_course made them
--     fail whenever the faculty actually changed (or two faculty taught one course).
--   * FIX import commit: untyped NULL in SELECT DISTINCT broke the final notification insert, while the
--     dry-run stopped before it and reported valid. The dry-run now exercises the complete commit path.
--   * FIX deactivation: eight RPCs read the caller's role straight from profiles and ignored is_active.
--   * admin_update_user_profile: p_role optional (keep current role), faculty_type, friendlier guards.
--   * import: warnings for discarded manual changes and stale course links; dry-run reports generated sessions.

-- ============================================================================
-- 1. SCHEMA: Reusability flags (is_active) & human-readable cohort codes
-- ============================================================================
ALTER TABLE public.cohorts
  ADD COLUMN IF NOT EXISTS code TEXT,
  ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT TRUE;

UPDATE public.cohorts
SET code = CASE
  WHEN name ILIKE '%Sem VII%' THEN 'IDS-SEM7'
  WHEN name ILIKE '%Sem IX%' THEN 'IDS-SEM9'
  ELSE TRIM(BOTH '-' FROM regexp_replace(UPPER(name), '[^A-Z0-9]+', '-', 'g'))
END
WHERE code IS NULL OR BTRIM(code) = '';

ALTER TABLE public.cohorts
  ALTER COLUMN code SET NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_cohorts_code_upper
  ON public.cohorts (UPPER(code));

ALTER TABLE public.profiles
  ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT TRUE;

CREATE UNIQUE INDEX IF NOT EXISTS idx_profiles_faculty_code_upper
  ON public.profiles (UPPER(faculty_code))
  WHERE faculty_code IS NOT NULL;

ALTER TABLE public.courses
  ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT TRUE;

-- Backwards-compatible view update: append is_active so historical names still resolve
CREATE OR REPLACE VIEW public.profile_directory AS
SELECT
  id,
  full_name,
  faculty_code,
  is_active
FROM public.profiles
WHERE role = 'faculty';

REVOKE ALL ON public.profile_directory FROM PUBLIC, anon;
GRANT SELECT ON public.profile_directory TO authenticated;

-- ============================================================================
-- 2. ACTIVE-USER GUARDS (Block deactivated users from RLS & new assignments)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.current_user_role()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT role
  FROM public.profiles
  WHERE id = auth.uid()
    AND is_active IS TRUE;
$$;

REVOKE ALL ON FUNCTION public.current_user_role() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_user_role() TO authenticated;

CREATE OR REPLACE FUNCTION public.can_faculty_cover_session(
  p_session_course_id UUID,
  p_faculty_id UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
    FROM public.profiles p
    JOIN public.course_faculty cf ON cf.faculty_id = p.id
    JOIN public.course_cohorts cc_mine ON cc_mine.course_id = cf.course_id
    JOIN public.course_cohorts cc_open ON cc_open.cohort_id = cc_mine.cohort_id
    WHERE p.id = p_faculty_id
      AND p.role = 'faculty'
      AND p.is_active IS TRUE
      AND cc_open.course_id = p_session_course_id
  );
$$;

REVOKE ALL ON FUNCTION public.can_faculty_cover_session(UUID, UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.can_faculty_cover_session(UUID, UUID) TO authenticated;

-- Require active faculty when assigning/changing faculty_id or covering_faculty_id
-- (preserves updates/undos where the faculty column itself is unchanged)
CREATE OR REPLACE FUNCTION public.enforce_faculty_role()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_faculty_changed BOOLEAN;
  v_cov_changed BOOLEAN;
BEGIN
  v_faculty_changed := (TG_OP = 'INSERT') OR (NEW.faculty_id IS DISTINCT FROM OLD.faculty_id);

  IF NEW.faculty_id IS NOT NULL THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.profiles
      WHERE id = NEW.faculty_id
        AND role = 'faculty'
        AND (NOT v_faculty_changed OR is_active IS TRUE)
    ) THEN
      RAISE EXCEPTION 'Referenced faculty_id % in % must be an active faculty profile.',
        NEW.faculty_id, TG_TABLE_NAME;
    END IF;
  END IF;

  IF TG_TABLE_NAME = 'lecture_sessions' THEN
    v_cov_changed := (TG_OP = 'INSERT') OR (NEW.covering_faculty_id IS DISTINCT FROM OLD.covering_faculty_id);

    IF NEW.covering_faculty_id IS NOT NULL THEN
      IF NOT EXISTS (
        SELECT 1 FROM public.profiles
        WHERE id = NEW.covering_faculty_id
          AND role = 'faculty'
          AND (NOT v_cov_changed OR is_active IS TRUE)
      ) THEN
        RAISE EXCEPTION 'Referenced covering_faculty_id % must be an active faculty profile.',
          NEW.covering_faculty_id;
      END IF;

      IF NEW.covering_course_id IS NOT NULL
         AND NOT public.is_faculty_assigned_to_course(NEW.covering_course_id, NEW.covering_faculty_id) THEN
        RAISE EXCEPTION 'Covering faculty % is not assigned to covering_course_id %.',
          NEW.covering_faculty_id, NEW.covering_course_id;
      END IF;
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.enforce_faculty_role() FROM PUBLIC, anon, authenticated;

-- ============================================================================
-- 3. SELF SIGN-UP: Public active cohort lookup + strict student-only trigger
-- ============================================================================
CREATE OR REPLACE FUNCTION public.get_signup_cohorts()
RETURNS TABLE (
  id UUID,
  code TEXT,
  name TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT c.id, c.code, c.name
  FROM public.cohorts c
  WHERE c.is_active IS TRUE
  ORDER BY c.name ASC;
$$;

REVOKE ALL ON FUNCTION public.get_signup_cohorts() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_signup_cohorts() TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.handle_new_auth_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_meta JSONB := COALESCE(to_jsonb(NEW)->'raw_user_meta_data', '{}'::jsonb);
  v_source TEXT := v_meta->>'signup_source';
  v_full_name TEXT;
  v_cohort_raw TEXT;
  v_cohort_id UUID;
  v_lab_batch TEXT;
  v_email TEXT := NULLIF(BTRIM(COALESCE(NEW.email, '')), '');
BEGIN
  -- Skip non-app inserts (e.g. Supabase Dashboard or seed.sql) so existing provisioning works unchanged
  IF v_source IS DISTINCT FROM 'app' THEN
    RETURN NEW;
  END IF;

  IF v_email IS NULL THEN
    RAISE EXCEPTION 'An email address is required to sign up.';
  END IF;

  v_full_name := NULLIF(BTRIM(COALESCE(v_meta->>'full_name', '')), '');
  IF v_full_name IS NULL OR char_length(v_full_name) < 2 OR char_length(v_full_name) > 100 THEN
    RAISE EXCEPTION 'Please provide your full name (2 to 100 characters).';
  END IF;

  v_cohort_raw := NULLIF(BTRIM(COALESCE(v_meta->>'cohort_id', '')), '');
  IF v_cohort_raw IS NULL THEN
    RAISE EXCEPTION 'Please select your cohort / semester to complete sign-up.';
  END IF;

  BEGIN
    v_cohort_id := v_cohort_raw::UUID;
  EXCEPTION WHEN invalid_text_representation THEN
    RAISE EXCEPTION 'Invalid cohort selection.';
  END;

  IF NOT EXISTS (
    SELECT 1 FROM public.cohorts c
    WHERE c.id = v_cohort_id AND c.is_active IS TRUE
  ) THEN
    RAISE EXCEPTION 'Selected cohort is not active.';
  END IF;

  v_lab_batch := UPPER(BTRIM(COALESCE(v_meta->>'lab_batch', '')));
  IF v_lab_batch NOT IN ('B1', 'B2') THEN
    RAISE EXCEPTION 'Please select a valid lab batch (B1 or B2).';
  END IF;

  -- SECURITY: Always hardcode role = 'student'. Never read role from user metadata.
  INSERT INTO public.profiles (
    id, full_name, email, role, cohort_id, lab_batch, faculty_code, is_active
  ) VALUES (
    NEW.id, v_full_name, v_email, 'student', v_cohort_id, v_lab_batch, NULL, TRUE
  )
  ON CONFLICT (id) DO NOTHING;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.handle_new_auth_user() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_on_auth_user_created ON auth.users;
CREATE TRIGGER trg_on_auth_user_created
AFTER INSERT ON auth.users
FOR EACH ROW EXECUTE FUNCTION public.handle_new_auth_user();

-- Fallback RPC if an authenticated user ever lands without a profile row (strictly student-only)
CREATE OR REPLACE FUNCTION public.complete_student_onboarding(
  p_full_name TEXT,
  p_cohort_id UUID,
  p_lab_batch TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_name TEXT := NULLIF(BTRIM(COALESCE(p_full_name, '')), '');
  v_batch TEXT := UPPER(BTRIM(COALESCE(p_lab_batch, '')));
  v_email TEXT;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  SELECT NULLIF(BTRIM(u.email), '') INTO v_email FROM auth.users u WHERE u.id = auth.uid();
  IF v_email IS NULL THEN
    RAISE EXCEPTION 'Your account has no email address on record.';
  END IF;

  IF EXISTS (SELECT 1 FROM public.profiles WHERE id = auth.uid()) THEN
    RAISE EXCEPTION 'Profile already exists for this account.';
  END IF;

  IF v_name IS NULL OR char_length(v_name) < 2 OR char_length(v_name) > 100 THEN
    RAISE EXCEPTION 'Full name must be between 2 and 100 characters.';
  END IF;

  IF p_cohort_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.cohorts WHERE id = p_cohort_id AND is_active IS TRUE
  ) THEN
    RAISE EXCEPTION 'Please select an active cohort.';
  END IF;

  IF v_batch NOT IN ('B1', 'B2') THEN
    RAISE EXCEPTION 'Lab batch must be B1 or B2.';
  END IF;

  INSERT INTO public.profiles (
    id, full_name, email, role, cohort_id, lab_batch, faculty_code, is_active
  ) VALUES (
    auth.uid(), v_name, v_email, 'student', p_cohort_id, v_batch, NULL, TRUE
  );

  RETURN jsonb_build_object(
    'success', true,
    'id', auth.uid(),
    'role', 'student',
    'cohort_id', p_cohort_id,
    'lab_batch', v_batch
  );
END;
$$;

-- ============================================================================
-- 4. ADMIN USER & COHORT MANAGEMENT RPCS
-- ============================================================================
CREATE OR REPLACE FUNCTION public.admin_list_users()
RETURNS TABLE (
  id UUID,
  email TEXT,
  full_name TEXT,
  role TEXT,
  cohort_id UUID,
  cohort_code TEXT,
  cohort_name TEXT,
  lab_batch TEXT,
  faculty_code TEXT,
  is_active BOOLEAN
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF public.current_user_role() IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'Only active admins can list user accounts.';
  END IF;

  RETURN QUERY
  SELECT
    p.id,
    u.email::TEXT,
    p.full_name,
    p.role,
    p.cohort_id,
    c.code,
    c.name,
    p.lab_batch,
    p.faculty_code,
    p.is_active
  FROM public.profiles p
  LEFT JOIN auth.users u ON u.id = p.id
  LEFT JOIN public.cohorts c ON c.id = p.cohort_id
  ORDER BY
    CASE p.role
      WHEN 'admin' THEN 1
      WHEN 'faculty' THEN 2
      WHEN 'cr' THEN 3
      ELSE 4
    END,
    p.is_active DESC,
    p.full_name ASC;
END;
$$;

DROP FUNCTION IF EXISTS public.admin_update_user_profile(UUID, TEXT, UUID, TEXT, TEXT, TEXT, BOOLEAN);

CREATE OR REPLACE FUNCTION public.admin_update_user_profile(
  p_user_id UUID,
  p_role TEXT DEFAULT NULL,
  p_cohort_id UUID DEFAULT NULL,
  p_lab_batch TEXT DEFAULT NULL,
  p_faculty_code TEXT DEFAULT NULL,
  p_full_name TEXT DEFAULT NULL,
  p_is_active BOOLEAN DEFAULT NULL,
  p_faculty_type TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_target public.profiles%ROWTYPE;
  v_today DATE := public.today_ist();
  v_new_role TEXT;
  v_new_name TEXT;
  v_new_active BOOLEAN;
  v_new_cohort UUID;
  v_new_batch TEXT;
  v_new_fcode TEXT;
  v_new_ftype TEXT;
BEGIN
  IF public.current_user_role() IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'Only active admins can manage user profiles.';
  END IF;

  IF p_user_id IS NULL THEN
    RAISE EXCEPTION 'p_user_id is required.';
  END IF;

  PERFORM pg_advisory_xact_lock(704000, 1);

  SELECT * INTO v_target
  FROM public.profiles
  WHERE id = p_user_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'User profile not found.';
  END IF;

  -- Role is optional: omit it to keep the current role (e.g. just deactivate or rename)
  v_new_role := LOWER(COALESCE(NULLIF(BTRIM(p_role), ''), v_target.role));
  IF v_new_role NOT IN ('student', 'cr', 'faculty', 'admin') THEN
    RAISE EXCEPTION 'Role must be student, cr, faculty, or admin.';
  END IF;

  v_new_name := COALESCE(NULLIF(BTRIM(p_full_name), ''), v_target.full_name);
  IF char_length(v_new_name) < 2 OR char_length(v_new_name) > 100 THEN
    RAISE EXCEPTION 'Full name must be between 2 and 100 characters.';
  END IF;

  v_new_active := COALESCE(p_is_active, v_target.is_active);

  -- Guard against admin locking themselves out
  IF p_user_id = auth.uid() AND (v_new_role <> 'admin' OR v_new_active IS NOT TRUE) THEN
    RAISE EXCEPTION 'You cannot demote or deactivate your own admin account.';
  END IF;

  -- Guard against demoting or deactivating faculty who still own schedule slots / course assignments
  IF v_target.role = 'faculty' AND (v_new_role <> 'faculty' OR v_new_active IS NOT TRUE) THEN
    IF EXISTS (
      SELECT 1 FROM public.base_timetable bt
      WHERE bt.faculty_id = p_user_id
        AND (bt.effective_to IS NULL OR bt.effective_to >= v_today)
    ) THEN
      RAISE EXCEPTION 'Cannot demote or deactivate faculty while they still have active recurring timetable slots. Reassign their courses first.';
    END IF;

    IF EXISTS (
      SELECT 1 FROM public.lecture_sessions ls
      WHERE (ls.faculty_id = p_user_id OR ls.covering_faculty_id = p_user_id)
        AND ls.session_date >= v_today
        AND ls.status IN ('scheduled', 'rescheduled', 'covered')
    ) THEN
      RAISE EXCEPTION 'Cannot demote or deactivate faculty while they have upcoming scheduled or covered lectures. Reassign or withdraw them first.';
    END IF;

    IF EXISTS (SELECT 1 FROM public.course_faculty WHERE faculty_id = p_user_id) THEN
      RAISE EXCEPTION 'Cannot demote or deactivate faculty who are still assigned to courses. Use reassign_course_faculty first.';
    END IF;
  END IF;

  -- Faculty with any lecture history keep their role (history must keep resolving); deactivate instead
  IF v_target.role = 'faculty' AND v_new_role <> 'faculty' AND EXISTS (
    SELECT 1 FROM public.lecture_sessions ls
    WHERE ls.faculty_id = p_user_id OR ls.covering_faculty_id = p_user_id
  ) THEN
    RAISE EXCEPTION 'This faculty member has lecture history, so their role cannot change. Deactivate the account instead.';
  END IF;

  -- Normalize role-specific fields strictly
  v_new_ftype := NULL;

  IF v_new_role = 'student' THEN
    v_new_cohort := COALESCE(p_cohort_id, v_target.cohort_id);
    IF v_new_cohort IS NULL OR NOT EXISTS (SELECT 1 FROM public.cohorts WHERE id = v_new_cohort) THEN
      RAISE EXCEPTION 'Student accounts require a valid cohort_id.';
    END IF;
    v_new_batch := UPPER(BTRIM(COALESCE(p_lab_batch, NULLIF(v_target.lab_batch, 'ALL'), '')));
    IF v_new_batch NOT IN ('B1', 'B2') THEN
      RAISE EXCEPTION 'Student accounts require lab_batch B1 or B2.';
    END IF;
    v_new_fcode := NULL;

  ELSIF v_new_role = 'cr' THEN
    v_new_cohort := COALESCE(p_cohort_id, v_target.cohort_id);
    IF v_new_cohort IS NULL OR NOT EXISTS (SELECT 1 FROM public.cohorts WHERE id = v_new_cohort) THEN
      RAISE EXCEPTION 'CR accounts require a valid cohort_id.';
    END IF;
    v_new_batch := 'ALL';
    v_new_fcode := NULL;

  ELSIF v_new_role = 'faculty' THEN
    v_new_cohort := NULL;
    v_new_batch := 'ALL';
    v_new_fcode := UPPER(NULLIF(BTRIM(COALESCE(p_faculty_code, v_target.faculty_code, '')), ''));
    IF v_new_fcode IS NULL OR char_length(v_new_fcode) < 2 OR char_length(v_new_fcode) > 12 THEN
      RAISE EXCEPTION 'Faculty accounts require a faculty_code (2 to 12 characters, e.g. DK).';
    END IF;
    IF EXISTS (
      SELECT 1 FROM public.profiles
      WHERE id <> p_user_id
        AND UPPER(faculty_code) = v_new_fcode
    ) THEN
      RAISE EXCEPTION 'Faculty code % is already assigned to another faculty member.', v_new_fcode;
    END IF;
    v_new_ftype := LOWER(COALESCE(NULLIF(BTRIM(p_faculty_type), ''), v_target.faculty_type));
    IF v_new_ftype IS NOT NULL AND v_new_ftype NOT IN ('permanent', 'visiting', 'contributory') THEN
      RAISE EXCEPTION 'faculty_type must be permanent, visiting, or contributory.';
    END IF;

  ELSE
    -- admin
    v_new_cohort := NULL;
    v_new_batch := 'ALL';
    v_new_fcode := NULL;
  END IF;

  UPDATE public.profiles
  SET full_name = v_new_name,
      role = v_new_role,
      cohort_id = v_new_cohort,
      lab_batch = v_new_batch,
      faculty_code = v_new_fcode,
      faculty_type = v_new_ftype,
      is_active = v_new_active
  WHERE id = p_user_id;

  RETURN jsonb_build_object(
    'success', true,
    'user_id', p_user_id,
    'role', v_new_role,
    'cohort_id', v_new_cohort,
    'lab_batch', v_new_batch,
    'faculty_code', v_new_fcode,
    'faculty_type', v_new_ftype,
    'is_active', v_new_active
  );
END;
$$;

DROP FUNCTION IF EXISTS public.admin_manage_cohort(TEXT, UUID, TEXT, TEXT, BOOLEAN);

CREATE OR REPLACE FUNCTION public.admin_manage_cohort(
  p_action TEXT,
  p_cohort_id UUID DEFAULT NULL,
  p_code TEXT DEFAULT NULL,
  p_name TEXT DEFAULT NULL,
  p_is_active BOOLEAN DEFAULT NULL,
  p_program TEXT DEFAULT NULL,
  p_semester INT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_act TEXT := LOWER(BTRIM(COALESCE(p_action, '')));
  v_code TEXT := UPPER(NULLIF(BTRIM(COALESCE(p_code, '')), ''));
  v_name TEXT := NULLIF(BTRIM(COALESCE(p_name, '')), '');
  v_program TEXT := NULLIF(BTRIM(COALESCE(p_program, '')), '');
  v_row public.cohorts%ROWTYPE;
BEGIN
  IF public.current_user_role() IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'Only active admins can manage cohorts.';
  END IF;

  IF p_semester IS NOT NULL AND (p_semester < 1 OR p_semester > 12) THEN
    RAISE EXCEPTION 'p_semester must be between 1 and 12.';
  END IF;

  IF v_act = 'create' THEN
    IF v_code IS NULL OR v_name IS NULL THEN
      RAISE EXCEPTION 'Both code and name are required to create a cohort.';
    END IF;

    IF p_semester IS NULL THEN
      RAISE EXCEPTION 'p_semester (1 to 12) is required to create a cohort.';
    END IF;

    -- Default the programme to the most recently used one so the common case needs no extra input
    IF v_program IS NULL THEN
      SELECT c.program INTO v_program
      FROM public.cohorts c
      ORDER BY c.semester DESC, c.name
      LIMIT 1;
    END IF;
    IF v_program IS NULL THEN
      RAISE EXCEPTION 'p_program is required to create the first cohort.';
    END IF;

    IF EXISTS (SELECT 1 FROM public.cohorts WHERE UPPER(code) = v_code) THEN
      RAISE EXCEPTION 'Cohort code % already exists.', v_code;
    END IF;

    IF EXISTS (SELECT 1 FROM public.cohorts WHERE name = v_name) THEN
      RAISE EXCEPTION 'A cohort named "%" already exists.', v_name;
    END IF;

    INSERT INTO public.cohorts (code, name, program, semester, is_active)
    VALUES (v_code, v_name, v_program, p_semester, COALESCE(p_is_active, TRUE))
    RETURNING * INTO v_row;

  ELSIF v_act = 'update' THEN
    IF p_cohort_id IS NULL THEN
      RAISE EXCEPTION 'p_cohort_id is required to update a cohort.';
    END IF;

    SELECT * INTO v_row FROM public.cohorts WHERE id = p_cohort_id FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Cohort not found.';
    END IF;

    IF v_code IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.cohorts WHERE id <> p_cohort_id AND UPPER(code) = v_code
    ) THEN
      RAISE EXCEPTION 'Cohort code % is already in use.', v_code;
    END IF;

    IF v_name IS NOT NULL AND EXISTS (
      SELECT 1 FROM public.cohorts WHERE id <> p_cohort_id AND name = v_name
    ) THEN
      RAISE EXCEPTION 'A cohort named "%" already exists.', v_name;
    END IF;

    UPDATE public.cohorts
    SET code = COALESCE(v_code, code),
        name = COALESCE(v_name, name),
        program = COALESCE(v_program, program),
        semester = COALESCE(p_semester, semester),
        is_active = COALESCE(p_is_active, is_active)
    WHERE id = p_cohort_id
    RETURNING * INTO v_row;

  ELSE
    RAISE EXCEPTION 'p_action must be create or update.';
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'id', v_row.id,
    'code', v_row.code,
    'name', v_row.name,
    'program', v_row.program,
    'semester', v_row.semester,
    'is_active', v_row.is_active
  );
END;
$$;

-- ============================================================================
-- 5. MID-TERM FACULTY REASSIGNMENT RPC: reassign_course_faculty()
-- ============================================================================
CREATE OR REPLACE FUNCTION public.reassign_course_faculty(
  p_course_id UUID,
  p_old_faculty_id UUID,
  p_new_faculty_id UUID,
  p_effective_from DATE DEFAULT NULL,
  p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_today DATE := public.today_ist();
  v_eff_from DATE := COALESCE(p_effective_from, v_today);
  v_course_code TEXT;
  v_course_name TEXT;
  v_old_name TEXT;
  v_new_name TEXT;
  v_old_primary BOOLEAN := FALSE;
  v_bt public.base_timetable%ROWTYPE;
  v_target_bt_id UUID;
  v_shift_ids UUID[];
  v_bt_updated INT := 0;
  v_sess_updated INT := 0;
  v_extra_count INT := 0;
BEGIN
  IF public.current_user_role() IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'Only active admins can reassign course faculty.';
  END IF;

  IF p_course_id IS NULL OR p_old_faculty_id IS NULL OR p_new_faculty_id IS NULL THEN
    RAISE EXCEPTION 'p_course_id, p_old_faculty_id, and p_new_faculty_id are required.';
  END IF;

  IF p_old_faculty_id = p_new_faculty_id THEN
    RAISE EXCEPTION 'Old and new faculty must be different.';
  END IF;

  IF v_eff_from < v_today THEN
    RAISE EXCEPTION 'p_effective_from (%) cannot be in the past.', v_eff_from;
  END IF;

  PERFORM pg_advisory_xact_lock(704000, 1);

  SELECT code, name INTO v_course_code, v_course_name
  FROM public.courses
  WHERE id = p_course_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Course not found.';
  END IF;

  SELECT full_name INTO v_old_name
  FROM public.profiles
  WHERE id = p_old_faculty_id AND role = 'faculty';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Old faculty profile not found.';
  END IF;

  SELECT full_name INTO v_new_name
  FROM public.profiles
  WHERE id = p_new_faculty_id AND role = 'faculty' AND is_active IS TRUE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'New faculty must be an active faculty profile.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.course_faculty
    WHERE course_id = p_course_id AND faculty_id = p_old_faculty_id
  ) AND NOT EXISTS (
    SELECT 1 FROM public.base_timetable
    WHERE course_id = p_course_id AND faculty_id = p_old_faculty_id
      AND (effective_to IS NULL OR effective_to >= v_eff_from)
  ) AND NOT EXISTS (
    SELECT 1 FROM public.lecture_sessions
    WHERE course_id = p_course_id AND faculty_id = p_old_faculty_id
      AND session_date >= v_eff_from
  ) THEN
    RAISE EXCEPTION '% is not currently assigned to %.', v_old_name, v_course_code;
  END IF;

  -- Refuse cleanly if the new owner is already acting as covering faculty on an affected session
  IF EXISTS (
    SELECT 1 FROM public.lecture_sessions ls
    WHERE ls.course_id = p_course_id
      AND ls.faculty_id = p_old_faculty_id
      AND ls.covering_faculty_id = p_new_faculty_id
      AND ls.session_date >= v_eff_from
  ) THEN
    RAISE EXCEPTION '% is currently covering one of these % sessions. Withdraw that coverage before reassigning the course.',
      v_new_name, v_course_code;
  END IF;

  -- 1. Grant new faculty assignment FIRST so downstream triggers see valid course_faculty
  SELECT COALESCE(is_primary, FALSE) INTO v_old_primary
  FROM public.course_faculty
  WHERE course_id = p_course_id AND faculty_id = p_old_faculty_id;

  -- Added as non-primary first: uq_one_primary_faculty_per_course forbids two primaries at once.
  -- Primary status is handed over after the old assignment is removed (step 4).
  INSERT INTO public.course_faculty (course_id, faculty_id, is_primary)
  VALUES (p_course_id, p_new_faculty_id, FALSE)
  ON CONFLICT (course_id, faculty_id) DO NOTHING;

  PERFORM set_config('classcue.suppress_bt_notif', 'true', true);
  PERFORM set_config('classcue.bulk_permanent_shift', 'true', true);

  -- 2. Split or update active base_timetable rows + their future materialized sessions
  FOR v_bt IN
    SELECT * FROM public.base_timetable
    WHERE course_id = p_course_id
      AND faculty_id = p_old_faculty_id
      AND (effective_to IS NULL OR effective_to >= v_eff_from)
    ORDER BY day_of_week, start_time
    FOR UPDATE
  LOOP
    SELECT COALESCE(array_agg(ls.id ORDER BY ls.session_date), ARRAY[]::UUID[])
    INTO v_shift_ids
    FROM public.lecture_sessions ls
    WHERE ls.base_timetable_id = v_bt.id
      AND ls.session_date >= v_eff_from;

    PERFORM set_config('classcue.shifting_session_ids', COALESCE(array_to_string(v_shift_ids, ','), ''), true);

    IF v_bt.effective_from >= v_eff_from THEN
      UPDATE public.base_timetable
      SET faculty_id = p_new_faculty_id
      WHERE id = v_bt.id;
      v_target_bt_id := v_bt.id;
    ELSE
      UPDATE public.base_timetable
      SET effective_to = v_eff_from - 1
      WHERE id = v_bt.id;

      INSERT INTO public.base_timetable (
        course_id, faculty_id, room_id, day_of_week, start_time, end_time,
        batch, session_type, effective_from, effective_to
      ) VALUES (
        v_bt.course_id, p_new_faculty_id, v_bt.room_id, v_bt.day_of_week,
        v_bt.start_time, v_bt.end_time, v_bt.batch, v_bt.session_type,
        v_eff_from, v_bt.effective_to
      )
      RETURNING id INTO v_target_bt_id;
    END IF;

    IF COALESCE(array_length(v_shift_ids, 1), 0) > 0 THEN
      UPDATE public.lecture_sessions
      SET base_timetable_id = CASE
            WHEN COALESCE(original_date, session_date) >= v_eff_from THEN v_target_bt_id
            ELSE base_timetable_id
          END,
          faculty_id = p_new_faculty_id
      WHERE id = ANY(v_shift_ids);

      GET DIAGNOSTICS v_extra_count = ROW_COUNT;
      v_sess_updated := v_sess_updated + v_extra_count;
    END IF;

    v_bt_updated := v_bt_updated + 1;
  END LOOP;

  -- 3. Update any remaining standalone/unlinked future sessions for this course + old faculty
  UPDATE public.lecture_sessions
  SET faculty_id = p_new_faculty_id
  WHERE course_id = p_course_id
    AND faculty_id = p_old_faculty_id
    AND session_date >= v_eff_from;

  GET DIAGNOSTICS v_extra_count = ROW_COUNT;
  v_sess_updated := v_sess_updated + v_extra_count;

  PERFORM set_config('classcue.shifting_session_ids', '', true);
  PERFORM set_config('classcue.bulk_permanent_shift', 'false', true);
  PERFORM set_config('classcue.suppress_bt_notif', 'false', true);

  -- 4. Remove old faculty from course_faculty after base_timetable updates have completed
  DELETE FROM public.course_faculty
  WHERE course_id = p_course_id
    AND faculty_id = p_old_faculty_id;

  IF v_old_primary THEN
    UPDATE public.course_faculty
    SET is_primary = TRUE
    WHERE course_id = p_course_id
      AND faculty_id = p_new_faculty_id;
  END IF;

  -- 5. Notify cohort students, CRs, and both faculty once
  INSERT INTO public.notifications (user_id, lecture_session_id, title, body, type)
  SELECT DISTINCT p.id, NULL::UUID,
    v_course_code || ' Faculty Updated',
    v_new_name || ' will take over ' || v_course_code || ' (' || v_course_name
      || ') from ' || to_char(v_eff_from, 'DD Mon YYYY') || ' (previously ' || v_old_name || ').'
      || COALESCE(' Note: ' || NULLIF(BTRIM(p_reason), ''), ''),
    'reminder'
  FROM public.profiles p
  WHERE p.is_active IS TRUE
    AND (
      p.id IN (p_old_faculty_id, p_new_faculty_id)
      OR (
        p.role IN ('student', 'cr')
        AND EXISTS (
          SELECT 1 FROM public.course_cohorts cc
          WHERE cc.course_id = p_course_id AND cc.cohort_id = p.cohort_id
        )
      )
    );

  RETURN jsonb_build_object(
    'success', true,
    'course_id', p_course_id,
    'course_code', v_course_code,
    'old_faculty_id', p_old_faculty_id,
    'new_faculty_id', p_new_faculty_id,
    'effective_from', v_eff_from,
    'updated_base_slots', v_bt_updated,
    'updated_sessions', v_sess_updated
  );
END;
$$;

-- ============================================================================
-- 6. CSV PARSING HELPERS + ATOMIC SEMESTER ROLLOVER RPC (Dry-Run + Commit)
-- ============================================================================
CREATE OR REPLACE FUNCTION public.parse_day_of_week(p_raw TEXT)
RETURNS INT
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT CASE LOWER(BTRIM(COALESCE(p_raw, '')))
    WHEN '1' THEN 1 WHEN 'mon' THEN 1 WHEN 'monday' THEN 1
    WHEN '2' THEN 2 WHEN 'tue' THEN 2 WHEN 'tues' THEN 2 WHEN 'tuesday' THEN 2
    WHEN '3' THEN 3 WHEN 'wed' THEN 3 WHEN 'wednesday' THEN 3
    WHEN '4' THEN 4 WHEN 'thu' THEN 4 WHEN 'thur' THEN 4 WHEN 'thurs' THEN 4 WHEN 'thursday' THEN 4
    WHEN '5' THEN 5 WHEN 'fri' THEN 5 WHEN 'friday' THEN 5
    WHEN '6' THEN 6 WHEN 'sat' THEN 6 WHEN 'saturday' THEN 6
    ELSE NULL
  END;
$$;

REVOKE ALL ON FUNCTION public.parse_day_of_week(TEXT) FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.try_parse_time(p_raw TEXT)
RETURNS TIME
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $$
DECLARE
  v_clean TEXT := BTRIM(COALESCE(p_raw, ''));
BEGIN
  IF v_clean !~ '^\d{1,2}:\d{2}(:\d{2})?$' THEN
    RETURN NULL;
  END IF;
  RETURN v_clean::TIME;
EXCEPTION WHEN OTHERS THEN
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.try_parse_time(TEXT) FROM PUBLIC, anon, authenticated;

DROP FUNCTION IF EXISTS public.import_semester_timetable(DATE, DATE, JSONB, BOOLEAN, INT, BOOLEAN);

CREATE OR REPLACE FUNCTION public.import_semester_timetable(
  p_effective_from DATE,
  p_effective_to DATE DEFAULT NULL,
  p_rows JSONB DEFAULT '[]'::jsonb,
  p_replace_existing BOOLEAN DEFAULT TRUE,
  p_generate_days INT DEFAULT 21,
  p_dry_run BOOLEAN DEFAULT TRUE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_today DATE := public.today_ist();
  v_row_count INT;
  v_errors JSONB := '[]'::jsonb;
  v_warnings JSONB := '[]'::jsonb;
  v_parsed JSONB := '[]'::jsonb;
  v_item JSONB;
  v_idx INT;
  v_j INT;
  v_a JSONB;
  v_b JSONB;
  -- Per-row fields
  v_course_code TEXT;
  v_course_name TEXT;
  v_faculty_code TEXT;
  v_room_num TEXT;
  v_day_num INT;
  v_start_time TIME;
  v_end_time TIME;
  v_batch TEXT;
  v_sess_type TEXT;
  v_cohort_raw TEXT;
  v_cohort_tok TEXT;
  v_cohort_id UUID;
  v_cohort_ids UUID[];
  v_faculty_id UUID;
  v_room_id UUID;
  v_row_ok BOOLEAN;
  -- Rollover tracking
  v_affected_cohort_ids UUID[] := ARRAY[]::UUID[];
  v_csv_course_ids UUID[] := ARRAY[]::UUID[];
  v_replaced_bt_ids UUID[] := ARRAY[]::UUID[];
  v_bt public.base_timetable%ROWTYPE;
  v_course_id UUID;
  v_existed BOOLEAN;
  v_new_courses INT := 0;
  v_updated_courses INT := 0;
  v_closed_bt INT := 0;
  v_deleted_bt INT := 0;
  v_deleted_sessions INT := 0;
  v_inserted_bt INT := 0;
  v_generated_sessions INT := 0;
  v_gen_end DATE;
  v_shared_conflict RECORD;
  v_manual_changes INT := 0;
  v_replaced_polls INT := 0;
  v_prev_horizon DATE;
  v_stale TEXT;
BEGIN
  IF public.current_user_role() IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'Only active admins can import a semester timetable.';
  END IF;

  IF p_effective_from IS NULL THEN
    RAISE EXCEPTION 'p_effective_from is required.';
  END IF;

  IF p_effective_from < v_today THEN
    RAISE EXCEPTION 'p_effective_from (%) cannot be in the past.', p_effective_from;
  END IF;

  IF p_effective_to IS NOT NULL AND p_effective_to < p_effective_from THEN
    RAISE EXCEPTION 'p_effective_to (%) must be on or after p_effective_from (%).',
      p_effective_to, p_effective_from;
  END IF;

  IF p_rows IS NULL OR jsonb_typeof(p_rows) <> 'array' THEN
    RAISE EXCEPTION 'p_rows must be a JSON array of timetable rows.';
  END IF;

  v_row_count := jsonb_array_length(p_rows);
  IF v_row_count = 0 THEN
    RAISE EXCEPTION 'Timetable import contains zero rows.';
  END IF;

  IF v_row_count > 200 THEN
    RAISE EXCEPTION 'Timetable import supports at most 200 rows per batch (received %).', v_row_count;
  END IF;

  IF p_generate_days IS NULL OR p_generate_days < 0 OR p_generate_days > 90 THEN
    RAISE EXCEPTION 'p_generate_days must be between 0 and 90.';
  END IF;

  -- ==========================================================================
  -- PHASE 1: Parse and validate every CSV row (collect ALL errors at once)
  -- ==========================================================================
  FOR v_idx IN 0..(v_row_count - 1) LOOP
    v_item := p_rows->v_idx;
    v_row_ok := TRUE;
    v_cohort_ids := ARRAY[]::UUID[];

    v_course_code := UPPER(NULLIF(BTRIM(COALESCE(v_item->>'course_code', '')), ''));
    v_course_name := NULLIF(BTRIM(COALESCE(v_item->>'course_name', '')), '');
    v_faculty_code := UPPER(NULLIF(BTRIM(COALESCE(v_item->>'faculty_code', '')), ''));
    v_room_num := UPPER(NULLIF(BTRIM(COALESCE(v_item->>'room_number', '')), ''));
    v_day_num := public.parse_day_of_week(v_item->>'day');
    v_start_time := public.try_parse_time(v_item->>'start_time');
    v_end_time := public.try_parse_time(v_item->>'end_time');
    v_batch := UPPER(COALESCE(NULLIF(BTRIM(COALESCE(v_item->>'batch', '')), ''), 'ALL'));
    v_sess_type := LOWER(COALESCE(NULLIF(BTRIM(COALESCE(v_item->>'session_type', '')), ''), 'theory'));
    v_cohort_raw := NULLIF(BTRIM(COALESCE(v_item->>'cohort_code', '')), '');

    IF v_course_code IS NULL THEN
      v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': course_code is required.');
      v_row_ok := FALSE;
    END IF;

    IF v_course_name IS NULL THEN
      v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': course_name is required.');
      v_row_ok := FALSE;
    END IF;

    IF v_day_num IS NULL THEN
      v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': invalid day "' || COALESCE(v_item->>'day', '') || '" (use Mon–Sat or 1–6).');
      v_row_ok := FALSE;
    END IF;

    IF v_start_time IS NULL OR v_end_time IS NULL OR v_end_time <= v_start_time THEN
      v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': valid start_time and end_time (with end_time > start_time) are required.');
      v_row_ok := FALSE;
    END IF;

    IF v_batch NOT IN ('ALL', 'B1', 'B2') THEN
      v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': batch must be ALL, B1, or B2.');
      v_row_ok := FALSE;
    END IF;

    IF v_sess_type NOT IN ('theory', 'practical') THEN
      v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': session_type must be theory or practical.');
      v_row_ok := FALSE;
    END IF;

    -- Resolve active faculty_code
    v_faculty_id := NULL;
    IF v_faculty_code IS NULL THEN
      v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': faculty_code is required.');
      v_row_ok := FALSE;
    ELSE
      SELECT id INTO v_faculty_id
      FROM public.profiles
      WHERE role = 'faculty' AND is_active IS TRUE AND UPPER(faculty_code) = v_faculty_code;
      IF NOT FOUND THEN
        v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': active faculty_code "' || v_faculty_code || '" not found.');
        v_row_ok := FALSE;
      END IF;
    END IF;

    -- Resolve room_number
    v_room_id := NULL;
    IF v_room_num IS NULL THEN
      v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': room_number is required.');
      v_row_ok := FALSE;
    ELSE
      SELECT id INTO v_room_id
      FROM public.rooms
      WHERE UPPER(room_number) = v_room_num;
      IF NOT FOUND THEN
        v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': room_number "' || v_room_num || '" not found.');
        v_row_ok := FALSE;
      END IF;
    END IF;

    -- Resolve one or more cohort_codes (semicolon or pipe separated for shared courses)
    IF v_cohort_raw IS NULL THEN
      v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': cohort_code is required.');
      v_row_ok := FALSE;
    ELSE
      FOR v_cohort_tok IN
        SELECT DISTINCT UPPER(BTRIM(tok))
        FROM unnest(regexp_split_to_array(v_cohort_raw, '[;|]+')) AS tok
        WHERE BTRIM(tok) <> ''
      LOOP
        SELECT id INTO v_cohort_id
        FROM public.cohorts
        WHERE is_active IS TRUE AND UPPER(code) = v_cohort_tok;

        IF NOT FOUND THEN
          v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': active cohort_code "' || v_cohort_tok || '" not found.');
          v_row_ok := FALSE;
        ELSE
          v_cohort_ids := array_append(v_cohort_ids, v_cohort_id);
          IF NOT (v_cohort_id = ANY(v_affected_cohort_ids)) THEN
            v_affected_cohort_ids := array_append(v_affected_cohort_ids, v_cohort_id);
          END IF;
        END IF;
      END LOOP;

      IF COALESCE(array_length(v_cohort_ids, 1), 0) = 0 THEN
        v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': no valid cohort_code found.');
        v_row_ok := FALSE;
      END IF;
    END IF;

    IF v_row_ok THEN
      v_parsed := v_parsed || jsonb_build_array(
        jsonb_build_object(
          'row_num', v_idx + 1,
          'course_code', v_course_code,
          'course_name', v_course_name,
          'faculty_id', v_faculty_id,
          'faculty_code', v_faculty_code,
          'room_id', v_room_id,
          'room_number', v_room_num,
          'day_of_week', v_day_num,
          'start_time', to_char(v_start_time, 'HH24:MI:SS'),
          'end_time', to_char(v_end_time, 'HH24:MI:SS'),
          'batch', v_batch,
          'session_type', v_sess_type,
          'cohort_ids', to_jsonb(v_cohort_ids)
        )
      );
    END IF;
  END LOOP;

  -- Check internal overlaps among parsed CSV rows
  IF jsonb_array_length(v_parsed) > 1 THEN
    FOR v_idx IN 0..(jsonb_array_length(v_parsed) - 2) LOOP
      v_a := v_parsed->v_idx;
      FOR v_j IN (v_idx + 1)..(jsonb_array_length(v_parsed) - 1) LOOP
        v_b := v_parsed->v_j;

        IF (v_a->>'day_of_week')::INT = (v_b->>'day_of_week')::INT
           AND (v_a->>'start_time')::TIME < (v_b->>'end_time')::TIME
           AND (v_a->>'end_time')::TIME > (v_b->>'start_time')::TIME THEN

          IF v_a->>'faculty_id' = v_b->>'faculty_id' THEN
            v_errors := v_errors || to_jsonb(
              'Rows ' || (v_a->>'row_num') || ' & ' || (v_b->>'row_num')
              || ': faculty ' || (v_a->>'faculty_code') || ' has overlapping slots.'
            );
          END IF;

          IF v_a->>'room_id' = v_b->>'room_id' THEN
            v_errors := v_errors || to_jsonb(
              'Rows ' || (v_a->>'row_num') || ' & ' || (v_b->>'row_num')
              || ': room ' || (v_a->>'room_number') || ' is double-booked.'
            );
          END IF;

          IF (v_a->>'batch' = 'ALL' OR v_b->>'batch' = 'ALL' OR v_a->>'batch' = v_b->>'batch')
             AND EXISTS (
               SELECT 1
               FROM jsonb_array_elements_text(v_a->'cohort_ids') ca(cid)
               JOIN jsonb_array_elements_text(v_b->'cohort_ids') cb(cid) ON ca.cid = cb.cid
             ) THEN
            v_errors := v_errors || to_jsonb(
              'Rows ' || (v_a->>'row_num') || ' & ' || (v_b->>'row_num')
              || ': cohort/batch overlap between ' || (v_a->>'course_code') || ' and ' || (v_b->>'course_code') || '.'
            );
          END IF;
        END IF;
      END LOOP;
    END LOOP;
  END IF;

  -- Guard against replacing a shared course when only one of its cohorts is in the CSV
  IF p_replace_existing IS TRUE AND COALESCE(array_length(v_affected_cohort_ids, 1), 0) > 0 THEN
    FOR v_shared_conflict IN
      SELECT DISTINCT c.code AS course_code,
             string_agg(DISTINCT co_other.code, ', ' ORDER BY co_other.code) AS missing_cohorts
      FROM public.base_timetable bt
      JOIN public.courses c ON c.id = bt.course_id
      JOIN public.course_cohorts cc_in ON cc_in.course_id = bt.course_id
      JOIN public.course_cohorts cc_out ON cc_out.course_id = bt.course_id
      JOIN public.cohorts co_other ON co_other.id = cc_out.cohort_id
      WHERE (bt.effective_to IS NULL OR bt.effective_to >= p_effective_from)
        AND cc_in.cohort_id = ANY(v_affected_cohort_ids)
        AND NOT (cc_out.cohort_id = ANY(v_affected_cohort_ids))
      GROUP BY c.code
    LOOP
      v_errors := v_errors || to_jsonb(
        'Shared course ' || v_shared_conflict.course_code
        || ' is also taken by cohort(s) not included in this CSV ('
        || v_shared_conflict.missing_cohorts
        || '). Include all cohorts sharing this course before replacing.'
      );
    END LOOP;
  END IF;

  IF jsonb_array_length(v_errors) > 0 THEN
    RETURN jsonb_build_object(
      'valid', false,
      'dry_run', p_dry_run,
      'row_count', v_row_count,
      'errors', v_errors,
      'warnings', v_warnings
    );
  END IF;

  -- ==========================================================================
  -- PHASE 2: Execute inside subtransaction (rolls back cleanly if p_dry_run)
  -- ==========================================================================
  PERFORM pg_advisory_xact_lock(704000, 1);

  BEGIN
    PERFORM set_config('classcue.suppress_bt_notif', 'true', true);
    PERFORM set_config('classcue.bulk_permanent_shift', 'true', true);

    -- 2a. Upsert courses, cohort links, and new faculty assignments
    FOR v_idx IN 0..(jsonb_array_length(v_parsed) - 1) LOOP
      v_item := v_parsed->v_idx;

      SELECT id INTO v_course_id
      FROM public.courses
      WHERE UPPER(code) = v_item->>'course_code';

      v_existed := FOUND;

      IF NOT v_existed THEN
        INSERT INTO public.courses (code, name, is_active)
        VALUES (v_item->>'course_code', v_item->>'course_name', TRUE)
        RETURNING id INTO v_course_id;
        v_new_courses := v_new_courses + 1;
      ELSE
        UPDATE public.courses
        SET name = v_item->>'course_name',
            is_active = TRUE
        WHERE id = v_course_id;
        IF NOT (v_course_id = ANY(v_csv_course_ids)) THEN
          v_updated_courses := v_updated_courses + 1;
        END IF;
      END IF;

      IF NOT (v_course_id = ANY(v_csv_course_ids)) THEN
        v_csv_course_ids := array_append(v_csv_course_ids, v_course_id);
      END IF;

      INSERT INTO public.course_cohorts (course_id, cohort_id)
      SELECT v_course_id, cid::UUID
      FROM jsonb_array_elements_text(v_item->'cohort_ids') AS t(cid)
      ON CONFLICT (course_id, cohort_id) DO NOTHING;

      -- Non-primary here (uq_one_primary_faculty_per_course); a primary is chosen after pruning (2d)
      INSERT INTO public.course_faculty (course_id, faculty_id, is_primary)
      VALUES (v_course_id, (v_item->>'faculty_id')::UUID, FALSE)
      ON CONFLICT (course_id, faculty_id) DO NOTHING;
    END LOOP;

    -- 2b. Close/delete replaced active base_timetable rows & future sessions for affected cohorts
    IF p_replace_existing IS TRUE THEN
      SELECT COALESCE(array_agg(bt.id), ARRAY[]::UUID[])
      INTO v_replaced_bt_ids
      FROM public.base_timetable bt
      WHERE (bt.effective_to IS NULL OR bt.effective_to >= p_effective_from)
        AND EXISTS (
          SELECT 1 FROM public.course_cohorts cc
          WHERE cc.course_id = bt.course_id
            AND cc.cohort_id = ANY(v_affected_cohort_ids)
        );

      IF COALESCE(array_length(v_replaced_bt_ids, 1), 0) > 0 THEN
        SELECT count(*) FILTER (WHERE status <> 'scheduled' OR original_date IS NOT NULL),
               max(session_date)
        INTO v_manual_changes, v_prev_horizon
        FROM public.lecture_sessions
        WHERE base_timetable_id = ANY(v_replaced_bt_ids)
          AND session_date >= p_effective_from;

        SELECT count(*) INTO v_replaced_polls
        FROM public.reschedule_polls rp
        JOIN public.lecture_sessions ls ON ls.id = rp.lecture_session_id
        WHERE ls.base_timetable_id = ANY(v_replaced_bt_ids)
          AND ls.session_date >= p_effective_from;

        DELETE FROM public.poll_votes pv
        USING public.reschedule_polls rp, public.lecture_sessions ls
        WHERE pv.poll_id = rp.id
          AND rp.lecture_session_id = ls.id
          AND ls.base_timetable_id = ANY(v_replaced_bt_ids)
          AND ls.session_date >= p_effective_from;

        DELETE FROM public.lecture_sessions
        WHERE base_timetable_id = ANY(v_replaced_bt_ids)
          AND session_date >= p_effective_from;

        GET DIAGNOSTICS v_deleted_sessions = ROW_COUNT;

        FOR v_bt IN
          SELECT * FROM public.base_timetable
          WHERE id = ANY(v_replaced_bt_ids)
          FOR UPDATE
        LOOP
          IF v_bt.effective_from >= p_effective_from THEN
            -- Unlink any rare session moved earlier than p_effective_from before deleting bt
            UPDATE public.lecture_sessions
            SET base_timetable_id = NULL
            WHERE base_timetable_id = v_bt.id;

            DELETE FROM public.base_timetable WHERE id = v_bt.id;
            v_deleted_bt := v_deleted_bt + 1;
          ELSE
            UPDATE public.base_timetable
            SET effective_to = p_effective_from - 1
            WHERE id = v_bt.id;
            v_closed_bt := v_closed_bt + 1;
          END IF;
        END LOOP;
      END IF;
    END IF;

    -- 2c. Insert new base_timetable slots (runs real overlap triggers against untouched cohorts!)
    FOR v_idx IN 0..(jsonb_array_length(v_parsed) - 1) LOOP
      v_item := v_parsed->v_idx;

      SELECT id INTO v_course_id
      FROM public.courses
      WHERE UPPER(code) = v_item->>'course_code';

      INSERT INTO public.base_timetable (
        course_id, faculty_id, room_id, day_of_week, start_time, end_time,
        batch, session_type, effective_from, effective_to
      ) VALUES (
        v_course_id,
        (v_item->>'faculty_id')::UUID,
        (v_item->>'room_id')::UUID,
        (v_item->>'day_of_week')::INT,
        (v_item->>'start_time')::TIME,
        (v_item->>'end_time')::TIME,
        v_item->>'batch',
        v_item->>'session_type',
        p_effective_from,
        p_effective_to
      );

      v_inserted_bt := v_inserted_bt + 1;
    END LOOP;

    -- 2d. Prune stale course_faculty links for courses explicitly replaced in this CSV
    IF p_replace_existing IS TRUE AND COALESCE(array_length(v_csv_course_ids, 1), 0) > 0 THEN
      DELETE FROM public.course_faculty cf
      WHERE cf.course_id = ANY(v_csv_course_ids)
        AND NOT EXISTS (
          SELECT 1
          FROM public.base_timetable bt
          WHERE bt.course_id = cf.course_id
            AND bt.faculty_id = cf.faculty_id
            AND (bt.effective_to IS NULL OR bt.effective_to >= p_effective_from)
        );
    END IF;

    -- 2d-bis. Every CSV course needs exactly one primary: the faculty teaching it the most hours per week
    UPDATE public.course_faculty cf
    SET is_primary = TRUE
    FROM (
      SELECT DISTINCT ON (bt.course_id) bt.course_id, bt.faculty_id
      FROM public.base_timetable bt
      WHERE bt.course_id = ANY(v_csv_course_ids)
        AND bt.effective_from = p_effective_from
      GROUP BY bt.course_id, bt.faculty_id
      ORDER BY bt.course_id,
               SUM(EXTRACT(EPOCH FROM (bt.end_time - bt.start_time))) DESC,
               bt.faculty_id
    ) pick
    WHERE cf.course_id = pick.course_id
      AND cf.faculty_id = pick.faculty_id
      AND NOT EXISTS (
        SELECT 1 FROM public.course_faculty p2
        WHERE p2.course_id = cf.course_id AND p2.is_primary IS TRUE
      );

    PERFORM set_config('classcue.bulk_permanent_shift', 'false', true);
    PERFORM set_config('classcue.suppress_bt_notif', 'false', true);

    -- 2e. Generate dated lecture sessions (runs in dry-run too, so conflicts surface BEFORE commit)
    IF p_generate_days > 0 THEN
      v_gen_end := LEAST(
        p_effective_from + (p_generate_days - 1),
        COALESCE(p_effective_to, p_effective_from + (p_generate_days - 1))
      );
      v_generated_sessions := public.generate_lecture_sessions(p_effective_from, v_gen_end);
    END IF;

    -- 2f. Notify affected cohorts and instructors once (also exercised by the dry-run)
    INSERT INTO public.notifications (user_id, lecture_session_id, title, body, type)
    SELECT DISTINCT p.id, NULL::UUID,
      'New Timetable Published',
      'A new timetable (' || v_inserted_bt || ' weekly slots) takes effect from '
        || to_char(p_effective_from, 'DD Mon YYYY') || '.',
      'reminder'
    FROM public.profiles p
    WHERE p.is_active IS TRUE
      AND (
        (p.role IN ('student', 'cr') AND p.cohort_id = ANY(v_affected_cohort_ids))
        OR (
          p.role = 'faculty'
          AND EXISTS (
            SELECT 1 FROM jsonb_array_elements(v_parsed) e
            WHERE (e->>'faculty_id')::UUID = p.id
          )
        )
      );

    -- Warnings (informational, never block)
    IF v_manual_changes > 0 THEN
      v_warnings := v_warnings || to_jsonb(
        v_manual_changes || ' upcoming lecture(s) carrying cancellations, reschedules or coverage will be discarded and regenerated.'
      );
    END IF;

    IF v_replaced_polls > 0 THEN
      v_warnings := v_warnings || to_jsonb(
        v_replaced_polls || ' reschedule poll(s) attached to upcoming replaced sessions will also be removed.'
      );
    END IF;

    IF v_prev_horizon IS NOT NULL AND (v_gen_end IS NULL OR v_gen_end < v_prev_horizon) THEN
      v_warnings := v_warnings || to_jsonb(
        'Dated lectures were regenerated only through ' || COALESCE(to_char(v_gen_end, 'DD Mon YYYY'), 'nowhere (p_generate_days = 0)')
        || ', but the previous schedule extended to ' || to_char(v_prev_horizon, 'DD Mon YYYY')
        || '. Generate more sessions to restore that range.'
      );
    END IF;

    IF p_replace_existing IS TRUE THEN
      SELECT string_agg(DISTINCT c.code, ', ' ORDER BY c.code) INTO v_stale
      FROM public.course_cohorts cc
      JOIN public.courses c ON c.id = cc.course_id
      WHERE cc.cohort_id = ANY(v_affected_cohort_ids)
        AND NOT (c.id = ANY(v_csv_course_ids));
      IF v_stale IS NOT NULL THEN
        v_warnings := v_warnings || to_jsonb(
          'Courses still linked to the affected cohorts but absent from this CSV (their slots were closed): ' || v_stale
        );
      END IF;
    END IF;

    -- Dry-run rollback sentinel (preserves computed counters while discarding ALL writes)
    IF p_dry_run IS TRUE THEN
      RAISE EXCEPTION USING ERRCODE = 'P0099', MESSAGE = 'CLASSCUE_DRY_RUN_OK';
    END IF;

  EXCEPTION
    WHEN SQLSTATE 'P0099' THEN
      -- Clean dry-run rollback
      RETURN jsonb_build_object(
        'valid', true,
        'dry_run', true,
        'row_count', v_row_count,
        'affected_cohorts', COALESCE(array_length(v_affected_cohort_ids, 1), 0),
        'new_courses', v_new_courses,
        'existing_courses', v_updated_courses,
        'closed_base_slots', v_closed_bt,
        'deleted_base_slots', v_deleted_bt,
        'deleted_future_sessions', v_deleted_sessions,
        'new_base_slots', v_inserted_bt,
        'generated_sessions', v_generated_sessions,
        'errors', '[]'::jsonb,
        'warnings', v_warnings
      );
    WHEN OTHERS THEN
      IF p_dry_run IS TRUE THEN
        v_errors := v_errors || to_jsonb(SQLERRM);
        RETURN jsonb_build_object(
          'valid', false,
          'dry_run', true,
          'row_count', v_row_count,
          'errors', v_errors,
          'warnings', v_warnings
        );
      ELSE
        RAISE;
      END IF;
  END;

  RETURN jsonb_build_object(
    'valid', true,
    'dry_run', false,
    'row_count', v_row_count,
    'affected_cohorts', COALESCE(array_length(v_affected_cohort_ids, 1), 0),
    'new_courses', v_new_courses,
    'existing_courses', v_updated_courses,
    'closed_base_slots', v_closed_bt,
    'deleted_base_slots', v_deleted_bt,
    'deleted_future_sessions', v_deleted_sessions,
    'new_base_slots', v_inserted_bt,
    'generated_sessions', v_generated_sessions,
    'errors', '[]'::jsonb,
    'warnings', v_warnings
  );
END;
$$;

-- ============================================================================
-- 6b. DEACTIVATED ACCOUNTS MUST BE LOCKED OUT OF THE RPCs TOO
--     RLS already uses current_user_role() (active-only). These functions look the caller up directly in
--     profiles, so a deactivated faculty/CR could still call them. Rewrite each lookup to require is_active.
--     Idempotent (negative lookahead) and fails loudly if a function no longer matches the expected shape.
-- ============================================================================
DO $$
DECLARE
  r RECORD;
  v_def TEXT;
  v_new TEXT;
BEGIN
  FOR r IN
    SELECT p.oid, p.proname
    FROM pg_proc p
    JOIN pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname IN (
        'check_slot_conflicts', 'confirm_poll_option', 'get_available_slots', 'get_poll_results',
        'opt_in_coverage', 'undo_last_lecture_change', 'update_lecture_session', 'withdraw_coverage',
        'current_user_cohort_id', 'current_user_lab_batch'
      )
  LOOP
    v_def := pg_get_functiondef(r.oid);
    v_new := regexp_replace(v_def,
      '(FROM public\.profiles\s+WHERE id = auth\.uid\(\))(?! AND is_active)',
      E'\\1 AND is_active IS TRUE', 'g');
    v_new := regexp_replace(v_new,
      '(FROM public\.profiles p\s+WHERE p\.id = auth\.uid\(\))(?! AND p\.is_active)',
      E'\\1 AND p.is_active IS TRUE', 'g');

    IF v_new !~ 'is_active IS TRUE' THEN
      RAISE EXCEPTION 'Function % no longer has the expected caller-lookup shape; cannot enforce is_active.', r.proname;
    END IF;

    IF v_new <> v_def THEN
      EXECUTE v_new;
    END IF;
  END LOOP;
END
$$;

-- ============================================================================
-- 7. STRICT EXECUTE PRIVILEGES ON NEW CLIENT-CALLABLE RPCS
-- ============================================================================
REVOKE ALL ON FUNCTION public.complete_student_onboarding(TEXT, UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_list_users() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_update_user_profile(UUID, TEXT, UUID, TEXT, TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_manage_cohort(TEXT, UUID, TEXT, TEXT, BOOLEAN, TEXT, INT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.reassign_course_faculty(UUID, UUID, UUID, DATE, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.import_semester_timetable(DATE, DATE, JSONB, BOOLEAN, INT, BOOLEAN) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.complete_student_onboarding(TEXT, UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_users() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_user_profile(UUID, TEXT, UUID, TEXT, TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_manage_cohort(TEXT, UUID, TEXT, TEXT, BOOLEAN, TEXT, INT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.reassign_course_faculty(UUID, UUID, UUID, DATE, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.import_semester_timetable(DATE, DATE, JSONB, BOOLEAN, INT, BOOLEAN) TO authenticated;
