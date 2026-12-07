import 'package:flutter_test/flutter_test.dart';
import 'package:lyrify_app/data/local/recently_played_store.dart';
import 'package:lyrify_app/data/local/recently_shown_store.dart';
import 'package:lyrify_app/data/models/audio_job.dart';
import 'package:lyrify_app/data/models/home_feed.dart';
import 'package:lyrify_app/data/models/media_item.dart';
import 'package:lyrify_app/data/models/media_type.dart';
import 'package:lyrify_app/data/remote/media_repository.dart';
import 'package:lyrify_app/providers/catalog_provider.dart';

class _HomeRepo implements MediaRepository {
  _HomeRepo({this.failHome = false});

  bool failHome;
  int homeCalls = 0;

  static const _item = MediaItem(
    id: 'home1',
    title: 'Home Hit',
    artist: 'Home Artist',
    thumbnailUrl: '',
    sourceType: MediaSourceType.youtube,
    playback: MediaPlaybackInfo(
      mode: PlaybackMode.youtubeIframe,
      youtubeVideoId: 'home1',
    ),
    download: MediaDownloadInfo(allowed: true),
  );

  @override
  Future<HomeFeed> getHome() async {
    homeCalls += 1;
    if (failHome) {
      throw MediaApiException('backend down', code: 'upstream');
    }
    return const HomeFeed(
      popular: [_item],
      recommended: [_item],
      recent: [],
    );
  }

  @override
  Future<List<MediaItem>> search(String query, {int limit = 20}) async =>
      const [];

  @override
  Future<MediaItem> getMedia(String id) async => _item;

  @override
  Future<MediaPlaybackInfo> getPlayback(String id) async => _item.playback;

  @override
  Future<AudioJob> requestAudioDownload(String id, {String format = 'mp3'}) async {
    throw MediaApiException('n/a', code: 'internal');
  }

  @override
  Future<AudioJob> getAudioJob(String jobId) async {
    throw MediaApiException('n/a', code: 'not_found');
  }

  @override
  Future<AudioJob> cancelAudioJob(String jobId) async {
    throw MediaApiException('n/a', code: 'not_found');
  }
}

void main() {
  test('loadHome populates popular and recommended', () async {
    final catalog = CatalogProvider(
      mediaRepository: _HomeRepo(),
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    expect(catalog.homeLoading, isFalse);
    final future = catalog.loadHome();
    expect(catalog.homeLoading, isTrue);
    await future;
    expect(catalog.homeReady, isTrue);
    expect(catalog.homeError, isNull);
    expect(catalog.popular, hasLength(1));
    expect(catalog.popular.first.title, 'Home Hit');
    expect(catalog.recommendedFor(), isNotEmpty);
  });

  test('loadHome error keeps retryable state', () async {
    final repo = _HomeRepo(failHome: true);
    final catalog = CatalogProvider(
      mediaRepository: repo,
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    await catalog.loadHome();
    expect(catalog.homeError, contains('backend down'));
    expect(catalog.homeReady, isFalse);

    repo.failHome = false;
    await catalog.retryHome();
    expect(catalog.homeError, isNull);
    expect(catalog.homeReady, isTrue);
    expect(repo.homeCalls, 2);
  });
}
