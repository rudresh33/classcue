import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/csv_timetable_parser.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../polls/polls_provider.dart';
import '../timetable/timetable_provider.dart';
import 'admin_user_cohort_sheets.dart';

enum _AdminSection { rollover, faculty, users, maintenance }

/// Admin Reusability Suite with 4-segment switcher:
/// - `Rollover`: CSV Semester Timetable Import (Dry-Run + Atomic Publish)
/// - `Faculty`: Mid-Term Faculty Reassignment (`reassign_course_faculty`)
/// - `Users`: Searchable User Directory + Cohort Management/Promotion
/// - `Maintenance`: Session Generator & Expire Stale Polls
class AdminToolsTab extends StatefulWidget {
  const AdminToolsTab({super.key});

  @override
  State<AdminToolsTab> createState() => _AdminToolsTabState();
}

class _AdminToolsTabState extends State<AdminToolsTab> {
  _AdminSection _section = _AdminSection.rollover;

  // --- Rollover (CSV Import) state ---
  final _csvCtrl = TextEditingController();
  late DateTime _importEffFrom;
  DateTime? _importEffTo;
  bool _replaceExisting = true;
  int _generateDays = 21;
  bool _validatingCsv = false;
  bool _publishingCsv = false;
  List<String> _localCsvErrors = [];
  TimetableImportResult? _dryRunResult;
  String? _validatedFingerprint;

  // --- Faculty Reassignment state ---
  String? _reassignCourseId;
  String? _reassignOldFacultyId;
  String? _reassignNewFacultyId;
  late DateTime _reassignEffFrom;
  final _reassignReasonCtrl = TextEditingController();
  bool _reassigning = false;

  // --- Users & Cohorts state ---
  List<AdminUserEntry> _users = [];
  bool _loadingUsers = false;
  String? _usersError;
  final _userSearchCtrl = TextEditingController();

  // --- Maintenance state ---
  late DateTime _startDate;
  late DateTime _endDate;
  Map<String, int>? _counts;
  bool _loadingCounts = true;
  bool _generating = false;
  bool _expiring = false;

  SupabaseService get _service => context.read<AuthProvider>().service;

  @override
  void initState() {
    super.initState();
    final today = DateTimeUtils.todayIst();
    _importEffFrom = today;
    _reassignEffFrom = today;
    _startDate = DateTimeUtils.mondayOfWeek(today);
    _endDate = _startDate.add(const Duration(days: 20));
    _csvCtrl.addListener(_invalidateDryRunIfDirty);
    _userSearchCtrl.addListener(() => setState(() {}));

    final courses = _service.courses;
    if (courses.isNotEmpty) {
      _selectCourseForReassign(courses.first.id);
    }
    _loadCounts();
  }

  @override
  void dispose() {
    _csvCtrl.dispose();
    _reassignReasonCtrl.dispose();
    _userSearchCtrl.dispose();
    super.dispose();
  }

  String _currentImportFingerprint() {
    return [
      _csvCtrl.text,
      DateTimeUtils.toSqlDate(_importEffFrom),
      _importEffTo != null ? DateTimeUtils.toSqlDate(_importEffTo!) : '',
      '$_replaceExisting',
      '$_generateDays',
    ].join('|');
  }

  void _invalidateDryRunIfDirty() {
    if (_dryRunResult != null &&
        _validatedFingerprint != _currentImportFingerprint()) {
      setState(() {
        _dryRunResult = null;
        _validatedFingerprint = null;
      });
    }
  }

  bool get _canPublishCsv =>
      _dryRunResult != null &&
      _dryRunResult!.valid &&
      _validatedFingerprint == _currentImportFingerprint() &&
      !_validatingCsv &&
      !_publishingCsv;

