import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_provider.dart';

enum _FacultyActionMode {
  cancelOrPending,
  reschedule,
  roomChange,
  restoreScheduled,
}

/// Structured Faculty/Admin Update & Reschedule Bottom Sheet (Nielsen #5 & #3):
/// - Explicit KPillGroup action modes (`Cancel`, `Move`, `Room`, `Restore`)
/// - Smart Free-Slot Picker via `get_available_slots`
/// - Live `check_slot_conflicts` banner + tappable Free Room pills
/// - Temporary vs Permanent KSegmented toggle
/// - Preserves Audit C2 (active coverage overwrite warning + ack checkbox),
///   Audit C8 (initState restore check + primary facultyId + preCoverage times),
///   TBA disabled coverage toggle, and mandatory `ConfirmActionDialog`.
class RescheduleSheet extends StatefulWidget {
  const RescheduleSheet({super.key, required this.session});

  final LectureSession session;

  static Future<bool> show(BuildContext context, LectureSession session) async {
    final result = await showKSheet<bool>(
      context: context,
      maxHeightFactor: 0.92,
      scrollable: false,
      contentPadding: EdgeInsets.zero,
      builder: (_) => RescheduleSheet(session: session),
    );
    return result == true;
  }

  @override
  State<RescheduleSheet> createState() => _RescheduleSheetState();
}

class _RescheduleSheetState extends State<RescheduleSheet> {
  late _FacultyActionMode _mode;
  late String _cancelStatus; // 'cancelled' | 'rescheduling_pending'
  late bool _openForCoverage;
  late DateTime _selectedDate;
  late TimeOfDay _startTime;
  late TimeOfDay _endTime;
  late String _selectedRoomId;
  String _changeScope = 'temporary';
  final _reasonCtrl = TextEditingController();

  // Smart Free-Slot Finder state
  List<AvailableSlot> _smartSlots = [];
  bool _loadingSmartSlots = false;
  String? _smartSlotsError;
  late int _smartDurationMinutes;
  bool _includeSaturday = true;
  bool _allowLunch = false;
  int _daysAhead = 7;
  int _maxPerDay = 3;
  String? _selectedSmartSlotKey;

  SlotConflictResult? _conflictResult;
  bool _checkingConflict = false;
  String? _conflictError;
  bool _submitting = false;
  bool _acknowledgeOverwriteCoverage = false;

  SupabaseService get _service => context.read<AuthProvider>().service;
  UserProfile get _profile => context.read<AuthProvider>().profile!;

  bool get _canRestore =>
      widget.session.isCancelled || widget.session.isPending;

  int get _originalDurationMinutes =>
      widget.session.baselineDurationMinutes.clamp(30, 240);

  bool get _canMakePermanent {
    if (widget.session.baseTimetableId == null) return false;
    if (_profile.isAdmin) return true;
    // Covering faculty cannot permanently alter the primary instructor's weekly timetable
    return _profile.isFaculty &&
        widget.session.facultyId == _profile.id &&
        _service.isFacultyAssignedToCourse(
          widget.session.courseId,
          _profile.id,
        );
  }

