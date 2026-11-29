import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../polls/polls_provider.dart';
import '../timetable/timetable_provider.dart';
import 'admin_rollover_section.dart';
import 'admin_user_cohort_sheets.dart';

enum _AdminTool { rollover, faculty, users, health }

enum _UsersSubTab { accounts, cohorts }

class _OldFacultyOption {
  const _OldFacultyOption({required this.key, required this.label});
  final String key;
  final String label;
}

/// Admin Action Hub & Tool Suite (Section 10):
/// - Four tactile editorial KCards opening each tool in place (slide + fade)
///   with a "← Admin tools" back chip and `PopScope` system-back handling.
/// - Publish or update timetable (`AdminRolloverSection`)
/// - Assign faculty (`reassign_course_faculty` w/ TBA & Audit D1/D5)
/// - Users & roles (sticky search, borderless rows, Cohorts management)
/// - System health (natural-height 2x2 Fraunces stat cards, Session Generator,
///   Expire Stale Polls confirmed via `showKSheet`).
class AdminToolsTab extends StatefulWidget {
  const AdminToolsTab({super.key});

  @override
  State<AdminToolsTab> createState() => _AdminToolsTabState();
}

class _AdminToolsTabState extends State<AdminToolsTab> {
  static const String _tbaFacultyKey = '__TBA__';

  _AdminTool? _activeTool;
  _UsersSubTab _usersSubTab = _UsersSubTab.accounts;

  // --- Faculty Reassignment & TBA Assignment state ---
  String? _reassignCourseId;
  String? _reassignOldFacultyId; // null or _tbaFacultyKey or faculty UUID
  String? _reassignNewFacultyId;
  late DateTime _reassignEffFrom;
  final _reassignReasonCtrl = TextEditingController();
  bool _reassigning = false;
  String? _reassignError;

  // --- Users & Cohorts state ---
  List<AdminUserEntry> _users = [];
  bool _loadingUsers = false;
  String? _usersError;
  final _userSearchCtrl = TextEditingController();

  // --- System Health state ---
  late DateTime _startDate;
  late DateTime _endDate;
  AdminOverviewCounts? _counts;
  bool _loadingCounts = true;
  bool _generating = false;
  bool _expiring = false;

  SupabaseService get _service => context.read<AuthProvider>().service;

  @override
  void initState() {
    super.initState();
    final today = DateTimeUtils.todayIst();
    _reassignEffFrom = today;
    _startDate = DateTimeUtils.mondayOfWeek(today);
    _endDate = _startDate.add(AppMotion.twentyDays);
    _userSearchCtrl.addListener(() => setState(() {}));

    _syncReassignSelection();
    _loadCounts();
  }

  @override
  void dispose() {
    _reassignReasonCtrl.dispose();
    _userSearchCtrl.dispose();
    super.dispose();
  }

  void _openTool(_AdminTool tool) {
    HapticFeedback.selectionClick();
    setState(() => _activeTool = tool);
    if (tool == _AdminTool.faculty) {
      _syncReassignSelection(notify: true);
    } else if (tool == _AdminTool.users && _users.isEmpty) {
      _loadUsers();
    } else if (tool == _AdminTool.health && _counts == null) {
      _loadCounts();
    }
  }

  void _backToHub() {
    if (_activeTool == null) return;
    HapticFeedback.selectionClick();
    setState(() => _activeTool = null);
  }

  String _toolTitle(_AdminTool tool) {
    switch (tool) {
      case _AdminTool.rollover:
        return 'Publish or update timetable';
      case _AdminTool.faculty:
        return 'Assign faculty';
      case _AdminTool.users:
        return 'Users & roles';
      case _AdminTool.health:
        return 'System health';
    }
  }

  bool _courseHasTbaSlots(String courseId) {
    final todayStr = DateTimeUtils.toSqlDate(DateTimeUtils.todayIst());
    return _service.baseTimetableEntries.any(
      (bt) =>
          bt.courseId == courseId &&
          bt.isFacultyTba &&
          (bt.effectiveTo == null || bt.effectiveTo!.compareTo(todayStr) >= 0),
    );
  }

  /// Ensures `_reassignCourseId`, `_reassignOldFacultyId`, and `_reassignNewFacultyId`
  /// always match live `_service.courses` and `_service.activeFaculty` (Audit D5 + TBA).
  void _syncReassignSelection({bool notify = false}) {
    final courses = _service.courses;
    if (courses.isEmpty) {
      _reassignCourseId = null;
      _reassignOldFacultyId = null;
      _reassignNewFacultyId = null;
      if (notify && mounted) setState(() {});
      return;
    }

    if (_reassignCourseId == null ||
        !courses.any((c) => c.id == _reassignCourseId)) {
      final tbaCourse = courses.where((c) => _courseHasTbaSlots(c.id)).toList();
      _reassignCourseId = tbaCourse.isNotEmpty
          ? tbaCourse.first.id
          : courses.first.id;
    }

    final courseId = _reassignCourseId!;
    final assigned = _service.facultyForCourse(courseId);
    final hasTba = _courseHasTbaSlots(courseId) || assigned.isEmpty;

    final validOldKeys = <String>[
      if (hasTba) _tbaFacultyKey,
      ...assigned.map((cf) => cf.facultyId),
    ];

    if (_reassignOldFacultyId == null ||
        !validOldKeys.contains(_reassignOldFacultyId)) {
      _reassignOldFacultyId = validOldKeys.isNotEmpty
          ? validOldKeys.first
          : null;
    }

    final excludeId = _reassignOldFacultyId == _tbaFacultyKey
        ? null
        : _reassignOldFacultyId;
    final candidates = _service.activeFaculty
        .where((f) => f.id != excludeId)
        .toList();
    if (_reassignNewFacultyId == null ||
        !candidates.any((f) => f.id == _reassignNewFacultyId)) {
      _reassignNewFacultyId = candidates.isNotEmpty
          ? candidates.first.id
          : null;
    }

    if (notify && mounted) setState(() {});
  }

