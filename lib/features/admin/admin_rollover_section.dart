import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/csv_timetable_parser.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_provider.dart';

enum _ScheduleEntryMode { visualBuilder, pasteCsv }

class _AdHocCourse {
  const _AdHocCourse({
    required this.code,
    required this.name,
    required this.isElective,
  });

  final String code;
  final String name;
  final bool isElective;
}

class _BuilderSlotDraft {
  _BuilderSlotDraft({
    required this.cohortCodes,
    required this.courseCode,
    required this.courseName,
    required this.facultyCode,
    required this.roomNumber,
    required this.day,
    required this.startTime,
    required this.endTime,
    required this.batch,
    required this.sessionType,
    required this.isElective,
  });

  final List<String> cohortCodes;
  final String courseCode;
  final String courseName;
  final String facultyCode; // 'TBA' or active faculty code
  final String roomNumber;
  final String day; // 'Mon'..'Sat'
  final String startTime; // 'HH:MM'
  final String endTime; // 'HH:MM'
  final String batch; // 'ALL' | 'B1' | 'B2'
  final String sessionType; // 'theory' | 'practical' | 'mentoring'
  final bool isElective;

  Map<String, dynamic> toImportRow() {
    return {
      'cohort_code': cohortCodes.join(';'),
      'course_code': courseCode,
      'course_name': courseName,
      'faculty_code': facultyCode,
      'room_number': roomNumber,
      'day': day,
      'start_time': startTime,
      'end_time': endTime,
      'batch': batch,
      'session_type': sessionType,
      'is_elective': isElective ? 'true' : 'false',
    };
  }
}

/// Guided 3-Step Admin Rollover Wizard:
/// 1. Scope & Metadata (Cohorts, Dates, Official/Provisional, Version Label, Replace/Prune)
/// 2. Schedule Entry (Visual Builder default w/ catalog suggestions + "+ New Course" + TBA, OR Paste CSV w/ copyable codes)
/// 3. Validate (Dry Run) & Atomic Publish
class AdminRolloverSection extends StatefulWidget {
  const AdminRolloverSection({super.key, required this.onPublished});

  final Future<void> Function() onPublished;

  @override
  State<AdminRolloverSection> createState() => _AdminRolloverSectionState();
}

class _AdminRolloverSectionState extends State<AdminRolloverSection> {
  static const List<String> _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  int _step = 0; // 0 = Scope, 1 = Schedule, 2 = Validate & Publish

  // --- Step 1: Scope & Metadata ---
  final Set<String> _selectedCohortIds = {};
  late DateTime _effectiveFrom;
  DateTime? _effectiveTo;
  String _timetableStatus = 'official'; // 'official' | 'provisional'
  final _versionLabelCtrl = TextEditingController();
  bool _replaceExisting = true;
  bool _pruneStaleCourseCohorts = false;
  int _generateDays = 21;

  // --- Step 2: Schedule Entry ---
  _ScheduleEntryMode _entryMode = _ScheduleEntryMode.visualBuilder;
  final List<_AdHocCourse> _adHocCourses = [];
  final List<_BuilderSlotDraft> _builderSlots = [];
  bool _showAllCatalogCourses = false;
  final _courseSearchCtrl = TextEditingController();

  // Visual Builder active form state
  int? _editingSlotIndex;
  String? _draftCourseCode;
  String _draftCourseName = '';
  bool _draftIsElective = false;
  final Set<String> _draftCohortCodes = {};
  String _draftDay = 'Mon';
  TimeOfDay _draftStart = const TimeOfDay(hour: 10, minute: 30);
  TimeOfDay _draftEnd = const TimeOfDay(hour: 12, minute: 30);
  String? _draftRoomNumber;
  String _draftSessionType = 'theory';
  String _draftBatch = 'ALL';
  String _draftFacultyCode = 'TBA';

  // CSV Advanced Mode
  final _csvCtrl = TextEditingController();

  // --- Step 3: Validate & Publish ---
  bool _validating = false;
  bool _publishing = false;
  List<String> _localErrors = [];
  TimetableImportResult? _dryRunResult;
  String? _validatedFingerprint;

  SupabaseService get _service => context.read<AuthProvider>().service;

  @override
  void initState() {
    super.initState();
    _effectiveFrom = DateTimeUtils.todayIst();
    final activeCohorts = _service.cohorts.where((c) => c.isActive).toList();
    if (activeCohorts.isNotEmpty) {
      _selectedCohortIds.add(activeCohorts.first.id);
      _draftCohortCodes.add(activeCohorts.first.code);
    }
    if (_service.rooms.isNotEmpty) {
      _draftRoomNumber = _service.rooms.first.roomNumber;
    }
    _versionLabelCtrl.addListener(_invalidateDryRunIfDirty);
    _csvCtrl.addListener(_invalidateDryRunIfDirty);
    _courseSearchCtrl.addListener(() => setState(() {}));
    _syncDefaultDraftCourse();
  }

  @override
  void dispose() {
    _versionLabelCtrl.dispose();
    _csvCtrl.dispose();
    _courseSearchCtrl.dispose();
    super.dispose();
  }

  List<Cohort> get _selectedCohorts {
    return _service.cohorts
        .where((c) => c.isActive && _selectedCohortIds.contains(c.id))
        .toList();
  }

