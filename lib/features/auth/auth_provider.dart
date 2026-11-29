import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/models/models.dart';
import '../../core/services/supabase_service.dart';
import '../../core/utils/date_time_utils.dart';

enum SignUpOutcome { signedIn, confirmationRequired, failed }

/// Manages Supabase Auth state, current `UserProfile`, student onboarding state,
/// and reference metadata cache.
class AuthProvider extends ChangeNotifier {
  AuthProvider(this._service) {
    _authSub = _service.client.auth.onAuthStateChange.listen(_onAuthChange);
    _bootstrap();
  }

  final SupabaseService _service;
  StreamSubscription<AuthState>? _authSub;

  UserProfile? _profile;
  bool _needsOnboarding = false;
  bool _isInitializing = true;
  bool _isBusy = false;
  String? _error;

  UserProfile? get profile => _profile;
  bool get isAuthenticated => _profile != null;
  bool get needsOnboarding =>
      _needsOnboarding && _service.currentAuthUser != null;
  bool get isInitializing => _isInitializing;
  bool get isBusy => _isBusy;
  String? get error => _error;
  SupabaseService get service => _service;

  Cohort? get userCohort => _service.cohortById(_profile?.cohortId);

  Future<void> _bootstrap() async {
    try {
      if (_service.currentAuthUser != null) {
        await _loadAuthenticatedState();
      }
    } catch (e) {
      _error = DateTimeUtils.prettifyError(e);
    } finally {
      _isInitializing = false;
      notifyListeners();
    }
  }

  void _onAuthChange(AuthState state) {
    if (state.event == AuthChangeEvent.signedOut) {
      _profile = null;
      _needsOnboarding = false;
      _service.clearCaches();
      notifyListeners();
    } else if (state.event == AuthChangeEvent.signedIn ||
        state.event == AuthChangeEvent.tokenRefreshed) {
      if (_profile == null && !_isBusy) {
        _loadAuthenticatedState().then((_) => notifyListeners());
      }
    }
  }

  Future<void> _loadAuthenticatedState() async {
    final profile = await _service.fetchCurrentProfile();
    if (profile == null) {
      // Authenticated user exists in auth.users without a profile row yet -> route to onboarding
      _profile = null;
      _needsOnboarding = true;
      _error = null;
      return;
    }
    if (!profile.isActive) {
      await _service.signOut();
      _profile = null;
      _needsOnboarding = false;
      throw Exception(
        'Your ClassCue account has been deactivated. Contact the GBS Programme Admin.',
      );
    }
    await _service.loadReferenceData(force: true);
    _profile = profile;
    _needsOnboarding = false;
    _error = null;
  }

  Future<bool> signIn({required String email, required String password}) async {
    _isBusy = true;
    _error = null;
    notifyListeners();
    try {
      await _service.signInWithPassword(email: email, password: password);
      await _loadAuthenticatedState();
      return true;
    } catch (e) {
      _error = DateTimeUtils.prettifyError(e);
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<SignUpOutcome> signUpStudent({
    required String email,
    required String password,
    required String fullName,
    required String cohortId,
    required String labBatch,
  }) async {
    _isBusy = true;
    _error = null;
    notifyListeners();
    try {
      final response = await _service.signUpStudent(
        email: email,
        password: password,
        fullName: fullName,
        cohortId: cohortId,
        labBatch: labBatch,
      );
      if (response.session != null) {
        await _loadAuthenticatedState();
        return SignUpOutcome.signedIn;
      }
      return SignUpOutcome.confirmationRequired;
    } catch (e) {
      _error = DateTimeUtils.prettifyError(e);
      return SignUpOutcome.failed;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> completeStudentOnboarding({
    required String fullName,
    required String cohortId,
    required String labBatch,
  }) async {
    _isBusy = true;
    _error = null;
    notifyListeners();
    try {
      await _service.completeStudentOnboarding(
        fullName: fullName,
        cohortId: cohortId,
        labBatch: labBatch,
      );
      await _loadAuthenticatedState();
      return true;
    } catch (e) {
      _error = DateTimeUtils.prettifyError(e);
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<bool> updateFullName(String newName) async {
    _isBusy = true;
    _error = null;
    notifyListeners();
    try {
      await _service.updateOwnFullName(newName);
      _profile = _profile?.copyWith(fullName: newName.trim());
      if (_profile?.isFaculty ?? false) {
        await _service.loadReferenceData(force: true);
      }
      return true;
    } catch (e) {
      _error = DateTimeUtils.prettifyError(e);
      return false;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> signOut() async {
    _isBusy = true;
    notifyListeners();
    try {
      await _service.signOut();
      _profile = null;
      _needsOnboarding = false;
      _error = null;
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  void clearError() {
    if (_error != null) {
      _error = null;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }
}
