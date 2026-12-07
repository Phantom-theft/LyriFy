import '../data/models/song.dart';
import 'play_history_entry.dart';
import 'recommendation_normalize.dart';
import 'recommendation_weights.dart';

/// Scored candidate produced during ranking (testable intermediate).
class RecommendationScore {
  const RecommendationScore({
    required this.song,
    required this.score,
    required this.isExploration,
    required this.isPopularPool,
  });

  final Song song;
  final double score;
  final bool isExploration;
  final bool isPopularPool;
}

/// Deterministic YouTube-style Home recommendation engine (local-only signals).
class RecommendationEngine {
  RecommendationEngine({
    this.weights = RecommendationWeights.defaults,
  });

  final RecommendationWeights weights;

  /// Full ranking pipeline → ordered songs for Home "Recommended for You".
  List<Song> rank({
    required List<Song> popular,
    required List<Song> serverRecommended,
    required List<PlayHistoryEntry> playHistory,
    required List<Song> searched,
    required List<String> searchQueries,
    required List<Song> downloaded,
    List<String> recentlyShownIds = const [],
    String? excludeSongId,
    int limit = 10,
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final scored = scoreCandidates(
      popular: popular,
      serverRecommended: serverRecommended,
      playHistory: playHistory,
      searched: searched,
      searchQueries: searchQueries,
      downloaded: downloaded,
      recentlyShownIds: recentlyShownIds,
      excludeSongId: excludeSongId,
      now: clock,
    );
    if (scored.isEmpty) return const [];

    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      return a.song.id.compareTo(b.song.id);
    });

    final diversified = applyArtistDiversity(
      scored,
      maxPerArtist: weights.maxPerArtistInBatch,
    );

    final blended = injectExplorationAndPopular(
      ranked: diversified,
      limit: limit,
      personalizedShare: weights.personalizedShare,
      popularShare: weights.popularShare,
      explorationShare: weights.explorationShare,
    );