  @override
  void initState() {
    super.initState();
    _mode = _canRestore
        ? _FacultyActionMode.restoreScheduled
        : _FacultyActionMode.cancelOrPending;
    _cancelStatus = widget.session.isPending
        ? 'rescheduling_pending'
        : 'cancelled';
    _openForCoverage =
        !widget.session.isFacultyTba && widget.session.isOpenForCoverage;
    _selectedDate = widget.session.sessionDate;
    final baseStart =
        widget.session.preCoverageStartTime ?? widget.session.startTime;
    final baseEnd = widget.session.preCoverageEndTime ?? widget.session.endTime;
    _startTime = DateTimeUtils.parseSqlTime(baseStart);
    _endTime = DateTimeUtils.parseSqlTime(baseEnd);
    _selectedRoomId = widget.session.roomId;
    _reasonCtrl.text = widget.session.reason ?? '';
    _smartDurationMinutes = _originalDurationMinutes;

    // Audit C8: Run conflict check immediately when opening in Restore mode
    if (_mode == _FacultyActionMode.restoreScheduled) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _runConflictCheck();
      });
    }
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  bool get _needsConflictCheck =>
      _mode == _FacultyActionMode.reschedule ||
      _mode == _FacultyActionMode.roomChange ||
      _mode == _FacultyActionMode.restoreScheduled;

  bool get _slotActuallyChanged {
    final startSql = DateTimeUtils.toSqlTime(_startTime);
    final endSql = DateTimeUtils.toSqlTime(_endTime);
    final baseStart =
        widget.session.preCoverageStartTime ?? widget.session.startTime;
    final baseEnd = widget.session.preCoverageEndTime ?? widget.session.endTime;
    return !DateTimeUtils.isSameDay(
          _selectedDate,
          widget.session.sessionDate,
        ) ||
        startSql != baseStart ||
        endSql != baseEnd ||
        _selectedRoomId != widget.session.roomId;
  }

  Future<void> _loadSmartSlots() async {
    if (_mode != _FacultyActionMode.reschedule) return;
    setState(() {
      _loadingSmartSlots = true;
      _smartSlotsError = null;
    });

    try {
      final slots = await _service.getAvailableSlots(
        sessionId: widget.session.id,
        daysAhead: _daysAhead,
        durationMinutes: _smartDurationMinutes,
        includeSaturday: _includeSaturday,
        skipLunch: !_allowLunch,
        limit: 12,
        maxPerDay: _maxPerDay,
        minLeadMinutes: 60,
      );
      if (!mounted) return;
      setState(() {
        _smartSlots = slots;
        _loadingSmartSlots = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _smartSlots = [];
        _smartSlotsError = DateTimeUtils.prettifyError(e);
        _loadingSmartSlots = false;
      });
    }
  }

  void _selectDurationChip(int minutes) {
    final startMins = DateTimeUtils.timeOfDayToMinutes(_startTime);
    final newEnd = DateTimeUtils.minutesToTimeOfDay(
      (startMins + minutes).clamp(startMins + 30, 23 * 60 + 45),
    );
    setState(() {
      _smartDurationMinutes = minutes;
      _endTime = newEnd;
      _selectedSmartSlotKey = null;
    });
    _loadSmartSlots();
    _runConflictCheck();
  }

  void _applySmartSlot(AvailableSlot slot) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedDate = slot.slotDate;
      _startTime = DateTimeUtils.parseSqlTime(slot.startTime);
      _endTime = DateTimeUtils.parseSqlTime(slot.endTime);
      _selectedRoomId = slot.recommendedRoomId;
      _selectedSmartSlotKey = slot.slotKey;
    });
    _runConflictCheck();
  }

  Future<void> _runConflictCheck() async {
    if (!_needsConflictCheck) return;
    if (DateTimeUtils.timeOfDayToMinutes(_endTime) <=
        DateTimeUtils.timeOfDayToMinutes(_startTime)) {
      setState(() {
        _conflictResult = null;
        _conflictError = 'End time must be strictly after start time.';
      });
      return;
    }

    setState(() {
      _checkingConflict = true;
      _conflictError = null;
    });

    try {
      // Anti-probing + Audit C8: Faculty -> auth.uid(), Admin -> primary facultyId
      final facultyIdToCheck = _profile.isFaculty
          ? _profile.id
          : widget.session.facultyId;
      final baseStartSql =
          widget.session.preCoverageStartTime ?? widget.session.startTime;
      final baseEndSql =
          widget.session.preCoverageEndTime ?? widget.session.endTime;

      final res = await _service.checkSlotConflicts(
        courseId: widget.session.courseId,
        sessionDate: _mode == _FacultyActionMode.reschedule
            ? _selectedDate
            : widget.session.sessionDate,
        startTime: _mode == _FacultyActionMode.reschedule
            ? DateTimeUtils.toSqlTime(_startTime)
            : baseStartSql,
        endTime: _mode == _FacultyActionMode.reschedule
            ? DateTimeUtils.toSqlTime(_endTime)
            : baseEndSql,
        roomId: _mode == _FacultyActionMode.restoreScheduled
            ? widget.session.roomId
            : _selectedRoomId,
        facultyId: facultyIdToCheck,
        batch: widget.session.batch,
        excludeSessionId: widget.session.id,
      );

      if (!mounted) return;
      setState(() {
        _conflictResult = res;
        _checkingConflict = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _conflictResult = null;
        _conflictError = DateTimeUtils.prettifyError(e);
        _checkingConflict = false;
      });
    }
  }

  Future<void> _pickDate() async {
    final today = DateTimeUtils.todayIst();
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate.isBefore(today) ? today : _selectedDate,
      firstDate: today,
      lastDate: today.add(AppMotion.rescheduleHorizon),
    );
    if (picked != null) {
      setState(() {
        _selectedDate = picked;
        _selectedSmartSlotKey = null;
      });
      await _runConflictCheck();
    }
  }

  Future<void> _pickTime({required bool isStart}) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: isStart ? _startTime : _endTime,
    );
    if (picked != null) {
      setState(() {
        if (isStart) {
          _startTime = picked;
        } else {
          _endTime = picked;
        }
        _selectedSmartSlotKey = null;
      });
      await _runConflictCheck();
    }
  }

  Room? _findRoom(List<Room> rooms, String id) {
    for (final r in rooms) {
      if (r.id == id) return r;
    }
    return null;
  }

  Future<void> _confirmAndSubmit() async {
    final course = _service.courseById(widget.session.courseId);
    final oldRoom = _service.roomById(widget.session.roomId);
    final newRoom = _service.roomById(_selectedRoomId);
    final oldSlotText =
        '${DateTimeUtils.formatSlotSummary(widget.session.sessionDate, widget.session.startTime, widget.session.endTime)} · ${oldRoom?.roomNumber ?? 'Room'}';

    String targetStatus;
    DateTime? pDate;
    String? pStart;
    String? pEnd;
    String? pRoomId;
    String scope = 'temporary';
    bool openCoverage = false;
    Color accentColor = AppTokens.ink;
    String confirmLabel = 'Publish Update';

    if (_mode == _FacultyActionMode.cancelOrPending) {
      targetStatus = _cancelStatus;
      // DB enforces null slot fields for cancelled / rescheduling_pending
      pDate = null;
      pStart = null;
      pEnd = null;
      pRoomId = null;
      scope = 'temporary';
      openCoverage = widget.session.isFacultyTba ? false : _openForCoverage;
      accentColor = targetStatus == 'cancelled'
          ? AppTokens.danger
          : AppTokens.warn;
      confirmLabel = targetStatus == 'cancelled'
          ? 'Confirm Cancellation'
          : 'Mark Rescheduling Pending';
    } else if (_mode == _FacultyActionMode.reschedule) {
      if (DateTimeUtils.timeOfDayToMinutes(_endTime) <=
          DateTimeUtils.timeOfDayToMinutes(_startTime)) {
        showKSnack(
          context,
          'End time must be after start time.',
          isError: true,
        );
        return;
      }
      if (!_slotActuallyChanged) {
        showKSnack(
          context,
          'Change the date, time, or room to reschedule this lecture.',
          isError: true,
        );
        return;
      }
      targetStatus = 'rescheduled';
      pDate = _selectedDate;
      pStart = DateTimeUtils.toSqlTime(_startTime);
      pEnd = DateTimeUtils.toSqlTime(_endTime);
      pRoomId = _selectedRoomId;
      scope = _canMakePermanent ? _changeScope : 'temporary';
      accentColor = AppTokens.info;
      confirmLabel = scope == 'permanent'
          ? 'Publish Permanent Change'
          : 'Confirm Reschedule';
    } else if (_mode == _FacultyActionMode.roomChange) {
      if (_selectedRoomId == widget.session.roomId) {
        showKSnack(
          context,
          'Select a different room to publish a room change.',
          isError: true,
        );
        return;
      }
      targetStatus = widget.session.isRescheduled ? 'rescheduled' : 'scheduled';
      pDate = widget.session.sessionDate;
      pStart = widget.session.preCoverageStartTime ?? widget.session.startTime;
      pEnd = widget.session.preCoverageEndTime ?? widget.session.endTime;
      pRoomId = _selectedRoomId;
      scope = _canMakePermanent ? _changeScope : 'temporary';
      accentColor = AppTokens.warn;
      confirmLabel = 'Confirm Room Change';
    } else {
      // Restore scheduled
      targetStatus = 'scheduled';
      pDate = widget.session.sessionDate;
      pStart = widget.session.startTime;
      pEnd = widget.session.endTime;
      pRoomId = widget.session.roomId;
      scope = 'temporary';
      accentColor = AppTokens.success;
      confirmLabel = 'Restore Lecture';
    }

    final newSlotText = _mode == _FacultyActionMode.cancelOrPending
        ? oldSlotText
        : '${DateTimeUtils.formatSlotSummary(pDate ?? widget.session.sessionDate, pStart ?? widget.session.startTime, pEnd ?? widget.session.endTime)} · ${newRoom?.displayLabel ?? oldRoom?.roomNumber ?? 'Room'}';

    final rows = <ConfirmationDetailRow>[
      ConfirmationDetailRow(
        label: 'Course & Batch',
        value:
            '${course?.code ?? ''} — ${course?.name ?? 'Lecture'} (${widget.session.batch == 'ALL' ? 'All Students' : 'Batch ${widget.session.batch}'})',
      ),
      ConfirmationDetailRow(
        label: 'New Status',
        value: AppTheme.statusStyleFor(targetStatus).label,
        highlightColor: accentColor,
      ),
      ConfirmationDetailRow(
        label: _mode == _FacultyActionMode.cancelOrPending
            ? 'Affected Slot'
            : 'Slot Comparison',
        strikethroughOldValue:
            _mode == _FacultyActionMode.cancelOrPending ||
                _mode == _FacultyActionMode.restoreScheduled
            ? null
            : oldSlotText,
        value: newSlotText,
      ),
      ConfirmationDetailRow(
        label: 'Change Scope',
        value: scope == 'permanent'
            ? 'Permanent (updates recurring weekly timetable & future sessions)'
            : 'Temporary (only this dated session)',
      ),
      if (_mode == _FacultyActionMode.cancelOrPending)
        ConfirmationDetailRow(
          label: 'Faculty Coverage',
          value: openCoverage
              ? 'Open for other faculty to opt in'
              : 'Not open for coverage',
        ),
      if (_reasonCtrl.text.trim().isNotEmpty)
        ConfirmationDetailRow(
          label: 'Reason / Note',
          value: _reasonCtrl.text.trim(),
        ),
    ];

    final coveringFac = _service.facultyById(widget.session.coveringFacultyId);
    final coveringCourse = _service.courseById(widget.session.coveringCourseId);
    final List<String> warnings = [
      if (widget.session.isCovered)
        'Active coverage by ${coveringFac?.displayLabel ?? 'another faculty'}'
            '${coveringCourse != null ? ' (${coveringCourse.code})' : ''} will be permanently removed and they will be notified.',
      if (scope == 'permanent') 'Permanent changes update the recurring weekly base timetable and automatically shift future untouched scheduled sessions.',
    ];

    final confirmed = await ConfirmActionDialog.show(
      context,
      title: 'Review & Publish Change',
      subtitle: 'Affected students, CRs, and faculty will be notified immediately. You can still Undo right after publishing.',
      rows: rows,
      confirmLabel: confirmLabel,
      confirmColor: accentColor,
      warningText: warnings.isNotEmpty ? warnings.join(' ') : null,
    );

    if (!confirmed || !mounted) return;

    setState(() => _submitting = true);
    try {
      await _service.updateLectureSession(
        sessionId: widget.session.id,
        status: targetStatus,
        sessionDate: pDate,
        startTime: pStart,
        endTime: pEnd,
        roomId: pRoomId,
        changeScope: scope,
        reason: _reasonCtrl.text,
        isOpenForCoverage: openCoverage,
      );
      if (scope == 'permanent') {
        await _service.refreshBaseTimetable();
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showKSnack(context, DateTimeUtils.prettifyError(e), isError: true);
    }
  }

  Widget _buildSmartFreeSlotsSection() {
    final standardDurations = <int>[60, 90, 120];
    final durations = <int>[
      ...standardDurations,
      if (!standardDurations.contains(_originalDurationMinutes))
        _originalDurationMinutes,
    ];

    return Container(
      padding: const EdgeInsets.all(AppTokens.s16),
      decoration: BoxDecoration(
        color: AppTokens.stone,
        borderRadius: BorderRadius.circular(AppTokens.rCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: AppTokens.goldDeep,
              ),
              const SizedBox(width: AppTokens.s8),
              const Expanded(
                child: Text('Smart Free Slots', style: AppTokens.label),
              ),
              if (!_loadingSmartSlots)
                IconButton(
                  tooltip: 'Refresh smart slots',
                  onPressed: _loadSmartSlots,
                  icon: const Icon(
                    Icons.refresh_rounded,
                    size: 18,
                    color: AppTokens.goldDeep,
                  ),
                ),
            ],
          ),
          const Text(
            'Conflict-free slots for cohort, instructor & room — freed cancellation windows shown first.',
            style: AppTokens.caption,
          ),
          const SizedBox(height: AppTokens.s12),

          KPillGroup<int>(
            items: durations,
            itemLabel: (mins) =>
                (!standardDurations.contains(mins) &&
                    mins == _originalDurationMinutes)
                ? 'Original (${DateTimeUtils.formatMinutesShort(mins)})'
                : DateTimeUtils.formatMinutesShort(mins),
            selectedValues: {_smartDurationMinutes},
            onToggle: _selectDurationChip,
          ),
          const SizedBox(height: AppTokens.s6),

          Wrap(
            spacing: AppTokens.s8,
            runSpacing: AppTokens.s4,
            children: [
              KPill(
                label: 'Include Sat',
                selected: _includeSaturday,
                showCheck: true,
                onTap: () {
                  setState(() => _includeSaturday = !_includeSaturday);
                  _loadSmartSlots();
                },
              ),
              KPill(
                label: 'Allow Lunch',
                selected: _allowLunch,
                showCheck: true,
                onTap: () {
                  setState(() => _allowLunch = !_allowLunch);
                  _loadSmartSlots();
                },
              ),
              KPill(
                label: _daysAhead >= 14 ? '14 days' : 'Show more · 14 days',
                selected: _daysAhead >= 14,
                icon: Icons.date_range_rounded,
                onTap: () {
                  setState(() {
                    if (_daysAhead < 14) {
                      _daysAhead = 14;
                      _maxPerDay = 5;
                    } else {
                      _daysAhead = 7;
                      _maxPerDay = 3;
                    }
                  });
                  _loadSmartSlots();
                },
              ),
            ],
          ),
          const SizedBox(height: AppTokens.s12),

          if (_loadingSmartSlots)
            const KSkeletonScope(
              child: Column(
                children: [
                  KSkeletonRow(),
                  SizedBox(height: AppTokens.s8),
                  KSkeletonRow(),
                ],
              ),
            )
          else if (_smartSlotsError != null)
            Container(
              padding: const EdgeInsets.all(AppTokens.s12),
              decoration: BoxDecoration(
                color: AppTokens.dangerWash,
                borderRadius: BorderRadius.circular(AppTokens.rInput),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _smartSlotsError!,
                      style: AppTokens.caption.copyWith(
                        color: AppTokens.danger,
                      ),
                    ),
                  ),
                  KButton.text(
                    label: 'Retry',
                    foregroundColor: AppTokens.danger,
                    onPressed: _loadSmartSlots,
                  ),
                ],
              ),
            )
          else if (_smartSlots.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(AppTokens.s12),
              decoration: BoxDecoration(
                color: AppTokens.surface,
                borderRadius: BorderRadius.circular(AppTokens.rInput),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'No conflict-free ${DateTimeUtils.formatMinutesShort(_smartDurationMinutes)} slots found in the next $_daysAhead days.',
                    style: AppTokens.meta.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppTokens.ink,
                    ),
                  ),
                  const SizedBox(height: AppTokens.s8),
                  Wrap(
                    spacing: AppTokens.s8,
                    runSpacing: AppTokens.s8,
                    children: [
                      if (_daysAhead < 14)
                        KButton.secondary(
                          label: 'Search next 14 days',
                          expand: false,
                          height: AppTokens.touchMin,
                          onPressed: () {
                            setState(() {
                              _daysAhead = 14;
                              _maxPerDay = 5;
                            });
                            _loadSmartSlots();
                          },
                        ),
                      if (!_includeSaturday)
                        KButton.secondary(
                          label: 'Include Saturday',
                          expand: false,
                          height: AppTokens.touchMin,
                          onPressed: () {
                            setState(() => _includeSaturday = true);
                            _loadSmartSlots();
                          },
                        ),
                    ],
                  ),
                ],
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 240),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _smartSlots.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppTokens.s8),
                itemBuilder: (_, idx) {
                  final slot = _smartSlots[idx];
                  final selected = _selectedSmartSlotKey == slot.slotKey;
                  return _RescheduleSmartSlotTile(
                    slot: slot,
                    selected: selected,
                    onTap: () => _applySmartSlot(slot),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  String _modeLabel(_FacultyActionMode mode) {
    switch (mode) {
      case _FacultyActionMode.cancelOrPending:
        return 'Cancel';
      case _FacultyActionMode.reschedule:
        return 'Move';
      case _FacultyActionMode.roomChange:
        return 'Room';
      case _FacultyActionMode.restoreScheduled:
        return 'Restore';
    }
  }

  @override
  Widget build(BuildContext context) {
    final course = _service.courseById(widget.session.courseId);
    final rooms = _service.rooms;
    final selectedRoomObj = _findRoom(rooms, _selectedRoomId);

    final modes = <_FacultyActionMode>[
      _FacultyActionMode.cancelOrPending,
      _FacultyActionMode.reschedule,
      _FacultyActionMode.roomChange,
      if (_canRestore) _FacultyActionMode.restoreScheduled,
    ];

    final coveringFac = _service.facultyById(widget.session.coveringFacultyId);
    final coveringCourse = _service.courseById(widget.session.coveringCourseId);
    final needsCoverageAck =
        widget.session.isCovered && !_acknowledgeOverwriteCoverage;
    final conflictBlocksSubmit =
        _needsConflictCheck &&
        (_checkingConflict ||
            _conflictResult == null ||
            _conflictResult!.hasConflict);

    final submitLabel = needsCoverageAck
        ? 'Confirm Coverage Overwrite Above'
        : (_needsConflictCheck && _checkingConflict)
        ? 'Checking Slot Conflicts…'
        : (_needsConflictCheck && (_conflictResult?.hasConflict ?? false))
        ? 'Resolve Slot Conflict First'
        : 'Review & Confirm Update';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenPadding,
            AppTokens.s8,
            AppTokens.s12,
            AppTokens.s8,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Update ${course?.code ?? 'Lecture'}',
                      style: AppTokens.emptyTitle,
                    ),
                    const SizedBox(height: AppTokens.s4),
                    Text(
                      '${course?.name ?? ''} · ${DateTimeUtils.formatSlotSummary(widget.session.sessionDate, widget.session.startTime, widget.session.endTime)}',
                      style: AppTokens.tabular(AppTokens.meta),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(false),
                icon: const Icon(Icons.close_rounded, color: AppTokens.inkSoft),
              ),
            ],
          ),
        ),
        const Divider(height: 1),

        // Scrollable form body
        Flexible(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenPadding,
              AppTokens.s16,
              AppTokens.screenPadding,
              AppTokens.s20,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.session.isCovered) ...[
                  // Audit C2: Prominent warning & mandatory acknowledgment before overwriting active coverage
                  Container(
                    padding: const EdgeInsets.all(AppTokens.s12),
                    decoration: BoxDecoration(
                      color: AppTokens.warnWash,
                      borderRadius: BorderRadius.circular(AppTokens.rInput),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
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
                                'This slot is currently covered by ${coveringFac?.displayLabel ?? 'another faculty'}'
                                '${coveringCourse != null ? ' (${coveringCourse.code} · ${coveringCourse.name})' : ''}. '
                                'Publishing an update will remove their active coverage.',
                                style: AppTokens.caption.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppTokens.warn,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppTokens.s6),
                        CheckboxListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _acknowledgeOverwriteCoverage,
                          onChanged: (v) => setState(
                            () => _acknowledgeOverwriteCoverage = v ?? false,
                          ),
                          title: Text(
                            "I understand this will cancel the covering faculty's session",
                            style: AppTokens.caption.copyWith(
                              fontWeight: FontWeight.w700,
                              color: AppTokens.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppTokens.s16),
                ],

                // Action mode selector (KPillGroup — 360px safe)
                KPillGroup<_FacultyActionMode>(
                  items: modes,
                  itemLabel: _modeLabel,
                  selectedValues: {_mode},
                  onToggle: (next) {
                    setState(() {
                      _mode = next;
                      _conflictResult = null;
                      _conflictError = null;
                      if (_mode == _FacultyActionMode.cancelOrPending ||
                          _mode == _FacultyActionMode.restoreScheduled) {
                        _changeScope = 'temporary';
                      }
                    });
                    if (_mode == _FacultyActionMode.reschedule) {
                      _loadSmartSlots();
                    }
                    if (_needsConflictCheck) {
                      _runConflictCheck();
                    }
                  },
                ),
                const SizedBox(height: AppTokens.s16),

                // Mode 1: Cancel / Pending
                if (_mode == _FacultyActionMode.cancelOrPending) ...[
                  const Text('Status to Publish', style: AppTokens.label),
                  const SizedBox(height: AppTokens.s8),
                  KSegmented<String>(
                    options: const [
                      KSegmentOption(value: 'cancelled', label: 'Cancelled'),
                      KSegmentOption(
                        value: 'rescheduling_pending',
                        label: 'Pending',
                      ),
                    ],
                    value: _cancelStatus,
                    onChanged: (val) => setState(() => _cancelStatus = val),
                  ),
                  const SizedBox(height: AppTokens.s12),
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
                        'Open for faculty coverage',
                        style: AppTokens.label,
                      ),
                      subtitle: Text(
                        widget.session.isFacultyTba
                            ? 'Unavailable for TBA sessions — assign a faculty member first.'
                            : 'Allows another faculty member to volunteer to cover this slot.',
                        style: AppTokens.caption,
                      ),
                      value: widget.session.isFacultyTba
                          ? false
                          : _openForCoverage,
                      onChanged: widget.session.isFacultyTba
                          ? null
                          : (v) => setState(() => _openForCoverage = v),
                    ),
                  ),
                ],

                // Mode 2: Reschedule Slot
                if (_mode == _FacultyActionMode.reschedule) ...[
                  _buildSmartFreeSlotsSection(),
                  const SizedBox(height: AppTokens.s16),
                  const Text('Selected / Manual Slot', style: AppTokens.label),
                  const SizedBox(height: AppTokens.s8),
                  _ReschedulePickerField(
                    icon: Icons.calendar_today_rounded,
                    valueText: DateTimeUtils.formatCampusDate(_selectedDate),
                    onTap: _pickDate,
                  ),
                  const SizedBox(height: AppTokens.s12),
                  Row(
                    children: [
                      Expanded(
                        child: _ReschedulePickerField(
                          label: 'Start',
                          icon: Icons.schedule_rounded,
                          valueText: DateTimeUtils.formatTimeOfDay(_startTime),
                          onTap: () => _pickTime(isStart: true),
                        ),
                      ),
                      const SizedBox(width: AppTokens.s12),
                      Expanded(
                        child: _ReschedulePickerField(
                          label: 'End',
                          icon: Icons.schedule_rounded,
                          valueText: DateTimeUtils.formatTimeOfDay(_endTime),
                          onTap: () => _pickTime(isStart: false),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.s16),
                ],

                // Room selector & Scope for Reschedule or Room Change
                if (_mode == _FacultyActionMode.reschedule ||
                    _mode == _FacultyActionMode.roomChange) ...[
                  KSelectField<Room>(
                    label: 'Classroom / Lab',
                    sheetTitle: 'Select Classroom or Lab',
                    items: rooms,
                    value: selectedRoomObj,
                    prefixIcon: const Icon(
                      Icons.meeting_room_outlined,
                      size: 20,
                      color: AppTokens.inkSoft,
                    ),
                    itemLabel: (r) => '${r.displayLabel} · Cap ${r.capacity}',
                    itemSubtitle: (r) => r.building,
                    onChanged: (room) {
                      if (room == null) return;
                      setState(() => _selectedRoomId = room.id);
                      _runConflictCheck();
                    },
                  ),
                  const SizedBox(height: AppTokens.s16),
                  const Text('Change Scope', style: AppTokens.label),
                  const SizedBox(height: AppTokens.s8),
                  if (_canMakePermanent)
                    KSegmented<String>(
                      options: const [
                        KSegmentOption(value: 'temporary', label: 'Temporary'),
                        KSegmentOption(value: 'permanent', label: 'Permanent'),
                      ],
                      value: _changeScope,
                      onChanged: (val) => setState(() => _changeScope = val),
                    )
                  else ...[
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: KStatusPill(
                        label: 'Temporary (This date only)',
                        tone: KStatusTone.neutral,
                      ),
                    ),
                    const SizedBox(height: AppTokens.s6),
                    Text(
                      widget.session.baseTimetableId == null
                          ? 'Permanent updates require a lecture linked to the recurring weekly timetable.'
                          : 'Only the primary assigned faculty or admin can make permanent timetable changes.',
                      style: AppTokens.caption,
                    ),
                  ],
                ],

                // Mode 4: Restore Scheduled info
                if (_mode == _FacultyActionMode.restoreScheduled) ...[
                  Container(
                    padding: const EdgeInsets.all(AppTokens.s16),
                    decoration: BoxDecoration(
                      color: AppTokens.successWash,
                      borderRadius: BorderRadius.circular(AppTokens.rInput),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.restore_rounded,
                          size: 20,
                          color: AppTokens.success,
                        ),
                        const SizedBox(width: AppTokens.s12),
                        Expanded(
                          child: Text(
                            'Restores this session to Scheduled at its current date, time, and room (conflict-checked below).',
                            style: AppTokens.meta.copyWith(
                              color: AppTokens.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Live Conflict Check Banner
                if (_needsConflictCheck) ...[
                  const SizedBox(height: AppTokens.s16),
                  _ConflictCheckBanner(
                    checking: _checkingConflict,
                    error: _conflictError,
                    result: _conflictResult,
                    selectedRoomId: _selectedRoomId,
                    onRefresh: _runConflictCheck,
                    onSelectRoom: _mode == _FacultyActionMode.restoreScheduled
                        ? null
                        : (roomId) {
                            setState(() => _selectedRoomId = roomId);
                            _runConflictCheck();
                          },
                  ),
                ],

                const SizedBox(height: AppTokens.s16),
                KField(
                  controller: _reasonCtrl,
                  label: 'Reason / Note (optional)',
                  hintText: 'e.g., Faculty travel, lab equipment maintenance, exam prep',
                  maxLines: 2,
                  textInputAction: TextInputAction.done,
                ),
              ],
            ),
          ),
        ),

        // Sticky bottom action bar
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
          child: KButton.primary(
            icon: Icons.fact_check_outlined,
            label: submitLabel,
            loading: _submitting,
            onPressed: (_submitting || conflictBlocksSubmit || needsCoverageAck)
                ? null
                : _confirmAndSubmit,
          ),
        ),
      ],
    );
  }
}

