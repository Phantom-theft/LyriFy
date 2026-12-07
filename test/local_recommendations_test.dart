import 'package:flutter_test/flutter_test.dart';
import 'package:lyrify_app/data/models/song.dart';
import 'package:lyrify_app/recommendations/play_history_entry.dart';
import 'package:lyrify_app/ui/home/local_recommendations.dart';

Song _song(String id, {String title = '', String artist = ''}) => Song(
      id: id,
      title: title.isEmpty ? 'Song $id' : title,
      artist: artist.isEmpty ? 'Artist $id' : artist,
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: id,
    );

void main() {
  final now = DateTime(2026, 6, 1, 12);

  test('builds recommended without crashing on mixed signals', () {
    final result = buildLocalRecommendations(
      recent: [_song('r1'), _song('r2')],
      searched: [_song('s1'), _song('r1')],
      downloaded: [_song('d1')],
      popular: [_song('p1'), _song('p2'), _song('p3')],
      limit: 10,
      now: now,
    );
    expect(result, isNotEmpty);
    expect(result.map((s) => s.id).toSet().length, result.length);
  });

  test('uses fallback recommended when history is empty', () {
    final result = buildLocalRecommendations(
      recent: const [],
      searched: const [],
      downloaded: const [],
      popular: [_song('p1'), _song('p2')],
      fallbackRecommended: [_song('f1'), _song('f2')],
      limit: 5,
      now: now,
    );
    expect(result.map((s) => s.id).toSet(), containsAll(['f1', 'f2']));
  });

  test('excludes selected song and respects limit', () {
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

  test('does not create duplicates', () {
    final result = buildLocalRecommendations(
      recent: [_song('x')],
      searched: [_song('x')],
      downloaded: [_song('x')],
      popular: [_song('x'), _song('y')],
      limit: 10,
      now: now,
    );
    expect(result.where((s) => s.id == 'x'), hasLength(1));
  });

  test('play history entries influence ranking', () {
    final result = buildLocalRecommendations(
      recent: const [],
      playHistory: [
        PlayHistoryEntry(
          song: _song('fav', artist: 'Fav Artist'),
          playCount: 5,
          lastPlayedAt: now.subtract(const Duration(days: 2)),
        ),
      ],
      searched: const [],
      downloaded: const [],
      popular: [
        _song('fav2', artist: 'Fav Artist'),
        _song('other', artist: 'Other'),
      ],
      limit: 5,
      now: now,
    );
    expect(result.first.artist, 'Fav Artist');
  });
}
