import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/models/models.dart';
import '../../core/theme/app_motion.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/utils/date_time_utils.dart';
import '../../core/widgets/widgets.dart';
import 'auth_provider.dart';

enum _AuthMode { signIn, signUp }

/// Tactile Editorial Login + Student Self Sign-Up screen (zero hardcoded demo accounts).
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
      showKSnack(
        context,
        'Please select your cohort / semester.',
        isError: true,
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
    final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemUiOverlayStyle,
      child: MobileShellFrame(
        child: Scaffold(
          backgroundColor: AppTokens.canvas,
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: EdgeInsets.fromLTRB(
                    AppTokens.screenPadding,
                    keyboardOpen ? AppTokens.s12 : AppTokens.s24,
                    AppTokens.screenPadding,
                    AppTokens.s16,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: (constraints.maxHeight - AppTokens.s40).clamp(
                        0.0,
                        double.infinity,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Compressing brand hero
                            AnimatedSize(
                              duration: AppMotion.duration(
                                context,
                                AppMotion.base,
                              ),
                              curve: AppMotion.baseCurve,
                              alignment: Alignment.topCenter,
                              child: Column(
                                children: [
                                  BrandMark.emblem(
                                    keyboardOpen
                                        ? AppTokens.authEmblemCompactSize
                                        : AppTokens.authEmblemSize,
                                  ),
                                  SizedBox(
                                    height: keyboardOpen
                                        ? AppTokens.s8
                                        : AppTokens.s12,
                                  ),
                                  Text(
                                    'ClassCue',
                                    textAlign: TextAlign.center,
                                    style: keyboardOpen
                                        ? AppTokens.title
                                        : AppTokens.display,
                                  ),
                                  const SizedBox(height: AppTokens.s4),
                                  const Text(
                                    'BY KYUJUSAN 93',
                                    textAlign: TextAlign.center,
                                    style: AppTokens.eyebrow,
                                  ),
                                  if (!keyboardOpen)
                                    const BrandDivider(
                                      verticalPadding: AppTokens.s16,
                                    )
                                  else
                                    const SizedBox(height: AppTokens.s12),
                                ],
                              ),
                            ),

                            // Single pure-white editorial auth card
                            if (_pendingConfirmationEmail != null)
                              _buildConfirmationCard()
                            else
                              _buildAuthCard(auth),
                          ],
                        ),

                        const Padding(
                          padding: EdgeInsets.only(
                            top: AppTokens.s24,
                            bottom: AppTokens.s8,
                          ),
                          child: Text(
                            'IMC-704 · Design Thinking & Data-Driven App Development',
                            textAlign: TextAlign.center,
                            style: AppTokens.eyebrow,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildConfirmationCard() {
    return KCard(
      radius: AppTokens.rHero,
      padding: const EdgeInsets.all(AppTokens.s24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(
                color: AppTokens.successWash,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.mark_email_read_outlined,
                size: 28,
                color: AppTokens.success,
              ),
            ),
          ),
          const SizedBox(height: AppTokens.s16),
          const Text(
            'Verify Your Email',
            textAlign: TextAlign.center,
            style: AppTokens.emptyTitle,
          ),
          const SizedBox(height: AppTokens.s8),
          Text(
            'We sent a verification link to $_pendingConfirmationEmail. Open the link to confirm your campus account, then return here to sign in.',
            textAlign: TextAlign.center,
            style: AppTokens.bodySmall,
          ),
          const SizedBox(height: AppTokens.s20),
          KButton.primary(
            label: 'Back to Sign in',
            onPressed: () {
              setState(() {
                _pendingConfirmationEmail = null;
                _mode = _AuthMode.signIn;
                _passwordCtrl.clear();
              });
            },
          ),
        ],
      ),
    );
  }

  Widget _buildAuthCard(AuthProvider auth) {
    final isSignUp = _mode == _AuthMode.signUp;
    final slideDir = isSignUp ? 1.0 : -1.0;

    return KCard(
      radius: AppTokens.rHero,
      padding: const EdgeInsets.all(AppTokens.s24),
      child: Form(
        key: _formKey,
        child: AutofillGroup(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              KSegmented<_AuthMode>(
                options: const [
                  KSegmentOption(value: _AuthMode.signIn, label: 'Sign in'),
                  KSegmentOption(
                    value: _AuthMode.signUp,
                    label: 'Create account',
                  ),
                ],
                value: _mode,
                onChanged: _switchMode,
              ),
              const SizedBox(height: AppTokens.s20),

              AnimatedSize(
                duration: AppMotion.duration(context, AppMotion.base),
                curve: AppMotion.baseCurve,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: AppMotion.duration(context, AppMotion.base),
                  reverseDuration: AppMotion.duration(context, AppMotion.exit),
                  switchInCurve: AppMotion.baseCurve,
                  switchOutCurve: AppMotion.exitCurve,
                  transitionBuilder: (child, animation) {
                    if (AppMotion.isReduced(context)) return child;
                    return FadeTransition(
                      opacity: animation,
                      child: AnimatedBuilder(
                        animation: animation,
                        builder: (context, inner) {
                          return Transform.translate(
                            offset: Offset(
                              slideDir *
                                  AppMotion.daySlidePx *
                                  (1 - animation.value),
                              0,
                            ),
                            child: inner,
                          );
                        },
                        child: child,
                      ),
                    );
                  },
                  child: KeyedSubtree(
                    key: ValueKey(_mode),
                    child: _buildModeFields(isSignUp),
                  ),
                ),
              ),

              if (auth.error != null) ...[
                const SizedBox(height: AppTokens.s16),
                Container(
                  padding: const EdgeInsets.all(AppTokens.s12),
                  decoration: BoxDecoration(
                    color: AppTokens.dangerWash,
                    borderRadius: BorderRadius.circular(AppTokens.rInput),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 18,
                        color: AppTokens.danger,
                      ),
                      const SizedBox(width: AppTokens.s8),
                      Expanded(
                        child: Text(
                          auth.error!,
                          style: AppTokens.meta.copyWith(
                            color: AppTokens.danger,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: AppTokens.s20),
              KButton.primary(
                label: isSignUp ? 'Create Student Account' : 'Sign in',
                loading: auth.isBusy,
                onPressed:
                    auth.isBusy ||
                        (isSignUp &&
                            (_loadingCohorts || _selectedCohortId == null))
                    ? null
                    : _submit,
              ),
              const SizedBox(height: AppTokens.s8),
              Center(
                child: KButton.text(
                  label: isSignUp
                      ? 'Already have an account? Sign in'
                      : 'New student? Create account',
                  foregroundColor: AppTokens.goldDeep,
                  onPressed: auth.isBusy
                      ? null
                      : () => _switchMode(
                          isSignUp ? _AuthMode.signIn : _AuthMode.signUp,
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildModeFields(bool isSignUp) {
    SignupCohort? selectedCohortObj;
    for (final c in _cohorts) {
      if (c.id == _selectedCohortId) {
        selectedCohortObj = c;
        break;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isSignUp) ...[
          KField(
            controller: _fullNameCtrl,
            label: 'Full Name',
            hintText: 'e.g. Aarav Naik',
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
                return 'Enter your full name (min 2 characters)';
              }
              if (trimmed.length > 100) {
                return 'Name must be 100 characters or fewer';
              }
              return null;
            },
          ),
          const SizedBox(height: AppTokens.s16),
        ],

        KField(
          controller: _emailCtrl,
          label: 'Email Address',
          hintText: 'name@unigoa.ac.in',
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.next,
          prefixIcon: const Icon(
            Icons.mail_outline_rounded,
            size: 20,
            color: AppTokens.inkSoft,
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
        const SizedBox(height: AppTokens.s16),

        KField(
          controller: _passwordCtrl,
          label: 'Password',
          hintText: isSignUp ? 'Minimum 6 characters' : 'Enter your password',
          helperText: isSignUp ? 'Minimum 6 characters' : null,
          obscureText: _obscurePassword,
          autofillHints: [
            isSignUp ? AutofillHints.newPassword : AutofillHints.password,
          ],
          textInputAction: isSignUp
              ? TextInputAction.next
              : TextInputAction.done,
          onSubmitted: isSignUp ? null : (_) => _submit(),
          prefixIcon: const Icon(
            Icons.lock_outline_rounded,
            size: 20,
            color: AppTokens.inkSoft,
          ),
          suffixIcon: IconButton(
            tooltip: _obscurePassword ? 'Show password' : 'Hide password',
            icon: Icon(
              _obscurePassword
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
              size: 20,
              color: AppTokens.inkSoft,
            ),
            onPressed: () =>
                setState(() => _obscurePassword = !_obscurePassword),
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
          const SizedBox(height: AppTokens.s16),
          if (_loadingCohorts)
            const KSkeleton(
              height: AppTokens.inputHeight,
              radius: AppTokens.rInput,
            )
          else if (_cohortsError != null)
            Container(
              padding: const EdgeInsets.all(AppTokens.s12),
              decoration: BoxDecoration(
                color: AppTokens.dangerWash,
                borderRadius: BorderRadius.circular(AppTokens.rInput),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _cohortsError!,
                      style: AppTokens.caption.copyWith(
                        color: AppTokens.danger,
                      ),
                    ),
                  ),
                  KButton.text(
                    label: 'Retry',
                    foregroundColor: AppTokens.danger,
                    onPressed: _loadSignupCohorts,
                  ),
                ],
              ),
            )
          else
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
              onChanged: (c) => setState(() => _selectedCohortId = c?.id),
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
        ],
      ],
    );
  }
}
