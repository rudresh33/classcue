-- 008_tba_electives_curriculum.sql
-- ClassCue by KYUJUSAN 93 — TBA Faculty, Provisional Semesters, Split Electives,
--                           OB-32 / NEP Curriculum Catalog & Security/Audit Fixes
-- Built on top of 001–007. Complete, idempotent, and safe to re-run on PostgreSQL 16.
--
-- Scope:
--   1. Unassigned ("TBA") faculty (`faculty_id IS NULL`) across base_timetable,
--      base_timetable_history, lecture_sessions, triggers, overlap checks, and RPCs.
--   2. Provisional semesters & ordinance tags on cohorts (`timetable_status`,
--      `timetable_version_label`, `curriculum_tag`) + `admin_manage_cohort()`.
--   3. Split electives (`student_electives` table, RLS, `get_my_elective_options()`,
--      `set_student_electives()`, `admin_set_student_electives()`), Smart Parallel-Elective
--      Overlap Rule, and filtered Student views & notifications.
--   4. Ordinance-agnostic course catalog (`default_semester`, `has_lab`, `curriculum_tag`)
--      with idempotent Goa University M.Sc. Integrated (Data Science) OB-32 catalog seed
--      (43 core courses + 16 electives = 59 courses; zero hardcoded elective count caps).
--   5. High & Medium SQL Audit Fixes (A2, B1, C1, C7, D1, D2, D3, D6, D7, E1, E2).

-- ============================================================================
-- 1. SCHEMA: TBA FACULTY, PROVISIONAL COHORTS, CATALOG COLUMNS & ELECTIVES
-- ============================================================================

-- 1a. Allow unassigned ("TBA") faculty on base_timetable, base_timetable_history, lecture_sessions
ALTER TABLE public.base_timetable
  ALTER COLUMN faculty_id DROP NOT NULL;

ALTER TABLE public.base_timetable_history
  ALTER COLUMN faculty_id DROP NOT NULL;

ALTER TABLE public.lecture_sessions
  ALTER COLUMN faculty_id DROP NOT NULL;

ALTER TABLE public.lecture_sessions
  DROP CONSTRAINT IF EXISTS chk_covering_not_same_as_primary;

ALTER TABLE public.lecture_sessions
  ADD CONSTRAINT chk_covering_not_same_as_primary CHECK (
    covering_faculty_id IS NULL
    OR (faculty_id IS NOT NULL AND covering_faculty_id <> faculty_id)
  );

-- 1b. Provisional semester metadata & curriculum tag on cohorts
ALTER TABLE public.cohorts
  ADD COLUMN IF NOT EXISTS timetable_status TEXT NOT NULL DEFAULT 'official',
  ADD COLUMN IF NOT EXISTS timetable_version_label TEXT,
  ADD COLUMN IF NOT EXISTS curriculum_tag TEXT DEFAULT 'OB-32';

ALTER TABLE public.cohorts
  DROP CONSTRAINT IF EXISTS chk_cohorts_timetable_status;

ALTER TABLE public.cohorts
  ADD CONSTRAINT chk_cohorts_timetable_status CHECK (
    timetable_status IN ('official', 'provisional')
  );

-- 1c. Ordinance-agnostic catalog metadata on courses
ALTER TABLE public.courses
  ADD COLUMN IF NOT EXISTS default_semester INT,
  ADD COLUMN IF NOT EXISTS has_lab BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS curriculum_tag TEXT;

ALTER TABLE public.courses
  DROP CONSTRAINT IF EXISTS chk_courses_default_semester;

ALTER TABLE public.courses
  ADD CONSTRAINT chk_courses_default_semester CHECK (
    default_semester IS NULL OR default_semester BETWEEN 1 AND 12
  );

CREATE INDEX IF NOT EXISTS idx_courses_curriculum_sem
  ON public.courses (curriculum_tag, default_semester);

-- 1d. Split electives per-student enrollment table (RPC-only writes)
CREATE TABLE IF NOT EXISTS public.student_electives (
  student_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  course_id UUID NOT NULL REFERENCES public.courses(id) ON DELETE CASCADE,
  enrolled_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (student_id, course_id)
);

CREATE INDEX IF NOT EXISTS idx_student_electives_course
  ON public.student_electives (course_id, student_id);

REVOKE ALL ON public.student_electives FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.student_electives TO authenticated;

ALTER TABLE public.student_electives ENABLE ROW LEVEL SECURITY;

-- Scoped RLS helper: checks whether a student belongs to the calling CR's own cohort
-- (SECURITY DEFINER avoids RLS recursion/denial on public.profiles without exposing profiles)
CREATE OR REPLACE FUNCTION public.is_student_in_current_cohort(
  p_student_id UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT
    public.current_user_role() = 'cr'
    AND EXISTS (
      SELECT 1
      FROM public.profiles sp
      WHERE sp.id = p_student_id
        AND sp.role = 'student'
        AND sp.cohort_id = public.current_user_cohort_id()
    );
$$;

DROP POLICY IF EXISTS "read_student_electives_scoped" ON public.student_electives;
CREATE POLICY "read_student_electives_scoped" ON public.student_electives
FOR SELECT TO authenticated
USING (
  public.current_user_role() = 'admin'
  OR (
    public.current_user_role() = 'student'
    AND student_id = auth.uid()
  )
  OR (
    public.current_user_role() = 'faculty'
    AND public.is_faculty_assigned_to_course(student_electives.course_id, auth.uid())
  )
  OR (
    public.current_user_role() = 'cr'
    AND public.is_student_in_current_cohort(student_electives.student_id)
    AND EXISTS (
      SELECT 1
      FROM public.course_cohorts cc
      WHERE cc.course_id = student_electives.course_id
        AND cc.cohort_id = public.current_user_cohort_id()
    )
  )
);

-- ============================================================================
-- 2. OB-32 CATALOG SEED (Goa University M.Sc. Integrated Data Science)
--    43 Core Courses (Sem I–X) + 16 Electives (Sem VI, VII, IX) = 59 Courses.
--    Idempotent: preserves existing course UUIDs & already-seeded titles.
-- ============================================================================
INSERT INTO public.courses (code, name, is_elective, is_active, default_semester, has_lab, curriculum_tag)
VALUES
  -- Semester I (Core)
  ('IMC-101', 'Calculus and Differential Equations',                   FALSE, TRUE,  1, FALSE, 'OB-32'),
  ('IMC-102', 'Descriptive Statistics and Probability',                FALSE, TRUE,  1, TRUE,  'OB-32'),
  ('IMC-103', 'Problem Solving and Programming using Python',          FALSE, TRUE,  1, TRUE,  'OB-32'),
  ('IMC-104', 'Digital Electronics and Computer Organization',         FALSE, TRUE,  1, FALSE, 'OB-32'),
  ('IMC-105', 'Communication Skills and Technical Writing',            FALSE, TRUE,  1, FALSE, 'OB-32'),
  ('IMC-106', 'Environmental Studies and Sustainability',              FALSE, TRUE,  1, FALSE, 'OB-32'),
  -- Semester II (Core)
  ('IMC-201', 'Linear Algebra and Matrix Theory',                      FALSE, TRUE,  2, FALSE, 'OB-32'),
  ('IMC-202', 'Probability Distributions and Statistical Inference',   FALSE, TRUE,  2, TRUE,  'OB-32'),
  ('IMC-203', 'Data Structures and Algorithms',                        FALSE, TRUE,  2, TRUE,  'OB-32'),
  ('IMC-204', 'Database Management Systems',                           FALSE, TRUE,  2, TRUE,  'OB-32'),
  ('IMC-205', 'Discrete Mathematics and Graph Theory',                 FALSE, TRUE,  2, FALSE, 'OB-32'),
  ('IMC-206', 'Operating Systems Concepts',                            FALSE, TRUE,  2, TRUE,  'OB-32'),
  -- Semester III (Core)
  ('IMC-301', 'Multivariate Calculus and Optimization',                FALSE, TRUE,  3, FALSE, 'OB-32'),
  ('IMC-302', 'Regression Analysis and Experimental Design',           FALSE, TRUE,  3, TRUE,  'OB-32'),
  ('IMC-303', 'Object-Oriented Programming and Software Engineering',  FALSE, TRUE,  3, TRUE,  'OB-32'),
  ('IMC-304', 'Data Wrangling and Exploratory Data Analysis',          FALSE, TRUE,  3, TRUE,  'OB-32'),
  ('IMC-305', 'Computer Networks and Web Technologies',                FALSE, TRUE,  3, TRUE,  'OB-32'),
  ('IMC-306', 'Microeconomics and Quantitative Business Foundations',  FALSE, TRUE,  3, FALSE, 'OB-32'),
  -- Semester IV (Core)
  ('IMC-401', 'Foundations of Machine Learning',                       FALSE, TRUE,  4, TRUE,  'OB-32'),
  ('IMC-402', 'Time Series Analysis and Forecasting',                  FALSE, TRUE,  4, TRUE,  'OB-32'),
  ('IMC-403', 'Design and Analysis of Algorithms',                     FALSE, TRUE,  4, TRUE,  'OB-32'),
  ('IMC-404', 'Data Visualization and Storytelling',                   FALSE, TRUE,  4, TRUE,  'OB-32'),
  ('IMC-405', 'NoSQL and Distributed Databases',                       FALSE, TRUE,  4, TRUE,  'OB-32'),
  ('IMC-406', 'Data Ethics, Governance and Privacy',                   FALSE, TRUE,  4, FALSE, 'OB-32'),
  -- Semester V (Core)
  ('IMC-501', 'Statistical Learning and Modelling',                    FALSE, TRUE,  5, TRUE,  'OB-32'),
  ('IMC-502', 'Big Data Engineering and Hadoop Ecosystem',             FALSE, TRUE,  5, TRUE,  'OB-32'),
  ('IMC-503', 'Natural Language Processing Fundamentals',              FALSE, TRUE,  5, TRUE,  'OB-32'),
  ('IMC-504', 'Operations Research and Decision Modelling',            FALSE, TRUE,  5, FALSE, 'OB-32'),
  ('IMC-505', 'Business Intelligence and Analytics',                   FALSE, TRUE,  5, TRUE,  'OB-32'),
  ('IMC-506', 'Mini Project and Seminar',                              FALSE, TRUE,  5, TRUE,  'OB-32'),
  -- Semester VI (Core)
  ('IMC-601', 'Applied Machine Learning and Model Deployment',         FALSE, TRUE,  6, TRUE,  'OB-32'),
  ('IMC-602', 'Data Warehousing and ETL Pipelines',                    FALSE, TRUE,  6, TRUE,  'OB-32'),
  ('IMC-651', 'Undergraduate Capstone Project',                        FALSE, TRUE,  6, TRUE,  'OB-32'),
  ('IMC-652', 'Summer Industrial Internship / Field Study',            FALSE, TRUE,  6, FALSE, 'OB-32'),
  -- Semester VII (Core — matches seed.sql titles)
  ('IMC-701', 'AI - Search Methods and Problem Solving',               FALSE, TRUE,  7, TRUE,  'OB-32'),
  ('IMC-702', 'Research Methodology and IP',                           FALSE, TRUE,  7, FALSE, 'OB-32'),
  ('IMC-703', 'Deep Learning',                                         FALSE, TRUE,  7, TRUE,  'OB-32'),
  ('IMC-704', 'Design Thinking for Data Driven App Development',       FALSE, TRUE,  7, FALSE, 'OB-32'),
  -- Semester VIII (Core)
  ('IMC-801', 'Big Data Analytics and Distributed Computing',          FALSE, TRUE,  8, TRUE,  'OB-32'),
  ('IMC-802', 'Advanced Natural Language Processing and LLMs',         FALSE, TRUE,  8, TRUE,  'OB-32'),
  ('IMC-803', 'MLOps and Production Data Systems',                     FALSE, TRUE,  8, TRUE,  'OB-32'),
  -- Semester X (Core)
  ('IMC-1051', 'Major Dissertation / Industry Research Project',       FALSE, TRUE, 10, FALSE, 'OB-32'),
  ('IMC-1052', 'Dissertation Viva-Voce and Research Seminar',          FALSE, TRUE, 10, FALSE, 'OB-32'),
  -- Electives: Semester VI (2)
  ('IMC-610', 'Computer Vision and Image Analytics',                   TRUE,  TRUE,  6, TRUE,  'OB-32'),
  ('IMC-611', 'Cloud Computing',                                       TRUE,  TRUE,  6, TRUE,  'OB-32'),
  -- Electives: Semester VII (8)
  ('IMC-710', 'Reinforcement Learning',                                TRUE,  TRUE,  7, TRUE,  'OB-32'),
  ('IMC-711', 'Bayesian Data Analysis',                                TRUE,  TRUE,  7, TRUE,  'OB-32'),
  ('IMC-712', 'Spatial Data Science and GIS Analytics',                TRUE,  TRUE,  7, TRUE,  'OB-32'),
  ('IMC-713', 'Financial Analytics and Quantitative Risk',             TRUE,  TRUE,  7, FALSE, 'OB-32'),
  ('IMC-714', 'Healthcare and Bioinformatics Analytics',               TRUE,  TRUE,  7, TRUE,  'OB-32'),
  ('IMC-715', 'Recommender Systems and Web Mining',                    TRUE,  TRUE,  7, TRUE,  'OB-32'),
  ('IMC-716', 'Internet of Things (IoT)',                              TRUE,  TRUE,  7, TRUE,  'OB-32'),
  ('IMC-717', 'Numerical Methods',                                     TRUE,  TRUE,  7, FALSE, 'OB-32'),
  -- Electives: Semester IX (6)
  ('IMC-910', 'Causal Inference and Econometrics',                     TRUE,  TRUE,  9, FALSE, 'OB-32'),
  ('IMC-911', 'Sequential Decision Making',                            TRUE,  TRUE,  9, FALSE, 'OB-32'),
  ('IMC-912', 'Graph Neural Networks and Network Science',             TRUE,  TRUE,  9, TRUE,  'OB-32'),
  ('IMC-913', 'Generative AI and Foundation Models',                   TRUE,  TRUE,  9, TRUE,  'OB-32'),
  ('IMC-914', 'Explainable and Responsible AI',                        TRUE,  TRUE,  9, FALSE, 'OB-32'),
  ('IMC-915', 'High Performance and Edge Computing',                   TRUE,  TRUE,  9, TRUE,  'OB-32')
ON CONFLICT (code) DO UPDATE
SET name             = COALESCE(NULLIF(BTRIM(public.courses.name), ''), EXCLUDED.name),
    is_elective      = EXCLUDED.is_elective,
    default_semester = EXCLUDED.default_semester,
    has_lab          = EXCLUDED.has_lab,
    curriculum_tag   = EXCLUDED.curriculum_tag;

-- ============================================================================
-- 3. ELECTIVE VISIBILITY & SMART PARALLEL-ELECTIVE OVERLAP HELPERS
-- ============================================================================

-- Determines whether a student in p_cohort_id should see p_course_id:
--   * Must be linked to p_cohort_id in course_cohorts.
--   * Core courses (is_elective = FALSE) ALWAYS show.
--   * Electives (is_elective = TRUE) filter to enrolled electives once the student
--     has at least 1 active elective enrolled for their cohort, and show ALL cohort
--     electives when the student has 0 selections for their cohort.
CREATE OR REPLACE FUNCTION public.student_can_view_course(
  p_student_id UUID,
  p_cohort_id UUID,
  p_course_id UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_is_elective BOOLEAN;
BEGIN
  IF p_student_id IS NULL OR p_cohort_id IS NULL OR p_course_id IS NULL THEN
    RETURN FALSE;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.course_cohorts cc
    WHERE cc.course_id = p_course_id
      AND cc.cohort_id = p_cohort_id
  ) THEN
    RETURN FALSE;
  END IF;

  SELECT COALESCE(c.is_elective, FALSE)
  INTO v_is_elective
  FROM public.courses c
  WHERE c.id = p_course_id;

  IF NOT COALESCE(v_is_elective, FALSE) THEN
    RETURN TRUE;
  END IF;

  -- If the student has picked at least one active elective in their cohort, filter strictly
  IF EXISTS (
    SELECT 1
    FROM public.student_electives se
    JOIN public.course_cohorts cc_se ON cc_se.course_id = se.course_id
    JOIN public.courses c_se ON c_se.id = se.course_id
    WHERE se.student_id = p_student_id
      AND cc_se.cohort_id = p_cohort_id
      AND c_se.is_elective IS TRUE
      AND c_se.is_active IS TRUE
  ) THEN
    RETURN EXISTS (
      SELECT 1
      FROM public.student_electives se
      WHERE se.student_id = p_student_id
        AND se.course_id = p_course_id
    );
  END IF;

  -- 0 selections for this cohort => show all cohort electives so timetable is never blank
  RETURN TRUE;
END;
$$;

-- Scoped RLS wrapper: only ever inspects auth.uid() (prevents cross-student elective probing)
CREATE OR REPLACE FUNCTION public.current_student_can_view_course(
  p_course_id UUID
)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT public.student_can_view_course(
    auth.uid(),
    public.current_user_cohort_id(),
    p_course_id
  );
$$;

-- Smart Parallel-Elective Overlap Rule (internal helper, revoked from clients):
--   * Non-overlapping batches (e.g. B1 vs B2) => FALSE (no conflict).
--   * Courses sharing no cohort => FALSE (no conflict).
--   * Same course overlapping itself => TRUE (conflict).
--   * Core vs Core, or Core vs Elective in shared cohort => TRUE (conflict).
--   * Two DIFFERENT electives in shared cohort => FALSE (ALLOWED in parallel)
--     UNLESS at least one active student matching both batches is enrolled in BOTH.
CREATE OR REPLACE FUNCTION public.courses_conflict_for_cohort(
  p_course_a UUID,
  p_course_b UUID,
  p_batch_a TEXT DEFAULT 'ALL',
  p_batch_b TEXT DEFAULT 'ALL'
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_a_elective BOOLEAN;
  v_b_elective BOOLEAN;
BEGIN
  IF p_course_a IS NULL OR p_course_b IS NULL THEN
    RETURN FALSE;
  END IF;

  IF NOT (p_batch_a = 'ALL' OR p_batch_b = 'ALL' OR p_batch_a = p_batch_b) THEN
    RETURN FALSE;
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.course_cohorts cc_a
    JOIN public.course_cohorts cc_b ON cc_b.cohort_id = cc_a.cohort_id
    WHERE cc_a.course_id = p_course_a
      AND cc_b.course_id = p_course_b
  ) THEN
    RETURN FALSE;
  END IF;

  IF p_course_a = p_course_b THEN
    RETURN TRUE;
  END IF;

  SELECT COALESCE(is_elective, FALSE) INTO v_a_elective FROM public.courses WHERE id = p_course_a;
  SELECT COALESCE(is_elective, FALSE) INTO v_b_elective FROM public.courses WHERE id = p_course_b;

  IF NOT (COALESCE(v_a_elective, FALSE) AND COALESCE(v_b_elective, FALSE)) THEN
    RETURN TRUE;
  END IF;

  RETURN EXISTS (
    SELECT 1
    FROM public.student_electives se_a
    JOIN public.student_electives se_b
      ON se_b.student_id = se_a.student_id
    JOIN public.profiles p
      ON p.id = se_a.student_id
    WHERE se_a.course_id = p_course_a
      AND se_b.course_id = p_course_b
      AND p.is_active IS TRUE
      AND p.role = 'student'
      AND (p_batch_a = 'ALL' OR p.lab_batch = p_batch_a)
      AND (p_batch_b = 'ALL' OR p.lab_batch = p_batch_b)
      AND EXISTS (
        SELECT 1
        FROM public.course_cohorts cc_a
        JOIN public.course_cohorts cc_b ON cc_b.cohort_id = cc_a.cohort_id
        WHERE cc_a.course_id = p_course_a
          AND cc_b.course_id = p_course_b
          AND cc_a.cohort_id = p.cohort_id
      )
  );
END;
$$;

-- ============================================================================
-- 4. RLS POLICIES & PROFILE GUARD HARDENING (Audit A2 + Split Electives + TBA)
-- ============================================================================

-- Defense-in-depth: also protect is_active in guard_profile_privileged_fields
CREATE OR REPLACE FUNCTION public.guard_profile_privileged_fields()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NOT NULL AND public.current_user_role() IS DISTINCT FROM 'admin' THEN
    IF NEW.id IS DISTINCT FROM OLD.id
       OR NEW.email IS DISTINCT FROM OLD.email
       OR NEW.role IS DISTINCT FROM OLD.role
       OR NEW.cohort_id IS DISTINCT FROM OLD.cohort_id
       OR NEW.lab_batch IS DISTINCT FROM OLD.lab_batch
       OR NEW.faculty_type IS DISTINCT FROM OLD.faculty_type
       OR NEW.faculty_code IS DISTINCT FROM OLD.faculty_code
       OR NEW.is_active IS DISTINCT FROM OLD.is_active THEN
      RAISE EXCEPTION 'Insufficient privileges to modify protected profile fields.';
    END IF;
  END IF;

  IF OLD.role = 'faculty' AND NEW.role IS DISTINCT FROM 'faculty' THEN
    IF EXISTS (SELECT 1 FROM public.course_faculty WHERE faculty_id = OLD.id)
       OR EXISTS (SELECT 1 FROM public.base_timetable WHERE faculty_id = OLD.id)
       OR EXISTS (SELECT 1 FROM public.lecture_sessions WHERE faculty_id = OLD.id OR covering_faculty_id = OLD.id) THEN
      RAISE EXCEPTION 'Cannot change role away from faculty while profile is still assigned to courses or lectures.';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

-- Audit A2 (HIGH): Block deactivated users from writing to profiles or notifications
-- (read_own_profile_or_admin stays readable so Flutter can detect is_active = false and sign out)
DROP POLICY IF EXISTS "update_own_safe_profile" ON public.profiles;
CREATE POLICY "update_own_safe_profile" ON public.profiles
FOR UPDATE TO authenticated
USING (id = auth.uid() AND is_active IS TRUE)
WITH CHECK (id = auth.uid() AND is_active IS TRUE);

DROP POLICY IF EXISTS "mark_own_notifications_read" ON public.notifications;
CREATE POLICY "mark_own_notifications_read" ON public.notifications
FOR UPDATE TO authenticated
USING (
  user_id = auth.uid()
  AND public.current_user_role() IS NOT NULL
)
WITH CHECK (
  user_id = auth.uid()
  AND public.current_user_role() IS NOT NULL
);

-- Filtered Student View on lecture_sessions (Electives + Covered + TBA Open-Slot Guard)
DROP POLICY IF EXISTS "read_sessions_scoped" ON public.lecture_sessions;
CREATE POLICY "read_sessions_scoped" ON public.lecture_sessions
FOR SELECT TO authenticated
USING (
  public.current_user_role() = 'admin'
  OR (
    public.current_user_role() = 'faculty'
    AND (
      faculty_id = auth.uid()
      OR covering_faculty_id = auth.uid()
      OR (
        is_open_for_coverage IS TRUE
        AND faculty_id IS NOT NULL
        AND public.can_faculty_cover_session(lecture_sessions.course_id, auth.uid())
      )
    )
  )
  OR (
    public.current_user_role() = 'cr'
    AND EXISTS (
      SELECT 1 FROM public.course_cohorts cc
      WHERE cc.course_id IN (
        lecture_sessions.course_id,
        COALESCE(lecture_sessions.covering_course_id, lecture_sessions.course_id)
      )
        AND cc.cohort_id = public.current_user_cohort_id()
    )
  )
  OR (
    public.current_user_role() = 'student'
    AND (
      lecture_sessions.batch = 'ALL'
      OR lecture_sessions.batch = public.current_user_lab_batch()
    )
    AND (
      public.current_student_can_view_course(lecture_sessions.course_id)
      OR (
        lecture_sessions.covering_course_id IS NOT NULL
        AND public.current_student_can_view_course(lecture_sessions.covering_course_id)
      )
    )
  )
);

-- Filtered Student View on base_timetable & base_timetable_history
DROP POLICY IF EXISTS "read_base_timetable_scoped" ON public.base_timetable;
CREATE POLICY "read_base_timetable_scoped" ON public.base_timetable
FOR SELECT TO authenticated
USING (
  public.current_user_role() = 'admin'
  OR (public.current_user_role() = 'faculty' AND faculty_id = auth.uid())
  OR (
    public.current_user_role() = 'cr'
    AND EXISTS (
      SELECT 1 FROM public.course_cohorts cc
      WHERE cc.course_id = base_timetable.course_id
        AND cc.cohort_id = public.current_user_cohort_id()
    )
  )
  OR (
    public.current_user_role() = 'student'
    AND (
      base_timetable.batch = 'ALL'
      OR base_timetable.batch = public.current_user_lab_batch()
    )
    AND public.current_student_can_view_course(base_timetable.course_id)
  )
);

DROP POLICY IF EXISTS "read_base_timetable_history_scoped" ON public.base_timetable_history;
CREATE POLICY "read_base_timetable_history_scoped" ON public.base_timetable_history
FOR SELECT TO authenticated
USING (
  public.current_user_role() = 'admin'
  OR (
    public.current_user_role() = 'faculty'
    AND (
      faculty_id = auth.uid()
      OR public.is_faculty_assigned_to_course(course_id, auth.uid())
    )
  )
  OR (
    public.current_user_role() = 'cr'
    AND EXISTS (
      SELECT 1 FROM public.course_cohorts cc
      WHERE cc.course_id = base_timetable_history.course_id
        AND cc.cohort_id = public.current_user_cohort_id()
    )
  )
  OR (
    public.current_user_role() = 'student'
    AND (
      base_timetable_history.batch = 'ALL'
      OR base_timetable_history.batch = public.current_user_lab_batch()
    )
    AND public.current_student_can_view_course(base_timetable_history.course_id)
  )
);

-- Keep poll_votes aligned with student elective visibility
DROP POLICY IF EXISTS "cohort_student_cr_insert_vote" ON public.poll_votes;
CREATE POLICY "cohort_student_cr_insert_vote" ON public.poll_votes
FOR INSERT TO authenticated
WITH CHECK (
  student_id = auth.uid()
  AND public.current_user_role() IN ('student', 'cr')
  AND EXISTS (
    SELECT 1
    FROM public.reschedule_polls rp
    JOIN public.poll_options po ON po.poll_id = rp.id AND po.id = poll_votes.option_id
    JOIN public.lecture_sessions ls ON ls.id = rp.lecture_session_id
    WHERE rp.id = poll_votes.poll_id
      AND rp.status = 'open'
      AND rp.closes_at > NOW()
      AND (
        (
          public.current_user_role() = 'cr'
          AND EXISTS (
            SELECT 1 FROM public.course_cohorts cc
            WHERE cc.course_id = ls.course_id
              AND cc.cohort_id = public.current_user_cohort_id()
          )
        )
        OR (
          public.current_user_role() = 'student'
          AND (ls.batch = 'ALL' OR ls.batch = public.current_user_lab_batch())
          AND public.current_student_can_view_course(ls.course_id)
        )
      )
  )
);

DROP POLICY IF EXISTS "cohort_student_cr_update_vote" ON public.poll_votes;
CREATE POLICY "cohort_student_cr_update_vote" ON public.poll_votes
FOR UPDATE TO authenticated
USING (
  student_id = auth.uid()
  AND public.current_user_role() IN ('student', 'cr')
  AND EXISTS (
    SELECT 1
    FROM public.reschedule_polls rp
    WHERE rp.id = poll_votes.poll_id
      AND rp.status = 'open'
      AND rp.closes_at > NOW()
  )
)
WITH CHECK (
  student_id = auth.uid()
  AND public.current_user_role() IN ('student', 'cr')
  AND EXISTS (
    SELECT 1
    FROM public.reschedule_polls rp
    JOIN public.poll_options po ON po.poll_id = rp.id AND po.id = poll_votes.option_id
    JOIN public.lecture_sessions ls ON ls.id = rp.lecture_session_id
    WHERE rp.id = poll_votes.poll_id
      AND rp.status = 'open'
      AND rp.closes_at > NOW()
      AND (
        (
          public.current_user_role() = 'cr'
          AND EXISTS (
            SELECT 1 FROM public.course_cohorts cc
            WHERE cc.course_id = ls.course_id
              AND cc.cohort_id = public.current_user_cohort_id()
          )
        )
        OR (
          public.current_user_role() = 'student'
          AND (ls.batch = 'ALL' OR ls.batch = public.current_user_lab_batch())
          AND public.current_student_can_view_course(ls.course_id)
        )
      )
  )
);

-- ============================================================================
-- 5. TRIGGERS: TBA-SAFE ROLE, OVERLAP (WITH PARALLEL ELECTIVES) & NOTIFICATIONS
-- ============================================================================

-- 5a. enforce_faculty_role(): allows faculty_id IS NULL (TBA) on base_timetable & lecture_sessions
CREATE OR REPLACE FUNCTION public.enforce_faculty_role()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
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
      IF NEW.faculty_id IS NULL THEN
        RAISE EXCEPTION 'Cannot assign covering faculty to a TBA (unassigned faculty) session.';
      END IF;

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

-- 5b. enforce_base_timetable_no_overlap(): TBA-safe + Smart Parallel-Elective Rule
CREATE OR REPLACE FUNCTION public.enforce_base_timetable_no_overlap()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_updating_session_id UUID := NULLIF(current_setting('classcue.updating_session_id', true), '')::UUID;
  v_shifting_ids UUID[];
  v_shifting_raw TEXT := NULLIF(current_setting('classcue.shifting_session_ids', true), '');
BEGIN
  PERFORM pg_advisory_xact_lock(704000, 1);

  IF v_shifting_raw IS NOT NULL THEN
    v_shifting_ids := string_to_array(v_shifting_raw, ',')::UUID[];
  ELSE
    v_shifting_ids := ARRAY[]::UUID[];
  END IF;

  -- A1. Recurring faculty overlap (skip when target faculty is NULL / TBA)
  IF NEW.faculty_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.base_timetable bt
    WHERE bt.id IS DISTINCT FROM NEW.id
      AND bt.faculty_id = NEW.faculty_id
      AND bt.day_of_week = NEW.day_of_week
      AND bt.start_time < NEW.end_time
      AND bt.end_time > NEW.start_time
      AND daterange(bt.effective_from, COALESCE(bt.effective_to, 'infinity'::DATE), '[]')
          && daterange(NEW.effective_from, COALESCE(NEW.effective_to, 'infinity'::DATE), '[]')
  ) THEN
    RAISE EXCEPTION 'Base timetable conflict: faculty already has an overlapping recurring lecture.';
  END IF;

  -- A2. Recurring room overlap (always enforced)
  IF EXISTS (
    SELECT 1 FROM public.base_timetable bt
    WHERE bt.id IS DISTINCT FROM NEW.id
      AND bt.room_id = NEW.room_id
      AND bt.day_of_week = NEW.day_of_week
      AND bt.start_time < NEW.end_time
      AND bt.end_time > NEW.start_time
      AND daterange(bt.effective_from, COALESCE(bt.effective_to, 'infinity'::DATE), '[]')
          && daterange(NEW.effective_from, COALESCE(NEW.effective_to, 'infinity'::DATE), '[]')
  ) THEN
    RAISE EXCEPTION 'Base timetable conflict: room is already booked for an overlapping recurring lecture.';
  END IF;

  -- A3. Recurring cohort + batch overlap (Smart Parallel-Elective Overlap Rule)
  IF EXISTS (
    SELECT 1
    FROM public.base_timetable bt
    WHERE bt.id IS DISTINCT FROM NEW.id
      AND bt.day_of_week = NEW.day_of_week
      AND bt.start_time < NEW.end_time
      AND bt.end_time > NEW.start_time
      AND (bt.batch = 'ALL' OR NEW.batch = 'ALL' OR bt.batch = NEW.batch)
      AND daterange(bt.effective_from, COALESCE(bt.effective_to, 'infinity'::DATE), '[]')
          && daterange(NEW.effective_from, COALESCE(NEW.effective_to, 'infinity'::DATE), '[]')
      AND public.courses_conflict_for_cohort(bt.course_id, NEW.course_id, bt.batch, NEW.batch)
  ) THEN
    RAISE EXCEPTION 'Base timetable conflict: cohort/batch already has an overlapping recurring lecture.';
  END IF;

  -- B1. Dated session faculty overlap (skip when target faculty is NULL / TBA)
  IF NEW.faculty_id IS NOT NULL AND EXISTS (
    SELECT 1 FROM public.lecture_sessions ls
    WHERE ls.status IN ('scheduled', 'rescheduled', 'covered')
      AND ls.base_timetable_id IS DISTINCT FROM NEW.id
      AND (v_updating_session_id IS NULL OR ls.id <> v_updating_session_id)
      AND NOT (ls.id = ANY(v_shifting_ids))
      AND EXTRACT(ISODOW FROM ls.session_date)::INT = NEW.day_of_week
      AND ls.session_date >= NEW.effective_from
      AND (NEW.effective_to IS NULL OR ls.session_date <= NEW.effective_to)
      AND COALESCE(ls.covering_faculty_id, ls.faculty_id) = NEW.faculty_id
      AND ls.start_time < NEW.end_time
      AND ls.end_time > NEW.start_time
  ) THEN
    RAISE EXCEPTION 'Base timetable conflict: faculty already has an overlapping dated lecture session in this range.';
  END IF;

  -- B2. Dated session room overlap (always enforced)
  IF EXISTS (
    SELECT 1 FROM public.lecture_sessions ls
    WHERE ls.status IN ('scheduled', 'rescheduled', 'covered')
      AND ls.base_timetable_id IS DISTINCT FROM NEW.id
      AND (v_updating_session_id IS NULL OR ls.id <> v_updating_session_id)
      AND NOT (ls.id = ANY(v_shifting_ids))
      AND EXTRACT(ISODOW FROM ls.session_date)::INT = NEW.day_of_week
      AND ls.session_date >= NEW.effective_from
      AND (NEW.effective_to IS NULL OR ls.session_date <= NEW.effective_to)
      AND ls.room_id = NEW.room_id
      AND ls.start_time < NEW.end_time
      AND ls.end_time > NEW.start_time
  ) THEN
    RAISE EXCEPTION 'Base timetable conflict: room is already occupied by a dated lecture session in this range.';
  END IF;

  -- B3. Dated session cohort + batch overlap (Smart Parallel-Elective Overlap Rule)
  IF EXISTS (
    SELECT 1
    FROM public.lecture_sessions ls
    WHERE ls.status IN ('scheduled', 'rescheduled', 'covered')
      AND ls.base_timetable_id IS DISTINCT FROM NEW.id
      AND (v_updating_session_id IS NULL OR ls.id <> v_updating_session_id)
      AND NOT (ls.id = ANY(v_shifting_ids))
      AND EXTRACT(ISODOW FROM ls.session_date)::INT = NEW.day_of_week
      AND ls.session_date >= NEW.effective_from
      AND (NEW.effective_to IS NULL OR ls.session_date <= NEW.effective_to)
      AND ls.start_time < NEW.end_time
      AND ls.end_time > NEW.start_time
      AND (ls.batch = 'ALL' OR NEW.batch = 'ALL' OR ls.batch = NEW.batch)
      AND public.courses_conflict_for_cohort(
        COALESCE(ls.covering_course_id, ls.course_id),
        NEW.course_id,
        ls.batch,
        NEW.batch
      )
  ) THEN
    RAISE EXCEPTION 'Base timetable conflict: cohort/batch already has an overlapping dated lecture session in this range.';
  END IF;

  RETURN NEW;