    return blended.take(limit).map((s) => s.song).toList(growable: false);
  }

  /// Collect → normalize → dedupe → score (no diversity yet).
  List<RecommendationScore> scoreCandidates({
    required List<Song> popular,
    required List<Song> serverRecommended,
    required List<PlayHistoryEntry> playHistory,
    required List<Song> searched,
    required List<String> searchQueries,
    required List<Song> downloaded,
    List<String> recentlyShownIds = const [],
    String? excludeSongId,
    required DateTime now,
  }) {
    final byId = <String, Song>{};
    void add(Song song) {
      final id = song.id.trim();
      if (id.isEmpty) return;
      if (excludeSongId != null && id == excludeSongId) return;
      byId.putIfAbsent(id, () => song);
    }

    for (final e in playHistory) {
      add(e.song);
    }
    for (final s in searched) {
      add(s);
    }
    for (final s in downloaded) {
      add(s);
    }
    for (final s in serverRecommended) {
      add(s);
    }
    for (final s in popular) {
      add(s);
    }

    final playById = {for (final e in playHistory) e.song.id: e};
    final artistPlays = <String, int>{};
    for (final e in playHistory) {
      final key = normalizeRecommendationToken(e.song.artist);
      if (key.isEmpty) continue;
      artistPlays[key] = (artistPlays[key] ?? 0) + e.playCount;
    }

    final downloadedIds = {for (final s in downloaded) s.id};
    final downloadedArtists = {
      for (final s in downloaded)
        if (normalizeRecommendationToken(s.artist).isNotEmpty)
          normalizeRecommendationToken(s.artist),
    };

    final searchArtistKeys = <String>{};
    final searchTitleKeywords = <String>{};
    for (final s in searched) {
      final artist = normalizeRecommendationToken(s.artist);
      if (artist.isNotEmpty) searchArtistKeys.add(artist);
      searchTitleKeywords.addAll(recommendationKeywords(s.title));
    }
    for (final q in searchQueries) {
      searchTitleKeywords.addAll(recommendationKeywords(q));
      final qNorm = normalizeRecommendationToken(q);
      if (qNorm.isNotEmpty) searchArtistKeys.add(qNorm);
    }

    final playedIds = playById.keys.toSet();
    final searchedIds = {for (final s in searched) s.id};
    final shown = recentlyShownIds.toSet();
    final popularIds = {for (final s in popular) s.id};
    final popularSet = {...popularIds, for (final s in serverRecommended) s.id};

    final out = <RecommendationScore>[];
    for (final song in byId.values) {
      final artistKey = normalizeRecommendationToken(song.artist);
      var score = 0.0;

      final inPopularPool = popularSet.contains(song.id);
      if (inPopularPool) {
        score += weights.popularity;
      }

      final history = playById[song.id];
      if (history != null) {
        score += weights.recentlyPlayed;
        final age = now.difference(history.lastPlayedAt);
        if (age <= weights.veryRecentPlayWindow) {
          score += weights.veryRecentPlayPenalty;
        } else if (age <= weights.recentPlayWindow) {
          score += weights.recentPlayPenalty;
        }
      }

      final artistCount = artistPlays[artistKey] ?? 0;
      if (artistCount >= weights.frequentArtistMinPlays) {
        score += weights.frequentArtist;
      } else if (artistCount >= weights.moderateArtistMinPlays) {
        score += weights.moderateArtist;
      }

      if (artistKey.isNotEmpty && searchArtistKeys.contains(artistKey)) {
        score += weights.searchAffinity;
      } else if (recommendationKeywords(song.title)
          .intersection(searchTitleKeywords)
          .isNotEmpty) {
        score += weights.searchAffinity * 0.6;
      }

      if (downloadedIds.contains(song.id)) {
        score += weights.downloadedSong;
      } else if (artistKey.isNotEmpty &&
          downloadedArtists.contains(artistKey)) {
        score += weights.downloadedArtist;
      }

      // Lightweight similarity: same artist as a frequently played artist.
      if (artistKey.isNotEmpty &&
          artistCount > 0 &&
          history == null &&
          !downloadedIds.contains(song.id)) {
        score += weights.similarArtist;
      }
      final titleOverlap = recommendationKeywords(song.title)
          .intersection(searchTitleKeywords);
      if (titleOverlap.isNotEmpty && history == null) {
        score += weights.similarTitle;
      }

      final seenBefore = playedIds.contains(song.id) ||
          downloadedIds.contains(song.id) ||
          searchedIds.contains(song.id);
      final isExploration = !seenBefore;
      if (isExploration) {
        score += weights.exploration;
      }

      if (shown.contains(song.id)) {
        score += weights.recentlyShownPenalty;
      }

      out.add(
        RecommendationScore(
          song: song,
          score: score,
          isExploration: isExploration,
          isPopularPool: inPopularPool,
        ),
      );
    }
    return out;
  }

  /// Cap early-batch concentration of one artist.
  List<RecommendationScore> applyArtistDiversity(
    List<RecommendationScore> ranked, {
    required int maxPerArtist,
  }) {
    if (ranked.isEmpty || maxPerArtist <= 0) return ranked;
    final counts = <String, int>{};
    final primary = <RecommendationScore>[];
    final deferred = <RecommendationScore>[];

    for (final item in ranked) {
      final key = normalizeRecommendationToken(item.song.artist);
      final used = key.isEmpty ? 0 : (counts[key] ?? 0);
      if (key.isEmpty || used < maxPerArtist) {
        primary.add(item);
        if (key.isNotEmpty) counts[key] = used + 1;
      } else {
        deferred.add(item);
      }
    }
    return [...primary, ...deferred];
  }

  /// Soft blend so the feed is not 100% history then 100% popular.
  List<RecommendationScore> injectExplorationAndPopular({
    required List<RecommendationScore> ranked,
    required int limit,
    required double personalizedShare,
    required double popularShare,
    required double explorationShare,
  }) {
    if (ranked.length <= limit) return ranked;

    final personalizedSlots =
        (limit * personalizedShare).round().clamp(1, limit);
    final popularSlots = (limit * popularShare).round().clamp(0, limit);
    final explorationSlots =
        (limit * explorationShare).round().clamp(0, limit);

    final picked = <RecommendationScore>[];
    final pickedIds = <String>{};

    void takeWhere(
      int slots,
      bool Function(RecommendationScore s) test,
    ) {
      var taken = 0;
      for (final item in ranked) {
        if (taken >= slots) break;
        if (!test(item)) continue;
        if (!pickedIds.add(item.song.id)) continue;
        picked.add(item);
        taken++;
      }
    }

    takeWhere(
      personalizedSlots,
      (s) => !s.isExploration || s.score >= weights.popularity,
    );
    takeWhere(popularSlots, (s) => s.isPopularPool);
    takeWhere(explorationSlots, (s) => s.isExploration);

    for (final item in ranked) {
      if (picked.length >= limit) break;
      if (!pickedIds.add(item.song.id)) continue;
      picked.add(item);
    }
    return picked;
  }
}
