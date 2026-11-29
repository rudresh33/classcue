import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/models.dart';
import '../../core/services/supabase_service.dart';
import '../../core/utils/date_time_utils.dart';

enum TimetableViewMode { today, weekly }

/// Manages scoped lecture sessions, Today/Weekly navigation, Faculty non-routine
/// 48h reminders, Open Coverage slots, and Realtime sync on `lecture_sessions`
/// and `base_timetable`.
class TimetableProvider extends ChangeNotifier {
  TimetableProvider(this._service);

  final SupabaseService _service;

  UserProfile? _profile;
  TimetableViewMode _viewMode = TimetableViewMode.today;
  DateTime _lastKnownTodayIst = DateTimeUtils.todayIst();
  DateTime _selectedWeekMonday = DateTimeUtils.mondayOfWeek(
    DateTimeUtils.todayIst(),
  );
  DateTime _selectedDay = _initialSelectedDay();

  List<LectureSession> _weekSessions = [];
  List<LectureSession> _todaySessions = [];
  List<LectureSession> _upcoming48hNonRoutine = [];
  List<LectureSession> _openCoverageSlots = [];
  DateTime? _latestChangeAt;

  bool _loading = false;
  String? _error;

  RealtimeChannel? _sessionsChannel;
  RealtimeChannel? _baseTimetableChannel;
  RealtimeChannel? _referenceChannel;
  Timer? _debounceTimer;
  Timer? _refDebounceTimer;

  static DateTime _initialSelectedDay() {
    final today = DateTimeUtils.todayIst();
    // If Sunday, default day selector to Monday of the upcoming week
    if (today.weekday == DateTime.sunday) {
      return today.add(const Duration(days: 1));
    }
    return today;
  }

  SupabaseService get service => _service;
  UserProfile? get profile => _profile;
  TimetableViewMode get viewMode => _viewMode;
  DateTime get selectedWeekMonday => _selectedWeekMonday;
  DateTime get selectedDay => _selectedDay;
  bool get isLoading => _loading;
  String? get error => _error;

  List<LectureSession> get todaySessions => List.unmodifiable(_todaySessions);
  List<LectureSession> get weekSessions => List.unmodifiable(_weekSessions);
  List<LectureSession> get upcoming48hNonRoutine =>
      List.unmodifiable(_upcoming48hNonRoutine);

  /// Student's active cohort elective options (loaded via `get_my_elective_options`).
  List<ElectiveOption> get electiveOptions => _service.myElectiveOptions;

  /// True when an active student belongs to a cohort with active electives
  /// and has not selected any elective yet.
  bool get shouldPromptElectivePicker =>
      (_profile?.isStudent ?? false) &&
      electiveOptions.isNotEmpty &&
      electiveOptions.every((e) => !e.isEnrolled);

  /// Latest real published timetable change timestamp from `change_history` (Audit B2).
  /// Null when no timetable changes have been logged yet.
  DateTime? get latestPublishedChangeAt => _latestChangeAt;

  /// Open slots eligible for the logged-in faculty to cover (`faculty_id != auth.uid()`, never TBA).
  List<LectureSession> get openCoverageSlots {
    final uid = _profile?.id;
    return _openCoverageSlots
        .where(
          (s) => s.isOpenForCoverage && !s.isFacultyTba && s.facultyId != uid,
        )
        .toList();
  }

  /// Sessions belonging to the currently logged-in user for the active day view.
  List<LectureSession> get displayedSessions {
    final targetDay = _viewMode == TimetableViewMode.today
        ? DateTimeUtils.todayIst()
        : _selectedDay;
    final source = _viewMode == TimetableViewMode.today
        ? _todaySessions
        : _weekSessions;
    return _filterOwnOrScoped(
      source
          .where((s) => DateTimeUtils.isSameDay(s.sessionDate, targetDay))
          .toList(),
    );
  }

  /// Filters out other faculty's open-coverage-only sessions from My Lectures tab
  /// (so Faculty see their own & covered lectures in My Lectures, and open slots in Open Slots tab).
  List<LectureSession> _filterOwnOrScoped(List<LectureSession> input) {
    final p = _profile;
    if (p == null || !p.isFaculty) return input;
    return input
        .where((s) => s.facultyId == p.id || s.coveringFacultyId == p.id)
        .toList();
  }

  List<LectureSession> get myTodaySessions =>
      _filterOwnOrScoped(_todaySessions);

  int countSessionsOnDay(DateTime day) {
    return _filterOwnOrScoped(
      _weekSessions
          .where((s) => DateTimeUtils.isSameDay(s.sessionDate, day))
          .toList(),
    ).length;
  }

