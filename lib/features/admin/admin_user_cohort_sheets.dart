import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import '../auth/auth_provider.dart';

class _RoleChoice {
  const _RoleChoice(this.value, this.label);
  final String value;
  final String label;
}

class _FacultyTypeChoice {
  const _FacultyTypeChoice(this.value, this.label);
  final String? value;
  final String label;
}

/// Admin Bottom Sheet to edit a user's Role, Cohort, Lab Batch, Faculty Code/Type,
/// Full Name, and Active/Inactive status via `admin_update_user_profile`.
class AdminEditUserSheet extends StatefulWidget {
  const AdminEditUserSheet({super.key, required this.user});

  final AdminUserEntry user;

  static Future<bool> show(BuildContext context, AdminUserEntry user) async {
    final result = await showKSheet<bool>(
      context: context,
      maxHeightFactor: 0.92,
      scrollable: false,
      contentPadding: EdgeInsets.zero,
      builder: (_) => AdminEditUserSheet(user: user),
    );
    return result == true;
  }

  @override
  State<AdminEditUserSheet> createState() => _AdminEditUserSheetState();
}

class _AdminEditUserSheetState extends State<AdminEditUserSheet> {
  static const List<_RoleChoice> _roleChoices = [
    _RoleChoice('student', 'Student'),
    _RoleChoice('cr', 'CR (Class Rep)'),
    _RoleChoice('faculty', 'Faculty'),
    _RoleChoice('admin', 'Admin'),
  ];

  static const List<_FacultyTypeChoice> _facultyTypeChoices = [
    _FacultyTypeChoice(null, 'Unset / Keep current'),
    _FacultyTypeChoice('permanent', 'Permanent'),
    _FacultyTypeChoice('visiting', 'Visiting'),
    _FacultyTypeChoice('contributory', 'Contributory'),
  ];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _facultyCodeCtrl;

  late String _role;
  String? _cohortId;
  late String _labBatch;
  String? _facultyType; // null = keep existing or unset
  late bool _isActive;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final service = context.read<AuthProvider>().service;
    _nameCtrl = TextEditingController(text: widget.user.fullName);
    _facultyCodeCtrl = TextEditingController(
      text: widget.user.facultyCode ?? '',
    );
    _role = widget.user.role;
    final activeCohorts = service.cohorts.where((c) => c.isActive).toList();
    _cohortId =
        widget.user.cohortId ??
        (activeCohorts.isNotEmpty
            ? activeCohorts.first.id
            : (service.cohorts.isNotEmpty ? service.cohorts.first.id : null));
    _labBatch = (widget.user.labBatch == 'B1' || widget.user.labBatch == 'B2')
        ? widget.user.labBatch
        : 'B1';
    // Audit D6: populate current faculty_type from admin_list_users()
    _facultyType = widget.user.facultyType;
    _isActive = widget.user.isActive;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _facultyCodeCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if ((_role == 'student' || _role == 'cr') && _cohortId == null) {
      setState(() => _error = 'Select a cohort for this student or CR.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final service = context.read<AuthProvider>().service;
      await service.adminUpdateUserProfile(
        userId: widget.user.id,
        role: _role,
        cohortId: (_role == 'student' || _role == 'cr') ? _cohortId : null,
        labBatch: _role == 'student' ? _labBatch : 'ALL',
        facultyCode: _role == 'faculty'
            ? _facultyCodeCtrl.text.trim().toUpperCase()
            : null,
        fullName: _nameCtrl.text.trim(),
        isActive: _isActive,
        facultyType: _role == 'faculty' ? _facultyType : null,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = DateTimeUtils.prettifyError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.read<AuthProvider>();
    final allCohorts = auth.service.cohorts;
    // Audit D6: show all active cohorts, plus the user's current inactive cohort if applicable
    final selectableCohorts = allCohorts
        .where((c) => c.isActive || c.id == widget.user.cohortId)
        .toList();
    Cohort? selectedCohortObj;
    for (final c in selectableCohorts) {
      if (c.id == _cohortId) {
        selectedCohortObj = c;
        break;
      }
    }
    final isKeepingInactiveCohort =
        selectedCohortObj != null &&
        !selectedCohortObj.isActive &&
        selectedCohortObj.id == widget.user.cohortId;
    final isSelf = auth.profile?.id == widget.user.id;

    _RoleChoice selectedRoleChoice = _roleChoices.first;
    for (final r in _roleChoices) {
      if (r.value == _role) {
        selectedRoleChoice = r;
        break;
      }
    }

    _FacultyTypeChoice selectedFacultyTypeChoice = _facultyTypeChoices.first;
    for (final ft in _facultyTypeChoices) {
      if (ft.value == _facultyType) {
        selectedFacultyTypeChoice = ft;
        break;
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenPadding,
            AppTokens.s8,
            AppTokens.s12,
            AppTokens.s8,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Edit User Account',
                      style: AppTokens.emptyTitle,
                    ),
                    const SizedBox(height: AppTokens.s4),
                    Text(widget.user.email, style: AppTokens.meta),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: _saving
                    ? null
                    : () => Navigator.of(context).pop(false),
                icon: const Icon(Icons.close_rounded, color: AppTokens.inkSoft),
              ),
            ],
          ),
        ),
        const Divider(height: 1),

