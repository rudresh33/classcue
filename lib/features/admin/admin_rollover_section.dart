import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_tokens.dart';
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

class _CoursePickerItem {
  const _CoursePickerItem({
    required this.code,
    required this.name,
    required this.isElective,
    required this.group,
    this.subtitle,
  });

  final String code;
  final String name;
  final bool isElective;
  final String group;
  final String? subtitle;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _CoursePickerItem && other.code == code;

  @override
  int get hashCode => code.hashCode;
}

class _FacultyCodeOption {
  const _FacultyCodeOption({
    required this.code,
    required this.label,
    this.subtitle,
  });

  final String code;
  final String label;
  final String? subtitle;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _FacultyCodeOption && other.code == code;

  @override
  int get hashCode => code.hashCode;
}

class _HorizonOption {
  const _HorizonOption(this.days, this.label);
  final int days;
  final String label;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is _HorizonOption && other.days == days;

  @override
  int get hashCode => days.hashCode;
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

/// Guided 3-Step Admin Rollover Wizard (Section 10):
/// 1. Scope (Cohorts, Effective from, Official/Provisional, collapsible Advanced options w/ live summary)
/// 2. Schedule (Visual Builder w/ grouped Course KSelectField + "+ New course", Mon–Sat pills,
///    Start/End + duration, Room, Faculty/TBA, collapsible Slot details, day-grouped queue / dashed empty hint;
///    OR Paste CSV w/ copyable codes)
/// 3. Publish (Summary KCard, dry-run validation, confirm KSheet restating scope & destructive flags)
class AdminRolloverSection extends StatefulWidget {
  const AdminRolloverSection({super.key, required this.onPublished});

  final Future<void> Function() onPublished;

  @override
  State<AdminRolloverSection> createState() => _AdminRolloverSectionState();
}

class _AdminRolloverSectionState extends State<AdminRolloverSection> {
  static const List<String> _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  static const List<String> _sessionTypes = [
    'theory',
    'practical',
    'mentoring',
  ];
  static const List<_HorizonOption> _horizonOptions = [
    _HorizonOption(0, '0 days (base only)'),
    _HorizonOption(7, '7 days (1 week)'),
    _HorizonOption(14, '14 days (2 weeks)'),
    _HorizonOption(21, '21 days (3 weeks)'),
    _HorizonOption(30, '30 days (1 month)'),
    _HorizonOption(60, '60 days (2 months)'),
  ];

  int _step = 0; // 0 = Scope, 1 = Schedule, 2 = Publish
  double _stepSlideDirection = 1.0;

  // --- Step 1: Scope & Metadata (all defaults preserved) ---
  final Set<String> _selectedCohortIds = {};
  late DateTime _effectiveFrom;
  DateTime? _effectiveTo;
  String _timetableStatus = 'official'; // 'official' | 'provisional'
  final _versionLabelCtrl = TextEditingController();
  bool _replaceExisting = true;
  bool _pruneStaleCourseCohorts = false;
  int _generateDays = 21;
  bool _advancedExpanded = false;

  // --- Step 2: Schedule Entry ---
  _ScheduleEntryMode _entryMode = _ScheduleEntryMode.visualBuilder;
  final List<_AdHocCourse> _adHocCourses = [];
  final List<_BuilderSlotDraft> _builderSlots = [];
  bool _slotDetailsExpanded = false;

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
    _syncDefaultDraftCourse();
  }

  @override
  void dispose() {
    _versionLabelCtrl.dispose();
    _csvCtrl.dispose();
    super.dispose();
  }

  void _goToStep(int target) {
    if (target == _step) return;
    HapticFeedback.selectionClick();
    setState(() {
      _stepSlideDirection = target > _step ? 1.0 : -1.0;
      _step = target;
    });
  }

  List<Cohort> get _selectedCohorts {
    return _service.cohorts
        .where((c) => c.isActive && _selectedCohortIds.contains(c.id))
        .toList();
  }

  List<_CoursePickerItem> _buildCoursePickerItems() {
    final activeCourses = _service.courses.where((c) => c.isActive).toList();
    final selected = _selectedCohorts;
    final cohortLabel = selected.isNotEmpty
        ? selected.map((c) => c.code).join(', ')
        : 'selected cohort';
    final suggestedHeader = 'Suggested for $cohortLabel';
    final allHeader = 'All ${activeCourses.length} courses';

    final semesters = selected.map((c) => c.semester).toSet();
    final tags = selected
        .map((c) => c.curriculumTag?.toUpperCase())
        .whereType<String>()
        .where((t) => t.isNotEmpty)
        .toSet();

    final items = <_CoursePickerItem>[];
    final seenCodes = <String>{};

    for (final adHoc in _adHocCourses) {
      seenCodes.add(adHoc.code);
      items.add(
        _CoursePickerItem(
          code: adHoc.code,
          name: adHoc.name,
          isElective: adHoc.isElective,
          group: suggestedHeader,
          subtitle: adHoc.isElective ? 'Custom · Elective' : 'Custom course',
        ),
      );
    }

    final suggested = <Course>[];
    final rest = <Course>[];

    for (final c in activeCourses) {
      if (seenCodes.contains(c.code)) continue;
      final semMatch =
          selected.isNotEmpty &&
          c.defaultSemester != null &&
          semesters.contains(c.defaultSemester);
      final tagMatch =
          tags.isEmpty ||
          c.curriculumTag == null ||
          tags.contains(c.curriculumTag!.toUpperCase());
      if (semMatch && tagMatch) {
        suggested.add(c);
      } else {
        rest.add(c);
      }
    }

    for (final c in suggested) {
      seenCodes.add(c.code);
      items.add(
        _CoursePickerItem(
          code: c.code,
          name: c.name,
          isElective: c.isElective,
          group: suggestedHeader,
          subtitle: [
            if (c.defaultSemester != null) 'Sem ${c.defaultSemester}',
            if (c.isElective) 'Elective',
          ].join(' · '),
        ),
      );
    }

    for (final c in rest) {
      if (seenCodes.contains(c.code)) continue;
      items.add(
        _CoursePickerItem(
          code: c.code,
          name: c.name,
          isElective: c.isElective,
          group: allHeader,
          subtitle: [
            if (c.defaultSemester != null) 'Sem ${c.defaultSemester}',
            if (c.isElective) 'Elective',
          ].join(' · '),
        ),
      );
    }

    return items;
  }

