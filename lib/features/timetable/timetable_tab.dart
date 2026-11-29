import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../notifications/notifications_provider.dart';
import '../polls/create_poll_sheet.dart';
import '../polls/polls_provider.dart';
import 'elective_picker_sheet.dart';
import 'lecture_detail_sheet.dart';
import 'timetable_provider.dart';

/// Main Timetable / My Lectures tab implementing:
/// - Slim "Timetable updated · `<IST>`" bar visible to all roles (taps to Change Log)
/// - Compact single-focus Today's Commute Snapshot card (Student/CR — Nielsen #1)
/// - Pinned Non-Routine Lecture Reminder banner (Faculty — Nielsen #6)
/// - Today / Weekly segmented toggle, week switcher, Mon–Sat horizontal day selector
/// - Clean 3-row Lecture Cards opening LectureDetailSheet
class TimetableTab extends StatelessWidget {
  const TimetableTab({super.key, this.onOpenChangeLog});

  final VoidCallback? onOpenChangeLog;

  DateTime? _computeLatestUpdate(
    TimetableProvider timetable,
    NotificationsProvider notifications,
  ) {
    // Audit B2: Anchor strictly to real published changes from change_history
    // (never lecture_sessions.updated_at from batch generation).
    DateTime? latest = timetable.latestPublishedChangeAt;
    for (final h in notifications.history) {
      if (latest == null || h.createdAt.isAfter(latest)) {
        latest = h.createdAt;
      }
    }
    return latest;
  }