END;
$$;

-- 5c. enforce_lecture_session_no_overlap(): TBA-safe + Smart Parallel-Elective Rule
CREATE OR REPLACE FUNCTION public.enforce_lecture_session_no_overlap()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_dow INT;
  v_effective_faculty UUID;
  v_effective_course UUID;
  v_own_bt UUID;
  v_deleting_bt_id UUID := NULLIF(current_setting('classcue.deleting_bt_id', true), '')::UUID;
BEGIN
  IF NEW.status NOT IN ('scheduled', 'rescheduled', 'covered') THEN
    RETURN NEW;
  END IF;

  PERFORM pg_advisory_xact_lock(704000, 1);

  v_dow := EXTRACT(ISODOW FROM NEW.session_date)::INT;
  v_effective_faculty := COALESCE(NEW.covering_faculty_id, NEW.faculty_id);
  v_effective_course := COALESCE(NEW.covering_course_id, NEW.course_id);

  -- Own-series guard from 006 v1.1
  v_own_bt := CASE
    WHEN NEW.original_date IS NULL OR NEW.change_scope = 'permanent' THEN NEW.base_timetable_id
    ELSE NULL
  END;

  -- 1. Effective faculty overlap (skip when effective faculty is NULL / TBA)
  IF v_effective_faculty IS NOT NULL AND (
    EXISTS (
      SELECT 1 FROM public.lecture_sessions ls
      WHERE ls.id IS DISTINCT FROM NEW.id
        AND ls.session_date = NEW.session_date
        AND ls.status IN ('scheduled', 'rescheduled', 'covered')
        AND COALESCE(ls.covering_faculty_id, ls.faculty_id) = v_effective_faculty
        AND ls.start_time < NEW.end_time
        AND ls.end_time > NEW.start_time
    ) OR EXISTS (
      SELECT 1 FROM public.base_timetable bt
      WHERE (v_own_bt IS NULL OR bt.id <> v_own_bt)
        AND (v_deleting_bt_id IS NULL OR bt.id <> v_deleting_bt_id)
        AND bt.faculty_id = v_effective_faculty
        AND bt.day_of_week = v_dow
        AND bt.effective_from <= NEW.session_date
        AND (bt.effective_to IS NULL OR bt.effective_to >= NEW.session_date)
        AND bt.start_time < NEW.end_time
        AND bt.end_time > NEW.start_time
        AND NOT EXISTS (
          SELECT 1 FROM public.lecture_sessions ls_mat
          WHERE ls_mat.base_timetable_id = bt.id
            AND (ls_mat.session_date = NEW.session_date OR ls_mat.original_date = NEW.session_date)
        )
    )
  ) THEN
    RAISE EXCEPTION 'Slot conflict: instructor already has an overlapping lecture on % (% - %).',
      NEW.session_date, to_char(NEW.start_time, 'HH24:MI'), to_char(NEW.end_time, 'HH24:MI');
  END IF;

  -- 2. Room overlap (always enforced)
  IF EXISTS (
    SELECT 1 FROM public.lecture_sessions ls
    WHERE ls.id IS DISTINCT FROM NEW.id
      AND ls.session_date = NEW.session_date
      AND ls.status IN ('scheduled', 'rescheduled', 'covered')
      AND ls.room_id = NEW.room_id
      AND ls.start_time < NEW.end_time
      AND ls.end_time > NEW.start_time
  ) OR EXISTS (
    SELECT 1 FROM public.base_timetable bt
    WHERE (v_own_bt IS NULL OR bt.id <> v_own_bt)
      AND (v_deleting_bt_id IS NULL OR bt.id <> v_deleting_bt_id)
      AND bt.room_id = NEW.room_id
      AND bt.day_of_week = v_dow
      AND bt.effective_from <= NEW.session_date
      AND (bt.effective_to IS NULL OR bt.effective_to >= NEW.session_date)
      AND bt.start_time < NEW.end_time
      AND bt.end_time > NEW.start_time
      AND NOT EXISTS (
        SELECT 1 FROM public.lecture_sessions ls_mat
        WHERE ls_mat.base_timetable_id = bt.id
          AND (ls_mat.session_date = NEW.session_date OR ls_mat.original_date = NEW.session_date)
      )
  ) THEN
    RAISE EXCEPTION 'Slot conflict: selected room is already occupied on % (% - %).',
      NEW.session_date, to_char(NEW.start_time, 'HH24:MI'), to_char(NEW.end_time, 'HH24:MI');
  END IF;

  -- 3. Cohort + batch overlap (Smart Parallel-Elective Overlap Rule)
  IF EXISTS (
    SELECT 1
    FROM public.lecture_sessions ls
    WHERE ls.id IS DISTINCT FROM NEW.id
      AND ls.session_date = NEW.session_date
      AND ls.status IN ('scheduled', 'rescheduled', 'covered')
      AND ls.start_time < NEW.end_time
      AND ls.end_time > NEW.start_time
      AND (ls.batch = 'ALL' OR NEW.batch = 'ALL' OR ls.batch = NEW.batch)
      AND public.courses_conflict_for_cohort(
        COALESCE(ls.covering_course_id, ls.course_id),
        v_effective_course,
        ls.batch,
        NEW.batch
      )
  ) OR EXISTS (
    SELECT 1
    FROM public.base_timetable bt
    WHERE (v_own_bt IS NULL OR bt.id <> v_own_bt)
      AND (v_deleting_bt_id IS NULL OR bt.id <> v_deleting_bt_id)
      AND bt.day_of_week = v_dow
      AND bt.effective_from <= NEW.session_date
      AND (bt.effective_to IS NULL OR bt.effective_to >= NEW.session_date)
      AND bt.start_time < NEW.end_time
      AND bt.end_time > NEW.start_time
      AND (bt.batch = 'ALL' OR NEW.batch = 'ALL' OR bt.batch = NEW.batch)
      AND NOT EXISTS (
        SELECT 1 FROM public.lecture_sessions ls_mat
        WHERE ls_mat.base_timetable_id = bt.id
          AND (ls_mat.session_date = NEW.session_date OR ls_mat.original_date = NEW.session_date)
      )
      AND public.courses_conflict_for_cohort(
        bt.course_id,
        v_effective_course,
        bt.batch,
        NEW.batch
      )
  ) THEN
    RAISE EXCEPTION 'Slot conflict: affected cohort/batch already has an overlapping lecture on % (% - %).',
      NEW.session_date, to_char(NEW.start_time, 'HH24:MI'), to_char(NEW.end_time, 'HH24:MI');
  END IF;

  RETURN NEW;
END;
$$;

-- 5d. handle_base_timetable_audit(): TBA-safe notification + elective-filtered student alerts
CREATE OR REPLACE FUNCTION public.handle_base_timetable_audit()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_is_undo BOOLEAN := (COALESCE(current_setting('classcue.is_undo', true), '') = 'true');
  v_suppress_notif BOOLEAN := (COALESCE(current_setting('classcue.suppress_bt_notif', true), '') = 'true');
  v_actor UUID;
  v_action TEXT;
  v_course_id UUID;
  v_faculty_id UUID;
  v_batch TEXT;
  v_course_code TEXT;
  v_course_name TEXT;
  v_room_num TEXT;
  v_title TEXT;
  v_body TEXT;
BEGIN
  IF TG_OP = 'UPDATE' AND OLD IS NOT DISTINCT FROM NEW THEN
    RETURN NEW;
  END IF;

  v_course_id := CASE WHEN TG_OP = 'DELETE' THEN OLD.course_id ELSE NEW.course_id END;
  v_faculty_id := CASE WHEN TG_OP = 'DELETE' THEN OLD.faculty_id ELSE NEW.faculty_id END;
  v_batch := CASE WHEN TG_OP = 'DELETE' THEN OLD.batch ELSE NEW.batch END;
  v_actor := COALESCE(auth.uid(), v_faculty_id);

  IF v_is_undo THEN
    v_action := 'undo';
  ELSE
    v_action := LOWER(TG_OP);
  END IF;

  INSERT INTO public.base_timetable_history (
    base_timetable_id,
    target_base_timetable_id,
    course_id,
    faculty_id,
    batch,
    changed_by,
    action_type,
    previous_state,
    new_state
  ) VALUES (
    CASE WHEN TG_OP = 'DELETE' THEN NULL ELSE NEW.id END,
    CASE WHEN TG_OP = 'DELETE' THEN OLD.id ELSE NEW.id END,
    v_course_id,
    v_faculty_id,
    v_batch,
    v_actor,
    v_action,
    CASE WHEN TG_OP = 'INSERT' THEN NULL ELSE to_jsonb(OLD) END,
    CASE WHEN TG_OP = 'DELETE' THEN NULL ELSE to_jsonb(NEW) END
  );

  IF NOT v_suppress_notif THEN
    SELECT code, name INTO v_course_code, v_course_name FROM public.courses WHERE id = v_course_id;
    SELECT room_number INTO v_room_num
    FROM public.rooms
    WHERE id = CASE WHEN TG_OP = 'DELETE' THEN OLD.room_id ELSE NEW.room_id END;

    v_title := v_course_code || ' Weekly Timetable Updated';
    v_body := CASE
      WHEN TG_OP = 'DELETE' THEN v_course_name || ' recurring weekly slot was removed.'
      ELSE v_course_name || ' recurring slot set for day ' || NEW.day_of_week || ' ('
        || to_char(NEW.start_time, 'HH24:MI') || ' - ' || to_char(NEW.end_time, 'HH24:MI')
        || ', ' || COALESCE(v_room_num, 'TBD') || ').'
    END;

    INSERT INTO public.notifications (user_id, lecture_session_id, title, body, type)
    SELECT DISTINCT p.id, NULL::UUID, v_title, v_body, 'reschedule'
    FROM public.profiles p
    JOIN public.course_cohorts cc ON cc.cohort_id = p.cohort_id
    WHERE cc.course_id = v_course_id
      AND p.is_active IS TRUE
      AND (
        p.role = 'cr'
        OR (
          p.role = 'student'
          AND (v_batch = 'ALL' OR p.lab_batch = v_batch)
          AND public.student_can_view_course(p.id, p.cohort_id, v_course_id)
        )
      );

    IF v_faculty_id IS NOT NULL THEN
      INSERT INTO public.notifications (user_id, lecture_session_id, title, body, type)
      SELECT p.id, NULL::UUID, v_title, v_body, 'reschedule'
      FROM public.profiles p
      WHERE p.id = v_faculty_id
        AND p.is_active IS TRUE;
    END IF;
  END IF;

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$$;

