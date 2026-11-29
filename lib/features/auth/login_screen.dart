import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import 'auth_provider.dart';

enum _AuthMode { signIn, signUp }

/// Production-ready Login + Student Self Sign-Up screen (zero hardcoded demo accounts).
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  static final RegExp _emailRegex = RegExp(
    r'^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}$',
  );

  final _formKey = GlobalKey<FormState>();
  final _fullNameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();

  _AuthMode _mode = _AuthMode.signIn;
  bool _obscurePassword = true;

  // Student Sign-Up state
  List<SignupCohort> _cohorts = [];
  bool _loadingCohorts = false;
  String? _cohortsError;
  String? _selectedCohortId;
  String _labBatch = 'B1';
  String? _pendingConfirmationEmail;

  @override
  void dispose() {
    _fullNameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSignupCohorts() async {
    if (_loadingCohorts) return;
    setState(() {
      _loadingCohorts = true;
      _cohortsError = null;
    });
    try {
      final list = await context
          .read<AuthProvider>()
          .service
          .getSignupCohorts();
      if (!mounted) return;
      setState(() {
        _cohorts = list;
        _selectedCohortId ??= list.isNotEmpty ? list.first.id : null;
        _loadingCohorts = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _cohortsError = DateTimeUtils.prettifyError(e);
        _loadingCohorts = false;
      });
    }
  }

  void _switchMode(_AuthMode newMode) {
    if (_mode == newMode) return;
    context.read<AuthProvider>().clearError();
    setState(() {
      _mode = newMode;
      _pendingConfirmationEmail = null;
    });
    if (newMode == _AuthMode.signUp && _cohorts.isEmpty) {
      _loadSignupCohorts();
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();

    if (_mode == _AuthMode.signIn) {
      await auth.signIn(
        email: _emailCtrl.text.trim(),
        password: _passwordCtrl.text,
      );
      return;
    }

    if (_selectedCohortId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select your cohort / semester.')),
      );
      return;
    }

    final outcome = await auth.signUpStudent(
      email: _emailCtrl.text.trim(),
      password: _passwordCtrl.text,
      fullName: _fullNameCtrl.text.trim(),
      cohortId: _selectedCohortId!,
      labBatch: _labBatch,
    );

    if (!mounted) return;
    if (outcome == SignUpOutcome.confirmationRequired) {
      setState(() => _pendingConfirmationEmail = _emailCtrl.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();

    return MobileShellFrame(
      child: Scaffold(
        backgroundColor: AppTheme.surfaceTint,
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 8),
                // Brand mark
                Center(
                  child: Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF3730A3), Color(0xFF4F46E5)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: [
                        BoxShadow(
                          color: AppTheme.primaryIndigo.withValues(alpha: 0.25),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.event_available_rounded,
                      color: Colors.white,
                      size: 32,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'ClassCue',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.w800,
                    color: AppTheme.inkPrimary,
                    letterSpacing: -0.6,
                  ),
                ),
                const SizedBox(height: 4),
                const Text(
                  'by KYUJUSAN 93 · Goa Business School, Goa University',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkMuted,
                  ),
                ),
                const SizedBox(height: 20),

                // Sign In / Create Account toggle
                SegmentedButton<_AuthMode>(
                  segments: const [
                    ButtonSegment(
                      value: _AuthMode.signIn,
                      label: Text('Sign In'),
                      icon: Icon(Icons.login_rounded, size: 17),
                    ),
                    ButtonSegment(
                      value: _AuthMode.signUp,
                      label: Text('Create Account'),
                      icon: Icon(Icons.person_add_outlined, size: 17),
                    ),
                  ],
                  selected: {_mode},
                  showSelectedIcon: false,
                  onSelectionChanged: (sel) => _switchMode(sel.first),
                ),
                const SizedBox(height: 16),

                if (_pendingConfirmationEmail != null)
                  _buildConfirmationCard()
                else
                  _buildAuthFormCard(auth),

                const SizedBox(height: 20),
                const Text(
                  'IMC-704 · Design Thinking & Data-Driven App Development',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11.5, color: AppTheme.inkMuted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConfirmationCard() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppTheme.scheduledStyle.background,
                  shape: BoxShape.circle,
                  border: Border.all(color: AppTheme.scheduledStyle.border),
                ),
                child: Icon(
                  Icons.mark_email_read_outlined,
                  size: 26,
                  color: AppTheme.scheduledStyle.foreground,
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Verify Your Email',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: AppTheme.inkPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'We sent a verification link to $_pendingConfirmationEmail. Open the link to confirm your campus account, then return here to sign in.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                color: AppTheme.secondarySlate,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () {
                setState(() {
                  _pendingConfirmationEmail = null;
                  _mode = _AuthMode.signIn;
                  _passwordCtrl.clear();
                });
              },
              child: const Text('Back to Sign In'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAuthFormCard(AuthProvider auth) {
    final isSignUp = _mode == _AuthMode.signUp;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isSignUp
                    ? 'Create your student account'
                    : 'Sign in to your campus account',
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.inkPrimary,
                ),
              ),
              const SizedBox(height: 14),

              if (isSignUp) ...[
                TextFormField(
                  controller: _fullNameCtrl,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Full Name',
                    hintText: 'e.g. Aarav Naik',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                  validator: (v) {
                    final trimmed = v?.trim() ?? '';
                    if (trimmed.length < 2) {
                      return 'Enter your full name (min 2 characters)';
                    }
                    if (trimmed.length > 100) {
                      return 'Name must be 100 characters or fewer';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
              ],

              TextFormField(
                controller: _emailCtrl,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Email Address',
                  hintText: 'name@unigoa.ac.in',
                  prefixIcon: Icon(Icons.mail_outline_rounded),
                ),
                validator: (v) {
                  final trimmed = v?.trim() ?? '';
                  if (trimmed.isEmpty) {
                    return 'Enter your email address';
                  }
                  if (!_emailRegex.hasMatch(trimmed)) {
                    return 'Enter a valid email address (no spaces)';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),

              TextFormField(
                controller: _passwordCtrl,
                obscureText: _obscurePassword,
                autofillHints: [
                  isSignUp ? AutofillHints.newPassword : AutofillHints.password,
                ],
                textInputAction: isSignUp
                    ? TextInputAction.next
                    : TextInputAction.done,
                onFieldSubmitted: isSignUp ? null : (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Password',
                  helperText: isSignUp ? 'Minimum 6 characters' : null,
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    tooltip: _obscurePassword
                        ? 'Show password'
                        : 'Hide password',
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
                validator: (v) {
                  if (v == null || v.isEmpty) {
                    return 'Enter your password';
                  }
                  if (isSignUp && v.length < 6) {
                    return 'Password must be at least 6 characters';
                  }
                  return null;
                },
              ),

              if (isSignUp) ...[
                const SizedBox(height: 12),
                if (_loadingCohorts)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Loading active cohorts...',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  )
                else if (_cohortsError != null)
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.cancelledStyle.background,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppTheme.cancelledStyle.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            _cohortsError!,
                            style: TextStyle(
                              fontSize: 12,
                              color: AppTheme.cancelledStyle.foreground,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: _loadSignupCohorts,
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  )
                else
                  DropdownButtonFormField<String>(
                    key: ValueKey('signup_cohort_$_selectedCohortId'),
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
                    onChanged: (v) => setState(() => _selectedCohortId = v),
                    validator: (v) =>
                        v == null ? 'Select your cohort / semester' : null,
                  ),
                const SizedBox(height: 12),
                const Text(
                  'Lab Batch',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.inkPrimary,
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
                const SizedBox(height: 10),
                const Text(
                  'New accounts start as Students. Faculty & CR roles are enabled by the Programme Admin.',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.inkMuted,
                    height: 1.35,
                  ),
                ),
              ],

              if (auth.error != null) ...[
                const SizedBox(height: 12),
                Container(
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
                        Icons.error_outline_rounded,
                        size: 17,
                        color: AppTheme.cancelledStyle.foreground,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          auth.error!,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.cancelledStyle.foreground,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed:
                    auth.isBusy ||
                        (isSignUp &&
                            (_loadingCohorts || _selectedCohortId == null))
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
                    : Text(isSignUp ? 'Create Student Account' : 'Sign In'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
