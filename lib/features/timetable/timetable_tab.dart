import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/services/supabase_service.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../notifications/notifications_provider.dart';
import '../polls/create_poll_sheet.dart';
import '../polls/polls_provider.dart';
import 'elective_picker_sheet.dart';
import 'lecture_detail_sheet.dart';
import 'timetable_provider.dart';

/// Main Timetable / My Lectures tab:
/// - Conditional "Timetable updated" pill (hidden when no real change exists)
/// - Provisional timetable banner & Elective Picker prompt (Stage 2)
/// - Compact Today's Commute Snapshot / Faculty 48h Non-Routine Reminder
/// - Today | Weekly KSegmented toggle, tactile week row, 6-day pill strip
/// - Directional ±16px day crossfade, KSkeleton first load, StaggerIn cards
class TimetableTab extends StatefulWidget {
  const TimetableTab({super.key, this.onOpenChangeLog});

  final VoidCallback? onOpenChangeLog;

  @override
  State<TimetableTab> createState() => _TimetableTabState();
}

class _TimetableTabState extends State<TimetableTab> {
  DateTime? _lastDay;
  double _daySlideDirection = 1.0;

  DateTime? _computeLatestUpdate(
    TimetableProvider timetable,
    NotificationsProvider notifications,
  ) {
    // Audit B2: Anchor strictly to real published changes from change_history.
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
      showKSnack(context, 'Elective selections saved & timetable updated.');
    }
  }

  void _selectDayWithDirection(TimetableProvider timetable, DateTime day) {
    final prev = _lastDay ?? timetable.selectedDay;
    if (!DateTimeUtils.isSameDay(day, prev)) {
      _daySlideDirection = day.isAfter(prev) ? 1.0 : -1.0;
      _lastDay = day;
    }
    timetable.selectDay(day);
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
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    // Keep direction synced if week buttons changed selectedDay externally
    final currentDay = timetable.selectedDay;
    if (_lastDay != null && !DateTimeUtils.isSameDay(currentDay, _lastDay!)) {
      _daySlideDirection = currentDay.isAfter(_lastDay!) ? 1.0 : -1.0;
    }
    _lastDay = currentDay;

    final listKey = ValueKey(
      '${timetable.viewMode.name}_${DateTimeUtils.toSqlDate(currentDay)}',
    );

    return RefreshIndicator(
      color: AppTokens.goldDeep,
      backgroundColor: AppTokens.surface,
      onRefresh: () async {
        await auth.refreshProfile();
        await timetable.refreshAll();
      },
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          AppTokens.screenPadding,
          AppTokens.s12,
          AppTokens.screenPadding,
          bottomInset + AppTokens.s16,
        ),
        children: [
          // 1. Slim "Last Updated" Bar (Audit B2: shown only when real changes exist)
          if (latestUpdate != null) ...[
            _LastUpdatedBar(
              latestUpdate: latestUpdate,
              onTap: widget.onOpenChangeLog,
            ),
            const SizedBox(height: AppTokens.s12),
          ],

          // 1b. Provisional Timetable Banner (Student / CR when cohort.isProvisional)
          if ((profile.isStudent || profile.isCr) &&
              (cohort?.isProvisional ?? false)) ...[
            _ProvisionalTimetableBanner(cohort: cohort!),
            const SizedBox(height: AppTokens.s12),
          ],

          // 1c. Student Elective Picker Prompt (when cohort has electives & 0 chosen)
          if (timetable.shouldPromptElectivePicker) ...[
            _ElectivePickerPromptCard(
              electiveCount: timetable.electiveOptions.length,
              onSelectElectives: () => _openElectivePicker(context),
            ),
            const SizedBox(height: AppTokens.s12),
          ],

          // 2. Role-specific compact certainty card
          if (profile.isStudent || profile.isCr) ...[
            _CommuteSnapshotCard(
              todaySessions: timetable.myTodaySessions,
              service: service,
              profile: profile,
            ),
            const SizedBox(height: AppTokens.s16),
          ] else if (profile.isFaculty &&
              timetable.upcoming48hNonRoutine.isNotEmpty) ...[
            _NonRoutineReminderBanner(
              sessions: timetable.upcoming48hNonRoutine,
              service: service,
              onTapSession: (s) => _openDetail(context, s),
            ),
            const SizedBox(height: AppTokens.s16),
          ],

          // 3. Today / Weekly KSegmented toggle
          KSegmented<TimetableViewMode>(
            options: const [
              KSegmentOption(value: TimetableViewMode.today, label: 'Today'),
              KSegmentOption(value: TimetableViewMode.weekly, label: 'Weekly'),
            ],
            value: timetable.viewMode,
            onChanged: timetable.setViewMode,
          ),

          // 4. Weekly switcher + Mon–Sat day pills OR Today date header
          if (timetable.viewMode == TimetableViewMode.weekly) ...[
            const SizedBox(height: AppTokens.s12),
            _WeekSwitcherBar(
              weekMonday: timetable.selectedWeekMonday,
              onPrev: () => timetable.shiftWeek(-1),
              onThisWeek: timetable.jumpToThisWeek,
              onNext: () => timetable.shiftWeek(1),
            ),
            const SizedBox(height: AppTokens.s12),
            _DaySelectorStrip(
              weekMonday: timetable.selectedWeekMonday,
              selectedDay: timetable.selectedDay,
              countForDay: timetable.countSessionsOnDay,
              hasExceptionOnDay: timetable.hasExceptionOnDay,
              onSelectDay: (day) => _selectDayWithDirection(timetable, day),
            ),
          ] else ...[
            const SizedBox(height: AppTokens.s16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    DateTimeUtils.formatCampusDateFull(
                      DateTimeUtils.todayIst(),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTokens.tabular(AppTokens.label),
                  ),
                ),
                const SizedBox(width: AppTokens.s8),
                Text(
                  '${sessions.length} ${sessions.length == 1 ? 'session' : 'sessions'}',
                  style: AppTokens.tabular(AppTokens.meta),
                ),
              ],
            ),
          ],

          const SizedBox(height: AppTokens.s16),

          // 5. Lecture list / skeleton / empty / error states with directional day transition
          AnimatedSwitcher(
            duration: AppMotion.duration(context, AppMotion.base),
            reverseDuration: AppMotion.duration(context, AppMotion.exit),
            switchInCurve: AppMotion.baseCurve,
            switchOutCurve: AppMotion.exitCurve,
            layoutBuilder: (currentChild, previousChildren) {
              return Stack(
                alignment: Alignment.topCenter,
                children: [...previousChildren, ?currentChild],
              );
            },
            transitionBuilder: (child, animation) {
              if (AppMotion.isReduced(context)) return child;
              final isIncoming = child.key == listKey;
              final dir = isIncoming ? _daySlideDirection : -_daySlideDirection;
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
              key: listKey,
              child: _buildSessionSection(
                context: context,
                timetable: timetable,
                sessions: sessions,
                service: service,
                profile: profile,
              ),
            ),
          ),

          // 6. Subtle privacy footnote for students
          if (profile.isStudent) ...[
            const SizedBox(height: AppTokens.s12),
            const Text(
              'Scoped to your cohort & lab batch · Private faculty calendars remain protected by RLS.',
              textAlign: TextAlign.center,
              style: AppTokens.caption,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSessionSection({
    required BuildContext context,
    required TimetableProvider timetable,
    required List<LectureSession> sessions,
    required SupabaseService service,
    required UserProfile profile,
  }) {
    if (timetable.isLoading && sessions.isEmpty) {
      return const KSkeletonScope(
        child: Column(
          children: [
            KSkeletonCard(),
            SizedBox(height: AppTokens.s12),
            KSkeletonCard(),
            SizedBox(height: AppTokens.s12),
            KSkeletonCard(),
          ],
        ),
      );
    }

    if (timetable.error != null && sessions.isEmpty) {
      return EmptyStateView(
        icon: Icons.cloud_off_rounded,
        title: 'Could not load timetable',
        subtitle: timetable.error!,
        action: KButton.secondary(
          label: 'Retry',
          expand: false,
          onPressed: () => timetable.refreshAll(),
        ),
      );
    }

    if (sessions.isEmpty) {
      return EmptyStateView(
        icon: Icons.event_available_rounded,
        title: timetable.viewMode == TimetableViewMode.today
            ? 'No lectures scheduled today'
            : 'No lectures on ${DateTimeUtils.formatCampusDate(timetable.selectedDay)}',
        subtitle: timetable.viewMode == TimetableViewMode.today
            ? 'Switch to Weekly view to inspect upcoming days.'
            : 'Select another day above or switch weeks.',
        action: timetable.viewMode == TimetableViewMode.today
            ? KButton.secondary(
                label: 'Open Weekly View',
                expand: false,
                onPressed: () =>
                    timetable.setViewMode(TimetableViewMode.weekly),
              )
            : null,
      );
    }

    return StaggerScope(
      child: Column(
        children: [
          for (var i = 0; i < sessions.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.s12),
              child: StaggerIn(
                index: i,
                child: LectureCard(
                  session: sessions[i],
                  service: service,
                  viewerProfile: profile,
                  onTap: () => _openDetail(context, sessions[i]),
                ),
              ),
            ),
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
                showKSnack(
                  context,
                  'Reschedule poll created & cohort notified.',
                );
              }
            }
          : null,
    );
  }
}