  bool hasExceptionOnDay(DateTime day) {
    return _filterOwnOrScoped(
      _weekSessions
          .where((s) => DateTimeUtils.isSameDay(s.sessionDate, day))
          .toList(),
    ).any((s) => s.hasException);
  }

  void bindProfile(UserProfile? profile) {
    final sameScope =
        _profile?.id == profile?.id &&
        _profile?.role == profile?.role &&
        _profile?.cohortId == profile?.cohortId &&
        _profile?.labBatch == profile?.labBatch &&
        _profile?.isActive == profile?.isActive;
    if (sameScope) {
      _profile = profile;
      return;
    }
    _profile = profile;
    _unsubscribe();
    if (profile == null) {
      _weekSessions = [];
      _todaySessions = [];
      _upcoming48hNonRoutine = [];
      _openCoverageSlots = [];
      _latestChangeAt = null;
      notifyListeners();
      return;
    }
    _syncIstDateIfRolledOver();
    _subscribeRealtime();
    refreshAll();
  }

  /// Recomputes IST today/week when midnight has rolled over (Audit B3).
  bool _syncIstDateIfRolledOver() {
    final currentToday = DateTimeUtils.todayIst();
    if (DateTimeUtils.isSameDay(currentToday, _lastKnownTodayIst)) {
      return false;
    }
    final oldToday = _lastKnownTodayIst;
    _lastKnownTodayIst = currentToday;
    final oldDefaultDay = oldToday.weekday == DateTime.sunday
        ? oldToday.add(const Duration(days: 1))
        : oldToday;
    if (_viewMode == TimetableViewMode.today ||
        DateTimeUtils.isSameDay(_selectedDay, oldDefaultDay)) {
      _selectedWeekMonday = DateTimeUtils.mondayOfWeek(currentToday);
      _selectedDay = currentToday.weekday == DateTime.sunday
          ? currentToday.add(const Duration(days: 1))
          : currentToday;
    }
    return true;
  }

  /// Called on app lifecycle resume to catch IST midnight rollovers cleanly (Audit B3).
  void onAppResumed() {
    if (_profile == null) return;
    if (_syncIstDateIfRolledOver()) {
      notifyListeners();
      refreshAll(silent: true);
    }
  }

  void setViewMode(TimetableViewMode mode) {
    if (_viewMode == mode) return;
    _viewMode = mode;
    if (mode == TimetableViewMode.weekly) {
      _selectedWeekMonday = DateTimeUtils.mondayOfWeek(_selectedDay);
    }
    notifyListeners();
  }

  void selectDay(DateTime day) {
    _selectedDay = DateTime(day.year, day.month, day.day);
    final monday = DateTimeUtils.mondayOfWeek(_selectedDay);
    if (!DateTimeUtils.isSameDay(monday, _selectedWeekMonday)) {
      _selectedWeekMonday = monday;
      refreshAll();
    } else {
      notifyListeners();
    }
  }

  void shiftWeek(int deltaWeeks) {
    _selectedWeekMonday = _selectedWeekMonday.add(
      Duration(days: deltaWeeks * 7),
    );
    _selectedDay = _selectedDay.add(Duration(days: deltaWeeks * 7));
    notifyListeners();
    refreshAll();
  }

  void jumpToThisWeek() {
    final today = DateTimeUtils.todayIst();
    _selectedWeekMonday = DateTimeUtils.mondayOfWeek(today);
    _selectedDay = today.weekday == DateTime.sunday
        ? today.add(const Duration(days: 1))
        : today;
    notifyListeners();
    refreshAll();
  }

