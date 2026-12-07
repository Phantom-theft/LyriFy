import '../models/lyrics.dart';

/// Abstraction for lyrics lookup (M4.1). UI will consume this in M4.2+.
abstract class LyricsRepository {
  Future<LyricsDocument?> getLyrics(
    String mediaId, {
    String? title,
    String? artist,
  });
}
