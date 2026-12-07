import 'package:flutter_test/flutter_test.dart';
import 'package:lyrify_app/data/local/recently_played_store.dart';
import 'package:lyrify_app/data/local/recently_shown_store.dart';
import 'package:lyrify_app/data/models/audio_job.dart';
import 'package:lyrify_app/data/models/home_feed.dart';
import 'package:lyrify_app/data/models/media_item.dart';
import 'package:lyrify_app/data/models/song.dart';
import 'package:lyrify_app/data/remote/media_repository.dart';
import 'package:lyrify_app/providers/catalog_provider.dart';
import 'package:lyrify_app/recommendations/play_history_entry.dart';

class _EmptyRepo implements MediaRepository {
  @override
  Future<HomeFeed> getHome() async =>
      const HomeFeed(popular: [], recommended: [], recent: []);

  @override
  Future<List<MediaItem>> search(String query, {int limit = 20}) async =>
      const [];

  @override
  Future<MediaItem> getMedia(String id) async {
    throw MediaApiException('missing', code: 'not_found');
  }

  @override
  Future<MediaPlaybackInfo> getPlayback(String id) async {
    throw MediaApiException('missing', code: 'not_found');
  }

  @override
  Future<AudioJob> requestAudioDownload(String id, {String format = 'mp3'}) async {
    throw MediaApiException('missing', code: 'not_found');
  }

  @override
  Future<AudioJob> getAudioJob(String jobId) async {
    throw MediaApiException('missing', code: 'not_found');
  }

  @override
  Future<AudioJob> cancelAudioJob(String jobId) async {
    throw MediaApiException('missing', code: 'not_found');
  }
}

Song _song(String id) => Song(
      id: id,
      title: 'Title $id',
      artist: 'Artist $id',
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: id,
    );

void main() {
  test('memory store survives reload round-trip', () async {
    final store = MemoryRecentlyPlayedStore();
    await store.save([_song('a'), _song('b')]);
    final loaded = await store.load();
    expect(loaded.map((s) => s.id).toList(), ['a', 'b']);
  });

  test('entries persist playCount and lastPlayedAt', () async {
    final store = MemoryRecentlyPlayedStore();
    final playedAt = DateTime(2026, 1, 2);
    await store.saveEntries([
      PlayHistoryEntry(song: _song('a'), playCount: 3, lastPlayedAt: playedAt),
    ]);
    final loaded = await store.loadEntries();
    expect(loaded, hasLength(1));
    expect(loaded.first.playCount, 3);
    expect(loaded.first.lastPlayedAt, playedAt);
  });

  test('legacy song-only json maps migrate via fromJson', () {
    final entry = PlayHistoryEntry.fromJson(_song('z').toJson());
    expect(entry.song.id, 'z');
    expect(entry.playCount, 1);
  });

  test('rememberPlayed moves duplicate to top and persists', () async {
    final store = MemoryRecentlyPlayedStore();
    final catalog = CatalogProvider(
      mediaRepository: _EmptyRepo(),
      recentlyPlayedStore: store,
      recentlyShownStore: MemoryRecentlyShownStore(),
      recentLimit: 10,
      playRecordDebounce: Duration.zero,
    );
    await catalog.init();

    catalog.rememberPlayed(_song('a'));
    catalog.rememberPlayed(_song('b'));
    catalog.rememberPlayed(_song('a'));

    expect(catalog.recentlyPlayed.map((s) => s.id).toList(), ['a', 'b']);
    expect(catalog.playHistory.first.playCount, greaterThanOrEqualTo(2));

    final reloaded = CatalogProvider(
      mediaRepository: _EmptyRepo(),
      recentlyPlayedStore: store,
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    await reloaded.init();
    expect(reloaded.recentlyPlayed.map((s) => s.id).toList(), ['a', 'b']);
  });

  test('rememberPlayed debounces rapid duplicate at top', () async {
    final store = MemoryRecentlyPlayedStore();
    final catalog = CatalogProvider(
      mediaRepository: _EmptyRepo(),
      recentlyPlayedStore: store,
      recentlyShownStore: MemoryRecentlyShownStore(),
      playRecordDebounce: const Duration(minutes: 1),
    );
    catalog.rememberPlayed(_song('a'));
    catalog.rememberPlayed(_song('a'));
    expect(catalog.recentlyPlayed, hasLength(1));
    expect(catalog.playHistory.first.playCount, 1);
  });
}
