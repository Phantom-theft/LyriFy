import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/supabase_config.dart';

/// Thin wrapper around the shared Supabase client.
///
/// Phase 3: initialization + auth only. No catalog/Storage yet.
class LyrifySupabase {
  const LyrifySupabase._();

  static bool _initialized = false;

  static bool get isInitialized => _initialized;

  /// Loads `supabase.env` and initializes Supabase when credentials are present.
  ///
  /// Returns `false` when URL/key are still empty so the app can show Auth
  /// with a configuration message instead of crashing.
  static Future<bool> initialize() async {
    if (_initialized) return true;

    await SupabaseConfig.load();
    if (!SupabaseConfig.isConfigured) {
      return false;
    }

    await Supabase.initialize(
      url: SupabaseConfig.url,
      publishableKey: SupabaseConfig.publishableKey,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
      ),
    );

    _initialized = true;
    return true;
  }

  /// Global Supabase client. Requires a successful [initialize].
  static SupabaseClient get client {
    if (!_initialized) {
      throw StateError(
        'LyrifySupabase.initialize() must succeed before using the client.',
      );
    }
    return Supabase.instance.client;
  }
}
