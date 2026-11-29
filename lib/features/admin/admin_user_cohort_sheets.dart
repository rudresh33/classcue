import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_time_utils.dart';
import '../auth/auth_provider.dart';

/// Admin Bottom Sheet to edit a user's Role, Cohort, Lab Batch, Faculty Code/Type,
/// Full Name, and Active/Inactive status via `admin_update_user_profile`.
class AdminEditUserSheet extends StatefulWidget {
  const AdminEditUserSheet({super.key, required this.user});

  final AdminUserEntry user;

  static Future<bool> show(BuildContext context, AdminUserEntry user) async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => AdminEditUserSheet(user: user),
    );
    return result == true;
  }

  @override
  State<AdminEditUserSheet> createState() => _AdminEditUserSheetState();
}

class _AdminEditUserSheetState extends State<AdminEditUserSheet> {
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
    final currentCohortObj = _cohortId != null
        ? auth.service.cohortById(_cohortId)
        : null;
    final isKeepingInactiveCohort =
        currentCohortObj != null &&
        !currentCohortObj.isActive &&
        currentCohortObj.id == widget.user.cohortId;
    final safeCohortValue = selectableCohorts.any((c) => c.id == _cohortId)
        ? _cohortId
        : null;
    final isSelf = auth.profile?.id == widget.user.id;

    return SafeArea(
      top: false,
      bottom: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          12,
          20,
          AppTheme.sheetBottomPadding(context, extra: 20),
        ),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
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
                const Text(
                  'Edit User Account',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.inkPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.user.email,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.inkMuted,
                  ),
                ),
                const SizedBox(height: 14),

                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Full Name',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                  validator: (v) {
                    final trimmed = v?.trim() ?? '';
                    if (trimmed.length < 2) {
                      return 'Full name must be at least 2 characters';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                DropdownButtonFormField<String>(
                  key: ValueKey('edit_role_$_role'),
                  initialValue: _role,
                  decoration: const InputDecoration(
                    labelText: 'Role',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'student', child: Text('Student')),
                    DropdownMenuItem(
                      value: 'cr',
                      child: Text('CR (Class Rep)'),
                    ),
                    DropdownMenuItem(value: 'faculty', child: Text('Faculty')),
                    DropdownMenuItem(value: 'admin', child: Text('Admin')),
                  ],
                  onChanged: isSelf
                      ? null
                      : (v) {
                          if (v == null) return;
                          setState(() => _role = v);
                        },
                ),

                if (_role == 'student' || _role == 'cr') ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey('edit_cohort_$safeCohortValue'),
                    initialValue: safeCohortValue,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Cohort / Semester',
                      prefixIcon: Icon(Icons.school_outlined),
                    ),
                    items: selectableCohorts
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(
                              '${c.name} (${c.code})${c.isActive ? '' : ' · Inactive'}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) => setState(() => _cohortId = v),
                    validator: (v) => v == null ? 'Select a cohort' : null,
                  ),
                  if (isKeepingInactiveCohort) ...[
                    const SizedBox(height: 5),
                    const Text(
                      'This user belongs to an inactive cohort. You can keep it unchanged while toggling Account Active, or move them to an active cohort.',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.inkMuted,
                      ),
                    ),
                  ],
                ],

                if (_role == 'student') ...[
                  const SizedBox(height: 12),
                  const Text(
                    'Lab Batch',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'B1', label: Text('Batch B1')),
                      ButtonSegment(value: 'B2', label: Text('Batch B2')),
                    ],
                    selected: {_labBatch},
                    showSelectedIcon: false,
                    onSelectionChanged: (sel) =>
                        setState(() => _labBatch = sel.first),
                  ),
                ],

                if (_role == 'faculty') ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _facultyCodeCtrl,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Faculty Code (2–12 chars)',
                      hintText: 'e.g. DK, VP, ML',
                      prefixIcon: Icon(Icons.tag_rounded),
                    ),
                    validator: (v) {
                      final code = v?.trim() ?? '';
                      if (code.length < 2 || code.length > 12) {
                        return 'Faculty code must be 2–12 characters';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    key: ValueKey('edit_ftype_$_facultyType'),
                    initialValue: _facultyType,
                    decoration: const InputDecoration(
                      labelText: 'Faculty Type',
                      prefixIcon: Icon(Icons.work_outline_rounded),
                    ),
                    items: const [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Unset / Keep current'),
                      ),
                      DropdownMenuItem<String?>(
                        value: 'permanent',
                        child: Text('Permanent'),
                      ),
                      DropdownMenuItem<String?>(
                        value: 'visiting',
                        child: Text('Visiting'),
                      ),
                      DropdownMenuItem<String?>(
                        value: 'contributory',
                        child: Text('Contributory'),
                      ),
                    ],
                    onChanged: (v) => setState(() => _facultyType = v),
                  ),
                ],

                const SizedBox(height: 12),
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 2,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: const BorderSide(color: AppTheme.cardBorder),
                  ),
                  title: const Text(
                    'Account Active',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    isSelf ? 'You cannot deactivate your own admin account.' : 'Deactivated users are blocked from signing in and all RPCs.',
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: _isActive,
                  onChanged: isSelf
                      ? null
                      : (v) => setState(() => _isActive = v),
                ),

                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.cancelledStyle.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTheme.cancelledStyle.border),
                    ),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        fontSize: 12,
                        color: AppTheme.cancelledStyle.foreground,
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Save Changes'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Dialog for creating a new cohort or editing / promoting an existing cohort
/// via `admin_manage_cohort`.
class AdminCohortDialog extends StatefulWidget {
  const AdminCohortDialog({super.key, this.cohort});

