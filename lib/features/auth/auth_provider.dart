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
  RealtimeChannel? _profileChannel;
  Timer? _profileDebounce;
  Future<void>? _inFlightLoad;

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
    _isBusy = true;
    try {
      if (_service.currentAuthUser != null) {
        await _loadAuthenticatedState();
      }
    } catch (e) {
      _error = DateTimeUtils.prettifyError(e);
    } finally {
      _isBusy = false;
      _isInitializing = false;
      notifyListeners();
    }
  }

  void _onAuthChange(AuthState state) {
    if (state.event == AuthChangeEvent.signedOut) {
      _unsubscribeProfileRealtime();
      _profile = null;
      _needsOnboarding = false;
      _service.clearCaches();
      notifyListeners();
    } else if (state.event == AuthChangeEvent.signedIn ||
        state.event == AuthChangeEvent.tokenRefreshed) {
      if (_profile == null && !_isBusy && _inFlightLoad == null) {
        _safeLoadFromAuthEvent();
      } else if (_profile != null &&
          state.event == AuthChangeEvent.tokenRefreshed &&
          !_isBusy) {
        refreshProfile();
      }
    }
  }

  Future<void> _safeLoadFromAuthEvent() async {
    _isBusy = true;
    try {
      await _loadAuthenticatedState();
    } catch (e) {
      _error = DateTimeUtils.prettifyError(e);
    } finally {
      _isBusy = false;
      notifyListeners();
    }
  }

  Future<void> _loadAuthenticatedState() {
    if (_inFlightLoad != null) return _inFlightLoad!;
    final future = _doLoadAuthenticatedState();
    _inFlightLoad = future;
    return future.whenComplete(() {
      if (identical(_inFlightLoad, future)) {
        _inFlightLoad = null;
      }
    });
  }

  Future<void> _doLoadAuthenticatedState() async {
    final profile = await _service.fetchCurrentProfile();
    if (profile == null) {
      // Authenticated user exists in auth.users without a profile row yet -> route to onboarding
      _unsubscribeProfileRealtime();
      _profile = null;
      _needsOnboarding = true;
      _error = null;
      return;
    }
    if (!profile.isActive) {
      _unsubscribeProfileRealtime();
      await _service.signOut();
      _profile = null;
      _needsOnboarding = false;
      throw Exception(
        'Your ClassCue account has been deactivated. Contact the GBS Programme Admin.',
      );
    }
    await _service.loadReferenceData(force: true);
    if (profile.isStudent && profile.cohortId != null) {
      try {
        await _service.fetchMyElectiveOptions();
      } catch (_) {}
    }
    _profile = profile;
    _needsOnboarding = false;
    _error = null;
    _subscribeProfileRealtime(profile.id);
  }

  /// Re-fetches the signed-in user's profile (called on app resume, Realtime profile
  /// updates, or manual refresh) to enforce mid-session deactivation and sync
  /// role/cohort/batch changes immediately (Audit A2 & A3).
  Future<void> refreshProfile() async {
    if (_service.currentAuthUser == null || _isBusy) return;
    try {
      final latest = await _service.fetchCurrentProfile();
      if (latest == null) {
        _unsubscribeProfileRealtime();
        _profile = null;
        _needsOnboarding = _service.currentAuthUser != null;
        notifyListeners();
        return;
      }
      if (!latest.isActive) {
        _unsubscribeProfileRealtime();
        await _service.signOut();
        _profile = null;
        _needsOnboarding = false;
        _error = 'Your ClassCue account has been deactivated. Contact the GBS Programme Admin.';
        notifyListeners();
        return;
      }
      final prev = _profile;
      final changed =
          prev == null ||
          prev.role != latest.role ||
          prev.cohortId != latest.cohortId ||
          prev.labBatch != latest.labBatch ||
          prev.fullName != latest.fullName ||
          prev.isActive != latest.isActive ||
          prev.facultyCode != latest.facultyCode ||
          prev.facultyType != latest.facultyType;
      if (changed) {
        if (prev?.role != latest.role ||
            prev?.cohortId != latest.cohortId ||
            prev?.labBatch != latest.labBatch) {
          await _service.loadReferenceData(force: true);
          if (latest.isStudent && latest.cohortId != null) {
            try {
              await _service.fetchMyElectiveOptions();
            } catch (_) {}
          }
        }
        _profile = latest;
        _needsOnboarding = false;
        notifyListeners();
      }
    } catch (_) {
      // Transient network errors on background resume shouldn't kick users out.
    }
  }

  void _subscribeProfileRealtime(String uid) {
    _unsubscribeProfileRealtime();
    _profileChannel = _service.subscribeToTable(
      channelName: 'classcue_own_profile_$uid',
      table: 'profiles',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'id',
        value: uid,
      ),
      onChange: () {
        _profileDebounce?.cancel();
        _profileDebounce = Timer(const Duration(milliseconds: 250), () {
          refreshProfile();
        });
      },
    );
  }

  void _unsubscribeProfileRealtime() {
    _profileDebounce?.cancel();
    _service.removeChannel(_profileChannel);
    _profileChannel = null;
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
      _unsubscribeProfileRealtime();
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
    _unsubscribeProfileRealtime();
    _authSub?.cancel();
    super.dispose();
  }
}