  Future<void> _openElectivePicker(BuildContext context) async {
    final saved = await ElectivePickerSheet.show(context);
    if (saved && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Elective selections saved & timetable updated.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final timetable = context.watch<TimetableProvider>();
    final notifications = context.watch<NotificationsProvider>();
    final profile = auth.profile!;
    final service = auth.service;
    final cohort = auth.userCohort;
    final sessions = timetable.displayedSessions;
    final latestUpdate = _computeLatestUpdate(timetable, notifications);

    return RefreshIndicator(
      onRefresh: () async {
        await auth.refreshProfile();
        await timetable.refreshAll();
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          // 1. Slim "Last Updated" Bar (Audit B2: shown only when real changes exist in change_history)
          if (latestUpdate != null) ...[
            _LastUpdatedBar(latestUpdate: latestUpdate, onTap: onOpenChangeLog),
            const SizedBox(height: 10),
          ],

          // 1b. Provisional Timetable Banner (Student / CR when cohort.isProvisional)
          if ((profile.isStudent || profile.isCr) &&
              (cohort?.isProvisional ?? false)) ...[
            _ProvisionalTimetableBanner(cohort: cohort!),
            const SizedBox(height: 10),
          ],

          // 1c. Student Elective Picker Prompt (when cohort has electives & 0 chosen)
          if (timetable.shouldPromptElectivePicker) ...[
            _ElectivePickerPromptCard(
              electiveCount: timetable.electiveOptions.length,
              onSelectElectives: () => _openElectivePicker(context),
            ),
            const SizedBox(height: 10),
          ],

          // 2. Role-specific compact certainty card (single focus, no banner stacking)
          if (profile.isStudent || profile.isCr) ...[
            _CommuteSnapshotCard(
              todaySessions: timetable.myTodaySessions,
              service: service,
              profile: profile,
            ),
            const SizedBox(height: 12),
          ] else if (profile.isFaculty &&
              timetable.upcoming48hNonRoutine.isNotEmpty) ...[
            _NonRoutineReminderBanner(
              sessions: timetable.upcoming48hNonRoutine,
              service: service,
              onTapSession: (s) => _openDetail(context, s),
            ),
            const SizedBox(height: 12),
          ],

          // 3. Today / Weekly segmented toggle
          SegmentedButton<TimetableViewMode>(
            segments: const [
              ButtonSegment(
                value: TimetableViewMode.today,
                label: Text('Today'),
                icon: Icon(Icons.today_rounded, size: 17),
              ),
              ButtonSegment(
                value: TimetableViewMode.weekly,
                label: Text('Weekly'),
                icon: Icon(Icons.calendar_view_week_rounded, size: 17),
              ),
            ],
            selected: {timetable.viewMode},
            showSelectedIcon: false,
            onSelectionChanged: (sel) => timetable.setViewMode(sel.first),
          ),

          // 4. Weekly switcher + Mon-Sat horizontal selector
          if (timetable.viewMode == TimetableViewMode.weekly) ...[
            const SizedBox(height: 10),
            _WeekSwitcherBar(
              weekMonday: timetable.selectedWeekMonday,
              onPrev: () => timetable.shiftWeek(-1),
              onThisWeek: timetable.jumpToThisWeek,
              onNext: () => timetable.shiftWeek(1),
            ),
            const SizedBox(height: 8),
            _DaySelectorStrip(
              weekMonday: timetable.selectedWeekMonday,
              selectedDay: timetable.selectedDay,
              countForDay: timetable.countSessionsOnDay,
              hasExceptionOnDay: timetable.hasExceptionOnDay,
              onSelectDay: timetable.selectDay,
            ),
          ] else ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Text(
                  DateTimeUtils.formatCampusDateFull(DateTimeUtils.todayIst()),
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.inkPrimary,
                  ),
                ),
                const Spacer(),
                Text(
                  '${sessions.length} ${sessions.length == 1 ? 'session' : 'sessions'}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkMuted,
                  ),
                ),
              ],
            ),
          ],

          const SizedBox(height: 10),

          // 5. Lecture list / empty / error states
          if (timetable.isLoading && sessions.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (timetable.error != null && sessions.isEmpty)
            EmptyStateView(
              icon: Icons.cloud_off_rounded,
              title: 'Could not load timetable',
              subtitle: timetable.error!,
              action: FilledButton(
                onPressed: () => timetable.refreshAll(),
                child: const Text('Retry'),
              ),
            )
          else if (sessions.isEmpty)
            EmptyStateView(
              icon: Icons.event_available_rounded,
              title: timetable.viewMode == TimetableViewMode.today
                  ? 'No lectures scheduled today'
                  : 'No lectures on ${DateTimeUtils.formatCampusDate(timetable.selectedDay)}',
              subtitle: timetable.viewMode == TimetableViewMode.today
                  ? 'Switch to Weekly view to inspect upcoming days.'
                  : 'Select another day above or switch weeks.',
              action: timetable.viewMode == TimetableViewMode.today
                  ? OutlinedButton(
                      onPressed: () =>
                          timetable.setViewMode(TimetableViewMode.weekly),
                      child: const Text('Open Weekly View'),
                    )
                  : null,
            )
          else
            ...sessions.map(
              (session) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: LectureCard(
                  session: session,
                  service: service,
                  viewerProfile: profile,
                  extraPills: [
                    if (session.isFacultyTba)
                      InfoPill(
                        label: 'Faculty TBA',
                        icon: Icons.person_off_outlined,
                        foreground: AppTheme.pendingStyle.foreground,
                        background: AppTheme.pendingStyle.background,
                        border: AppTheme.pendingStyle.border,
                      ),
                  ],
                  onTap: () => _openDetail(context, session),
                ),
              ),
            ),

          // 6. Subtle privacy footnote for students
          if (profile.isStudent) ...[
            const SizedBox(height: 6),
            const Text(
              'Scoped to your cohort & lab batch · Private faculty calendars remain protected by RLS.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: AppTheme.inkMuted),
            ),
          ],
        ],
      ),
    );
  }

  void _openDetail(BuildContext context, LectureSession session) {
    final profile = context.read<AuthProvider>().profile!;
    final isCoveringFacultyOnly =
        session.isCovered &&
        profile.isFaculty &&
        session.coveringFacultyId == profile.id &&
        session.facultyId != profile.id;
    final canPoll =
        !isCoveringFacultyOnly &&
        (!session.isFacultyTba || profile.isAdmin || profile.isCr) &&
        (profile.isAdmin ||
            profile.isCr ||
            (profile.isFaculty && session.facultyId == profile.id));

    LectureDetailSheet.show(
      context,
      session,
      onCreatePoll: canPoll
          ? () async {
              final created = await CreatePollSheet.show(
                context,
                initialSession: session,
              );
              if (created && context.mounted) {
                context.read<PollsProvider>().refreshAll(silent: true);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Reschedule poll created & cohort notified.'),
                  ),
                );
              }
            }
          : null,
    );
  }
}

/// Slim, high-clarity "Timetable updated" bar visible when real changes exist.
class _LastUpdatedBar extends StatelessWidget {
  const _LastUpdatedBar({required this.latestUpdate, this.onTap});

