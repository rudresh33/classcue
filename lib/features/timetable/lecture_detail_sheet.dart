import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../reschedule/reschedule_sheet.dart';
import 'timetable_provider.dart';

/// Detailed Lecture Bottom Sheet with full metadata, course-aware coverage
/// display, faculty/covering faculty names, Change History timeline, owner
/// update/undo actions (with 7-second UNDO snackbar), and dedicated
/// "Give Slot Back" (`withdraw_coverage`) action for covering faculty.
class LectureDetailSheet extends StatefulWidget {
  const LectureDetailSheet({
    super.key,
    required this.session,
    this.onCreatePoll,
  });

  final LectureSession session;
  final VoidCallback? onCreatePoll;

  static Future<void> show(
    BuildContext context,
    LectureSession session, {
    VoidCallback? onCreatePoll,
  }) {
    return showKSheet<void>(
      context: context,
      maxHeightFactor: 0.92,
      contentPadding: const EdgeInsets.fromLTRB(
        AppTokens.screenPadding,
        AppTokens.s4,
        AppTokens.screenPadding,
        AppTokens.s24,
      ),
      builder: (_) =>
          LectureDetailSheet(session: session, onCreatePoll: onCreatePoll),
    );
  }

  @override
  State<LectureDetailSheet> createState() => _LectureDetailSheetState();
}

class _LectureDetailSheetState extends State<LectureDetailSheet> {
  late LectureSession _session;
  List<ChangeHistoryEntry> _history = [];
  bool _loadingHistory = true;
  bool _busyAction = false;