        Flexible(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenPadding,
              AppTokens.s16,
              AppTokens.screenPadding,
              AppTokens.s20,
            ),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  KField(
                    controller: _nameCtrl,
                    label: 'Full Name',
                    autofillHints: const [AutofillHints.name],
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    prefixIcon: const Icon(
                      Icons.person_outline_rounded,
                      size: 20,
                      color: AppTokens.inkSoft,
                    ),
                    validator: (v) {
                      final trimmed = v?.trim() ?? '';
                      if (trimmed.length < 2) {
                        return 'Full name must be at least 2 characters';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: AppTokens.s16),

                  KSelectField<_RoleChoice>(
                    label: 'Role',
                    sheetTitle: 'Select User Role',
                    enabled: !isSelf,
                    items: _roleChoices,
                    value: selectedRoleChoice,
                    itemLabel: (r) => r.label,
                    prefixIcon: const Icon(
                      Icons.badge_outlined,
                      size: 20,
                      color: AppTokens.inkSoft,
                    ),
                    onChanged: isSelf
                        ? null
                        : (choice) {
                            if (choice != null) {
                              setState(() => _role = choice.value);
                            }
                          },
                  ),

                  if (_role == 'student' || _role == 'cr') ...[
                    const SizedBox(height: AppTokens.s16),
                    KSelectField<Cohort>(
                      label: 'Cohort / Semester',
                      sheetTitle: 'Select Cohort',
                      hintText: 'Select a cohort',
                      items: selectableCohorts,
                      value: selectedCohortObj,
                      itemLabel: (c) =>
                          '${c.name} (${c.code})${c.isActive ? '' : ' · Inactive'}',
                      itemSubtitle: (c) => c.program,
                      prefixIcon: const Icon(
                        Icons.school_outlined,
                        size: 20,
                        color: AppTokens.inkSoft,
                      ),
                      helperText: isKeepingInactiveCohort
                          ? 'This user belongs to an inactive cohort. You can keep it unchanged while toggling Account Active, or move them to an active cohort.'
                          : null,
                      onChanged: (c) => setState(() => _cohortId = c?.id),
                    ),
                  ],

                  if (_role == 'student') ...[
                    const SizedBox(height: AppTokens.s16),
                    const Text('Lab Batch', style: AppTokens.label),
                    const SizedBox(height: AppTokens.s8),
                    KSegmented<String>(
                      options: const [
                        KSegmentOption(value: 'B1', label: 'B1'),
                        KSegmentOption(value: 'B2', label: 'B2'),
                      ],
                      value: _labBatch,
                      onChanged: (v) => setState(() => _labBatch = v),
                    ),
                  ],

                  if (_role == 'faculty') ...[
                    const SizedBox(height: AppTokens.s16),
                    KField(
                      controller: _facultyCodeCtrl,
                      label: 'Faculty Code (2–12 chars)',
                      hintText: 'e.g. DK, VP, ML',
                      textCapitalization: TextCapitalization.characters,
                      textInputAction: TextInputAction.done,
                      prefixIcon: const Icon(
                        Icons.tag_rounded,
                        size: 20,
                        color: AppTokens.inkSoft,
                      ),
                      validator: (v) {
                        final code = v?.trim() ?? '';
                        if (code.length < 2 || code.length > 12) {
                          return 'Faculty code must be 2–12 characters';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: AppTokens.s16),
                    KSelectField<_FacultyTypeChoice>(
                      label: 'Faculty Type',
                      sheetTitle: 'Select Faculty Type',
                      items: _facultyTypeChoices,
                      value: selectedFacultyTypeChoice,
                      itemLabel: (ft) => ft.label,
                      prefixIcon: const Icon(
                        Icons.work_outline_rounded,
                        size: 20,
                        color: AppTokens.inkSoft,
                      ),
                      onChanged: (choice) =>
                          setState(() => _facultyType = choice?.value),
                    ),
                  ],

                  const SizedBox(height: AppTokens.s16),
                  Container(
                    decoration: BoxDecoration(
                      color: AppTokens.stone,
                      borderRadius: BorderRadius.circular(AppTokens.rInput),
                    ),
                    child: SwitchListTile.adaptive(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppTokens.s16,
                        vertical: AppTokens.s4,
                      ),
                      title: const Text(
                        'Account Active',
                        style: AppTokens.label,
                      ),
                      subtitle: Text(
                        isSelf
                            ? 'You cannot deactivate your own admin account.'
                            : 'Deactivated users are blocked from signing in and all RPCs.',
                        style: AppTokens.caption,
                      ),
                      value: _isActive,
                      onChanged: isSelf
                          ? null
                          : (v) => setState(() => _isActive = v),
                    ),
                  ),

                  if (_error != null) ...[
                    const SizedBox(height: AppTokens.s12),
                    Container(
                      padding: const EdgeInsets.all(AppTokens.s12),
                      decoration: BoxDecoration(
                        color: AppTokens.dangerWash,
                        borderRadius: BorderRadius.circular(AppTokens.rInput),
                      ),
                      child: Text(
                        _error!,
                        style: AppTokens.caption.copyWith(
                          color: AppTokens.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),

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
          child: KButton.primary(
            label: 'Save Changes',
            loading: _saving,
            onPressed: _saving ? null : _save,
          ),
        ),
      ],
    );
  }
}

/// Bottom sheet (preserving public `AdminCohortDialog` name & `.show()` API)
/// for creating, editing, or promoting a cohort via `admin_manage_cohort`.
class AdminCohortDialog extends StatefulWidget {
  const AdminCohortDialog({super.key, this.cohort});

  final Cohort? cohort;

  static Future<bool> show(BuildContext context, {Cohort? cohort}) async {
    final result = await showKSheet<bool>(
      context: context,
      maxHeightFactor: 0.92,
      scrollable: false,
      contentPadding: EdgeInsets.zero,
      builder: (_) => AdminCohortDialog(cohort: cohort),
    );
    return result == true;
  }

  @override
  State<AdminCohortDialog> createState() => _AdminCohortDialogState();
}

class _AdminCohortDialogState extends State<AdminCohortDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _codeCtrl;
  late final TextEditingController _nameCtrl;
  late final TextEditingController _programCtrl;
  late final TextEditingController _versionLabelCtrl;
  late final TextEditingController _curriculumTagCtrl;
  late int _semester;
  late bool _isActive;
  late String _timetableStatus;
  bool _saving = false;
  String? _error;

  static const List<String> _romans = [
    '',
    'I',
    'II',
    'III',
    'IV',
    'V',
    'VI',
    'VII',
    'VIII',
    'IX',
    'X',
    'XI',
    'XII',
  ];

  static const List<int> _semesters = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12];

