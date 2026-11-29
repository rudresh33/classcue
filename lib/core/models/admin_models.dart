/// Public active cohort entry returned by `public.get_signup_cohorts()`.
class SignupCohort {
  const SignupCohort({
    required this.id,
    required this.code,
    required this.name,
  });

  final String id;
  final String code;
  final String name;

  factory SignupCohort.fromJson(Map<String, dynamic> json) {
    return SignupCohort(
      id: json['id'] as String,
      code: json['code'] as String,
      name: json['name'] as String,
    );
  }
}

/// User row returned by `public.admin_list_users()`.
class AdminUserEntry {
  const AdminUserEntry({
    required this.id,
    required this.email,
    required this.fullName,
    required this.role,
    this.cohortId,
    this.cohortCode,
    this.cohortName,
    required this.labBatch,
    this.facultyCode,
    this.facultyType,
    required this.isActive,
  });

  final String id;
  final String email;
  final String fullName;
  final String role;
  final String? cohortId;
  final String? cohortCode;
  final String? cohortName;
  final String labBatch;
  final String? facultyCode;
  final String? facultyType;
  final bool isActive;

  String get roleDisplayLabel {
    switch (role) {
      case 'student':
        return 'Student';
      case 'cr':
        return 'CR';
      case 'faculty':
        return 'Faculty';
      case 'admin':
        return 'Admin';
      default:
        return role;
    }
  }

  factory AdminUserEntry.fromJson(Map<String, dynamic> json) {
    return AdminUserEntry(
      id: json['id'] as String,
      email: json['email'] as String? ?? '',
      fullName: json['full_name'] as String? ?? '',
      role: json['role'] as String,
      cohortId: json['cohort_id'] as String?,
      cohortCode: json['cohort_code'] as String?,
      cohortName: json['cohort_name'] as String?,
      labBatch: json['lab_batch'] as String? ?? 'ALL',
      facultyCode: json['faculty_code'] as String?,
      facultyType: json['faculty_type'] as String?,
      isActive: json['is_active'] as bool? ?? true,
    );
  }
}

/// Server-side exact counts returned by `public.admin_overview_counts()`.
class AdminOverviewCounts {
  const AdminOverviewCounts({
    this.totalSessions = 0,
    this.upcomingSessions = 0,
    this.tbaUpcomingSessions = 0,
    this.baseSlots = 0,
    this.tbaBaseSlots = 0,
    this.openPolls = 0,
    this.stalePolls = 0,
    this.activeCohorts = 0,
    this.provisionalCohorts = 0,
  });

  final int totalSessions;
  final int upcomingSessions;
  final int tbaUpcomingSessions;
  final int baseSlots;
  final int tbaBaseSlots;
  final int openPolls;
  final int stalePolls;
  final int activeCohorts;
  final int provisionalCohorts;

  factory AdminOverviewCounts.fromJson(Map<String, dynamic> json) {
    return AdminOverviewCounts(
      totalSessions: (json['total_sessions'] as num?)?.toInt() ?? 0,
      upcomingSessions: (json['upcoming_sessions'] as num?)?.toInt() ?? 0,
      tbaUpcomingSessions:
          (json['tba_upcoming_sessions'] as num?)?.toInt() ?? 0,
      baseSlots: (json['base_slots'] as num?)?.toInt() ?? 0,
      tbaBaseSlots: (json['tba_base_slots'] as num?)?.toInt() ?? 0,
      openPolls: (json['open_polls'] as num?)?.toInt() ?? 0,
      stalePolls: (json['stale_polls'] as num?)?.toInt() ?? 0,
      activeCohorts: (json['active_cohorts'] as num?)?.toInt() ?? 0,
      provisionalCohorts: (json['provisional_cohorts'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Result returned by `public.import_semester_timetable(...)`.
class TimetableImportResult {
  const TimetableImportResult({
    required this.valid,
    required this.dryRun,
    required this.rowCount,
    this.affectedCohorts = 0,
    this.newCourses = 0,
    this.existingCourses = 0,
    this.closedBaseSlots = 0,
    this.deletedBaseSlots = 0,
    this.deletedFutureSessions = 0,
    this.newBaseSlots = 0,
    this.tbaSlots = 0,
    this.prunedCourseCohorts = 0,
    this.generatedSessions = 0,
    this.errors = const [],
    this.warnings = const [],
  });

  final bool valid;
  final bool dryRun;
  final int rowCount;
  final int affectedCohorts;
  final int newCourses;
  final int existingCourses;
  final int closedBaseSlots;
  final int deletedBaseSlots;
  final int deletedFutureSessions;
  final int newBaseSlots;
  final int tbaSlots;
  final int prunedCourseCohorts;
  final int generatedSessions;
  final List<String> errors;
  final List<String> warnings;

  factory TimetableImportResult.fromJson(Map<String, dynamic> json) {
    final rawErrors = json['errors'] as List<dynamic>? ?? const [];
    final rawWarnings = json['warnings'] as List<dynamic>? ?? const [];
    return TimetableImportResult(
      valid: json['valid'] as bool? ?? false,
      dryRun: json['dry_run'] as bool? ?? true,
      rowCount: (json['row_count'] as num?)?.toInt() ?? 0,
      affectedCohorts: (json['affected_cohorts'] as num?)?.toInt() ?? 0,
      newCourses: (json['new_courses'] as num?)?.toInt() ?? 0,
      existingCourses: (json['existing_courses'] as num?)?.toInt() ?? 0,
      closedBaseSlots: (json['closed_base_slots'] as num?)?.toInt() ?? 0,
      deletedBaseSlots: (json['deleted_base_slots'] as num?)?.toInt() ?? 0,
      deletedFutureSessions:
          (json['deleted_future_sessions'] as num?)?.toInt() ?? 0,
      newBaseSlots: (json['new_base_slots'] as num?)?.toInt() ?? 0,
      tbaSlots: (json['tba_slots'] as num?)?.toInt() ?? 0,
      prunedCourseCohorts:
          (json['pruned_course_cohorts'] as num?)?.toInt() ?? 0,
      generatedSessions: (json['generated_sessions'] as num?)?.toInt() ?? 0,
      errors: rawErrors.map((e) => e.toString()).toList(),
      warnings: rawWarnings.map((e) => e.toString()).toList(),
    );
  }
}
