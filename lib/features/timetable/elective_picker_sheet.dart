import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../polls/polls_provider.dart';
import 'timetable_provider.dart';

/// Modal bottom sheet allowing active Students to pick their enrolled cohort electives
/// via `get_my_elective_options()` and `set_student_electives(p_course_ids)`.
///
/// Selecting 0 electives falls back to showing all cohort electives so the timetable
/// is never blank. Selecting two clashing electives surfaces the exact PG16 clash error.
class ElectivePickerSheet extends StatefulWidget {
  const ElectivePickerSheet({super.key});

  static Future<bool> show(BuildContext context) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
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

  @override
  Widget build(BuildContext context) {
    final cohort = context.watch<AuthProvider>().userCohort;

    return SafeArea(
      top: false,
      bottom: false,
      child: DraggableScrollableSheet(
        initialChildSize: 0.72,
        minChildSize: 0.45,
        maxChildSize: 0.92,
        expand: false,
        builder: (context, scrollCtrl) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: AppTheme.cardBorder,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'My Electives',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: AppTheme.inkPrimary,
                            ),
                          ),
                        ),
                        if (_selectedIds.isNotEmpty)
                          TextButton(
                            onPressed: _saving
                                ? null
                                : () => setState(() {
                                    _selectedIds.clear();
                                    _saveError = null;
                                  }),
                            child: const Text('Clear all'),
                          ),
                      ],
                    ),
                    Text(
                      cohort != null
                          ? 'Choose the electives you are enrolled in for ${cohort.name}. Only selected electives will appear in your timetable & alerts.'
                          : 'Choose your enrolled electives. Leaving all unchecked displays every elective offered to your cohort.',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppTheme.inkMuted,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: _loading
                    ? const Center(child: CircularProgressIndicator())
                    : _loadError != null
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: EmptyStateView(
                          icon: Icons.cloud_off_rounded,
                          title: 'Could not load electives',
                          subtitle: _loadError!,
                          action: FilledButton(
                            onPressed: _loadOptions,
                            child: const Text('Retry'),
                          ),
                        ),
                      )
                    : _options.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(20),
                        child: EmptyStateView(
                          icon: Icons.school_outlined,
                          title: 'No electives offered yet',
                          subtitle: 'Your cohort currently has no active elective courses configured.',
                        ),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        itemCount: _options.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final opt = _options[index];
                          final checked = _selectedIds.contains(opt.courseId);
                          return Container(
                            decoration: BoxDecoration(
                              color: checked
                                  ? AppTheme.champagneGoldSoft
                                  : AppTheme.pureWhite,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: checked
                                    ? AppTheme.champagneGold
                                    : AppTheme.cardBorder,
                                width: checked ? 1.4 : 1,
                              ),
                            ),
                            child: CheckboxListTile(
                              value: checked,
                              onChanged: _saving
                                  ? null
                                  : (val) {
                                      setState(() {
                                        if (val == true) {
                                          _selectedIds.add(opt.courseId);
                                        } else {
                                          _selectedIds.remove(opt.courseId);
                                        }
                                        _saveError = null;
                                      });
                                    },
                              controlAffinity: ListTileControlAffinity.leading,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              title: Text(
                                '${opt.courseCode} · ${opt.courseName}',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.inkPrimary,
                                ),
                              ),
                              subtitle: Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      opt.weeklySlots.isNotEmpty
                                          ? opt.weeklySlots
                                          : 'Weekly slots not scheduled yet',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppTheme.inkSecondary,
                                      ),
                                    ),
                                    if (opt.hasLab ||
                                        opt.curriculumTag != null ||
                                        opt.defaultSemester != null) ...[
                                      const SizedBox(height: 5),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        children: [
                                          if (opt.hasLab)
                                            const InfoPill(
                                              label: 'Includes Lab',
                                              icon: Icons.science_outlined,
                                            ),
                                          if (opt.defaultSemester != null)
                                            InfoPill(
                                              label:
                                                  'Sem ${opt.defaultSemester}',
                                            ),
                                          if (opt.curriculumTag != null &&
                                              opt.curriculumTag!.isNotEmpty)
                                            InfoPill(label: opt.curriculumTag!),
                                        ],
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
              if (_saveError != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.cancelledStyle.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTheme.cancelledStyle.border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 17,
                          color: AppTheme.cancelledStyle.foreground,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _saveError!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.cancelledStyle.foreground,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const Divider(height: 1),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  16,
                  10,
                  16,
                  AppTheme.sheetBottomPadding(context, extra: 14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _selectedIds.isEmpty
                          ? '0 selected · Showing all cohort electives'
                          : '${_selectedIds.length} ${_selectedIds.length == 1 ? 'elective' : 'electives'} selected',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.inkMuted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    FilledButton.icon(
                      onPressed: (_loading || _saving || _options.isEmpty)
                          ? null
                          : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Save My Electives'),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