-- 5e. handle_lecture_session_update(): TBA-safe + elective-filtered notifications
CREATE OR REPLACE FUNCTION public.handle_lecture_session_update()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_actor UUID;
  v_is_undo BOOLEAN;
  v_is_confirming_poll BOOLEAN;
  v_is_bulk_shift BOOLEAN;
  v_reverts_id UUID;
  v_side_effects JSONB;
  v_course_code TEXT;
  v_course_name TEXT;
  v_cov_code TEXT;
  v_cov_name TEXT;
  v_cov_faculty_name TEXT;
  v_room_num TEXT;
  v_action TEXT := 'status_update';
  v_notif_type TEXT := 'reschedule';
  v_title TEXT;
  v_body TEXT;
  v_notify_course_id UUID;
BEGIN
  IF NOT public.lecture_session_row_changed(OLD, NEW) THEN
    RETURN NEW;
  END IF;

  v_is_confirming_poll := (COALESCE(current_setting('classcue.confirming_poll', true), '') = 'true');
  v_is_bulk_shift := (COALESCE(current_setting('classcue.bulk_permanent_shift', true), '') = 'true');

  IF NOT v_is_confirming_poll THEN
    PERFORM set_config('classcue.superseding_poll', 'true', true);
    UPDATE public.reschedule_polls
    SET status = 'superseded'
    WHERE lecture_session_id = NEW.id
      AND status = 'open';
    PERFORM set_config('classcue.superseding_poll', 'false', true);
  END IF;

  IF v_is_bulk_shift THEN
    RETURN NEW;
  END IF;

  v_actor := COALESCE(auth.uid(), NEW.updated_by, NEW.faculty_id);
  v_is_undo := (COALESCE(current_setting('classcue.is_undo', true), '') = 'true');
  v_reverts_id := NULLIF(current_setting('classcue.reverts_history_id', true), '')::UUID;
  v_side_effects := NULLIF(current_setting('classcue.side_effects', true), '')::JSONB;

  SELECT code, name INTO v_course_code, v_course_name FROM public.courses WHERE id = NEW.course_id;
  SELECT room_number INTO v_room_num FROM public.rooms WHERE id = NEW.room_id;

  v_notify_course_id := COALESCE(NEW.covering_course_id, NEW.course_id);

  IF v_is_undo THEN
    v_action := 'undo';
    v_notif_type := 'reschedule';
    v_title := v_course_code || ' Update Reverted';
    v_body := v_course_name || ' was restored to ' || NEW.status || ' on '
      || to_char(NEW.session_date, 'Dy DD Mon') || ' ('
      || to_char(NEW.start_time, 'HH24:MI') || '–' || to_char(NEW.end_time, 'HH24:MI')
      || ', ' || v_room_num || ').';
  ELSIF NEW.status = 'cancelled' THEN
    v_action := 'cancel';
    v_notif_type := 'cancellation';
    v_title := v_course_code || ' Cancelled';
    v_body := v_course_name || ' on ' || to_char(NEW.session_date, 'Dy DD Mon')
      || ' (' || to_char(NEW.start_time, 'HH24:MI') || '–' || to_char(NEW.end_time, 'HH24:MI')
      || ') is cancelled.'
      || COALESCE(' Reason: ' || NULLIF(BTRIM(NEW.reason), ''), '');
  ELSIF NEW.status = 'rescheduling_pending' THEN
    v_action := 'status_update';
    v_notif_type := 'cancellation';
    v_title := v_course_code || ' — Rescheduling Pending';
    v_body := v_course_name || ' on ' || to_char(NEW.session_date, 'Dy DD Mon')
      || ' will be rescheduled. Replacement slot pending confirmation.';
  ELSIF NEW.status = 'covered'
        AND (OLD.covering_faculty_id IS DISTINCT FROM NEW.covering_faculty_id
             OR OLD.covering_course_id IS DISTINCT FROM NEW.covering_course_id) THEN
    SELECT code, name INTO v_cov_code, v_cov_name FROM public.courses WHERE id = NEW.covering_course_id;
    SELECT full_name INTO v_cov_faculty_name FROM public.profiles WHERE id = NEW.covering_faculty_id;

    v_action := 'cover_opt_in';
    v_notif_type := 'reschedule';
    v_title := v_cov_code || ' Taking Cancelled ' || v_course_code || ' Slot';
    v_body := v_cov_name || ' (' || COALESCE(v_cov_faculty_name, 'Replacement Faculty')
      || ') will be held in place of cancelled ' || v_course_code || ' on '
      || to_char(NEW.session_date, 'Dy DD Mon') || ' ('
      || to_char(NEW.start_time, 'HH24:MI') || '–' || to_char(NEW.end_time, 'HH24:MI')
      || ') in ' || v_room_num || '.';
  ELSIF OLD.status IN ('cancelled', 'rescheduling_pending', 'covered')
        AND NEW.status = 'scheduled'
        AND NEW.original_date IS NULL THEN
    v_action := 'status_update';
    v_notif_type := 'reschedule';
    v_title := v_course_code || ' Restored to Schedule';
    v_body := v_course_name || ' is back on schedule for ' || to_char(NEW.session_date, 'Dy DD Mon')
      || ' (' || to_char(NEW.start_time, 'HH24:MI') || '–' || to_char(NEW.end_time, 'HH24:MI')
      || ', ' || v_room_num || ').';
  ELSIF OLD.room_id IS DISTINCT FROM NEW.room_id
        AND OLD.start_time IS NOT DISTINCT FROM NEW.start_time
        AND OLD.end_time IS NOT DISTINCT FROM NEW.end_time
        AND OLD.session_date IS NOT DISTINCT FROM NEW.session_date THEN
    v_action := CASE WHEN NEW.change_scope = 'permanent' THEN 'permanent_update' ELSE 'room_change' END;
    v_notif_type := 'room_change';
    v_title := v_course_code || ' Room Changed to ' || v_room_num;
    v_body := v_course_name || ' on ' || to_char(NEW.session_date, 'Dy DD Mon')
      || ' (' || to_char(NEW.start_time, 'HH24:MI') || '–' || to_char(NEW.end_time, 'HH24:MI')
      || ') moved to room ' || v_room_num || '.';
  ELSIF OLD.session_date IS DISTINCT FROM NEW.session_date
        OR OLD.start_time IS DISTINCT FROM NEW.start_time
        OR OLD.end_time IS DISTINCT FROM NEW.end_time
        OR NEW.status = 'rescheduled' THEN
    v_action := CASE WHEN NEW.change_scope = 'permanent' THEN 'permanent_update' ELSE 'reschedule' END;
    v_notif_type := 'reschedule';
    v_title := v_course_code || ' Rescheduled (' || INITCAP(NEW.change_scope) || ')';
    v_body := v_course_name || ' moved to ' || to_char(NEW.session_date, 'Dy DD Mon')
      || ' (' || to_char(NEW.start_time, 'HH24:MI') || '–' || to_char(NEW.end_time, 'HH24:MI')
      || ') in ' || v_room_num || '.';
  ELSE
    v_action := 'status_update';
    v_notif_type := 'reminder';
    v_title := v_course_code || ' Details Updated';
    v_body := v_course_name || ' on ' || to_char(NEW.session_date, 'Dy DD Mon')
      || ' (' || to_char(NEW.start_time, 'HH24:MI') || '–' || to_char(NEW.end_time, 'HH24:MI')
      || ', ' || v_room_num || ') has updated details.';
  END IF;

  IF v_actor IS NOT NULL THEN
    INSERT INTO public.change_history (
      lecture_session_id, changed_by, action_type, previous_state, new_state, side_effects, reason, reverts_history_id
    ) VALUES (
      NEW.id, v_actor, v_action, to_jsonb(OLD), to_jsonb(NEW), v_side_effects, NEW.reason,
      CASE WHEN v_is_undo THEN v_reverts_id ELSE NULL END
    );
  END IF;

  -- Active CRs & batch/elective-matched Students for effective course (and previous covering course)
  INSERT INTO public.notifications (user_id, lecture_session_id, title, body, type)
  SELECT DISTINCT p.id, NEW.id, v_title, v_body, v_notif_type
  FROM public.profiles p
  JOIN public.course_cohorts cc ON cc.cohort_id = p.cohort_id
  WHERE cc.course_id IN (v_notify_course_id, COALESCE(OLD.covering_course_id, v_notify_course_id))
    AND p.is_active IS TRUE
    AND (
      p.role = 'cr'
      OR (
        p.role = 'student'
        AND (NEW.batch = 'ALL' OR p.lab_batch = NEW.batch)
        AND public.student_can_view_course(p.id, p.cohort_id, cc.course_id)
      )
    );

  -- Assigned / covering / previously covering active Faculty (NULL-safe for TBA)
  INSERT INTO public.notifications (user_id, lecture_session_id, title, body, type)
  SELECT DISTINCT p.id, NEW.id, v_title, v_body, v_notif_type
  FROM public.profiles p
  WHERE p.id IN (NEW.faculty_id, NEW.covering_faculty_id, OLD.covering_faculty_id)
    AND p.id IS NOT NULL
    AND p.is_active IS TRUE;

  -- Open-for-coverage alerts to cohort-eligible active faculty (never for TBA slots)
  IF NEW.is_open_for_coverage IS TRUE
     AND OLD.is_open_for_coverage IS NOT TRUE
     AND NEW.faculty_id IS NOT NULL THEN
    INSERT INTO public.notifications (user_id, lecture_session_id, title, body, type)
    SELECT p.id, NEW.id,
      'Open Slot for Coverage: ' || v_course_code,
      'Cancelled ' || v_course_code || ' slot on ' || to_char(NEW.session_date, 'Dy DD Mon')
        || ' (' || to_char(NEW.start_time, 'HH24:MI') || '–' || to_char(NEW.end_time, 'HH24:MI')
        || ', ' || v_room_num || ') is open for you to conduct your assigned course.',
      'coverage_open'
    FROM public.profiles p
    WHERE p.role = 'faculty'
      AND p.is_active IS TRUE
      AND p.id IS DISTINCT FROM NEW.faculty_id
      AND p.id IS DISTINCT FROM OLD.covering_faculty_id
      AND public.can_faculty_cover_session(NEW.course_id, p.id);
  END IF;

  RETURN NEW;
END;
$$;

-- 5f. handle_reschedule_poll_created(): elective-filtered student alerts + active & TBA-safe faculty
CREATE OR REPLACE FUNCTION public.handle_reschedule_poll_created()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_session public.lecture_sessions%ROWTYPE;
  v_course_code TEXT;
  v_course_name TEXT;
  v_title TEXT;
  v_body TEXT;
BEGIN
  SELECT * INTO v_session
  FROM public.lecture_sessions
  WHERE id = NEW.lecture_session_id;

  IF NOT FOUND THEN
    RETURN NEW;
  END IF;

  SELECT code, name INTO v_course_code, v_course_name
  FROM public.courses
  WHERE id = v_session.course_id;

  v_title := v_course_code || ' — Vote on Replacement Slot';
  v_body := 'A reschedule poll is open for ' || v_course_name
    || CASE WHEN v_session.batch <> 'ALL' THEN ' (' || v_session.batch || ')' ELSE '' END
    || ' on ' || to_char(v_session.session_date, 'Dy DD Mon')
    || ' at ' || to_char(v_session.start_time, 'HH24:MI')
    || '. Voting closes ' || to_char(NEW.closes_at AT TIME ZONE 'Asia/Kolkata', 'DD Mon HH24:MI') || ' IST.';

  INSERT INTO public.notifications (user_id, lecture_session_id, title, body, type)
  SELECT DISTINCT p.id, NEW.lecture_session_id, v_title, v_body, 'poll'
  FROM public.profiles p
  JOIN public.course_cohorts cc ON cc.cohort_id = p.cohort_id
  WHERE cc.course_id = v_session.course_id
    AND p.is_active IS TRUE
    AND p.id <> NEW.created_by
    AND (
      p.role = 'cr'
      OR (
        p.role = 'student'
        AND (v_session.batch = 'ALL' OR p.lab_batch = v_session.batch)
        AND public.student_can_view_course(p.id, p.cohort_id, v_session.course_id)
      )
    );

  INSERT INTO public.notifications (user_id, lecture_session_id, title, body, type)
  SELECT DISTINCT p.id, NEW.lecture_session_id, v_title, v_body, 'poll'
  FROM public.profiles p
  WHERE p.id IN (v_session.faculty_id, v_session.covering_faculty_id)
    AND p.id IS NOT NULL
    AND p.is_active IS TRUE
    AND p.id <> NEW.created_by;

  RETURN NEW;
END;
$$;

-- ============================================================================
-- 6. SCHEDULING, COVERAGE, POLL & CONFLICT RPCS (TBA + ELECTIVES + C1 + C7)
-- ============================================================================

-- 6a. check_slot_conflicts(): supports p_faculty_id IS NULL (TBA) + Smart Parallel-Elective Rule
DROP FUNCTION IF EXISTS public.check_slot_conflicts(UUID, DATE, TIME, TIME, UUID, UUID, TEXT, UUID);

CREATE OR REPLACE FUNCTION public.check_slot_conflicts(
  p_course_id UUID,
  p_session_date DATE,
  p_start_time TIME,
  p_end_time TIME,
  p_room_id UUID,
  p_faculty_id UUID DEFAULT NULL,
  p_batch TEXT DEFAULT 'ALL',
  p_exclude_session_id UUID DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_caller_role TEXT;
  v_caller_cohort UUID;
  v_exclude_bt_id UUID;
  v_dow INT;
  v_cohort_conflict BOOLEAN;
  v_faculty_conflict BOOLEAN;
  v_room_conflict BOOLEAN;
  v_suggested_rooms JSONB;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  SELECT role, cohort_id INTO v_caller_role, v_caller_cohort
  FROM public.profiles
  WHERE id = auth.uid()
    AND is_active IS TRUE;

  IF v_caller_role IS NULL OR v_caller_role NOT IN ('cr', 'faculty', 'admin') THEN
    RAISE EXCEPTION 'Only CRs, faculty, and admins can check slot conflicts.';
  END IF;

  IF p_course_id IS NULL OR p_session_date IS NULL OR p_start_time IS NULL OR p_end_time IS NULL THEN
    RAISE EXCEPTION 'Course, date, start time, and end time are required.';
  END IF;

  IF p_end_time <= p_start_time THEN
    RAISE EXCEPTION 'end_time must be strictly after start_time.';
  END IF;

  IF p_batch IS NULL OR p_batch NOT IN ('ALL', 'B1', 'B2') THEN
    RAISE EXCEPTION 'Invalid batch value. Must be ALL, B1, or B2.';
  END IF;

  IF p_faculty_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_faculty_id AND role = 'faculty') THEN
    RAISE EXCEPTION 'Target instructor must be a valid faculty profile.';
  END IF;

  IF p_exclude_session_id IS NOT NULL THEN
    SELECT base_timetable_id INTO v_exclude_bt_id
    FROM public.lecture_sessions
    WHERE id = p_exclude_session_id AND course_id = p_course_id;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Excluded session does not exist or does not belong to the specified course.';
    END IF;
  END IF;

  -- Preserves 006 v1.1 own-series guard
  v_exclude_bt_id := NULL;

  -- Anti-probing authorization rules
  IF v_caller_role = 'faculty' THEN
    IF p_faculty_id IS DISTINCT FROM auth.uid() THEN
      RAISE EXCEPTION 'Faculty members may only check conflicts for their own schedule.';
    END IF;

    IF NOT public.is_faculty_assigned_to_course(p_course_id, auth.uid())
       AND NOT EXISTS (
         SELECT 1 FROM public.lecture_sessions ls
         WHERE ls.id = p_exclude_session_id
           AND ls.course_id = p_course_id
           AND (ls.faculty_id = auth.uid() OR ls.covering_faculty_id = auth.uid() OR ls.is_open_for_coverage IS TRUE)
       ) THEN
      RAISE EXCEPTION 'You are not assigned to this course or eligible to check this session.';
    END IF;
  ELSIF v_caller_role = 'cr' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.course_cohorts
      WHERE course_id = p_course_id AND cohort_id = v_caller_cohort
    ) THEN
      RAISE EXCEPTION 'CR can only check conflicts for courses in their own cohort.';
    END IF;

    IF p_faculty_id IS NOT NULL THEN
      IF NOT public.is_faculty_assigned_to_course(p_course_id, p_faculty_id)
         AND NOT EXISTS (
           SELECT 1 FROM public.lecture_sessions ls
           WHERE ls.id = p_exclude_session_id
             AND ls.course_id = p_course_id
             AND (ls.faculty_id = p_faculty_id OR ls.covering_faculty_id = p_faculty_id)
         ) THEN
        RAISE EXCEPTION 'CR may only check conflicts for faculty assigned to this course or session.';
      END IF;
    ELSE
      IF NOT EXISTS (
        SELECT 1 FROM public.lecture_sessions ls
        WHERE ls.id = p_exclude_session_id
          AND ls.course_id = p_course_id
          AND ls.faculty_id IS NULL
      ) AND NOT EXISTS (
        SELECT 1 FROM public.base_timetable bt
        WHERE bt.course_id = p_course_id
          AND bt.faculty_id IS NULL
      ) THEN
        RAISE EXCEPTION 'CR may only omit faculty when checking a TBA (unassigned faculty) course or session.';
      END IF;
    END IF;
  END IF;

  v_dow := EXTRACT(ISODOW FROM p_session_date)::INT;

  -- A. Cohort overlap (Smart Parallel-Elective Overlap Rule)
  SELECT (
    EXISTS (
      SELECT 1
      FROM public.lecture_sessions ls
      WHERE ls.session_date = p_session_date
        AND ls.status IN ('scheduled', 'rescheduled', 'covered')
        AND ls.start_time < p_end_time
        AND ls.end_time > p_start_time
        AND (ls.batch = 'ALL' OR p_batch = 'ALL' OR ls.batch = p_batch)
        AND (p_exclude_session_id IS NULL OR ls.id <> p_exclude_session_id)
        AND public.courses_conflict_for_cohort(
          COALESCE(ls.covering_course_id, ls.course_id),
          p_course_id,
          ls.batch,
          p_batch
        )
    )
    OR EXISTS (
      SELECT 1
      FROM public.base_timetable bt
      WHERE (v_exclude_bt_id IS NULL OR bt.id <> v_exclude_bt_id)
        AND bt.day_of_week = v_dow
        AND bt.effective_from <= p_session_date
        AND (bt.effective_to IS NULL OR bt.effective_to >= p_session_date)
        AND bt.start_time < p_end_time
        AND bt.end_time > p_start_time
        AND (bt.batch = 'ALL' OR p_batch = 'ALL' OR bt.batch = p_batch)
        AND NOT EXISTS (
          SELECT 1 FROM public.lecture_sessions ls
          WHERE ls.base_timetable_id = bt.id
            AND (ls.session_date = p_session_date OR ls.original_date = p_session_date)
        )
        AND public.courses_conflict_for_cohort(bt.course_id, p_course_id, bt.batch, p_batch)
    )
  ) INTO v_cohort_conflict;

  -- B. Effective faculty overlap (FALSE when p_faculty_id IS NULL / TBA)
  IF p_faculty_id IS NULL THEN
    v_faculty_conflict := FALSE;
  ELSE
    SELECT (
      EXISTS (
        SELECT 1
        FROM public.lecture_sessions ls
        WHERE COALESCE(ls.covering_faculty_id, ls.faculty_id) = p_faculty_id
          AND ls.session_date = p_session_date
          AND ls.status IN ('scheduled', 'rescheduled', 'covered')
          AND ls.start_time < p_end_time
          AND ls.end_time > p_start_time
          AND (p_exclude_session_id IS NULL OR ls.id <> p_exclude_session_id)
      )
      OR EXISTS (
        SELECT 1
        FROM public.base_timetable bt
        WHERE (v_exclude_bt_id IS NULL OR bt.id <> v_exclude_bt_id)
          AND bt.faculty_id = p_faculty_id
          AND bt.day_of_week = v_dow
          AND bt.effective_from <= p_session_date
          AND (bt.effective_to IS NULL OR bt.effective_to >= p_session_date)
          AND bt.start_time < p_end_time
          AND bt.end_time > p_start_time
          AND NOT EXISTS (
            SELECT 1 FROM public.lecture_sessions ls
            WHERE ls.base_timetable_id = bt.id
              AND (ls.session_date = p_session_date OR ls.original_date = p_session_date)
          )
      )
    ) INTO v_faculty_conflict;
  END IF;

  -- C. Room overlap (always enforced)
  IF p_room_id IS NULL THEN
    v_room_conflict := FALSE;
  ELSE
    SELECT (
      EXISTS (
        SELECT 1
        FROM public.lecture_sessions ls
        WHERE ls.room_id = p_room_id
          AND ls.session_date = p_session_date
          AND ls.status IN ('scheduled', 'rescheduled', 'covered')
          AND ls.start_time < p_end_time
          AND ls.end_time > p_start_time
          AND (p_exclude_session_id IS NULL OR ls.id <> p_exclude_session_id)
      )
      OR EXISTS (
        SELECT 1
        FROM public.base_timetable bt
        WHERE (v_exclude_bt_id IS NULL OR bt.id <> v_exclude_bt_id)
          AND bt.room_id = p_room_id
          AND bt.day_of_week = v_dow
          AND bt.effective_from <= p_session_date
          AND (bt.effective_to IS NULL OR bt.effective_to >= p_session_date)
          AND bt.start_time < p_end_time
          AND bt.end_time > p_start_time
          AND NOT EXISTS (
            SELECT 1 FROM public.lecture_sessions ls
            WHERE ls.base_timetable_id = bt.id
              AND (ls.session_date = p_session_date OR ls.original_date = p_session_date)
          )
      )
    ) INTO v_room_conflict;
  END IF;

  -- D. Suggest free rooms
  SELECT COALESCE(
    jsonb_agg(jsonb_build_object('id', r.id, 'room_number', r.room_number, 'is_lab', r.is_lab) ORDER BY r.room_number),
    '[]'::jsonb
  )
  INTO v_suggested_rooms
  FROM public.rooms r
  WHERE NOT EXISTS (
    SELECT 1 FROM public.lecture_sessions ls
    WHERE ls.room_id = r.id
      AND ls.session_date = p_session_date
      AND ls.status IN ('scheduled', 'rescheduled', 'covered')
      AND ls.start_time < p_end_time
      AND ls.end_time > p_start_time
      AND (p_exclude_session_id IS NULL OR ls.id <> p_exclude_session_id)
  )
  AND NOT EXISTS (
    SELECT 1 FROM public.base_timetable bt
    WHERE (v_exclude_bt_id IS NULL OR bt.id <> v_exclude_bt_id)
      AND bt.room_id = r.id
      AND bt.day_of_week = v_dow
      AND bt.effective_from <= p_session_date
      AND (bt.effective_to IS NULL OR bt.effective_to >= p_session_date)
      AND bt.start_time < p_end_time
      AND bt.end_time > p_start_time
      AND NOT EXISTS (
        SELECT 1 FROM public.lecture_sessions ls
        WHERE ls.base_timetable_id = bt.id
          AND (ls.session_date = p_session_date OR ls.original_date = p_session_date)
      )
  );

  RETURN jsonb_build_object(
    'has_conflict', (v_cohort_conflict OR v_faculty_conflict OR v_room_conflict),
    'cohort_conflict', v_cohort_conflict,
    'faculty_conflict', v_faculty_conflict,
    'room_conflict', v_room_conflict,
    'suggested_rooms', v_suggested_rooms
  );