  void _syncDefaultDraftCourse() {
    if (_draftCourseCode != null) return;
    final items = _buildCoursePickerItems();
    if (items.isNotEmpty) {
      final first = items.first;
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

  Future<void> _openNewCourseSheet() async {
    final created = await showKSheet<_AdHocCourse>(
      context: context,
      maxHeightFactor: 0.75,
      scrollable: false,
      contentPadding: EdgeInsets.zero,
      builder: (_) => const _NewCourseSheet(),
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
      showKSnack(
        context,
        'Select a course or create a new course first.',
        isError: true,
      );
      return;
    }
    final activeCohorts = _draftCohortCodes.isNotEmpty
        ? _draftCohortCodes.toList()
        : _selectedCohorts.map((c) => c.code).toList();
    if (activeCohorts.isEmpty) {
      showKSnack(
        context,
        'Select at least one target cohort for this slot.',
        isError: true,
      );
      return;
    }
    final effectiveRoomNumber =
        (_draftRoomNumber != null &&
            _draftRoomNumber!.isNotEmpty &&
            _service.rooms.any((r) => r.roomNumber == _draftRoomNumber))
        ? _draftRoomNumber!
        : (_service.rooms.isNotEmpty ? _service.rooms.first.roomNumber : '');
    if (effectiveRoomNumber.isEmpty) {
      showKSnack(context, 'Select a classroom / lab.', isError: true);
      return;
    }
    if (DateTimeUtils.timeOfDayToMinutes(_draftEnd) <=
        DateTimeUtils.timeOfDayToMinutes(_draftStart)) {
      showKSnack(
        context,
        'End time must be strictly after start time.',
        isError: true,
      );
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
    HapticFeedback.selectionClick();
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
    HapticFeedback.selectionClick();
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
    showKSnack(context, 'Copied $label to clipboard.');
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
    final cohortCodes = _selectedCohorts.map((c) => c.code).toList();
    final cohortSummary = cohortCodes.isNotEmpty
        ? cohortCodes.join(', ')
        : 'selected cohorts';

    final confirmed = await showKSheet<bool>(
      context: context,
      title: 'Publish Timetable?',
      maxHeightFactor: 0.8,
      builder: (sheetCtx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Atomically commits the validated timetable, updates recurring slots & cohort status, generates dated sessions, and notifies affected students & faculty.',
              style: AppTokens.meta,
            ),
            const SizedBox(height: AppTokens.s16),

            if (_replaceExisting) ...[
              Container(
                padding: const EdgeInsets.all(AppTokens.s12),
                decoration: BoxDecoration(
                  color: AppTokens.warnWash,
                  borderRadius: BorderRadius.circular(AppTokens.rInput),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: AppTokens.warn,
                    ),
                    const SizedBox(width: AppTokens.s8),
                    Expanded(
                      child: Text(
                        _pruneStaleCourseCohorts
                            ? 'Replaces current slots for $cohortSummary and prunes stale course links.'
                            : 'Replaces current slots for $cohortSummary.',
                        style: AppTokens.caption.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppTokens.warn,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppTokens.s12),
            ],

            Container(
              padding: const EdgeInsets.all(AppTokens.s16),
              decoration: BoxDecoration(
                color: AppTokens.stone,
                borderRadius: BorderRadius.circular(AppTokens.rInput),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _ConfirmLine(
                    label: 'EFFECTIVE WINDOW',
                    value:
                        '${DateTimeUtils.formatCampusDateFull(_effectiveFrom)}${_effectiveTo != null ? ' → ${DateTimeUtils.formatCampusDateFull(_effectiveTo!)}' : ' onward'}',
                  ),
                  const Divider(height: AppTokens.s16),
                  _ConfirmLine(
                    label: 'STATUS',
                    value: _timetableStatus == 'provisional'
                        ? 'Provisional${_versionLabelCtrl.text.trim().isNotEmpty ? ' · ${_versionLabelCtrl.text.trim()}' : ''}'
                        : 'Official${_versionLabelCtrl.text.trim().isNotEmpty ? ' · ${_versionLabelCtrl.text.trim()}' : ''}',
                  ),
                  const Divider(height: AppTokens.s16),
                  _ConfirmLine(
                    label: 'SLOTS & COURSES',
                    value:
                        '${dry.newBaseSlots} new slots (${dry.tbaSlots} TBA) · ${dry.newCourses} new courses · ${dry.closedBaseSlots} closed',
                  ),
                  if (dry.prunedCourseCohorts > 0) ...[
                    const Divider(height: AppTokens.s16),
                    _ConfirmLine(
                      label: 'PRUNED STALE LINKS',
                      value:
                          '${dry.prunedCourseCohorts} stale course-cohort link(s)',
                    ),
                  ],
                  const Divider(height: AppTokens.s16),
                  _ConfirmLine(
                    label: 'GENERATED SESSIONS',
                    value:
                        '${dry.generatedSessions} dated lectures ($_generateDays days)',
                  ),
                ],
              ),
            ),

            if (dry.warnings.isNotEmpty) ...[
              const SizedBox(height: AppTokens.s12),
              Container(
                padding: const EdgeInsets.all(AppTokens.s12),
                decoration: BoxDecoration(
                  color: AppTokens.warnWash,
                  borderRadius: BorderRadius.circular(AppTokens.rInput),
                ),
                child: Text(
                  dry.warnings.join(' '),
                  style: AppTokens.caption.copyWith(color: AppTokens.warn),
                ),
              ),
            ],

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
                  flex: 2,
                  child: KButton.primary(
                    label: 'Publish now',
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
      showKSnack(
        context,
        'Published ${res.newBaseSlots} weekly slots (${res.tbaSlots} TBA) and generated ${res.generatedSessions} sessions!',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _publishing = false);
      showKSnack(context, DateTimeUtils.prettifyError(e), isError: true);
    }
  }

  String get _stepHeaderLabel {
    switch (_step) {
      case 0:
        return 'Step 1 of 3 · Scope';
      case 1:
        return 'Step 2 of 3 · Schedule';
      default:
        return 'Step 3 of 3 · Publish';
    }
  }

  String get _advancedSummary {
    final replaceText = _replaceExisting
        ? 'Replaces current slots'
        : 'Keeps existing slots';
    final pruneText = (_replaceExisting && _pruneStaleCourseCohorts)
        ? 'Prune on'
        : 'Prune off';
    final horizonText = '$_generateDays days';
    final parts = <String>[
      replaceText,
      pruneText,
      horizonText,
      if (_effectiveTo != null)
        'Ends ${DateTimeUtils.formatCampusDate(_effectiveTo!)}',
    ];
    return parts.join(' · ');
  }

  String get _slotDetailsSummary {
    final typeLabel =
        _draftSessionType[0].toUpperCase() + _draftSessionType.substring(1);
    final electiveLabel = _draftIsElective ? 'Elective' : 'Core';
    return '$_draftBatch · $typeLabel · $electiveLabel';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 3-segment tappable progress bar + step label
        Text(_stepHeaderLabel, style: AppTokens.tabular(AppTokens.label)),
        const SizedBox(height: AppTokens.s4),
        Row(
          children: List.generate(3, (index) {
            final isCompleted = index < _step;
            final isCurrent = index == _step;
            final barColor = isCompleted
                ? AppTokens.gold
                : isCurrent
                ? AppTokens.ink
                : AppTokens.stoneDeep;

            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: index < 2 ? AppTokens.s8 : 0),
                child: Semantics(
                  button: isCompleted,
                  label:
                      'Step ${index + 1} of 3${isCompleted ? ', completed, tap to return' : ''}',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: isCompleted ? () => _goToStep(index) : null,
                    child: SizedBox(
                      height: AppTokens.s24,
                      child: Center(
                        child: AnimatedContainer(
                          duration: AppMotion.duration(context, AppMotion.fast),
                          curve: AppMotion.fastCurve,
                          height: AppTokens.progressBarHeight,
                          decoration: BoxDecoration(
                            color: barColor,
                            borderRadius: BorderRadius.circular(
                              AppTokens.rStadium,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
        const SizedBox(height: AppTokens.s12),

        // Single step KCard transitioning horizontally
        AnimatedSwitcher(
          duration: AppMotion.duration(context, AppMotion.emphasized),
          reverseDuration: AppMotion.duration(context, AppMotion.exit),
          switchInCurve: AppMotion.emphasizedCurve,
          switchOutCurve: AppMotion.exitCurve,
          transitionBuilder: (child, animation) {
            if (AppMotion.isReduced(context)) return child;
            final isIncoming = child.key == ValueKey(_step);
            final dir = isIncoming ? _stepSlideDirection : -_stepSlideDirection;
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
            key: ValueKey(_step),
            child: _step == 0
                ? _buildStep1Scope()
                : _step == 1
                ? _buildStep2Schedule()
                : _buildStep3Publish(),
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // STEP 1: SCOPE
  // ===========================================================================
  Widget _buildStep1Scope() {
    final today = DateTimeUtils.todayIst();
    final activeCohorts = _service.cohorts.where((c) => c.isActive).toList();
    final selectedCohortSet = activeCohorts
        .where((c) => _selectedCohortIds.contains(c.id))
        .toSet();

    _HorizonOption selectedHorizon = _horizonOptions[3];
    for (final opt in _horizonOptions) {
      if (opt.days == _generateDays) {
        selectedHorizon = opt;
        break;
      }
    }

    return KCard(
      padding: const EdgeInsets.all(AppTokens.s20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Target cohorts', style: AppTokens.label),
          const SizedBox(height: AppTokens.s8),
          if (activeCohorts.isEmpty)
            const Text(
              'No active cohorts found. Create a cohort in Users & roles first.',
              style: AppTokens.meta,
            )
          else
            KPillGroup<Cohort>(
              items: activeCohorts,
              itemLabel: (c) => '${c.code} · Sem ${c.semester}',
              selectedValues: selectedCohortSet,
              multiSelect: true,
              onToggle: (c) {
                setState(() {
                  if (_selectedCohortIds.contains(c.id)) {
                    _selectedCohortIds.remove(c.id);
                    _draftCohortCodes.remove(c.code);
                  } else {
                    _selectedCohortIds.add(c.id);
                    _draftCohortCodes.add(c.code);
                  }
                  _draftCourseCode = null;
                  _syncDefaultDraftCourse();
                });
              },
            ),
          const SizedBox(height: AppTokens.s16),

          _RolloverPickerField(
            label: 'Effective from',
            icon: Icons.calendar_today_rounded,
            valueText: DateTimeUtils.formatCampusDateFull(_effectiveFrom),
            onTap: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: _effectiveFrom.isBefore(today)
                    ? today
                    : _effectiveFrom,
                firstDate: today,
                lastDate: today.add(AppMotion.oneYear),
              );
              if (picked != null) {
                setState(() {
                  _effectiveFrom = picked;
                  if (_effectiveTo != null && _effectiveTo!.isBefore(picked)) {
                    _effectiveTo = null;
                  }
                });
                _invalidateDryRunIfDirty();
              }
            },
          ),
          const SizedBox(height: AppTokens.s16),

          const Text('Timetable status', style: AppTokens.label),
          const SizedBox(height: AppTokens.s8),
          KSegmented<String>(
            options: const [
              KSegmentOption(value: 'official', label: 'Official'),
              KSegmentOption(value: 'provisional', label: 'Provisional'),
            ],
            value: _timetableStatus,
            onChanged: (val) {
              setState(() => _timetableStatus = val);
              _invalidateDryRunIfDirty();
            },
          ),
          const SizedBox(height: AppTokens.s16),

          // Collapsible Advanced Options panel with live summary always visible
          Container(
            decoration: BoxDecoration(
              color: AppTokens.stone,
              borderRadius: BorderRadius.circular(AppTokens.rInput),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _advancedExpanded = !_advancedExpanded);
                  },
                  splashColor: AppTokens.splashGold,
                  highlightColor: Colors.transparent,
                  child: Padding(
                    padding: const EdgeInsets.all(AppTokens.s16),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'Advanced options',
                                style: AppTokens.label,
                              ),
                              if (!_advancedExpanded) ...[
                                const SizedBox(height: AppTokens.s4),
                                Text(
                                  _advancedSummary,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTokens.caption.copyWith(
                                    color: _replaceExisting
                                        ? AppTokens.warn
                                        : AppTokens.inkSoft,
                                    fontWeight: _replaceExisting
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: AppTokens.s8),
                        AnimatedRotation(
                          turns: _advancedExpanded ? 0.5 : 0,
                          duration: AppMotion.duration(context, AppMotion.fast),
                          curve: AppMotion.fastCurve,
                          child: const Icon(
                            Icons.expand_more_rounded,
                            color: AppTokens.inkSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                AnimatedSize(
                  duration: AppMotion.duration(context, AppMotion.base),
                  curve: AppMotion.baseCurve,
                  alignment: Alignment.topCenter,
                  child: _advancedExpanded
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppTokens.s16,
                            0,
                            AppTokens.s16,
                            AppTokens.s16,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Divider(height: 1),
                              const SizedBox(height: AppTokens.s12),
                              Row(
                                children: [
                                  Expanded(
                                    child: _RolloverPickerField(
                                      label: 'End date (optional)',
                                      icon: Icons.event_rounded,
                                      surfaceColor: AppTokens.surface,
                                      valueText: _effectiveTo != null
                                          ? DateTimeUtils.formatCampusDate(
                                              _effectiveTo!,
                                            )
                                          : 'Open-ended',
                                      onTap: () async {
                                        final picked = await showDatePicker(
                                          context: context,
                                          initialDate:
                                              _effectiveTo ??
                                              _effectiveFrom.add(
                                                AppMotion.rescheduleHorizon,
                                              ),
                                          firstDate: _effectiveFrom,
                                          lastDate: _effectiveFrom.add(
                                            AppMotion.oneYear,
                                          ),
                                        );
                                        if (picked != null) {
                                          setState(() => _effectiveTo = picked);
                                          _invalidateDryRunIfDirty();
                                        }
                                      },
                                    ),
                                  ),
                                  if (_effectiveTo != null) ...[
                                    const SizedBox(width: AppTokens.s8),
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        top: AppTokens.s24,
                                      ),
                                      child: IconButton(
                                        tooltip: 'Clear End Date',
                                        onPressed: () {
                                          setState(() => _effectiveTo = null);
                                          _invalidateDryRunIfDirty();
                                        },
                                        icon: const Icon(
                                          Icons.close_rounded,
                                          color: AppTokens.inkSoft,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: AppTokens.s12),
                              KField(
                                controller: _versionLabelCtrl,
                                label: 'Version label (optional)',
                                hintText: 'e.g. Provisional v1 · Sem VIII',
                              ),
                              const SizedBox(height: AppTokens.s12),
                              SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                title: const Text(
                                  'Replace existing active slots',
                                  style: AppTokens.label,
                                ),
                                subtitle: const Text(
                                  'Closes current recurring slots for affected cohorts before inserting new ones.',
                                  style: AppTokens.caption,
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
                              SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                title: const Text(
                                  'Prune stale cohort course links',
                                  style: AppTokens.label,
                                ),
                                subtitle: const Text(
                                  'Unlinks old semester courses absent from this import.',
                                  style: AppTokens.caption,
                                ),
                                value: _replaceExisting
                                    ? _pruneStaleCourseCohorts
                                    : false,
                                onChanged: _replaceExisting
                                    ? (v) {
                                        setState(
                                          () => _pruneStaleCourseCohorts = v,
                                        );
                                        _invalidateDryRunIfDirty();
                                      }
                                    : null,
                              ),
                              const SizedBox(height: AppTokens.s8),
                              KSelectField<_HorizonOption>(
                                label: 'Generate dated sessions',
                                sheetTitle: 'Session Generation Horizon',
                                items: _horizonOptions,
                                value: selectedHorizon,
                                itemLabel: (opt) => opt.label,
                                onChanged: (opt) {
                                  if (opt == null) return;
                                  setState(() => _generateDays = opt.days);
                                  _invalidateDryRunIfDirty();
                                },
                              ),
                            ],
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),

          const SizedBox(height: AppTokens.s20),
          KButton.primary(
            icon: Icons.arrow_forward_rounded,
            label: 'Next: Enter Weekly Schedule',
            onPressed: () => _goToStep(1),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // STEP 2: SCHEDULE
  // ===========================================================================
  Widget _buildStep2Schedule() {
    return KCard(
      padding: const EdgeInsets.all(AppTokens.s20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KSegmented<_ScheduleEntryMode>(
            options: const [
              KSegmentOption(
                value: _ScheduleEntryMode.visualBuilder,
                label: 'Visual Builder',
              ),
              KSegmentOption(
                value: _ScheduleEntryMode.pasteCsv,
                label: 'Paste CSV',
              ),
            ],
            value: _entryMode,
            onChanged: (next) {
              setState(() => _entryMode = next);
              _invalidateDryRunIfDirty();
            },
          ),
          const SizedBox(height: AppTokens.s16),

          if (_entryMode == _ScheduleEntryMode.visualBuilder)
            _buildVisualBuilderBody()
          else
            _buildPasteCsvBody(),

          const SizedBox(height: AppTokens.s20),
          Row(
            children: [
              Expanded(
                child: KButton.secondary(
                  label: 'Back',
                  onPressed: () => _goToStep(0),
                ),
              ),
              const SizedBox(width: AppTokens.s12),
              Expanded(
                flex: 2,
                child: KButton.primary(
                  icon: Icons.fact_check_outlined,
                  label: 'Next: Publish',
                  onPressed: () => _goToStep(2),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildVisualBuilderBody() {
    final activeCohorts = _service.cohorts.where((c) => c.isActive).toList();
    final rooms = _service.rooms;
    final activeFacultyWithCodes = _service.activeFaculty
        .where((f) => f.facultyCode != null && f.facultyCode!.isNotEmpty)
        .toList();

    final courseItems = _buildCoursePickerItems();
    _CoursePickerItem? selectedCourseItem;
    for (final item in courseItems) {
      if (item.code == _draftCourseCode) {
        selectedCourseItem = item;
        break;
      }
    }
    if (selectedCourseItem == null && courseItems.isNotEmpty) {
      selectedCourseItem = courseItems.first;
      _draftCourseCode = selectedCourseItem.code;
      _draftCourseName = selectedCourseItem.name;
      _draftIsElective = selectedCourseItem.isElective;
    }

    Room? selectedRoomObj;
    for (final r in rooms) {
      if (r.roomNumber == _draftRoomNumber) {
        selectedRoomObj = r;
        break;
      }
    }
    selectedRoomObj ??= rooms.isNotEmpty ? rooms.first : null;

    final facultyOptions = <_FacultyCodeOption>[
      const _FacultyCodeOption(
        code: 'TBA',
        label: 'TBA — Unassigned Faculty',
        subtitle: 'Assign instructor later',
      ),
      ...activeFacultyWithCodes.map(
        (f) => _FacultyCodeOption(
          code: f.facultyCode!.toUpperCase(),
          label: f.displayLabel,
          subtitle: f.facultyCode!.toUpperCase(),
        ),
      ),
    ];
    _FacultyCodeOption selectedFacultyOpt = facultyOptions.first;
    for (final opt in facultyOptions) {
      if (opt.code == _draftFacultyCode) {
        selectedFacultyOpt = opt;
        break;
      }
    }

    final durationLabel = DateTimeUtils.formatDurationLabel(
      DateTimeUtils.toSqlTime(_draftStart),
      DateTimeUtils.toSqlTime(_draftEnd),
    );

    final selectedSlotCohortObjects = activeCohorts
        .where((c) => _draftCohortCodes.contains(c.code))
        .toSet();

    // Group queued slots by Mon–Sat day order
    final groupedByDay =
        <String, List<({int index, _BuilderSlotDraft slot})>>{};
    for (final day in _days) {
      final daySlots = <({int index, _BuilderSlotDraft slot})>[];
      for (var i = 0; i < _builderSlots.length; i++) {
        if (_builderSlots[i].day == day) {
          daySlots.add((index: i, slot: _builderSlots[i]));
        }
      }
      if (daySlots.isNotEmpty) {
        groupedByDay[day] = daySlots;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Course (ONE KSelectField with groupBy + "+ New course" headerAction)
        KSelectField<_CoursePickerItem>(
          label: 'Course',
          sheetTitle: 'Select Course',
          hintText: 'Choose a course',
          items: courseItems,
          value: selectedCourseItem,
          itemLabel: (c) =>
              '${c.code} · ${c.name}${c.isElective ? ' [Elective]' : ''}',
          itemSubtitle: (c) => c.subtitle,
          groupBy: (c) => c.group,
          prefixIcon: const Icon(
            Icons.book_outlined,
            size: 20,
            color: AppTokens.inkSoft,
          ),
          headerAction: Builder(
            builder: (sheetCtx) {
              return Material(
                color: AppTokens.goldWash,
                borderRadius: BorderRadius.circular(AppTokens.rInput),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(sheetCtx).pop();
                    _openNewCourseSheet();
                  },
                  splashColor: AppTokens.splashGold,
                  highlightColor: Colors.transparent,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: AppTokens.touchMin),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: AppTokens.s12,
                        vertical: AppTokens.s12,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.add_circle_outline_rounded,
                            size: 20,
                            color: AppTokens.goldDeep,
                          ),
                          SizedBox(width: AppTokens.s12),
                          Expanded(
                            child: Text('+ New course', style: AppTokens.label),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          onChanged: (chosen) {
            if (chosen == null) return;
            setState(() {
              _draftCourseCode = chosen.code;
              _draftCourseName = chosen.name;
              _draftIsElective = chosen.isElective;
            });
          },
        ),
        const SizedBox(height: AppTokens.s16),

        // Target Cohort(s) for shared courses
        if (activeCohorts.length > 1) ...[
          const Text('Cohorts for this class', style: AppTokens.label),
          const SizedBox(height: AppTokens.s6),
          KPillGroup<Cohort>(
            items: activeCohorts,
            itemLabel: (c) => c.code,
            selectedValues: selectedSlotCohortObjects,
            multiSelect: true,
            onToggle: (c) {
              setState(() {
                if (_draftCohortCodes.contains(c.code)) {
                  _draftCohortCodes.remove(c.code);
                } else {
                  _draftCohortCodes.add(c.code);
                }
              });
            },
          ),
          const SizedBox(height: AppTokens.s16),
        ],

        // 2. Day pills Mon–Sat (single select)
        const Text('Day', style: AppTokens.label),
        const SizedBox(height: AppTokens.s6),
        KPillGroup<String>(
          items: _days,
          itemLabel: (d) => d,
          selectedValues: {_draftDay},
          scrollable: true,
          onToggle: (d) => setState(() => _draftDay = d),
        ),
        const SizedBox(height: AppTokens.s16),

        // 3. Start / End time triggers + live duration
        Row(
          children: [
            const Text('Time', style: AppTokens.label),
            const Spacer(),
            if (durationLabel.isNotEmpty)
              KStatusPill(label: durationLabel, tone: KStatusTone.gold),
          ],
        ),
        const SizedBox(height: AppTokens.s8),
        Row(
          children: [
            Expanded(
              child: _RolloverPickerField(
                icon: Icons.schedule_rounded,
                valueText: DateTimeUtils.formatTimeOfDay(_draftStart),
                onTap: () async {
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: _draftStart,
                  );
                  if (picked != null) setState(() => _draftStart = picked);
                },
              ),
            ),
            const SizedBox(width: AppTokens.s12),
            Expanded(
              child: _RolloverPickerField(
                icon: Icons.schedule_rounded,
                valueText: DateTimeUtils.formatTimeOfDay(_draftEnd),
                onTap: () async {
                  final picked = await showTimePicker(
                    context: context,
                    initialTime: _draftEnd,
                  );
                  if (picked != null) setState(() => _draftEnd = picked);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.s16),

        // 4. Room and Faculty / TBA
        KSelectField<Room>(
          label: 'Room',
          sheetTitle: 'Select Classroom or Lab',
          items: rooms,
          value: selectedRoomObj,
          prefixIcon: const Icon(
            Icons.meeting_room_outlined,
            size: 20,
            color: AppTokens.inkSoft,
          ),
          itemLabel: (r) => r.displayLabel,
          itemSubtitle: (r) => '${r.building} · Cap ${r.capacity}',
          onChanged: (r) => setState(() => _draftRoomNumber = r?.roomNumber),
        ),
        const SizedBox(height: AppTokens.s16),

        KSelectField<_FacultyCodeOption>(
          label: 'Faculty (or TBA)',
          sheetTitle: 'Select Faculty or TBA',
          items: facultyOptions,
          value: selectedFacultyOpt,
          prefixIcon: const Icon(
            Icons.person_outline_rounded,
            size: 20,
            color: AppTokens.inkSoft,
          ),
          itemLabel: (opt) => opt.label,
          itemSubtitle: (opt) => opt.subtitle,
          onChanged: (opt) {
            if (opt != null) setState(() => _draftFacultyCode = opt.code);
          },
        ),
        const SizedBox(height: AppTokens.s16),

        // 5. Collapsed "Slot details" panel (Batch, Session type, Elective)
        Container(
          decoration: BoxDecoration(
            color: AppTokens.stone,
            borderRadius: BorderRadius.circular(AppTokens.rInput),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _slotDetailsExpanded = !_slotDetailsExpanded);
                },
                splashColor: AppTokens.splashGold,
                highlightColor: Colors.transparent,
                child: Padding(
                  padding: const EdgeInsets.all(AppTokens.s16),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Slot details', style: AppTokens.label),
                            if (!_slotDetailsExpanded) ...[
                              const SizedBox(height: AppTokens.s4),
                              Text(
                                _slotDetailsSummary,
                                style: AppTokens.caption,
                              ),
                            ],
                          ],
                        ),
                      ),
                      AnimatedRotation(
                        turns: _slotDetailsExpanded ? 0.5 : 0,
                        duration: AppMotion.duration(context, AppMotion.fast),
                        curve: AppMotion.fastCurve,
                        child: const Icon(
                          Icons.expand_more_rounded,
                          color: AppTokens.inkSoft,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              AnimatedSize(
                duration: AppMotion.duration(context, AppMotion.base),
                curve: AppMotion.baseCurve,
                alignment: Alignment.topCenter,
                child: _slotDetailsExpanded
                    ? Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppTokens.s16,
                          0,
                          AppTokens.s16,
                          AppTokens.s16,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Divider(height: 1),
                            const SizedBox(height: AppTokens.s12),
                            const Text('Batch', style: AppTokens.label),
                            const SizedBox(height: AppTokens.s8),
                            KSegmented<String>(
                              options: const [
                                KSegmentOption(value: 'ALL', label: 'ALL'),
                                KSegmentOption(value: 'B1', label: 'B1'),
                                KSegmentOption(value: 'B2', label: 'B2'),
                              ],
                              value: _draftBatch,
                              onChanged: (v) => setState(() => _draftBatch = v),
                            ),
                            const SizedBox(height: AppTokens.s12),
                            const Text('Session type', style: AppTokens.label),
                            const SizedBox(height: AppTokens.s6),
                            KPillGroup<String>(
                              items: _sessionTypes,
                              itemLabel: (t) =>
                                  t[0].toUpperCase() + t.substring(1),
                              selectedValues: {_draftSessionType},
                              onToggle: (v) =>
                                  setState(() => _draftSessionType = v),
                            ),
                            const SizedBox(height: AppTokens.s8),
                            SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              title: const Text(
                                'Elective course',
                                style: AppTokens.label,
                              ),
                              subtitle: const Text(
                                'Enables parallel elective slots & student self-selection.',
                                style: AppTokens.caption,
                              ),
                              value: _draftIsElective,
                              onChanged: (v) =>
                                  setState(() => _draftIsElective = v),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTokens.s16),

        // 6. "+ Add class" button
        Row(
          children: [
            if (_editingSlotIndex != null) ...[
              Expanded(
                child: KButton.secondary(
                  label: 'Cancel',
                  onPressed: () => setState(() => _editingSlotIndex = null),
                ),
              ),
              const SizedBox(width: AppTokens.s12),
            ],
            Expanded(
              flex: 2,
              child: KButton.primary(
                icon: _editingSlotIndex != null
                    ? Icons.check_rounded
                    : Icons.add_rounded,
                label: _editingSlotIndex != null
                    ? 'Update class #${_editingSlotIndex! + 1}'
                    : '+ Add class',
                onPressed: _addOrUpdateBuilderSlot,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.s20),

        // 7. Queued slots grouped by day (or single dashed-outline empty hint card)
        Row(
          children: [
            Expanded(
              child: Text(
                'Queued classes (${_builderSlots.length})',
                style: AppTokens.tabular(AppTokens.label),
              ),
            ),
            if (_builderSlots.isNotEmpty)
              KButton.text(
                label: 'Clear all',
                foregroundColor: AppTokens.goldDeep,
                onPressed: () {
                  setState(() {
                    _builderSlots.clear();
                    _editingSlotIndex = null;
                  });
                  _invalidateDryRunIfDirty();
                },
              ),
          ],
        ),
        const SizedBox(height: AppTokens.s8),

        if (_builderSlots.isEmpty)
          const _DashedHintCard(
            text: 'No classes queued yet. Pick a course, day, time, and room above, then tap "+ Add class".',
          )
        else
          for (final entry in groupedByDay.entries) ...[
            Padding(
              padding: const EdgeInsets.only(
                top: AppTokens.s8,
                bottom: AppTokens.s6,
              ),
              child: Text(entry.key.toUpperCase(), style: AppTokens.eyebrow),
            ),
            for (final item in entry.value)
              _buildQueuedSlotTile(item.index, item.slot),
          ],
      ],
    );
  }

  Widget _buildQueuedSlotTile(int index, _BuilderSlotDraft s) {
    final isTba = s.facultyCode == 'TBA';
    final isEditing = _editingSlotIndex == index;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s8),
      child: Material(
        color: isEditing ? AppTokens.goldWash : AppTokens.stone,
        borderRadius: BorderRadius.circular(AppTokens.rInput),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _editBuilderSlot(index),
          splashColor: AppTokens.splashGold,
          highlightColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.s12,
              AppTokens.s12,
              AppTokens.s4,
              AppTokens.s12,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${s.startTime}–${s.endTime} · ${s.roomNumber} · ${s.cohortCodes.join(';')}',
                        style: AppTokens.tabular(AppTokens.caption),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${s.courseCode} · ${s.courseName}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTokens.label,
                      ),
                      const SizedBox(height: AppTokens.s6),
                      Wrap(
                        spacing: AppTokens.s6,
                        runSpacing: AppTokens.s4,
                        children: [
                          KStatusPill(
                            label: isTba
                                ? 'Faculty TBA'
                                : 'Fac: ${s.facultyCode}',
                            tone: isTba
                                ? KStatusTone.warn
                                : KStatusTone.neutral,
                          ),
                          KStatusPill(
                            label: s.sessionType,
                            tone: KStatusTone.neutral,
                          ),
                          if (s.batch != 'ALL')
                            KStatusPill(
                              label: 'Batch ${s.batch}',
                              tone: KStatusTone.info,
                            ),
                          if (s.isElective)
                            const KStatusPill(
                              label: 'Elective',
                              tone: KStatusTone.gold,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                SizedBox(
                  width: AppTokens.touchMin,
                  height: AppTokens.touchMin,
                  child: IconButton(
                    tooltip: 'Remove slot',
                    onPressed: () => _removeBuilderSlot(index),
                    icon: const Icon(
                      Icons.delete_outline_rounded,
                      size: 20,
                      color: AppTokens.inkSoft,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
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
        Container(
          padding: const EdgeInsets.all(AppTokens.s12),
          decoration: BoxDecoration(
            color: AppTokens.stone,
            borderRadius: BorderRadius.circular(AppTokens.rInput),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'VALID REFERENCE CODES (TAP TO COPY)',
                style: AppTokens.eyebrow,
              ),
              const SizedBox(height: AppTokens.s8),
              Wrap(
                spacing: AppTokens.s6,
                runSpacing: AppTokens.s4,
                children: [
                  KPill(
                    label: 'Copy cohorts',
                    icon: Icons.copy_rounded,
                    selected: false,
                    onTap: () =>
                        _copyCodesToClipboard('cohort codes', cohortCodes),
                  ),
                  KPill(
                    label: 'Copy rooms',
                    icon: Icons.copy_rounded,
                    selected: false,
                    onTap: () =>
                        _copyCodesToClipboard('room numbers', roomCodes),
                  ),
                  KPill(
                    label: 'Copy faculty',
                    icon: Icons.copy_rounded,
                    selected: false,
                    onTap: () =>
                        _copyCodesToClipboard('faculty codes', facCodes),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppTokens.s12),

        Row(
          children: [
            const Expanded(
              child: Text('Timetable CSV', style: AppTokens.label),
            ),
            KButton.text(
              icon: Icons.content_paste_go_rounded,
              label: 'Insert Sample',
              foregroundColor: AppTokens.goldDeep,
              onPressed: _insertSampleTemplate,
            ),
          ],
        ),
        const SizedBox(height: AppTokens.s6),
        KField(
          controller: _csvCtrl,
          maxLines: 8,
          minLines: 6,
          hintText: 'cohort_code,course_code,course_name,faculty_code,room_number,day,start_time,end_time,batch,session_type,is_elective',
        ),
      ],
    );
  }

  // ===========================================================================
  // STEP 3: PUBLISH
  // ===========================================================================
  Widget _buildStep3Publish() {
    final cohortsText = _selectedCohorts.isNotEmpty
        ? _selectedCohorts.map((c) => c.code).join(', ')
        : 'From CSV';
    final uniqueDays = _builderSlots.map((s) => s.day).toSet().length;
    final classSummary = _entryMode == _ScheduleEntryMode.pasteCsv
        ? 'Paste CSV payload'
        : '${_builderSlots.length} ${_builderSlots.length == 1 ? 'class' : 'classes'} across $uniqueDays ${uniqueDays == 1 ? 'day' : 'days'}';

    return KCard(
      padding: const EdgeInsets.all(AppTokens.s20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Summary block
          Container(
            padding: const EdgeInsets.all(AppTokens.s16),
            decoration: BoxDecoration(
              color: AppTokens.stone,
              borderRadius: BorderRadius.circular(AppTokens.rInput),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(cohortsText, style: AppTokens.cardTitle),
                    ),
                    const SizedBox(width: AppTokens.s8),
                    KStatusPill(
                      label: _timetableStatus == 'provisional'
                          ? 'Provisional'
                          : 'Official',
                      tone: _timetableStatus == 'provisional'
                          ? KStatusTone.warn
                          : KStatusTone.success,
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.s6),
                Text(
                  '$classSummary · From ${DateTimeUtils.formatCampusDate(_effectiveFrom)}${_effectiveTo != null ? ' to ${DateTimeUtils.formatCampusDate(_effectiveTo!)}' : ''}',
                  style: AppTokens.tabular(AppTokens.meta),
                ),
                const SizedBox(height: AppTokens.s8),
                Wrap(
                  spacing: AppTokens.s6,
                  runSpacing: AppTokens.s6,
                  children: [
                    if (_replaceExisting)
                      const KStatusPill(
                        label: 'Replaces active slots',
                        tone: KStatusTone.warn,
                      ),
                    if (_replaceExisting && _pruneStaleCourseCohorts)
                      const KStatusPill(
                        label: 'Prunes stale links',
                        tone: KStatusTone.warn,
                      ),
                    KStatusPill(
                      label: 'Generate $_generateDays days',
                      tone: KStatusTone.neutral,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.s16),

          // Stacked full-width KButtons
          KButton.secondary(
            icon: Icons.fact_check_outlined,
            label: 'Validate (dry run)',
            loading: _validating,
            onPressed: (_validating || _publishing) ? null : _runDryRun,
          ),
          const SizedBox(height: AppTokens.s12),
          KButton.primary(
            icon: Icons.publish_rounded,
            label: 'Publish timetable',
            loading: _publishing,
            onPressed: _canPublish ? _publishTimetable : null,
          ),

          if (_localErrors.isNotEmpty) ...[
            const SizedBox(height: AppTokens.s16),
            _buildErrorResultCard(_localErrors),
          ],

          if (_dryRunResult != null) ...[
            const SizedBox(height: AppTokens.s16),
            if (!_dryRunResult!.valid)
              _buildErrorResultCard(_dryRunResult!.errors)
            else
              _buildSuccessResultCard(_dryRunResult!),
          ],

          const SizedBox(height: AppTokens.s12),
          Align(
            alignment: Alignment.centerLeft,
            child: KButton.text(
              icon: Icons.arrow_back_rounded,
              label: 'Back to Schedule',
              foregroundColor: AppTokens.goldDeep,
              onPressed: () => _goToStep(1),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorResultCard(List<String> errors) {
    return Container(
      padding: const EdgeInsets.all(AppTokens.s16),
      decoration: BoxDecoration(
        color: AppTokens.dangerWash,
        borderRadius: BorderRadius.circular(AppTokens.rInput),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.error_outline_rounded,
                size: 18,
                color: AppTokens.danger,
              ),
              const SizedBox(width: AppTokens.s8),
              Text(
                'Validation Failed (${errors.length})',
                style: AppTokens.label.copyWith(color: AppTokens.danger),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.s8),
          ...errors.map(
            (err) => Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.s4),
              child: Text(
                '• $err',
                style: AppTokens.caption.copyWith(color: AppTokens.danger),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSuccessResultCard(TimetableImportResult res) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppTokens.s16),
          decoration: BoxDecoration(
            color: AppTokens.successWash,
            borderRadius: BorderRadius.circular(AppTokens.rInput),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                    color: AppTokens.success,
                  ),
                  const SizedBox(width: AppTokens.s8),
                  Expanded(
                    child: Text(
                      res.dryRun
                          ? 'Dry-Run Passed — Ready to Publish'
                          : 'Timetable Published Successfully',
                      style: AppTokens.label.copyWith(color: AppTokens.success),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppTokens.s8),
              Wrap(
                spacing: AppTokens.s6,
                runSpacing: AppTokens.s6,
                children: [
                  KStatusPill(
                    label: '${res.newCourses} new courses',
                    tone: KStatusTone.neutral,
                  ),
                  KStatusPill(
                    label: '${res.closedBaseSlots} closed slots',
                    tone: KStatusTone.neutral,
                  ),
                  KStatusPill(
                    label: '${res.newBaseSlots} new base slots',
                    tone: KStatusTone.success,
                  ),
                  if (res.tbaSlots > 0)
                    KStatusPill(
                      label: '${res.tbaSlots} TBA slots',
                      tone: KStatusTone.warn,
                    ),
                  if (res.prunedCourseCohorts > 0)
                    KStatusPill(
                      label: '${res.prunedCourseCohorts} pruned links',
                      tone: KStatusTone.warn,
                    ),
                  KStatusPill(
                    label: '${res.generatedSessions} generated sessions',
                    tone: KStatusTone.info,
                  ),
                ],
              ),
            ],
          ),
        ),
        if (res.warnings.isNotEmpty) ...[
          const SizedBox(height: AppTokens.s12),
          Container(
            padding: const EdgeInsets.all(AppTokens.s16),
            decoration: BoxDecoration(
              color: AppTokens.warnWash,
              borderRadius: BorderRadius.circular(AppTokens.rInput),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: AppTokens.warn,
                    ),
                    const SizedBox(width: AppTokens.s8),
                    Text(
                      'Warnings (${res.warnings.length})',
                      style: AppTokens.label.copyWith(color: AppTokens.warn),
                    ),
                  ],
                ),
                const SizedBox(height: AppTokens.s6),
                ...res.warnings.map(
                  (w) => Padding(
                    padding: const EdgeInsets.only(bottom: AppTokens.s4),
                    child: Text(
                      '• $w',
                      style: AppTokens.caption.copyWith(color: AppTokens.warn),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _RolloverPickerField extends StatelessWidget {
  const _RolloverPickerField({
    this.label,
    required this.icon,
    required this.valueText,
    required this.onTap,
    this.surfaceColor = AppTokens.stone,
  });

  final String? label;
  final IconData icon;
  final String valueText;
  final VoidCallback onTap;
  final Color surfaceColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Text(label!, style: AppTokens.label),
          const SizedBox(height: AppTokens.s8),
        ],
        Material(
          color: surfaceColor,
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
                padding: const EdgeInsets.symmetric(horizontal: AppTokens.s12),
                child: Row(
                  children: [
                    Icon(icon, size: 17, color: AppTokens.inkSoft),
                    const SizedBox(width: AppTokens.s8),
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

class _ConfirmLine extends StatelessWidget {
  const _ConfirmLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppTokens.eyebrow),
        const SizedBox(height: AppTokens.s4),
        Text(value, style: AppTokens.tabular(AppTokens.body)),
      ],
    );
  }
}

/// The single dashed-outline hint card in ClassCue (used for the empty
/// rollover queue in Step 2).
class _DashedHintCard extends StatelessWidget {
  const _DashedHintCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: const _DashedRRectPainter(
        color: AppTokens.borderStrong,
        radius: AppTokens.rInput,
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppTokens.s16),
        child: Text(text, textAlign: TextAlign.center, style: AppTokens.meta),
      ),
    );
  }
}

class _DashedRRectPainter extends CustomPainter {
  const _DashedRRectPainter({required this.color, required this.radius});

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.25
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    const dashWidth = 6.0;
    const dashSpace = 5.0;

    for (final metric in path.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final next = (distance + dashWidth).clamp(0.0, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

class _NewCourseSheet extends StatefulWidget {
  const _NewCourseSheet();

  @override
  State<_NewCourseSheet> createState() => _NewCourseSheetState();
}

class _NewCourseSheetState extends State<_NewCourseSheet> {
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenPadding,
            AppTokens.s8,
            AppTokens.s12,
            AppTokens.s8,
          ),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Add New Course (NEP / Ad-hoc)',
                  style: AppTokens.emptyTitle,
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(null),
                icon: const Icon(Icons.close_rounded, color: AppTokens.inkSoft),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenPadding,
              AppTokens.s16,
              AppTokens.screenPadding,
              AppTokens.s20,
            ),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Define a new course not yet in the OB-32 catalog. Publishing the timetable will create it atomically.',
                    style: AppTokens.meta,
                  ),
                  const SizedBox(height: AppTokens.s16),
                  KField(
                    controller: _codeCtrl,
                    label: 'Course Code',
                    hintText: 'e.g. NEP-DS101',
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.next,
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Course code is required'
                        : null,
                  ),
                  const SizedBox(height: AppTokens.s16),
                  KField(
                    controller: _nameCtrl,
                    label: 'Course Name',
                    hintText: 'e.g. Foundations of Data Ethics',
                    textInputAction: TextInputAction.done,
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Course name is required'
                        : null,
                  ),
                  const SizedBox(height: AppTokens.s16),
                  Container(
                    decoration: BoxDecoration(
                      color: AppTokens.stone,
                      borderRadius: BorderRadius.circular(AppTokens.rInput),
                    ),
                    child: SwitchListTile.adaptive(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppTokens.s16,
                        vertical: AppTokens.s4,
                      ),
                      title: const Text(
                        'Elective Course',
                        style: AppTokens.label,
                      ),
                      subtitle: const Text(
                        'Allows parallel scheduling with other electives and student self-selection.',
                        style: AppTokens.caption,
                      ),
                      value: _isElective,
                      onChanged: (v) => setState(() => _isElective = v),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        Container(
          decoration: const BoxDecoration(
            color: AppTokens.tint,
            border: Border(
              top: BorderSide(
                color: AppTokens.hairline,
                width: AppTokens.hairlineWidth,
              ),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenPadding,
            AppTokens.s12,
            AppTokens.screenPadding,
            AppTokens.s16,
          ),
          child: Row(
            children: [
              Expanded(
                child: KButton.secondary(
                  label: 'Cancel',
                  onPressed: () => Navigator.of(context).pop(null),
                ),
              ),
              const SizedBox(width: AppTokens.s12),
              Expanded(
                flex: 2,
                child: KButton.primary(
                  label: 'Add Course',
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
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
