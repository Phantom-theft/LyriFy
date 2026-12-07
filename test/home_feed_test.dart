import 'package:flutter_test/flutter_test.dart';
import 'package:lyrify_app/data/models/home_feed.dart';
import 'package:lyrify_app/data/models/media_type.dart';
import 'package:lyrify_app/data/remote/mock_media_repository.dart';

void main() {
  test('HomeFeed parses popular/recommended/recent JSON', () {
    final feed = HomeFeed.fromJson({
      'popular': [
        {
          'id': 'abc123',
          'title': 'Popular Song',
          'artist': 'Artist A',
          'thumbnailUrl': 'https://example.com/a.jpg',
          'sourceType': 'youtube',
          'playback': {
            'mode': 'youtube_iframe',
            'youtubeVideoId': 'abc123',
          },
          'download': {'allowed': true},
          'durationSeconds': 200,
        },
      ],
      'recommended': [
        {
          'id': 'def456',
          'title': 'Recommended Song',
          'artist': 'Artist B',
          'thumbnailUrl': '',
          'sourceType': 'youtube',
          'playback': {
            'mode': 'youtube_iframe',
            'youtubeVideoId': 'def456',
          },
          'download': {'allowed': false},
        },
      ],
      'recent': [],
    });

    expect(feed.popular, hasLength(1));
    expect(feed.popular.first.id, 'abc123');
    expect(feed.popular.first.sourceType, MediaSourceType.youtube);
    expect(feed.popular.first.playback.youtubeVideoId, 'abc123');
    expect(feed.recommended.first.title, 'Recommended Song');
    expect(feed.recent, isEmpty);
  });

  test('HomeFeed handles missing arrays safely', () {
    final feed = HomeFeed.fromJson({});
    expect(feed.popular, isEmpty);
    expect(feed.recommended, isEmpty);
    expect(feed.recent, isEmpty);
  });

  test('MockMediaRepository getHome returns popular and recommended', () async {
    final repo = MockMediaRepository();
    final feed = await repo.getHome();
    expect(feed.popular, isNotEmpty);
    expect(feed.recommended, isNotEmpty);
    expect(feed.recent, isEmpty);
    expect(feed.popular.first.playback.youtubeVideoId, isNotNull);
  });
}
