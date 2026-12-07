import '../../data/models/song.dart';
import '../../recommendations/play_history_entry.dart';
import '../../recommendations/recommendation_engine.dart';

/// Home "Recommended for You" builder — delegates to [RecommendationEngine].
///
/// Kept as a stable entry point for CatalogProvider and existing tests.
List<Song> buildLocalRecommendations({
  required List<Song> recent,
  required List<Song> searched,
  required List<Song> downloaded,
  required List<Song> popular,
  List<Song> fallbackRecommended = const [],
  List<PlayHistoryEntry> playHistory = const [],
  List<String> searchQueries = const [],
  List<String> recentlyShownIds = const [],
  String? excludeSongId,
  int limit = 10,
  RecommendationEngine? engine,
  DateTime? now,
}) {
  final history = playHistory.isNotEmpty
      ? playHistory
      : [
          for (var i = 0; i < recent.length; i++)
            PlayHistoryEntry(
              song: recent[i],
              playCount: 1,
              // Older list positions → older synthetic timestamps.
              lastPlayedAt: (now ?? DateTime.now())
                  .subtract(Duration(hours: i + 1)),
            ),
        ];

  return (engine ?? RecommendationEngine()).rank(
    popular: popular,
    serverRecommended: fallbackRecommended,
    playHistory: history,
    searched: searched,
    searchQueries: searchQueries,
    downloaded: downloaded,
    recentlyShownIds: recentlyShownIds,
    excludeSongId: excludeSongId,
    limit: limit,
    now: now,
  );
}