  List<Course> _suggestedCatalogCourses() {
    final activeCourses = _service.courses.where((c) => c.isActive).toList();
    final query = _courseSearchCtrl.text.trim().toLowerCase();
    final selected = _selectedCohorts;

    bool matchesQuery(Course c) {
      if (query.isEmpty) return true;
      return c.code.toLowerCase().contains(query) ||
          c.name.toLowerCase().contains(query) ||
          (c.curriculumTag?.toLowerCase().contains(query) ?? false);
    }

    if (_showAllCatalogCourses || selected.isEmpty) {
      return activeCourses.where(matchesQuery).toList();
    }

    final semesters = selected.map((c) => c.semester).toSet();
    final tags = selected
        .map((c) => c.curriculumTag?.toUpperCase())
        .whereType<String>()
        .where((t) => t.isNotEmpty)
        .toSet();

    final matched = activeCourses.where((c) {
      if (!matchesQuery(c)) return false;
      final semMatch =
          c.defaultSemester != null && semesters.contains(c.defaultSemester);
      final tagMatch =
          tags.isEmpty ||
          c.curriculumTag == null ||
          tags.contains(c.curriculumTag!.toUpperCase());
      return semMatch && tagMatch;
    }).toList();

    if (matched.isNotEmpty) return matched;
    return activeCourses.where(matchesQuery).toList();
  }

  void _syncDefaultDraftCourse() {
    if (_draftCourseCode != null) return;
    final suggested = _suggestedCatalogCourses();
    if (suggested.isNotEmpty) {
      final first = suggested.first;
      _draftCourseCode = first.code;
      _draftCourseName = first.name;
      _draftIsElective = first.isElective;
    }
  }

  String _currentFingerprint() {
    final payloadKey = _entryMode == _ScheduleEntryMode.pasteCsv
        ? 'csv:${_csvCtrl.text}'
        : 'builder:${_builderSlots.map((s) => s.toImportRow().toString()).join(';')}';
    return [
      payloadKey,
      DateTimeUtils.toSqlDate(_effectiveFrom),
      _effectiveTo != null ? DateTimeUtils.toSqlDate(_effectiveTo!) : '',
      _timetableStatus,
      _versionLabelCtrl.text.trim(),
      '$_replaceExisting',
      '$_pruneStaleCourseCohorts',
      '$_generateDays',
    ].join('|');
  }

  void _invalidateDryRunIfDirty() {
    if (_dryRunResult != null &&
        _validatedFingerprint != _currentFingerprint()) {
      setState(() {
        _dryRunResult = null;
        _validatedFingerprint = null;
      });
    }
  }

  bool get _canPublish =>
      _dryRunResult != null &&
      _dryRunResult!.valid &&
      _validatedFingerprint == _currentFingerprint() &&
      !_validating &&
      !_publishing;

  List<Map<String, dynamic>>? _collectPayloadRows() {
    if (_entryMode == _ScheduleEntryMode.pasteCsv) {
      final parsed = CsvTimetableParser.parse(_csvCtrl.text);
      if (parsed.hasErrors) {
        setState(() {
          _localErrors = parsed.errors;
          _dryRunResult = null;
          _validatedFingerprint = null;
        });
        return null;
      }
      return parsed.rows;
    }

    if (_builderSlots.isEmpty) {
      setState(() {
        _localErrors = [
          'Add at least 1 weekly slot in the Visual Builder before validating.',
        ];
        _dryRunResult = null;
        _validatedFingerprint = null;
      });
      return null;
    }
    return _builderSlots.map((s) => s.toImportRow()).toList();
  }

  Future<void> _openNewCourseDialog() async {
    final created = await showDialog<_AdHocCourse>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _NewCourseDialog(),
    );