  final Cohort? cohort;

  static Future<bool> show(BuildContext context, {Cohort? cohort}) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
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

  static const _romans = [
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
    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Text(
        _isEdit ? 'Edit / Promote Cohort' : 'New Cohort',
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_isEdit && _semester < 12) ...[
                FilledButton.tonalIcon(
                  onPressed: _promoteOneSemester,
                  icon: const Icon(Icons.upgrade_rounded, size: 18),
                  label: Text(
                    'Promote Sem ${_romans[_semester]} → Sem ${_romans[_semester + 1]}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _codeCtrl,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Cohort Code',
                  hintText: 'e.g. IDS-SEM8',
                  isDense: true,
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Code is required' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Display Name',
                  hintText: 'e.g. MSc IDS Sem VIII',
                  isDense: true,
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Name is required' : null,
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _programCtrl,
                decoration: const InputDecoration(
                  labelText: 'Programme',
                  hintText: 'e.g. MSc Integrated Data Science',
                  isDense: true,
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Programme is required'
                    : null,
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                key: ValueKey('cohort_sem_$_semester'),
                initialValue: _semester,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Semester (1–12)',
                  isDense: true,
                ),
                items: List.generate(
                  12,
                  (i) => DropdownMenuItem(
                    value: i + 1,
                    child: Text(
                      'Semester ${i + 1} (${_romans[i + 1]})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                onChanged: (v) {
                  if (v != null) setState(() => _semester = v);
                },
              ),
              const SizedBox(height: 10),
              const Text(
                'Timetable Status',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                    value: 'official',
                    label: Text(
                      'Official',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                  ButtonSegment(
                    value: 'provisional',
                    label: Text(
                      'Provisional',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
                selected: {_timetableStatus},
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  padding: WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                  ),
                ),
                onSelectionChanged: (sel) =>
                    setState(() => _timetableStatus = sel.first),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _versionLabelCtrl,
                decoration: const InputDecoration(
                  labelText: 'Timetable Version Label (Optional)',
                  hintText: 'e.g. Provisional v1 · Nov 2026',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 10),
              TextFormField(
                controller: _curriculumTagCtrl,
                decoration: const InputDecoration(
                  labelText: 'Curriculum / Ordinance Tag',
                  hintText: 'e.g. OB-32 or NEP-2026',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Active Cohort',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'Shown in student sign-up and accepted in CSV imports.',
                  style: TextStyle(fontSize: 11.5),
                ),
                value: _isActive,
                onChanged: (v) => setState(() => _isActive = v),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.cancelledStyle.foreground,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        OutlinedButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(_isEdit ? 'Save Cohort' : 'Create Cohort'),
        ),
      ],
    );
  }
}
