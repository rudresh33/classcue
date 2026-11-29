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

class _EditablePollOption {
  _EditablePollOption({
    required this.date,
    required this.startTime,
    required this.endTime,
    required this.roomId,
    this.verifiedBySmartFinder = false,
    this.sourceLabel,
  });

  DateTime date;
  TimeOfDay startTime;
  TimeOfDay endTime;
  String? roomId;
  bool verifiedBySmartFinder;
  String? sourceLabel;
  SlotConflictResult? conflict;
  bool checking = false;
  String? error;

  String get slotKey =>
      '${DateTimeUtils.toSqlDate(date)}|${DateTimeUtils.toSqlTime(startTime)}|${DateTimeUtils.toSqlTime(endTime)}';
}

/// Modal Bottom Sheet for CR / Faculty / Admin to open a new reschedule poll
/// powered by `get_available_slots` for 1-tap conflict-free option picking,
/// plus a collapsible manual slot builder validated via `check_slot_conflicts`.
class CreatePollSheet extends StatefulWidget {
  const CreatePollSheet({super.key, this.initialSession});

  final LectureSession? initialSession;

  static Future<bool> show(
    BuildContext context, {
    LectureSession? initialSession,
  }) async {
    final result = await showKSheet<bool>(
      context: context,
      maxHeightFactor: 0.92,
      scrollable: false,
      contentPadding: EdgeInsets.zero,
      builder: (_) => CreatePollSheet(initialSession: initialSession),
    );
    return result == true;
  }

  @override
  State<CreatePollSheet> createState() => _CreatePollSheetState();
}

class _CreatePollSheetState extends State<CreatePollSheet> {
  List<LectureSession> _eligibleSessions = [];
  LectureSession? _selectedSession;
  bool _loadingSessions = true;
  bool _submitting = false;

  late DateTime _closesAtIstDate;
  late TimeOfDay _closesAtIstTime;

  final List<_EditablePollOption> _options = [];

  // Smart Free-Slot Picker state
  List<AvailableSlot> _smartSlots = [];
  bool _loadingSmartSlots = false;
  String? _smartSlotsError;
  int _smartDurationMinutes = 120;
  bool _includeSaturday = true;
  bool _allowLunch = false;
  int _daysAhead = 7;
  int _maxPerDay = 3;

  // Collapsible manual custom slot builder
  bool _showManualBuilder = false;
  late DateTime _manualDate;
  TimeOfDay _manualStart = const TimeOfDay(hour: 10, minute: 30);
  TimeOfDay _manualEnd = const TimeOfDay(hour: 12, minute: 30);
  String? _manualRoomId;
  SlotConflictResult? _manualConflict;
  bool _checkingManual = false;
  String? _manualError;

  SupabaseService get _service => context.read<AuthProvider>().service;
  UserProfile get _profile => context.read<AuthProvider>().profile!;

  int get _originalDurationMinutes =>
      (_selectedSession?.baselineDurationMinutes ?? 120).clamp(30, 240);

  @override
  void initState() {
    super.initState();
    final defaultCloseIst = DateTimeUtils.nowIst().add(
      AppMotion.pollDefaultCloseOffset,
    );
    _closesAtIstDate = DateTime(
      defaultCloseIst.year,
      defaultCloseIst.month,
      defaultCloseIst.day,
    );
    _closesAtIstTime = TimeOfDay(
      hour: defaultCloseIst.hour,
      minute: (defaultCloseIst.minute ~/ 15) * 15,
    );
    _manualDate = DateTimeUtils.todayIst().add(AppMotion.oneDay);

    if (widget.initialSession != null) {
      _selectedSession = widget.initialSession;
      _eligibleSessions = [widget.initialSession!];
      _loadingSessions = false;
      _onSessionSelected(widget.initialSession!);
    } else {
      _loadEligibleSessions();
    }
  }