    if (created == null || !mounted) return;
    setState(() {
      _adHocCourses.removeWhere((c) => c.code == created.code);
      _adHocCourses.insert(0, created);
      _draftCourseCode = created.code;
      _draftCourseName = created.name;
      _draftIsElective = created.isElective;
    });
  }

  void _addOrUpdateBuilderSlot() {
    if (_draftCourseCode == null ||
        _draftCourseCode!.trim().isEmpty ||
        _draftCourseName.trim().isEmpty) {
      _showSnack('Select a course or create a new course first.');
      return;
    }
    final activeCohorts = _draftCohortCodes.isNotEmpty
        ? _draftCohortCodes.toList()
        : _selectedCohorts.map((c) => c.code).toList();
    if (activeCohorts.isEmpty) {
      _showSnack('Select at least one target cohort for this slot.');
      return;
    }
    final effectiveRoomNumber =
        (_draftRoomNumber != null &&
            _draftRoomNumber!.isNotEmpty &&
            _service.rooms.any((r) => r.roomNumber == _draftRoomNumber))
        ? _draftRoomNumber!
        : (_service.rooms.isNotEmpty ? _service.rooms.first.roomNumber : '');
    if (effectiveRoomNumber.isEmpty) {
      _showSnack('Select a classroom / lab.');
      return;
    }
    if (DateTimeUtils.timeOfDayToMinutes(_draftEnd) <=
        DateTimeUtils.timeOfDayToMinutes(_draftStart)) {
      _showSnack('End time must be strictly after start time.');
      return;
    }

    final validFacultyCodes = {
      'TBA',
      ..._service.activeFaculty
          .map((f) => f.facultyCode?.toUpperCase())
          .whereType<String>()
          .where((c) => c.isNotEmpty),
    };
    final effectiveFacultyCode = validFacultyCodes.contains(_draftFacultyCode)
        ? _draftFacultyCode
        : 'TBA';

    final slot = _BuilderSlotDraft(
      cohortCodes: activeCohorts..sort(),
      courseCode: _draftCourseCode!.trim().toUpperCase(),
      courseName: _draftCourseName.trim(),
      facultyCode: effectiveFacultyCode,
      roomNumber: effectiveRoomNumber,
      day: _draftDay,
      startTime: DateTimeUtils.formatTimeOfDay(_draftStart),
      endTime: DateTimeUtils.formatTimeOfDay(_draftEnd),
      batch: _draftBatch,
      sessionType: _draftSessionType,
      isElective: _draftIsElective,
    );

    setState(() {
      if (_editingSlotIndex != null &&
          _editingSlotIndex! < _builderSlots.length) {
        _builderSlots[_editingSlotIndex!] = slot;
        _editingSlotIndex = null;
      } else {
        _builderSlots.add(slot);
      }
      _localErrors = [];
    });
    _invalidateDryRunIfDirty();
  }

  void _editBuilderSlot(int index) {
    final slot = _builderSlots[index];
    setState(() {
      _editingSlotIndex = index;
      _draftCourseCode = slot.courseCode;
      _draftCourseName = slot.courseName;
      _draftIsElective = slot.isElective;
      _draftCohortCodes
        ..clear()
        ..addAll(slot.cohortCodes);
      _draftDay = slot.day;
      _draftStart = DateTimeUtils.parseSqlTime(slot.startTime);
      _draftEnd = DateTimeUtils.parseSqlTime(slot.endTime);
      _draftRoomNumber = slot.roomNumber;
      _draftSessionType = slot.sessionType;
      _draftBatch = slot.batch;
      _draftFacultyCode = slot.facultyCode;
    });
  }

  void _removeBuilderSlot(int index) {
    setState(() {
      _builderSlots.removeAt(index);
      if (_editingSlotIndex == index) {
        _editingSlotIndex = null;
      } else if (_editingSlotIndex != null && _editingSlotIndex! > index) {
        _editingSlotIndex = _editingSlotIndex! - 1;
      }
    });
    _invalidateDryRunIfDirty();
  }

  void _insertSampleTemplate() {
    final activeCohorts = _service.cohorts.where((c) => c.isActive).toList();
    final selected = _selectedCohorts;
    final activeFaculty = _service.activeFaculty;
    final rooms = _service.rooms;

    final c1 = selected.isNotEmpty
        ? selected.first.code
        : (activeCohorts.isNotEmpty ? activeCohorts.first.code : 'IDS-SEM7');
    final c2 = selected.length > 1
        ? selected[1].code
        : (activeCohorts.length > 1 ? activeCohorts[1].code : 'IDS-SEM9');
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
      _localErrors = [];
      _dryRunResult = null;
      _validatedFingerprint = null;
    });
  }

  Future<void> _copyCodesToClipboard(String label, String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _showSnack('Copied $label to clipboard.');
  }

  Future<void> _runDryRun() async {
    final rows = _collectPayloadRows();
    if (rows == null) return;

    setState(() {
      _validating = true;
      _localErrors = [];
      _dryRunResult = null;
      _validatedFingerprint = null;
    });

    try {
      final res = await _service.importSemesterTimetable(
        effectiveFrom: _effectiveFrom,
        effectiveTo: _effectiveTo,
        rows: rows,
        replaceExisting: _replaceExisting,
        generateDays: _generateDays,
        dryRun: true,
        timetableStatus: _timetableStatus,
        timetableVersionLabel: _versionLabelCtrl.text.trim(),
        pruneStaleCourseCohorts: _replaceExisting
            ? _pruneStaleCourseCohorts
            : false,
      );
      if (!mounted) return;
      setState(() {
        _dryRunResult = res;
        _validatedFingerprint = res.valid ? _currentFingerprint() : null;
        _validating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _localErrors = [DateTimeUtils.prettifyError(e)];
        _validating = false;
      });
    }
  }

  Future<void> _publishTimetable() async {
    if (!_canPublish) return;
    final rows = _collectPayloadRows();
    if (rows == null) return;

    final dry = _dryRunResult!;
    final confirmed = await ConfirmActionDialog.show(
      context,
      title: 'Publish Semester Timetable?',
      subtitle: 'Atomically commits the validated timetable, updates recurring slots & cohort status, generates dated sessions, and notifies affected students & faculty.',
      rows: [
        ConfirmationDetailRow(
          label: 'Effective Window',
          value:
              '${DateTimeUtils.formatCampusDateFull(_effectiveFrom)}${_effectiveTo != null ? ' → ${DateTimeUtils.formatCampusDateFull(_effectiveTo!)}' : ' onward'}',
        ),
        ConfirmationDetailRow(
          label: 'Timetable Status',
          value: _timetableStatus == 'provisional'
              ? 'Provisional${_versionLabelCtrl.text.trim().isNotEmpty ? ' (${_versionLabelCtrl.text.trim()})' : ''}'
              : 'Official${_versionLabelCtrl.text.trim().isNotEmpty ? ' (${_versionLabelCtrl.text.trim()})' : ''}',
        ),
        ConfirmationDetailRow(
          label: 'Slots & Courses',
          value:
              '${dry.newBaseSlots} new slots (${dry.tbaSlots} TBA) · ${dry.newCourses} new courses · ${dry.closedBaseSlots} closed',
        ),
        if (dry.prunedCourseCohorts > 0)
          ConfirmationDetailRow(
            label: 'Pruned Stale Links',
            value: '${dry.prunedCourseCohorts} stale course-cohort link(s)',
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

    setState(() => _publishing = true);
    try {
      final res = await _service.importSemesterTimetable(
        effectiveFrom: _effectiveFrom,
        effectiveTo: _effectiveTo,
        rows: rows,
        replaceExisting: _replaceExisting,
        generateDays: _generateDays,
        dryRun: false,
        timetableStatus: _timetableStatus,
        timetableVersionLabel: _versionLabelCtrl.text.trim(),
        pruneStaleCourseCohorts: _replaceExisting
            ? _pruneStaleCourseCohorts
            : false,
      );
      await _service.loadReferenceData(force: true);
      await widget.onPublished();
      if (!mounted) return;
      setState(() {
        _publishing = false;
        _dryRunResult = res;
        _validatedFingerprint = null;
      });
      _showSnack(
        'Published ${res.newBaseSlots} weekly slots (${res.tbaSlots} TBA) and generated ${res.generatedSessions} sessions!',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _publishing = false);
      _showSnack(DateTimeUtils.prettifyError(e));
    }
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Guided 3-step header strip
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Row(
                  children: [
                    Icon(
                      Icons.upload_file_rounded,
                      color: AppTheme.champagneGoldDark,
                      size: 20,
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Guided Semester Timetable Rollover',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.inkPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(
                      value: 0,
                      label: Text(
                        '1. Scope',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                    ButtonSegment(
                      value: 1,
                      label: Text(
                        '2. Schedule',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                    ButtonSegment(
                      value: 2,
                      label: Text(
                        '3. Publish',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                  selected: {_step},
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    padding: WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    ),
                  ),
                  onSelectionChanged: (sel) =>
                      setState(() => _step = sel.first),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        if (_step == 0)
          _buildStep1Scope()
        else if (_step == 1)
          _buildStep2Schedule()
        else
          _buildStep3ValidateAndPublish(),
      ],
    );
  }

  Widget _buildStep1Scope() {
    final today = DateTimeUtils.todayIst();
    final activeCohorts = _service.cohorts.where((c) => c.isActive).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Step 1 · Target Cohorts & Rollover Scope',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: AppTheme.inkPrimary,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Choose target cohort(s), effective dates, Official/Provisional status, and replacement options.',
              style: TextStyle(fontSize: 12, color: AppTheme.inkMuted),
            ),
            const SizedBox(height: 12),

            const Text(
              'Active Cohorts',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            if (activeCohorts.isEmpty)
              const Text(
                'No active cohorts found. Create a cohort in Admin → Users first.',
                style: TextStyle(fontSize: 12, color: AppTheme.inkMuted),
              )
            else
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: activeCohorts.map((c) {
                  final selected = _selectedCohortIds.contains(c.id);
                  return FilterChip(
                    label: Text(
                      '${c.code} · Sem ${c.semester}',
                      style: const TextStyle(fontSize: 11.5),
                    ),
                    selected: selected,
                    onSelected: (v) {
                      setState(() {
                        if (v) {
                          _selectedCohortIds.add(c.id);
                          _draftCohortCodes.add(c.code);
                        } else {
                          _selectedCohortIds.remove(c.id);
                          _draftCohortCodes.remove(c.code);
                        }
                        _draftCourseCode = null;
                        _syncDefaultDraftCourse();
                      });
                    },
                  );
                }).toList(),
              ),
            const SizedBox(height: 12),

            // Effective From & Optional Effective To (stacked cleanly for 360px safety)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate: _effectiveFrom.isBefore(today)
                          ? today
                          : _effectiveFrom,
                      firstDate: today,
                      lastDate: today.add(const Duration(days: 365)),
                    );
                    if (picked != null) {
                      setState(() {
                        _effectiveFrom = picked;
                        if (_effectiveTo != null &&
                            _effectiveTo!.isBefore(picked)) {
                          _effectiveTo = null;
                        }
                      });
                      _invalidateDryRunIfDirty();
                    }
                  },
                  icon: const Icon(Icons.calendar_today_rounded, size: 15),
                  label: Text(
                    'From ${DateTimeUtils.formatCampusDate(_effectiveFrom)}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: context,
                      initialDate:
                          _effectiveTo ??
                          _effectiveFrom.add(const Duration(days: 120)),
                      firstDate: _effectiveFrom,
                      lastDate: _effectiveFrom.add(const Duration(days: 365)),
                    );
                    if (picked != null) {
                      setState(() => _effectiveTo = picked);
                      _invalidateDryRunIfDirty();
                    }
                  },
                  icon: const Icon(Icons.event_rounded, size: 15),
                  label: Text(
                    _effectiveTo != null
                        ? 'To ${DateTimeUtils.formatCampusDate(_effectiveTo!)}'
                        : 'End Date (Optional)',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
                if (_effectiveTo != null)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Clear End Date',
                    onPressed: () {
                      setState(() => _effectiveTo = null);
                      _invalidateDryRunIfDirty();
                    },
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
              ],
            ),
            const SizedBox(height: 12),

            const Text(
              'Timetable Status',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'official',
                  label: Text(
                    'Official',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  icon: Icon(Icons.verified_outlined, size: 16),
                ),
                ButtonSegment(
                  value: 'provisional',
                  label: Text(
                    'Provisional',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  icon: Icon(Icons.pending_actions_rounded, size: 16),
                ),
              ],
              selected: {_timetableStatus},
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                padding: WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                ),
              ),
              onSelectionChanged: (sel) {
                setState(() => _timetableStatus = sel.first);
                _invalidateDryRunIfDirty();
              },
            ),
            const SizedBox(height: 10),

            TextField(
              controller: _versionLabelCtrl,
              decoration: const InputDecoration(
                labelText: 'Version Label (Optional)',
                hintText: 'e.g. Provisional v1 · Sem VIII',
                isDense: true,
              ),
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
                setState(() {
                  _replaceExisting = v;
                  if (!v) _pruneStaleCourseCohorts = false;
                });
                _invalidateDryRunIfDirty();
              },
            ),
            const SizedBox(height: 8),

            // Audit D2/D3: Prune stale course_cohorts links on rollover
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
                'Prune stale cohort course links',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Unlinks old semester courses absent from this import (prevents shared-course deadlocks after cohort promotion).',
                style: TextStyle(fontSize: 11.5),
              ),
              value: _replaceExisting ? _pruneStaleCourseCohorts : false,
              onChanged: _replaceExisting
                  ? (v) {
                      setState(() => _pruneStaleCourseCohorts = v);
                      _invalidateDryRunIfDirty();
                    }
                  : null,
            ),
            const SizedBox(height: 10),

            DropdownButtonFormField<int>(
              key: ValueKey('wizard_gen_days_$_generateDays'),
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
                DropdownMenuItem(value: 60, child: Text('60 days (2 months)')),
              ],
              onChanged: (v) {
                if (v == null) return;
                setState(() => _generateDays = v);
                _invalidateDryRunIfDirty();
              },
            ),
            const SizedBox(height: 14),

            FilledButton.icon(
              onPressed: () => setState(() => _step = 1),
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: const Text('Next: Enter Weekly Schedule'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStep2Schedule() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Step 2 · Weekly Schedule Entry',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.inkPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                SegmentedButton<_ScheduleEntryMode>(
                  segments: const [
                    ButtonSegment(
                      value: _ScheduleEntryMode.visualBuilder,
                      label: Text(
                        'Visual Builder',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5),
                      ),
                      icon: Icon(Icons.grid_view_rounded, size: 15),
                    ),
                    ButtonSegment(
                      value: _ScheduleEntryMode.pasteCsv,
                      label: Text(
                        'Paste CSV',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5),
                      ),
                      icon: Icon(Icons.code_rounded, size: 15),
                    ),
                  ],
                  selected: {_entryMode},
                  showSelectedIcon: false,
                  style: const ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    padding: WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    ),
                  ),
                  onSelectionChanged: (sel) {
                    setState(() => _entryMode = sel.first);
                    _invalidateDryRunIfDirty();
                  },
                ),
                const SizedBox(height: 12),

                if (_entryMode == _ScheduleEntryMode.visualBuilder)
                  _buildVisualBuilderBody()
                else
                  _buildPasteCsvBody(),

                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => setState(() => _step = 0),
                      icon: const Icon(Icons.arrow_back_rounded, size: 17),
                      label: const Text('Back: Scope'),
                    ),
                    FilledButton.icon(
                      onPressed: () {
                        setState(() => _step = 2);
                      },
                      icon: const Icon(Icons.fact_check_outlined, size: 17),
                      label: const Text('Next: Validate & Publish'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildVisualBuilderBody() {
    final catalogSuggestions = _suggestedCatalogCourses();
    final activeCohorts = _service.cohorts.where((c) => c.isActive).toList();
    final rooms = _service.rooms;
    final activeFaculty = _service.activeFaculty;

    // Combined course options (custom NEP courses first + suggested catalog)
    final allCourseOptions = <_AdHocCourse>[
      ..._adHocCourses,
      ...catalogSuggestions
          .where((c) => !_adHocCourses.any((a) => a.code == c.code))
          .map(
            (c) => _AdHocCourse(
              code: c.code,
              name: c.name,
              isElective: c.isElective,
            ),
          ),
    ];

    final effectiveCourseCode =
        allCourseOptions.any((c) => c.code == _draftCourseCode)
        ? _draftCourseCode
        : (allCourseOptions.isNotEmpty ? allCourseOptions.first.code : null);
    if (effectiveCourseCode != null &&
        effectiveCourseCode != _draftCourseCode) {
      final matched = allCourseOptions.firstWhere(
        (c) => c.code == effectiveCourseCode,
      );
      _draftCourseCode = matched.code;
      _draftCourseName = matched.name;
      _draftIsElective = matched.isElective;
    }

    final effectiveRoom = rooms.any((r) => r.roomNumber == _draftRoomNumber)
        ? _draftRoomNumber
        : (rooms.isNotEmpty ? rooms.first.roomNumber : null);

    final activeFacultyWithCodes = activeFaculty
        .where((f) => f.facultyCode != null && f.facultyCode!.isNotEmpty)
        .toList();
    final validFacultyCodes = {
      'TBA',
      ...activeFacultyWithCodes.map((f) => f.facultyCode!.toUpperCase()),
    };
    final effectiveFacultyCode = validFacultyCodes.contains(_draftFacultyCode)
        ? _draftFacultyCode
        : 'TBA';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Catalog search & "+ New Course" trigger
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _courseSearchCtrl,
                decoration: const InputDecoration(
                  hintText: 'Filter catalog courses...',
                  prefixIcon: Icon(Icons.search_rounded, size: 18),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonalIcon(
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
              ),
              onPressed: _openNewCourseDialog,
              icon: const Icon(Icons.add_rounded, size: 16),
              label: const Text('New Course', style: TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
        const SizedBox(height: 6),
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: _showAllCatalogCourses,
          onChanged: (v) => setState(() => _showAllCatalogCourses = v ?? false),
          title: Text(
            'Show all ${_service.courses.length} catalog courses (uncheck to auto-suggest by cohort semester)',
            style: const TextStyle(fontSize: 11.5, color: AppTheme.inkMuted),
          ),
        ),
        const SizedBox(height: 6),

        DropdownButtonFormField<String>(
          key: ValueKey('builder_course_$effectiveCourseCode'),
          initialValue: effectiveCourseCode,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Course',
            prefixIcon: Icon(Icons.book_outlined),
            isDense: true,
          ),
          items: allCourseOptions.map((c) {
            return DropdownMenuItem(
              value: c.code,
              child: Text(
                '${c.code} · ${c.name}${c.isElective ? ' [Elective]' : ''}',
                overflow: TextOverflow.ellipsis,
              ),
            );
          }).toList(),
          onChanged: (code) {
            if (code == null) return;
            final chosen = allCourseOptions.firstWhere((c) => c.code == code);
            setState(() {
              _draftCourseCode = chosen.code;
              _draftCourseName = chosen.name;
              _draftIsElective = chosen.isElective;
            });
          },
        ),
        const SizedBox(height: 10),

        // Target Cohort(s) for this slot (supports shared courses)
        const Text(
          'Target Cohort(s) for this slot',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 5),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: activeCohorts.map((c) {
            final chosen = _draftCohortCodes.contains(c.code);
            return FilterChip(
              label: Text(c.code, style: const TextStyle(fontSize: 11.5)),
              selected: chosen,
              onSelected: (v) {
                setState(() {
                  if (v) {
                    _draftCohortCodes.add(c.code);
                  } else {
                    _draftCohortCodes.remove(c.code);
                  }
                });
              },
            );
          }).toList(),
        ),
        const SizedBox(height: 10),

        // Day + Start/End Time
        DropdownButtonFormField<String>(
          key: ValueKey('builder_day_$_draftDay'),
          initialValue: _draftDay,
          decoration: const InputDecoration(
            labelText: 'Day of Week',
            prefixIcon: Icon(Icons.calendar_view_day_outlined),
            isDense: true,
          ),
          items: _days
              .map((d) => DropdownMenuItem(value: d, child: Text(d)))
              .toList(),
          onChanged: (v) {
            if (v != null) setState(() => _draftDay = v);
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 11,
                  ),
                ),
                onPressed: () async {
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: _draftStart,
                  );
                  if (picked != null) setState(() => _draftStart = picked);
                },
                icon: const Icon(Icons.schedule_rounded, size: 15),
                label: Text(
                  'Start ${DateTimeUtils.formatTimeOfDay(_draftStart)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 11,
                  ),
                ),
                onPressed: () async {
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: _draftEnd,
                  );
                  if (picked != null) setState(() => _draftEnd = picked);
                },
                icon: const Icon(Icons.schedule_rounded, size: 15),
                label: Text(
                  'End ${DateTimeUtils.formatTimeOfDay(_draftEnd)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Room & Faculty (with TBA)
        DropdownButtonFormField<String>(
          key: ValueKey('builder_room_$effectiveRoom'),
          initialValue: effectiveRoom,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Room / Lab',
            prefixIcon: Icon(Icons.meeting_room_outlined),
            isDense: true,
          ),
          items: rooms
              .map(
                (r) => DropdownMenuItem(
                  value: r.roomNumber,
                  child: Text(r.displayLabel, overflow: TextOverflow.ellipsis),
                ),
              )
              .toList(),
          onChanged: (v) => setState(() => _draftRoomNumber = v),
        ),
        const SizedBox(height: 8),

        DropdownButtonFormField<String>(
          key: ValueKey('builder_fac_$effectiveFacultyCode'),
          initialValue: effectiveFacultyCode,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Faculty (or TBA)',
            prefixIcon: Icon(Icons.person_outline_rounded),
            isDense: true,
          ),
          items: [
            const DropdownMenuItem(
              value: 'TBA',
              child: Text('TBA — Unassigned Faculty'),
            ),
            ...activeFacultyWithCodes.map(
              (f) => DropdownMenuItem(
                value: f.facultyCode!.toUpperCase(),
                child: Text(f.displayLabel, overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
          onChanged: (v) {
            if (v != null) setState(() => _draftFacultyCode = v);
          },
        ),
        const SizedBox(height: 8),

        // Session Type (theory / practical / mentoring) & Batch (ALL / B1 / B2)
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('builder_type_$_draftSessionType'),
                initialValue: _draftSessionType,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Session Type',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'theory',
                    child: Text('Theory', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'practical',
                    child: Text('Practical', overflow: TextOverflow.ellipsis),
                  ),
                  DropdownMenuItem(
                    value: 'mentoring',
                    child: Text('Mentoring', overflow: TextOverflow.ellipsis),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _draftSessionType = v);
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: DropdownButtonFormField<String>(
                key: ValueKey('builder_batch_$_draftBatch'),
                initialValue: _draftBatch,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Batch',
                  isDense: true,
                ),
                items: const [
                  DropdownMenuItem(value: 'ALL', child: Text('ALL')),
                  DropdownMenuItem(value: 'B1', child: Text('B1')),
                  DropdownMenuItem(value: 'B2', child: Text('B2')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _draftBatch = v);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),

        SwitchListTile.adaptive(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text(
            'Mark course as Elective (is_elective)',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
          value: _draftIsElective,
          onChanged: (v) => setState(() => _draftIsElective = v),
        ),
        const SizedBox(height: 6),

        Row(
          children: [
            if (_editingSlotIndex != null) ...[
              OutlinedButton(
                onPressed: () => setState(() => _editingSlotIndex = null),
                child: const Text('Cancel Edit'),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: FilledButton.tonalIcon(
                onPressed: _addOrUpdateBuilderSlot,
                icon: Icon(
                  _editingSlotIndex != null
                      ? Icons.check_rounded
                      : Icons.add_rounded,
                  size: 18,
                ),
                label: Text(
                  _editingSlotIndex != null
                      ? 'Update Slot #${_editingSlotIndex! + 1}'
                      : 'Add Slot to Schedule',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Built slots list
        Row(
          children: [
            Text(
              'Queued Weekly Slots (${_builderSlots.length})',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: AppTheme.inkPrimary,
              ),
            ),
            const Spacer(),
            if (_builderSlots.isNotEmpty)
              TextButton(
                onPressed: () {
                  setState(() {
                    _builderSlots.clear();
                    _editingSlotIndex = null;
                  });
                  _invalidateDryRunIfDirty();
                },
                child: const Text('Clear All'),
              ),
          ],
        ),
        if (_builderSlots.isEmpty)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.surfaceTint,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.cardBorder),
            ),
            child: const Text(
              'No slots added yet. Configure a course & time slot above and tap "Add Slot to Schedule".',
              style: TextStyle(fontSize: 12, color: AppTheme.inkMuted),
            ),
          )
        else
          ...List.generate(_builderSlots.length, (i) {
            final s = _builderSlots[i];
            final isTba = s.facultyCode == 'TBA';
            return Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _editingSlotIndex == i
                    ? AppTheme.champagneGoldSoft
                    : AppTheme.warmIvory,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _editingSlotIndex == i
                      ? AppTheme.champagneGold
                      : AppTheme.cardBorder,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${s.courseCode} · ${s.courseName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.inkPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Edit slot',
                        onPressed: () => _editBuilderSlot(i),
                        icon: const Icon(Icons.edit_outlined, size: 17),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Remove slot',
                        onPressed: () => _removeBuilderSlot(i),
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 17,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${s.day} ${s.startTime}–${s.endTime} · Room ${s.roomNumber} · ${s.cohortCodes.join(';')}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppTheme.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Wrap(
                    spacing: 5,
                    runSpacing: 4,
                    children: [
                      InfoPill(
                        label: isTba ? 'Faculty TBA' : 'Fac: ${s.facultyCode}',
                        foreground: isTba
                            ? AppTheme.pendingStyle.foreground
                            : AppTheme.inkPrimary,
                        background: isTba
                            ? AppTheme.pendingStyle.background
                            : Colors.white,
                        border: isTba
                            ? AppTheme.pendingStyle.border
                            : AppTheme.cardBorder,
                      ),
                      InfoPill(label: s.sessionType),
                      if (s.batch != 'ALL') InfoPill(label: 'Batch ${s.batch}'),
                      if (s.isElective) const InfoPill(label: 'Elective'),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildPasteCsvBody() {
    final cohortCodes = _service.cohorts
        .where((c) => c.isActive)
        .map((c) => c.code)
        .join(', ');
    final roomCodes = _service.rooms.map((r) => r.roomNumber).join(', ');
    final facCodes = [
      'TBA',
      ..._service.activeFaculty
          .map((f) => f.facultyCode)
          .whereType<String>()
          .where((c) => c.isNotEmpty),
    ].join(', ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Copyable valid-codes reference strip
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppTheme.surfaceTint,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppTheme.cardBorder),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Valid Reference Codes (tap to copy)',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.inkPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.copy_rounded, size: 14),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(
                        'Cohorts: $cohortCodes',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                    onPressed: () =>
                        _copyCodesToClipboard('cohort codes', cohortCodes),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.copy_rounded, size: 14),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(
                        'Rooms: $roomCodes',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                    onPressed: () =>
                        _copyCodesToClipboard('room numbers', roomCodes),
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.copy_rounded, size: 14),
                    label: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 220),
                      child: Text(
                        'Faculty: $facCodes',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                    onPressed: () =>
                        _copyCodesToClipboard('faculty codes', facCodes),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        Wrap(
          spacing: 8,
          runSpacing: 6,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text(
              'Timetable CSV (supports TBA, mentoring, is_elective)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppTheme.inkPrimary,
              ),
            ),
            TextButton.icon(
              onPressed: _insertSampleTemplate,
              icon: const Icon(Icons.content_paste_go_rounded, size: 16),
              label: const Text('Insert Sample'),
            ),
          ],
        ),
        TextField(
          controller: _csvCtrl,
          maxLines: 8,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
          decoration: const InputDecoration(
            hintText: 'cohort_code,course_code,course_name,faculty_code,room_number,day,start_time,end_time,batch,session_type,is_elective',
            alignLabelWithHint: true,
          ),
        ),
      ],
    );
  }

  Widget _buildStep3ValidateAndPublish() {
    final slotSourceLabel = _entryMode == _ScheduleEntryMode.pasteCsv
        ? 'Paste CSV mode'
        : 'Visual Builder (${_builderSlots.length} slot${_builderSlots.length == 1 ? '' : 's'})';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Step 3 · Validate (Dry Run) & Publish',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: AppTheme.inkPrimary,
              ),
            ),
            const SizedBox(height: 8),

            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.surfaceTint,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.cardBorder),
              ),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  InfoPill(label: slotSourceLabel),
                  InfoPill(
                    label:
                        'From ${DateTimeUtils.formatCampusDate(_effectiveFrom)}',
                  ),
                  if (_effectiveTo != null)
                    InfoPill(
                      label:
                          'To ${DateTimeUtils.formatCampusDate(_effectiveTo!)}',
                    ),
                  InfoPill(
                    label: _timetableStatus == 'provisional'
                        ? 'Provisional'
                        : 'Official',
                    foreground: _timetableStatus == 'provisional'
                        ? AppTheme.pendingStyle.foreground
                        : AppTheme.scheduledStyle.foreground,
                    background: _timetableStatus == 'provisional'
                        ? AppTheme.pendingStyle.background
                        : AppTheme.scheduledStyle.background,
                    border: _timetableStatus == 'provisional'
                        ? AppTheme.pendingStyle.border
                        : AppTheme.scheduledStyle.border,
                  ),
                  if (_replaceExisting) const InfoPill(label: 'Replace Active'),
                  if (_replaceExisting && _pruneStaleCourseCohorts)
                    const InfoPill(label: 'Prune Stale Links'),
                  InfoPill(label: 'Generate ${_generateDays}d'),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Stacked/wrapped action buttons (360px overflow-safe!)
            OutlinedButton.icon(
              onPressed: _validating || _publishing ? null : _runDryRun,
              icon: _validating
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.fact_check_outlined, size: 17),
              label: const Text('Validate (Dry Run)'),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: _canPublish ? _publishTimetable : null,
              icon: _publishing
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

            if (_localErrors.isNotEmpty) ...[
              const SizedBox(height: 12),
              _buildErrorListCard(_localErrors),
            ],

            if (_dryRunResult != null) ...[
              const SizedBox(height: 12),
              if (!_dryRunResult!.valid)
                _buildErrorListCard(_dryRunResult!.errors)
              else
                _buildDryRunSuccessCard(_dryRunResult!),
            ],

            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _step = 1),
                icon: const Icon(Icons.arrow_back_rounded, size: 17),
                label: const Text('Back to Schedule'),
              ),
            ),
          ],
        ),
      ),
    );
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
              Expanded(
                child: Text(
                  res.dryRun
                      ? 'Dry-Run Passed — Ready to Publish'
                      : 'Timetable Published Successfully',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.scheduledStyle.foreground,
                  ),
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
              if (res.tbaSlots > 0)
                InfoPill(
                  label: '${res.tbaSlots} TBA slots',
                  foreground: AppTheme.pendingStyle.foreground,
                  background: AppTheme.pendingStyle.background,
                  border: AppTheme.pendingStyle.border,
                ),
              if (res.prunedCourseCohorts > 0)
                InfoPill(label: '${res.prunedCourseCohorts} pruned links'),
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
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppTheme.pendingStyle.foreground,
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
}

