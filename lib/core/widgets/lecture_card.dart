import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../services/supabase_service.dart';
import '../theme/app_theme.dart';
import '../utils/date_time_utils.dart';
import 'status_badge.dart';

/// Clean 3-row Lecture Card preserving all Design Thinking visibility cues:
/// 1. Top row: Course code + name on the left, single semantic `StatusBadge` on the right.
/// 2. Middle row: Crisp time + room line, showing struck-through original timing/room inline
///    ONLY when changed or partially covered.
/// 3. Bottom row: Compact instructor + essential pills only (`B1`/`B2`, `Partial Cover`,
///    `Permanent`, `Room Changed`, `Open for Coverage`, `Shared`) and `reason` only when non-empty.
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
    final faculty = service.facultyById(session.facultyId);
    final coveringFaculty = service.facultyById(session.coveringFacultyId);

    final bool isCancelledForCohort = service.isCoveredByOtherCohortForUser(
      session,
      viewerProfile,
    );
    final bool isCourseAwareCovered =
        session.isCovered &&
        session.coveringCourseId != null &&
        !isCancelledForCohort;

    final Course? displayCourse = isCourseAwareCovered
        ? (coveringCourse ?? originalCourse)
        : originalCourse;

    final String effectiveStatus = isCancelledForCohort
        ? 'cancelled'
        : session.status;
    final bool strikeTitle = session.isCancelled || isCancelledForCohort;

    final String sharedLabel = service.sharedCourseLabel(
      isCourseAwareCovered ? session.activeCourseId : session.courseId,
    );
    final style = AppTheme.statusStyleFor(effectiveStatus);

    final bool showPartialCoverBadge =
        session.isPartiallyCovered && !isCancelledForCohort;
    final String partialCoverLabel = showPartialCoverBadge
        ? 'Partial Cover · ${DateTimeUtils.formatDurationLabel(session.startTime, session.endTime)} of ${DateTimeUtils.formatDurationLabel(session.preCoverageStartTime!, session.preCoverageEndTime!)}'
        : '';

    final bool hasInlineOriginalDiff =
        !isCancelledForCohort &&
        (session.hasOriginalSnapshot || session.isPartiallyCovered);

    final String currentSlotLabel = showDate || session.hasOriginalSnapshot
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

    final String instructorLabel = isCancelledForCohort
        ? (faculty?.displayLabel ?? 'Assigned Faculty')
        : isCourseAwareCovered && coveringFaculty != null
        ? coveringFaculty.displayLabel
        : coveringFaculty != null
        ? 'Covered by ${coveringFaculty.fullName}'
        : (faculty?.displayLabel ?? 'Assigned Faculty');

    final essentialPills = <Widget>[
      if (session.batch != 'ALL')
        InfoPill(
          label: 'Batch ${session.batch}',
          icon: Icons.science_outlined,
          foreground: const Color(0xFF0F766E),
          background: const Color(0xFFCCFBF1),
          border: const Color(0xFF5EEAD4),
        ),
      if (showPartialCoverBadge)
        InfoPill(
          label: partialCoverLabel,
          icon: Icons.pie_chart_outline_rounded,
          foreground: const Color(0xFF0F766E),
          background: const Color(0xFFCCFBF1),
          border: const Color(0xFF5EEAD4),
        ),
      if (session.isPermanent)
        const InfoPill(
          label: 'Permanent',
          icon: Icons.repeat_rounded,
          foreground: Color(0xFF7C2D12),
          background: Color(0xFFFFEDD5),
          border: Color(0xFFFDBA74),
        ),
      if (session.isRoomChanged)
        const InfoPill(
          label: 'Room Changed',
          icon: Icons.swap_horiz_rounded,
          foreground: Color(0xFFB45309),
          background: Color(0xFFFEF3C7),
          border: Color(0xFFFCD34D),
        ),
      if (session.isOpenForCoverage)
        const InfoPill(
          label: 'Open for Coverage',
          icon: Icons.volunteer_activism_outlined,
          foreground: Color(0xFF6D28D9),
          background: Color(0xFFEDE9FE),
          border: Color(0xFFC4B5FD),
        ),
      if (sharedLabel.isNotEmpty)
        InfoPill(
          label: sharedLabel,
          icon: Icons.groups_outlined,
          foreground: const Color(0xFF4338CA),
          background: const Color(0xFFEEF2FF),
          border: const Color(0xFFC7D2FE),
        ),
      ...extraPills,
    ];

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: style.foreground, width: 4)),
          ),
          padding: const EdgeInsets.fromLTRB(14, 11, 14, 11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. TOP ROW: Course code + name | StatusBadge
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayCourse?.code ?? 'Course',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: isCourseAwareCovered
                                ? AppTheme.coveredStyle.foreground
                                : AppTheme.primaryIndigo,
                            letterSpacing: 0.3,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          displayCourse?.name ?? 'Scheduled Lecture',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: strikeTitle
                                ? AppTheme.inkMuted
                                : AppTheme.inkPrimary,
                            decoration: strikeTitle
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusBadge.lecture(effectiveStatus, compact: true),
                ],
              ),

              if (isCancelledForCohort) ...[
                const SizedBox(height: 4),
                const Text(
                  'Cancelled for your cohort · Slot taken by another cohort',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkMuted,
                  ),
                ),
              ] else if (isCourseAwareCovered && originalCourse != null) ...[
                const SizedBox(height: 3),
                Text.rich(
                  TextSpan(
                    text: 'Taking cancelled ',
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppTheme.inkMuted,
                    ),
                    children: [
                      TextSpan(
                        text: '${originalCourse.code} · ${originalCourse.name}',
                        style: const TextStyle(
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

              const SizedBox(height: 8),

              // 2. MIDDLE ROW: Crisp time + room line (inline strikethrough ONLY when changed/partial)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.access_time_rounded,
                        size: 14,
                        color: hasInlineOriginalDiff
                            ? AppTheme.rescheduledStyle.foreground
                            : AppTheme.secondarySlate,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        currentSlotLabel,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: hasInlineOriginalDiff
                              ? const Color(0xFF1E3A8A)
                              : AppTheme.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        (room?.isLab ?? false)
                            ? Icons.computer_rounded
                            : Icons.meeting_room_outlined,
                        size: 14,
                        color: session.isRoomChanged
                            ? AppTheme.pendingStyle.foreground
                            : AppTheme.secondarySlate,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        room?.displayLabel ?? 'Room TBD',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: session.isRoomChanged
                              ? AppTheme.pendingStyle.foreground
                              : AppTheme.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                  if (oldSlotInline != null)
                    Text(
                      oldSlotInline,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.inkMuted,
                        decoration: TextDecoration.lineThrough,
                      ),
                    ),
                ],
              ),

              const SizedBox(height: 7),

              // 3. BOTTOM ROW: Compact instructor + essential pills only + non-empty reason
              Row(
                children: [
                  Icon(
                    isCourseAwareCovered
                        ? Icons.person_add_alt_1_rounded
                        : Icons.person_outline_rounded,
                    size: 14,
                    color: isCourseAwareCovered
                        ? AppTheme.coveredStyle.foreground
                        : AppTheme.inkMuted,
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      instructorLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: isCourseAwareCovered && coveringFaculty != null
                            ? AppTheme.coveredStyle.foreground
                            : AppTheme.inkMuted,
                        fontWeight:
                            isCourseAwareCovered && coveringFaculty != null
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),

              if (essentialPills.isNotEmpty) ...[
                const SizedBox(height: 7),
                Wrap(spacing: 6, runSpacing: 5, children: essentialPills),
              ],

              if (session.reason != null &&
                  session.reason!.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  session.reason!.trim(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.secondarySlate,
                    fontStyle: FontStyle.italic,
                    height: 1.3,
                  ),
                ),
              ],

              if (trailingAction != null) ...[
                const SizedBox(height: 10),
                trailingAction!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
