import '../../core/supabase_config.dart';
import 'http_lyrics_repository.dart';
import 'lyrics_repository.dart';
import 'mock_lyrics_repository.dart';

/// Builds lyrics repository from env (HTTP when MEDIA_API_BASE_URL is set).
LyricsRepository createLyricsRepository() {
  final base = SupabaseConfig.mediaApiBaseUrl.trim();
  if (base.isNotEmpty) {
    return HttpLyricsRepository(baseUrl: base);
  }
  return MockLyricsRepository();
}
