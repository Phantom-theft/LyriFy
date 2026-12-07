import '../../core/supabase_config.dart';
import 'http_media_repository.dart';
import 'media_repository.dart';
import 'mock_media_repository.dart';

/// Builds the catalog media repository from env configuration.
///
/// When [SupabaseConfig.mediaApiBaseUrl] is set → [HttpMediaRepository].
/// Otherwise → [MockMediaRepository] (tests / offline scaffold).
MediaRepository createMediaRepository({
  Future<String?> Function()? accessTokenProvider,
}) {
  final base = SupabaseConfig.mediaApiBaseUrl.trim();
  if (base.isNotEmpty) {
    return HttpMediaRepository(
      baseUrl: base,
      accessTokenProvider: accessTokenProvider,
    );
  }
  return MockMediaRepository();
}
