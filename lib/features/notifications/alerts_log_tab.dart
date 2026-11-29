import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_provider.dart';
import 'notifications_provider.dart';

enum _AlertsSection { notifications, changeLog }

/// Alerts & Log Tab with KSegmented switch between Notifications (tap to mark
/// read, "Mark all read" action) and filterable Timetable Change History audit trail.
class AlertsLogTab extends StatefulWidget {
  const AlertsLogTab({super.key, this.openChangeLogTick = 0});

  /// Incrementing this counter switches the tab directly to the Change Log segment.
  final int openChangeLogTick;

  @override
  State<AlertsLogTab> createState() => _AlertsLogTabState();
}

class _AlertsLogTabState extends State<AlertsLogTab> {
  static const List<(String, String)> _historyFilters = [
    ('all', 'All'),
    ('cancel', 'Cancelled'),
    ('reschedule', 'Rescheduled'),
    ('room_change', 'Room'),
    ('cover_opt_in', 'Covered'),
    ('permanent_update', 'Permanent'),
    ('status_update', 'Restored / Status'),
    ('undo', 'Undo'),
  ];

  _AlertsSection _section = _AlertsSection.notifications;
  String _historyFilter = 'all';

  @override
  void didUpdateWidget(covariant AlertsLogTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openChangeLogTick != oldWidget.openChangeLogTick &&
        widget.openChangeLogTick > 0) {
      setState(() => _section = _AlertsSection.changeLog);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final provider = context.watch<NotificationsProvider>();
    final profile = auth.profile!;
    final service = auth.service;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    final filteredHistory = _historyFilter == 'all'
        ? provider.history
        : provider.history
              .where((h) => h.actionType == _historyFilter)
              .toList();

    final selectedFilterItem = _historyFilters.firstWhere(
      (item) => item.$1 == _historyFilter,
      orElse: () => _historyFilters.first,
    );

    return RefreshIndicator(
      color: AppTokens.goldDeep,
      backgroundColor: AppTokens.surface,
      onRefresh: () => provider.refreshAll(),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          AppTokens.screenPadding,
          AppTokens.s12,
          AppTokens.screenPadding,
          bottomInset + AppTokens.s16,
        ),
        children: [
          KSegmented<_AlertsSection>(
            options: [
              KSegmentOption(
                value: _AlertsSection.notifications,
                label: provider.unreadCount > 0
                    ? 'Notifications (${provider.unreadCount})'
                    : 'Notifications',
              ),
              KSegmentOption(
                value: _AlertsSection.changeLog,
                label: provider.history.isNotEmpty
                    ? 'Change Log (${provider.history.length})'
                    : 'Change Log',
              ),
            ],
            value: _section,
            onChanged: (next) => setState(() => _section = next),
          ),
          const SizedBox(height: AppTokens.s16),

          if (_section == _AlertsSection.notifications) ...[
            if (provider.unreadCount > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: AppTokens.s12),
                child: Row(
                  children: [
                    Text(
                      '${provider.unreadCount} unread',
                      style: AppTokens.tabular(AppTokens.label)
                          .copyWith(color: AppTokens.goldDeep),
                    ),
                    const Spacer(),
                    KButton.text(
                      icon: Icons.done_all_rounded,
                      label: 'Mark all read',
                      foregroundColor: AppTokens.goldDeep,
                      onPressed: () async {
                        await provider.markAllRead();
                        if (context.mounted) {
                          showKSnack(
                            context,
                            'All notifications marked as read.',
                          );
                        }
                      },
                    ),
                  ],
                ),
              ),
            if (provider.isLoading && provider.notifications.isEmpty)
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
            else if (provider.notifications.isEmpty)
              const EmptyStateView(
                icon: Icons.notifications_none_rounded,
                title: 'All caught up',
                subtitle: 'Cancellations, reschedules, room changes, coverage openings, and new polls will appear here in real time.',
              )
            else
              StaggerScope(
                child: Column(
                  children: [
                    for (var i = 0; i < provider.notifications.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppTokens.s12),
                        child: StaggerIn(
                          index: i,
                          child: _NotificationCard(
                            notification: provider.notifications[i],
                            onTap: () =>
                                provider.markRead(provider.notifications[i]),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ] else ...[
            KPillGroup<(String, String)>(
              items: _historyFilters,
              itemLabel: (item) => item.$2,
              selectedValues: {selectedFilterItem},
              scrollable: true,
              onToggle: (item) => setState(() => _historyFilter = item.$1),
            ),
            const SizedBox(height: AppTokens.s12),
            if (provider.isLoading && filteredHistory.isEmpty)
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
            else if (filteredHistory.isEmpty)
              const EmptyStateView(
                icon: Icons.history_toggle_off_rounded,
                title: 'No timetable changes logged',
                subtitle: 'Every cancellation, reschedule, room change, coverage opt-in, and undo is permanently audited here.',
              )
            else
              StaggerScope(
                child: Column(
                  children: [
                    for (var i = 0; i < filteredHistory.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppTokens.s12),
                        child: StaggerIn(
                          index: i,
                          child: _buildHistoryCard(
                            entry: filteredHistory[i],
                            service: service,
                            profile: profile,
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

  Widget _buildHistoryCard({
    required ChangeHistoryEntry entry,
    required dynamic service,
    required UserProfile profile,
  }) {
    final courseId =
        (entry.actionType == 'cover_opt_in'
            ? entry.newState['covering_course_id'] as String?
            : null) ??
        entry.newState['course_id'] as String? ??
        entry.previousState['course_id'] as String?;
    final course = service.courseById(courseId);
    final actor = service.resolveActorName(
      entry.changedBy,
      currentUid: profile.id,
    );
    return _HistoryCard(
      entry: entry,
      courseLabel: course != null
          ? '${course.code} — ${course.name}'
          : 'Lecture Session',
      actorName: actor,
      roomLookup: (id) => service.roomById(id)?.roomNumber,
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({required this.notification, required this.onTap});

  final AppNotification notification;
  final VoidCallback onTap;

  ({String label, KStatusTone tone}) get _badgeSpec {
    switch (notification.type) {
      case 'cancellation':
        return (label: 'Cancelled', tone: KStatusTone.danger);
      case 'reschedule':
        return (label: 'Rescheduled', tone: KStatusTone.warn);
      case 'room_change':
        return (label: 'Room changed', tone: KStatusTone.info);
      case 'coverage_open':
        return (label: 'Coverage', tone: KStatusTone.gold);
      case 'poll':
        return (label: 'New poll', tone: KStatusTone.neutral);
      default:
        return (label: 'Update', tone: KStatusTone.neutral);
    }
  }

  @override
  Widget build(BuildContext context) {
    final unread = !notification.isRead;
    final badge = _badgeSpec;

    return KCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppTokens.s16),
      semanticLabel:
          '${unread ? 'Unread ' : ''}${notification.title}. ${notification.body}',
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
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (unread) ...[
                      Container(
                        width: AppTokens.dotMd,
                        height: AppTokens.dotMd,
                        decoration: const BoxDecoration(
                          color: AppTokens.gold,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: AppTokens.s8),
                    ],
                    KStatusPill(label: badge.label, tone: badge.tone),
                  ],
                ),
                Text(
                  DateTimeUtils.formatRelativeIst(notification.createdAt),
                  style: AppTokens.tabular(AppTokens.caption),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppTokens.s8),
          Text(
            notification.title,
            style: unread
                ? AppTokens.listTitle
                : AppTokens.body.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: AppTokens.s4),
          Text(notification.body, style: AppTokens.meta),
          const SizedBox(height: AppTokens.s8),
          Text(
            DateTimeUtils.formatTimestampIst(notification.createdAt),
            style: AppTokens.tabular(AppTokens.caption),
          ),
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({
    required this.entry,
    required this.courseLabel,
    required this.actorName,
    required this.roomLookup,
  });

  final ChangeHistoryEntry entry;
  final String courseLabel;
  final String actorName;
  final String? Function(String?) roomLookup;

  KStatusTone get _tone {
    switch (entry.actionType) {
      case 'cancel':
        return KStatusTone.danger;
      case 'reschedule':
      case 'undo':
        return KStatusTone.warn;
      case 'room_change':
        return KStatusTone.info;
      case 'cover_opt_in':
      case 'permanent_update':
        return KStatusTone.gold;
      default:
        return KStatusTone.neutral;
    }
  }

  @override
  Widget build(BuildContext context) {
    final prevStatus = entry.previousState['status'] as String? ?? '';
    final newStatus = entry.newState['status'] as String? ?? '';
    final newDate = entry.newState['session_date'] as String?;
    final newStart = entry.newState['start_time'] as String?;
    final newRoom = roomLookup(entry.newState['room_id'] as String?);

    return KCard(
      padding: const EdgeInsets.all(AppTokens.s16),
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
                    KStatusPill(label: entry.actionLabel, tone: _tone),
                    if (entry.isUndone)
                      const KStatusPill(
                        label: 'Reverted',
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
          const SizedBox(height: AppTokens.s8),
          Text(courseLabel, style: AppTokens.listTitle),
          const SizedBox(height: AppTokens.s4),
          Text(
            'Updated by $actorName · $prevStatus → $newStatus'
            '${newDate != null ? ' · $newDate' : ''}'
            '${newStart != null ? ' ${DateTimeUtils.formatSqlTime(newStart)}' : ''}'
            '${newRoom != null ? ' · $newRoom' : ''}',
            style: AppTokens.tabular(AppTokens.meta),
          ),
          if (entry.reason != null && entry.reason!.trim().isNotEmpty) ...[
            const SizedBox(height: AppTokens.s6),
            Text(
              'Note: ${entry.reason!.trim()}',
              style: AppTokens.caption.copyWith(fontStyle: FontStyle.italic),
            ),
          ],
        ],
      ),
    );
  }
}
