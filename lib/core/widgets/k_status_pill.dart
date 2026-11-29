import 'package:material_ui/material_ui.dart';

import '../theme/app_tokens.dart';

/// Semantic tones for [KStatusPill] matching >= 5:1 text-on-wash pairs.
enum KStatusTone { success, warn, danger, info, gold, neutral }

/// Compact semantic status pill (24px height, 12/w700) used ONLY for non-default
/// states. Default scheduled sessions render no pill.
class KStatusPill extends StatelessWidget {
  const KStatusPill({
    super.key,
    required this.label,
    required this.tone,
    this.icon,
    this.showDot = false,
  });

  final String label;
  final KStatusTone tone;
  final IconData? icon;
  final bool showDot;

  /// Returns a [KStatusPill] for non-default lecture statuses, or `null` when
  /// the lecture is in its default `scheduled` state.
  static KStatusPill? fromLectureStatus(String status) {
    switch (status) {
      case 'cancelled':
        return const KStatusPill(label: 'Cancelled', tone: KStatusTone.danger);
      case 'rescheduling_pending':
        return const KStatusPill(label: 'Pending', tone: KStatusTone.warn);
      case 'rescheduled':
        return const KStatusPill(label: 'Rescheduled', tone: KStatusTone.info);
      case 'covered':
        return const KStatusPill(label: 'Covered', tone: KStatusTone.info);
      default:
        return null;
    }
  }

  ({Color fg, Color bg}) _palette() {
    switch (tone) {
      case KStatusTone.success:
        return (fg: AppTokens.success, bg: AppTokens.successWash);
      case KStatusTone.warn:
        return (fg: AppTokens.warn, bg: AppTokens.warnWash);
      case KStatusTone.danger:
        return (fg: AppTokens.danger, bg: AppTokens.dangerWash);
      case KStatusTone.info:
        return (fg: AppTokens.info, bg: AppTokens.infoWash);
      case KStatusTone.gold:
        return (fg: AppTokens.goldDeep, bg: AppTokens.goldWash);
      case KStatusTone.neutral:
        return (fg: AppTokens.inkSoft, bg: AppTokens.stone);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _palette();
    return Container(
      constraints: const BoxConstraints(minHeight: AppTokens.statusPillHeight),
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.s12 - 2,
        vertical: AppTokens.s4,
      ),
      decoration: BoxDecoration(
        color: p.bg,
        borderRadius: BorderRadius.circular(AppTokens.rStadium),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showDot) ...[
            Container(
              width: AppTokens.dotMd,
              height: AppTokens.dotMd,
              decoration: BoxDecoration(color: p.fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: AppTokens.s6),
          ] else if (icon != null) ...[
            Icon(icon, size: 13, color: p.fg),
            const SizedBox(width: AppTokens.s4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTokens.statusPill.copyWith(color: p.fg),
            ),
          ),
        ],
      ),
    );
  }
}