  Future<void> _loadEligibleSessions() async {
    try {
      final today = DateTimeUtils.todayIst();
      final nowUtc = DateTime.now().toUtc();
      final sessions = await _service.fetchSessionsInRange(
        startDate: today,
        endDate: today.add(AppMotion.threeWeeks),
      );
      final filtered = sessions.where((s) {
        // Audit C5: exclude covered sessions and already-ended today slots
        if (s.isCovered) return false;
        if (!s.endUtc.isAfter(nowUtc)) return false;
        if (_profile.isAdmin || _profile.isCr) return true;
        if (_profile.isFaculty) {
          return s.facultyId != null && s.facultyId == _profile.id;
        }
        return false;
      }).toList();

      if (!mounted) return;
      setState(() {
        _eligibleSessions = filtered;
        _selectedSession = filtered.isNotEmpty ? filtered.first : null;
        _loadingSessions = false;
      });
      if (_selectedSession != null) {
        _onSessionSelected(_selectedSession!);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingSessions = false);
      showKSnack(context, DateTimeUtils.prettifyError(e), isError: true);
    }
  }

  void _onSessionSelected(LectureSession session) {
    final today = DateTimeUtils.todayIst();
    final baseDate = session.sessionDate.isBefore(today)
        ? today
        : session.sessionDate;
    var nextDay = baseDate.add(AppMotion.oneDay);
    if (nextDay.weekday == DateTime.sunday) {
      nextDay = nextDay.add(AppMotion.oneDay);
    }

    final baseStart = session.preCoverageStartTime ?? session.startTime;
    final baseEnd = session.preCoverageEndTime ?? session.endTime;

    setState(() {
      _selectedSession = session;
      _options.clear();
      _smartDurationMinutes = session.baselineDurationMinutes.clamp(30, 240);
      _daysAhead = 7;
      _maxPerDay = 3;
      _manualDate = nextDay;
      _manualStart = DateTimeUtils.parseSqlTime(baseStart);
      _manualEnd = DateTimeUtils.parseSqlTime(baseEnd);
      _manualRoomId = session.roomId;
      _manualConflict = null;
      _manualError = null;
    });
    _loadSmartSlots();
  }

