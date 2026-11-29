import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import 'auth_provider.dart';

/// Fallback onboarding screen shown when an authenticated user exists without a
/// `public.profiles` row yet. Calls `complete_student_onboarding` strictly as a student.
class StudentOnboardingScreen extends StatefulWidget {
  const StudentOnboardingScreen({super.key});

  @override
  State<StudentOnboardingScreen> createState() =>
      _StudentOnboardingScreenState();
}

class _StudentOnboardingScreenState extends State<StudentOnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  List<SignupCohort> _cohorts = [];
  String? _selectedCohortId;
  String _labBatch = 'B1';
  bool _loadingCohorts = true;
  String? _cohortError;

  @override
  void initState() {
    super.initState();
    _loadCohorts();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCohorts() async {
    setState(() {
      _loadingCohorts = true;
      _cohortError = null;
    });
    try {
      final list = await context
          .read<AuthProvider>()
          .service
          .getSignupCohorts();
      if (!mounted) return;
      setState(() {
        _cohorts = list;
        _selectedCohortId = list.isNotEmpty ? list.first.id : null;
        _loadingCohorts = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cohortError = DateTimeUtils.prettifyError(e);
        _loadingCohorts = false;
      });
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedCohortId == null) return;
    await context.read<AuthProvider>().completeStudentOnboarding(
      fullName: _nameCtrl.text.trim(),
      cohortId: _selectedCohortId!,
      labBatch: _labBatch,
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final email = auth.service.currentAuthUser?.email ?? '';

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemUiOverlayStyle,
      child: MobileShellFrame(
        child: Scaffold(
          backgroundColor: AppTheme.warmIvory,
          appBar: AppBar(
            title: const Text('Complete Profile'),
            actions: [
              TextButton(
                onPressed: auth.isBusy ? null : () => auth.signOut(),
                child: const Text('Sign Out'),
              ),
            ],
            bottom: const PreferredSize(
              preferredSize: Size.fromHeight(1),
              child: Divider(height: 1),
            ),
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(
                    child: BrandLogo(
                      size: 64,
                      borderRadius: 16,
                      padding: 5,
                      showShadow: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Text(
                              'Finish Setting Up Your Account',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.inkPrimary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              email.isNotEmpty
                                  ? 'Signed in as $email. Select your cohort and lab batch to access your timetable.'
                                  : 'Select your cohort and lab batch to access your timetable.',
                              style: const TextStyle(
                                fontSize: 12.5,
                                color: AppTheme.inkMuted,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: _nameCtrl,
                              textCapitalization: TextCapitalization.words,
                              decoration: const InputDecoration(
                                labelText: 'Full Name',
                                prefixIcon: Icon(Icons.person_outline_rounded),
                              ),
                              validator: (v) {
                                final trimmed = v?.trim() ?? '';
                                if (trimmed.length < 2) {
                                  return 'Enter your full name (min 2 characters)';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 12),
                            if (_loadingCohorts)
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                ),
                              )
                            else if (_cohortError != null)
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _cohortError!,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color:
                                            AppTheme.cancelledStyle.foreground,
                                      ),
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: _loadCohorts,
                                    child: const Text('Retry'),
                                  ),
                                ],
                              )
                            else
                              DropdownButtonFormField<String>(
                                key: ValueKey(
                                  'onboard_cohort_$_selectedCohortId',
                                ),
                                initialValue: _selectedCohortId,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Cohort / Semester',
                                  prefixIcon: Icon(Icons.school_outlined),
                                ),
                                items: _cohorts
                                    .map(
                                      (c) => DropdownMenuItem(
                                        value: c.id,
                                        child: Text(
                                          '${c.name} (${c.code})',
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) =>
                                    setState(() => _selectedCohortId = v),
                                validator: (v) =>
                                    v == null ? 'Select your cohort' : null,
                              ),
                            const SizedBox(height: 14),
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
                                ButtonSegment(
                                  value: 'B1',
                                  label: Text('Batch B1'),
                                ),
                                ButtonSegment(
                                  value: 'B2',
                                  label: Text('Batch B2'),
                                ),
                              ],
                              selected: {_labBatch},
                              showSelectedIcon: false,
                              onSelectionChanged: (sel) =>
                                  setState(() => _labBatch = sel.first),
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'New accounts start as Students. Faculty & CR roles are enabled by the Programme Admin.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: AppTheme.inkMuted,
                              ),
                            ),
                            if (auth.error != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                auth.error!,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  color: AppTheme.cancelledStyle.foreground,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed:
                                  (auth.isBusy || _selectedCohortId == null)
                                  ? null
                                  : _submit,
                              child: auth.isBusy
                                  ? const SizedBox(
                                      height: 18,
                                      width: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Continue to ClassCue'),
                            ),
                          ],
                        ),
                      ),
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
