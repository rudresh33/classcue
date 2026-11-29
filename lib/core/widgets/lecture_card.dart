import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/supabase_service.dart';
import '../theme/app_tokens.dart';
import '../utils/date_time_utils.dart';
import 'k_card.dart';
import 'k_status_pill.dart';

/// Tactile editorial Lecture Card built on [KCard] (r22, borderless `elev1`).
///
/// - Computes `LIVE` and `NEXT` cues at build time from existing session fields
///   and the IST clock (zero timers, zero model changes).
/// - Renders a trailing [KStatusPill] ONLY for non-default statuses (never for
///   regular `scheduled` sessions) and a 3px gold left accent bar ONLY for
///   `LIVE` or `NEXT`.
/// - Preserves original-vs-updated strikethrough visibility and cohort/elective
///   cancellation messaging.
class LectureCard extends StatelessWidget {
  const LectureCard({
    super.key,
    required this.session,
    required this.service,
    required this.onTap,
    this.viewerProfile,
    this.showDate = false,
    this.extraPills = const [],
    this.trailingAction,
  });

  final LectureSession session;
  final SupabaseService service;
  final VoidCallback onTap;
  final UserProfile? viewerProfile;
  final bool showDate;
  final List<Widget> extraPills;
  final Widget? trailingAction;

