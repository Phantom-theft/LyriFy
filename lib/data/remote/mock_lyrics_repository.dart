import '../models/lyrics.dart';
import 'lyrics_repository.dart';

/// In-memory lyrics for tests / offline scaffold.
class MockLyricsRepository implements LyricsRepository {
  MockLyricsRepository({this.documents = const {}});

  final Map<String, LyricsDocument> documents;

  @override
  Future<LyricsDocument?> getLyrics(
    String mediaId, {
    String? title,
    String? artist,
  }) async {
    return documents[mediaId];
  }
}
