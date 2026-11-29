import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../theme/app_theme.dart';

/// Compact role + cohort/batch chip displayed in the top AppBar and Profile Sheet.
class RoleBadge extends StatelessWidget {
  const RoleBadge({super.key, required this.profile, this.cohort, this.onTap});

  final UserProfile profile;
  final Cohort? cohort;
  final VoidCallback? onTap;

  String get _label {
    if (profile.isStudent) {
      final sem = cohort?.shortLabel ?? '';
      final parts = ['Student', if (sem.isNotEmpty) sem, profile.labBatch];
      return parts.join(' · ');
    }
    if (profile.isCr) {
      final sem = cohort?.shortLabel ?? '';
      return sem.isNotEmpty ? 'CR · $sem' : 'CR';
    }
    if (profile.isFaculty) {
      final code = profile.facultyCode;
      return code != null && code.isNotEmpty ? 'Faculty · $code' : 'Faculty';
    }
    return 'Admin · GBS';
  }

  ({Color fg, Color bg, Color border}) get _palette {
    switch (profile.role) {
      case 'faculty':
        return (
          fg: AppTheme.champagneGoldDark,
          bg: AppTheme.champagneGoldSoft,
          border: AppTheme.champagneGoldBorder,
        );
      case 'cr':
        return (
          fg: AppTheme.coveredStyle.foreground,
          bg: AppTheme.coveredStyle.background,
          border: AppTheme.coveredStyle.border,
        );
      case 'admin':
        return (
          fg: AppTheme.warmTerracotta,
          bg: AppTheme.warmTerracottaSoft,
          border: AppTheme.warmTerracottaBorder,
        );
      default:
        return (
          fg: AppTheme.rescheduledStyle.foreground,
          bg: AppTheme.rescheduledStyle.background,
          border: AppTheme.rescheduledStyle.border,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _palette;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: p.bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: p.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                _label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: p.fg,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (onTap != null) ...[
              const SizedBox(width: 3),
              Icon(Icons.expand_more_rounded, size: 15, color: p.fg),
            ],
          ],
        ),
      ),
    );
  }
}
