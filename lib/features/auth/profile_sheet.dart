import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_tokens.dart';
import '../../core/widgets/widgets.dart';
import '../timetable/elective_picker_sheet.dart';
import '../timetable/timetable_provider.dart';
import 'auth_provider.dart';

/// Account & Profile bottom sheet allowing safe least-privilege `full_name`
/// update, Student elective selection, and Sign Out.
class ProfileSheet extends StatefulWidget {
  const ProfileSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showKSheet<void>(
      context: context,
      maxHeightFactor: 0.9,
      contentPadding: const EdgeInsets.fromLTRB(
        AppTokens.screenPadding,
        AppTokens.s4,
        AppTokens.screenPadding,
        AppTokens.s24,
      ),
      builder: (_) => const ProfileSheet(),
    );
  }

  @override
  State<ProfileSheet> createState() => _ProfileSheetState();
}

class _ProfileSheetState extends State<ProfileSheet> {
  late final TextEditingController _nameCtrl;
  bool _saving = false;
  String? _feedback;
  bool _feedbackIsSuccess = false;

  @override
  void initState() {
    super.initState();
    final profile = context.read<AuthProvider>().profile;
    _nameCtrl = TextEditingController(text: profile?.fullName ?? '');
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveName() async {
    final trimmed = _nameCtrl.text.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _feedback = 'Display name cannot be empty.';
        _feedbackIsSuccess = false;
      });
      return;
    }
    setState(() {
      _saving = true;
      _feedback = null;
    });
    final auth = context.read<AuthProvider>();
    final ok = await auth.updateFullName(trimmed);
    if (!mounted) return;
    setState(() {
      _saving = false;
      _feedbackIsSuccess = ok;
      _feedback = ok
          ? 'Display name updated.'
          : (auth.error ?? 'Could not update name.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final timetable = context.watch<TimetableProvider>();
    final profile = auth.profile;
    final cohort = auth.userCohort;
    if (profile == null) return const SizedBox.shrink();

    final enrolledElectiveCount = auth.service.myEnrolledElectiveIds.length;
    final totalCohortElectives = timetable.electiveOptions.length;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: AppTokens.avatarLg,
              height: AppTokens.avatarLg,
              decoration: const BoxDecoration(
                color: AppTokens.goldWash,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Text(
                profile.fullName.isNotEmpty
                    ? profile.fullName[0].toUpperCase()
                    : 'U',
                style: AppTokens.profileName.copyWith(
                  color: AppTokens.goldDeep,
                ),
              ),
            ),
            const SizedBox(width: AppTokens.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    profile.fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTokens.profileName,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    profile.email,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTokens.meta,
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppTokens.s12),

        Wrap(
          spacing: AppTokens.s8,
          runSpacing: AppTokens.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            RoleBadge(profile: profile, cohort: cohort),
            if (cohort != null)
              KStatusPill(label: cohort.name, tone: KStatusTone.neutral),
            if (cohort?.isProvisional ?? false)
              const KStatusPill(
                label: 'Provisional Timetable',
                tone: KStatusTone.warn,
              ),
            if (profile.isStudent)
              KStatusPill(
                label: 'Lab Batch: ${profile.labBatch}',
                tone: KStatusTone.neutral,
              ),
            if (profile.facultyType != null)
              KStatusPill(
                label: 'Faculty: ${profile.facultyType}',
                tone: KStatusTone.neutral,
              ),
            if (profile.facultyCode != null)
              KStatusPill(
                label: 'Code: ${profile.facultyCode}',
                tone: KStatusTone.neutral,
              ),
          ],
        ),

        if (profile.isStudent && profile.cohortId != null) ...[
          const SizedBox(height: AppTokens.s16),
          KButton.secondary(
            icon: Icons.menu_book_outlined,
            label: enrolledElectiveCount > 0
                ? 'My Electives ($enrolledElectiveCount selected)'
                : totalCohortElectives > 0
                ? 'My Electives ($totalCohortElectives available)'
                : 'My Electives',
            onPressed: () async {
              final saved = await ElectivePickerSheet.show(context);
              if (saved && context.mounted) {
                showKSnack(
                  context,
                  'Elective selections saved & timetable updated.',
                );
              }
            },
          ),
        ],

        const SizedBox(height: AppTokens.s20),
        KField(
          controller: _nameCtrl,
          label: 'Display name',
          hintText: 'Your display name',
          autofillHints: const [AutofillHints.name],
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _saveName(),
          helperText: 'Protected fields (role, cohort, lab batch) are managed by the programme admin via database RLS.',
        ),
        const SizedBox(height: AppTokens.s12),
        KButton.secondary(
          label: 'Save',
          loading: _saving,
          onPressed: _saving ? null : _saveName,
        ),

        if (_feedback != null) ...[
          const SizedBox(height: AppTokens.s8),
          Text(
            _feedback!,
            style: AppTokens.meta.copyWith(
              fontWeight: FontWeight.w600,
              color: _feedbackIsSuccess ? AppTokens.success : AppTokens.danger,
            ),
          ),
        ],

        const SizedBox(height: AppTokens.s20),
        KButton.softDanger(
          icon: Icons.logout_rounded,
          label: 'Sign Out',
          onPressed: () async {
            Navigator.of(context).pop();
            await auth.signOut();
          },
        ),

        const BrandDivider(verticalPadding: AppTokens.s20),
        const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            BrandMark.emblem(AppTokens.footerEmblemSize),
            SizedBox(width: AppTokens.s8),
            Flexible(
              child: Text(
                'ClassCue · KYUJUSAN 93',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTokens.eyebrow,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
