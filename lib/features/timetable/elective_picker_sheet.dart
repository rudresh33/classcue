import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../polls/polls_provider.dart';
import 'timetable_provider.dart';

/// Modal bottom sheet allowing active Students to pick their enrolled cohort
/// electives via `get_my_elective_options()` and `set_student_electives(p_course_ids)`.
///
/// Selecting 0 electives falls back to showing all cohort electives so the
/// timetable is never blank. Selecting two clashing electives surfaces the
/// exact PG16 clash error.
class ElectivePickerSheet extends StatefulWidget {
  const ElectivePickerSheet({super.key});

  static Future<bool> show(BuildContext context) async {
    final result = await showKSheet<bool>(
      context: context,
      maxHeightFactor: 0.9,
      scrollable: false,
      contentPadding: EdgeInsets.zero,
      builder: (_) => const ElectivePickerSheet(),
    );
    return result == true;
  }

  @override
  State<ElectivePickerSheet> createState() => _ElectivePickerSheetState();
}

class _ElectivePickerSheetState extends State<ElectivePickerSheet> {
  List<ElectiveOption> _options = [];
  final Set<String> _selectedIds = {};
  bool _loading = true;
  bool _saving = false;
  String? _loadError;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  Future<void> _loadOptions() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _saveError = null;
    });
    try {
      final service = context.read<AuthProvider>().service;
      final list = await service.fetchMyElectiveOptions();
      if (!mounted) return;
      setState(() {
        _options = list;
        _selectedIds
          ..clear()
          ..addAll(list.where((o) => o.isEnrolled).map((o) => o.courseId));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = DateTimeUtils.prettifyError(e);
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      final timetable = context.read<TimetableProvider>();
      final polls = context.read<PollsProvider>();
      await timetable.saveStudentElectives(_selectedIds.toList());
      await polls.refreshAll(silent: true);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = DateTimeUtils.prettifyError(e);
      });
    }
  }

  void _toggleOption(String courseId) {
    if (_saving) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedIds.contains(courseId)) {
        _selectedIds.remove(courseId);
      } else {
        _selectedIds.add(courseId);
      }
      _saveError = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cohort = context.watch<AuthProvider>().userCohort;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Header
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenPadding,
            AppTokens.s8,
            AppTokens.s12,
            AppTokens.s12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('My Electives', style: AppTokens.emptyTitle),
                  ),
                  if (_selectedIds.isNotEmpty)
                    KButton.text(
                      label: 'Clear all',
                      foregroundColor: AppTokens.goldDeep,
                      onPressed: _saving
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                _selectedIds.clear();
                                _saveError = null;
                              });
                            },
                    ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(
                      Icons.close_rounded,
                      color: AppTokens.inkSoft,
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: AppTokens.s8),
                child: Text(
                  cohort != null
                      ? 'Choose the electives you are enrolled in for ${cohort.name}. Only selected electives will appear in your timetable & alerts.'
                      : 'Choose your enrolled electives. Leaving all unchecked displays every elective offered to your cohort.',
                  style: AppTokens.meta,
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),

        // Body
        Flexible(
          child: _loading
              ? const Padding(
                  padding: EdgeInsets.all(AppTokens.screenPadding),
                  child: KSkeletonScope(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        KSkeletonRow(),
                        SizedBox(height: AppTokens.s8),
                        KSkeletonRow(),
                        SizedBox(height: AppTokens.s8),
                        KSkeletonRow(),
                      ],
                    ),
                  ),
                )
              : _loadError != null
              ? EmptyStateView(
                  icon: Icons.cloud_off_rounded,
                  title: 'Could not load electives',
                  subtitle: _loadError!,
                  action: KButton.secondary(
                    label: 'Retry',
                    expand: false,
                    onPressed: _loadOptions,
                  ),
                )
              : _options.isEmpty
              ? const EmptyStateView(
                  icon: Icons.school_outlined,
                  title: 'No electives offered yet',
                  subtitle: 'Your cohort currently has no active elective courses configured.',
                )
              : ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(
                    AppTokens.screenPadding,
                    AppTokens.s12,
                    AppTokens.screenPadding,
                    AppTokens.s16,
                  ),
                  itemCount: _options.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppTokens.s8),
                  itemBuilder: (context, index) {
                    final opt = _options[index];
                    final checked = _selectedIds.contains(opt.courseId);
                    return _ElectiveOptionTile(
                      option: opt,
                      checked: checked,
                      enabled: !_saving,
                      onTap: () => _toggleOption(opt.courseId),
                    );
                  },
                ),
        ),

        // Inline PG16 clash error banner
        if (_saveError != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenPadding,
              AppTokens.s4,
              AppTokens.screenPadding,
              AppTokens.s8,
            ),
            child: Container(
              padding: const EdgeInsets.all(AppTokens.s12),
              decoration: BoxDecoration(
                color: AppTokens.dangerWash,
                borderRadius: BorderRadius.circular(AppTokens.rInput),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 18,
                    color: AppTokens.danger,
                  ),
                  const SizedBox(width: AppTokens.s8),
                  Expanded(
                    child: Text(
                      _saveError!,
                      style: AppTokens.meta.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppTokens.danger,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

        // Sticky bottom action bar
        Container(
          decoration: const BoxDecoration(
            color: AppTokens.tint,
            border: Border(
              top: BorderSide(
                color: AppTokens.hairline,
                width: AppTokens.hairlineWidth,
              ),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenPadding,
            AppTokens.s12,
            AppTokens.screenPadding,
            AppTokens.s16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _selectedIds.isEmpty
                    ? '0 selected · Showing all cohort electives'
                    : '${_selectedIds.length} ${_selectedIds.length == 1 ? 'elective' : 'electives'} selected',
                textAlign: TextAlign.center,
                style: AppTokens.tabular(AppTokens.caption),
              ),
              const SizedBox(height: AppTokens.s8),
              KButton.primary(
                icon: Icons.check_rounded,
                label: 'Save My Electives',
                loading: _saving,
                onPressed: (_loading || _saving || _options.isEmpty)
                    ? null
                    : _save,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ElectiveOptionTile extends StatelessWidget {
  const _ElectiveOptionTile({
    required this.option,
    required this.checked,
    required this.enabled,
    required this.onTap,
  });

  final ElectiveOption option;
  final bool checked;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: checked,
      label: '${option.courseCode} ${option.courseName}',
      child: AnimatedContainer(
        duration: AppMotion.duration(context, AppMotion.fast),
        curve: AppMotion.fastCurve,
        decoration: BoxDecoration(
          color: checked ? AppTokens.goldWash : AppTokens.surface,
          borderRadius: BorderRadius.circular(AppTokens.rInput),
          border: Border.all(
            color: checked ? AppTokens.goldDeep : Colors.transparent,
            width: AppTokens.focusBorderWidth,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(AppTokens.rInput),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: enabled ? onTap : null,
            splashColor: AppTokens.splashGold,
            highlightColor: Colors.transparent,
            child: Padding(
              padding: const EdgeInsets.all(AppTokens.s16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Icon(
                      checked
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 22,
                      color: checked ? AppTokens.goldDeep : AppTokens.inkSoft,
                    ),
                  ),
                  const SizedBox(width: AppTokens.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${option.courseCode} · ${option.courseName}',
                          style: AppTokens.body.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: AppTokens.s4),
                        Text(
                          option.weeklySlots.isNotEmpty
                              ? option.weeklySlots
                              : 'Weekly slots not scheduled yet',
                          style: AppTokens.tabular(AppTokens.meta),
                        ),
                        if (option.hasLab ||
                            option.curriculumTag != null ||
                            option.defaultSemester != null) ...[
                          const SizedBox(height: AppTokens.s8),
                          Wrap(
                            spacing: AppTokens.s6,
                            runSpacing: AppTokens.s6,
                            children: [
                              if (option.hasLab)
                                const KStatusPill(
                                  label: 'Includes Lab',
                                  icon: Icons.science_outlined,
                                  tone: KStatusTone.info,
                                ),
                              if (option.defaultSemester != null)
                                KStatusPill(
                                  label: 'Sem ${option.defaultSemester}',
                                  tone: KStatusTone.neutral,
                                ),
                              if (option.curriculumTag != null &&
                                  option.curriculumTag!.isNotEmpty)
                                KStatusPill(
                                  label: option.curriculumTag!,
                                  tone: KStatusTone.neutral,
                                ),
                            ],
                          ),
                        ],
                      ],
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