  void _insertSampleTemplate() {
    final activeCohorts = _service.cohorts.where((c) => c.isActive).toList();
    final activeFaculty = _service.activeFaculty;
    final rooms = _service.rooms;

    final c1 = activeCohorts.isNotEmpty ? activeCohorts.first.code : 'IDS-SEM7';
    final c2 = activeCohorts.length > 1 ? activeCohorts[1].code : 'IDS-SEM9';
    final f1 = activeFaculty.isNotEmpty
        ? (activeFaculty.first.facultyCode ?? 'VP')
        : 'VP';
    final f2 = activeFaculty.length > 1
        ? (activeFaculty[1].facultyCode ?? 'ML')
        : 'ML';
    final r1 = rooms.isNotEmpty ? rooms.first.roomNumber : 'FF13';
    final r2 = rooms.length > 1 ? rooms[1].roomNumber : 'FF5';

    setState(() {
      _csvCtrl.text = CsvTimetableParser.sampleTemplate(
        cohort1: c1,
        cohort2: c2,
        faculty1: f1,
        faculty2: f2,
        room1: r1,
        room2: r2,
      );
      _localCsvErrors = [];
      _dryRunResult = null;
      _validatedFingerprint = null;
    });
  }

  Future<void> _runCsvDryRun() async {
    final parsed = CsvTimetableParser.parse(_csvCtrl.text);
    if (parsed.hasErrors) {
      setState(() {
        _localCsvErrors = parsed.errors;
        _dryRunResult = null;
        _validatedFingerprint = null;
      });
      return;
    }

    setState(() {
      _validatingCsv = true;
      _localCsvErrors = [];
      _dryRunResult = null;
      _validatedFingerprint = null;
    });

    try {
      final res = await _service.importSemesterTimetable(
        effectiveFrom: _importEffFrom,
        effectiveTo: _importEffTo,
        rows: parsed.rows,
        replaceExisting: _replaceExisting,
        generateDays: _generateDays,
        dryRun: true,
      );
      if (!mounted) return;
      setState(() {
        _dryRunResult = res;
        _validatedFingerprint = res.valid ? _currentImportFingerprint() : null;
        _validatingCsv = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _localCsvErrors = [DateTimeUtils.prettifyError(e)];
        _validatingCsv = false;
      });
    }
  }