class _RescheduleSmartSlotTile extends StatelessWidget {
  const _RescheduleSmartSlotTile({
    required this.slot,
    required this.selected,
    required this.onTap,
  });

  final AvailableSlot slot;
  final bool selected;
  final VoidCallback onTap;

  KStatusPill _sourcePill() {
    switch (slot.slotSource) {
      case 'freed_by_cancellation':
        return const KStatusPill(
          label: 'Freed Slot',
          icon: Icons.bolt_rounded,
          tone: KStatusTone.success,
        );
      case 'saturday_makeup':
        return const KStatusPill(
          label: 'Sat Make-up',
          icon: Icons.weekend_outlined,
          tone: KStatusTone.warn,
        );
      default:
        return const KStatusPill(
          label: 'Open Gap',
          icon: Icons.schedule_rounded,
          tone: KStatusTone.info,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppTokens.goldWash : AppTokens.surface,
      borderRadius: BorderRadius.circular(AppTokens.rInput),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: AppTokens.splashGold,
        highlightColor: Colors.transparent,
        child: Container(
          padding: const EdgeInsets.all(AppTokens.s12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppTokens.rInput),
            border: selected
                ? Border.all(
                    color: AppTokens.goldDeep,
                    width: AppTokens.focusBorderWidth,
                  )
                : null,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppTokens.s6,
                      runSpacing: AppTokens.s4,
                      children: [
                        _sourcePill(),
                        KStatusPill(
                          label: slot.recommendedRoomDisplay,
                          icon: slot.recommendedRoomIsLab
                              ? Icons.computer_rounded
                              : Icons.meeting_room_outlined,
                          tone: KStatusTone.neutral,
                        ),
                      ],
                    ),
                    const SizedBox(height: AppTokens.s6),
                    Text(
                      DateTimeUtils.formatSlotSummary(
                        slot.slotDate,
                        slot.startTime,
                        slot.endTime,
                      ),
                      style: AppTokens.tabular(AppTokens.label),
                    ),
                    if (slot.slotLabel.trim().isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        slot.slotLabel,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTokens.caption,
                      ),
                    ],
                  ],
                ),
              ),
              if (selected) ...[
                const SizedBox(width: AppTokens.s8),
                const Icon(
                  Icons.check_circle_rounded,
                  size: 22,
                  color: AppTokens.goldDeep,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ReschedulePickerField extends StatelessWidget {
  const _ReschedulePickerField({
    this.label,
    required this.icon,
    required this.valueText,
    required this.onTap,
  });

  final String? label;
  final IconData icon;
  final String valueText;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (label != null) ...[
          Text(label!, style: AppTokens.label),
          const SizedBox(height: AppTokens.s6),
        ],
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

class _ConflictCheckBanner extends StatelessWidget {
  const _ConflictCheckBanner({
    required this.checking,
    required this.error,
    required this.result,
    required this.selectedRoomId,
    required this.onRefresh,
    required this.onSelectRoom,
  });

  final bool checking;
  final String? error;
  final SlotConflictResult? result;
  final String selectedRoomId;
  final VoidCallback onRefresh;
  final ValueChanged<String>? onSelectRoom;

  @override
  Widget build(BuildContext context) {
    if (checking) {
      return Container(
        padding: const EdgeInsets.all(AppTokens.s12),
        decoration: BoxDecoration(
          color: AppTokens.stone,
          borderRadius: BorderRadius.circular(AppTokens.rInput),
        ),
        child: const KSkeletonScope(
          child: Row(
            children: [
              KSkeleton(height: 18, circle: true),
              SizedBox(width: AppTokens.s12),
              Expanded(child: KSkeleton(height: 14)),
            ],
          ),
        ),
      );
    }

    if (error != null) {
      return Container(
        padding: const EdgeInsets.all(AppTokens.s12),
        decoration: BoxDecoration(
          color: AppTokens.dangerWash,
          borderRadius: BorderRadius.circular(AppTokens.rInput),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              size: 18,
              color: AppTokens.danger,
            ),
            const SizedBox(width: AppTokens.s8),
            Expanded(
              child: Text(
                error!,
                style: AppTokens.caption.copyWith(color: AppTokens.danger),
              ),
            ),
            KButton.text(
              label: 'Retry',
              foregroundColor: AppTokens.danger,
              onPressed: onRefresh,
            ),
          ],
        ),
      );
    }

    if (result == null) {
      return KButton.secondary(
        icon: Icons.verified_user_outlined,
        label: 'Check Slot Conflicts',
        onPressed: onRefresh,
      );
    }

    final hasConflict = result!.hasConflict;
    final bg = hasConflict ? AppTokens.dangerWash : AppTokens.successWash;
    final fg = hasConflict ? AppTokens.danger : AppTokens.success;

    return Container(
      padding: const EdgeInsets.all(AppTokens.s16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppTokens.rInput),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                hasConflict
                    ? Icons.error_outline_rounded
                    : Icons.check_circle_outline_rounded,
                size: 18,
                color: fg,
              ),
              const SizedBox(width: AppTokens.s8),
              Expanded(
                child: Text(
                  hasConflict
                      ? 'Slot conflict detected'
                      : 'No conflicts — slot is clear!',
                  style: AppTokens.label.copyWith(color: fg),
                ),
              ),
              IconButton(
                tooltip: 'Re-check conflicts',
                onPressed: onRefresh,
                icon: Icon(Icons.refresh_rounded, size: 18, color: fg),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.s6),
          Wrap(
            spacing: AppTokens.s6,
            runSpacing: AppTokens.s6,
            children: [
              _ConflictPill(label: 'Cohort', conflict: result!.cohortConflict),
              _ConflictPill(
                label: 'Faculty',
                conflict: result!.facultyConflict,
              ),
              _ConflictPill(label: 'Room', conflict: result!.roomConflict),
            ],
          ),
          if (result!.suggestedRooms.isNotEmpty && onSelectRoom != null) ...[
            const SizedBox(height: AppTokens.s12),
            const Text(
              'Free rooms for this slot (tap to select):',
              style: AppTokens.caption,
            ),
            const SizedBox(height: AppTokens.s8),
            Wrap(
              spacing: AppTokens.s6,
              runSpacing: AppTokens.s4,
              children: result!.suggestedRooms.map((r) {
                return KPill(
                  label: r.isLab ? '${r.roomNumber} (Lab)' : r.roomNumber,
                  icon: r.isLab
                      ? Icons.computer_rounded
                      : Icons.meeting_room_outlined,
                  selected: r.id == selectedRoomId,
                  onTap: () => onSelectRoom!(r.id),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }
}

class _ConflictPill extends StatelessWidget {
  const _ConflictPill({required this.label, required this.conflict});

  final String label;
  final bool conflict;

  @override
  Widget build(BuildContext context) {
    return KStatusPill(
      label: conflict ? '$label Conflict' : '$label Free',
      icon: conflict ? Icons.close_rounded : Icons.check_rounded,
      tone: conflict ? KStatusTone.danger : KStatusTone.success,
    );
  }
}