class _NewCourseDialog extends StatefulWidget {
  const _NewCourseDialog();

  @override
  State<_NewCourseDialog> createState() => _NewCourseDialogState();
}

class _NewCourseDialogState extends State<_NewCourseDialog> {
  final _formKey = GlobalKey<FormState>();
  final _codeCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  bool _isElective = false;

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: const Text(
        'Add New Course (NEP / Ad-hoc)',
        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Define a new course not yet in the OB-32 catalog. Publishing the timetable will create it atomically.',
                style: TextStyle(fontSize: 12, color: AppTheme.inkMuted),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _codeCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Course Code',
                  hintText: 'e.g. NEP-DS101',
                  isDense: true,
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Course code is required'
                    : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Course Name',
                  hintText: 'e.g. Foundations of Data Ethics',
                  isDense: true,
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Course name is required'
                    : null,
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Elective Course',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Allows parallel scheduling with other electives and student self-selection.',
                  style: TextStyle(fontSize: 11.5),
                ),
                value: _isElective,
                onChanged: (v) => setState(() => _isElective = v),
              ),
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.of(context).pop(
              _AdHocCourse(
                code: _codeCtrl.text.trim().toUpperCase(),
                name: _nameCtrl.text.trim(),
                isElective: _isElective,
              ),
            );
          },
          child: const Text('Add Course'),
        ),
      ],
    );
  }
}