  Future<void> _publishCsvTimetable() async {
    if (!_canPublishCsv) return;
    final parsed = CsvTimetableParser.parse(_csvCtrl.text);
    if (parsed.hasErrors) return;

    final dry = _dryRunResult!;
    final confirmed = await ConfirmActionDialog.show(
      context,
      title: 'Publish Semester Timetable?',
      subtitle: 'This atomically commits the validated CSV timetable, updates recurring slots, generates dated sessions, and notifies affected students & faculty.',
      rows: [
        ConfirmationDetailRow(
          label: 'Effective Window',
          value:
              '${DateTimeUtils.formatCampusDateFull(_importEffFrom)}${_importEffTo != null ? ' → ${DateTimeUtils.formatCampusDateFull(_importEffTo!)}' : ' onward'}',
        ),
        ConfirmationDetailRow(
          label: 'Slots & Courses',
          value:
              '${dry.newBaseSlots} new weekly slots · ${dry.newCourses} new courses · ${dry.closedBaseSlots} closed slots',
        ),
        ConfirmationDetailRow(
          label: 'Generated Sessions',
          value:
              '${dry.generatedSessions} dated lectures ($_generateDays days)',
        ),
      ],
      confirmLabel: 'Publish Timetable',
      warningText: dry.warnings.isNotEmpty ? dry.warnings.join(' ') : null,
    );
    if (!confirmed || !mounted) return;

    setState(() => _publishingCsv = true);
    try {
      final res = await _service.importSemesterTimetable(
        effectiveFrom: _importEffFrom,
        effectiveTo: _importEffTo,
        rows: parsed.rows,
        replaceExisting: _replaceExisting,
        generateDays: _generateDays,
        dryRun: false,
      );
      await _service.loadReferenceData(force: true);
      if (!mounted) return;
      await Future.wait([
        context.read<TimetableProvider>().refreshAll(silent: true),
        _loadCounts(),
      ]);
      if (!mounted) return;
      setState(() {
        _publishingCsv = false;
        _dryRunResult = res;
        _validatedFingerprint = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Published ${res.newBaseSlots} weekly slots and generated ${res.generatedSessions} sessions!',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _publishingCsv = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(DateTimeUtils.prettifyError(e))));
    }
  }

  void _selectCourseForReassign(String courseId) {
    final assigned = _service.facultyForCourse(courseId);
    final oldFid = assigned.isNotEmpty ? assigned.first.facultyId : null;
    final candidates = _service.activeFaculty
        .where((f) => f.id != oldFid)
        .toList();
    setState(() {
      _reassignCourseId = courseId;
      _reassignOldFacultyId = oldFid;
      _reassignNewFacultyId = candidates.isNotEmpty
          ? candidates.first.id
          : null;
    });
  }

  Future<void> _submitFacultyReassignment() async {
    if (_reassignCourseId == null ||
        _reassignOldFacultyId == null ||
        _reassignNewFacultyId == null) {
      return;
    }
    final course = _service.courseById(_reassignCourseId);
    final oldFac = _service.facultyById(_reassignOldFacultyId);
    final newFac = _service.facultyById(_reassignNewFacultyId);

    final confirmed = await ConfirmActionDialog.show(
      context,
      title: 'Reassign Course Faculty?',
      subtitle: 'Splits active base timetable rows and updates future dated sessions from the effective date onward. Students, CRs, and both instructors will be notified.',
      rows: [
        ConfirmationDetailRow(
          label: 'Course',
          value: '${course?.code ?? ''} — ${course?.name ?? ''}',
        ),
        ConfirmationDetailRow(
          label: 'Instructor Handover',
          strikethroughOldValue: oldFac?.displayLabel ?? 'Current Faculty',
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
      confirmLabel: 'Confirm Reassignment',
    );
    if (!confirmed || !mounted) return;

    setState(() => _reassigning = true);
    try {
      final res = await _service.reassignCourseFaculty(
        courseId: _reassignCourseId!,
        oldFacultyId: _reassignOldFacultyId!,
        newFacultyId: _reassignNewFacultyId!,
        effectiveFrom: _reassignEffFrom,
        reason: _reassignReasonCtrl.text,
      );
      await _service.loadReferenceData(force: true);
      if (!mounted) return;
      await context.read<TimetableProvider>().refreshAll(silent: true);
      if (!mounted) return;
      _reassignReasonCtrl.clear();
      _selectCourseForReassign(_reassignCourseId!);
      setState(() => _reassigning = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Reassigned ${res['course_code'] ?? course?.code}: ${res['updated_base_slots']} weekly slot(s) and ${res['updated_sessions']} future session(s) updated.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _reassigning = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(DateTimeUtils.prettifyError(e))));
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
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(DateTimeUtils.prettifyError(e))));
    }
  }

  Future<void> _pickDateRange() async {
    final today = DateTimeUtils.todayIst();
    final range = await showDateRangePicker(
      context: context,
      firstDate: today.subtract(const Duration(days: 30)),
      lastDate: today.add(const Duration(days: 180)),
      initialDateRange: DateTimeRange(start: _startDate, end: _endDate),
      helpText: 'Select date range (max 90 days)',
    );
    if (range != null) {
      if (range.duration.inDays > 90) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Range cannot exceed 90 days in a single generate_lecture_sessions call.',
            ),
          ),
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            inserted == 0
                ? 'All sessions in this range were already materialized (0 inserted).'
                : 'Generated $inserted new dated lecture sessions.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(DateTimeUtils.prettifyError(e))));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _expireStalePolls() async {
    setState(() => _expiring = true);
    try {
      final closed = await _service.expireStalePolls();
      if (!mounted) return;
      await Future.wait([
        _loadCounts(),
        context.read<PollsProvider>().refreshAll(silent: true),
      ]);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            closed == 0
                ? 'No stale polls (>48h past close) found.'
                : 'Closed $closed stale poll(s) as Cancelled (Fallback).',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(DateTimeUtils.prettifyError(e))));
    } finally {
      if (mounted) setState(() => _expiring = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: () async {
        await _service.loadReferenceData(force: true);
        if (_section == _AdminSection.users) {
          await _loadUsers();
        } else if (_section == _AdminSection.maintenance) {
          await _loadCounts();
        }
        if (mounted) setState(() {});
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          SegmentedButton<_AdminSection>(
            segments: const [
              ButtonSegment(
                value: _AdminSection.rollover,
                label: Text('Rollover', style: TextStyle(fontSize: 11.5)),
              ),
              ButtonSegment(
                value: _AdminSection.faculty,
                label: Text('Faculty', style: TextStyle(fontSize: 11.5)),
              ),
              ButtonSegment(
                value: _AdminSection.users,
                label: Text('Users', style: TextStyle(fontSize: 11.5)),
              ),
              ButtonSegment(
                value: _AdminSection.maintenance,
                label: Text('Maint.', style: TextStyle(fontSize: 11.5)),
              ),
            ],
            selected: {_section},
            showSelectedIcon: false,
            onSelectionChanged: (sel) {
              final next = sel.first;
              setState(() => _section = next);
              if (next == _AdminSection.users && _users.isEmpty) {
                _loadUsers();
              } else if (next == _AdminSection.maintenance && _counts == null) {
                _loadCounts();
              }
            },
          ),
          const SizedBox(height: 14),

          if (_section == _AdminSection.rollover)
            ..._buildRolloverSection()
          else if (_section == _AdminSection.faculty)
            ..._buildFacultyReassignSection()
          else if (_section == _AdminSection.users)
            ..._buildUsersAndCohortsSection()
          else
            ..._buildMaintenanceSection(),
        ],
      ),
    );
  }

  // ===========================================================================
  // 1. ROLLOVER (CSV SEMESTER IMPORT)
  // ===========================================================================
  List<Widget> _buildRolloverSection() {
    final today = DateTimeUtils.todayIst();
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.upload_file_rounded,
                    color: AppTheme.primaryIndigo,
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Semester Timetable CSV Rollover',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Validate with a full transactional dry-run before publishing new weekly slots and generating dated sessions.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.inkMuted,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 12),

              // Effective From & Optional Effective To
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _importEffFrom.isBefore(today)
                              ? today
                              : _importEffFrom,
                          firstDate: today,
                          lastDate: today.add(const Duration(days: 365)),
                        );
                        if (picked != null) {
                          setState(() {
                            _importEffFrom = picked;
                            if (_importEffTo != null &&
                                _importEffTo!.isBefore(picked)) {
                              _importEffTo = null;
                            }
                          });
                          _invalidateDryRunIfDirty();
                        }
                      },
                      icon: const Icon(Icons.calendar_today_rounded, size: 15),
                      label: Text(
                        'From ${DateTimeUtils.formatCampusDate(_importEffFrom)}',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate:
                              _importEffTo ??
                              _importEffFrom.add(const Duration(days: 120)),
                          firstDate: _importEffFrom,
                          lastDate: _importEffFrom.add(
                            const Duration(days: 365),
                          ),
                        );
                        if (picked != null) {
                          setState(() => _importEffTo = picked);
                          _invalidateDryRunIfDirty();
                        }
                      },
                      icon: const Icon(Icons.event_rounded, size: 15),
                      label: Text(
                        _importEffTo != null
                            ? 'To ${DateTimeUtils.formatCampusDate(_importEffTo!)}'
                            : 'End Date (Opt.)',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  if (_importEffTo != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Clear Effective To',
                      onPressed: () {
                        setState(() => _importEffTo = null);
                        _invalidateDryRunIfDirty();
                      },
                      icon: const Icon(Icons.close_rounded, size: 18),
                    ),
                ],
              ),
              const SizedBox(height: 10),

              SwitchListTile.adaptive(
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 0,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: AppTheme.cardBorder),
                ),
                title: const Text(
                  'Replace existing active slots',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Closes current recurring slots for affected cohorts before inserting new ones.',
                  style: TextStyle(fontSize: 11.5),
                ),
                value: _replaceExisting,
                onChanged: (v) {
                  setState(() => _replaceExisting = v);
                  _invalidateDryRunIfDirty();
                },
              ),
              const SizedBox(height: 10),

              DropdownButtonFormField<int>(
                key: ValueKey('gen_days_$_generateDays'),
                initialValue: _generateDays,
                decoration: const InputDecoration(
                  labelText: 'Generate Dated Sessions',
                  prefixIcon: Icon(Icons.auto_awesome_motion_rounded),
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: 0, child: Text('0 days (base only)')),
                  DropdownMenuItem(value: 7, child: Text('7 days (1 week)')),
                  DropdownMenuItem(value: 14, child: Text('14 days (2 weeks)')),
                  DropdownMenuItem(value: 21, child: Text('21 days (3 weeks)')),
                  DropdownMenuItem(value: 30, child: Text('30 days (1 month)')),
                  DropdownMenuItem(
                    value: 60,
                    child: Text('60 days (2 months)'),
                  ),
                ],
                onChanged: (v) {
                  if (v == null) return;
                  setState(() => _generateDays = v);
                  _invalidateDryRunIfDirty();
                },
              ),
              const SizedBox(height: 12),

              Row(
                children: [
                  const Text(
                    'Timetable CSV',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.inkPrimary,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _insertSampleTemplate,
                    icon: const Icon(Icons.content_paste_go_rounded, size: 16),
                    label: const Text('Insert Sample Template'),
                  ),
                ],
              ),
              TextField(
                controller: _csvCtrl,
                maxLines: 8,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
                decoration: const InputDecoration(
                  hintText: 'cohort_code,course_code,course_name,faculty_code,room_number,day,start_time,end_time,batch,session_type',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _validatingCsv || _publishingCsv
                          ? null
                          : _runCsvDryRun,
                      icon: _validatingCsv
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.fact_check_outlined, size: 17),
                      label: const Text('Validate (Dry Run)'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _canPublishCsv ? _publishCsvTimetable : null,
                      icon: _publishingCsv
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.publish_rounded, size: 17),
                      label: const Text('Publish Timetable'),
                    ),
                  ),
                ],
              ),

              // Local CSV parse errors
              if (_localCsvErrors.isNotEmpty) ...[
                const SizedBox(height: 12),
                _buildErrorListCard(_localCsvErrors),
              ],

              // Dry-Run / Publish Result Card
              if (_dryRunResult != null) ...[
                const SizedBox(height: 12),
                if (!_dryRunResult!.valid)
                  _buildErrorListCard(_dryRunResult!.errors)
                else
                  _buildDryRunSuccessCard(_dryRunResult!),
              ],
            ],
          ),
        ),
      ),
    ];
  }

  Widget _buildErrorListCard(List<String> errors) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.cancelledStyle.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.cancelledStyle.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 17,
                color: AppTheme.cancelledStyle.foreground,
              ),
              const SizedBox(width: 6),
              Text(
                'Validation Failed (${errors.length})',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.cancelledStyle.foreground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...errors.map(
            (err) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '• $err',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.cancelledStyle.foreground,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDryRunSuccessCard(TimetableImportResult res) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.scheduledStyle.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.scheduledStyle.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.check_circle_outline_rounded,
                size: 18,
                color: AppTheme.scheduledStyle.foreground,
              ),
              const SizedBox(width: 6),
              Text(
                res.dryRun
                    ? 'Dry-Run Passed — Ready to Publish'
                    : 'Timetable Published Successfully',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.scheduledStyle.foreground,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              InfoPill(label: '${res.newCourses} new courses'),
              InfoPill(label: '${res.closedBaseSlots} closed slots'),
              InfoPill(label: '${res.newBaseSlots} new base slots'),
              InfoPill(label: '${res.generatedSessions} generated sessions'),
            ],
          ),
          if (res.warnings.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                color: AppTheme.pendingStyle.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppTheme.pendingStyle.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 15,
                        color: AppTheme.pendingStyle.foreground,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Warnings (${res.warnings.length})',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.pendingStyle.foreground,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ...res.warnings.map(
                    (w) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text(
                        '• $w',
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF92400E),
                          height: 1.35,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ===========================================================================
  // 2. FACULTY (MID-TERM REASSIGNMENT)
  // ===========================================================================
  List<Widget> _buildFacultyReassignSection() {
    final today = DateTimeUtils.todayIst();
    final courses = _service.courses;
    final assignedList = _reassignCourseId != null
        ? _service.facultyForCourse(_reassignCourseId!)
        : const <CourseFaculty>[];
    final currentFaculty = _service.facultyById(_reassignOldFacultyId);
    final candidateFaculty = _service.activeFaculty
        .where((f) => f.id != _reassignOldFacultyId)
        .toList();

    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.swap_horiz_rounded,
                    color: AppTheme.primaryIndigo,
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Mid-Term Faculty Reassignment',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppTheme.inkPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              const Text(
                'Hands over a course, its recurring weekly slots, and future dated sessions to another active instructor without losing past history.',
                style: TextStyle(
                  fontSize: 12,
                  color: AppTheme.inkMuted,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 14),

              DropdownButtonFormField<String>(
                key: ValueKey('reassign_course_$_reassignCourseId'),
                initialValue: _reassignCourseId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Course',
                  prefixIcon: Icon(Icons.book_outlined),
                ),
                items: courses
                    .map(
                      (c) => DropdownMenuItem(
                        value: c.id,
                        child: Text(
                          '${c.code} · ${c.name}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (id) {
                  if (id != null) _selectCourseForReassign(id);
                },
              ),
              const SizedBox(height: 12),

              if (assignedList.length > 1)
                DropdownButtonFormField<String>(
                  key: ValueKey('reassign_old_$_reassignOldFacultyId'),
                  initialValue: _reassignOldFacultyId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Current Faculty to Replace',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                  items: assignedList.map((cf) {
                    final f = _service.facultyById(cf.facultyId);
                    return DropdownMenuItem(
                      value: cf.facultyId,
                      child: Text(f?.displayLabel ?? cf.facultyId),
                    );
                  }).toList(),
                  onChanged: (id) {
                    if (id == null) return;
                    final nextCands = _service.activeFaculty
                        .where((f) => f.id != id)
                        .toList();
                    setState(() {
                      _reassignOldFacultyId = id;
                      if (_reassignNewFacultyId == id) {
                        _reassignNewFacultyId = nextCands.isNotEmpty
                            ? nextCands.first.id
                            : null;
                      }
                    });
                  },
                )
              else
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceTint,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.cardBorder),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.person_outline_rounded,
                        size: 17,
                        color: AppTheme.secondarySlate,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          currentFaculty != null
                              ? 'Current Faculty: ${currentFaculty.displayLabel}'
                              : 'No faculty currently assigned to this course',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.inkPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 12),

              DropdownButtonFormField<String>(
                key: ValueKey('reassign_new_$_reassignNewFacultyId'),
                initialValue:
                    candidateFaculty.any((f) => f.id == _reassignNewFacultyId)
                    ? _reassignNewFacultyId
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'New Active Faculty',
                  prefixIcon: Icon(Icons.person_add_alt_1_outlined),
                ),
                items: candidateFaculty
                    .map(
                      (f) => DropdownMenuItem(
                        value: f.id,
                        child: Text(
                          f.displayLabel,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _reassignNewFacultyId = v),
              ),
              const SizedBox(height: 12),

              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _reassignEffFrom.isBefore(today)
                        ? today
                        : _reassignEffFrom,
                    firstDate: today,
                    lastDate: today.add(const Duration(days: 180)),
                  );
                  if (picked != null) {
                    setState(() => _reassignEffFrom = picked);
                  }
                },
                icon: const Icon(Icons.calendar_today_rounded, size: 16),
                label: Text(
                  'Effective From: ${DateTimeUtils.formatCampusDateFull(_reassignEffFrom)}',
                ),
              ),
              const SizedBox(height: 12),

              TextField(
                controller: _reassignReasonCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Reason / Handover Note (optional)',
                  hintText: 'e.g., Visiting faculty transition for Module 3',
                ),
              ),
              const SizedBox(height: 14),

              FilledButton.icon(
                onPressed:
                    (_reassigning ||
                        _reassignCourseId == null ||
                        _reassignOldFacultyId == null ||
                        _reassignNewFacultyId == null)
                    ? null
                    : _submitFacultyReassignment,
                icon: _reassigning
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.swap_horiz_rounded, size: 18),
                label: const Text('Reassign Faculty'),
              ),
            ],
          ),
        ),
      ),
    ];
  }

  // ===========================================================================
  // 3. USERS & COHORTS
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
                (u.cohortCode?.toLowerCase().contains(query) ?? false);
          }).toList();
    final cohorts = _service.cohorts;

    return [
      // Users section
      Row(
        children: [
          Text(
            'Users (${_users.length})',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppTheme.inkPrimary,
            ),
          ),
          const Spacer(),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Refresh users',
            onPressed: _loadUsers,
            icon: const Icon(Icons.refresh_rounded, size: 19),
          ),
        ],
      ),
      const SizedBox(height: 8),
      TextField(
        controller: _userSearchCtrl,
        decoration: InputDecoration(
          hintText: 'Search by name, email, role, code...',
          prefixIcon: const Icon(Icons.search_rounded, size: 20),
          isDense: true,
          suffixIcon: query.isNotEmpty
              ? IconButton(
                  onPressed: () => _userSearchCtrl.clear(),
                  icon: const Icon(Icons.close_rounded, size: 18),
                )
              : null,
        ),
      ),
      const SizedBox(height: 10),

      if (_loadingUsers && _users.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 28),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (_usersError != null)
        EmptyStateView(
          icon: Icons.error_outline_rounded,
          title: 'Could not load users',
          subtitle: _usersError!,
          action: FilledButton(
            onPressed: _loadUsers,
            child: const Text('Retry'),
          ),
        )
      else if (filteredUsers.isEmpty)
        const EmptyStateView(
          icon: Icons.person_search_rounded,
          title: 'No matching users',
          subtitle: 'Try a different search term or pull down to refresh.',
        )
      else
        ...filteredUsers.map((u) {
          final scopeMeta = u.role == 'faculty'
              ? (u.facultyCode != null ? 'Code: ${u.facultyCode}' : 'Faculty')
              : u.role == 'student'
              ? '${u.cohortCode ?? u.cohortName ?? 'No Cohort'} · ${u.labBatch}'
              : u.role == 'cr'
              ? (u.cohortCode ?? u.cohortName ?? 'No Cohort')
              : 'Full Campus';

          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              dense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 4,
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      u.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: u.isActive
                            ? AppTheme.inkPrimary
                            : AppTheme.inkMuted,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  InfoPill(label: u.roleDisplayLabel),
                  if (!u.isActive) ...[
                    const SizedBox(width: 4),
                    InfoPill(
                      label: 'Inactive',
                      foreground: AppTheme.cancelledStyle.foreground,
                      background: AppTheme.cancelledStyle.background,
                      border: AppTheme.cancelledStyle.border,
                    ),
                  ],
                ],
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '${u.email} · $scopeMeta',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.inkMuted,
                  ),
                ),
              ),
              trailing: const Icon(Icons.chevron_right_rounded, size: 20),
              onTap: () async {
                final updated = await AdminEditUserSheet.show(context, u);
                if (updated && mounted) {
                  await _service.loadReferenceData(force: true);
                  await _loadUsers();
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Updated ${u.fullName}.')),
                  );
                }
              },
            ),
          );
        }),

      const SizedBox(height: 18),
      const Divider(),
      const SizedBox(height: 14),

      // Cohorts section
      Row(
        children: [
          Text(
            'Cohorts (${cohorts.length})',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppTheme.inkPrimary,
            ),
          ),
          const Spacer(),
          FilledButton.tonalIcon(
            onPressed: () async {
              final created = await AdminCohortDialog.show(context);
              if (created && mounted) {
                await _service.loadReferenceData(force: true);
                setState(() {});
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('New cohort created.')),
                );
              }
            },
            icon: const Icon(Icons.add_rounded, size: 17),
            label: const Text('New Cohort'),
          ),
        ],
      ),
      const SizedBox(height: 8),

      ...cohorts.map(
        (c) => Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            dense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 4,
            ),
            title: Row(
              children: [
                Expanded(
                  child: Text(
                    c.name,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.inkPrimary,
                    ),
                  ),
                ),
                InfoPill(label: c.code),
                if (!c.isActive) ...[
                  const SizedBox(width: 4),
                  InfoPill(
                    label: 'Inactive',
                    foreground: AppTheme.cancelledStyle.foreground,
                    background: AppTheme.cancelledStyle.background,
                    border: AppTheme.cancelledStyle.border,
                  ),
                ],
              ],
            ),
            subtitle: Text(
              '${c.program} · Semester ${c.semester}',
              style: const TextStyle(fontSize: 11.5, color: AppTheme.inkMuted),
            ),
            trailing: TextButton(
              onPressed: () async {
                final saved = await AdminCohortDialog.show(context, cohort: c);
                if (saved && mounted) {
                  await _service.loadReferenceData(force: true);
                  await _loadUsers();
                  setState(() {});
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Cohort updated.')),
                  );
                }
              },
              child: const Text('Edit / Promote'),
            ),
          ),
        ),
      ),
    ];
  }

  // ===========================================================================
  // 4. MAINTENANCE (GENERATE SESSIONS & EXPIRE STALE POLLS)
  // ===========================================================================
  List<Widget> _buildMaintenanceSection() {
    final counts = _counts;
    return [
      const Text(
        'Campus Database Overview',
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w800,
          color: AppTheme.inkPrimary,
        ),
      ),
      const SizedBox(height: 10),
      if (_loadingCounts && counts == null)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        )
      else
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 1.75,
          children: [
            _StatTile(
              label: 'Weekly Base Slots',
              value:
                  '${counts?['base_slots'] ?? _service.baseTimetableEntries.length}',
              icon: Icons.calendar_view_week_rounded,
            ),
            _StatTile(
              label: 'Upcoming Sessions',
              value: '${counts?['upcoming_sessions'] ?? 0}',
              icon: Icons.event_note_rounded,
            ),
            _StatTile(
              label: 'Total Sessions',
              value: '${counts?['total_sessions'] ?? 0}',
              icon: Icons.storage_rounded,
            ),
            _StatTile(
              label: 'Open / Stale Polls',
              value:
                  '${counts?['open_polls'] ?? 0} / ${counts?['stale_polls'] ?? 0}',
              icon: Icons.how_to_vote_outlined,
            ),
          ],
        ),
      const SizedBox(height: 18),

      // Session Generator Card
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.auto_awesome_motion_rounded,
                    color: AppTheme.primaryIndigo,
                    size: 20,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Session Generator',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.inkPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Materializes dated lecture sessions from the active base_timetable using the idempotent generate_lecture_sessions RPC (up to 90 days).',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.inkMuted,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _pickDateRange,
                icon: const Icon(Icons.date_range_rounded, size: 18),
                label: Text(
                  '${DateTimeUtils.formatCampusDate(_startDate)} – ${DateTimeUtils.formatCampusDate(_endDate)} (${_endDate.difference(_startDate).inDays + 1}d)',
                ),
              ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: _generating ? null : _generateSessions,
                icon: _generating
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.play_arrow_rounded, size: 19),
                label: const Text('Generate Lecture Sessions'),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),

      // Stale Polls Cleanup Card
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.cleaning_services_outlined,
                    color: AppTheme.pendingStyle.foreground,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Expire Stale Polls',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.inkPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              const Text(
                'Closes open polls whose voting deadline passed more than 48 hours ago as Cancelled (Fallback) via expire_stale_polls().',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.inkMuted,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: _expiring ? null : _expireStalePolls,
                icon: _expiring
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.timer_off_outlined, size: 18),
                label: const Text('Run Expire Stale Polls'),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              InfoPill(label: '${_service.cohorts.length} Cohorts'),
              InfoPill(label: '${_service.courses.length} Courses'),
              InfoPill(label: '${_service.rooms.length} Rooms'),
              InfoPill(
                label: '${_service.activeFaculty.length} Active Faculty',
              ),
            ],
          ),
        ),
      ),
    ];
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: AppTheme.primaryIndigo),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.inkMuted,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              value,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppTheme.inkPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
