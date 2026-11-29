import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../theme/app_tokens.dart';

/// Compact warm gold role + cohort/batch pill displayed in the top AppBar and
/// Profile Sheet.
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

  @override
  Widget build(BuildContext context) {
    final pill = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppTokens.s12,
        vertical: AppTokens.s6,
      ),
      decoration: BoxDecoration(
        color: AppTokens.goldWash,
        borderRadius: BorderRadius.circular(AppTokens.rStadium),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              _label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTokens.statusPill.copyWith(color: AppTokens.goldDeep),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: AppTokens.s4),
            const Icon(
              Icons.expand_more_rounded,
              size: 16,
              color: AppTokens.goldDeep,
            ),
          ],
        ],
      ),
    );

    if (onTap == null) {
      return Semantics(label: _label, child: pill);
    }

    return Semantics(
      button: true,
      label: 'Account and role: $_label',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: () {
            HapticFeedback.selectionClick();
            onTap!();
          },
          customBorder: const StadiumBorder(),
          splashColor: AppTokens.splashGold,
          highlightColor: Colors.transparent,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: AppTokens.touchMin),
            child: Center(widthFactor: 1, child: pill),
          ),
        ),
      ),
    );
  }
}
