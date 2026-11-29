import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../timetable/timetable_provider.dart';

class _CoverageWindowOption {
  const _CoverageWindowOption({
    required this.key,
    required this.label,
    required this.start,
    required this.end,
    required this.isFull,
  });

  final String key;
  final String label;
  final TimeOfDay start;
  final TimeOfDay end;
  final bool isFull;
}

class _CoverageSelectionResult {
  const _CoverageSelectionResult({
    required this.courseId,
    this.startTime,
    this.endTime,
  });

  final String courseId;
  final String? startTime; // null when full slot
  final String? endTime; // null when full slot
}

/// Faculty Open Slots Tab: displays cohort-eligible sessions where
/// `is_open_for_coverage == true && faculty_id != auth.uid()`, letting faculty
/// pick which of their assigned courses to conduct AND whether to take the full
/// slot or a partial window via `opt_in_coverage`.
class OpenSlotsTab extends StatefulWidget {
  const OpenSlotsTab({super.key});

  @override
  State<OpenSlotsTab> createState() => _OpenSlotsTabState();
}

class _OpenSlotsTabState extends State<OpenSlotsTab> {
  String? _busySessionId;

  List<_CoverageWindowOption> _buildWindowPresets(LectureSession session) {
    final slotStart = DateTimeUtils.parseSqlTime(session.startTime);
    final slotEnd = DateTimeUtils.parseSqlTime(session.endTime);
    final startMin = DateTimeUtils.timeOfDayToMinutes(slotStart);
    final endMin = DateTimeUtils.timeOfDayToMinutes(slotEnd);
    final totalMins = endMin - startMin;

    final presets = <_CoverageWindowOption>[
      _CoverageWindowOption(
        key: 'full',
        label:
            'Full (${DateTimeUtils.formatTimeRange(session.startTime, session.endTime)})',
        start: slotStart,
        end: slotEnd,
        isFull: true,
      ),
    ];

    if (totalMins <= 60) return presets;

    final first1hEnd = DateTimeUtils.minutesToTimeOfDay(startMin + 60);
    presets.add(
      _CoverageWindowOption(
        key: 'first_1h',
        label:
            'First 1h (${DateTimeUtils.formatTimeOfDay(slotStart)} – ${DateTimeUtils.formatTimeOfDay(first1hEnd)})',
        start: slotStart,
        end: first1hEnd,
        isFull: false,
      ),
    );

    if (startMin + 120 <= endMin) {
      final second1hEnd = DateTimeUtils.minutesToTimeOfDay(startMin + 120);
      presets.add(
        _CoverageWindowOption(
          key: 'second_1h',
          label:
              'Second 1h (${DateTimeUtils.formatTimeOfDay(first1hEnd)} – ${DateTimeUtils.formatTimeOfDay(second1hEnd)})',
          start: first1hEnd,
          end: second1hEnd,
          isFull: false,
        ),
      );
    } else if (endMin - 60 > startMin) {
      final last1hStart = DateTimeUtils.minutesToTimeOfDay(endMin - 60);
      presets.add(
        _CoverageWindowOption(
          key: 'last_1h',
          label:
              'Last 1h (${DateTimeUtils.formatTimeOfDay(last1hStart)} – ${DateTimeUtils.formatTimeOfDay(slotEnd)})',
          start: last1hStart,
          end: slotEnd,
          isFull: false,
        ),
      );
    }

    if (totalMins >= 210) {
      final first2hEnd = DateTimeUtils.minutesToTimeOfDay(startMin + 120);
      presets.add(
        _CoverageWindowOption(
          key: 'first_2h',
          label:
              'First 2h (${DateTimeUtils.formatTimeOfDay(slotStart)} – ${DateTimeUtils.formatTimeOfDay(first2hEnd)})',
          start: slotStart,
          end: first2hEnd,
          isFull: false,
        ),
      );
      if (startMin + 240 <= endMin) {
        final second2hEnd = DateTimeUtils.minutesToTimeOfDay(startMin + 240);
        presets.add(
          _CoverageWindowOption(
            key: 'second_2h',
            label:
                'Second 2h (${DateTimeUtils.formatTimeOfDay(first2hEnd)} – ${DateTimeUtils.formatTimeOfDay(second2hEnd)})',
            start: first2hEnd,
            end: second2hEnd,
            isFull: false,
          ),
        );
      }
    }

    return presets;
  }