  Future<void> refreshAll({bool silent = false}) async {
    if (_profile == null) return;
    _syncIstDateIfRolledOver();
    if (!silent) {
      _loading = true;
      _error = null;
      notifyListeners();
    }
    try {
      final today = DateTimeUtils.todayIst();
      final weekEnd = _selectedWeekMonday.add(
        const Duration(days: 5),
      ); // Mon..Sat
      final plus48h = today.add(const Duration(days: 2));

      final futures = <Future<dynamic>>[
        _service.fetchSessionsInRange(
          startDate: _selectedWeekMonday,
          endDate: weekEnd,
        ),
        _service.fetchSessionsInRange(startDate: today, endDate: plus48h),
        _service.fetchLatestChangeHistoryTimestamp().catchError(
          (_) => _latestChangeAt,
        ),
      ];

      final isFaculty = _profile!.isFaculty;
      final isStudentWithCohort =
          _profile!.isStudent && _profile!.cohortId != null;

      if (isFaculty) {
        futures.add(_service.fetchOpenCoverageSessions());
      } else if (isStudentWithCohort) {
        futures.add(
          _service.fetchMyElectiveOptions().catchError(
            (_) => _service.myElectiveOptions,
          ),
        );
      }

      final results = await Future.wait(futures);
      _weekSessions = results[0] as List<LectureSession>;
      final nearSessions = results[1] as List<LectureSession>;
      _latestChangeAt = results[2] as DateTime?;
      _todaySessions = nearSessions
          .where((s) => DateTimeUtils.isSameDay(s.sessionDate, today))
          .toList();

      // Audit B1: If any fetched session references an unseen course/room/faculty
      // (e.g. immediately after an Admin CSV rollover), refresh reference cache once.
      final allLoaded = [..._weekSessions, ...nearSessions];
      final hasUnknownRef = allLoaded.any(
        (s) =>
            _service.courseById(s.courseId) == null ||
            (s.coveringCourseId != null &&
                _service.courseById(s.coveringCourseId) == null) ||
            _service.roomById(s.roomId) == null ||
            (s.facultyId != null && _service.facultyById(s.facultyId) == null),
      );
      if (hasUnknownRef) {
        await _service.loadReferenceData(force: true);
      }

      final nowUtc = DateTime.now().toUtc();
      final cutoffUtc = nowUtc.add(const Duration(hours: 48));
      _upcoming48hNonRoutine = _filterOwnOrScoped(nearSessions).where((s) {
        final isNonRoutine = s.isRescheduled || s.isCovered || s.isRoomChanged;
        return isNonRoutine &&
            s.endUtc.isAfter(nowUtc) &&
            s.startUtc.isBefore(cutoffUtc);
      }).toList();

      if (isFaculty && results.length > 3) {
        _openCoverageSlots = results[3] as List<LectureSession>;
      } else {
        _openCoverageSlots = [];
      }

      _error = null;
    } catch (e) {
      _error = DateTimeUtils.prettifyError(e);
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  /// Saves student elective selections via `set_student_electives` and refreshes timetable.
  Future<void> saveStudentElectives(List<String> courseIds) async {
    await _service.setStudentElectives(courseIds);
    await refreshAll(silent: true);
  }

  Future<void> optInCoverage(
    String sessionId,
    String coveringCourseId, {
    String? startTime,
    String? endTime,
  }) async {
    await _service.optInCoverage(
      sessionId,
      coveringCourseId,
      startTime: startTime,
      endTime: endTime,
    );
    await refreshAll(silent: true);
  }

  Future<void> withdrawCoverage(String sessionId, {String? reason}) async {
    await _service.withdrawCoverage(sessionId, reason: reason);
    await refreshAll(silent: true);
  }

  Future<void> undoLastChange(String sessionId) async {
    await _service.undoLastLectureChange(sessionId);
    await _service.refreshBaseTimetable();
    await refreshAll(silent: true);
  }

  void _subscribeRealtime() {
    final uid = _profile?.id ?? 'anon';
    _sessionsChannel = _service.subscribeToTable(
      channelName: 'classcue_sessions_$uid',
      table: 'lecture_sessions',
      onChange: _scheduleRealtimeRefresh,
    );
    _baseTimetableChannel = _service.subscribeToTable(
      channelName: 'classcue_base_timetable_$uid',
      table: 'base_timetable',
      onChange: _scheduleReferenceAndTimetableRefresh,
    );
    // Audit B1: keep courses/cohorts/course_cohorts/course_faculty/student_electives fresh
    _referenceChannel = _service.subscribeToTables(
      channelName: 'classcue_reference_$uid',
      tables: const [
        'courses',
        'cohorts',
        'course_cohorts',
        'course_faculty',
        'student_electives',
      ],
      onChange: _scheduleReferenceAndTimetableRefresh,
    );
  }

  void _scheduleReferenceAndTimetableRefresh() {
    _refDebounceTimer?.cancel();
    _refDebounceTimer = Timer(const Duration(milliseconds: 450), () async {
      try {
        await _service.loadReferenceData(force: true);
      } catch (_) {}
      refreshAll(silent: true);
    });
  }

  void _scheduleRealtimeRefresh() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 350), () {
      refreshAll(silent: true);
    });
  }

  void _unsubscribe() {
    _debounceTimer?.cancel();
    _refDebounceTimer?.cancel();
    _service.removeChannel(_sessionsChannel);
    _service.removeChannel(_baseTimetableChannel);
    _service.removeChannel(_referenceChannel);
    _sessionsChannel = null;
    _baseTimetableChannel = null;
    _referenceChannel = null;
  }

  @override
  void dispose() {
    _unsubscribe();
    super.dispose();
  }
}