/// Slim, high-clarity "Timetable updated" pill shown only when real changes exist.
class _LastUpdatedBar extends StatelessWidget {
  const _LastUpdatedBar({required this.latestUpdate, this.onTap});

  final DateTime latestUpdate;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final label =
        'Timetable updated · ${DateTimeUtils.formatTimestampIst(latestUpdate)}';

    return KCard(
      radius: AppTokens.rInput,
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.s12,
        vertical: AppTokens.s12 - 2,
      ),
      onTap: onTap,
      semanticLabel: '$label. Open change log.',
      child: Row(
        children: [
          const Icon(
            Icons.history_rounded,
            size: 16,
            color: AppTokens.goldDeep,
          ),
          const SizedBox(width: AppTokens.s8),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTokens.tabular(AppTokens.statusPill),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: AppTokens.s6),
            Text(
              'Log',
              style: AppTokens.statusPill.copyWith(color: AppTokens.goldDeep),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: AppTokens.goldDeep,
            ),
          ],
        ],
      ),
    );
  }
}

/// Banner shown to Students & CRs when their cohort timetable is provisional.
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
      padding: const EdgeInsets.all(AppTokens.s16),
      decoration: BoxDecoration(
        color: AppTokens.warnWash,
        borderRadius: BorderRadius.circular(AppTokens.rCard),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: AppTokens.warn,
          ),
          const SizedBox(width: AppTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Provisional Timetable$versionSuffix',
                  style: AppTokens.label.copyWith(color: AppTokens.warn),
                ),
                const SizedBox(height: AppTokens.s4),
                Text(
                  'Draft schedule published — rooms, timings, or TBA instructors may still be updated.',
                  style: AppTokens.meta.copyWith(color: AppTokens.ink),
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
      padding: const EdgeInsets.all(AppTokens.s16),
      decoration: BoxDecoration(
        color: AppTokens.goldWash,
        borderRadius: BorderRadius.circular(AppTokens.rCard),
      ),
      child: Row(
        children: [
          const Icon(Icons.tune_rounded, size: 20, color: AppTokens.goldDeep),
          const SizedBox(width: AppTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Choose Your Electives', style: AppTokens.label),
                const SizedBox(height: AppTokens.s4),
                Text(
                  '$electiveCount cohort ${electiveCount == 1 ? 'elective is' : 'electives are'} shown. Select yours to filter your timetable.',
                  style: AppTokens.caption.copyWith(color: AppTokens.inkSoft),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppTokens.s12),
          KButton.primary(
            label: 'Select',
            expand: false,
            height: AppTokens.touchMin,
            onPressed: onSelectElectives,
          ),
        ],
      ),
    );
  }
}