  final DateTime latestUpdate;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final label =
        'Timetable updated · ${DateTimeUtils.formatTimestampIst(latestUpdate)}';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.cardBorder),
        ),
        child: Row(
          children: [
            const Icon(
              Icons.history_rounded,
              size: 15,
              color: AppTheme.champagneGoldDark,
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.inkPrimary,
                ),
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 4),
              const Text(
                'Log',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.champagneGoldDark,
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: AppTheme.champagneGoldDark,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Slim banner shown to Students & CRs when their cohort timetable is marked provisional.
class _ProvisionalTimetableBanner extends StatelessWidget {
  const _ProvisionalTimetableBanner({required this.cohort});

  final Cohort cohort;

  @override
  Widget build(BuildContext context) {
    final versionSuffix =
        cohort.timetableVersionLabel != null &&
            cohort.timetableVersionLabel!.trim().isNotEmpty
        ? ' · ${cohort.timetableVersionLabel!.trim()}'
        : '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.pendingStyle.background,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.pendingStyle.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.info_outline_rounded,
            size: 17,
            color: AppTheme.pendingStyle.foreground,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Provisional Timetable$versionSuffix',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.pendingStyle.foreground,
                  ),
                ),
                const SizedBox(height: 2),
                const Text(
                  'Draft schedule published — rooms, timings, or TBA instructors may still be updated.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.inkPrimary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Prompt card encouraging Students to choose their cohort electives when 0 are selected.
class _ElectivePickerPromptCard extends StatelessWidget {
  const _ElectivePickerPromptCard({
    required this.electiveCount,
    required this.onSelectElectives,
  });

  final int electiveCount;
  final VoidCallback onSelectElectives;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.champagneGoldSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.champagneGoldBorder),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.tune_rounded,
            size: 19,
            color: AppTheme.champagneGoldDark,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Choose Your Electives',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.inkPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$electiveCount cohort ${electiveCount == 1 ? 'elective is' : 'electives are'} shown. Select yours to filter your timetable.',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.inkSecondary,
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: onSelectElectives,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              'Select',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tightened, single-focus "Today's Commute Snapshot" card (Nielsen #1).
class _CommuteSnapshotCard extends StatelessWidget {
  const _CommuteSnapshotCard({
    required this.todaySessions,
    required this.service,
    required this.profile,
  });

  final List<LectureSession> todaySessions;
  final SupabaseService service;
  final UserProfile profile;

  bool _isCancelledForCohort(LectureSession s) =>
      service.isCoveredByOtherCohortForUser(s, profile);

  bool _isEffectivelyActive(LectureSession s) =>
      s.isActive && !_isCancelledForCohort(s);

  bool _isEffectivelyCancelled(LectureSession s) =>
      s.isCancelled || _isCancelledForCohort(s);

  @override
  Widget build(BuildContext context) {
    final activeCount = todaySessions.where(_isEffectivelyActive).length;
    final cancelledCount = todaySessions.where(_isEffectivelyCancelled).length;
    final coveredCount = todaySessions
        .where((s) => s.isCovered && !_isCancelledForCohort(s))
        .length;
    final pendingCount = todaySessions.where((s) => s.isPending).length;
    final rescheduledCount = todaySessions.where((s) => s.isRescheduled).length;
    final roomChangedCount = todaySessions.where((s) => s.isRoomChanged).length;

    final nowUtc = DateTime.now().toUtc();
    LectureSession? nextActive;
    for (final s in todaySessions) {
      if (_isEffectivelyActive(s) && s.endUtc.isAfter(nowUtc)) {
        nextActive = s;
        break;
      }
    }

    final alertParts = <String>[
      if (cancelledCount > 0) '$cancelledCount Cancelled',
      if (coveredCount > 0) '$coveredCount Covered',
      if (pendingCount > 0) '$pendingCount Pending',
      if (rescheduledCount > 0) '$rescheduledCount Rescheduled',
      if (roomChangedCount > 0) '$roomChangedCount Room Changed',
    ];

    final nextCourse = nextActive != null
        ? service.courseById(nextActive.activeCourseId)
        : null;
    final nextCourseLabel = nextCourse != null
        ? (nextActive!.isCovered
              ? '${nextCourse.code} · ${nextCourse.name}'
              : nextCourse.code)
        : 'Lecture';

    final String headline;
    if (todaySessions.isEmpty) {
      headline = 'No lectures on campus today.';
    } else if (activeCount == 0) {
      headline = 'All classes today are cancelled or pending.';
    } else if (nextActive != null) {
      headline =
          'Next: $nextCourseLabel · ${DateTimeUtils.formatSqlTime(nextActive.startTime)} · ${service.roomById(nextActive.roomId)?.roomNumber ?? 'Room'}';
    } else {
      headline = 'All lectures for today have finished.';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppTheme.inkPrimary, Color(0xFF33312D)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: AppTheme.champagneGold.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.directions_bus_outlined,
                color: AppTheme.champagneGold,
                size: 16,
              ),
              const SizedBox(width: 6),
              const Text(
                'Today',
                style: TextStyle(
                  color: Color(0xFFD6CFC2),
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              Text(
                '$activeCount/${todaySessions.length} active',
                style: const TextStyle(
                  color: AppTheme.warmIvory,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            headline,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: (todaySessions.isNotEmpty && activeCount == 0)
                  ? const Color(0xFFFECACA)
                  : AppTheme.pureWhite,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (alertParts.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Updates: ${alertParts.join(' · ')}',
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFFF3D9A4),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Pinned Non-Routine Lecture Reminder banner for Faculty (Nielsen #6 — Recognition over Recall).
class _NonRoutineReminderBanner extends StatelessWidget {
  const _NonRoutineReminderBanner({
    required this.sessions,
    required this.service,
    required this.onTapSession,
  });

  final List<LectureSession> sessions;
  final SupabaseService service;
  final ValueChanged<LectureSession> onTapSession;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.champagneGoldSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.champagneGoldBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.push_pin_rounded,
                size: 15,
                color: AppTheme.champagneGoldDark,
              ),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Non-Routine Reminder (Next 48h)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.champagneGoldDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...sessions.take(3).map((s) {
            final course = service.courseById(s.activeCourseId);
            final room = service.roomById(s.roomId);
            final courseText = course != null
                ? (s.isCovered
                      ? '${course.code} · ${course.name}'
                      : course.code)
                : '';
            return InkWell(
              onTap: () => onTapSession(s),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    StatusBadge.lecture(s.status, compact: true),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '$courseText · ${DateTimeUtils.formatSlotSummary(s.sessionDate, s.startTime, s.endTime)} · ${room?.roomNumber ?? ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.inkPrimary,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 17,
                      color: AppTheme.inkMuted,
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _WeekSwitcherBar extends StatelessWidget {
  const _WeekSwitcherBar({
    required this.weekMonday,
    required this.onPrev,
    required this.onThisWeek,
    required this.onNext,
  });

  final DateTime weekMonday;
  final VoidCallback onPrev;
  final VoidCallback onThisWeek;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final weekSat = weekMonday.add(const Duration(days: 5));
    final rangeLabel =
        '${DateFormat('d MMM').format(weekMonday)} – ${DateFormat('d MMM').format(weekSat)}';

    return Row(
      children: [
        IconButton.outlined(
          visualDensity: VisualDensity.compact,
          onPressed: onPrev,
          tooltip: 'Previous week',
          icon: const Icon(Icons.chevron_left_rounded, size: 19),
        ),
        Expanded(
          child: Center(
            child: TextButton(
              onPressed: onThisWeek,
              child: Text(
                rangeLabel,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.inkPrimary,
                ),
              ),
            ),
          ),
        ),
        TextButton(
          onPressed: onThisWeek,
          child: const Text(
            'This Week',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
        IconButton.outlined(
          visualDensity: VisualDensity.compact,
          onPressed: onNext,
          tooltip: 'Next week',
          icon: const Icon(Icons.chevron_right_rounded, size: 19),
        ),
      ],
    );
  }
}

class _DaySelectorStrip extends StatelessWidget {
  const _DaySelectorStrip({
    required this.weekMonday,
    required this.selectedDay,
    required this.countForDay,
    required this.hasExceptionOnDay,
    required this.onSelectDay,
  });

  final DateTime weekMonday;
  final DateTime selectedDay;
  final int Function(DateTime) countForDay;
  final bool Function(DateTime) hasExceptionOnDay;
  final ValueChanged<DateTime> onSelectDay;

  @override
  Widget build(BuildContext context) {
    final today = DateTimeUtils.todayIst();
    return Row(
      children: List.generate(6, (index) {
        final day = weekMonday.add(Duration(days: index));
        final isSelected = DateTimeUtils.isSameDay(day, selectedDay);
        final isToday = DateTimeUtils.isSameDay(day, today);
        final count = countForDay(day);
        final hasAlert = hasExceptionOnDay(day);

        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(right: index < 5 ? 6 : 0),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onSelectDay(day),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(
                  color: isSelected ? AppTheme.inkPrimary : AppTheme.pureWhite,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected
                        ? AppTheme.inkPrimary
                        : (isToday
                              ? AppTheme.champagneGold
                              : AppTheme.cardBorder),
                    width: isToday && !isSelected ? 1.5 : 1,
                  ),
                ),
                child: Column(
                  children: [
                    Text(
                      DateTimeUtils.weekdayShort(day.weekday),
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isSelected
                            ? const Color(0xFFD6CFC2)
                            : AppTheme.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${day.day}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: isSelected
                            ? AppTheme.pureWhite
                            : AppTheme.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: count == 0
                                ? Colors.transparent
                                : hasAlert
                                ? (isSelected
                                      ? const Color(0xFFF3D9A4)
                                      : AppTheme.pendingStyle.foreground)
                                : (isSelected
                                      ? AppTheme.champagneGold
                                      : AppTheme.champagneGoldDark),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }),
    );
  }
}
