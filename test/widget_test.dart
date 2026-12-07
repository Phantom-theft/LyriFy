import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:lyrify_app/app.dart';
import 'package:lyrify_app/data/local/local_db.dart';
import 'package:lyrify_app/ui/home/home_screen.dart';
import 'package:lyrify_app/data/models/audio_job.dart';
import 'package:lyrify_app/data/models/home_feed.dart';
import 'package:lyrify_app/data/models/media_item.dart';
import 'package:lyrify_app/data/models/media_type.dart';
import 'package:lyrify_app/data/remote/media_repository.dart';
import 'package:lyrify_app/data/storage/download_manager.dart';
import 'package:lyrify_app/data/storage/media_storage.dart';
import 'package:lyrify_app/data/remote/mock_lyrics_repository.dart';
import 'package:lyrify_app/providers/auth_provider.dart';
import 'package:lyrify_app/providers/catalog_provider.dart';
import 'package:lyrify_app/providers/download_provider.dart';
import 'package:lyrify_app/providers/lyrics_provider.dart';

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.root);

  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getTemporaryPath() async => root;
}

class _FakeMediaRepository implements MediaRepository {
  @override
  Future<List<MediaItem>> search(String query, {int limit = 20}) async {
    return [
      const MediaItem(
        id: 'dQw4w9WgXcQ',
        title: 'Fake Lyrics Video',
        artist: 'Test Channel',
        thumbnailUrl: '',
        sourceType: MediaSourceType.youtube,
        playback: MediaPlaybackInfo(
          mode: PlaybackMode.youtubeIframe,
          youtubeVideoId: 'dQw4w9WgXcQ',
        ),
        download: MediaDownloadInfo(allowed: true),
      ),
    ];
  }

  @override
  Future<MediaItem> getMedia(String id) async {
    final items = await search(id);
    return items.first;
  }

  @override
  Future<MediaPlaybackInfo> getPlayback(String id) async {
    final item = await getMedia(id);
    return item.playback;
  }

  @override
  Future<HomeFeed> getHome() async {
    final items = await search('fake');
    return HomeFeed(
      popular: items,
      recommended: items,
      recent: const [],
    );
  }

  @override
  Future<AudioJob> requestAudioDownload(
    String id, {
    String format = 'mp3',
  }) async {
    throw MediaApiException('not exercised in widget test', code: 'internal');
  }

  @override
  Future<AudioJob> getAudioJob(String jobId) async {
    throw MediaApiException('not exercised in widget test', code: 'not_found');
  }

  @override
  Future<AudioJob> cancelAudioJob(String jobId) async {
    throw MediaApiException('not exercised in widget test', code: 'not_found');
  }
}

void main() {
  late Directory tempDir;
  late LocalDb localDb;
  late DownloadProvider downloadProvider;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = await Directory.systemTemp.createTemp('lyrify_m2_');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);

    final storage = MediaStorage(
      overrideRoot: Directory('${tempDir.path}/lyrify'),
    );
    localDb = LocalDb(
      database: await databaseFactory.openDatabase(
        '${tempDir.path}/lyrify_test.db',
        options: OpenDatabaseOptions(
          version: LocalDb.schemaVersion,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE downloaded_videos (
                song_id TEXT PRIMARY KEY,
                local_path TEXT NOT NULL,
                file_size INTEGER NOT NULL,
                downloaded_at TEXT NOT NULL,
                title TEXT NOT NULL,
                artist TEXT NOT NULL,
                duration_seconds INTEGER NOT NULL,
                thumbnail_url TEXT NOT NULL,
                media_type TEXT NOT NULL DEFAULT 'video',
                file_extension TEXT NOT NULL DEFAULT 'mp4'
              )
            ''');
          },
        ),
      ),
    );

    final media = _FakeMediaRepository();
    downloadProvider = DownloadProvider(
      db: localDb,
      storage: storage,
      mediaRepository: media,
      manager: DownloadManager(
        db: localDb,
        storage: storage,
        mediaRepository: media,
      ),
    );
    await downloadProvider.init();
  });

  tearDown(() async {
    await localDb.close();
    try {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } on PathAccessException {
      // Windows may keep a short lock; safe to ignore in tests.
    }
  });

  testWidgets('Unauthenticated launch shows auth screen', (tester) async {
    final auth = AuthProvider();
    await auth.init();

    await tester.pumpWidget(
      LyrifyApp(
        downloadProvider: downloadProvider,
        authProvider: auth,
        lyricsProvider: LyricsProvider(repository: MockLyricsRepository()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Lyrify'), findsOneWidget);
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('Sign up'), findsOneWidget);
    expect(find.text('Home'), findsNothing);
  });

  testWidgets('Authenticated home shows redesigned sections and empty recents',
      (tester) async {
    final auth = AuthProvider(debugBypassAuth: true);
    await auth.init();

    final catalog = CatalogProvider(
      mediaRepository: _FakeMediaRepository(),
    );
    await catalog.loadHome();

    await tester.pumpWidget(
      LyrifyApp(
        downloadProvider: downloadProvider,
        authProvider: auth,
        catalogProvider: catalog,
        lyricsProvider: LyricsProvider(repository: MockLyricsRepository()),
      ),
    );
    await tester.pumpAndSettle();

    expect(catalog.homeReady, isTrue);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Recents'), findsOneWidget);
    expect(find.text('See all'), findsOneWidget);
    expect(find.text('No recently played songs yet'), findsOneWidget);
    expect(find.text('Start listening'), findsOneWidget);
    expect(find.text('Fake Lyrics Video'), findsWidgets);

    // Slivers below the fold are built lazily — scroll until Discovery sections appear.
    await tester.scrollUntilVisible(
      find.text('Recommended for you'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(HomeScreen),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();

    expect(find.text('Popular music'), findsOneWidget);
    expect(find.text('Recommended for you'), findsOneWidget);
    expect(find.text('Featured'), findsNothing);
  });

  testWidgets('Search returns results from MediaRepository', (tester) async {
    final auth = AuthProvider(debugBypassAuth: true);
    await auth.init();
    final catalog = CatalogProvider(mediaRepository: _FakeMediaRepository());

    await tester.pumpWidget(
      LyrifyApp(
        downloadProvider: downloadProvider,
        authProvider: auth,
        catalogProvider: catalog,
        lyricsProvider: LyricsProvider(repository: MockLyricsRepository()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'hello');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(find.text('Fake Lyrics Video'), findsOneWidget);
    expect(find.text('Test Channel'), findsOneWidget);
  });

  testWidgets('Authenticated downloads tab shows empty state', (tester) async {
    final auth = AuthProvider(debugBypassAuth: true);
    await auth.init();

    await tester.pumpWidget(
      LyrifyApp(
        downloadProvider: downloadProvider,
        authProvider: auth,
        lyricsProvider: LyricsProvider(repository: MockLyricsRepository()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Downloads'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No downloads yet'), findsOneWidget);
  });
}
