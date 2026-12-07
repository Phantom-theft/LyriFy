import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/remote/auth_repository.dart';
import '../data/remote/supabase_client.dart';

class AuthProvider extends ChangeNotifier {
  AuthProvider({
    this._repository,
    this.debugBypassAuth = false,
  });

  AuthRepository? _repository;

  /// Widget-test only: treat the session as authenticated without Supabase.
  final bool debugBypassAuth;

  StreamSubscription<AuthState>? _subscription;

  User? _user;
  bool _ready = false;
  bool _busy = false;
  String? _error;
  String? _info;

  User? get user => _user;
  bool get isAuthenticated => debugBypassAuth || _user != null;
  bool get isReady => _ready;
  bool get isBusy => _busy;
  bool get isSupabaseReady => LyrifySupabase.isInitialized;
  String? get error => _error;
  String? get info => _info;
  String? get email => _user?.email;

  /// Current Supabase access token for media API `Authorization: Bearer`.
  /// Never returns the service-role / secret key.
  String? get accessToken {
    if (debugBypassAuth || !LyrifySupabase.isInitialized) return null;
    try {
      return LyrifySupabase.client.auth.currentSession?.accessToken;
    } catch (_) {
      return null;
    }
  }

  /// Starts listening when Supabase is initialized.
  Future<void> init() async {
    if (debugBypassAuth) {
      _ready = true;
      notifyListeners();
      return;
    }

    if (!LyrifySupabase.isInitialized) {
      _ready = true;
      notifyListeners();
      return;
    }

    _repository ??= AuthRepository();
    _user = _repository!.currentUser;

    await _subscription?.cancel();
    _subscription = _repository!.onAuthStateChange.listen((data) {
      _user = data.session?.user;
      // Deep-link email confirmation also arrives through this stream.
      if (_user != null) {
        _info ??= 'Email confirmed. You are signed in.';
      }
      notifyListeners();
    });

    _ready = true;
    notifyListeners();
  }

  void clearMessages() {
    _error = null;
    _info = null;
    notifyListeners();
  }

  String? validateSignIn(String email, String password) {
    final trimmedEmail = email.trim();
    if (trimmedEmail.isEmpty || password.isEmpty) {
      return 'Email and password are required.';
    }
    if (!_looksLikeEmail(trimmedEmail)) {
      return 'Enter a valid email address.';
    }
    if (password.length < 6) {
      return 'Password must be at least 6 characters.';
    }
    return null;
  }

  String? validateSignUp({
    required String email,
    required String password,
    required String confirmPassword,
  }) {
    final base = validateSignIn(email, password);
    if (base != null) return base;
    if (password != confirmPassword) {
      return 'Passwords do not match.';
    }
    return null;
  }

  bool _looksLikeEmail(String email) {
    return email.contains('@') && email.contains('.');
  }

  Future<bool> signUp({
    required String email,
    required String password,
    required String confirmPassword,
  }) async {
    final validationError = validateSignUp(
      email: email,
      password: password,
      confirmPassword: confirmPassword,
    );
    if (validationError != null) {
      _error = validationError;
      _info = null;
      notifyListeners();
      return false;
    }

    return _runAuthAction(() async {
      final response = await _requireRepository().signUp(
        email: email.trim(),
        password: password,
      );
      _user = response.session?.user;
      if (response.session == null) {
        _info =
            'Account created. Open the confirmation email, then return here to sign in.';
      } else {
        _info = 'Signed up successfully.';
      }
    });
  }

  Future<bool> signIn({
    required String email,
    required String password,
  }) async {
    final validationError = validateSignIn(email, password);
    if (validationError != null) {
      _error = validationError;
      _info = null;
      notifyListeners();
      return false;
    }

    return _runAuthAction(() async {
      final response = await _requireRepository().signIn(
        email: email.trim(),
        password: password,
      );
      _user = response.user ?? _repository?.currentUser;
      _info = 'Signed in successfully.';
    });
  }

  Future<bool> signOut() async {
    return _runAuthAction(() async {
      await _requireRepository().signOut();
      _user = null;
      _info = null;
    });
  }

  Future<bool> _runAuthAction(Future<void> Function() action) async {
    if (_busy) return false;

    if (!LyrifySupabase.isInitialized) {
      _error =
          'Add your Supabase URL and Publishable Key to supabase.env, then restart the app.';
      _info = null;
      notifyListeners();
      return false;
    }

    _busy = true;
    _error = null;
    _info = null;
    notifyListeners();

    try {
      await action();
      return true;
    } on AuthException catch (e) {
      _error = e.message;
      return false;
    } catch (_) {
      _error = 'Something went wrong. Please try again.';
      return false;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  AuthRepository _requireRepository() {
    if (!LyrifySupabase.isInitialized) {
      throw StateError('Supabase is not initialized.');
    }
    return _repository ??= AuthRepository();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}