END;
$$;

-- 6b. get_available_slots(): TBA-safe + Smart Parallel-Elective Overlap Rule
CREATE OR REPLACE FUNCTION public.get_available_slots(
  p_session_id UUID,
  p_from_date DATE DEFAULT NULL,
  p_days_ahead INT DEFAULT 7,
  p_duration_minutes INT DEFAULT NULL,
  p_include_saturday BOOLEAN DEFAULT TRUE,
  p_skip_lunch BOOLEAN DEFAULT TRUE,
  p_limit INT DEFAULT 12,
  p_max_per_day INT DEFAULT 3,
  p_min_lead_minutes INT DEFAULT 60
)
RETURNS TABLE (
  slot_date DATE,
  day_of_week INT,
  start_time TIME,
  end_time TIME,
  duration_minutes INT,
  recommended_room_id UUID,
  recommended_room_number TEXT,
  recommended_room_is_lab BOOLEAN,
  available_rooms JSONB,
  slot_source TEXT,
  slot_label TEXT,
  priority_score INT
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_caller_role TEXT;
  v_caller_cohort UUID;
  v_session public.lecture_sessions%ROWTYPE;
  v_today DATE := public.today_ist();
  v_now_time TIME := (NOW() AT TIME ZONE 'Asia/Kolkata')::TIME;
  v_scan_start DATE;
  v_days INT;
  v_dur_mins INT;
  v_max_results INT;
  v_needs_lab BOOLEAN := FALSE;
  v_cand RECORD;
  v_acc_dates DATE[] := ARRAY[]::DATE[];
  v_acc_starts TIME[] := ARRAY[]::TIME[];
  v_acc_ends TIME[] := ARRAY[]::TIME[];
  v_idx INT;
  v_day_count INT;
  v_overlaps BOOLEAN;
  v_emitted INT := 0;
  v_max_per_day INT;
  v_lead INT;
  v_now_min INT;
  v_rooms JSONB;
  v_top_id UUID;
  v_top_num TEXT;
  v_top_lab BOOLEAN;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  SELECT p.role, p.cohort_id INTO v_caller_role, v_caller_cohort
  FROM public.profiles p
  WHERE p.id = auth.uid()
    AND p.is_active IS TRUE;

  IF v_caller_role IS NULL OR v_caller_role NOT IN ('cr', 'faculty', 'admin') THEN
    RAISE EXCEPTION 'Only CRs, faculty, and admins can search available slots.';
  END IF;

  SELECT * INTO v_session
  FROM public.lecture_sessions ls
  WHERE ls.id = p_session_id;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Lecture session not found.';
  END IF;

  IF v_caller_role = 'faculty' THEN
    IF v_session.faculty_id IS DISTINCT FROM auth.uid() THEN
      RAISE EXCEPTION 'Faculty members may only search replacement slots for their own lectures.';
    END IF;
  ELSIF v_caller_role = 'cr' THEN
    IF NOT EXISTS (
      SELECT 1 FROM public.course_cohorts cc
      WHERE cc.course_id = v_session.course_id
        AND cc.cohort_id = v_caller_cohort
    ) THEN
      RAISE EXCEPTION 'CR can only search replacement slots for courses in their own cohort.';
    END IF;
  END IF;

  v_scan_start := GREATEST(COALESCE(p_from_date, v_today), v_today);
  v_days := COALESCE(p_days_ahead, 7);
  IF v_days < 1 OR v_days > 30 THEN
    RAISE EXCEPTION 'p_days_ahead must be between 1 and 30.';
  END IF;

  v_dur_mins := COALESCE(
    p_duration_minutes,
    (EXTRACT(EPOCH FROM (
      COALESCE(v_session.pre_coverage_end_time, v_session.end_time)
      - COALESCE(v_session.pre_coverage_start_time, v_session.start_time)
    ))::INT / 60)
  );
  IF v_dur_mins < 30 OR v_dur_mins > 240 THEN
    RAISE EXCEPTION 'p_duration_minutes must be between 30 and 240 minutes.';
  END IF;

  v_max_results := LEAST(GREATEST(COALESCE(p_limit, 12), 1), 30);

  v_max_per_day := COALESCE(p_max_per_day, 3);
  IF v_max_per_day < 1 OR v_max_per_day > 10 THEN
    RAISE EXCEPTION 'p_max_per_day must be between 1 and 10.';
  END IF;

  v_lead := COALESCE(p_min_lead_minutes, 60);
  IF v_lead < 0 OR v_lead > 1440 THEN
    RAISE EXCEPTION 'p_min_lead_minutes must be between 0 and 1440.';
  END IF;
  v_now_min := EXTRACT(HOUR FROM v_now_time)::INT * 60 + EXTRACT(MINUTE FROM v_now_time)::INT;

  SELECT (
    COALESCE((SELECT bt.session_type = 'practical' FROM public.base_timetable bt WHERE bt.id = v_session.base_timetable_id), FALSE)
    OR COALESCE((SELECT r.is_lab FROM public.rooms r WHERE r.id = v_session.room_id), FALSE)
  ) INTO v_needs_lab;

  FOR v_cand IN
    WITH scan_dates AS (
      SELECT
        gs.dt::DATE AS d,
        EXTRACT(ISODOW FROM gs.dt)::INT AS dow
      FROM generate_series(
        v_scan_start::TIMESTAMP,
        (v_scan_start + (v_days - 1))::TIMESTAMP,
        INTERVAL '1 day'
      ) AS gs(dt)
      WHERE EXTRACT(ISODOW FROM gs.dt)::INT <> 7
        AND (p_include_saturday IS TRUE OR EXTRACT(ISODOW FROM gs.dt)::INT <> 6)
    ),
    freed_windows AS (
      SELECT
        ls.session_date AS fw_date,
        ls.start_time AS fw_start,
        ls.end_time AS fw_end,
        c.code AS course_code,
        ls.faculty_id AS owner_faculty_id,
        ls.covering_faculty_id AS cov_faculty_id,
        ls.is_open_for_coverage AS is_open,
        FALSE AS is_partial_remainder
      FROM public.lecture_sessions ls
      JOIN scan_dates sd ON sd.d = ls.session_date
      JOIN public.courses c ON c.id = ls.course_id
      WHERE ls.id <> v_session.id
        AND ls.status IN ('cancelled', 'rescheduling_pending')
        AND public.courses_conflict_for_cohort(ls.course_id, v_session.course_id, ls.batch, v_session.batch)

      UNION ALL

      SELECT
        ls.session_date AS fw_date,
        ls.pre_coverage_start_time AS fw_start,
        ls.start_time AS fw_end,
        c.code AS course_code,
        ls.faculty_id AS owner_faculty_id,
        ls.covering_faculty_id AS cov_faculty_id,
        TRUE AS is_open,
        TRUE AS is_partial_remainder
      FROM public.lecture_sessions ls
      JOIN scan_dates sd ON sd.d = ls.session_date
      JOIN public.courses c ON c.id = ls.course_id
      WHERE ls.id <> v_session.id
        AND ls.status = 'covered'
        AND ls.pre_coverage_start_time IS NOT NULL
        AND ls.start_time > ls.pre_coverage_start_time
        AND public.courses_conflict_for_cohort(ls.course_id, v_session.course_id, ls.batch, v_session.batch)

      UNION ALL

      SELECT
        ls.session_date AS fw_date,
        ls.end_time AS fw_start,
        ls.pre_coverage_end_time AS fw_end,
        c.code AS course_code,
        ls.faculty_id AS owner_faculty_id,
        ls.covering_faculty_id AS cov_faculty_id,
        TRUE AS is_open,
        TRUE AS is_partial_remainder
      FROM public.lecture_sessions ls
      JOIN scan_dates sd ON sd.d = ls.session_date
      JOIN public.courses c ON c.id = ls.course_id
      WHERE ls.id <> v_session.id
        AND ls.status = 'covered'
        AND ls.pre_coverage_end_time IS NOT NULL
        AND ls.end_time < ls.pre_coverage_end_time
        AND public.courses_conflict_for_cohort(ls.course_id, v_session.course_id, ls.batch, v_session.batch)
    ),
    raw_candidates AS (
      SELECT
        sd.d AS cand_date,
        sd.dow AS cand_dow,
        (TIME '00:00' + make_interval(mins => m.start_min)) AS cand_start,
        (TIME '00:00' + make_interval(mins => m.start_min + v_dur_mins)) AS cand_end
      FROM scan_dates sd
      CROSS JOIN generate_series(570, 1050 - v_dur_mins, 30) AS m(start_min)

      UNION

      SELECT
        fw.fw_date AS cand_date,
        EXTRACT(ISODOW FROM fw.fw_date)::INT AS cand_dow,
        (TIME '00:00' + make_interval(mins => m.start_min)) AS cand_start,
        (TIME '00:00' + make_interval(mins => m.start_min + v_dur_mins)) AS cand_end
      FROM freed_windows fw
      CROSS JOIN LATERAL generate_series(
        (EXTRACT(EPOCH FROM fw.fw_start)::INT / 60),
        (EXTRACT(EPOCH FROM fw.fw_end)::INT / 60) - v_dur_mins,
        30
      ) AS m(start_min)
      WHERE (EXTRACT(EPOCH FROM fw.fw_start)::INT / 60) >= 510
        AND ((EXTRACT(EPOCH FROM fw.fw_start)::INT / 60) + v_dur_mins) <= 1080
    ),
    filtered_candidates AS (
      SELECT
        rc.cand_date,
        rc.cand_dow,
        rc.cand_start,
        rc.cand_end
      FROM raw_candidates rc
      WHERE
        (rc.cand_date > v_today
         OR (EXTRACT(HOUR FROM rc.cand_start)::INT * 60 + EXTRACT(MINUTE FROM rc.cand_start)::INT) >= v_now_min + v_lead)
        AND NOT (
          rc.cand_date = v_session.session_date
          AND rc.cand_start = v_session.start_time
          AND rc.cand_end = v_session.end_time
        )
        AND (
          p_skip_lunch IS NOT TRUE
          OR (rc.cand_dow = 5 AND NOT (rc.cand_start < TIME '14:00' AND rc.cand_end > TIME '13:00'))
          OR (rc.cand_dow <> 5 AND NOT (rc.cand_start < TIME '13:30' AND rc.cand_end > TIME '12:30'))
        )
        -- Cohort + batch conflict (Smart Parallel-Elective Overlap Rule)
        AND NOT EXISTS (
          SELECT 1
          FROM public.lecture_sessions ls
          WHERE ls.id <> v_session.id
            AND ls.session_date = rc.cand_date
            AND ls.status IN ('scheduled', 'rescheduled', 'covered')
            AND ls.start_time < rc.cand_end
            AND ls.end_time > rc.cand_start
            AND (ls.batch = 'ALL' OR v_session.batch = 'ALL' OR ls.batch = v_session.batch)
            AND public.courses_conflict_for_cohort(
              COALESCE(ls.covering_course_id, ls.course_id),
              v_session.course_id,
              ls.batch,
              v_session.batch
            )
        )
        AND NOT EXISTS (
          SELECT 1
          FROM public.base_timetable bt
          WHERE bt.day_of_week = rc.cand_dow
            AND bt.effective_from <= rc.cand_date
            AND (bt.effective_to IS NULL OR bt.effective_to >= rc.cand_date)
            AND bt.start_time < rc.cand_end
            AND bt.end_time > rc.cand_start
            AND (bt.batch = 'ALL' OR v_session.batch = 'ALL' OR bt.batch = v_session.batch)
            AND NOT EXISTS (
              SELECT 1 FROM public.lecture_sessions ls_mat
              WHERE ls_mat.base_timetable_id = bt.id
                AND (ls_mat.session_date = rc.cand_date OR ls_mat.original_date = rc.cand_date)
            )
            AND public.courses_conflict_for_cohort(
              bt.course_id,
              v_session.course_id,
              bt.batch,
              v_session.batch
            )
        )
        -- Faculty conflict (skipped cleanly when session is TBA / faculty_id IS NULL)
        AND (
          v_session.faculty_id IS NULL
          OR NOT EXISTS (
            SELECT 1
            FROM public.lecture_sessions ls
            WHERE ls.id <> v_session.id
              AND ls.session_date = rc.cand_date
              AND ls.status IN ('scheduled', 'rescheduled', 'covered')
              AND COALESCE(ls.covering_faculty_id, ls.faculty_id) = v_session.faculty_id
              AND ls.start_time < rc.cand_end
              AND ls.end_time > rc.cand_start
          )
        )
        AND (
          v_session.faculty_id IS NULL
          OR NOT EXISTS (
            SELECT 1
            FROM public.base_timetable bt
            WHERE bt.faculty_id = v_session.faculty_id
              AND bt.day_of_week = rc.cand_dow
              AND bt.effective_from <= rc.cand_date
              AND (bt.effective_to IS NULL OR bt.effective_to >= rc.cand_date)
              AND bt.start_time < rc.cand_end
              AND bt.end_time > rc.cand_start
              AND NOT EXISTS (
                SELECT 1 FROM public.lecture_sessions ls_mat
                WHERE ls_mat.base_timetable_id = bt.id
                  AND (ls_mat.session_date = rc.cand_date OR ls_mat.original_date = rc.cand_date)
              )
          )
        )
    ),
    scored_candidates AS (
      SELECT
        fc.cand_date,
        fc.cand_dow,
        fc.cand_start,
        fc.cand_end,
        CASE
          WHEN fw_match.match_kind IS NOT NULL THEN 'freed_by_cancellation'
          WHEN fc.cand_dow = 6 THEN 'saturday_makeup'
          ELSE 'open_gap'
        END AS src,
        CASE
          WHEN fw_match.match_kind = 'contained' THEN
            CASE
              WHEN fw_match.can_show_code AND fw_match.is_partial_remainder THEN
                'Unused part of ' || fw_match.course_code || ' slot'
              WHEN fw_match.can_show_code THEN
                'Freed by cancelled ' || fw_match.course_code
              ELSE
                'Slot freed by cohort schedule change'
            END
          WHEN fw_match.match_kind = 'adjacent' THEN
            CASE
              WHEN fw_match.can_show_code THEN
                'Freed by cancelled ' || fw_match.course_code || ' + adjacent free time'
              ELSE
                'Slot freed by cohort schedule change'
            END
          WHEN fc.cand_dow = 6 THEN 'Saturday make-up slot'
          ELSE 'Free weekday gap'
        END AS lbl,
        CASE
          WHEN fw_match.match_kind = 'contained' AND fc.cand_dow <> 6 THEN 10
          WHEN fw_match.match_kind = 'adjacent'  AND fc.cand_dow <> 6 THEN 12
          WHEN fc.cand_dow <> 6 THEN 20
          WHEN fw_match.match_kind IS NOT NULL AND fc.cand_dow = 6 THEN 25
          ELSE 30
        END AS prio
      FROM filtered_candidates fc
      LEFT JOIN LATERAL (
        SELECT
          CASE
            WHEN fc.cand_start >= fw.fw_start AND fc.cand_end <= fw.fw_end THEN 'contained'
            ELSE 'adjacent'
          END AS match_kind,
          fw.course_code,
          fw.is_partial_remainder,
          COALESCE(
            v_caller_role IN ('admin', 'cr')
            OR fw.is_open IS TRUE
            OR fw.owner_faculty_id = auth.uid()
            OR fw.cov_faculty_id = auth.uid(),
            FALSE
          ) AS can_show_code
        FROM freed_windows fw
        WHERE fw.fw_date = fc.cand_date
          AND (
            (fc.cand_start >= fw.fw_start AND fc.cand_end <= fw.fw_end)
            OR (fc.cand_start = fw.fw_start AND fc.cand_end > fw.fw_end)
          )
        ORDER BY
          (fc.cand_start >= fw.fw_start AND fc.cand_end <= fw.fw_end) DESC,
          fw.is_partial_remainder ASC,
          fw.course_code ASC
        LIMIT 1
      ) AS fw_match ON TRUE
    )
    SELECT *
    FROM scored_candidates
    ORDER BY prio ASC, cand_date ASC, cand_start ASC
  LOOP
    v_day_count := 0;
    v_overlaps := FALSE;
    FOR v_idx IN 1..COALESCE(array_length(v_acc_dates, 1), 0) LOOP
      IF v_acc_dates[v_idx] = v_cand.cand_date THEN
        v_day_count := v_day_count + 1;
        IF v_cand.cand_start < v_acc_ends[v_idx] AND v_cand.cand_end > v_acc_starts[v_idx] THEN
          v_overlaps := TRUE;
          EXIT;
        END IF;
      END IF;
    END LOOP;

    IF v_overlaps OR v_day_count >= v_max_per_day THEN
      CONTINUE;
    END IF;

    SELECT fr.rooms_json, fr.top_room_id, fr.top_room_number, fr.top_room_is_lab
    INTO v_rooms, v_top_id, v_top_num, v_top_lab
    FROM public.find_free_rooms(v_session.id, v_cand.cand_date, v_cand.cand_start, v_cand.cand_end,
                                v_needs_lab, v_session.room_id) fr;

    IF v_top_id IS NULL THEN
      CONTINUE;
    END IF;

    v_acc_dates := array_append(v_acc_dates, v_cand.cand_date);
    v_acc_starts := array_append(v_acc_starts, v_cand.cand_start);
    v_acc_ends := array_append(v_acc_ends, v_cand.cand_end);

    slot_date := v_cand.cand_date;
    day_of_week := v_cand.cand_dow;
    start_time := v_cand.cand_start;
    end_time := v_cand.cand_end;
    duration_minutes := v_dur_mins;
    recommended_room_id := v_top_id;
    recommended_room_number := v_top_num;
    recommended_room_is_lab := v_top_lab;
    available_rooms := v_rooms;
    slot_source := v_cand.src;
    slot_label := v_cand.lbl;
    priority_score := v_cand.prio;
    RETURN NEXT;

    v_emitted := v_emitted + 1;
    EXIT WHEN v_emitted >= v_max_results;
  END LOOP;
END;
$$;

-- 6c. update_lecture_session(): admin-only for TBA sessions + blocks opening TBA slots for coverage
CREATE OR REPLACE FUNCTION public.update_lecture_session(
  p_session_id UUID,
  p_status TEXT,
  p_session_date DATE DEFAULT NULL,
  p_start_time TIME DEFAULT NULL,
  p_end_time TIME DEFAULT NULL,
  p_room_id UUID DEFAULT NULL,
  p_change_scope TEXT DEFAULT 'temporary',
  p_reason TEXT DEFAULT NULL,
  p_is_open_for_coverage BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_role TEXT;
  v_session public.lecture_sessions%ROWTYPE;
  v_bt public.base_timetable%ROWTYPE;
  v_future public.lecture_sessions%ROWTYPE;
  v_base_start TIME;
  v_base_end TIME;
  v_new_date DATE;
  v_new_start TIME;
  v_new_end TIME;
  v_new_room UUID;
  v_new_bt_id UUID;
  v_slot_changed BOOLEAN;
  v_clear_orig BOOLEAN;
  v_cutover_date DATE;
  v_day_delta INT;
  v_mode TEXT;
  v_shift_ids UUID[] := ARRAY[]::UUID[];
  v_shifted_snapshots JSONB := '[]'::jsonb;
  v_side_effects JSONB := NULL;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  SELECT role INTO v_role
  FROM public.profiles
  WHERE id = auth.uid()
    AND is_active IS TRUE;

  IF v_role IS NULL OR v_role NOT IN ('faculty', 'admin') THEN
    RAISE EXCEPTION 'Only faculty or admins can update lecture sessions.';
  END IF;

  PERFORM pg_advisory_xact_lock(704000, 1);

  SELECT * INTO v_session
  FROM public.lecture_sessions
  WHERE id = p_session_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Lecture session not found.';
  END IF;

  IF v_session.faculty_id IS NULL AND v_role IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'Only an active admin can modify a TBA (unassigned faculty) lecture session.';
  END IF;

  IF v_role = 'faculty'
     AND v_session.faculty_id IS DISTINCT FROM auth.uid()
     AND v_session.covering_faculty_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'You are not assigned to this lecture session.';
  END IF;

  IF v_role = 'faculty'
     AND v_session.status = 'covered'
     AND v_session.faculty_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'You are covering this slot. Use withdraw_coverage() to give it back.';
  END IF;

  IF p_status NOT IN ('scheduled', 'cancelled', 'rescheduling_pending', 'rescheduled') THEN
    RAISE EXCEPTION 'Invalid target status. Use opt_in_coverage() for covered sessions.';
  END IF;

  IF p_change_scope NOT IN ('temporary', 'permanent') THEN
    RAISE EXCEPTION 'change_scope must be temporary or permanent.';
  END IF;

  IF v_session.faculty_id IS NULL AND p_is_open_for_coverage IS TRUE THEN
    RAISE EXCEPTION 'Cannot open a TBA (unassigned faculty) session for coverage. Assign a faculty member first.';
  END IF;

  v_base_start := COALESCE(v_session.pre_coverage_start_time, v_session.start_time);
  v_base_end := COALESCE(v_session.pre_coverage_end_time, v_session.end_time);

  v_new_date := COALESCE(p_session_date, v_session.session_date);
  v_new_start := COALESCE(p_start_time, v_base_start);
  v_new_end := COALESCE(p_end_time, v_base_end);
  v_new_room := COALESCE(p_room_id, v_session.room_id);
  v_new_bt_id := v_session.base_timetable_id;

  v_slot_changed := (
    v_new_date IS DISTINCT FROM v_session.session_date
    OR v_new_start IS DISTINCT FROM v_base_start
    OR v_new_end IS DISTINCT FROM v_base_end
    OR v_new_room IS DISTINCT FROM v_session.room_id
  );

  IF v_slot_changed AND p_status IN ('cancelled', 'rescheduling_pending') THEN
    RAISE EXCEPTION 'A cancelled or rescheduling-pending lecture cannot also change its slot. Use status rescheduled to move a lecture.';
  END IF;

  IF p_change_scope = 'permanent' THEN
    IF v_session.base_timetable_id IS NULL THEN
      RAISE EXCEPTION 'Permanent changes require a lecture session linked to a recurring base timetable entry.';
    END IF;

    IF p_status NOT IN ('scheduled', 'rescheduled') OR NOT v_slot_changed THEN
      RAISE EXCEPTION 'Permanent changes must move the lecture to a new active day, time, or room.';
    END IF;

    SELECT * INTO v_bt
    FROM public.base_timetable
    WHERE id = v_session.base_timetable_id
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Linked base timetable entry was not found.';
    END IF;

    IF v_role = 'faculty' AND (
      v_bt.faculty_id IS DISTINCT FROM auth.uid()
      OR NOT public.is_faculty_assigned_to_course(v_bt.course_id, auth.uid())
    ) THEN
      RAISE EXCEPTION 'Only the assigned course faculty or an admin can make permanent timetable changes.';
    END IF;

    v_cutover_date := LEAST(v_session.session_date, v_new_date);
    v_day_delta := EXTRACT(ISODOW FROM v_new_date)::INT - EXTRACT(ISODOW FROM v_session.session_date)::INT;

    SELECT COALESCE(array_agg(ls.id ORDER BY ls.session_date), ARRAY[]::UUID[])
    INTO v_shift_ids
    FROM public.lecture_sessions ls
    WHERE ls.base_timetable_id = v_bt.id
      AND ls.id <> p_session_id
      AND ls.session_date > v_session.session_date
      AND ls.status = 'scheduled'
      AND ls.original_date IS NULL;

    PERFORM set_config('classcue.updating_session_id', p_session_id::TEXT, true);
    PERFORM set_config('classcue.shifting_session_ids', COALESCE(array_to_string(v_shift_ids, ','), ''), true);
    PERFORM set_config('classcue.suppress_bt_notif', 'true', true);

    IF v_cutover_date <= v_bt.effective_from THEN
      v_mode := 'in_place';
      UPDATE public.base_timetable
      SET day_of_week = EXTRACT(ISODOW FROM v_new_date)::INT,
          start_time = v_new_start,
          end_time = v_new_end,
          room_id = v_new_room
      WHERE id = v_bt.id;
      v_new_bt_id := v_bt.id;
    ELSE
      v_mode := 'split';
      UPDATE public.base_timetable
      SET effective_to = v_cutover_date - 1
      WHERE id = v_bt.id;

      INSERT INTO public.base_timetable (
        course_id, faculty_id, room_id, day_of_week, start_time, end_time,
        batch, session_type, effective_from, effective_to
      ) VALUES (
        v_bt.course_id, v_bt.faculty_id, v_new_room, EXTRACT(ISODOW FROM v_new_date)::INT,
        v_new_start, v_new_end, v_bt.batch, v_bt.session_type, v_cutover_date, v_bt.effective_to
      )
      RETURNING id INTO v_new_bt_id;
    END IF;

    PERFORM set_config('classcue.bulk_permanent_shift', 'true', true);
    FOR v_future IN
      SELECT * FROM public.lecture_sessions
      WHERE id = ANY(v_shift_ids)
      ORDER BY session_date
      FOR UPDATE
    LOOP
      v_shifted_snapshots := v_shifted_snapshots || jsonb_build_array(
        jsonb_build_object(
          'id', v_future.id,
          'before', to_jsonb(v_future),
          'after_version', v_future.version + 1
        )
      );

      UPDATE public.lecture_sessions
      SET base_timetable_id = v_new_bt_id,
          session_date = v_future.session_date + v_day_delta,
          start_time = v_new_start,
          end_time = v_new_end,
          room_id = v_new_room,
          change_scope = 'permanent'
      WHERE id = v_future.id;
    END LOOP;
    PERFORM set_config('classcue.bulk_permanent_shift', 'false', true);

    v_side_effects := jsonb_build_object(
      'base_timetable', jsonb_build_object(
        'mode', v_mode,
        'old_bt_id', v_bt.id,
        'old_bt_state', to_jsonb(v_bt),
        'new_bt_id', CASE WHEN v_mode = 'split' THEN v_new_bt_id ELSE NULL END
      ),
      'shifted_sessions', v_shifted_snapshots
    );

    PERFORM set_config('classcue.side_effects', v_side_effects::TEXT, true);
  END IF;

  v_clear_orig := (
    v_session.pre_coverage_start_time IS NOT NULL
    AND NOT v_slot_changed
    AND v_session.original_date IS NOT DISTINCT FROM v_new_date
    AND v_session.original_start_time IS NOT DISTINCT FROM v_new_start
    AND v_session.original_end_time IS NOT DISTINCT FROM v_new_end
    AND v_session.original_room_id IS NOT DISTINCT FROM v_new_room
  );

  UPDATE public.lecture_sessions
  SET base_timetable_id = v_new_bt_id,
      session_date = v_new_date,
      start_time = v_new_start,
      end_time = v_new_end,
      room_id = v_new_room,
      original_date = CASE
        WHEN v_clear_orig THEN NULL
        WHEN v_slot_changed AND original_date IS NULL THEN v_session.session_date
        ELSE original_date
      END,
      original_start_time = CASE
        WHEN v_clear_orig THEN NULL
        WHEN v_slot_changed AND original_date IS NULL THEN v_base_start
        ELSE original_start_time
      END,
      original_end_time = CASE
        WHEN v_clear_orig THEN NULL
        WHEN v_slot_changed AND original_date IS NULL THEN v_base_end
        ELSE original_end_time
      END,
      original_room_id = CASE
        WHEN v_clear_orig THEN NULL
        WHEN v_slot_changed AND original_date IS NULL THEN v_session.room_id
        ELSE original_room_id
      END,
      status = p_status,
      change_scope = p_change_scope,
      reason = p_reason,
      is_open_for_coverage = CASE
        WHEN v_session.faculty_id IS NULL THEN FALSE
        WHEN p_status IN ('cancelled', 'rescheduling_pending') THEN COALESCE(p_is_open_for_coverage, FALSE)
        ELSE FALSE
      END,
      covering_faculty_id = NULL,
      covering_course_id = NULL,
      pre_coverage_start_time = NULL,
      pre_coverage_end_time = NULL
  WHERE id = p_session_id;

  PERFORM set_config('classcue.updating_session_id', '', true);
  PERFORM set_config('classcue.shifting_session_ids', '', true);
  PERFORM set_config('classcue.suppress_bt_notif', 'false', true);
  PERFORM set_config('classcue.side_effects', '', true);

  RETURN jsonb_build_object(
    'success', true,
    'session_id', p_session_id,
    'status', p_status,
    'change_scope', p_change_scope
  );
END;
$$;

-- 6d. opt_in_coverage(): rejects TBA slots cleanly + requires active caller
CREATE OR REPLACE FUNCTION public.opt_in_coverage(
  p_session_id UUID,
  p_covering_course_id UUID,
  p_start_time TIME DEFAULT NULL,
  p_end_time TIME DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_role TEXT;
  v_session public.lecture_sessions%ROWTYPE;
  v_cov_code TEXT;
  v_cov_name TEXT;
  v_faculty_name TEXT;
  v_cov_start TIME;
  v_cov_end TIME;
  v_is_partial BOOLEAN;
  v_note TEXT;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  SELECT role, full_name INTO v_role, v_faculty_name
  FROM public.profiles
  WHERE id = auth.uid()
    AND is_active IS TRUE;

  IF v_role IS DISTINCT FROM 'faculty' THEN
    RAISE EXCEPTION 'Only active faculty members can opt in to cover a lecture.';
  END IF;

  IF p_covering_course_id IS NULL THEN
    RAISE EXCEPTION 'Please select which of your assigned courses you will conduct in this slot.';
  END IF;

  IF (p_start_time IS NULL) <> (p_end_time IS NULL) THEN
    RAISE EXCEPTION 'Provide both p_start_time and p_end_time for partial coverage, or omit both to take the full slot.';
  END IF;

  PERFORM pg_advisory_xact_lock(704000, 1);

  SELECT * INTO v_session
  FROM public.lecture_sessions
  WHERE id = p_session_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Lecture session not found.';
  END IF;

  IF v_session.faculty_id IS NULL THEN
    RAISE EXCEPTION 'This lecture has no assigned faculty (TBA) yet and cannot be covered. An admin must assign a faculty member first.';
  END IF;

  IF v_session.session_date < public.today_ist() THEN
    RAISE EXCEPTION 'Cannot opt in to cover a lecture slot in the past.';
  END IF;

  IF v_session.is_open_for_coverage IS NOT TRUE
     OR v_session.status NOT IN ('cancelled', 'rescheduling_pending')
     OR v_session.covering_faculty_id IS NOT NULL THEN
    RAISE EXCEPTION 'This slot is no longer open for coverage.';
  END IF;

  IF v_session.faculty_id = auth.uid() THEN
    RAISE EXCEPTION 'Assigned faculty should restore or reschedule their own lecture instead of opting into coverage.';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.courses
    WHERE id = p_covering_course_id AND is_active IS TRUE
  ) THEN
    RAISE EXCEPTION 'Selected covering course is not active.';
  END IF;

  IF NOT public.is_faculty_assigned_to_course(p_covering_course_id, auth.uid()) THEN
    RAISE EXCEPTION 'You can only cover an open slot with a course assigned to you.';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.course_cohorts cc_open
    JOIN public.course_cohorts cc_cov ON cc_cov.cohort_id = cc_open.cohort_id
    WHERE cc_open.course_id = v_session.course_id
      AND cc_cov.course_id = p_covering_course_id
  ) THEN
    RAISE EXCEPTION 'Selected course does not belong to the cohort whose lecture was cancelled.';
  END IF;

  v_cov_start := COALESCE(p_start_time, v_session.start_time);
  v_cov_end := COALESCE(p_end_time, v_session.end_time);

  IF v_cov_end <= v_cov_start THEN
    RAISE EXCEPTION 'Coverage end time must be strictly after start time.';
  END IF;

  IF (v_cov_end - v_cov_start) < INTERVAL '30 minutes' THEN
    RAISE EXCEPTION 'Partial coverage must be at least 30 minutes long.';
  END IF;

  IF v_cov_start < v_session.start_time OR v_cov_end > v_session.end_time THEN
    RAISE EXCEPTION 'Partial coverage window (% - %) must fall within the cancelled slot (% - %).',
      to_char(v_cov_start, 'HH24:MI'), to_char(v_cov_end, 'HH24:MI'),
      to_char(v_session.start_time, 'HH24:MI'), to_char(v_session.end_time, 'HH24:MI');
  END IF;

  IF v_session.session_date = public.today_ist()
     AND v_cov_end <= (NOW() AT TIME ZONE 'Asia/Kolkata')::TIME THEN
    RAISE EXCEPTION 'That time window has already ended today.';
  END IF;

  v_is_partial := (v_cov_start > v_session.start_time OR v_cov_end < v_session.end_time);

  SELECT code, name INTO v_cov_code, v_cov_name
  FROM public.courses
  WHERE id = p_covering_course_id;

  IF v_is_partial THEN
    v_note := 'Partial slot (' || to_char(v_cov_start, 'HH24:MI') || '–' || to_char(v_cov_end, 'HH24:MI')
      || ' of ' || to_char(v_session.start_time, 'HH24:MI') || '–' || to_char(v_session.end_time, 'HH24:MI')
      || ') taken by ' || v_cov_code || ' (' || v_faculty_name || ')';
  ELSE
    v_note := 'Slot taken by ' || v_cov_code || ' (' || v_faculty_name || ')';
  END IF;

  UPDATE public.lecture_sessions
  SET covering_faculty_id = auth.uid(),
      covering_course_id = p_covering_course_id,
      start_time = v_cov_start,
      end_time = v_cov_end,
      pre_coverage_start_time = CASE WHEN v_is_partial THEN v_session.start_time ELSE NULL END,
      pre_coverage_end_time = CASE WHEN v_is_partial THEN v_session.end_time ELSE NULL END,
      original_date = CASE WHEN v_is_partial THEN COALESCE(original_date, v_session.session_date) ELSE original_date END,
      original_start_time = CASE WHEN v_is_partial THEN COALESCE(original_start_time, v_session.start_time) ELSE original_start_time END,
      original_end_time = CASE WHEN v_is_partial THEN COALESCE(original_end_time, v_session.end_time) ELSE original_end_time END,
      original_room_id = CASE WHEN v_is_partial THEN COALESCE(original_room_id, v_session.room_id) ELSE original_room_id END,
      status = 'covered',
      is_open_for_coverage = FALSE,
      reason = COALESCE(NULLIF(BTRIM(reason), '') || ' — ', '') || v_note
  WHERE id = p_session_id;

  RETURN jsonb_build_object(
    'success', true,
    'session_id', p_session_id,
    'covering_course_id', p_covering_course_id,
    'covering_course_code', v_cov_code,
    'is_partial', v_is_partial,
    'start_time', to_char(v_cov_start, 'HH24:MI:SS'),
    'end_time', to_char(v_cov_end, 'HH24:MI:SS')
  );
END;
$$;

-- 6e. withdraw_coverage(): Audit C7 fix — restores original cancellation reason from change_history
CREATE OR REPLACE FUNCTION public.withdraw_coverage(
  p_session_id UUID,
  p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_role TEXT;
  v_session public.lecture_sessions%ROWTYPE;
  v_restored_start TIME;
  v_restored_end TIME;
  v_clear_orig BOOLEAN;
  v_orig_reason TEXT;
  v_final_reason TEXT;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  SELECT role INTO v_role
  FROM public.profiles
  WHERE id = auth.uid()
    AND is_active IS TRUE;

  IF v_role IS NULL OR v_role NOT IN ('faculty', 'admin') THEN
    RAISE EXCEPTION 'Only faculty or admins can withdraw coverage.';
  END IF;

  PERFORM pg_advisory_xact_lock(704000, 1);

  SELECT * INTO v_session FROM public.lecture_sessions WHERE id = p_session_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Lecture session not found.';
  END IF;

  IF v_session.status <> 'covered' OR v_session.covering_faculty_id IS NULL THEN
    RAISE EXCEPTION 'This slot is not currently being covered.';
  END IF;

  IF v_role = 'faculty' AND v_session.covering_faculty_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Only the covering faculty member can withdraw coverage.';
  END IF;

  v_restored_start := COALESCE(v_session.pre_coverage_start_time, v_session.start_time);
  v_restored_end := COALESCE(v_session.pre_coverage_end_time, v_session.end_time);

  v_clear_orig := (
    v_session.pre_coverage_start_time IS NOT NULL
    AND v_session.original_date IS NOT DISTINCT FROM v_session.session_date
    AND v_session.original_start_time IS NOT DISTINCT FROM v_restored_start
    AND v_session.original_end_time IS NOT DISTINCT FROM v_restored_end
    AND v_session.original_room_id IS NOT DISTINCT FROM v_session.room_id
  );

  -- Audit C7: restore pre-coverage cancellation reason if caller did not supply an override
  SELECT NULLIF(BTRIM(ch.previous_state->>'reason'), '')
  INTO v_orig_reason
  FROM public.change_history ch
  WHERE ch.lecture_session_id = p_session_id
    AND ch.action_type = 'cover_opt_in'
    AND ch.undone_at IS NULL
  ORDER BY ch.created_at DESC, ch.id DESC
  LIMIT 1;

  v_final_reason := COALESCE(
    NULLIF(BTRIM(p_reason), ''),
    v_orig_reason,
    'Replacement faculty withdrew; slot is open again'
  );

  UPDATE public.lecture_sessions
  SET status = 'cancelled',
      is_open_for_coverage = TRUE,
      covering_faculty_id = NULL,
      covering_course_id = NULL,
      start_time = v_restored_start,
      end_time = v_restored_end,
      pre_coverage_start_time = NULL,
      pre_coverage_end_time = NULL,
      original_date = CASE WHEN v_clear_orig THEN NULL ELSE original_date END,
      original_start_time = CASE WHEN v_clear_orig THEN NULL ELSE original_start_time END,
      original_end_time = CASE WHEN v_clear_orig THEN NULL ELSE original_end_time END,
      original_room_id = CASE WHEN v_clear_orig THEN NULL ELSE original_room_id END,
      reason = v_final_reason
  WHERE id = p_session_id;

  RETURN jsonb_build_object(
    'success', true,
    'session_id', p_session_id,
    'status', 'cancelled',
    'reason', v_final_reason,
    'restored_start_time', to_char(v_restored_start, 'HH24:MI:SS'),
    'restored_end_time', to_char(v_restored_end, 'HH24:MI:SS')
  );
END;
$$;

-- 6f. confirm_poll_option(): Audit C1 fix (forbid covering faculty) + TBA admin-only guard
CREATE OR REPLACE FUNCTION public.confirm_poll_option(
  p_poll_id UUID,
  p_option_id UUID,
  p_reason TEXT DEFAULT NULL,
  p_allow_early_close BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_role TEXT;
  v_poll public.reschedule_polls%ROWTYPE;
  v_option public.poll_options%ROWTYPE;
  v_session public.lecture_sessions%ROWTYPE;
  v_target_room UUID;
  v_side_effects JSONB;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  SELECT role INTO v_role
  FROM public.profiles
  WHERE id = auth.uid()
    AND is_active IS TRUE;

  IF v_role IS NULL OR v_role NOT IN ('faculty', 'admin') THEN
    RAISE EXCEPTION 'Only assigned faculty or admins can confirm a reschedule poll.';
  END IF;

  PERFORM pg_advisory_xact_lock(704000, 1);

  SELECT * INTO v_poll FROM public.reschedule_polls WHERE id = p_poll_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Reschedule poll not found.';
  END IF;

  IF v_poll.status IS DISTINCT FROM 'open' THEN
    RAISE EXCEPTION 'Poll is no longer open (current status: %).', v_poll.status;
  END IF;

  IF v_poll.closes_at > NOW() AND p_allow_early_close IS NOT TRUE THEN
    RAISE EXCEPTION 'Voting is still open until %. Pass p_allow_early_close := true to close and confirm early.',
      v_poll.closes_at;
  END IF;

  IF v_poll.closes_at < NOW() - INTERVAL '48 hours' THEN
    RAISE EXCEPTION 'Poll expired more than 48 hours ago and can no longer be confirmed.';
  END IF;

  SELECT * INTO v_option
  FROM public.poll_options
  WHERE id = p_option_id AND poll_id = p_poll_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Selected option does not belong to this poll.';
  END IF;

  IF v_option.proposed_date < public.today_ist() THEN
    RAISE EXCEPTION 'Cannot confirm a proposed slot in the past (%).', v_option.proposed_date;
  END IF;

  SELECT * INTO v_session
  FROM public.lecture_sessions
  WHERE id = v_poll.lecture_session_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Associated lecture session was not found.';
  END IF;

  IF v_session.faculty_id IS NULL AND v_role IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'Only an active admin can confirm a poll for a TBA (unassigned faculty) lecture session.';
  END IF;

  -- Audit C1 (HIGH): Covering faculty MUST NOT confirm polls on another faculty's lecture
  IF v_role = 'faculty' AND v_session.faculty_id IS DISTINCT FROM auth.uid() THEN
    IF v_session.covering_faculty_id = auth.uid() THEN
      RAISE EXCEPTION 'Covering faculty cannot confirm a reschedule poll. Only the primary assigned faculty or an admin can confirm it.';
    END IF;
    RAISE EXCEPTION 'Only the primary assigned faculty member or an admin can confirm this poll.';
  END IF;

  IF v_session.version IS DISTINCT FROM v_poll.expected_session_version THEN
    RAISE EXCEPTION 'This poll is stale because the lecture session was updated after the poll was created.';
  END IF;

  v_target_room := COALESCE(v_option.proposed_room_id, v_session.room_id);
  v_side_effects := jsonb_build_object(
    'confirmed_poll', jsonb_build_object(
      'poll_id', p_poll_id,
      'option_id', p_option_id
    )
  );

  PERFORM set_config('classcue.confirming_poll', 'true', true);
  PERFORM set_config('classcue.side_effects', v_side_effects::TEXT, true);

  UPDATE public.lecture_sessions
  SET session_date = v_option.proposed_date,
      start_time = v_option.proposed_start_time,
      end_time = v_option.proposed_end_time,
      room_id = v_target_room,
      original_date = COALESCE(original_date, v_session.session_date),
      original_start_time = COALESCE(original_start_time, COALESCE(v_session.pre_coverage_start_time, v_session.start_time)),
      original_end_time = COALESCE(original_end_time, COALESCE(v_session.pre_coverage_end_time, v_session.end_time)),
      original_room_id = COALESCE(original_room_id, v_session.room_id),
      status = 'rescheduled',
      change_scope = 'temporary',
      is_open_for_coverage = FALSE,
      covering_faculty_id = NULL,
      covering_course_id = NULL,
      pre_coverage_start_time = NULL,
      pre_coverage_end_time = NULL,
      reason = COALESCE(NULLIF(BTRIM(p_reason), ''), 'Confirmed via class reschedule poll')
  WHERE id = v_session.id;

  UPDATE public.poll_options
  SET is_selected = (id = p_option_id)
  WHERE poll_id = p_poll_id;

  UPDATE public.reschedule_polls
  SET status = 'confirmed',
      closes_at = LEAST(closes_at, NOW())
  WHERE id = p_poll_id;

  PERFORM set_config('classcue.confirming_poll', 'false', true);
  PERFORM set_config('classcue.side_effects', '', true);

  RETURN jsonb_build_object(
    'success', true,
    'poll_id', p_poll_id,
    'selected_option_id', p_option_id,
    'session_id', v_session.id
  );
END;
$$;

-- 6g. undo_last_lecture_change(): explicit is_active guard + TBA-safe
CREATE OR REPLACE FUNCTION public.undo_last_lecture_change(p_session_id UUID)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_caller_role TEXT;
  v_session public.lecture_sessions%ROWTYPE;
  v_latest public.change_history%ROWTYPE;
  v_prev JSONB;
  v_bt_meta JSONB;
  v_old_bt_id UUID;
  v_new_bt_id UUID;
  v_old_bt_state JSONB;
  v_bt_mode TEXT;
  v_shift_item JSONB;
  v_shift_before JSONB;
  v_shift_id UUID;
  v_shift_expected_ver INT;
  v_shift_current_ver INT;
  v_shift_ids UUID[] := ARRAY[]::UUID[];
  v_poll_id UUID;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  SELECT role INTO v_caller_role
  FROM public.profiles
  WHERE id = auth.uid()
    AND is_active IS TRUE;

  IF v_caller_role IS NULL OR v_caller_role NOT IN ('faculty', 'admin') THEN
    RAISE EXCEPTION 'Only faculty or admins can undo lecture changes.';
  END IF;

  PERFORM pg_advisory_xact_lock(704000, 1);

  SELECT * INTO v_session
  FROM public.lecture_sessions
  WHERE id = p_session_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Lecture session not found.';
  END IF;

  IF v_session.faculty_id IS NULL AND v_caller_role IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'Only an active admin can undo changes on a TBA (unassigned faculty) lecture session.';
  END IF;

  IF v_caller_role = 'faculty'
     AND v_session.faculty_id IS DISTINCT FROM auth.uid()
     AND v_session.covering_faculty_id IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'You are not authorized to undo changes on this lecture session.';
  END IF;

  SELECT * INTO v_latest
  FROM public.change_history
  WHERE lecture_session_id = p_session_id
  ORDER BY created_at DESC, id DESC
  LIMIT 1
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No change history exists for this lecture session.';
  END IF;

  IF v_latest.action_type = 'undo' OR v_latest.undone_at IS NOT NULL THEN
    RAISE EXCEPTION 'The latest change has already been undone.';
  END IF;

  IF v_caller_role <> 'admin' AND v_latest.changed_by IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'You can only undo your own most recent change.';
  END IF;

  v_prev := v_latest.previous_state;

  IF v_latest.side_effects IS NOT NULL AND (v_latest.side_effects -> 'base_timetable') IS NOT NULL THEN
    v_bt_meta := v_latest.side_effects->'base_timetable';
    v_bt_mode := v_bt_meta->>'mode';
    v_old_bt_id := (v_bt_meta->>'old_bt_id')::UUID;
    v_new_bt_id := NULLIF(v_bt_meta->>'new_bt_id', '')::UUID;
    v_old_bt_state := v_bt_meta->'old_bt_state';

    IF NOT EXISTS (SELECT 1 FROM public.base_timetable WHERE id = v_old_bt_id) THEN
      RAISE EXCEPTION 'Cannot undo permanent change: original base timetable entry no longer exists.';
    END IF;

    IF EXISTS (
      SELECT 1 FROM public.base_timetable_history
      WHERE target_base_timetable_id IN (v_old_bt_id, COALESCE(v_new_bt_id, v_old_bt_id))
        AND created_at > v_latest.created_at
    ) THEN
      RAISE EXCEPTION 'Cannot undo permanent change: the recurring base timetable was modified again after this change.';
    END IF;

    FOR v_shift_item IN
      SELECT value FROM jsonb_array_elements(COALESCE(v_latest.side_effects->'shifted_sessions', '[]'::jsonb))
    LOOP
      v_shift_id := (v_shift_item->>'id')::UUID;
      v_shift_expected_ver := (v_shift_item->>'after_version')::INT;
      SELECT version INTO v_shift_current_ver
      FROM public.lecture_sessions
      WHERE id = v_shift_id
      FOR UPDATE;

      IF NOT FOUND OR v_shift_current_ver IS DISTINCT FROM v_shift_expected_ver THEN
        RAISE EXCEPTION 'Cannot undo permanent change: a future shifted lecture session (%) was subsequently modified.', v_shift_id;
      END IF;
      v_shift_ids := array_append(v_shift_ids, v_shift_id);
    END LOOP;

    IF v_bt_mode = 'split' AND v_new_bt_id IS NOT NULL THEN
      IF EXISTS (
        SELECT 1 FROM public.lecture_sessions
        WHERE base_timetable_id = v_new_bt_id
          AND id <> p_session_id
          AND NOT (id = ANY(v_shift_ids))
      ) THEN
        RAISE EXCEPTION 'Cannot undo permanent change: other lecture sessions now depend on the new recurring timetable entry.';
      END IF;
      PERFORM set_config('classcue.deleting_bt_id', v_new_bt_id::TEXT, true);
    END IF;

    PERFORM set_config('classcue.updating_session_id', p_session_id::TEXT, true);
    PERFORM set_config('classcue.shifting_session_ids', COALESCE(array_to_string(v_shift_ids, ','), ''), true);
    PERFORM set_config('classcue.suppress_bt_notif', 'true', true);

    PERFORM set_config('classcue.bulk_permanent_shift', 'true', true);
    FOR v_shift_item IN
      SELECT value FROM jsonb_array_elements(COALESCE(v_latest.side_effects->'shifted_sessions', '[]'::jsonb))
    LOOP
      v_shift_id := (v_shift_item->>'id')::UUID;
      v_shift_before := v_shift_item->'before';

      UPDATE public.lecture_sessions
      SET base_timetable_id = NULLIF(v_shift_before->>'base_timetable_id', '')::UUID,
          session_date = (v_shift_before->>'session_date')::DATE,
          start_time = (v_shift_before->>'start_time')::TIME,
          end_time = (v_shift_before->>'end_time')::TIME,
          room_id = (v_shift_before->>'room_id')::UUID,
          change_scope = COALESCE(v_shift_before->>'change_scope', 'temporary')
      WHERE id = v_shift_id;
    END LOOP;
    PERFORM set_config('classcue.bulk_permanent_shift', 'false', true);
  END IF;

  PERFORM set_config('classcue.is_undo', 'true', true);
  PERFORM set_config('classcue.reverts_history_id', v_latest.id::TEXT, true);

  UPDATE public.lecture_sessions
  SET base_timetable_id = NULLIF(v_prev->>'base_timetable_id', '')::UUID,
      session_date = (v_prev->>'session_date')::DATE,
      start_time = (v_prev->>'start_time')::TIME,
      end_time = (v_prev->>'end_time')::TIME,
      room_id = (v_prev->>'room_id')::UUID,
      batch = COALESCE(v_prev->>'batch', batch),
      original_date = NULLIF(v_prev->>'original_date', '')::DATE,
      original_start_time = NULLIF(v_prev->>'original_start_time', '')::TIME,
      original_end_time = NULLIF(v_prev->>'original_end_time', '')::TIME,
      original_room_id = NULLIF(v_prev->>'original_room_id', '')::UUID,
      status = v_prev->>'status',
      change_scope = COALESCE(v_prev->>'change_scope', 'temporary'),
      reason = v_prev->>'reason',
      is_open_for_coverage = COALESCE((v_prev->>'is_open_for_coverage')::BOOLEAN, FALSE),
      covering_faculty_id = NULLIF(v_prev->>'covering_faculty_id', '')::UUID,
      covering_course_id = NULLIF(v_prev->>'covering_course_id', '')::UUID,
      pre_coverage_start_time = NULLIF(v_prev->>'pre_coverage_start_time', '')::TIME,
      pre_coverage_end_time = NULLIF(v_prev->>'pre_coverage_end_time', '')::TIME
  WHERE id = p_session_id;

  IF v_bt_meta IS NOT NULL THEN
    IF v_bt_mode = 'split' AND v_new_bt_id IS NOT NULL THEN
      DELETE FROM public.base_timetable WHERE id = v_new_bt_id;
    END IF;

    UPDATE public.base_timetable
    SET day_of_week = (v_old_bt_state->>'day_of_week')::INT,
        start_time = (v_old_bt_state->>'start_time')::TIME,
        end_time = (v_old_bt_state->>'end_time')::TIME,
        room_id = (v_old_bt_state->>'room_id')::UUID,
        effective_from = (v_old_bt_state->>'effective_from')::DATE,
        effective_to = NULLIF(v_old_bt_state->>'effective_to', '')::DATE
    WHERE id = v_old_bt_id;
  END IF;

  IF v_latest.side_effects IS NOT NULL AND (v_latest.side_effects -> 'confirmed_poll') IS NOT NULL THEN
    v_poll_id := (v_latest.side_effects->'confirmed_poll'->>'poll_id')::UUID;
    PERFORM set_config('classcue.confirming_poll', 'true', true);
    UPDATE public.poll_options SET is_selected = FALSE WHERE poll_id = v_poll_id;
    UPDATE public.reschedule_polls SET status = 'cancelled_fallback' WHERE id = v_poll_id;
    PERFORM set_config('classcue.confirming_poll', 'false', true);
  END IF;

  PERFORM set_config('classcue.is_undo', 'false', true);
  PERFORM set_config('classcue.reverts_history_id', '', true);
  PERFORM set_config('classcue.deleting_bt_id', '', true);
  PERFORM set_config('classcue.updating_session_id', '', true);
  PERFORM set_config('classcue.shifting_session_ids', '', true);
  PERFORM set_config('classcue.suppress_bt_notif', 'false', true);

  UPDATE public.change_history
  SET undone_at = NOW()
  WHERE id = v_latest.id;

  RETURN jsonb_build_object(
    'success', true,
    'reverted_history_id', v_latest.id,
    'restored_status', v_prev->>'status',
    'reverted_base_timetable', (v_bt_meta IS NOT NULL)
  );
END;
$$;

-- 6h. get_poll_results(): explicit is_active guard + elective-filtered student authorization
CREATE OR REPLACE FUNCTION public.get_poll_results(p_poll_id UUID)
RETURNS TABLE (
  option_id UUID,
  proposed_date DATE,
  proposed_start_time TIME,
  proposed_end_time TIME,
  proposed_room_id UUID,
  is_selected BOOLEAN,
  vote_count BIGINT,
  voted_by_me BOOLEAN,
  poll_status TEXT,
  closes_at TIMESTAMPTZ,
  is_voting_open BOOLEAN
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_role TEXT;
  v_cohort UUID;
  v_batch TEXT;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  SELECT role, cohort_id, lab_batch
  INTO v_role, v_cohort, v_batch
  FROM public.profiles
  WHERE id = auth.uid()
    AND is_active IS TRUE;

  IF NOT EXISTS (
    SELECT 1
    FROM public.reschedule_polls rp
    JOIN public.lecture_sessions ls ON ls.id = rp.lecture_session_id
    WHERE rp.id = p_poll_id
      AND (
        v_role = 'admin'
        OR (v_role = 'faculty' AND (ls.faculty_id = auth.uid() OR ls.covering_faculty_id = auth.uid()))
        OR (
          v_role = 'cr'
          AND EXISTS (
            SELECT 1 FROM public.course_cohorts cc
            WHERE cc.course_id = ls.course_id AND cc.cohort_id = v_cohort
          )
        )
        OR (
          v_role = 'student'
          AND (ls.batch = 'ALL' OR ls.batch = v_batch)
          AND (
            public.student_can_view_course(auth.uid(), v_cohort, ls.course_id)
            OR (
              ls.covering_course_id IS NOT NULL
              AND public.student_can_view_course(auth.uid(), v_cohort, ls.covering_course_id)
            )
          )
        )
      )
  ) THEN
    RAISE EXCEPTION 'Not authorized to view results for this poll.';
  END IF;

  RETURN QUERY
  SELECT
    po.id AS option_id,
    po.proposed_date,
    po.proposed_start_time,
    po.proposed_end_time,
    po.proposed_room_id,
    po.is_selected,
    COUNT(pv.student_id)::BIGINT AS vote_count,
    BOOL_OR(pv.student_id = auth.uid()) IS TRUE AS voted_by_me,
    rp.status AS poll_status,
    rp.closes_at,
    (rp.status = 'open' AND rp.closes_at > NOW()) AS is_voting_open
  FROM public.reschedule_polls rp
  JOIN public.poll_options po ON po.poll_id = rp.id
  LEFT JOIN public.poll_votes pv ON pv.poll_id = po.poll_id AND pv.option_id = po.id
  WHERE rp.id = p_poll_id
  GROUP BY
    po.id, po.proposed_date, po.proposed_start_time, po.proposed_end_time,
    po.proposed_room_id, po.is_selected, rp.status, rp.closes_at
  ORDER BY po.proposed_date, po.proposed_start_time;
END;
$$;

-- ============================================================================
-- 7. SPLIT ELECTIVES RPCS (get_my_elective_options, set_student_electives,
--    admin_set_student_electives)
-- ============================================================================

-- 7a. Student: fetch active cohort electives with enrollment status & weekly slot summary
CREATE OR REPLACE FUNCTION public.get_my_elective_options()
RETURNS TABLE (
  course_id UUID,
  course_code TEXT,
  course_name TEXT,
  default_semester INT,
  has_lab BOOLEAN,
  curriculum_tag TEXT,
  is_enrolled BOOLEAN,
  weekly_slots TEXT
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_role TEXT;
  v_cohort_id UUID;
  v_lab_batch TEXT;
  v_today DATE := public.today_ist();
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  SELECT p.role, p.cohort_id, p.lab_batch
  INTO v_role, v_cohort_id, v_lab_batch
  FROM public.profiles p
  WHERE p.id = auth.uid()
    AND p.is_active IS TRUE;

  IF v_role IS DISTINCT FROM 'student' OR v_cohort_id IS NULL THEN
    RAISE EXCEPTION 'Only active students with an assigned cohort can view their elective options.';
  END IF;

  RETURN QUERY
  SELECT
    c.id AS course_id,
    c.code AS course_code,
    c.name AS course_name,
    c.default_semester,
    c.has_lab,
    c.curriculum_tag,
    EXISTS (
      SELECT 1
      FROM public.student_electives se
      WHERE se.student_id = auth.uid()
        AND se.course_id = c.id
    ) AS is_enrolled,
    COALESCE((
      SELECT string_agg(
        (CASE s.day_of_week
          WHEN 1 THEN 'Mon'
          WHEN 2 THEN 'Tue'
          WHEN 3 THEN 'Wed'
          WHEN 4 THEN 'Thu'
          WHEN 5 THEN 'Fri'
          WHEN 6 THEN 'Sat'
          ELSE 'Day ' || s.day_of_week
        END)
        || ' ' || to_char(s.start_time, 'HH24:MI')
        || '–' || to_char(s.end_time, 'HH24:MI')
        || COALESCE(' (' || s.room_number || ')', ''),
        ', '
        ORDER BY s.day_of_week, s.start_time
      )
      FROM (
        SELECT DISTINCT bt.day_of_week, bt.start_time, bt.end_time, r.room_number
        FROM public.base_timetable bt
        LEFT JOIN public.rooms r ON r.id = bt.room_id
        WHERE bt.course_id = c.id
          AND (bt.effective_to IS NULL OR bt.effective_to >= v_today)
          AND (bt.batch = 'ALL' OR bt.batch = v_lab_batch)
      ) s
    ), '') AS weekly_slots
  FROM public.courses c
  JOIN public.course_cohorts cc ON cc.course_id = c.id
  WHERE cc.cohort_id = v_cohort_id
    AND c.is_elective IS TRUE
    AND c.is_active IS TRUE
  ORDER BY c.code ASC;
END;
$$;

-- 7b. Internal helper: validate & apply student elective selections under unified advisory lock
CREATE OR REPLACE FUNCTION public._apply_student_electives(
  p_student_id UUID,
  p_course_ids UUID[]
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_student public.profiles%ROWTYPE;
  v_today DATE := public.today_ist();
  v_clean_ids UUID[];
  v_invalid_code TEXT;
  v_clash RECORD;
BEGIN
  IF p_student_id IS NULL THEN
    RAISE EXCEPTION 'p_student_id is required.';
  END IF;

  -- Serialize with base_timetable & lecture_sessions writes to prevent parallel-elective races
  PERFORM pg_advisory_xact_lock(704000, 1);

  SELECT * INTO v_student
  FROM public.profiles
  WHERE id = p_student_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Student profile not found.';
  END IF;

  IF v_student.role IS DISTINCT FROM 'student' OR v_student.cohort_id IS NULL THEN
    RAISE EXCEPTION 'Electives can only be assigned to a student account with a cohort.';
  END IF;

  SELECT COALESCE(array_agg(DISTINCT cid), ARRAY[]::UUID[])
  INTO v_clean_ids
  FROM unnest(COALESCE(p_course_ids, ARRAY[]::UUID[])) AS cid
  WHERE cid IS NOT NULL;

  -- Validate every selected course is an active elective linked to the student's cohort
  IF COALESCE(array_length(v_clean_ids, 1), 0) > 0 THEN
    SELECT COALESCE(c.code, req.cid::TEXT)
    INTO v_invalid_code
    FROM unnest(v_clean_ids) AS req(cid)
    LEFT JOIN public.courses c ON c.id = req.cid
    LEFT JOIN public.course_cohorts cc
      ON cc.course_id = req.cid
     AND cc.cohort_id = v_student.cohort_id
    WHERE c.id IS NULL
       OR c.is_active IS NOT TRUE
       OR c.is_elective IS NOT TRUE
       OR cc.cohort_id IS NULL
    LIMIT 1;

    IF v_invalid_code IS NOT NULL THEN
      RAISE EXCEPTION 'Course % is not an active elective offered to this cohort.', v_invalid_code;
    END IF;
  END IF;

  -- Reject overlapping electives in active base_timetable
  IF COALESCE(array_length(v_clean_ids, 1), 0) > 1 THEN
    SELECT
      c1.code AS code_a,
      c1.name AS name_a,
      c2.code AS code_b,
      c2.name AS name_b,
      (CASE bt1.day_of_week
        WHEN 1 THEN 'Monday'
        WHEN 2 THEN 'Tuesday'
        WHEN 3 THEN 'Wednesday'
        WHEN 4 THEN 'Thursday'
        WHEN 5 THEN 'Friday'
        WHEN 6 THEN 'Saturday'
        ELSE 'Day ' || bt1.day_of_week
      END) AS day_label,
      GREATEST(bt1.start_time, bt2.start_time) AS overlap_start,
      LEAST(bt1.end_time, bt2.end_time) AS overlap_end
    INTO v_clash
    FROM public.base_timetable bt1
    JOIN public.base_timetable bt2
      ON bt1.course_id < bt2.course_id
     AND bt1.day_of_week = bt2.day_of_week
     AND bt1.start_time < bt2.end_time
     AND bt1.end_time > bt2.start_time
     AND GREATEST(bt1.effective_from, v_today) <= COALESCE(bt2.effective_to, 'infinity'::DATE)
     AND GREATEST(bt2.effective_from, v_today) <= COALESCE(bt1.effective_to, 'infinity'::DATE)
    JOIN public.courses c1 ON c1.id = bt1.course_id
    JOIN public.courses c2 ON c2.id = bt2.course_id
    WHERE bt1.course_id = ANY(v_clean_ids)
      AND bt2.course_id = ANY(v_clean_ids)
      AND (bt1.effective_to IS NULL OR bt1.effective_to >= v_today)
      AND (bt2.effective_to IS NULL OR bt2.effective_to >= v_today)
      AND (bt1.batch = 'ALL' OR bt1.batch = v_student.lab_batch)
      AND (bt2.batch = 'ALL' OR bt2.batch = v_student.lab_batch)
    ORDER BY bt1.day_of_week, overlap_start
    LIMIT 1;

    IF FOUND THEN
      RAISE EXCEPTION 'Elective clash: % (%) and % (%) overlap on % (%–%). Please select only one of them.',
        v_clash.code_a, v_clash.name_a, v_clash.code_b, v_clash.name_b,
        v_clash.day_label, to_char(v_clash.overlap_start, 'HH24:MI'), to_char(v_clash.overlap_end, 'HH24:MI');
    END IF;

    -- Reject overlapping electives in upcoming non-cancelled lecture_sessions
    SELECT
      c1.code AS code_a,
      c1.name AS name_a,
      c2.code AS code_b,
      c2.name AS name_b,
      ls1.session_date,
      GREATEST(ls1.start_time, ls2.start_time) AS overlap_start,
      LEAST(ls1.end_time, ls2.end_time) AS overlap_end
    INTO v_clash
    FROM public.lecture_sessions ls1
    JOIN public.lecture_sessions ls2
      ON ls1.session_date = ls2.session_date
     AND COALESCE(ls1.covering_course_id, ls1.course_id) < COALESCE(ls2.covering_course_id, ls2.course_id)
     AND ls1.start_time < ls2.end_time
     AND ls1.end_time > ls2.start_time
    JOIN public.courses c1 ON c1.id = COALESCE(ls1.covering_course_id, ls1.course_id)
    JOIN public.courses c2 ON c2.id = COALESCE(ls2.covering_course_id, ls2.course_id)
    WHERE ls1.session_date >= v_today
      AND ls1.status IN ('scheduled', 'rescheduled', 'covered')
      AND ls2.status IN ('scheduled', 'rescheduled', 'covered')
      AND COALESCE(ls1.covering_course_id, ls1.course_id) = ANY(v_clean_ids)
      AND COALESCE(ls2.covering_course_id, ls2.course_id) = ANY(v_clean_ids)
      AND (ls1.batch = 'ALL' OR ls1.batch = v_student.lab_batch)
      AND (ls2.batch = 'ALL' OR ls2.batch = v_student.lab_batch)
    ORDER BY ls1.session_date, overlap_start
    LIMIT 1;

    IF FOUND THEN
      RAISE EXCEPTION 'Elective clash: % (%) and % (%) have overlapping upcoming sessions on % (%–%). Please select only one of them.',
        v_clash.code_a, v_clash.name_a, v_clash.code_b, v_clash.name_b,
        to_char(v_clash.session_date, 'Dy DD Mon'),
        to_char(v_clash.overlap_start, 'HH24:MI'), to_char(v_clash.overlap_end, 'HH24:MI');
    END IF;

    -- Reject overlapping electives between upcoming lecture_sessions and unmaterialized base_timetable slots
    SELECT
      c1.code AS code_a,
      c1.name AS name_a,
      c2.code AS code_b,
      c2.name AS name_b,
      ls.session_date,
      GREATEST(ls.start_time, bt.start_time) AS overlap_start,
      LEAST(ls.end_time, bt.end_time) AS overlap_end
    INTO v_clash
    FROM public.lecture_sessions ls
    JOIN public.base_timetable bt
      ON bt.course_id = ANY(v_clean_ids)
     AND bt.course_id <> COALESCE(ls.covering_course_id, ls.course_id)
     AND bt.day_of_week = EXTRACT(ISODOW FROM ls.session_date)::INT
     AND bt.effective_from <= ls.session_date
     AND (bt.effective_to IS NULL OR bt.effective_to >= ls.session_date)
     AND ls.start_time < bt.end_time
     AND ls.end_time > bt.start_time
     AND (bt.batch = 'ALL' OR bt.batch = v_student.lab_batch)
     AND NOT EXISTS (
       SELECT 1 FROM public.lecture_sessions ls_mat
       WHERE ls_mat.base_timetable_id = bt.id
         AND (ls_mat.session_date = ls.session_date OR ls_mat.original_date = ls.session_date)
     )
    JOIN public.courses c1 ON c1.id = COALESCE(ls.covering_course_id, ls.course_id)
    JOIN public.courses c2 ON c2.id = bt.course_id
    WHERE ls.session_date >= v_today
      AND ls.status IN ('scheduled', 'rescheduled', 'covered')
      AND COALESCE(ls.covering_course_id, ls.course_id) = ANY(v_clean_ids)
      AND (ls.batch = 'ALL' OR ls.batch = v_student.lab_batch)
    ORDER BY ls.session_date, overlap_start
    LIMIT 1;

    IF FOUND THEN
      RAISE EXCEPTION 'Elective clash: % (%) and % (%) overlap on % (%–%). Please select only one of them.',
        v_clash.code_a, v_clash.name_a, v_clash.code_b, v_clash.name_b,
        to_char(v_clash.session_date, 'Dy DD Mon'),
        to_char(v_clash.overlap_start, 'HH24:MI'), to_char(v_clash.overlap_end, 'HH24:MI');
    END IF;
  END IF;

  -- Sync selections for this student's current cohort (preserves historical past-cohort records)
  DELETE FROM public.student_electives se
  WHERE se.student_id = p_student_id
    AND se.course_id IN (
      SELECT cc.course_id
      FROM public.course_cohorts cc
      JOIN public.courses c ON c.id = cc.course_id
      WHERE cc.cohort_id = v_student.cohort_id
        AND c.is_elective IS TRUE
    )
    AND NOT (se.course_id = ANY(v_clean_ids));

  IF COALESCE(array_length(v_clean_ids, 1), 0) > 0 THEN
    INSERT INTO public.student_electives (student_id, course_id)
    SELECT p_student_id, cid
    FROM unnest(v_clean_ids) AS cid
    ON CONFLICT (student_id, course_id) DO NOTHING;
  END IF;

  RETURN jsonb_build_object(
    'success', true,
    'student_id', p_student_id,
    'course_ids', to_jsonb(v_clean_ids),
    'enrolled_count', COALESCE(array_length(v_clean_ids, 1), 0)
  );
END;
$$;

-- 7c. Student RPC: self-select cohort electives
CREATE OR REPLACE FUNCTION public.set_student_electives(
  p_course_ids UUID[]
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_role TEXT;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required.';
  END IF;

  SELECT role INTO v_role
  FROM public.profiles
  WHERE id = auth.uid()
    AND is_active IS TRUE;

  IF v_role IS DISTINCT FROM 'student' THEN
    RAISE EXCEPTION 'Only active students can update their own electives.';
  END IF;

  RETURN public._apply_student_electives(auth.uid(), p_course_ids);
END;
$$;

-- 7d. Admin RPC: assign/override a student's cohort electives
CREATE OR REPLACE FUNCTION public.admin_set_student_electives(
  p_student_id UUID,
  p_course_ids UUID[]
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF public.current_user_role() IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'Only active admins can manage student elective enrollments.';
  END IF;

  RETURN public._apply_student_electives(p_student_id, p_course_ids);
END;
$$;

-- ============================================================================
-- 8. ADMIN USER, COHORT, OVERVIEW & REASSIGNMENT RPCS (D1, D6, D7 + TBA)
-- ============================================================================

-- 8a. Audit D6: admin_list_users() now returns faculty_type
DROP FUNCTION IF EXISTS public.admin_list_users();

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
  faculty_type TEXT,
  is_active BOOLEAN
)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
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
    p.faculty_type,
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

-- 8b. Audit D6: admin_update_user_profile() permits keeping unchanged inactive cohort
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
SET search_path = public, pg_temp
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

  v_new_role := LOWER(COALESCE(NULLIF(BTRIM(p_role), ''), v_target.role));
  IF v_new_role NOT IN ('student', 'cr', 'faculty', 'admin') THEN
    RAISE EXCEPTION 'Role must be student, cr, faculty, or admin.';
  END IF;

  v_new_name := COALESCE(NULLIF(BTRIM(p_full_name), ''), v_target.full_name);
  IF char_length(v_new_name) < 2 OR char_length(v_new_name) > 100 THEN
    RAISE EXCEPTION 'Full name must be between 2 and 100 characters.';
  END IF;

  v_new_active := COALESCE(p_is_active, v_target.is_active);

  IF p_user_id = auth.uid() AND (v_new_role <> 'admin' OR v_new_active IS NOT TRUE) THEN
    RAISE EXCEPTION 'You cannot demote or deactivate your own admin account.';
  END IF;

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

  IF v_target.role = 'faculty' AND v_new_role <> 'faculty' AND EXISTS (
    SELECT 1 FROM public.lecture_sessions ls
    WHERE ls.faculty_id = p_user_id OR ls.covering_faculty_id = p_user_id
  ) THEN
    RAISE EXCEPTION 'This faculty member has lecture history, so their role cannot change. Deactivate the account instead.';
  END IF;

  v_new_ftype := NULL;

  IF v_new_role = 'student' THEN
    v_new_cohort := COALESCE(p_cohort_id, v_target.cohort_id);
    IF v_new_cohort IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.cohorts c
      WHERE c.id = v_new_cohort
        AND (
          c.is_active IS TRUE
          OR (v_target.cohort_id IS NOT DISTINCT FROM v_new_cohort)
        )
    ) THEN
      RAISE EXCEPTION 'Student accounts require a valid active cohort_id.';
    END IF;
    v_new_batch := UPPER(BTRIM(COALESCE(p_lab_batch, NULLIF(v_target.lab_batch, 'ALL'), '')));
    IF v_new_batch NOT IN ('B1', 'B2') THEN
      RAISE EXCEPTION 'Student accounts require lab_batch B1 or B2.';
    END IF;
    v_new_fcode := NULL;

  ELSIF v_new_role = 'cr' THEN
    v_new_cohort := COALESCE(p_cohort_id, v_target.cohort_id);
    IF v_new_cohort IS NULL OR NOT EXISTS (
      SELECT 1 FROM public.cohorts c
      WHERE c.id = v_new_cohort
        AND (
          c.is_active IS TRUE
          OR (v_target.cohort_id IS NOT DISTINCT FROM v_new_cohort)
        )
    ) THEN
      RAISE EXCEPTION 'CR accounts require a valid active cohort_id.';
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

-- 8c. admin_manage_cohort(): exposes timetable_status, timetable_version_label, curriculum_tag
DROP FUNCTION IF EXISTS public.admin_manage_cohort(TEXT, UUID, TEXT, TEXT, BOOLEAN, TEXT, INT);
DROP FUNCTION IF EXISTS public.admin_manage_cohort(TEXT, UUID, TEXT, TEXT, BOOLEAN, TEXT, INT, TEXT, TEXT, TEXT);

CREATE OR REPLACE FUNCTION public.admin_manage_cohort(
  p_action TEXT,
  p_cohort_id UUID DEFAULT NULL,
  p_code TEXT DEFAULT NULL,
  p_name TEXT DEFAULT NULL,
  p_is_active BOOLEAN DEFAULT NULL,
  p_program TEXT DEFAULT NULL,
  p_semester INT DEFAULT NULL,
  p_timetable_status TEXT DEFAULT NULL,
  p_timetable_version_label TEXT DEFAULT NULL,
  p_curriculum_tag TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_act TEXT := LOWER(BTRIM(COALESCE(p_action, '')));
  v_code TEXT := UPPER(NULLIF(BTRIM(COALESCE(p_code, '')), ''));
  v_name TEXT := NULLIF(BTRIM(COALESCE(p_name, '')), '');
  v_program TEXT := NULLIF(BTRIM(COALESCE(p_program, '')), '');
  v_tt_status TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_timetable_status, '')), ''));
  v_row public.cohorts%ROWTYPE;
BEGIN
  IF public.current_user_role() IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'Only active admins can manage cohorts.';
  END IF;

  IF p_semester IS NOT NULL AND (p_semester < 1 OR p_semester > 12) THEN
    RAISE EXCEPTION 'p_semester must be between 1 and 12.';
  END IF;

  IF v_tt_status IS NOT NULL AND v_tt_status NOT IN ('official', 'provisional') THEN
    RAISE EXCEPTION 'p_timetable_status must be official or provisional.';
  END IF;

  IF v_act = 'create' THEN
    IF v_code IS NULL OR v_name IS NULL THEN
      RAISE EXCEPTION 'Both code and name are required to create a cohort.';
    END IF;

    IF p_semester IS NULL THEN
      RAISE EXCEPTION 'p_semester (1 to 12) is required to create a cohort.';
    END IF;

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

    INSERT INTO public.cohorts (
      code, name, program, semester, is_active,
      timetable_status, timetable_version_label, curriculum_tag
    ) VALUES (
      v_code,
      v_name,
      v_program,
      p_semester,
      COALESCE(p_is_active, TRUE),
      COALESCE(v_tt_status, 'official'),
      NULLIF(BTRIM(COALESCE(p_timetable_version_label, '')), ''),
      COALESCE(NULLIF(BTRIM(COALESCE(p_curriculum_tag, '')), ''), 'OB-32')
    )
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
        is_active = COALESCE(p_is_active, is_active),
        timetable_status = COALESCE(v_tt_status, timetable_status),
        timetable_version_label = CASE
          WHEN p_timetable_version_label IS NOT NULL THEN NULLIF(BTRIM(p_timetable_version_label), '')
          ELSE timetable_version_label
        END,
        curriculum_tag = CASE
          WHEN p_curriculum_tag IS NOT NULL THEN NULLIF(BTRIM(p_curriculum_tag), '')
          ELSE curriculum_tag
        END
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
    'is_active', v_row.is_active,
    'timetable_status', v_row.timetable_status,
    'timetable_version_label', v_row.timetable_version_label,
    'curriculum_tag', v_row.curriculum_tag
  );
END;
$$;

-- 8d. Audit D7: Server-side exact admin overview counts (eliminates 1,000-row PostgREST cap)
CREATE OR REPLACE FUNCTION public.admin_overview_counts()
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_today DATE := public.today_ist();
  v_total_sessions BIGINT;
  v_upcoming_sessions BIGINT;
  v_tba_sessions BIGINT;
  v_base_slots BIGINT;
  v_tba_base_slots BIGINT;
  v_open_polls BIGINT;
  v_stale_polls BIGINT;
  v_active_cohorts BIGINT;
  v_provisional_cohorts BIGINT;
BEGIN
  IF public.current_user_role() IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'Only active admins can view overview counts.';
  END IF;

  SELECT
    COUNT(*),
    COUNT(*) FILTER (WHERE session_date >= v_today),
    COUNT(*) FILTER (WHERE session_date >= v_today AND faculty_id IS NULL)
  INTO v_total_sessions, v_upcoming_sessions, v_tba_sessions
  FROM public.lecture_sessions;

  SELECT
    COUNT(*),
    COUNT(*) FILTER (WHERE faculty_id IS NULL AND (effective_to IS NULL OR effective_to >= v_today))
  INTO v_base_slots, v_tba_base_slots
  FROM public.base_timetable;

  SELECT
    COUNT(*) FILTER (WHERE status = 'open'),
    COUNT(*) FILTER (WHERE status = 'open' AND closes_at < NOW() - INTERVAL '48 hours')
  INTO v_open_polls, v_stale_polls
  FROM public.reschedule_polls;

  SELECT
    COUNT(*) FILTER (WHERE is_active IS TRUE),
    COUNT(*) FILTER (WHERE is_active IS TRUE AND timetable_status = 'provisional')
  INTO v_active_cohorts, v_provisional_cohorts
  FROM public.cohorts;

  RETURN jsonb_build_object(
    'total_sessions', v_total_sessions,
    'upcoming_sessions', v_upcoming_sessions,
    'tba_upcoming_sessions', v_tba_sessions,
    'base_slots', v_base_slots,
    'tba_base_slots', v_tba_base_slots,
    'open_polls', v_open_polls,
    'stale_polls', v_stale_polls,
    'active_cohorts', v_active_cohorts,
    'provisional_cohorts', v_provisional_cohorts
  );
END;
$$;

-- 8e. reassign_course_faculty(): supports p_old_faculty_id IS NULL (assigning TBA slots)
--     AND Audit D1 fix (retains outgoing faculty in course_faculty until future handover date)
DROP FUNCTION IF EXISTS public.reassign_course_faculty(UUID, UUID, UUID, DATE, TEXT);

CREATE OR REPLACE FUNCTION public.reassign_course_faculty(
  p_course_id UUID,
  p_old_faculty_id UUID DEFAULT NULL,
  p_new_faculty_id UUID DEFAULT NULL,
  p_effective_from DATE DEFAULT NULL,
  p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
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
  v_notif_title TEXT;
  v_notif_body TEXT;
BEGIN
  IF public.current_user_role() IS DISTINCT FROM 'admin' THEN
    RAISE EXCEPTION 'Only active admins can reassign course faculty.';
  END IF;

  IF p_course_id IS NULL OR p_new_faculty_id IS NULL THEN
    RAISE EXCEPTION 'p_course_id and p_new_faculty_id are required.';
  END IF;

  IF p_old_faculty_id IS NOT NULL AND p_old_faculty_id = p_new_faculty_id THEN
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

  SELECT full_name INTO v_new_name
  FROM public.profiles
  WHERE id = p_new_faculty_id AND role = 'faculty' AND is_active IS TRUE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'New faculty must be an active faculty profile.';
  END IF;

  IF p_old_faculty_id IS NULL THEN
    -- TBA assignment mode: verify TBA slots/sessions exist or course currently has no faculty
    IF NOT EXISTS (
      SELECT 1 FROM public.base_timetable
      WHERE course_id = p_course_id
        AND faculty_id IS NULL
        AND (effective_to IS NULL OR effective_to >= v_eff_from)
    ) AND NOT EXISTS (
      SELECT 1 FROM public.lecture_sessions
      WHERE course_id = p_course_id
        AND faculty_id IS NULL
        AND session_date >= v_eff_from
    ) AND EXISTS (
      SELECT 1 FROM public.course_faculty
      WHERE course_id = p_course_id
    ) THEN
      RAISE EXCEPTION 'No unassigned (TBA) slots or sessions found for % from % onward.',
        v_course_code, v_eff_from;
    END IF;
  ELSE
    SELECT full_name INTO v_old_name
    FROM public.profiles
    WHERE id = p_old_faculty_id AND role = 'faculty';
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Old faculty profile not found.';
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

    SELECT COALESCE(is_primary, FALSE) INTO v_old_primary
    FROM public.course_faculty
    WHERE course_id = p_course_id AND faculty_id = p_old_faculty_id;
  END IF;

  -- 1. Grant new faculty assignment FIRST (non-primary initially to respect uq_one_primary_faculty_per_course)
  INSERT INTO public.course_faculty (course_id, faculty_id, is_primary)
  VALUES (p_course_id, p_new_faculty_id, FALSE)
  ON CONFLICT (course_id, faculty_id) DO NOTHING;

  PERFORM set_config('classcue.suppress_bt_notif', 'true', true);
  PERFORM set_config('classcue.bulk_permanent_shift', 'true', true);

  -- 2. Split or update matching active base_timetable rows + their future materialized sessions
  FOR v_bt IN
    SELECT * FROM public.base_timetable
    WHERE course_id = p_course_id
      AND (
        (p_old_faculty_id IS NULL AND faculty_id IS NULL)
        OR (p_old_faculty_id IS NOT NULL AND faculty_id = p_old_faculty_id)
      )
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

  -- 3. Update any remaining standalone/unlinked future sessions
  UPDATE public.lecture_sessions
  SET faculty_id = p_new_faculty_id
  WHERE course_id = p_course_id
    AND (
      (p_old_faculty_id IS NULL AND faculty_id IS NULL)
      OR (p_old_faculty_id IS NOT NULL AND faculty_id = p_old_faculty_id)
    )
    AND session_date >= v_eff_from;

  GET DIAGNOSTICS v_extra_count = ROW_COUNT;
  v_sess_updated := v_sess_updated + v_extra_count;

  PERFORM set_config('classcue.shifting_session_ids', '', true);
  PERFORM set_config('classcue.bulk_permanent_shift', 'false', true);
  PERFORM set_config('classcue.suppress_bt_notif', 'false', true);

  -- 4. Update course_faculty ownership (Audit D1: preserve old faculty on future-dated handovers!)
  IF p_old_faculty_id IS NOT NULL THEN
    IF v_eff_from <= v_today THEN
      DELETE FROM public.course_faculty
      WHERE course_id = p_course_id
        AND faculty_id = p_old_faculty_id;
    ELSIF v_old_primary THEN
      -- Future handover: demote outgoing faculty to non-primary so they keep coverage/edit access until handover
      UPDATE public.course_faculty
      SET is_primary = FALSE
      WHERE course_id = p_course_id
        AND faculty_id = p_old_faculty_id;
    END IF;

    IF v_old_primary OR NOT EXISTS (
      SELECT 1 FROM public.course_faculty
      WHERE course_id = p_course_id AND is_primary IS TRUE
    ) THEN
      UPDATE public.course_faculty
      SET is_primary = TRUE
      WHERE course_id = p_course_id
        AND faculty_id = p_new_faculty_id;
    END IF;
  ELSE
    -- TBA assignment: promote new faculty to primary if course has no primary yet
    IF NOT EXISTS (
      SELECT 1 FROM public.course_faculty
      WHERE course_id = p_course_id AND is_primary IS TRUE
    ) THEN
      UPDATE public.course_faculty
      SET is_primary = TRUE
      WHERE course_id = p_course_id
        AND faculty_id = p_new_faculty_id;
    END IF;
  END IF;

  -- 5. Notify cohort CRs, elective-eligible students, and involved faculty once
  IF p_old_faculty_id IS NULL THEN
    v_notif_title := v_course_code || ' Faculty Assigned';
    v_notif_body := v_new_name || ' has been assigned to ' || v_course_code || ' (' || v_course_name
      || ') from ' || to_char(v_eff_from, 'DD Mon YYYY') || '.'
      || COALESCE(' Note: ' || NULLIF(BTRIM(p_reason), ''), '');
  ELSE
    v_notif_title := v_course_code || ' Faculty Updated';
    v_notif_body := v_new_name || ' will take over ' || v_course_code || ' (' || v_course_name
      || ') from ' || to_char(v_eff_from, 'DD Mon YYYY') || ' (previously ' || v_old_name || ').'
      || COALESCE(' Note: ' || NULLIF(BTRIM(p_reason), ''), '');
  END IF;

  INSERT INTO public.notifications (user_id, lecture_session_id, title, body, type)
  SELECT DISTINCT p.id, NULL::UUID, v_notif_title, v_notif_body, 'reminder'
  FROM public.profiles p
  WHERE p.is_active IS TRUE
    AND (
      p.id = p_new_faculty_id
      OR (p_old_faculty_id IS NOT NULL AND p.id = p_old_faculty_id)
      OR (
        p.role = 'cr'
        AND EXISTS (
          SELECT 1 FROM public.course_cohorts cc
          WHERE cc.course_id = p_course_id AND cc.cohort_id = p.cohort_id
        )
      )
      OR (
        p.role = 'student'
        AND public.student_can_view_course(p.id, p.cohort_id, p_course_id)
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
    'updated_sessions', v_sess_updated,
    'old_faculty_retained_until_handover', (p_old_faculty_id IS NOT NULL AND v_eff_from > v_today)
  );
END;
$$;

-- ============================================================================
-- 9. ATOMIC SEMESTER ROLLOVER RPC: import_semester_timetable()
--    Supports: TBA faculty, row-level is_elective, 'mentoring' session_type,
--              provisional/official status + version label, Smart Parallel-Elective
--              Rule, and p_prune_stale_course_cohorts (Audit D2 & D3).
-- ============================================================================
DROP FUNCTION IF EXISTS public.import_semester_timetable(DATE, DATE, JSONB, BOOLEAN, INT, BOOLEAN);
DROP FUNCTION IF EXISTS public.import_semester_timetable(DATE, DATE, JSONB, BOOLEAN, INT, BOOLEAN, TEXT, TEXT, BOOLEAN);

CREATE OR REPLACE FUNCTION public.import_semester_timetable(
  p_effective_from DATE,
  p_effective_to DATE DEFAULT NULL,
  p_rows JSONB DEFAULT '[]'::jsonb,
  p_replace_existing BOOLEAN DEFAULT TRUE,
  p_generate_days INT DEFAULT 21,
  p_dry_run BOOLEAN DEFAULT TRUE,
  p_timetable_status TEXT DEFAULT NULL,
  p_timetable_version_label TEXT DEFAULT NULL,
  p_prune_stale_course_cohorts BOOLEAN DEFAULT FALSE
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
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
  v_elective_raw TEXT;
  v_is_elective BOOLEAN;
  v_is_elective_explicit BOOLEAN;
  v_existing_elective BOOLEAN;
  -- Rollover tracking
  v_tt_status TEXT := LOWER(NULLIF(BTRIM(COALESCE(p_timetable_status, '')), ''));
  v_affected_cohort_ids UUID[] := ARRAY[]::UUID[];
  v_csv_course_codes TEXT[] := ARRAY[]::TEXT[];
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
  v_tba_slots INT := 0;
  v_pruned_course_cohorts INT := 0;
  v_pruned_step INT := 0;
  v_generated_sessions INT := 0;
  v_gen_end DATE;
  v_shared_conflict RECORD;
  v_manual_changes INT := 0;
  v_replaced_polls INT := 0;
  v_prev_horizon DATE;
  v_stale TEXT;
  v_course_a_id UUID;
  v_course_b_id UUID;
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

  IF v_tt_status IS NOT NULL AND v_tt_status NOT IN ('official', 'provisional') THEN
    RAISE EXCEPTION 'p_timetable_status must be official or provisional.';
  END IF;

  IF p_prune_stale_course_cohorts IS TRUE AND p_replace_existing IS NOT TRUE THEN
    RAISE EXCEPTION 'p_prune_stale_course_cohorts requires p_replace_existing = true.';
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
  -- PHASE 1: Parse and validate every row (collect ALL errors at once)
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

    -- Parse optional row-level is_elective (boolean or text)
    v_is_elective_explicit := FALSE;
    v_is_elective := FALSE;
    v_elective_raw := LOWER(NULLIF(BTRIM(COALESCE(v_item->>'is_elective', '')), ''));
    IF v_elective_raw IS NOT NULL THEN
      IF v_elective_raw IN ('true', 't', '1', 'yes') THEN
        v_is_elective_explicit := TRUE;
        v_is_elective := TRUE;
      ELSIF v_elective_raw IN ('false', 'f', '0', 'no') THEN
        v_is_elective_explicit := TRUE;
        v_is_elective := FALSE;
      ELSE
        v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': is_elective must be true or false.');
        v_row_ok := FALSE;
      END IF;
    ELSIF v_course_code IS NOT NULL THEN
      SELECT c.is_elective INTO v_existing_elective
      FROM public.courses c
      WHERE UPPER(c.code) = v_course_code;
      IF FOUND THEN
        v_is_elective := COALESCE(v_existing_elective, FALSE);
      END IF;
    END IF;

    IF v_course_code IS NULL THEN
      v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': course_code is required.');
      v_row_ok := FALSE;
    ELSIF NOT (v_course_code = ANY(v_csv_course_codes)) THEN
      v_csv_course_codes := array_append(v_csv_course_codes, v_course_code);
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

    -- Audit D2: permit 'mentoring' alongside 'theory' and 'practical'
    IF v_sess_type NOT IN ('theory', 'practical', 'mentoring') THEN
      v_errors := v_errors || to_jsonb('Row ' || (v_idx + 1) || ': session_type must be theory, practical, or mentoring.');
      v_row_ok := FALSE;
    END IF;

    -- Resolve active faculty_code (blank or 'TBA' => unassigned faculty_id = NULL)
    v_faculty_id := NULL;
    IF v_faculty_code IS NULL OR v_faculty_code = 'TBA' THEN
      v_faculty_code := 'TBA';
      v_faculty_id := NULL;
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
      IF v_faculty_id IS NULL THEN
        v_tba_slots := v_tba_slots + 1;
      END IF;

      v_parsed := v_parsed || jsonb_build_array(
        jsonb_build_object(
          'row_num', v_idx + 1,
          'course_code', v_course_code,
          'course_name', v_course_name,
          'is_elective', v_is_elective,
          'is_elective_explicit', v_is_elective_explicit,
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

  -- Propagate explicit is_elective across rows sharing the same course_code (order-independent)
  IF jsonb_array_length(v_parsed) > 1 THEN
    SELECT COALESCE(
      jsonb_agg(
        CASE
          WHEN (elem->>'is_elective_explicit')::BOOLEAN THEN elem
          ELSE jsonb_set(
            elem,
            '{is_elective}',
            to_jsonb(COALESCE((
              SELECT (e2->>'is_elective')::BOOLEAN
              FROM jsonb_array_elements(v_parsed) e2
              WHERE (e2->>'course_code') = (elem->>'course_code')
                AND (e2->>'is_elective_explicit')::BOOLEAN
              LIMIT 1
            ), (elem->>'is_elective')::BOOLEAN))
          )
        END
        ORDER BY (elem->>'row_num')::INT
      ),
      '[]'::jsonb
    )
    INTO v_parsed
    FROM jsonb_array_elements(v_parsed) AS elem;
  END IF;

  -- Check internal overlaps among parsed rows (TBA-safe + Smart Parallel-Elective Overlap Rule)
  IF jsonb_array_length(v_parsed) > 1 THEN
    FOR v_idx IN 0..(jsonb_array_length(v_parsed) - 2) LOOP
      v_a := v_parsed->v_idx;
      FOR v_j IN (v_idx + 1)..(jsonb_array_length(v_parsed) - 1) LOOP
        v_b := v_parsed->v_j;

        -- Reject conflicting explicit is_elective flags for the same course_code inside one payload
        IF (v_a->>'course_code') = (v_b->>'course_code')
           AND (v_a->>'is_elective_explicit')::BOOLEAN
           AND (v_b->>'is_elective_explicit')::BOOLEAN
           AND (v_a->>'is_elective')::BOOLEAN IS DISTINCT FROM (v_b->>'is_elective')::BOOLEAN THEN
          v_errors := v_errors || to_jsonb(
            'Rows ' || (v_a->>'row_num') || ' & ' || (v_b->>'row_num')
            || ': conflicting is_elective values for course ' || (v_a->>'course_code') || '.'
          );
        END IF;

        IF (v_a->>'day_of_week')::INT = (v_b->>'day_of_week')::INT
           AND (v_a->>'start_time')::TIME < (v_b->>'end_time')::TIME
           AND (v_a->>'end_time')::TIME > (v_b->>'start_time')::TIME THEN

          -- Faculty overlap (skip when either row is TBA / faculty_id IS NULL)
          IF NULLIF(v_a->>'faculty_id', '') IS NOT NULL
             AND NULLIF(v_b->>'faculty_id', '') IS NOT NULL
             AND (v_a->>'faculty_id') = (v_b->>'faculty_id') THEN
            v_errors := v_errors || to_jsonb(
              'Rows ' || (v_a->>'row_num') || ' & ' || (v_b->>'row_num')
              || ': faculty ' || (v_a->>'faculty_code') || ' has overlapping slots.'
            );
          END IF;

          -- Room overlap (always blocked)
          IF (v_a->>'room_id') = (v_b->>'room_id') THEN
            v_errors := v_errors || to_jsonb(
              'Rows ' || (v_a->>'row_num') || ' & ' || (v_b->>'row_num')
              || ': room ' || (v_a->>'room_number') || ' is double-booked.'
            );
          END IF;

          -- Cohort + batch overlap (Smart Parallel-Elective Overlap Rule)
          IF (v_a->>'batch' = 'ALL' OR v_b->>'batch' = 'ALL' OR v_a->>'batch' = v_b->>'batch')
             AND EXISTS (
               SELECT 1
               FROM jsonb_array_elements_text(v_a->'cohort_ids') ca(cid)
               JOIN jsonb_array_elements_text(v_b->'cohort_ids') cb(cid) ON ca.cid = cb.cid
             ) THEN
            IF (v_a->>'course_code') = (v_b->>'course_code') THEN
              v_errors := v_errors || to_jsonb(
                'Rows ' || (v_a->>'row_num') || ' & ' || (v_b->>'row_num')
                || ': course ' || (v_a->>'course_code') || ' overlaps itself for the same cohort/batch.'
              );
            ELSIF NOT ((v_a->>'is_elective')::BOOLEAN AND (v_b->>'is_elective')::BOOLEAN) THEN
              v_errors := v_errors || to_jsonb(
                'Rows ' || (v_a->>'row_num') || ' & ' || (v_b->>'row_num')
                || ': cohort/batch overlap between ' || (v_a->>'course_code') || ' and ' || (v_b->>'course_code') || '.'
              );
            ELSE
              -- Both are different electives: block only if an active student is enrolled in BOTH
              SELECT id INTO v_course_a_id FROM public.courses WHERE UPPER(code) = v_a->>'course_code';
              SELECT id INTO v_course_b_id FROM public.courses WHERE UPPER(code) = v_b->>'course_code';
              IF v_course_a_id IS NOT NULL AND v_course_b_id IS NOT NULL AND EXISTS (
                SELECT 1
                FROM public.student_electives se_a
                JOIN public.student_electives se_b ON se_b.student_id = se_a.student_id
                JOIN public.profiles p ON p.id = se_a.student_id
                WHERE se_a.course_id = v_course_a_id
                  AND se_b.course_id = v_course_b_id
                  AND p.is_active IS TRUE
                  AND p.role = 'student'
                  AND (v_a->>'batch' = 'ALL' OR p.lab_batch = v_a->>'batch')
                  AND (v_b->>'batch' = 'ALL' OR p.lab_batch = v_b->>'batch')
                  AND EXISTS (
                    SELECT 1
                    FROM jsonb_array_elements_text(v_a->'cohort_ids') ca(cid)
                    JOIN jsonb_array_elements_text(v_b->'cohort_ids') cb(cid) ON ca.cid = cb.cid
                    WHERE ca.cid::UUID = p.cohort_id
                  )
              ) THEN
                v_errors := v_errors || to_jsonb(
                  'Rows ' || (v_a->>'row_num') || ' & ' || (v_b->>'row_num')
                  || ': active student(s) are enrolled in both parallel electives '
                  || (v_a->>'course_code') || ' and ' || (v_b->>'course_code') || '.'
                );
              END IF;
            END IF;
          END IF;
        END IF;
      END LOOP;
    END LOOP;
  END IF;

  -- Guard against replacing a shared course when only one of its cohorts is included.
  -- Audit D2/D3: when p_prune_stale_course_cohorts = TRUE, finished shared courses absent from
  -- the incoming payload will simply be unlinked from v_affected_cohort_ids (leaving untouched
  -- cohorts intact), so only shared courses PRESENT in this payload require all sharing cohorts.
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
        AND (
          p_prune_stale_course_cohorts IS NOT TRUE
          OR UPPER(c.code) = ANY(v_csv_course_codes)
        )
      GROUP BY c.code
    LOOP
      v_errors := v_errors || to_jsonb(
        'Shared course ' || v_shared_conflict.course_code
        || ' is also taken by cohort(s) not included in this import ('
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

    -- 2a. Upsert courses, cohort links, and non-TBA faculty assignments
    FOR v_idx IN 0..(jsonb_array_length(v_parsed) - 1) LOOP
      v_item := v_parsed->v_idx;

      SELECT id INTO v_course_id
      FROM public.courses
      WHERE UPPER(code) = v_item->>'course_code';

      v_existed := FOUND;

      IF NOT v_existed THEN
        INSERT INTO public.courses (code, name, is_elective, is_active)
        VALUES (
          v_item->>'course_code',
          v_item->>'course_name',
          (v_item->>'is_elective')::BOOLEAN,
          TRUE
        )
        RETURNING id INTO v_course_id;
        v_new_courses := v_new_courses + 1;
      ELSE
        UPDATE public.courses
        SET name = v_item->>'course_name',
            is_active = TRUE,
            is_elective = CASE
              WHEN (v_item->>'is_elective_explicit')::BOOLEAN THEN (v_item->>'is_elective')::BOOLEAN
              ELSE is_elective
            END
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

      -- Only link course_faculty for non-TBA slots
      IF NULLIF(v_item->>'faculty_id', '') IS NOT NULL THEN
        INSERT INTO public.course_faculty (course_id, faculty_id, is_primary)
        VALUES (v_course_id, (v_item->>'faculty_id')::UUID, FALSE)
        ON CONFLICT (course_id, faculty_id) DO NOTHING;
      END IF;
    END LOOP;

    -- 2a-bis. Audit D2/D3: Before closing replaced slots, unlink stale SHARED courses from
    --         v_affected_cohort_ids so untouched cohorts' base_timetable slots are preserved!
    IF p_replace_existing IS TRUE AND p_prune_stale_course_cohorts IS TRUE THEN
      DELETE FROM public.course_cohorts cc
      WHERE cc.cohort_id = ANY(v_affected_cohort_ids)
        AND NOT EXISTS (
          SELECT 1
          FROM jsonb_array_elements(v_parsed) pe
          JOIN public.courses pc ON UPPER(pc.code) = pe->>'course_code'
          WHERE pc.id = cc.course_id
            AND cc.cohort_id IN (
              SELECT cid::UUID FROM jsonb_array_elements_text(pe->'cohort_ids') AS cid
            )
        )
        AND EXISTS (
          SELECT 1
          FROM public.course_cohorts cc_other
          WHERE cc_other.course_id = cc.course_id
            AND NOT (cc_other.cohort_id = ANY(v_affected_cohort_ids))
        );

      GET DIAGNOSTICS v_pruned_step = ROW_COUNT;
      v_pruned_course_cohorts := v_pruned_course_cohorts + v_pruned_step;
    END IF;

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

      -- 2b-bis. Audit D3: Prune remaining stale cohort-exclusive course_cohorts links after closing old slots
      IF p_prune_stale_course_cohorts IS TRUE THEN
        DELETE FROM public.course_cohorts cc
        WHERE cc.cohort_id = ANY(v_affected_cohort_ids)
          AND NOT EXISTS (
            SELECT 1
            FROM jsonb_array_elements(v_parsed) pe
            JOIN public.courses pc ON UPPER(pc.code) = pe->>'course_code'
            WHERE pc.id = cc.course_id
              AND cc.cohort_id IN (
                SELECT cid::UUID FROM jsonb_array_elements_text(pe->'cohort_ids') AS cid
              )
          );

        GET DIAGNOSTICS v_pruned_step = ROW_COUNT;
        v_pruned_course_cohorts := v_pruned_course_cohorts + v_pruned_step;
      END IF;
    END IF;

    -- 2c. Insert new base_timetable slots (triggers enforce TBA-safe & Smart Parallel-Elective rules)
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
        NULLIF(v_item->>'faculty_id', '')::UUID,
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

    -- 2d. Prune stale course_faculty links for courses explicitly replaced in this import
    --     (retains outgoing faculty who still have active slots before a future p_effective_from)
    IF p_replace_existing IS TRUE AND COALESCE(array_length(v_csv_course_ids, 1), 0) > 0 THEN
      DELETE FROM public.course_faculty cf
      WHERE cf.course_id = ANY(v_csv_course_ids)
        AND NOT EXISTS (
          SELECT 1
          FROM public.base_timetable bt
          WHERE bt.course_id = cf.course_id
            AND bt.faculty_id = cf.faculty_id
            AND (bt.effective_to IS NULL OR bt.effective_to >= v_today)
        );
    END IF;

    -- 2d-bis. Pick one primary faculty per non-TBA course (most weekly hours)
    UPDATE public.course_faculty cf
    SET is_primary = TRUE
    FROM (
      SELECT DISTINCT ON (bt.course_id) bt.course_id, bt.faculty_id
      FROM public.base_timetable bt
      WHERE bt.course_id = ANY(v_csv_course_ids)
        AND bt.effective_from = p_effective_from
        AND bt.faculty_id IS NOT NULL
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

    -- 2e. Update affected cohorts' timetable_status / timetable_version_label when provided
    IF v_tt_status IS NOT NULL OR p_timetable_version_label IS NOT NULL THEN
      UPDATE public.cohorts
      SET timetable_status = COALESCE(v_tt_status, timetable_status),
          timetable_version_label = CASE
            WHEN p_timetable_version_label IS NOT NULL THEN NULLIF(BTRIM(p_timetable_version_label), '')
            ELSE timetable_version_label
          END
      WHERE id = ANY(v_affected_cohort_ids);
    END IF;

    PERFORM set_config('classcue.bulk_permanent_shift', 'false', true);
    PERFORM set_config('classcue.suppress_bt_notif', 'false', true);

    -- 2f. Generate dated lecture sessions (runs in dry-run too so conflicts surface BEFORE commit)
    IF p_generate_days > 0 THEN
      v_gen_end := LEAST(
        p_effective_from + (p_generate_days - 1),
        COALESCE(p_effective_to, p_effective_from + (p_generate_days - 1))
      );
      v_generated_sessions := public.generate_lecture_sessions(p_effective_from, v_gen_end);
    END IF;

    -- 2g. Notify affected cohorts and assigned instructors once (NULL-safe for TBA rows)
    INSERT INTO public.notifications (user_id, lecture_session_id, title, body, type)
    SELECT DISTINCT p.id, NULL::UUID,
      CASE WHEN v_tt_status = 'provisional' THEN 'Provisional Timetable Published' ELSE 'New Timetable Published' END,
      (CASE WHEN v_tt_status = 'provisional' THEN 'A provisional timetable (' ELSE 'A new timetable (' END)
        || v_inserted_bt || ' weekly slots) takes effect from '
        || to_char(p_effective_from, 'DD Mon YYYY')
        || COALESCE(' — ' || NULLIF(BTRIM(p_timetable_version_label), ''), '') || '.',
      'reminder'
    FROM public.profiles p
    WHERE p.is_active IS TRUE
      AND (
        (p.role IN ('student', 'cr') AND p.cohort_id = ANY(v_affected_cohort_ids))
        OR (
          p.role = 'faculty'
          AND EXISTS (
            SELECT 1 FROM jsonb_array_elements(v_parsed) e
            WHERE NULLIF(e->>'faculty_id', '') IS NOT NULL
              AND (e->>'faculty_id')::UUID = p.id
          )
        )
      );

    -- Informational warnings (never block)
    IF v_tba_slots > 0 THEN
      v_warnings := v_warnings || to_jsonb(
        v_tba_slots || ' weekly slot(s) have Faculty TBA (unassigned). Assign instructors later from Admin -> Faculty.'
      );
    END IF;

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
          'Courses still linked to the affected cohorts but absent from this import (their slots were closed): ' || v_stale
        );
      END IF;
    END IF;

    IF p_dry_run IS TRUE THEN
      RAISE EXCEPTION USING ERRCODE = 'P0099', MESSAGE = 'CLASSCUE_DRY_RUN_OK';
    END IF;

  EXCEPTION
    WHEN SQLSTATE 'P0099' THEN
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
        'tba_slots', v_tba_slots,
        'pruned_course_cohorts', v_pruned_course_cohorts,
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
    'tba_slots', v_tba_slots,
    'pruned_course_cohorts', v_pruned_course_cohorts,
    'generated_sessions', v_generated_sessions,
    'errors', '[]'::jsonb,
    'warnings', v_warnings
  );
END;
$$;

-- ============================================================================
-- 10. AUDIT B1 (HIGH): IDEMPOTENT REALTIME PUBLICATION REGISTRATION
--     Adds poll_votes, courses, cohorts, course_cohorts, course_faculty,
--     profiles, and student_electives alongside the existing 4 tables.
-- ============================================================================
DO $$
DECLARE
  v_table TEXT;
BEGIN
  IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'supabase_realtime') THEN
    FOREACH v_table IN ARRAY ARRAY[
      'base_timetable',
      'lecture_sessions',
      'notifications',
      'reschedule_polls',
      'poll_votes',
      'courses',
      'cohorts',
      'course_cohorts',
      'course_faculty',
      'profiles',
      'student_electives'
    ]
    LOOP
      IF NOT EXISTS (
        SELECT 1
        FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
          AND schemaname = 'public'
          AND tablename = v_table
      ) THEN
        EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', v_table);
      END IF;
    END LOOP;
  END IF;
END
$$;

-- ============================================================================
-- 11. STRICT EXECUTE PRIVILEGES ON ALL INTERNAL TRIGGERS/HELPERS & CLIENT RPCS
-- ============================================================================

-- Internal helpers & trigger functions: NO direct client execution
REVOKE ALL ON FUNCTION public.student_can_view_course(UUID, UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.courses_conflict_for_cohort(UUID, UUID, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._apply_student_electives(UUID, UUID[]) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.guard_profile_privileged_fields() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.enforce_faculty_role() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.enforce_base_timetable_no_overlap() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.enforce_lecture_session_no_overlap() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.handle_base_timetable_audit() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.handle_lecture_session_update() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.handle_reschedule_poll_created() FROM PUBLIC, anon, authenticated;

-- RLS helpers called by authenticated sessions (scoped strictly to caller)
REVOKE ALL ON FUNCTION public.current_student_can_view_course(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.is_student_in_current_cohort(UUID) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_student_can_view_course(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.is_student_in_current_cohort(UUID) TO authenticated;

-- Client-callable RPCs: revoke from PUBLIC & anon, grant strictly to authenticated
REVOKE ALL ON FUNCTION public.check_slot_conflicts(UUID, DATE, TIME, TIME, UUID, UUID, TEXT, UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_available_slots(UUID, DATE, INT, INT, BOOLEAN, BOOLEAN, INT, INT, INT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.update_lecture_session(UUID, TEXT, DATE, TIME, TIME, UUID, TEXT, TEXT, BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.opt_in_coverage(UUID, UUID, TIME, TIME) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.withdraw_coverage(UUID, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.confirm_poll_option(UUID, UUID, TEXT, BOOLEAN) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.undo_last_lecture_change(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_poll_results(UUID) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_my_elective_options() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.set_student_electives(UUID[]) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_set_student_electives(UUID, UUID[]) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_list_users() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_update_user_profile(UUID, TEXT, UUID, TEXT, TEXT, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_manage_cohort(TEXT, UUID, TEXT, TEXT, BOOLEAN, TEXT, INT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.admin_overview_counts() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.reassign_course_faculty(UUID, UUID, UUID, DATE, TEXT) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.import_semester_timetable(DATE, DATE, JSONB, BOOLEAN, INT, BOOLEAN, TEXT, TEXT, BOOLEAN) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.check_slot_conflicts(UUID, DATE, TIME, TIME, UUID, UUID, TEXT, UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_available_slots(UUID, DATE, INT, INT, BOOLEAN, BOOLEAN, INT, INT, INT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.update_lecture_session(UUID, TEXT, DATE, TIME, TIME, UUID, TEXT, TEXT, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.opt_in_coverage(UUID, UUID, TIME, TIME) TO authenticated;
GRANT EXECUTE ON FUNCTION public.withdraw_coverage(UUID, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.confirm_poll_option(UUID, UUID, TEXT, BOOLEAN) TO authenticated;
GRANT EXECUTE ON FUNCTION public.undo_last_lecture_change(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_poll_results(UUID) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_my_elective_options() TO authenticated;
GRANT EXECUTE ON FUNCTION public.set_student_electives(UUID[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_set_student_electives(UUID, UUID[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_users() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_update_user_profile(UUID, TEXT, UUID, TEXT, TEXT, TEXT, BOOLEAN, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_manage_cohort(TEXT, UUID, TEXT, TEXT, BOOLEAN, TEXT, INT, TEXT, TEXT, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_overview_counts() TO authenticated;
GRANT EXECUTE ON FUNCTION public.reassign_course_faculty(UUID, UUID, UUID, DATE, TEXT) TO authenticated;
GRANT EXECUTE ON FUNCTION public.import_semester_timetable(DATE, DATE, JSONB, BOOLEAN, INT, BOOLEAN, TEXT, TEXT, BOOLEAN) TO authenticated;
