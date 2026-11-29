import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../timetable/timetable_provider.dart';
import 'create_poll_sheet.dart';
import 'polls_provider.dart';

/// Polls Tab:
/// - Anonymous voting with live progress bars from `get_poll_results`
/// - CR/Faculty/Admin can create new polls (`+ New Poll` extended stadium FAB)
///   and close open polls as `Cancelled (Fallback)`
/// - Assigned Faculty & Admin ONLY see "Confirm Winning Slot" (never CRs,
///   covering faculty, or non-admin TBA sessions — Audit C1)
class PollsTab extends StatefulWidget {
  const PollsTab({super.key});

  @override
  State<PollsTab> createState() => _PollsTabState();
}

class _PollsTabState extends State<PollsTab> {
  bool _showClosed = false;
  String? _busyPollId;

  Future<void> _openCreatePoll() async {
    HapticFeedback.lightImpact();
    final created = await CreatePollSheet.show(context);
    if (created && mounted) {
      await context.read<PollsProvider>().refreshAll(silent: true);
      if (!mounted) return;
      showKSnack(context, 'Reschedule poll opened & notifications sent.');
    }
  }

  Future<void> _castVote(PollViewData data, PollOptionResult option) async {
    if (!data.isVotingOpen) return;
    if (option.votedByMe) return;

    HapticFeedback.selectionClick();
    setState(() => _busyPollId = data.poll.id);
    try {
      await context.read<PollsProvider>().vote(
        pollData: data,
        optionId: option.optionId,
      );
      if (!mounted) return;
      showKSnack(
        context,
        data.hasUserVoted
            ? 'Your anonymous vote has been updated.'
            : 'Your anonymous vote has been recorded.',
      );
    } catch (e) {
      if (!mounted) return;
      showKSnack(context, DateTimeUtils.prettifyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busyPollId = null);
    }
  }

  Future<void> _confirmWinningOption(PollViewData data) async {
    if (data.options.isEmpty) return;
    final service = context.read<AuthProvider>().service;

    final result = await showDialog<_ConfirmPollSelection>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ConfirmPollOptionDialog(data: data, service: service),
    );

    if (result == null || !mounted) return;