  void _selectCourseForReassign(String courseId) {
    setState(() {
      _reassignCourseId = courseId;
      _reassignOldFacultyId = null;
      _reassignNewFacultyId = null;
      _reassignError = null;
      _syncReassignSelection();
    });
  }

  Future<void> _submitFacultyReassignment() async {
    if (_reassignCourseId == null ||
        _reassignOldFacultyId == null ||
        _reassignNewFacultyId == null) {
      return;
    }
    final isTbaAssignment = _reassignOldFacultyId == _tbaFacultyKey;
    final course = _service.courseById(_reassignCourseId);
    final oldFac = isTbaAssignment
        ? null
        : _service.facultyById(_reassignOldFacultyId);
    final newFac = _service.facultyById(_reassignNewFacultyId);

    final confirmed = await ConfirmActionDialog.show(
      context,
      title: isTbaAssignment
          ? 'Assign Faculty to TBA Course?'
          : 'Reassign Course Faculty?',
      subtitle: isTbaAssignment
          ? 'Assigns this instructor to all unassigned (TBA) recurring slots and upcoming TBA lecture sessions from the effective date onward.'
          : 'Splits active base timetable rows and updates future dated sessions from the effective date onward. Students, CRs, and both instructors will be notified.',
      rows: [
        ConfirmationDetailRow(
          label: 'Course',
          value: '${course?.code ?? ''} — ${course?.name ?? ''}',
        ),
        ConfirmationDetailRow(
          label: isTbaAssignment ? 'TBA Assignment' : 'Instructor Handover',
          strikethroughOldValue: isTbaAssignment
              ? 'Faculty TBA (Unassigned)'
              : (oldFac?.displayLabel ?? 'Current Faculty'),
          value: newFac?.displayLabel ?? 'New Faculty',
        ),
        ConfirmationDetailRow(
          label: 'Effective From',
          value: DateTimeUtils.formatCampusDateFull(_reassignEffFrom),
        ),
        if (_reassignReasonCtrl.text.trim().isNotEmpty)
          ConfirmationDetailRow(
            label: 'Reason',
            value: _reassignReasonCtrl.text.trim(),
          ),
      ],
      confirmLabel: isTbaAssignment
          ? 'Confirm TBA Assignment'
          : 'Confirm Reassignment',
    );
    if (!confirmed || !mounted) return;

    setState(() {
      _reassigning = true;
      _reassignError = null;
    });
    try {
      final res = await _service.reassignCourseFaculty(
        courseId: _reassignCourseId!,
        oldFacultyId: isTbaAssignment ? null : _reassignOldFacultyId,
        newFacultyId: _reassignNewFacultyId!,
        effectiveFrom: _reassignEffFrom,
        reason: _reassignReasonCtrl.text,
      );
      await _service.loadReferenceData(force: true);
      if (!mounted) return;
      await Future.wait([
        context.read<TimetableProvider>().refreshAll(silent: true),
        _loadCounts(),
      ]);
      if (!mounted) return;
      _reassignReasonCtrl.clear();
      _syncReassignSelection();
      setState(() => _reassigning = false);
      showKSnack(
        context,
        '${isTbaAssignment ? 'Assigned' : 'Reassigned'} ${res['course_code'] ?? course?.code}: ${res['updated_base_slots']} weekly slot(s) and ${res['updated_sessions']} future session(s) updated.',
      );
    } catch (e) {
      if (!mounted) return;
      final errMsg = DateTimeUtils.prettifyError(e);
      setState(() {
        _reassigning = false;
        _reassignError = errMsg;
      });
      showKSnack(context, errMsg, isError: true);
    }
  }

  Future<void> _loadUsers() async {
    setState(() {
      _loadingUsers = true;
      _usersError = null;
    });
    try {
      final list = await _service.adminListUsers();
      if (!mounted) return;
      setState(() {
        _users = list;
        _loadingUsers = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _usersError = DateTimeUtils.prettifyError(e);
        _loadingUsers = false;
      });
    }
  }