/// Tactile single-focus "Today's Commute Snapshot" card (Nielsen #1).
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

    final nowUtc = DateTimeUtils.istWallToUtc(DateTimeUtils.nowIst());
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

    return KCard(
      color: AppTokens.ink,
      radius: AppTokens.rCard,
      padding: const EdgeInsets.all(AppTokens.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.directions_bus_outlined,
                color: AppTokens.gold,
                size: 16,
              ),
              const SizedBox(width: AppTokens.s6),
              Text(
                'TODAY',
                style: AppTokens.eyebrow.copyWith(
                  color: AppTokens.canvas.withValues(alpha: 0.72),
                ),
              ),
              const Spacer(),
              Text(
                '$activeCount/${todaySessions.length} active',
                style: AppTokens.tabular(AppTokens.statusPill)
                    .copyWith(color: AppTokens.canvas),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.s8),
          Text(
            headline,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTokens.tabular(AppTokens.body).copyWith(
              color: (todaySessions.isNotEmpty && activeCount == 0)
                  ? AppTokens.dangerWash
                  : AppTokens.surface,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (alertParts.isNotEmpty) ...[
            const SizedBox(height: AppTokens.s8),
            Text(
              'Updates: ${alertParts.join(' · ')}',
              style: AppTokens.caption.copyWith(
                fontWeight: FontWeight.w700,
                color: AppTokens.gold,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Pinned Non-Routine Lecture Reminder banner for Faculty (Nielsen #6).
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
      padding: const EdgeInsets.all(AppTokens.s16),
      decoration: BoxDecoration(
        color: AppTokens.goldWash,
        borderRadius: BorderRadius.circular(AppTokens.rCard),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.push_pin_rounded, size: 16, color: AppTokens.goldDeep),
              SizedBox(width: AppTokens.s6),
              Expanded(
                child: Text(
                  'NON-ROUTINE REMINDER (NEXT 48H)',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTokens.eyebrowGold,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppTokens.s8),
          ...sessions.take(3).map((s) {
            final course = service.courseById(s.activeCourseId);
            final room = service.roomById(s.roomId);
            final courseText = course != null
                ? (s.isCovered
                      ? '${course.code} · ${course.name}'
                      : course.code)
                : '';
            final pill = KStatusPill.fromLectureStatus(s.status);
            return InkWell(
              onTap: () => onTapSession(s),
              borderRadius: BorderRadius.circular(AppTokens.rChip),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppTokens.s6),
                child: Row(
                  children: [
                    if (pill != null) ...[
                      pill,
                      const SizedBox(width: AppTokens.s8),
                    ],
                    Expanded(
                      child: Text(
                        '$courseText · ${DateTimeUtils.formatSlotSummary(s.sessionDate, s.startTime, s.endTime)} · ${room?.roomNumber ?? ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppTokens.tabular(AppTokens.meta).copyWith(
                          color: AppTokens.ink,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: AppTokens.inkSoft,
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

/// Tactile week row: 40px circular stone chevron buttons (inside 48px targets),
/// tabular range label, and a "This week" pill.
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
        _CircularWeekButton(
          icon: Icons.chevron_left_rounded,
          tooltip: 'Previous week',
          onTap: onPrev,
        ),
        const SizedBox(width: AppTokens.s8),
        Expanded(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  rangeLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTokens.tabular(AppTokens.button),
                ),
              ),
              const SizedBox(width: AppTokens.s8),
              Semantics(
                button: true,
                label: 'Jump to this week',
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onThisWeek();
                    },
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
                            vertical: AppTokens.s6,
                          ),
                          decoration: BoxDecoration(
                            color: AppTokens.goldWash,
                            borderRadius: BorderRadius.circular(
                              AppTokens.rStadium,
                            ),
                          ),
                          child: Text(
                            'This week',
                            maxLines: 1,
                            style: AppTokens.statusPill.copyWith(
                              color: AppTokens.goldDeep,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppTokens.s8),
        _CircularWeekButton(
          icon: Icons.chevron_right_rounded,
          tooltip: 'Next week',
          onTap: onNext,
        ),
      ],
    );
  }
}

class _CircularWeekButton extends StatelessWidget {
  const _CircularWeekButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap();
          },
          customBorder: const CircleBorder(),
          splashColor: AppTokens.splashGold,
          highlightColor: Colors.transparent,
          child: SizedBox(
            width: AppTokens.touchMin,
            height: AppTokens.touchMin,
            child: Center(
              child: Container(
                width: AppTokens.weekNavButtonSize,
                height: AppTokens.weekNavButtonSize,
                decoration: const BoxDecoration(
                  color: AppTokens.stone,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 22, color: AppTokens.ink),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 6-day Mon–Sat horizontal pill strip with 6px gaps (~48x64), tabular dates,
/// 1.5px goldDeep ring for Today, 4px session dots, and scale 1.04 -> 1 pop.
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
            padding: EdgeInsets.only(right: index < 5 ? AppTokens.s6 : 0),
            child: _DayPill(
              day: day,
              isSelected: isSelected,
              isToday: isToday,
              hasSessions: count > 0,
              hasAlert: hasAlert,
              onTap: () => onSelectDay(day),
            ),
          ),
        );
      }),
    );
  }
}

class _DayPill extends StatefulWidget {
  const _DayPill({
    required this.day,
    required this.isSelected,
    required this.isToday,
    required this.hasSessions,
    required this.hasAlert,
    required this.onTap,
  });

  final DateTime day;
  final bool isSelected;
  final bool isToday;
  final bool hasSessions;
  final bool hasAlert;
  final VoidCallback onTap;

  @override
  State<_DayPill> createState() => _DayPillState();
}

class _DayPillState extends State<_DayPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _popController;
  late final Animation<double> _popScale;

  @override
  void initState() {
    super.initState();
    _popController = AnimationController(
      vsync: this,
      duration: AppMotion.fast,
      value: 1,
    );
    _popScale = Tween<double>(begin: AppTokens.dayPillPopScale, end: 1.0)
        .animate(
          CurvedAnimation(parent: _popController, curve: AppMotion.fastCurve),
        );
  }

  @override
  void didUpdateWidget(covariant _DayPill oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isSelected && !oldWidget.isSelected) {
      if (AppMotion.isReduced(context)) {
        _popController.value = 1;
      } else {
        _popController.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _popController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dayShort = DateTimeUtils.weekdayShort(widget.day.weekday)
        .toUpperCase();
    final dotColor = !widget.hasSessions
        ? Colors.transparent
        : widget.isSelected
        ? AppTokens.gold
        : widget.hasAlert
        ? AppTokens.warn
        : AppTokens.inkSoft;

    return Semantics(
      button: true,
      selected: widget.isSelected,
      label:
          '${DateTimeUtils.formatCampusDate(widget.day)}${widget.isToday ? ', Today' : ''}',
      child: ScaleTransition(
        scale: _popScale,
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(AppTokens.rDayPill),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              HapticFeedback.selectionClick();
              widget.onTap();
            },
            borderRadius: BorderRadius.circular(AppTokens.rDayPill),
            splashColor: AppTokens.splashGold,
            highlightColor: Colors.transparent,
            child: AnimatedContainer(
              duration: AppMotion.duration(context, AppMotion.fast),
              curve: AppMotion.fastCurve,
              constraints: const BoxConstraints(
                minHeight: AppTokens.dayPillHeight,
              ),
              padding: const EdgeInsets.symmetric(vertical: AppTokens.s8),
              decoration: BoxDecoration(
                color: widget.isSelected ? AppTokens.ink : AppTokens.surface,
                borderRadius: BorderRadius.circular(AppTokens.rDayPill),
                border: widget.isToday && !widget.isSelected
                    ? Border.all(
                        color: AppTokens.goldDeep,
                        width: AppTokens.focusBorderWidth,
                      )
                    : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    dayShort,
                    maxLines: 1,
                    style: AppTokens.eyebrow.copyWith(
                      color: widget.isSelected
                          ? AppTokens.canvas.withValues(alpha: 0.72)
                          : AppTokens.inkSoft,
                    ),
                  ),
                  const SizedBox(height: AppTokens.s4),
                  Text(
                    '${widget.day.day}',
                    maxLines: 1,
                    style: AppTokens.dayNumber.copyWith(
                      color: widget.isSelected
                          ? AppTokens.canvas
                          : AppTokens.ink,
                    ),
                  ),
                  const SizedBox(height: AppTokens.s4),
                  Container(
                    width: AppTokens.dotSm,
                    height: AppTokens.dotSm,
                    decoration: BoxDecoration(
                      color: dotColor,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