  bool get _isEdit => widget.cohort != null;

  @override
  void initState() {
    super.initState();
    final c = widget.cohort;
    final existingCohorts = context.read<AuthProvider>().service.cohorts;
    final defaultProgram =
        c?.program ??
        (existingCohorts.isNotEmpty
            ? existingCohorts.first.program
            : 'MSc Integrated Data Science');

    _codeCtrl = TextEditingController(text: c?.code ?? '');
    _nameCtrl = TextEditingController(text: c?.name ?? '');
    _programCtrl = TextEditingController(text: defaultProgram);
    _versionLabelCtrl = TextEditingController(
      text: c?.timetableVersionLabel ?? '',
    );
    _curriculumTagCtrl = TextEditingController(
      text: c?.curriculumTag ?? 'OB-32',
    );
    _semester = c?.semester ?? 1;
    _isActive = c?.isActive ?? true;
    _timetableStatus = c?.timetableStatus ?? 'official';
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    _programCtrl.dispose();
    _versionLabelCtrl.dispose();
    _curriculumTagCtrl.dispose();
    super.dispose();
  }

  void _promoteOneSemester() {
    if (_semester >= 12) return;
    final oldSem = _semester;
    final nextSem = oldSem + 1;
    final oldRoman = _romans[oldSem];
    final nextRoman = _romans[nextSem];

    String updatedName = _nameCtrl.text.trim();
    if (updatedName.contains('Sem $oldRoman')) {
      updatedName = updatedName.replaceFirst('Sem $oldRoman', 'Sem $nextRoman');
    } else if (updatedName.contains('Sem $oldSem')) {
      updatedName = updatedName.replaceFirst('Sem $oldSem', 'Sem $nextSem');
    }

    String updatedCode = _codeCtrl.text.trim().toUpperCase();
    if (updatedCode.endsWith('SEM$oldSem')) {
      updatedCode =
          '${updatedCode.substring(0, updatedCode.length - 'SEM$oldSem'.length)}SEM$nextSem';
    } else if (updatedCode.endsWith('$oldSem')) {
      updatedCode =
          '${updatedCode.substring(0, updatedCode.length - '$oldSem'.length)}$nextSem';
    }

    setState(() {
      _semester = nextSem;
      _nameCtrl.text = updatedName;
      _codeCtrl.text = updatedCode;
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final service = context.read<AuthProvider>().service;
      await service.adminManageCohort(
        action: _isEdit ? 'update' : 'create',
        cohortId: widget.cohort?.id,
        code: _codeCtrl.text.trim().toUpperCase(),
        name: _nameCtrl.text.trim(),
        program: _programCtrl.text.trim(),
        semester: _semester,
        isActive: _isActive,
        timetableStatus: _timetableStatus,
        timetableVersionLabel: _versionLabelCtrl.text.trim(),
        curriculumTag: _curriculumTagCtrl.text.trim().isEmpty
            ? 'OB-32'
            : _curriculumTagCtrl.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = DateTimeUtils.prettifyError(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppTokens.screenPadding,
            AppTokens.s8,
            AppTokens.s12,
            AppTokens.s8,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _isEdit ? 'Edit / Promote Cohort' : 'New Cohort',
                  style: AppTokens.emptyTitle,
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: _saving
                    ? null
                    : () => Navigator.of(context).pop(false),
                icon: const Icon(Icons.close_rounded, color: AppTokens.inkSoft),
              ),
            ],
          ),
        ),
        const Divider(height: 1),

        Flexible(
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(
              AppTokens.screenPadding,
              AppTokens.s16,
              AppTokens.screenPadding,
              AppTokens.s20,
            ),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_isEdit && _semester < 12) ...[
                    KButton.secondary(
                      icon: Icons.upgrade_rounded,
                      label:
                          'Promote Sem ${_romans[_semester]} → Sem ${_romans[_semester + 1]}',
                      onPressed: _promoteOneSemester,
                    ),
                    const SizedBox(height: AppTokens.s16),
                  ],
                  KField(
                    controller: _codeCtrl,
                    label: 'Cohort Code',
                    hintText: 'e.g. IDS-SEM8',
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.next,
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Code is required'
                        : null,
                  ),
                  const SizedBox(height: AppTokens.s16),
                  KField(
                    controller: _nameCtrl,
                    label: 'Display Name',
                    hintText: 'e.g. MSc IDS Sem VIII',
                    textInputAction: TextInputAction.next,
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Name is required'
                        : null,
                  ),
                  const SizedBox(height: AppTokens.s16),
                  KField(
                    controller: _programCtrl,
                    label: 'Programme',
                    hintText: 'e.g. MSc Integrated Data Science',
                    textInputAction: TextInputAction.next,
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Programme is required'
                        : null,
                  ),
                  const SizedBox(height: AppTokens.s16),
                  KSelectField<int>(
                    label: 'Semester (1–12)',
                    sheetTitle: 'Select Semester',
                    items: _semesters,
                    value: _semester,
                    itemLabel: (s) => 'Semester $s (${_romans[s]})',
                    onChanged: (v) {
                      if (v != null) setState(() => _semester = v);
                    },
                  ),
                  const SizedBox(height: AppTokens.s16),
                  const Text('Timetable Status', style: AppTokens.label),
                  const SizedBox(height: AppTokens.s8),
                  KSegmented<String>(
                    options: const [
                      KSegmentOption(value: 'official', label: 'Official'),
                      KSegmentOption(
                        value: 'provisional',
                        label: 'Provisional',
                      ),
                    ],
                    value: _timetableStatus,
                    onChanged: (v) => setState(() => _timetableStatus = v),
                  ),
                  const SizedBox(height: AppTokens.s16),
                  KField(
                    controller: _versionLabelCtrl,
                    label: 'Timetable Version Label (Optional)',
                    hintText: 'e.g. Provisional v1 · Nov 2026',
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: AppTokens.s16),
                  KField(
                    controller: _curriculumTagCtrl,
                    label: 'Curriculum / Ordinance Tag',
                    hintText: 'e.g. OB-32 or NEP-2026',
                    textInputAction: TextInputAction.done,
                  ),
                  const SizedBox(height: AppTokens.s16),
                  Container(
                    decoration: BoxDecoration(
                      color: AppTokens.stone,
                      borderRadius: BorderRadius.circular(AppTokens.rInput),
                    ),
                    child: SwitchListTile.adaptive(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppTokens.s16,
                        vertical: AppTokens.s4,
                      ),
                      title: const Text(
                        'Active Cohort',
                        style: AppTokens.label,
                      ),
                      subtitle: const Text(
                        'Shown in student sign-up and accepted in CSV imports.',
                        style: AppTokens.caption,
                      ),
                      value: _isActive,
                      onChanged: (v) => setState(() => _isActive = v),
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: AppTokens.s12),
                    Container(
                      padding: const EdgeInsets.all(AppTokens.s12),
                      decoration: BoxDecoration(
                        color: AppTokens.dangerWash,
                        borderRadius: BorderRadius.circular(AppTokens.rInput),
                      ),
                      child: Text(
                        _error!,
                        style: AppTokens.caption.copyWith(
                          color: AppTokens.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),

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
          child: Row(
            children: [
              Expanded(
                child: KButton.secondary(
                  label: 'Cancel',
                  onPressed: _saving
                      ? null
                      : () => Navigator.of(context).pop(false),
                ),
              ),
              const SizedBox(width: AppTokens.s12),
              Expanded(
                flex: 2,
                child: KButton.primary(
                  label: _isEdit ? 'Save Cohort' : 'Create Cohort',
                  loading: _saving,
                  onPressed: _saving ? null : _save,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