  Future<void> _loadCounts() async {
    setState(() => _loadingCounts = true);
    try {
      final counts = await _service.fetchAdminOverviewCounts();
      if (!mounted) return;
      setState(() {
        _counts = counts;
        _loadingCounts = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingCounts = false);
      showKSnack(context, DateTimeUtils.prettifyError(e), isError: true);
    }
  }

  Future<void> _pickDateRange() async {
    final today = DateTimeUtils.todayIst();
    final range = await showDateRangePicker(
      context: context,
      firstDate: today.subtract(AppMotion.thirtyDays),
      lastDate: today.add(AppMotion.sixMonths),
      initialDateRange: DateTimeRange(start: _startDate, end: _endDate),
      helpText: 'Select date range (max 90 days)',
    );
    if (range != null) {
      if (range.duration.inDays > 90) {
        if (!mounted) return;
        showKSnack(
          context,
          'Range cannot exceed 90 days in a single generate_lecture_sessions call.',
          isError: true,
        );
        return;
      }
      setState(() {
        _startDate = range.start;
        _endDate = range.end;
      });
    }
  }

  Future<void> _generateSessions() async {
    final confirmed = await ConfirmActionDialog.show(
      context,
      title: 'Generate Dated Sessions?',
      subtitle: 'Idempotently materializes lecture sessions from the weekly base timetable for dates not already generated, cancelled, or rescheduled.',
      rows: [
        ConfirmationDetailRow(
          label: 'Date Range',
          value:
              '${DateTimeUtils.formatCampusDateFull(_startDate)} → ${DateTimeUtils.formatCampusDateFull(_endDate)} (${_endDate.difference(_startDate).inDays + 1} days)',
        ),
      ],
      confirmLabel: 'Generate Sessions',
    );
    if (!confirmed || !mounted) return;

    setState(() => _generating = true);
    try {
      final inserted = await _service.generateLectureSessions(
        startDate: _startDate,
        endDate: _endDate,
      );
      if (!mounted) return;
      await Future.wait([
        _loadCounts(),
        context.read<TimetableProvider>().refreshAll(silent: true),
      ]);
      if (!mounted) return;
      showKSnack(
        context,
        inserted == 0
            ? 'All sessions in this range were already materialized (0 inserted).'
            : 'Generated $inserted new dated lecture sessions.',
      );
    } catch (e) {
      if (!mounted) return;
      showKSnack(context, DateTimeUtils.prettifyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _expireStalePolls() async {
    final staleCount = _counts?.stalePolls ?? 0;
    final confirmed = await showKSheet<bool>(
      context: context,
      title: 'Expire Stale Polls?',
      maxHeightFactor: 0.55,
      builder: (sheetCtx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              staleCount > 0
                  ? '$staleCount open poll(s) closed more than 48 hours ago without faculty confirmation. Expiring them marks each as Cancelled (Fallback).'
                  : 'Closes any open polls whose voting deadline passed more than 48 hours ago as Cancelled (Fallback).',
              style: AppTokens.meta,
            ),
            const SizedBox(height: AppTokens.s20),
            Row(
              children: [
                Expanded(
                  child: KButton.secondary(
                    label: 'Cancel',
                    onPressed: () => Navigator.of(sheetCtx).pop(false),
                  ),
                ),
                const SizedBox(width: AppTokens.s12),
                Expanded(
                  child: KButton.primary(
                    label: 'Expire stale polls',
                    onPressed: () => Navigator.of(sheetCtx).pop(true),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    setState(() => _expiring = true);
    try {
      final closed = await _service.expireStalePolls();
      if (!mounted) return;
      await Future.wait([
        _loadCounts(),
        context.read<PollsProvider>().refreshAll(silent: true),
      ]);
      if (!mounted) return;
      showKSnack(
        context,
        closed == 0
            ? 'No stale polls (>48h past close) found.'
            : 'Closed $closed stale poll(s) as Cancelled (Fallback).',
      );
    } catch (e) {
      if (!mounted) return;
      showKSnack(context, DateTimeUtils.prettifyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _expiring = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final enteringTool = _activeTool != null;

    return PopScope(
      canPop: _activeTool == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _activeTool != null) {
          _backToHub();
        }
      },
      child: RefreshIndicator(
        color: AppTokens.goldDeep,
        backgroundColor: AppTokens.surface,
        onRefresh: () async {
          await _service.loadReferenceData(force: true);
          _syncReassignSelection();
          if (_activeTool == _AdminTool.users) {
            await _loadUsers();
          } else {
            await _loadCounts();
          }
          if (mounted) setState(() {});
        },
        child: AnimatedSwitcher(
          duration: AppMotion.duration(context, AppMotion.emphasized),
          reverseDuration: AppMotion.duration(context, AppMotion.exit),
          switchInCurve: AppMotion.emphasizedCurve,
          switchOutCurve: AppMotion.exitCurve,
          transitionBuilder: (child, animation) {
            if (AppMotion.isReduced(context)) return child;
            final isTarget = child.key == ValueKey(_activeTool);
            final dir = (enteringTool == isTarget) ? 1.0 : -1.0;
            return FadeTransition(
              opacity: animation,
              child: AnimatedBuilder(
                animation: animation,
                builder: (context, inner) {
                  return Transform.translate(
                    offset: Offset(
                      dir * AppMotion.daySlidePx * (1 - animation.value),
                      0,
                    ),
                    child: inner,
                  );
                },
                child: child,
              ),
            );
          },
          child: KeyedSubtree(
            key: ValueKey(_activeTool),
            child: _activeTool == null
                ? _buildActionHub(bottomInset)
                : _buildToolDetail(_activeTool!, bottomInset),
          ),
        ),
      ),
    );
  }

  // ===========================================================================
  // ACTION HUB
  // ===========================================================================
  Widget _buildActionHub(double bottomInset) {
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppTokens.screenPadding,
        AppTokens.s16,
        AppTokens.screenPadding,
        bottomInset + AppTokens.s16,
      ),
      children: [
        const Text('Admin tools', style: AppTokens.title),
        const SizedBox(height: AppTokens.s4),
        const Text(
          'Manage semester timetables, faculty assignments, accounts, and database health.',
          style: AppTokens.meta,
        ),
        const SizedBox(height: AppTokens.s20),
        StaggerScope(
          child: Column(
            children: [
              StaggerIn(
                index: 0,
                child: _HubActionCard(
                  icon: Icons.upload_file_rounded,
                  title: 'Publish or update timetable',
                  subtitle:
                      'Roll a semester schedule out to one or more cohorts.',
                  onTap: () => _openTool(_AdminTool.rollover),
                ),
              ),
              const SizedBox(height: AppTokens.s12),
              StaggerIn(
                index: 1,
                child: _HubActionCard(
                  icon: Icons.swap_horiz_rounded,
                  title: 'Assign faculty',
                  subtitle:
                      'Fill TBA slots or hand a course to another instructor.',
                  onTap: () => _openTool(_AdminTool.faculty),
                ),
              ),
              const SizedBox(height: AppTokens.s12),
              StaggerIn(
                index: 2,
                child: _HubActionCard(
                  icon: Icons.people_outline_rounded,
                  title: 'Users & roles',
                  subtitle: 'Search accounts and see who has which role.',
                  onTap: () => _openTool(_AdminTool.users),
                ),
              ),
              const SizedBox(height: AppTokens.s12),
              StaggerIn(
                index: 3,
                child: _HubActionCard(
                  icon: Icons.monitor_heart_outlined,
                  title: 'System health',
                  subtitle: 'Generate sessions, expire stale polls, check database totals.',
                  onTap: () => _openTool(_AdminTool.health),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildToolDetail(_AdminTool tool, double bottomInset) {
    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppTokens.screenPadding,
        AppTokens.s12,
        AppTokens.screenPadding,
        bottomInset + AppTokens.s24,
      ),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Semantics(
            button: true,
            label: 'Back to Admin tools',
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: _backToHub,
                customBorder: const StadiumBorder(),
                splashColor: AppTokens.splashGold,
                highlightColor: Colors.transparent,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: AppTokens.touchMin,
                  ),
                  child: Center(
                    widthFactor: 1,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppTokens.s12,
                        vertical: AppTokens.s8,
                      ),
                      decoration: BoxDecoration(
                        color: AppTokens.stone,
                        borderRadius: BorderRadius.circular(AppTokens.rStadium),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.arrow_back_rounded,
                            size: 16,
                            color: AppTokens.ink,
                          ),
                          SizedBox(width: AppTokens.s6),
                          Text('Admin tools', style: AppTokens.label),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppTokens.s8),
        Text(_toolTitle(tool), style: AppTokens.title),
        const SizedBox(height: AppTokens.s16),

        if (tool == _AdminTool.rollover)
          AdminRolloverSection(
            onPublished: () async {
              _syncReassignSelection(notify: true);
              if (!mounted) return;
              await Future.wait([
                context.read<TimetableProvider>().refreshAll(silent: true),
                _loadCounts(),
              ]);
            },
          )
        else if (tool == _AdminTool.faculty)
          ..._buildFacultyReassignSection()
        else if (tool == _AdminTool.users)
          ..._buildUsersAndCohortsSection()
        else
          ..._buildSystemHealthSection(),
      ],
    );
  }

  // ===========================================================================
  // 2. ASSIGN FACULTY (TBA & MID-TERM REASSIGNMENT)
  // ===========================================================================
  List<Widget> _buildFacultyReassignSection() {
    _syncReassignSelection();
    final today = DateTimeUtils.todayIst();
    final courses = _service.courses;
    final selectedCourseId = _reassignCourseId;
    Course? selectedCourseObj;
    for (final c in courses) {
      if (c.id == selectedCourseId) {
        selectedCourseObj = c;
        break;
      }
    }

    final assignedList = selectedCourseId != null
        ? _service.facultyForCourse(selectedCourseId)
        : const <CourseFaculty>[];
    final hasTbaOption =
        selectedCourseId != null &&
        (_courseHasTbaSlots(selectedCourseId) || assignedList.isEmpty);
    final isTbaMode = _reassignOldFacultyId == _tbaFacultyKey;

    final oldOptions = <_OldFacultyOption>[
      if (hasTbaOption)
        const _OldFacultyOption(
          key: _tbaFacultyKey,
          label: 'TBA — Unassigned slots / course',
        ),
      ...assignedList.map((cf) {
        final f = _service.facultyById(cf.facultyId);
        return _OldFacultyOption(
          key: cf.facultyId,
          label: f?.displayLabel ?? cf.facultyId,
        );
      }),
    ];

    _OldFacultyOption? selectedOldOpt;
    for (final opt in oldOptions) {
      if (opt.key == _reassignOldFacultyId) {
        selectedOldOpt = opt;
        break;
      }
    }

    final candidateFaculty = _service.activeFaculty
        .where((f) => isTbaMode || f.id != _reassignOldFacultyId)
        .toList();
    FacultyDirectoryEntry? selectedNewFac;
    for (final f in candidateFaculty) {
      if (f.id == _reassignNewFacultyId) {
        selectedNewFac = f;
        break;
      }
    }

    final isFutureHandover = !isTbaMode && _reassignEffFrom.isAfter(today);

    return [
      KCard(
        padding: const EdgeInsets.all(AppTokens.s20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Assign an instructor to TBA slots or hand over an existing course and its future dated sessions without losing past history.',
              style: AppTokens.meta,
            ),
            const SizedBox(height: AppTokens.s16),

            KSelectField<Course>(
              label: 'Course',
              sheetTitle: 'Select Course',
              items: courses,
              value: selectedCourseObj,
              prefixIcon: const Icon(
                Icons.book_outlined,
                size: 20,
                color: AppTokens.inkSoft,
              ),
              itemLabel: (c) =>
                  '${c.code} · ${c.name}${_courseHasTbaSlots(c.id) ? ' [TBA]' : ''}',
              itemSubtitle: (c) => c.code,
              onChanged: (course) {
                if (course != null) _selectCourseForReassign(course.id);
              },
            ),
            const SizedBox(height: AppTokens.s16),

            if (oldOptions.isNotEmpty) ...[
              KSelectField<_OldFacultyOption>(
                label: 'Current Faculty / TBA',
                sheetTitle: 'Select Current Faculty or TBA',
                items: oldOptions,
                value: selectedOldOpt,
                prefixIcon: const Icon(
                  Icons.person_outline_rounded,
                  size: 20,
                  color: AppTokens.inkSoft,
                ),
                itemLabel: (opt) => opt.label,
                onChanged: (opt) {
                  if (opt == null) return;
                  final id = opt.key;
                  final exclude = id == _tbaFacultyKey ? null : id;
                  final nextCands = _service.activeFaculty
                      .where((f) => f.id != exclude)
                      .toList();
                  setState(() {
                    _reassignOldFacultyId = id;
                    _reassignError = null;
                    if (_reassignNewFacultyId == exclude ||
                        !nextCands.any((f) => f.id == _reassignNewFacultyId)) {
                      _reassignNewFacultyId = nextCands.isNotEmpty
                          ? nextCands.first.id
                          : null;
                    }
                  });
                },
              ),
              const SizedBox(height: AppTokens.s16),
            ],

            KSelectField<FacultyDirectoryEntry>(
              label: 'New Active Faculty',
              sheetTitle: 'Select Incoming Faculty',
              items: candidateFaculty,
              value: selectedNewFac,
              prefixIcon: const Icon(
                Icons.person_add_alt_1_outlined,
                size: 20,
                color: AppTokens.inkSoft,
              ),
              itemLabel: (f) => f.displayLabel,
              itemSubtitle: (f) => f.facultyCode,
              onChanged: (f) => setState(() {
                _reassignNewFacultyId = f?.id;
                _reassignError = null;
              }),
            ),
            const SizedBox(height: AppTokens.s16),

            _AdminDateTrigger(
              label: 'Effective From',
              valueText: DateTimeUtils.formatCampusDateFull(_reassignEffFrom),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _reassignEffFrom.isBefore(today)
                      ? today
                      : _reassignEffFrom,
                  firstDate: today,
                  lastDate: today.add(AppMotion.sixMonths),
                );
                if (picked != null) {
                  setState(() {
                    _reassignEffFrom = picked;
                    _reassignError = null;
                  });
                }
              },
            ),

            if (isFutureHandover) ...[
              const SizedBox(height: AppTokens.s12),
              Container(
                padding: const EdgeInsets.all(AppTokens.s12),
                decoration: BoxDecoration(
                  color: AppTokens.goldWash,
                  borderRadius: BorderRadius.circular(AppTokens.rInput),
                ),
                child: Text(
                  'Future handover: outgoing faculty will remain attached to this course (non-primary) until the handover date so their current lectures remain manageable.',
                  style: AppTokens.caption.copyWith(color: AppTokens.ink),
                ),
              ),
            ],

            const SizedBox(height: AppTokens.s16),
            KField(
              controller: _reassignReasonCtrl,
              label: 'Reason / Handover Note (optional)',
              hintText: 'e.g., Visiting faculty confirmed for Module 3',
              maxLines: 2,
              textInputAction: TextInputAction.done,
            ),

            if (_reassignError != null) ...[
              const SizedBox(height: AppTokens.s12),
              Container(
                padding: const EdgeInsets.all(AppTokens.s12),
                decoration: BoxDecoration(
                  color: AppTokens.dangerWash,
                  borderRadius: BorderRadius.circular(AppTokens.rInput),
                ),
                child: Text(
                  _reassignError!,
                  style: AppTokens.caption.copyWith(
                    color: AppTokens.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],

            const SizedBox(height: AppTokens.s20),
            KButton.primary(
              icon: isTbaMode
                  ? Icons.person_add_alt_1_rounded
                  : Icons.swap_horiz_rounded,
              label: isTbaMode ? 'Assign Faculty to TBA' : 'Reassign Faculty',
              loading: _reassigning,
              onPressed:
                  (_reassigning ||
                      selectedCourseId == null ||
                      _reassignOldFacultyId == null ||
                      _reassignNewFacultyId == null)
                  ? null
                  : _submitFacultyReassignment,
            ),
          ],
        ),
      ),
    ];
  }

  // ===========================================================================
  // 3. USERS & ROLES (+ COHORTS)
  // ===========================================================================
  List<Widget> _buildUsersAndCohortsSection() {
    final query = _userSearchCtrl.text.trim().toLowerCase();
    final filteredUsers = query.isEmpty
        ? _users
        : _users.where((u) {
            return u.fullName.toLowerCase().contains(query) ||
                u.email.toLowerCase().contains(query) ||
                u.role.toLowerCase().contains(query) ||
                (u.facultyCode?.toLowerCase().contains(query) ?? false) ||
                (u.facultyType?.toLowerCase().contains(query) ?? false) ||
                (u.cohortCode?.toLowerCase().contains(query) ?? false);
          }).toList();
    final cohorts = _service.cohorts;

    return [
      KSegmented<_UsersSubTab>(
        options: [
          KSegmentOption(
            value: _UsersSubTab.accounts,
            label: 'Accounts (${_users.length})',
          ),
          KSegmentOption(
            value: _UsersSubTab.cohorts,
            label: 'Cohorts (${cohorts.length})',
          ),
        ],
        value: _usersSubTab,
        onChanged: (next) => setState(() => _usersSubTab = next),
      ),
      const SizedBox(height: AppTokens.s16),

      if (_usersSubTab == _UsersSubTab.accounts) ...[
        KField(
          controller: _userSearchCtrl,
          hintText: 'Search by name, email, role, code…',
          textInputAction: TextInputAction.search,
          prefixIcon: const Icon(
            Icons.search_rounded,
            size: 20,
            color: AppTokens.inkSoft,
          ),
          suffixIcon: query.isNotEmpty
              ? IconButton(
                  tooltip: 'Clear search',
                  onPressed: () => _userSearchCtrl.clear(),
                  icon: const Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: AppTokens.inkSoft,
                  ),
                )
              : null,
        ),
        const SizedBox(height: AppTokens.s16),

        if (_loadingUsers && _users.isEmpty)
          const KSkeletonScope(
            child: Column(
              children: [
                KSkeletonRow(),
                SizedBox(height: AppTokens.s8),
                KSkeletonRow(),
                SizedBox(height: AppTokens.s8),
                KSkeletonRow(),
              ],
            ),
          )
        else if (_usersError != null)
          EmptyStateView(
            icon: Icons.error_outline_rounded,
            title: 'Could not load users',
            subtitle: _usersError!,
            action: KButton.secondary(
              label: 'Retry',
              expand: false,
              onPressed: _loadUsers,
            ),
          )
        else if (filteredUsers.isEmpty)
          const EmptyStateView(
            icon: Icons.person_search_rounded,
            title: 'No matching users',
            subtitle: 'Try a different search term or pull down to refresh.',
          )
        else
          ...filteredUsers.map((u) => _buildUserRow(u)),
      ] else ...[
        KButton.primary(
          icon: Icons.add_rounded,
          label: 'New Cohort',
          onPressed: () async {
            final created = await AdminCohortDialog.show(context);
            if (created && mounted) {
              await _service.loadReferenceData(force: true);
              setState(() {});
              if (!mounted) return;
              showKSnack(context, 'New cohort created.');
            }
          },
        ),
        const SizedBox(height: AppTokens.s16),
        ...cohorts.map((c) => _buildCohortCard(c)),
      ],
    ];
  }

  KStatusTone _roleTone(String role) {
    switch (role) {
      case 'admin':
        return KStatusTone.warn;
      case 'faculty':
        return KStatusTone.gold;
      case 'cr':
        return KStatusTone.info;
      default:
        return KStatusTone.neutral;
    }
  }

  Widget _buildUserRow(AdminUserEntry u) {
    final codeTag = u.role == 'faculty'
        ? (u.facultyCode ?? 'FAC')
        : u.role == 'student'
        ? '${u.cohortCode ?? 'Unassigned'} · ${u.labBatch}'
        : u.role == 'cr'
        ? (u.cohortCode ?? 'CR')
        : 'GBS';
    final initial = u.fullName.isNotEmpty ? u.fullName[0].toUpperCase() : 'U';

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s8),
      child: Material(
        color: AppTokens.surface,
        borderRadius: BorderRadius.circular(AppTokens.rInput),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () async {
            final updated = await AdminEditUserSheet.show(context, u);
            if (updated && mounted) {
              await _service.loadReferenceData(force: true);
              await _loadUsers();
              if (!mounted) return;
              showKSnack(context, 'Updated ${u.fullName}.');
            }
          },
          splashColor: AppTokens.splashGold,
          highlightColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppTokens.s12,
              vertical: AppTokens.s12,
            ),
            child: Row(
              children: [
                Container(
                  width: AppTokens.avatarMd,
                  height: AppTokens.avatarMd,
                  decoration: const BoxDecoration(
                    color: AppTokens.goldWash,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    initial,
                    style: AppTokens.label.copyWith(color: AppTokens.goldDeep),
                  ),
                ),
                const SizedBox(width: AppTokens.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        u.fullName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTokens.listTitle.copyWith(
                          color: u.isActive ? AppTokens.ink : AppTokens.inkSoft,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${u.email} · $codeTag',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTokens.meta,
                      ),
                      const SizedBox(height: AppTokens.s6),
                      Wrap(
                        spacing: AppTokens.s6,
                        runSpacing: AppTokens.s4,
                        children: [
                          KStatusPill(
                            label: u.roleDisplayLabel,
                            tone: _roleTone(u.role),
                          ),
                          if (!u.isActive)
                            const KStatusPill(
                              label: 'Inactive',
                              tone: KStatusTone.danger,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppTokens.s8),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: AppTokens.inkSoft,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCohortCard(Cohort c) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s12),
      child: KCard(
        padding: const EdgeInsets.all(AppTokens.s16),
        onTap: () async {
          final saved = await AdminCohortDialog.show(context, cohort: c);
          if (saved && mounted) {
            await _service.loadReferenceData(force: true);
            await _loadUsers();
            setState(() {});
            if (!mounted) return;
            showKSnack(context, 'Cohort updated.');
          }
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    c.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: AppTokens.cardTitle,
                  ),
                ),
                const SizedBox(width: AppTokens.s8),
                Text(
                  'Edit / Promote',
                  style: AppTokens.statusPill.copyWith(
                    color: AppTokens.goldDeep,
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: AppTokens.goldDeep,
                ),
              ],
            ),
            const SizedBox(height: AppTokens.s4),
            Text(
              '${c.program} · Semester ${c.semester}',
              style: AppTokens.meta,
            ),
            const SizedBox(height: AppTokens.s8),
            Wrap(
              spacing: AppTokens.s6,
              runSpacing: AppTokens.s6,
              children: [
                KStatusPill(label: c.code, tone: KStatusTone.neutral),
                if (c.curriculumTag != null && c.curriculumTag!.isNotEmpty)
                  KStatusPill(
                    label: c.curriculumTag!,
                    tone: KStatusTone.neutral,
                  ),
                if (c.isProvisional)
                  KStatusPill(
                    label:
                        c.timetableVersionLabel != null &&
                            c.timetableVersionLabel!.isNotEmpty
                        ? 'Provisional · ${c.timetableVersionLabel}'
                        : 'Provisional',
                    tone: KStatusTone.warn,
                  ),
                if (!c.isActive)
                  const KStatusPill(
                    label: 'Inactive',
                    tone: KStatusTone.danger,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // 4. SYSTEM HEALTH (NATURAL-HEIGHT 2x2 STATS + ACTION CARDS)
  // ===========================================================================
  List<Widget> _buildSystemHealthSection() {
    final counts = _counts;

    return [
      if (_loadingCounts && counts == null)
        const KSkeletonScope(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(child: KSkeletonStatTile()),
                  SizedBox(width: AppTokens.s12),
                  Expanded(child: KSkeletonStatTile()),
                ],
              ),
              SizedBox(height: AppTokens.s12),
              Row(
                children: [
                  Expanded(child: KSkeletonStatTile()),
                  SizedBox(width: AppTokens.s12),
                  Expanded(child: KSkeletonStatTile()),
                ],
              ),
            ],
          ),
        )
      else ...[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _NaturalStatCard(
                value:
                    '${counts?.baseSlots ?? _service.baseTimetableEntries.length}',
                label: 'Weekly base slots',
              ),
            ),
            const SizedBox(width: AppTokens.s12),
            Expanded(
              child: _NaturalStatCard(
                value: '${counts?.upcomingSessions ?? 0}',
                label: 'Upcoming sessions',
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.s12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _NaturalStatCard(
                value:
                    '${counts?.tbaBaseSlots ?? 0}/${counts?.tbaUpcomingSessions ?? 0}',
                label: 'TBA slots / upcoming',
              ),
            ),
            const SizedBox(width: AppTokens.s12),
            Expanded(
              child: _NaturalStatCard(
                value: '${counts?.openPolls ?? 0}/${counts?.stalePolls ?? 0}',
                label: 'Open / stale polls',
              ),
            ),
          ],
        ),
      ],
      const SizedBox(height: AppTokens.s16),

      // Session Generator Card
      KCard(
        padding: const EdgeInsets.all(AppTokens.s20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Session Generator', style: AppTokens.cardTitle),
            const SizedBox(height: AppTokens.s6),
            const Text(
              'Materializes dated lecture sessions from the active base_timetable using the idempotent generate_lecture_sessions RPC (up to 90 days).',
              style: AppTokens.meta,
            ),
            const SizedBox(height: AppTokens.s16),
            _AdminDateTrigger(
              label: 'Date range',
              valueText:
                  '${DateTimeUtils.formatCampusDate(_startDate)} – ${DateTimeUtils.formatCampusDate(_endDate)} (${_endDate.difference(_startDate).inDays + 1}d)',
              onTap: _pickDateRange,
            ),
            const SizedBox(height: AppTokens.s16),
            KButton.primary(
              icon: Icons.play_arrow_rounded,
              label: 'Generate Upcoming Sessions',
              loading: _generating,
              onPressed: _generating ? null : _generateSessions,
            ),
          ],
        ),
      ),
      const SizedBox(height: AppTokens.s16),

      // Expire Stale Polls Card
      KCard(
        padding: const EdgeInsets.all(AppTokens.s20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Expire Stale Polls', style: AppTokens.cardTitle),
            const SizedBox(height: AppTokens.s6),
            const Text(
              'Closes open polls whose voting deadline passed more than 48 hours ago as Cancelled (Fallback) via expire_stale_polls().',
              style: AppTokens.meta,
            ),
            const SizedBox(height: AppTokens.s16),
            KButton.primary(
              icon: Icons.timer_off_outlined,
              label: 'Expire Stale Polls',
              loading: _expiring,
              onPressed: _expiring ? null : _expireStalePolls,
            ),
          ],
        ),
      ),
      const SizedBox(height: AppTokens.s16),

      // Database totals summary pills
      KCard(
        padding: const EdgeInsets.all(AppTokens.s16),
        child: Wrap(
          spacing: AppTokens.s8,
          runSpacing: AppTokens.s8,
          children: [
            KStatusPill(
              label:
                  '${counts?.activeCohorts ?? _service.cohorts.where((c) => c.isActive).length} Active Cohorts',
              tone: KStatusTone.neutral,
            ),
            if ((counts?.provisionalCohorts ?? 0) > 0)
              KStatusPill(
                label: '${counts!.provisionalCohorts} Provisional',
                tone: KStatusTone.warn,
              ),
            KStatusPill(
              label: '${counts?.totalSessions ?? 0} Total Sessions',
              tone: KStatusTone.neutral,
            ),
            KStatusPill(
              label: '${_service.courses.length} Courses',
              tone: KStatusTone.neutral,
            ),
            KStatusPill(
              label: '${_service.rooms.length} Rooms',
              tone: KStatusTone.neutral,
            ),
            KStatusPill(
              label: '${_service.activeFaculty.length} Active Faculty',
              tone: KStatusTone.neutral,
            ),
          ],
        ),
      ),
    ];
  }
}

class _HubActionCard extends StatelessWidget {
  const _HubActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return KCard(
      padding: const EdgeInsets.all(AppTokens.s16),
      onTap: onTap,
      semanticLabel: '$title. $subtitle',
      child: Row(
        children: [
          Container(
            width: AppTokens.hubIconCircleSize,
            height: AppTokens.hubIconCircleSize,
            decoration: const BoxDecoration(
              color: AppTokens.goldWash,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 22, color: AppTokens.goldDeep),
          ),
          const SizedBox(width: AppTokens.s16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: AppTokens.cardTitle),
                const SizedBox(height: AppTokens.s4),
                Text(subtitle, style: AppTokens.meta),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.s8),
          const Icon(
            Icons.chevron_right_rounded,
            size: 22,
            color: AppTokens.inkSoft,
          ),
        ],
      ),
    );
  }
}

class _NaturalStatCard extends StatelessWidget {
  const _NaturalStatCard({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return KCard(
      padding: const EdgeInsets.all(AppTokens.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTokens.statValue,
          ),
          const SizedBox(height: AppTokens.s4),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTokens.meta,
          ),
        ],
      ),
    );
  }
}

class _AdminDateTrigger extends StatelessWidget {
  const _AdminDateTrigger({
    required this.label,
    required this.valueText,
    required this.onTap,
  });

  final String label;
  final String valueText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTokens.label),
        const SizedBox(height: AppTokens.s8),
        Material(
          color: AppTokens.stone,
          borderRadius: BorderRadius.circular(AppTokens.rInput),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              onTap();
            },
            splashColor: AppTokens.splashGold,
            highlightColor: Colors.transparent,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppTokens.inputHeight,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.s16),
                child: Row(
                  children: [
                    const Icon(
                      Icons.calendar_today_rounded,
                      size: 18,
                      color: AppTokens.inkSoft,
                    ),
                    const SizedBox(width: AppTokens.s12),
                    Expanded(
                      child: Text(
                        valueText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTokens.tabular(AppTokens.body),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