  Future<void> _loadSmartSlots() async {
    final session = _selectedSession;
    if (session == null) return;

    setState(() {
      _loadingSmartSlots = true;
      _smartSlotsError = null;
    });

    try {
      final slots = await _service.getAvailableSlots(
        sessionId: session.id,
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

  bool _isSlotAlreadyAdded(AvailableSlot slot) {
    return _options.any((o) => o.slotKey == slot.slotKey);
  }

  void _addSmartSlot(AvailableSlot slot) {
    if (_options.length >= 4 || _isSlotAlreadyAdded(slot)) return;
    HapticFeedback.selectionClick();
    setState(() {
      _options.add(
        _EditablePollOption(
          date: slot.slotDate,
          startTime: DateTimeUtils.parseSqlTime(slot.startTime),
          endTime: DateTimeUtils.parseSqlTime(slot.endTime),
          roomId: slot.recommendedRoomId,
          verifiedBySmartFinder: true,
          sourceLabel: slot.slotLabel,
        ),
      );
    });
  }

  Future<void> _checkManualSlotConflict() async {
    final session = _selectedSession;
    if (session == null) return;
    if (DateTimeUtils.timeOfDayToMinutes(_manualEnd) <=
        DateTimeUtils.timeOfDayToMinutes(_manualStart)) {
      setState(() {
        _manualConflict = null;
        _manualError = 'End time must be after start time.';
      });
      return;
    }

    setState(() {
      _checkingManual = true;
      _manualError = null;
    });

    try {
      // Anti-probing rules: Faculty -> auth.uid(), CR -> session.facultyId
      final facultyId = _profile.isFaculty ? _profile.id : session.facultyId;
      final res = await _service.checkSlotConflicts(
        courseId: session.courseId,
        sessionDate: _manualDate,
        startTime: DateTimeUtils.toSqlTime(_manualStart),
        endTime: DateTimeUtils.toSqlTime(_manualEnd),
        roomId: _manualRoomId,
        facultyId: facultyId,
        batch: session.batch,
        excludeSessionId: session.id,
      );
      if (!mounted) return;
      setState(() {
        _manualConflict = res;
        _checkingManual = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _manualConflict = null;
        _manualError = DateTimeUtils.prettifyError(e);
        _checkingManual = false;
      });
    }
  }

  void _addManualOption() {
    if (_options.length >= 4) {
      showKSnack(context, 'Maximum 4 options allowed per poll.', isError: true);
      return;
    }
    if (DateTimeUtils.timeOfDayToMinutes(_manualEnd) <=
        DateTimeUtils.timeOfDayToMinutes(_manualStart)) {
      showKSnack(context, 'End time must be after start time.', isError: true);
      return;
    }
    final todayIst = DateTimeUtils.todayIst();
    if (_manualDate.isBefore(todayIst)) {
      showKSnack(
        context,
        'Proposed date cannot be in the past (IST).',
        isError: true,
      );
      return;
    }
    final newOpt = _EditablePollOption(
      date: _manualDate,
      startTime: _manualStart,
      endTime: _manualEnd,
      roomId: _manualRoomId,
      verifiedBySmartFinder: false,
    )..conflict = _manualConflict;

    if (_options.any((o) => o.slotKey == newOpt.slotKey)) {
      showKSnack(
        context,
        'This exact date and time window is already in your options.',
        isError: true,
      );
      return;
    }

    setState(() {
      _options.add(newOpt);
      _showManualBuilder = false;
    });
    if (newOpt.conflict == null) {
      _checkOptionConflict(_options.length - 1);
    }
  }

  Future<void> _checkOptionConflict(int index) async {
    final session = _selectedSession;
    if (session == null || index < 0 || index >= _options.length) return;
    final opt = _options[index];

    if (DateTimeUtils.timeOfDayToMinutes(opt.endTime) <=
        DateTimeUtils.timeOfDayToMinutes(opt.startTime)) {
      setState(() {
        opt.conflict = null;
        opt.error = 'End time must be after start time.';
      });
      return;
    }

    setState(() {
      opt.checking = true;
      opt.error = null;
    });

    try {
      final facultyId = _profile.isFaculty ? _profile.id : session.facultyId;
      final res = await _service.checkSlotConflicts(
        courseId: session.courseId,
        sessionDate: opt.date,
        startTime: DateTimeUtils.toSqlTime(opt.startTime),
        endTime: DateTimeUtils.toSqlTime(opt.endTime),
        roomId: opt.roomId,
        facultyId: facultyId,
        batch: session.batch,
        excludeSessionId: session.id,
      );
      if (!mounted) return;
      setState(() {
        opt.conflict = res;
        opt.checking = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        opt.conflict = null;
        opt.error = DateTimeUtils.prettifyError(e);
        opt.checking = false;
      });
    }
  }

  void _removeOption(int index) {
    HapticFeedback.selectionClick();
    setState(() => _options.removeAt(index));
  }

  bool get _hasConflictedOption =>
      _options.any((o) => o.conflict?.hasConflict == true || o.error != null);

  bool get _isCheckingAnyOption => _options.any((o) => o.checking);

  Room? _findRoom(List<Room> rooms, String? id) {
    for (final r in rooms) {
      if (r.id == id) return r;
    }
    return null;
  }

  Future<void> _submit() async {
    final session = _selectedSession;
    if (session == null) return;

    if (_options.length < 2) {
      showKSnack(
        context,
        'Add at least 2 proposed slots before publishing the poll.',
        isError: true,
      );
      return;
    }

    if (_isCheckingAnyOption) {
      showKSnack(
        context,
        'Wait for conflict verification to finish on all options.',
        isError: true,
      );
      return;
    }

    if (_hasConflictedOption) {
      showKSnack(
        context,
        'Remove or fix conflicted option(s) before publishing the poll.',
        isError: true,
      );
      return;
    }

    final todayIst = DateTimeUtils.todayIst();
    for (int i = 0; i < _options.length; i++) {
      final opt = _options[i];
      if (opt.date.isBefore(todayIst)) {
        showKSnack(
          context,
          'Option ${i + 1} date cannot be in the past (IST).',
          isError: true,
        );
        return;
      }
      if (DateTimeUtils.timeOfDayToMinutes(opt.endTime) <=
          DateTimeUtils.timeOfDayToMinutes(opt.startTime)) {
        showKSnack(
          context,
          'Option ${i + 1}: end time must be after start time.',
          isError: true,
        );
        return;
      }
    }

    final closesAtUtc = DateTimeUtils.istWallToUtc(
      DateTime(
        _closesAtIstDate.year,
        _closesAtIstDate.month,
        _closesAtIstDate.day,
        _closesAtIstTime.hour,
        _closesAtIstTime.minute,
      ),
    );
    if (!closesAtUtc.isAfter(DateTime.now().toUtc())) {
      showKSnack(
        context,
        'Poll closing time must be in the future (IST).',
        isError: true,
      );
      return;
    }

    setState(() => _submitting = true);
    try {
      await _service.createPollWithOptions(
        lectureSessionId: session.id,
        closesAtUtc: closesAtUtc,
        options: _options
            .map(
              (o) => PollOptionDraft(
                proposedDate: o.date,
                proposedStartTime: DateTimeUtils.toSqlTime(o.startTime),
                proposedEndTime: DateTimeUtils.toSqlTime(o.endTime),
                proposedRoomId: o.roomId,
              ),
            )
            .toList(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      showKSnack(context, DateTimeUtils.prettifyError(e), isError: true);
    }
  }

  Widget _buildSmartSlotPicker() {
    final standardDurations = <int>[60, 90, 120];
    final durations = <int>[
      ...standardDurations,
      if (!standardDurations.contains(_originalDurationMinutes))
        _originalDurationMinutes,
    ];
    final atMax = _options.length >= 4;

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
                child: Text(
                  'Conflict-Free Suggested Slots',
                  style: AppTokens.label,
                ),
              ),
              if (!_loadingSmartSlots)
                IconButton(
                  tooltip: 'Refresh suggestions',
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
            'Tap "+ Add" to include up to 4 verified conflict-free slots in the poll.',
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
            onToggle: (mins) {
              setState(() => _smartDurationMinutes = mins);
              _loadSmartSlots();
            },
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
                label: _daysAhead >= 14 ? '14 days' : 'Search 14 days',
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
              constraints: const BoxConstraints(maxHeight: 260),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _smartSlots.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(height: AppTokens.s8),
                itemBuilder: (_, idx) {
                  final slot = _smartSlots[idx];
                  final added = _isSlotAlreadyAdded(slot);
                  return _PollSuggestionTile(
                    slot: slot,
                    added: added,
                    disabled: !added && atMax,
                    onAdd: () => _addSmartSlot(slot),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildManualCustomBuilder(List<Room> rooms) {
    final today = DateTimeUtils.todayIst();
    final manualRoomObj = _findRoom(rooms, _manualRoomId);

    return Container(
      decoration: BoxDecoration(
        color: AppTokens.surface,
        borderRadius: BorderRadius.circular(AppTokens.rCard),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _showManualBuilder = !_showManualBuilder);
              if (_showManualBuilder) {
                _checkManualSlotConflict();
              }
            },
            splashColor: AppTokens.splashGold,
            highlightColor: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.all(AppTokens.s16),
              child: Row(
                children: [
                  const Icon(
                    Icons.tune_rounded,
                    size: 18,
                    color: AppTokens.goldDeep,
                  ),
                  const SizedBox(width: AppTokens.s12),
                  const Expanded(
                    child: Text(
                      'Add custom slot manually',
                      style: AppTokens.label,
                    ),
                  ),
                  AnimatedRotation(
                    turns: _showManualBuilder ? 0.5 : 0,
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
            child: _showManualBuilder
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
                        _PickerTriggerField(
                          label: 'Date',
                          icon: Icons.calendar_today_rounded,
                          valueText: DateTimeUtils.formatCampusDate(
                            _manualDate,
                          ),
                          onTap: () async {
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _manualDate.isBefore(today)
                                  ? today
                                  : _manualDate,
                              firstDate: today,
                              lastDate: today.add(AppMotion.rescheduleHorizon),
                            );
                            if (picked != null) {
                              setState(() => _manualDate = picked);
                              _checkManualSlotConflict();
                            }
                          },
                        ),
                        const SizedBox(height: AppTokens.s12),
                        Row(
                          children: [
                            Expanded(
                              child: _PickerTriggerField(
                                label: 'Start',
                                icon: Icons.schedule_rounded,
                                valueText: DateTimeUtils.formatTimeOfDay(
                                  _manualStart,
                                ),
                                onTap: () async {
                                  final picked = await showTimePicker(
                                    context: context,
                                    initialTime: _manualStart,
                                  );
                                  if (picked != null) {
                                    setState(() => _manualStart = picked);
                                    _checkManualSlotConflict();
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: AppTokens.s12),
                            Expanded(
                              child: _PickerTriggerField(
                                label: 'End',
                                icon: Icons.schedule_rounded,
                                valueText: DateTimeUtils.formatTimeOfDay(
                                  _manualEnd,
                                ),
                                onTap: () async {
                                  final picked = await showTimePicker(
                                    context: context,
                                    initialTime: _manualEnd,
                                  );
                                  if (picked != null) {
                                    setState(() => _manualEnd = picked);
                                    _checkManualSlotConflict();
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppTokens.s12),
                        KSelectField<Room>(
                          label: 'Proposed Room',
                          sheetTitle: 'Select Proposed Room',
                          items: rooms,
                          value: manualRoomObj,
                          itemLabel: (r) => r.displayLabel,
                          itemSubtitle: (r) =>
                              '${r.building} · Cap ${r.capacity}',
                          onChanged: (room) {
                            setState(() => _manualRoomId = room?.id);
                            _checkManualSlotConflict();
                          },
                        ),
                        const SizedBox(height: AppTokens.s12),
                        if (_checkingManual)
                          const KSkeleton(height: 28, width: 160)
                        else if (_manualError != null)
                          Text(
                            _manualError!,
                            style: AppTokens.caption.copyWith(
                              color: AppTokens.danger,
                            ),
                          )
                        else if (_manualConflict != null) ...[
                          Wrap(
                            spacing: AppTokens.s6,
                            runSpacing: AppTokens.s6,
                            children: [
                              KStatusPill(
                                label: _manualConflict!.hasConflict
                                    ? 'Conflict Detected'
                                    : 'Slot Clear',
                                icon: _manualConflict!.hasConflict
                                    ? Icons.warning_amber_rounded
                                    : Icons.check_circle_outline_rounded,
                                tone: _manualConflict!.hasConflict
                                    ? KStatusTone.danger
                                    : KStatusTone.success,
                              ),
                              if (_manualConflict!.cohortConflict)
                                const KStatusPill(
                                  label: 'Cohort busy',
                                  tone: KStatusTone.danger,
                                ),
                              if (_manualConflict!.facultyConflict)
                                const KStatusPill(
                                  label: 'Faculty busy',
                                  tone: KStatusTone.danger,
                                ),
                              if (_manualConflict!.roomConflict)
                                const KStatusPill(
                                  label: 'Room busy',
                                  tone: KStatusTone.danger,
                                ),
                            ],
                          ),
                          if (_manualConflict!.roomConflict &&
                              _manualConflict!.suggestedRooms.isNotEmpty) ...[
                            const SizedBox(height: AppTokens.s8),
                            KPillGroup<SuggestedRoom>(
                              items: _manualConflict!.suggestedRooms
                                  .take(4)
                                  .toList(),
                              itemLabel: (r) => 'Use ${r.roomNumber}',
                              selectedValues: const {},
                              onToggle: (r) {
                                setState(() => _manualRoomId = r.id);
                                _checkManualSlotConflict();
                              },
                            ),
                          ],
                        ],
                        const SizedBox(height: AppTokens.s12),
                        KButton.secondary(
                          icon: Icons.add_rounded,
                          label: 'Add Custom Slot to Poll',
                          onPressed: _options.length >= 4
                              ? null
                              : _addManualOption,
                        ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rooms = _service.rooms;
    final publishDisabled =
        _loadingSessions ||
        _eligibleSessions.isEmpty ||
        _submitting ||
        _options.length < 2 ||
        _hasConflictedOption ||
        _isCheckingAnyOption;

    final publishLabel = _options.length < 2
        ? 'Select at Least 2 Slots to Publish'
        : _isCheckingAnyOption
        ? 'Verifying Slot Conflicts…'
        : _hasConflictedOption
        ? 'Resolve Option Conflict First'
        : 'Publish Reschedule Poll (${_options.length} Options)';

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
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Create Reschedule Poll', style: AppTokens.emptyTitle),
                    SizedBox(height: AppTokens.s4),
                    Text(
                      'Pick 2–4 conflict-free replacement slots. Students vote anonymously; assigned faculty confirms the winning slot.',
                      style: AppTokens.meta,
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
                if (_loadingSessions)
                  const KSkeletonScope(
                    child: Column(
                      children: [
                        KSkeleton(
                          height: AppTokens.inputHeight,
                          radius: AppTokens.rInput,
                        ),
                        SizedBox(height: AppTokens.s12),
                        KSkeletonCard(),
                      ],
                    ),
                  )
                else if (_eligibleSessions.isEmpty)
                  const EmptyStateView(
                    icon: Icons.event_busy_outlined,
                    title: 'No upcoming sessions found',
                    subtitle: 'There are no upcoming lecture sessions in the next 3 weeks eligible for a reschedule poll.',
                  )
                else ...[
                  KSelectField<LectureSession>(
                    label: 'Target Lecture Session',
                    sheetTitle: 'Select Target Lecture',
                    enabled: widget.initialSession == null,
                    items: _eligibleSessions,
                    value: _selectedSession,
                    prefixIcon: const Icon(
                      Icons.class_outlined,
                      size: 20,
                      color: AppTokens.inkSoft,
                    ),
                    itemLabel: (s) {
                      final course = _service.courseById(s.courseId);
                      return '${course?.code ?? ''} · ${DateTimeUtils.formatSlotSummary(s.sessionDate, s.startTime, s.endTime)}${s.batch != 'ALL' ? ' (${s.batch})' : ''}';
                    },
                    itemSubtitle: (s) => _service.courseById(s.courseId)?.name,
                    onChanged: (s) {
                      if (s != null) _onSessionSelected(s);
                    },
                  ),
                  const SizedBox(height: AppTokens.s16),

                  const Text('Voting Closes (IST)', style: AppTokens.label),
                  const SizedBox(height: AppTokens.s8),
                  Row(
                    children: [
                      Expanded(
                        child: _PickerTriggerField(
                          icon: Icons.calendar_today_rounded,
                          valueText: DateTimeUtils.formatCampusDate(
                            _closesAtIstDate,
                          ),
                          onTap: () async {
                            final today = DateTimeUtils.todayIst();
                            final picked = await showDatePicker(
                              context: context,
                              initialDate: _closesAtIstDate.isBefore(today)
                                  ? today
                                  : _closesAtIstDate,
                              firstDate: today,
                              lastDate: today.add(AppMotion.thirtyDays),
                            );
                            if (picked != null) {
                              setState(() => _closesAtIstDate = picked);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: AppTokens.s12),
                      Expanded(
                        child: _PickerTriggerField(
                          icon: Icons.schedule_rounded,
                          valueText:
                              '${DateTimeUtils.formatTimeOfDay(_closesAtIstTime)} IST',
                          onTap: () async {
                            final picked = await showTimePicker(
                              context: context,
                              initialTime: _closesAtIstTime,
                            );
                            if (picked != null) {
                              setState(() => _closesAtIstTime = picked);
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppTokens.s16),

                  _buildSmartSlotPicker(),
                  const SizedBox(height: AppTokens.s20),

                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Selected Poll Options (${_options.length}/4)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTokens.tabular(AppTokens.label),
                        ),
                      ),
                      if (_options.length < 2) ...[
                        const SizedBox(width: AppTokens.s8),
                        const Text('Add at least 2', style: AppTokens.caption),
                      ],
                    ],
                  ),
                  const SizedBox(height: AppTokens.s8),

                  if (_options.isEmpty)
                    Container(
                      padding: const EdgeInsets.all(AppTokens.s16),
                      decoration: BoxDecoration(
                        color: AppTokens.stone,
                        borderRadius: BorderRadius.circular(AppTokens.rInput),
                      ),
                      child: const Text(
                        'Tap "+ Add" on 2–4 conflict-free suggestions above, or expand "Add custom slot manually" below.',
                        style: AppTokens.meta,
                      ),
                    )
                  else
                    for (int i = 0; i < _options.length; i++)
                      _buildSelectedOptionTile(i, rooms),

                  const SizedBox(height: AppTokens.s12),
                  _buildManualCustomBuilder(rooms),

                  if (_hasConflictedOption) ...[
                    const SizedBox(height: AppTokens.s16),
                    Container(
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
                              'One or more selected options have a slot conflict. Change the room or remove the conflicted option to publish.',
                              style: AppTokens.caption.copyWith(
                                fontWeight: FontWeight.w600,
                                color: AppTokens.danger,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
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
            icon: Icons.how_to_vote_rounded,
            label: publishLabel,
            loading: _submitting,
            onPressed: publishDisabled ? null : _submit,
          ),
        ),
      ],
    );
  }

  Widget _buildSelectedOptionTile(int index, List<Room> rooms) {
    final opt = _options[index];
    final room = _findRoom(rooms, opt.roomId);

    return Container(
      margin: const EdgeInsets.only(bottom: AppTokens.s8),
      padding: const EdgeInsets.all(AppTokens.s12),
      decoration: BoxDecoration(
        color: AppTokens.surface,
        borderRadius: BorderRadius.circular(AppTokens.rInput),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('OPTION ${index + 1}', style: AppTokens.eyebrowGold),
              const SizedBox(width: AppTokens.s8),
              if (opt.verifiedBySmartFinder && opt.conflict == null)
                const KStatusPill(
                  label: 'Conflict-Free',
                  icon: Icons.verified_outlined,
                  tone: KStatusTone.success,
                )
              else if (opt.conflict != null)
                KStatusPill(
                  label: opt.conflict!.hasConflict ? 'Conflict' : 'Slot Clear',
                  icon: opt.conflict!.hasConflict
                      ? Icons.warning_amber_rounded
                      : Icons.check_circle_outline_rounded,
                  tone: opt.conflict!.hasConflict
                      ? KStatusTone.danger
                      : KStatusTone.success,
                ),
              const Spacer(),
              IconButton(
                tooltip: 'Remove option',
                onPressed: () => _removeOption(index),
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: AppTokens.inkSoft,
                ),
              ),
            ],
          ),
          Text(
            '${DateTimeUtils.formatSlotSummary(opt.date, DateTimeUtils.toSqlTime(opt.startTime), DateTimeUtils.toSqlTime(opt.endTime))} · ${room?.displayLabel ?? 'Room TBD'}',
            style: AppTokens.tabular(AppTokens.label),
          ),
          if (opt.sourceLabel != null &&
              opt.sourceLabel!.trim().isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(opt.sourceLabel!, style: AppTokens.caption),
          ],
          if (opt.checking)
            const Padding(
              padding: EdgeInsets.only(top: AppTokens.s8),
              child: KSkeleton(height: 16, width: 120),
            )
          else if (opt.error != null)
            Padding(
              padding: const EdgeInsets.only(top: AppTokens.s4),
              child: Text(
                opt.error!,
                style: AppTokens.caption.copyWith(color: AppTokens.danger),
              ),
            ),
          const SizedBox(height: AppTokens.s8),
          KSelectField<Room>(
            sheetTitle: 'Select Room for Option ${index + 1}',
            hintText: 'Choose room',
            items: rooms,
            value: room,
            itemLabel: (r) => r.displayLabel,
            itemSubtitle: (r) => '${r.building} · Cap ${r.capacity}',
            onChanged: (val) {
              setState(() {
                opt.roomId = val?.id;
                opt.verifiedBySmartFinder = false;
              });
              _checkOptionConflict(index);
            },
          ),
        ],
      ),
    );
  }
}

class _PollSuggestionTile extends StatelessWidget {
  const _PollSuggestionTile({
    required this.slot,
    required this.added,
    required this.disabled,
    required this.onAdd,
  });

  final AvailableSlot slot;
  final bool added;
  final bool disabled;
  final VoidCallback onAdd;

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
      color: added ? AppTokens.goldWash : AppTokens.surface,
      borderRadius: BorderRadius.circular(AppTokens.rInput),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: (!added && !disabled) ? onAdd : null,
        splashColor: AppTokens.splashGold,
        highlightColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.all(AppTokens.s12),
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
              const SizedBox(width: AppTokens.s8),
              AnimatedSwitcher(
                duration: AppMotion.duration(context, AppMotion.fast),
                switchInCurve: AppMotion.fastCurve,
                switchOutCurve: AppMotion.exitCurve,
                child: added
                    ? Container(
                        key: const ValueKey('added_check'),
                        width: AppTokens.s32 + 4,
                        height: AppTokens.s32 + 4,
                        decoration: const BoxDecoration(
                          color: AppTokens.ink,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: AppTokens.gold,
                        ),
                      )
                    : Container(
                        key: const ValueKey('add_pill'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppTokens.s12,
                          vertical: AppTokens.s8,
                        ),
                        decoration: BoxDecoration(
                          color: disabled ? AppTokens.stone : AppTokens.ink,
                          borderRadius: BorderRadius.circular(
                            AppTokens.rStadium,
                          ),
                        ),
                        child: Text(
                          '+ Add',
                          style: AppTokens.statusPill.copyWith(
                            color: disabled
                                ? AppTokens.inkSoft
                                : AppTokens.canvas,
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickerTriggerField extends StatelessWidget {
  const _PickerTriggerField({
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