  Future<void> _offerToCover(LectureSession session) async {
    // Defense-in-depth TBA guard
    if (session.isFacultyTba) {
      showKSnack(
        context,
        'TBA (unassigned faculty) sessions cannot be covered. An admin must assign a faculty member first.',
        isError: true,
      );
      return;
    }

    final auth = context.read<AuthProvider>();
    final service = auth.service;
    final profile = auth.profile!;
    final origCourse = service.courseById(session.courseId);
    final room = service.roomById(session.roomId);
    final eligibleCourses = service.eligibleCoveringCoursesForSession(
      session,
      profile.id,
    );
    final presets = _buildWindowPresets(session);

    final result = await showKSheet<_CoverageSelectionResult>(
      context: context,
      maxHeightFactor: 0.9,
      scrollable: false,
      contentPadding: EdgeInsets.zero,
      builder: (_) => _OfferCoverageSheet(
        session: session,
        origCourse: origCourse,
        room: room,
        primaryFacultyLabel: service.facultyDisplayLabel(
          session.facultyId,
          fallback: 'Faculty',
        ),
        eligibleCourses: eligibleCourses,
        presets: presets,
      ),
    );

    if (result == null || !mounted) return;

    final chosenCourse = service.courseById(result.courseId);
    setState(() => _busySessionId = session.id);
    try {
      await context.read<TimetableProvider>().optInCoverage(
        session.id,
        result.courseId,
        startTime: result.startTime,
        endTime: result.endTime,
      );
      if (!mounted) return;
      final partialMsg = result.startTime != null && result.endTime != null
          ? ' (${DateTimeUtils.formatTimeRange(result.startTime!, result.endTime!)})'
          : '';
      showKSnack(
        context,
        'Slot confirmed for ${chosenCourse?.code ?? 'your course'}$partialMsg. Enrolled students & primary faculty notified.',
      );
    } catch (e) {
      if (!mounted) return;
      showKSnack(context, DateTimeUtils.prettifyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busySessionId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final timetable = context.watch<TimetableProvider>();
    final auth = context.read<AuthProvider>();
    final service = auth.service;
    final profile = auth.profile!;
    final slots = timetable.openCoverageSlots;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return RefreshIndicator(
      color: AppTokens.goldDeep,
      backgroundColor: AppTokens.surface,
      onRefresh: () => timetable.refreshAll(),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          AppTokens.screenPadding,
          AppTokens.s12,
          AppTokens.screenPadding,
          bottomInset + AppTokens.s16,
        ),
        children: [
          Container(
            padding: const EdgeInsets.all(AppTokens.s16),
            decoration: BoxDecoration(
              color: AppTokens.infoWash,
              borderRadius: BorderRadius.circular(AppTokens.rCard),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.volunteer_activism_outlined,
                  size: 20,
                  color: AppTokens.info,
                ),
                const SizedBox(width: AppTokens.s12),
                Expanded(
                  child: Text(
                    'Cancelled or pending slots for cohorts you teach appear here. Take the full slot or a partial window to conduct your own assigned course.',
                    style: AppTokens.meta.copyWith(color: AppTokens.ink),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.s16),
          if (timetable.isLoading && slots.isEmpty)
            const KSkeletonScope(
              child: Column(
                children: [
                  KSkeletonCard(),
                  SizedBox(height: AppTokens.s12),
                  KSkeletonCard(),
                  SizedBox(height: AppTokens.s12),
                  KSkeletonCard(),
                ],
              ),
            )
          else if (slots.isEmpty)
            const EmptyStateView(
              icon: Icons.event_available_outlined,
              title: 'No open slots for coverage',
              subtitle: 'When another faculty member marks a cancelled or pending lecture in one of your cohorts as open for coverage, it will appear here in real time.',
            )
          else
            StaggerScope(
              child: Column(
                children: [
                  for (var i = 0; i < slots.length; i++)
                    _buildSlotCard(
                      index: i,
                      session: slots[i],
                      service: service,
                      profile: profile,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSlotCard({
    required int index,
    required LectureSession session,
    required dynamic service,
    required UserProfile profile,
  }) {
    final eligible = service.eligibleCoveringCoursesForSession(
      session,
      profile.id,
    );
    final durationLabel = DateTimeUtils.formatDurationLabel(
      session.startTime,
      session.endTime,
    );
    final extraPills = <Widget>[
      if (durationLabel.isNotEmpty)
        KStatusPill(
          label: '$durationLabel slot',
          icon: Icons.timelapse_rounded,
          tone: KStatusTone.neutral,
        ),
      if (eligible.isNotEmpty)
        KStatusPill(
          label: 'Eligible: ${eligible.map((c) => c.code).join(', ')}',
          icon: Icons.check_circle_outline_rounded,
          tone: KStatusTone.success,
        )
      else
        const KStatusPill(
          label: 'No eligible course',
          icon: Icons.block_rounded,
          tone: KStatusTone.warn,
        ),
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: AppTokens.s12),
      child: StaggerIn(
        index: index,
        child: LectureCard(
          session: session,
          service: service,
          viewerProfile: profile,
          showDate: true,
          extraPills: extraPills,
          onTap: () => _offerToCover(session),
          trailingAction: KButton.primary(
            icon: Icons.person_add_alt_1_rounded,
            label: 'Offer to Cover',
            loading: _busySessionId == session.id,
            onPressed: _busySessionId == session.id
                ? null
                : () => _offerToCover(session),
          ),
        ),
      ),
    );
  }
}

class _OfferCoverageSheet extends StatefulWidget {
  const _OfferCoverageSheet({
    required this.session,
    required this.origCourse,
    required this.room,
    required this.primaryFacultyLabel,
    required this.eligibleCourses,
    required this.presets,
  });

  final LectureSession session;
  final Course? origCourse;
  final Room? room;
  final String primaryFacultyLabel;
  final List<Course> eligibleCourses;
  final List<_CoverageWindowOption> presets;

  @override
  State<_OfferCoverageSheet> createState() => _OfferCoverageSheetState();
}

class _OfferCoverageSheetState extends State<_OfferCoverageSheet> {
  String? _selectedCourseId;
  String _selectedWindowKey = 'full';
  late TimeOfDay _slotStart;
  late TimeOfDay _slotEnd;
  late int _slotStartMin;
  late int _slotEndMin;
  late TimeOfDay _customStart;
  late TimeOfDay _customEnd;

  @override
  void initState() {
    super.initState();
    _slotStart = DateTimeUtils.parseSqlTime(widget.session.startTime);
    _slotEnd = DateTimeUtils.parseSqlTime(widget.session.endTime);
    _slotStartMin = DateTimeUtils.timeOfDayToMinutes(_slotStart);
    _slotEndMin = DateTimeUtils.timeOfDayToMinutes(_slotEnd);
    _customStart = _slotStart;
    _customEnd = (_slotEndMin - _slotStartMin) > 60
        ? DateTimeUtils.minutesToTimeOfDay(_slotStartMin + 60)
        : _slotEnd;
    _selectedCourseId = widget.eligibleCourses.isNotEmpty
        ? widget.eligibleCourses.first.id
        : null;
  }

  Course? get _chosenCourse {
    for (final c in widget.eligibleCourses) {
      if (c.id == _selectedCourseId) return c;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final totalMins = _slotEndMin - _slotStartMin;
    final showDurationSelector = totalMins > 60;
    final isCustom = _selectedWindowKey == 'custom';

    _CoverageWindowOption activePreset = widget.presets.first;
    if (!isCustom) {
      for (final p in widget.presets) {
        if (p.key == _selectedWindowKey) {
          activePreset = p;
          break;
        }
      }
    }

    final effectiveStart = isCustom ? _customStart : activePreset.start;
    final effectiveEnd = isCustom ? _customEnd : activePreset.end;
    final effStartMin = DateTimeUtils.timeOfDayToMinutes(effectiveStart);
    final effEndMin = DateTimeUtils.timeOfDayToMinutes(effectiveEnd);

    String? windowValidationError;
    if (effEndMin <= effStartMin) {
      windowValidationError = 'End time must be after start time.';
    } else if (effEndMin - effStartMin < 30) {
      windowValidationError =
          'Partial coverage must be at least 30 minutes long.';
    } else if (effStartMin < _slotStartMin || effEndMin > _slotEndMin) {
      windowValidationError =
          'Chosen window must stay within ${DateTimeUtils.formatTimeRange(widget.session.startTime, widget.session.endTime)}.';
    }

    final isPartialWindow =
        windowValidationError == null &&
        (effStartMin > _slotStartMin || effEndMin < _slotEndMin);

    final chosenDurationLabel = windowValidationError == null
        ? DateTimeUtils.formatMinutesShort(effEndMin - effStartMin)
        : DateTimeUtils.formatDurationLabel(
            widget.session.startTime,
            widget.session.endTime,
          );
    final chosenRangeText =
        '${DateTimeUtils.formatTimeOfDay(effectiveStart)} – ${DateTimeUtils.formatTimeOfDay(effectiveEnd)}';

    final windowKeys = <String>[...widget.presets.map((p) => p.key), 'custom'];
    String windowLabelFor(String key) {
      if (key == 'custom') return 'Custom';
      for (final p in widget.presets) {
        if (p.key == key) return p.label;
      }
      return key;
    }

    final chosenCourse = _chosenCourse;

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
                child: Text('Offer to Cover Slot', style: AppTokens.emptyTitle),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(null),
                icon: const Icon(Icons.close_rounded, color: AppTokens.inkSoft),
              ),
            ],
          ),
        ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenPadding,
              AppTokens.s4,
              AppTokens.screenPadding,
              AppTokens.s16,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.eligibleCourses.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(AppTokens.s16),
                    decoration: BoxDecoration(
                      color: AppTokens.dangerWash,
                      borderRadius: BorderRadius.circular(AppTokens.rInput),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.block_rounded,
                          size: 18,
                          color: AppTokens.danger,
                        ),
                        const SizedBox(width: AppTokens.s8),
                        Expanded(
                          child: Text(
                            'None of your assigned courses share a cohort with ${widget.origCourse?.code ?? 'this cancelled lecture'}, so you cannot take this slot.',
                            style: AppTokens.meta.copyWith(
                              color: AppTokens.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else ...[
                  if (widget.eligibleCourses.length > 1) ...[
                    KSelectField<Course>(
                      label: 'Course to Conduct',
                      sheetTitle: 'Select Course to Conduct',
                      items: widget.eligibleCourses,
                      value: chosenCourse,
                      itemLabel: (c) => '${c.code} · ${c.name}',
                      itemSubtitle: (c) => c.code,
                      prefixIcon: const Icon(
                        Icons.book_outlined,
                        size: 20,
                        color: AppTokens.inkSoft,
                      ),
                      onChanged: (c) {
                        if (c == null) return;
                        setState(() => _selectedCourseId = c.id);
                      },
                    ),
                    const SizedBox(height: AppTokens.s16),
                  ],

                  if (chosenCourse != null)
                    Container(
                      padding: const EdgeInsets.all(AppTokens.s16),
                      decoration: BoxDecoration(
                        color: AppTokens.infoWash,
                        borderRadius: BorderRadius.circular(AppTokens.rInput),
                      ),
                      child: Text(
                        'You will conduct ${chosenCourse.code} · ${chosenCourse.name} in place of cancelled ${widget.origCourse?.code ?? 'lecture'} ($chosenRangeText · $chosenDurationLabel slot).',
                        style: AppTokens.tabular(AppTokens.label)
                            .copyWith(color: AppTokens.info),
                      ),
                    ),

                  if (showDurationSelector) ...[
                    const SizedBox(height: AppTokens.s16),
                    const Text('Coverage Duration', style: AppTokens.label),
                    const SizedBox(height: AppTokens.s8),
                    KPillGroup<String>(
                      items: windowKeys,
                      itemLabel: windowLabelFor,
                      selectedValues: {_selectedWindowKey},
                      onToggle: (key) =>
                          setState(() => _selectedWindowKey = key),
                    ),
                    if (isCustom) ...[
                      const SizedBox(height: AppTokens.s12),
                      Row(
                        children: [
                          Expanded(
                            child: _TimePickerField(
                              label: 'Start',
                              valueText: DateTimeUtils.formatTimeOfDay(
                                _customStart,
                              ),
                              onTap: () async {
                                final picked = await showTimePicker(
                                  context: context,
                                  initialTime: _customStart,
                                );
                                if (picked != null) {
                                  setState(() => _customStart = picked);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: AppTokens.s12),
                          Expanded(
                            child: _TimePickerField(
                              label: 'End',
                              valueText: DateTimeUtils.formatTimeOfDay(
                                _customEnd,
                              ),
                              onTap: () async {
                                final picked = await showTimePicker(
                                  context: context,
                                  initialTime: _customEnd,
                                );
                                if (picked != null) {
                                  setState(() => _customEnd = picked);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (windowValidationError != null) ...[
                      const SizedBox(height: AppTokens.s8),
                      Text(
                        windowValidationError,
                        style: AppTokens.caption.copyWith(
                          color: AppTokens.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ] else if (isPartialWindow) ...[
                      const SizedBox(height: AppTokens.s12),
                      Container(
                        padding: const EdgeInsets.all(AppTokens.s12),
                        decoration: BoxDecoration(
                          color: AppTokens.infoWash,
                          borderRadius: BorderRadius.circular(AppTokens.rInput),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              size: 16,
                              color: AppTokens.info,
                            ),
                            const SizedBox(width: AppTokens.s8),
                            Expanded(
                              child: Text(
                                'Only your chosen window will be booked; the remaining time stays free for rescheduling.',
                                style: AppTokens.caption.copyWith(
                                  color: AppTokens.info,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ],

                const SizedBox(height: AppTokens.s16),
                Container(
                  padding: const EdgeInsets.all(AppTokens.s16),
                  decoration: BoxDecoration(
                    color: AppTokens.stone,
                    borderRadius: BorderRadius.circular(AppTokens.rCard),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _SummaryRow(
                        label: 'CANCELLED LECTURE',
                        value:
                            '${widget.origCourse?.code ?? ''} — ${widget.origCourse?.name ?? 'Lecture'}',
                      ),
                      const Divider(height: AppTokens.s16),
                      _SummaryRow(
                        label: 'PRIMARY FACULTY',
                        value: widget.primaryFacultyLabel,
                      ),
                      const Divider(height: AppTokens.s16),
                      _SummaryRow(
                        label: 'FULL OPEN SLOT & ROOM',
                        value:
                            '${DateTimeUtils.formatSlotSummary(widget.session.sessionDate, widget.session.startTime, widget.session.endTime)} · ${widget.room?.displayLabel ?? 'Room'}',
                      ),
                      const Divider(height: AppTokens.s16),
                      _SummaryRow(
                        label: 'BATCH',
                        value: widget.session.batch == 'ALL'
                            ? 'All Students'
                            : 'Batch ${widget.session.batch}',
                      ),
                      if (widget.session.reason != null &&
                          widget.session.reason!.trim().isNotEmpty) ...[
                        const Divider(height: AppTokens.s16),
                        _SummaryRow(
                          label: 'CANCELLATION REASON',
                          value: widget.session.reason!.trim(),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppTokens.s12),
                const Text(
                  'The database will atomically verify you have no schedule conflicts and notify enrolled students.',
                  style: AppTokens.caption,
                ),
              ],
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
                  label: 'Confirm Coverage',
                  onPressed:
                      (_selectedCourseId == null ||
                          windowValidationError != null)
                      ? null
                      : () => Navigator.of(context).pop(
                          _CoverageSelectionResult(
                            courseId: _selectedCourseId!,
                            startTime: isPartialWindow
                                ? DateTimeUtils.toSqlTime(effectiveStart)
                                : null,
                            endTime: isPartialWindow
                                ? DateTimeUtils.toSqlTime(effectiveEnd)
                                : null,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _TimePickerField extends StatelessWidget {
  const _TimePickerField({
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
        const SizedBox(height: AppTokens.s6),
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
                    const Icon(
                      Icons.schedule_rounded,
                      size: 16,
                      color: AppTokens.inkSoft,
                    ),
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

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.label, required this.value});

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
