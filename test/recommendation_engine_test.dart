import 'package:flutter_test/flutter_test.dart';
import 'package:lyrify_app/data/models/song.dart';
import 'package:lyrify_app/recommendations/play_history_entry.dart';
import 'package:lyrify_app/recommendations/recommendation_engine.dart';
import 'package:lyrify_app/recommendations/recommendation_weights.dart';
import 'package:lyrify_app/ui/home/local_recommendations.dart';

Song _song(
  String id, {
  String? artist,
  String? title,
}) =>
    Song(
      id: id,
      title: title ?? 'Song $id',
      artist: artist ?? 'Artist $id',
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: id,
    );

void main() {
  final now = DateTime(2026, 6, 1, 12);

  test('cold start uses popular / server fallback', () {
    final result = buildLocalRecommendations(
      recent: const [],
      searched: const [],
      downloaded: const [],
      popular: [_song('p1'), _song('p2'), _song('p3')],
      fallbackRecommended: [_song('f1'), _song('f2')],
      limit: 5,
      now: now,
    );
    expect(result, isNotEmpty);
    expect(result.map((s) => s.id).toSet(), containsAll(['f1', 'f2', 'p1']));
  });

  test('empty metadata does not crash', () {
    final result = RecommendationEngine().rank(
      popular: [
        const Song(
          id: 'x',
          title: '',
          artist: '',
          thumbnailUrl: '',
          source: SongSource.youtube,
        ),
      ],
      serverRecommended: const [],
      playHistory: const [],
      searched: const [],
      searchQueries: const [],
      downloaded: const [],
      limit: 5,
      now: now,
    );
    expect(result.map((s) => s.id), ['x']);
  });

  test('duplicate media ids are removed', () {
    final result = buildLocalRecommendations(
      recent: [_song('x')],
      searched: [_song('x')],
      downloaded: [_song('x')],
      popular: [_song('x'), _song('y')],
      limit: 10,
      now: now,
    );
    expect(result.where((s) => s.id == 'x'), hasLength(1));
    expect(result.map((s) => s.id), contains('y'));
  });

  test('frequently played artist ranks above unrelated popular', () {
    final engine = RecommendationEngine();
    final history = [
      PlayHistoryEntry(
        song: _song('a1', artist: 'Taylor Swift'),
        playCount: 4,
        lastPlayedAt: now.subtract(const Duration(days: 2)),
      ),
      PlayHistoryEntry(
        song: _song('a2', artist: 'Taylor Swift'),
        playCount: 3,
        lastPlayedAt: now.subtract(const Duration(days: 3)),
      ),
    ];
    final ranked = engine.rank(
      popular: [
        _song('p1', artist: 'Random Act'),
        _song('ts3', artist: 'Taylor Swift', title: 'New Track'),
      ],
      serverRecommended: const [],
      playHistory: history,
      searched: const [],
      searchQueries: const [],
      downloaded: const [],
      limit: 5,
      now: now,
    );
    expect(ranked.first.artist, 'Taylor Swift');
  });

  test('very recent play is penalized vs older affinity', () {
    final engine = RecommendationEngine();
    final scores = engine.scoreCandidates(
      popular: [_song('fresh'), _song('older')],
      serverRecommended: const [],
      playHistory: [
        PlayHistoryEntry(
          song: _song('fresh'),
          playCount: 2,
          lastPlayedAt: now.subtract(const Duration(minutes: 5)),
        ),
        PlayHistoryEntry(
          song: _song('older'),
          playCount: 2,
          lastPlayedAt: now.subtract(const Duration(days: 2)),
        ),
      ],
      searched: const [],
      searchQueries: const [],
      downloaded: const [],
      now: now,
    );
    final byId = {for (final s in scores) s.song.id: s.score};
    expect(byId['older']!, greaterThan(byId['fresh']!));
  });

  test('recently shown songs are penalized', () {
    final engine = RecommendationEngine();
    final scores = engine.scoreCandidates(
      popular: [_song('shown'), _song('unseen')],
      serverRecommended: const [],
      playHistory: const [],
      searched: const [],
      searchQueries: const [],
      downloaded: const [],
      recentlyShownIds: const ['shown'],
      now: now,
    );
    final byId = {for (final s in scores) s.song.id: s.score};
    expect(byId['unseen']!, greaterThan(byId['shown']!));
  });

  test('search and download affinity boost candidates', () {
    final engine = RecommendationEngine();
    final scores = engine.scoreCandidates(
      popular: [
        _song('d1', artist: 'Billie'),
        _song('other', artist: 'ZZZ'),
      ],
      serverRecommended: const [],
      playHistory: const [],
      searched: [_song('s1', artist: 'Billie', title: 'birds')],
      searchQueries: const ['billie'],
      downloaded: [_song('d1', artist: 'Billie')],
      now: now,
    );
    final byId = {for (final s in scores) s.song.id: s.score};
    expect(byId['d1']!, greaterThan(byId['other']!));
  });

  test('artist diversity caps early batch concentration', () {
    final engine = RecommendationEngine(
      weights: const RecommendationWeights(maxPerArtistInBatch: 2),
    );
    final ranked = [
      for (var i = 0; i < 5; i++)
        RecommendationScore(
          song: _song('t$i', artist: 'Same Artist'),
          score: 100.0 - i,
          isExploration: false,
          isPopularPool: true,
        ),
      RecommendationScore(
        song: _song('other', artist: 'Someone Else'),
        score: 50,
        isExploration: true,
        isPopularPool: true,
      ),
    ];
    final diversified = engine.applyArtistDiversity(ranked, maxPerArtist: 2);
    final firstThreeArtists =
        diversified.take(3).map((s) => s.song.artist).toList();
    expect(
      firstThreeArtists.where((a) => a == 'Same Artist').length,
      lessThanOrEqualTo(2),
    );
    expect(diversified.map((s) => s.song.id), contains('other'));
  });

  test('exploration candidates are marked and can appear in blend', () {
    final engine = RecommendationEngine();
    final scores = engine.scoreCandidates(
      popular: [_song('new1'), _song('hist1')],
      serverRecommended: const [],
      playHistory: [
        PlayHistoryEntry(
          song: _song('hist1'),
          playCount: 1,
          lastPlayedAt: now.subtract(const Duration(days: 3)),
        ),
      ],
      searched: const [],
      searchQueries: const [],
      downloaded: const [],
      now: now,
    );
    final exploration = scores.where((s) => s.isExploration).map((s) => s.song.id);
    expect(exploration, contains('new1'));
    expect(exploration, isNot(contains('hist1')));
  });

  test('excludeSongId and limit are respected', () {
    final result = buildLocalRecommendations(
      recent: [_song('a'), _song('b'), _song('c')],
      searched: const [],
      downloaded: const [],
      popular: [_song('d'), _song('e')],
      excludeSongId: 'b',
      limit: 3,
      now: now,
    );
    expect(result.map((s) => s.id), isNot(contains('b')));
    expect(result.length, lessThanOrEqualTo(3));
  });
}
