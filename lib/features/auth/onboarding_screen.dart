import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_tokens.dart';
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
    SignupCohort? selectedCohortObj;
    for (final c in _cohorts) {
      if (c.id == _selectedCohortId) {
        selectedCohortObj = c;
        break;
      }
    }

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemUiOverlayStyle,
      child: MobileShellFrame(
        child: Scaffold(
          backgroundColor: AppTokens.canvas,
          appBar: AppBar(
            backgroundColor: AppTokens.canvas,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            title: const Text('Complete Profile', style: AppTokens.emptyTitle),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: AppTokens.s8),
                child: KButton.text(
                  label: 'Sign Out',
                  foregroundColor: AppTokens.goldDeep,
                  onPressed: auth.isBusy ? null : () => auth.signOut(),
                ),
              ),
            ],
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(
                AppTokens.screenPadding,
                AppTokens.s12,
                AppTokens.screenPadding,
                AppTokens.s24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(
                    child: BrandMark.emblem(AppTokens.authEmblemSize),
                  ),
                  const SizedBox(height: AppTokens.s12),
                  const Text(
                    'ClassCue',
                    textAlign: TextAlign.center,
                    style: AppTokens.title,
                  ),
                  const BrandDivider(verticalPadding: AppTokens.s16),
                  KCard(
                    radius: AppTokens.rHero,
                    padding: const EdgeInsets.all(AppTokens.s24),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Finish Setting Up Your Account',
                            style: AppTokens.cardTitle,
                          ),
                          const SizedBox(height: AppTokens.s6),
                          Text(
                            email.isNotEmpty
                                ? 'Signed in as $email. Select your cohort and lab batch to access your timetable.'
                                : 'Select your cohort and lab batch to access your timetable.',
                            style: AppTokens.meta,
                          ),
                          const SizedBox(height: AppTokens.s20),
                          KField(
                            controller: _nameCtrl,
                            label: 'Full Name',
                            hintText: 'e.g. Aarav Naik',
                            autofillHints: const [AutofillHints.name],
                            textCapitalization: TextCapitalization.words,
                            textInputAction: TextInputAction.done,
                            prefixIcon: const Icon(
                              Icons.person_outline_rounded,
                              size: 20,
                              color: AppTokens.inkSoft,
                            ),
                            validator: (v) {
                              final trimmed = v?.trim() ?? '';
                              if (trimmed.length < 2) {
                                return 'Enter your full name (min 2 characters)';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: AppTokens.s16),
                          if (_loadingCohorts)
                            const KSkeleton(
                              height: AppTokens.inputHeight,
                              radius: AppTokens.rInput,
                            )
                          else if (_cohortError != null)
                            Container(
                              padding: const EdgeInsets.all(AppTokens.s12),
                              decoration: BoxDecoration(
                                color: AppTokens.dangerWash,
                                borderRadius: BorderRadius.circular(
                                  AppTokens.rInput,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _cohortError!,
                                      style: AppTokens.caption.copyWith(
                                        color: AppTokens.danger,
                                      ),
                                    ),
                                  ),
                                  KButton.text(
                                    label: 'Retry',
                                    foregroundColor: AppTokens.danger,
                                    onPressed: _loadCohorts,
                                  ),
                                ],
                              ),
                            )
                          else if (_cohorts.length <= 4) ...[
                            const Text(
                              'Cohort / Semester',
                              style: AppTokens.label,
                            ),
                            const SizedBox(height: AppTokens.s8),
                            KPillGroup<SignupCohort>(
                              items: _cohorts,
                              itemLabel: (c) => c.code,
                              selectedValues: selectedCohortObj != null
                                  ? {selectedCohortObj}
                                  : const {},
                              onToggle: (c) =>
                                  setState(() => _selectedCohortId = c.id),
                            ),
                          ] else
                            KSelectField<SignupCohort>(
                              label: 'Cohort / Semester',
                              sheetTitle: 'Select Cohort',
                              hintText: 'Choose your cohort',
                              items: _cohorts,
                              value: selectedCohortObj,
                              itemLabel: (c) => '${c.name} (${c.code})',
                              itemSubtitle: (c) => c.code,
                              prefixIcon: const Icon(
                                Icons.school_outlined,
                                size: 20,
                                color: AppTokens.inkSoft,
                              ),
                              onChanged: (c) =>
                                  setState(() => _selectedCohortId = c?.id),
                            ),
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
                          const SizedBox(height: AppTokens.s12),
                          const Text(
                            'New accounts start as Students. Faculty & CR roles are enabled by the Programme Admin.',
                            style: AppTokens.meta,
                          ),
                          if (auth.error != null) ...[
                            const SizedBox(height: AppTokens.s12),
                            Container(
                              padding: const EdgeInsets.all(AppTokens.s12),
                              decoration: BoxDecoration(
                                color: AppTokens.dangerWash,
                                borderRadius: BorderRadius.circular(
                                  AppTokens.rInput,
                                ),
                              ),
                              child: Text(
                                auth.error!,
                                style: AppTokens.meta.copyWith(
                                  color: AppTokens.danger,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: AppTokens.s20),
                          KButton.primary(
                            label: 'Continue to ClassCue',
                            loading: auth.isBusy,
                            onPressed:
                                (auth.isBusy || _selectedCohortId == null)
                                ? null
                                : _submit,
                          ),
                        ],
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