  @override
  Widget build(BuildContext context) {
    final originalCourse = service.courseById(session.courseId);
    final coveringCourse = service.courseById(session.coveringCourseId);
    final room = service.roomById(session.roomId);
    final originalRoom = service.roomById(session.originalRoomId);
    final coveringFaculty = service.facultyById(session.coveringFacultyId);

    final isCancelledForCohort = service.isCoveredByOtherCohortForUser(
      session,
      viewerProfile,
    );
    final isUnenrolledElectiveCover = service
        .isCoveredByUnenrolledElectiveForUser(session, viewerProfile);
    final isCourseAwareCovered =
        session.isCovered &&
        session.coveringCourseId != null &&
        !isCancelledForCohort;
    final isEffectivelyCancelled = session.isCancelled || isCancelledForCohort;
    final isEffectivelyActive = session.isActive && !isCancelledForCohort;

    final Course? displayCourse = isCourseAwareCovered
        ? (coveringCourse ?? originalCourse)
        : originalCourse;

    // Build-time IST clock cues (zero timers)
    final nowIst = DateTimeUtils.nowIst();
    final todayIst = DateTimeUtils.todayIst();
    final nowUtc = DateTimeUtils.istWallToUtc(nowIst);
    final isToday = DateTimeUtils.isSameDay(session.sessionDate, todayIst);

    final isLive =
        isToday &&
        isEffectivelyActive &&
        !nowUtc.isBefore(session.startUtc) &&
        nowUtc.isBefore(session.endUtc);

    final minsUntilStart = session.startUtc.difference(nowUtc).inMinutes;
    final isNext =
        isToday &&
        isEffectivelyActive &&
        !isLive &&
        minsUntilStart >= 0 &&
        minsUntilStart <= 90;

    final showGoldBar = isLive || isNext;

    final sharedLabel = service.sharedCourseLabel(
      isCourseAwareCovered ? session.activeCourseId : session.courseId,
    );

    final showPartialCoverBadge =
        session.isPartiallyCovered && !isCancelledForCohort;
    final partialCoverLabel = showPartialCoverBadge
        ? 'Partial · ${DateTimeUtils.formatDurationLabel(session.startTime, session.endTime)} of ${DateTimeUtils.formatDurationLabel(session.preCoverageStartTime!, session.preCoverageEndTime!)}'
        : '';

    final hasInlineOriginalDiff =
        !isCancelledForCohort &&
        (session.hasOriginalSnapshot || session.isPartiallyCovered);

    final currentSlotLabel = showDate || session.hasOriginalSnapshot
        ? DateTimeUtils.formatSlotSummary(
            session.sessionDate,
            session.startTime,
            session.endTime,
          )
        : DateTimeUtils.formatTimeRange(session.startTime, session.endTime);

    final String? oldSlotInline = !hasInlineOriginalDiff
        ? null
        : session.isPartiallyCovered
        ? DateTimeUtils.formatTimeRange(
            session.preCoverageStartTime!,
            session.preCoverageEndTime!,
          )
        : '${DateTimeUtils.formatSlotSummary(session.originalDate!, session.originalStartTime!, session.originalEndTime!)}${session.isRoomChanged && originalRoom != null ? ' · ${originalRoom.roomNumber}' : ''}';

    final instructorLabel = isCancelledForCohort
        ? service.facultyDisplayLabel(session.facultyId)
        : isCourseAwareCovered && coveringFaculty != null
        ? coveringFaculty.displayLabel
        : coveringFaculty != null
        ? 'Covered by ${coveringFaculty.fullName}'
        : service.facultyDisplayLabel(session.facultyId);

    final isTbaWarn =
        session.isFacultyTba && !isCancelledForCohort && !isCourseAwareCovered;

    // Single trailing status pill ONLY for non-default states
    KStatusPill? trailingPill;
    if (isEffectivelyCancelled) {
      trailingPill = const KStatusPill(
        label: 'Cancelled',
        tone: KStatusTone.danger,
      );
    } else if (isLive) {
      trailingPill = const KStatusPill(
        label: 'Live',
        tone: KStatusTone.gold,
        showDot: true,
      );
    } else if (session.isPending) {
      trailingPill = const KStatusPill(
        label: 'Pending',
        tone: KStatusTone.warn,
      );
    } else if (session.isCovered) {
      trailingPill = KStatusPill(
        label: showPartialCoverBadge ? 'Partial Cover' : 'Covered',
        tone: KStatusTone.info,
      );
    } else if (session.isRescheduled) {
      trailingPill = const KStatusPill(
        label: 'Rescheduled',
        tone: KStatusTone.info,
      );
    } else if (session.isRoomChanged) {
      trailingPill = const KStatusPill(
        label: 'Room changed',
        tone: KStatusTone.warn,
      );
    } else if (session.isOpenForCoverage) {
      trailingPill = const KStatusPill(
        label: 'Coverage open',
        tone: KStatusTone.gold,
      );
    }

    // Secondary context chips (only when not already conveyed by trailingPill)
    final secondaryChips = <Widget>[
      if (showPartialCoverBadge)
        KStatusPill(label: partialCoverLabel, tone: KStatusTone.info),
      if (session.isPermanent)
        const KStatusPill(label: 'Permanent', tone: KStatusTone.warn),
      if (session.isRoomChanged && trailingPill?.label != 'Room changed')
        const KStatusPill(label: 'Room changed', tone: KStatusTone.warn),
      if (session.isOpenForCoverage && trailingPill?.label != 'Coverage open')
        const KStatusPill(label: 'Coverage open', tone: KStatusTone.gold),
      if (sharedLabel.isNotEmpty)
        KStatusPill(label: sharedLabel, tone: KStatusTone.gold),
      ...extraPills,
    ];

    // Muted visual palette for cancelled sessions (60% de-emphasis without Opacity subtree)
    final primaryInk = isEffectivelyCancelled
        ? AppTokens.ink.withValues(alpha: 0.6)
        : AppTokens.ink;
    final secondaryInk = isEffectivelyCancelled
        ? AppTokens.inkSoft.withValues(alpha: 0.6)
        : AppTokens.inkSoft;

    final eyebrowParts = <String>[
      room?.displayLabel ?? 'Room TBD',
      if (session.batch != 'ALL') 'Batch ${session.batch}',
    ];

    final cardBody = Padding(
      padding: const EdgeInsets.all(AppTokens.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // LIVE / NEXT gold eyebrow cue
          if (isLive || isNext) ...[
            Row(
              children: [
                if (isLive) ...[
                  Container(
                    width: AppTokens.dotMd,
                    height: AppTokens.dotMd,
                    decoration: const BoxDecoration(
                      color: AppTokens.gold,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: AppTokens.s6),
                ],
                Expanded(
                  child: Text(
                    isLive
                        ? 'LIVE NOW'
                        : 'NEXT · IN ${minsUntilStart <= 0 ? 1 : minsUntilStart} MIN',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTokens.tabular(AppTokens.eyebrowGold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppTokens.s6),
          ],

          // 1. EYEBROW ROW: Time · Room · Batch | Trailing non-default KStatusPill
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: currentSlotLabel,
                        style: AppTokens.tabular(AppTokens.label).copyWith(
                          color: hasInlineOriginalDiff
                              ? AppTokens.info
                              : primaryInk,
                        ),
                      ),
                      TextSpan(
                        text: ' · ${eyebrowParts.join(' · ')}',
                        style: AppTokens.meta.copyWith(
                          color:
                              session.isRoomChanged && !isEffectivelyCancelled
                              ? AppTokens.warn
                              : secondaryInk,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (trailingPill != null) ...[
                const SizedBox(width: AppTokens.s8),
                trailingPill,
              ],
            ],
          ),

          // Preserved original-vs-updated strikethrough inline diff
          if (oldSlotInline != null) ...[
            const SizedBox(height: AppTokens.s4),
            Text(
              oldSlotInline,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTokens.tabular(AppTokens.caption).copyWith(
                color: secondaryInk,
                decoration: TextDecoration.lineThrough,
              ),
            ),
          ],

          const SizedBox(height: AppTokens.s8),

          // 2. TITLE (17/w700, max 2 lines, struck when cancelled)
          Text(
            displayCourse?.name ?? 'Scheduled Lecture',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTokens.cardTitle.copyWith(
              color: primaryInk,
              decoration: isEffectivelyCancelled
                  ? TextDecoration.lineThrough
                  : null,
            ),
          ),

          if (isCancelledForCohort) ...[
            const SizedBox(height: AppTokens.s4),
            Text(
              isUnenrolledElectiveCover
                  ? 'Cancelled for you · Slot taken by another elective'
                  : 'Cancelled for your cohort · Slot taken by another cohort',
              style: AppTokens.caption.copyWith(
                fontWeight: FontWeight.w600,
                color: secondaryInk,
              ),
            ),
          ] else if (isCourseAwareCovered && originalCourse != null) ...[
            const SizedBox(height: AppTokens.s4),
            Text.rich(
              TextSpan(
                text: 'Taking cancelled ',
                style: AppTokens.caption,
                children: [
                  TextSpan(
                    text: '${originalCourse.code} · ${originalCourse.name}',
                    style: AppTokens.caption.copyWith(
                      decoration: TextDecoration.lineThrough,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const TextSpan(text: ' slot'),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],

          const SizedBox(height: AppTokens.s12),

          // 3. BOTTOM ROW: Faculty (16px icon + name or warn TBA) + Course Code stone chip
          Row(
            children: [
              Icon(
                isCourseAwareCovered
                    ? Icons.person_add_alt_1_rounded
                    : isTbaWarn
                    ? Icons.person_off_outlined
                    : Icons.person_outline_rounded,
                size: 16,
                color: isTbaWarn
                    ? AppTokens.warn
                    : isCourseAwareCovered
                    ? AppTokens.info
                    : secondaryInk,
              ),
              const SizedBox(width: AppTokens.s6),
              Expanded(
                child: Text(
                  instructorLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTokens.meta.copyWith(
                    color: isTbaWarn
                        ? AppTokens.warn
                        : isCourseAwareCovered && coveringFaculty != null
                        ? AppTokens.info
                        : secondaryInk,
                    fontWeight:
                        (isTbaWarn ||
                            (isCourseAwareCovered && coveringFaculty != null))
                        ? FontWeight.w700
                        : FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: AppTokens.s8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppTokens.s8,
                  vertical: AppTokens.s4,
                ),
                decoration: BoxDecoration(
                  color: AppTokens.stone,
                  borderRadius: BorderRadius.circular(AppTokens.rChip),
                ),
                child: Text(
                  displayCourse?.code ?? 'Course',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTokens.tabular(AppTokens.statusPill)
                      .copyWith(color: secondaryInk),
                ),
              ),
            ],
          ),

          if (secondaryChips.isNotEmpty) ...[
            const SizedBox(height: AppTokens.s8),
            Wrap(
              spacing: AppTokens.s6,
              runSpacing: AppTokens.s6,
              children: secondaryChips,
            ),
          ],

          if (session.reason != null && session.reason!.trim().isNotEmpty) ...[
            const SizedBox(height: AppTokens.s8),
            Text(
              session.reason!.trim(),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTokens.caption.copyWith(
                fontStyle: FontStyle.italic,
                color: secondaryInk,
              ),
            ),
          ],

          if (trailingAction != null) ...[
            const SizedBox(height: AppTokens.s12),
            trailingAction!,
          ],
        ],
      ),
    );

    return KCard(
      padding: EdgeInsets.zero,
      radius: AppTokens.rCard,
      onTap: onTap,
      semanticLabel:
          '${displayCourse?.name ?? 'Lecture'}, $currentSlotLabel, ${room?.displayLabel ?? 'Room TBD'}',
      child: showGoldBar
          ? IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(
                    width: AppTokens.accentBarWidth,
                    child: ColoredBox(color: AppTokens.gold),
                  ),
                  Expanded(child: cardBody),
                ],
              ),
            )
          : cardBody,
    );
  }
}
