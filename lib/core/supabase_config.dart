import 'package:flutter/services.dart';

/// Loads local credentials from the `supabase.env` asset.
///
/// Keys:
/// - `SUPABASE_URL`
/// - `SUPABASE_PUBLISHABLE_KEY`
/// - `MEDIA_API_BASE_URL` (optional until the media backend exists)
///
/// Never put the Supabase **secret** key in the Flutter app.
class SupabaseConfig {
  SupabaseConfig._();

  static String url = '';
  static String publishableKey = '';
  static String mediaApiBaseUrl = '';
  static bool _loaded = false;

  static bool get isConfigured =>
      url.isNotEmpty && publishableKey.isNotEmpty;

  /// Parses `supabase.env` from Flutter assets, then applies dart-define fallbacks.
  static Future<void> load() async {
    if (_loaded) return;

    try {
      final raw = await rootBundle.loadString('supabase.env');
      final parsed = _parseEnv(raw);
      url = (parsed['SUPABASE_URL'] ?? '').trim();
      publishableKey = (parsed['SUPABASE_PUBLISHABLE_KEY'] ?? '').trim();
      mediaApiBaseUrl = (parsed['MEDIA_API_BASE_URL'] ?? '').trim();
    } catch (_) {
      url = '';
      publishableKey = '';
      mediaApiBaseUrl = '';
    }

    const defineUrl = String.fromEnvironment('SUPABASE_URL');
    const defineKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
    const defineMedia = String.fromEnvironment('MEDIA_API_BASE_URL');
    if (url.isEmpty && defineUrl.isNotEmpty) url = defineUrl;
    if (publishableKey.isEmpty && defineKey.isNotEmpty) {
      publishableKey = defineKey;
    }
    if (mediaApiBaseUrl.isEmpty && defineMedia.isNotEmpty) {
      mediaApiBaseUrl = defineMedia;
    }

    _loaded = true;
  }

  static void assertConfigured() {
    if (!isConfigured) {
      throw StateError(
        'Missing Supabase config.\n'
        'Create supabase.env at the project root (see supabase.env.example) with:\n'
        '  SUPABASE_URL=https://YOUR_PROJECT.supabase.co\n'
        '  SUPABASE_PUBLISHABLE_KEY=your_publishable_key\n'
        'Do not use the Supabase secret key in the Flutter client.',
      );
    }
  }

  static Map<String, String> _parseEnv(String raw) {
    final result = <String, String>{};
    for (final line in raw.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final index = trimmed.indexOf('=');
      if (index <= 0) continue;
      final key = trimmed.substring(0, index).trim();
      var value = trimmed.substring(index + 1).trim();
      if ((value.startsWith('"') && value.endsWith('"')) ||
          (value.startsWith("'") && value.endsWith("'"))) {
        value = value.substring(1, value.length - 1);
      }
      result[key] = value;
    }
    return result;
  }
}