  @override
  void initState() {
    super.initState();
    _session = widget.session;
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    final service = context.read<AuthProvider>().service;
    try {
      final results = await Future.wait([
        service.fetchSessionById(_session.id),
        service.fetchChangeHistory(lectureSessionId: _session.id, limit: 15),
      ]);
      if (!mounted) return;
      setState(() {
        if (results[0] != null) {
          _session = results[0] as LectureSession;
        }
        _history = results[1] as List<ChangeHistoryEntry>;
        _loadingHistory = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingHistory = false);
    }
  }

  bool _isCoveringFaculty(UserProfile profile) {
    return _session.isCovered &&
        profile.isFaculty &&
        _session.coveringFacultyId == profile.id &&
        _session.facultyId != profile.id;
  }

  bool _canEditAsOwnerOrAdmin(UserProfile profile) {
    // TBA sessions can ONLY be modified/cancelled/rescheduled/restored/undone by Admin.
    if (_session.isFacultyTba) return profile.isAdmin;
    if (profile.isAdmin) return true;
    if (profile.isFaculty && _session.facultyId == profile.id) {
      return true;
    }
    return false;
  }

  bool _canUndoLatest(UserProfile profile) {
    if (!_canEditAsOwnerOrAdmin(profile) || _history.isEmpty) return false;
    final latest = _history.first;
    if (latest.isUndo || latest.isUndone) return false;
    if (profile.isAdmin) return true;
    return latest.changedBy == profile.id;
  }

  Future<void> _handleUndo() async {
    final confirmed = await ConfirmActionDialog.show(
      context,
      title: 'Undo Last Change?',
      subtitle: 'This atomically reverts the lecture session (and any linked permanent timetable shift or poll confirmation) to its previous state.',
      rows: [
        ConfirmationDetailRow(
          label: 'Reverting Action',
          value: _history.first.actionLabel,
        ),
        ConfirmationDetailRow(
          label: 'Recorded At',
          value: DateTimeUtils.formatTimestampIst(_history.first.createdAt),
        ),
      ],
      confirmLabel: 'Undo Change',
      confirmColor: AppTokens.warn,
    );
    if (!confirmed || !mounted) return;

    setState(() => _busyAction = true);
    try {
      await context.read<TimetableProvider>().undoLastChange(_session.id);
      if (!mounted) return;
      showKSnack(context, 'Last lecture change reverted.');
      await _loadDetails();
    } catch (e) {
      if (!mounted) return;
      showKSnack(context, DateTimeUtils.prettifyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busyAction = false);
    }
  }

  Future<void> _handleWithdrawCoverage() async {
    final service = context.read<AuthProvider>().service;
    final activeCourse = service.courseById(_session.activeCourseId);
    final origCourse = service.courseById(_session.courseId);
    String reasonText = '';

    final confirmed = await showKSheet<bool>(
      context: context,
      title: 'Give Slot Back?',
      maxHeightFactor: 0.65,
      builder: (sheetCtx) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'This will withdraw your ${activeCourse?.code ?? 'replacement'} lecture and re-open the cancelled ${origCourse?.code ?? ''} slot for other eligible faculty. Affected students and the primary instructor will be notified.',
              style: AppTokens.meta,
            ),
            const SizedBox(height: AppTokens.s16),
            KField(
              label: 'Reason (optional)',
              hintText: 'e.g., Unexpected schedule conflict',
              maxLines: 2,
              onChanged: (val) => reasonText = val,
            ),
            const SizedBox(height: AppTokens.s20),
            Row(
              children: [
                Expanded(
                  child: KButton.secondary(
                    label: 'Keep Slot',
                    onPressed: () => Navigator.of(sheetCtx).pop(false),
                  ),
                ),
                const SizedBox(width: AppTokens.s12),
                Expanded(
                  child: KButton.danger(
                    label: 'Give Slot Back',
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

    final navigator = Navigator.of(context);
    setState(() => _busyAction = true);
    try {
      await context.read<TimetableProvider>().withdrawCoverage(
        _session.id,
        reason: reasonText,
      );
      if (!mounted) return;
      navigator.pop();
      showKSnack(
        context,
        'Coverage withdrawn. Slot is open again for other eligible faculty.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyAction = false);
      showKSnack(context, DateTimeUtils.prettifyError(e), isError: true);
    }
  }

  Future<void> _openRescheduleSheet() async {
    final messenger = ScaffoldMessenger.of(context);
    final timetable = context.read<TimetableProvider>();
    final updated = await RescheduleSheet.show(context, _session);
    if (!updated || !mounted) return;

    await timetable.refreshAll(silent: true);
    await _loadDetails();
    if (!mounted) return;

    final sessionId = _session.id;
    showKSnack(
      context,
      'Lecture update published & alerts sent.',
      duration: AppMotion.undoSnackDuration,
      actionLabel: 'UNDO',
      onAction: () async {
        try {
          await timetable.undoLastChange(sessionId);
          if (mounted) {
            await _loadDetails();
            if (mounted) {
              showKSnack(context, 'Change undone.');
              return;
            }
          }
          messenger.showSnackBar(
            const SnackBar(content: Text('Change undone.')),
          );
        } catch (e) {
          final msg = DateTimeUtils.prettifyError(e);
          if (mounted) {
            showKSnack(context, msg, isError: true);
          } else {
            messenger.showSnackBar(SnackBar(content: Text(msg)));
          }
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final profile = auth.profile!;
    final service = auth.service;
    final originalCourse = service.courseById(_session.courseId);
    final coveringCourse = service.courseById(_session.coveringCourseId);
    final room = service.roomById(_session.roomId);
    final originalRoom = service.roomById(_session.originalRoomId);
    final coveringFaculty = service.facultyById(_session.coveringFacultyId);

    final isCancelledForCohort = service.isCoveredByOtherCohortForUser(
      _session,
      profile,
    );
    final isUnenrolledElectiveCover = service
        .isCoveredByUnenrolledElectiveForUser(_session, profile);
    final isCourseAwareCovered =
        _session.isCovered &&
        _session.coveringCourseId != null &&
        !isCancelledForCohort;

    final Course? displayCourse = isCourseAwareCovered
        ? (coveringCourse ?? originalCourse)
        : originalCourse;
    final effectiveStatus = isCancelledForCohort
        ? 'cancelled'
        : _session.status;
    final statusPill = KStatusPill.fromLectureStatus(effectiveStatus);
    final cohorts = service.cohortsForCourse(
      isCourseAwareCovered ? _session.activeCourseId : _session.courseId,
    );

    final isCoveringFaculty = _isCoveringFaculty(profile);
    final canEdit = _canEditAsOwnerOrAdmin(profile);
    final canUndo = _canUndoLatest(profile);
    final canManagePoll =
        !isCoveringFaculty &&
        (profile.isAdmin ||
            profile.isCr ||
            (profile.isFaculty && _session.facultyId == profile.id));
    final isStruck = isCancelledForCohort || _session.isCancelled;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    (displayCourse?.code ?? 'COURSE').toUpperCase(),
                    style: isCourseAwareCovered
                        ? AppTokens.eyebrow.copyWith(color: AppTokens.info)
                        : AppTokens.eyebrowGold,
                  ),
                  const SizedBox(height: AppTokens.s4),
                  Text(
                    displayCourse?.name ?? 'Lecture Session',
                    style: AppTokens.emptyTitle.copyWith(
                      color: isStruck ? AppTokens.inkSoft : AppTokens.ink,
                      decoration: isStruck ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ],
              ),
            ),
            if (statusPill != null) ...[
              const SizedBox(width: AppTokens.s8),
              statusPill,
            ],
          ],
        ),

        if (_session.isFacultyTba) ...[
          const SizedBox(height: AppTokens.s8),
          const Wrap(
            spacing: AppTokens.s6,
            runSpacing: AppTokens.s6,
            children: [
              KStatusPill(
                label: 'Faculty TBA · Admin assignment pending',
                icon: Icons.person_off_outlined,
                tone: KStatusTone.warn,
              ),
            ],
          ),
        ],

        if (isCancelledForCohort) ...[
          const SizedBox(height: AppTokens.s12),
          Container(
            padding: const EdgeInsets.all(AppTokens.s12),
            decoration: BoxDecoration(
              color: AppTokens.dangerWash,
              borderRadius: BorderRadius.circular(AppTokens.rInput),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline_rounded,
                  size: 18,
                  color: AppTokens.danger,
                ),
                const SizedBox(width: AppTokens.s8),
                Expanded(
                  child: Text(
                    isUnenrolledElectiveCover
                        ? 'Cancelled for you · Slot taken by another elective'
                        : 'Cancelled for your cohort · Slot taken by another cohort',
                    style: AppTokens.meta.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppTokens.danger,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ] else if (isCourseAwareCovered && originalCourse != null) ...[
          const SizedBox(height: AppTokens.s8),
          Text.rich(
            TextSpan(
              text: 'Taking cancelled ',
              style: AppTokens.meta,
              children: [
                TextSpan(
                  text: '${originalCourse.code} · ${originalCourse.name}',
                  style: AppTokens.meta.copyWith(
                    decoration: TextDecoration.lineThrough,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const TextSpan(text: ' slot'),
              ],
            ),
          ),
          if (_session.isPartiallyCovered) ...[
            const SizedBox(height: AppTokens.s8),
            Wrap(
              spacing: AppTokens.s6,
              runSpacing: AppTokens.s6,
              children: [
                KStatusPill(
                  label:
                      'Partial Cover · ${DateTimeUtils.formatDurationLabel(_session.startTime, _session.endTime)} of ${DateTimeUtils.formatDurationLabel(_session.preCoverageStartTime!, _session.preCoverageEndTime!)}',
                  icon: Icons.pie_chart_outline_rounded,
                  tone: KStatusTone.info,
                ),
              ],
            ),
          ],
        ],

        const SizedBox(height: AppTokens.s16),

        // Warm stone detail surface (zero nested cards)
        Container(
          padding: const EdgeInsets.all(AppTokens.s16),
          decoration: BoxDecoration(
            color: AppTokens.stone,
            borderRadius: BorderRadius.circular(AppTokens.rCard),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _DetailLine(
                icon: Icons.calendar_today_rounded,
                label: 'SCHEDULE',
                value: DateTimeUtils.formatSlotSummary(
                  _session.sessionDate,
                  _session.startTime,
                  _session.endTime,
                ),
                oldValue: _session.isPartiallyCovered && !isCancelledForCohort
                    ? DateTimeUtils.formatSlotSummary(
                        _session.sessionDate,
                        _session.preCoverageStartTime!,
                        _session.preCoverageEndTime!,
                      )
                    : _session.hasOriginalSnapshot
                    ? DateTimeUtils.formatSlotSummary(
                        _session.originalDate!,
                        _session.originalStartTime!,
                        _session.originalEndTime!,
                      )
                    : null,
              ),
              const Divider(height: AppTokens.s20),
              _DetailLine(
                icon: Icons.meeting_room_outlined,
                label: 'ROOM',
                value:
                    '${room?.displayLabel ?? 'Room TBD'} · ${room?.building ?? 'GBS'} (Cap ${room?.capacity ?? 40})',
                oldValue: _session.isRoomChanged
                    ? originalRoom?.displayLabel
                    : null,
              ),
              if (isCourseAwareCovered && coveringFaculty != null) ...[
                const Divider(height: AppTokens.s20),
                _DetailLine(
                  icon: Icons.person_add_alt_1_rounded,
                  label: 'COVERING INSTRUCTOR',
                  value: coveringFaculty.displayLabel,
                ),
                const Divider(height: AppTokens.s20),
                _DetailLine(
                  icon: Icons.person_outline_rounded,
                  label: 'ORIGINAL INSTRUCTOR (CANCELLED)',
                  value:
                      '${service.facultyDisplayLabel(_session.facultyId)}${originalCourse != null ? ' · ${originalCourse.code}' : ''}',
                ),
              ] else ...[
                const Divider(height: AppTokens.s20),
                _DetailLine(
                  icon: _session.isFacultyTba
                      ? Icons.person_off_outlined
                      : Icons.person_outline_rounded,
                  label: 'PRIMARY FACULTY',
                  value: service.facultyDisplayLabel(_session.facultyId),
                  valueColor: _session.isFacultyTba ? AppTokens.warn : null,
                ),
                if (!isCancelledForCohort && coveringFaculty != null) ...[
                  const Divider(height: AppTokens.s20),
                  _DetailLine(
                    icon: Icons.person_add_alt_1_rounded,
                    label: 'COVERING FACULTY',
                    value: coveringFaculty.displayLabel,
                  ),
                ],
              ],
              const Divider(height: AppTokens.s20),
              _DetailLine(
                icon: Icons.groups_outlined,
                label: 'COHORT & BATCH',
                value:
                    '${cohorts.map((c) => c.name).join(' & ')} · ${_session.batch == 'ALL' ? 'All Students' : 'Batch ${_session.batch}'}',
              ),
              if (_session.reason != null &&
                  _session.reason!.trim().isNotEmpty) ...[
                const Divider(height: AppTokens.s20),
                _DetailLine(
                  icon: Icons.notes_rounded,
                  label: 'REASON / NOTE',
                  value: _session.reason!.trim(),
                ),
              ],
            ],
          ),
        ),

        // Actions
        if (isCoveringFaculty) ...[
          const SizedBox(height: AppTokens.s16),
          KButton.softDanger(
            icon: Icons.assignment_return_outlined,
            label: 'Give Slot Back',
            loading: _busyAction,
            onPressed: _busyAction ? null : _handleWithdrawCoverage,
          ),
        ] else if (canEdit || canManagePoll) ...[
          const SizedBox(height: AppTokens.s16),
          if (canEdit) ...[
            KButton.primary(
              icon: Icons.edit_calendar_rounded,
              label: 'Update / Reschedule',
              loading: _busyAction,
              onPressed: _busyAction ? null : _openRescheduleSheet,
            ),
            const SizedBox(height: AppTokens.s8),
          ],
          if (canUndo) ...[
            KButton.secondary(
              icon: Icons.undo_rounded,
              label: 'Undo Last Change',
              onPressed: _busyAction ? null : _handleUndo,
            ),
            const SizedBox(height: AppTokens.s8),
          ],
          if (canManagePoll && widget.onCreatePoll != null)
            KButton.secondary(
              icon: Icons.how_to_vote_outlined,
              label: 'Open Reschedule Poll',
              onPressed: () {
                Navigator.of(context).pop();
                widget.onCreatePoll!();
              },
            ),
        ],

        // Change History Timeline
        const SizedBox(height: AppTokens.s24),
        const Text('Change History', style: AppTokens.cardTitle),
        const SizedBox(height: AppTokens.s12),
        if (_loadingHistory)
          const KSkeletonScope(
            child: Column(
              children: [
                KSkeletonRow(),
                SizedBox(height: AppTokens.s8),
                KSkeletonRow(),
              ],
            ),
          )
        else if (_history.isEmpty)
          Container(
            padding: const EdgeInsets.all(AppTokens.s16),
            decoration: BoxDecoration(
              color: AppTokens.stone,
              borderRadius: BorderRadius.circular(AppTokens.rInput),
            ),
            child: const Text(
              'No changes recorded for this session yet. Following the base timetable.',
              style: AppTokens.meta,
            ),
          )
        else
          ..._history.map((entry) {
            final actor = service.resolveActorName(
              entry.changedBy,
              currentUid: profile.id,
            );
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
                  SizedBox(
                    width: double.infinity,
                    child: Wrap(
                      spacing: AppTokens.s8,
                      runSpacing: AppTokens.s4,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Wrap(
                          spacing: AppTokens.s6,
                          runSpacing: AppTokens.s4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            KStatusPill(
                              label: entry.actionLabel,
                              tone: entry.isUndo
                                  ? KStatusTone.warn
                                  : KStatusTone.gold,
                            ),
                            if (entry.isUndone)
                              const KStatusPill(
                                label: 'Undone',
                                tone: KStatusTone.neutral,
                              ),
                          ],
                        ),
                        Text(
                          DateTimeUtils.formatTimestampIst(entry.createdAt),
                          style: AppTokens.tabular(AppTokens.caption),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppTokens.s6),
                  Text(
                    'By $actor · ${entry.previousState['status'] ?? ''} → ${entry.newState['status'] ?? ''}',
                    style: AppTokens.meta.copyWith(
                      color: AppTokens.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (entry.reason != null &&
                      entry.reason!.trim().isNotEmpty) ...[
                    const SizedBox(height: AppTokens.s4),
                    Text(entry.reason!.trim(), style: AppTokens.caption),
                  ],
                ],
              ),
            );
          }),
      ],
    );
  }
}

class _DetailLine extends StatelessWidget {
  const _DetailLine({
    required this.icon,
    required this.label,
    required this.value,
    this.oldValue,
    this.valueColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? oldValue;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 18, color: valueColor ?? AppTokens.goldDeep),
        ),
        const SizedBox(width: AppTokens.s12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppTokens.eyebrow),
              const SizedBox(height: AppTokens.s4),
              if (oldValue != null)
                Text(
                  oldValue!,
                  style: AppTokens.tabular(AppTokens.caption)
                      .copyWith(decoration: TextDecoration.lineThrough),
                ),
              Text(
                value,
                style: AppTokens.tabular(AppTokens.body).copyWith(
                  color: valueColor ?? AppTokens.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