    setState(() => _busyPollId = data.poll.id);
    try {
      await context.read<PollsProvider>().confirmOption(
        pollId: data.poll.id,
        optionId: result.optionId,
        reason: result.reason,
        allowEarlyClose: result.allowEarlyClose,
      );
      if (!mounted) return;
      await context.read<TimetableProvider>().refreshAll(silent: true);
      if (!mounted) return;
      showKSnack(context, 'Winning slot confirmed & timetable updated!');
    } catch (e) {
      if (!mounted) return;
      showKSnack(context, DateTimeUtils.prettifyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busyPollId = null);
    }
  }

  Future<void> _closeAsFallback(PollViewData data) async {
    final confirmed = await ConfirmActionDialog.show(
      context,
      title: 'Close Poll as Cancelled (Fallback)?',
      subtitle: 'No proposed replacement slot will be confirmed. The poll will close with Cancelled (Fallback) status.',
      rows: [
        ConfirmationDetailRow(
          label: 'Votes Cast',
          value: '${data.totalVotes} anonymous votes',
        ),
      ],
      confirmLabel: 'Close as Fallback',
      confirmColor: AppTokens.danger,
    );
    if (!confirmed || !mounted) return;

    setState(() => _busyPollId = data.poll.id);
    try {
      await context.read<PollsProvider>().closeAsFallback(data.poll.id);
      if (!mounted) return;
      showKSnack(context, 'Poll closed as Cancelled (Fallback).');
    } catch (e) {
      if (!mounted) return;
      showKSnack(context, DateTimeUtils.prettifyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busyPollId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final pollsProvider = context.watch<PollsProvider>();
    final profile = auth.profile!;
    final list = _showClosed
        ? pollsProvider.closedPolls
        : pollsProvider.openPolls;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Stack(
      children: [
        RefreshIndicator(
          color: AppTokens.goldDeep,
          backgroundColor: AppTokens.surface,
          onRefresh: () => pollsProvider.refreshAll(),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              AppTokens.screenPadding,
              AppTokens.s12,
              AppTokens.screenPadding,
              bottomInset +
                  (profile.canCreatePolls
                      ? AppTokens.fabClearance
                      : AppTokens.s16),
            ),
            children: [
              KSegmented<bool>(
                options: [
                  KSegmentOption(
                    value: false,
                    label: 'Open (${pollsProvider.openPolls.length})',
                  ),
                  KSegmentOption(
                    value: true,
                    label: 'Closed (${pollsProvider.closedPolls.length})',
                  ),
                ],
                value: _showClosed,
                onChanged: (next) => setState(() => _showClosed = next),
              ),
              const SizedBox(height: AppTokens.s16),

              if (pollsProvider.isLoading && list.isEmpty)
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
              else if (pollsProvider.error != null && list.isEmpty)
                EmptyStateView(
                  icon: Icons.cloud_off_rounded,
                  title: 'Could not load polls',
                  subtitle: pollsProvider.error!,
                  action: KButton.secondary(
                    label: 'Retry',
                    expand: false,
                    onPressed: () => pollsProvider.refreshAll(),
                  ),
                )
              else if (list.isEmpty)
                EmptyStateView(
                  icon: Icons.how_to_vote_outlined,
                  title: _showClosed
                      ? 'No closed polls yet'
                      : 'No open reschedule polls',
                  subtitle: _showClosed
                      ? 'Confirmed, fallback-cancelled, and superseded polls appear here.'
                      : profile.canCreatePolls
                      ? 'Tap "+ New Poll" to collect anonymous student preferences for a replacement lecture slot.'
                      : 'When your CR or faculty proposes replacement slots for a cancelled class, you can vote anonymously here.',
                )
              else
                StaggerScope(
                  child: Column(
                    children: [
                      for (var i = 0; i < list.length; i++)
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppTokens.s12),
                          child: StaggerIn(
                            index: i,
                            child: _PollCard(
                              data: list[i],
                              profile: profile,
                              service: auth.service,
                              isBusy: _busyPollId == list[i].poll.id,
                              onVote: (opt) => _castVote(list[i], opt),
                              onConfirm: () => _confirmWinningOption(list[i]),
                              onCloseFallback: () => _closeAsFallback(list[i]),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (profile.canCreatePolls)
          Positioned(
            right: AppTokens.screenPadding,
            bottom: bottomInset,
            child: FloatingActionButton.extended(
              onPressed: _openCreatePoll,
              backgroundColor: AppTokens.ink,
              foregroundColor: AppTokens.canvas,
              elevation: 4,
              shape: const StadiumBorder(),
              icon: const Icon(Icons.add_rounded, color: AppTokens.gold),
              label: Text(
                'New Poll',
                style: AppTokens.button.copyWith(color: AppTokens.canvas),
              ),
            ),
          ),
      ],
    );
  }
}

class _PollCard extends StatelessWidget {
  const _PollCard({
    required this.data,
    required this.profile,
    required this.service,
    required this.isBusy,
    required this.onVote,
    required this.onConfirm,
    required this.onCloseFallback,
  });

  final PollViewData data;
  final UserProfile profile;
  final dynamic service;
  final bool isBusy;
  final ValueChanged<PollOptionResult> onVote;
  final VoidCallback onConfirm;
  final VoidCallback onCloseFallback;

  bool get _canConfirm {
    if (!data.poll.isOpen ||
        data.isStale ||
        data.poll.isPastConfirmationWindow) {
      return false;
    }
    // Audit C1 + TBA: ONLY active primary faculty or Admin can confirm polls
    // (explicitly excludes CRs, covering faculty, and non-admin TBA sessions).
    if (profile.isAdmin) return true;
    if (profile.isFaculty && data.session != null) {
      return data.session!.facultyId != null &&
          data.session!.facultyId == profile.id;
    }
    return false;
  }

  bool get _canCloseFallback {
    if (!data.poll.isOpen) return false;
    if (profile.isAdmin) return true;
    if (data.poll.createdBy == profile.id) return true;
    if (profile.isFaculty && data.session != null) {
      return data.session!.facultyId != null &&
          data.session!.facultyId == profile.id;
    }
    return false;
  }

  KStatusPill _buildPollStatusPill() {
    switch (data.poll.status) {
      case 'open':
        return data.isVotingOpen
            ? const KStatusPill(label: 'Voting Open', tone: KStatusTone.success)
            : const KStatusPill(
                label: 'Awaiting Confirmation',
                tone: KStatusTone.warn,
              );
      case 'confirmed':
        return const KStatusPill(label: 'Confirmed', tone: KStatusTone.info);
      case 'cancelled_fallback':
        return const KStatusPill(label: 'Fallback', tone: KStatusTone.danger);
      case 'superseded':
        return const KStatusPill(
          label: 'Superseded',
          tone: KStatusTone.neutral,
        );
      default:
        return const KStatusPill(label: 'Open', tone: KStatusTone.neutral);
    }
  }

  @override
  Widget build(BuildContext context) {
    final session = data.session;
    final course = session != null
        ? service.courseById(session.courseId)
        : null;
    final total = data.totalVotes;

    return KCard(
      padding: const EdgeInsets.all(AppTokens.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      (course?.code ?? 'RESCHEDULE POLL').toUpperCase(),
                      style: AppTokens.eyebrowGold,
                    ),
                    const SizedBox(height: AppTokens.s4),
                    Text(
                      course?.name ?? 'Replacement Slot Poll',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTokens.cardTitle,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppTokens.s8),
              _buildPollStatusPill(),
            ],
          ),

          if (session != null) ...[
            const SizedBox(height: AppTokens.s8),
            // Audit C6: Always display originalDate/originalStartTime/originalEndTime when present
            Text(
              'Original slot: ${DateTimeUtils.formatSlotSummary(session.originalDate ?? session.sessionDate, session.originalStartTime ?? session.preCoverageStartTime ?? session.startTime, session.originalEndTime ?? session.preCoverageEndTime ?? session.endTime)}${session.batch != 'ALL' ? ' · Batch ${session.batch}' : ''}',
              style: AppTokens.tabular(AppTokens.meta),
            ),
            if (session.isFacultyTba) ...[
              const SizedBox(height: AppTokens.s6),
              const KStatusPill(
                label: 'Faculty TBA · Admin confirmation required',
                icon: Icons.person_off_outlined,
                tone: KStatusTone.warn,
              ),
            ],
          ],

          const SizedBox(height: AppTokens.s4),
          Text(
            data.isVotingOpen
                ? 'Voting closes ${DateTimeUtils.formatTimestampIst(data.poll.closesAt)} · $total anonymous ${total == 1 ? 'vote' : 'votes'}'
                : 'Closed ${DateTimeUtils.formatTimestampIst(data.poll.closesAt)} · $total anonymous ${total == 1 ? 'vote' : 'votes'}',
            style: AppTokens.tabular(AppTokens.caption),
          ),

          if (data.poll.isOpen && data.poll.isPastConfirmationWindow) ...[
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
                    Icons.timer_off_outlined,
                    size: 16,
                    color: AppTokens.danger,
                  ),
                  const SizedBox(width: AppTokens.s8),
                  Expanded(
                    child: Text(
                      'Voting closed more than 48 hours ago. This poll can no longer be confirmed—close as Cancelled (Fallback) or open a new poll.',
                      style: AppTokens.caption.copyWith(
                        color: AppTokens.danger,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (data.poll.isOpen && data.isStale) ...[
            const SizedBox(height: AppTokens.s12),
            Container(
              padding: const EdgeInsets.all(AppTokens.s12),
              decoration: BoxDecoration(
                color: AppTokens.warnWash,
                borderRadius: BorderRadius.circular(AppTokens.rInput),
              ),
              child: Text(
                'This lecture session was modified after this poll was created. Close as fallback and create a fresh poll if needed.',
                style: AppTokens.caption.copyWith(color: AppTokens.warn),
              ),
            ),
          ],

          const SizedBox(height: AppTokens.s12),

          // Poll option rows (warm stone sub-surfaces — never a card inside a card)
          ...data.options.map((opt) {
            final pct = total == 0 ? 0.0 : opt.voteCount / total;
            final room = service.roomById(opt.proposedRoomId);
            final canTapToVote =
                profile.canVoteInPolls && data.isVotingOpen && !isBusy;
            final bg = opt.isSelected
                ? AppTokens.infoWash
                : opt.votedByMe
                ? AppTokens.goldWash
                : AppTokens.stone;

            return Padding(
              padding: const EdgeInsets.only(bottom: AppTokens.s8),
              child: Material(
                color: bg,
                borderRadius: BorderRadius.circular(AppTokens.rInput),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: canTapToVote ? () => onVote(opt) : null,
                  splashColor: AppTokens.splashGold,
                  highlightColor: Colors.transparent,
                  child: AnimatedContainer(
                    duration: AppMotion.duration(context, AppMotion.fast),
                    curve: AppMotion.fastCurve,
                    padding: const EdgeInsets.all(AppTokens.s12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppTokens.rInput),
                      border: (opt.votedByMe || opt.isSelected)
                          ? Border.all(
                              color: opt.isSelected
                                  ? AppTokens.info
                                  : AppTokens.goldDeep,
                              width: AppTokens.focusBorderWidth,
                            )
                          : null,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (opt.isSelected)
                              const Icon(
                                Icons.verified_rounded,
                                size: 18,
                                color: AppTokens.info,
                              )
                            else if (profile.canVoteInPolls &&
                                data.isVotingOpen)
                              Icon(
                                opt.votedByMe
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked_rounded,
                                size: 18,
                                color: opt.votedByMe
                                    ? AppTokens.goldDeep
                                    : AppTokens.inkSoft,
                              ),
                            if (opt.isSelected ||
                                (profile.canVoteInPolls && data.isVotingOpen))
                              const SizedBox(width: AppTokens.s8),
                            Expanded(
                              child: Text(
                                DateTimeUtils.formatSlotSummary(
                                  opt.proposedDate,
                                  opt.proposedStartTime,
                                  opt.proposedEndTime,
                                ),
                                style: AppTokens.tabular(AppTokens.label),
                              ),
                            ),
                            const SizedBox(width: AppTokens.s8),
                            Text(
                              '${opt.voteCount} (${(pct * 100).round()}%)',
                              style: AppTokens.tabular(AppTokens.statusPill),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppTokens.s4),
                        Wrap(
                          spacing: AppTokens.s6,
                          runSpacing: AppTokens.s4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              room?.displayLabel ?? 'Same room as original',
                              style: AppTokens.caption,
                            ),
                            if (opt.votedByMe)
                              Text(
                                '· Your vote',
                                style: AppTokens.caption.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppTokens.goldDeep,
                                ),
                              ),
                            if (opt.isSelected)
                              Text(
                                '· Confirmed Winner',
                                style: AppTokens.caption.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: AppTokens.info,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: AppTokens.s8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(
                            AppTokens.rStadium,
                          ),
                          child: LinearProgressIndicator(
                            value: pct,
                            minHeight: 6,
                            backgroundColor: AppTokens.surface,
                            color: opt.isSelected
                                ? AppTokens.info
                                : AppTokens.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }),

          if (_canConfirm || _canCloseFallback) ...[
            const SizedBox(height: AppTokens.s8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_canConfirm)
                  KButton.primary(
                    icon: Icons.verified_outlined,
                    label: 'Confirm Winning Slot',
                    loading: isBusy,
                    onPressed: isBusy ? null : onConfirm,
                  ),
                if (_canConfirm && _canCloseFallback)
                  const SizedBox(height: AppTokens.s8),
                if (_canCloseFallback)
                  KButton.softDanger(
                    icon: Icons.event_busy_outlined,
                    label: 'Cancelled (Fallback)',
                    onPressed: isBusy ? null : onCloseFallback,
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _ConfirmPollSelection {
  const _ConfirmPollSelection({
    required this.optionId,
    required this.reason,
    required this.allowEarlyClose,
  });

  final String optionId;
  final String reason;
  final bool allowEarlyClose;
}

/// Stateful dialog that owns and disposes its own `TextEditingController` cleanly
/// after the dialog exit animation completes (Audit C6).
class _ConfirmPollOptionDialog extends StatefulWidget {
  const _ConfirmPollOptionDialog({required this.data, required this.service});

  final PollViewData data;
  final dynamic service;

  @override
  State<_ConfirmPollOptionDialog> createState() =>
      _ConfirmPollOptionDialogState();
}

class _ConfirmPollOptionDialogState extends State<_ConfirmPollOptionDialog> {
  late String _selectedOptionId;
  late bool _allowEarlyClose;
  late final TextEditingController _reasonCtrl;

  @override
  void initState() {
    super.initState();
    final sorted = [...widget.data.options]
      ..sort((a, b) => b.voteCount.compareTo(a.voteCount));
    _selectedOptionId = sorted.first.optionId;
    _allowEarlyClose = !widget.data.isVotingOpen;
    _reasonCtrl = TextEditingController(
      text: 'Confirmed via class reschedule poll',
    );
  }

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final votingOpenNow = widget.data.isVotingOpen;

    return AlertDialog(
      backgroundColor: AppTokens.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppTokens.rHero),
      ),
      title: const Text(
        'Confirm Replacement Slot',
        style: AppTokens.emptyTitle,
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Select the slot to confirm. The lecture session will be moved atomically after conflict verification.',
              style: AppTokens.meta,
            ),
            const SizedBox(height: AppTokens.s12),
            ...widget.data.options.map((opt) {
              final room = widget.service.roomById(opt.proposedRoomId);
              final isChosen = opt.optionId == _selectedOptionId;
              return Padding(
                padding: const EdgeInsets.only(bottom: AppTokens.s8),
                child: Material(
                  color: isChosen ? AppTokens.goldWash : AppTokens.stone,
                  borderRadius: BorderRadius.circular(AppTokens.rInput),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _selectedOptionId = opt.optionId);
                    },
                    child: Container(
                      padding: const EdgeInsets.all(AppTokens.s12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppTokens.rInput),
                        border: isChosen
                            ? Border.all(
                                color: AppTokens.goldDeep,
                                width: AppTokens.focusBorderWidth,
                              )
                            : null,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            isChosen
                                ? Icons.radio_button_checked_rounded
                                : Icons.radio_button_off_rounded,
                            size: 20,
                            color: isChosen
                                ? AppTokens.goldDeep
                                : AppTokens.inkSoft,
                          ),
                          const SizedBox(width: AppTokens.s12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  DateTimeUtils.formatSlotSummary(
                                    opt.proposedDate,
                                    opt.proposedStartTime,
                                    opt.proposedEndTime,
                                  ),
                                  style: AppTokens.tabular(AppTokens.label),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '${room?.displayLabel ?? 'Original room'} · ${opt.voteCount} ${opt.voteCount == 1 ? 'vote' : 'votes'}',
                                  style: AppTokens.tabular(AppTokens.caption),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }),
            const SizedBox(height: AppTokens.s8),
            KField(
              controller: _reasonCtrl,
              label: 'Confirmation note',
              textInputAction: TextInputAction.done,
            ),
            if (votingOpenNow) ...[
              const SizedBox(height: AppTokens.s8),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Close voting early & confirm now',
                  style: AppTokens.label,
                ),
                subtitle: Text(
                  'Voting is scheduled to close ${DateTimeUtils.formatTimestampIst(widget.data.poll.closesAt)}.',
                  style: AppTokens.tabular(AppTokens.caption),
                ),
                value: _allowEarlyClose,
                onChanged: (v) => setState(() => _allowEarlyClose = v ?? false),
              ),
            ],
          ],
        ),
      ),
      actions: [
        KButton.text(
          label: 'Cancel',
          onPressed: () => Navigator.of(context).pop(null),
        ),
        KButton.primary(
          label: 'Confirm Slot',
          expand: false,
          onPressed: (votingOpenNow && !_allowEarlyClose)
              ? null
              : () => Navigator.of(context).pop(
                  _ConfirmPollSelection(
                    optionId: _selectedOptionId,
                    reason: _reasonCtrl.text,
                    allowEarlyClose: votingOpenNow ? _allowEarlyClose : false,
                  ),
                ),
        ),
      ],
    );
  }
}
