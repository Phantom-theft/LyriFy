import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:lyrify_app/app.dart';
import 'package:lyrify_app/core/theme.dart';
import 'package:lyrify_app/data/local/local_db.dart';
import 'package:lyrify_app/data/local/recently_played_store.dart';
import 'package:lyrify_app/data/local/recently_shown_store.dart';
import 'package:lyrify_app/data/models/download_item.dart';
import 'package:lyrify_app/data/models/media_type.dart';
import 'package:lyrify_app/data/models/song.dart';
import 'package:lyrify_app/data/remote/mock_lyrics_repository.dart';
import 'package:lyrify_app/data/remote/mock_media_repository.dart';
import 'package:lyrify_app/data/storage/download_manager.dart';
import 'package:lyrify_app/data/storage/media_storage.dart';
import 'package:lyrify_app/providers/auth_provider.dart';
import 'package:lyrify_app/providers/catalog_provider.dart';
import 'package:lyrify_app/providers/download_provider.dart';
import 'package:lyrify_app/providers/lyrics_provider.dart';
import 'package:lyrify_app/providers/playback_controller.dart';
import 'package:lyrify_app/ui/home/home_screen.dart';
import 'package:lyrify_app/ui/home/home_widgets.dart';
import 'package:lyrify_app/ui/player/mini_player.dart';
import 'package:lyrify_app/ui/player/offline_playback.dart';
import 'package:lyrify_app/ui/widgets/lyrify_artwork.dart';
import 'package:lyrify_app/ui/widgets/no_overscroll_scroll_behavior.dart';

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

Song _song(
  String id, {
  String? title,
  String? artist,
  bool downloadAllowed = false,
}) =>
    Song(
      id: id,
      title: title ?? 'Track $id',
      artist: artist ?? 'Artist $id',
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: id,
      duration: const Duration(minutes: 3, seconds: 15),
      downloadAllowed: downloadAllowed,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    const channel = MethodChannel('com.ryanheise.just_audio.methods');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => null);
  });

  tearDownAll(() {
    const channel = MethodChannel('com.ryanheise.just_audio.methods');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<Widget> buildHomeHarness({
    required CatalogProvider catalog,
    DownloadProvider? downloads,
    AuthProvider? auth,
    PlaybackController? playback,
    GoRouter? router,
  }) async {
    final effectiveAuth = auth ?? AuthProvider(debugBypassAuth: true);
    if (!effectiveAuth.isReady) {
      await effectiveAuth.init();
    }
    final effectiveDownloads = downloads ?? DownloadProvider();
    final effectivePlayback = playback ?? PlaybackController();

    final appRouter = router ??
        GoRouter(
          initialLocation: '/home',
          routes: [
            GoRoute(
              path: '/home',
              builder: (_, _) => const HomeScreen(),
            ),
            GoRoute(
              path: '/search',
              builder: (_, _) => const Scaffold(body: Text('Search Route')),
            ),
            GoRoute(
              path: '/downloads',
              builder: (_, _) => const Scaffold(body: Text('Downloads Route')),
            ),
            GoRoute(
              path: '/settings',
              builder: (_, _) => const Scaffold(body: Text('Settings Route')),
            ),
            GoRoute(
              path: '/player/:songId',
              builder: (_, state) {
                final extra = state.extra;
                final mode = extra is OfflinePlayback ? 'offline' : 'online';
                return Scaffold(
                  body: Text('Player ${state.pathParameters['songId']} $mode'),
                );
              },
            ),
          ],
        );

    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: catalog),
        ChangeNotifierProvider.value(value: effectiveDownloads),
        ChangeNotifierProvider.value(value: effectiveAuth),
        ChangeNotifierProvider.value(value: effectivePlayback),
      ],
      child: MaterialApp.router(
        theme: buildLyrifyTheme(),
        scrollBehavior: const NoOverscrollScrollBehavior(),
        routerConfig: appRouter,
      ),
    );
  }

  testWidgets('Home shows top bar, chips, sections, and hides empty Downloads',
      (tester) async {
    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    catalog.debugSeedHomeFeed(
      popular: [
        _song('p1', title: 'Pop Song 1', artist: 'Artist One'),
        _song('p2', title: 'Pop Song 2', artist: 'Artist Two'),
      ],
      recommended: [
        _song('r1', title: 'Rec Song 1', artist: 'Artist Three'),
      ],
    );

    final playback = PlaybackController();
    addTearDown(playback.dispose);

    await tester.pumpWidget(
      await buildHomeHarness(catalog: catalog, playback: playback),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('home-profile-avatar')), findsOneWidget);
    expect(find.text('Lyrify'), findsOneWidget);
    expect(find.text('All'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('Downloads'), findsOneWidget);
    expect(find.text('Recently Played'), findsOneWidget);

    expect(find.text('Recents'), findsOneWidget);
    expect(find.text('See all'), findsOneWidget);
    expect(find.text('No recently played songs yet'), findsOneWidget);
    expect(find.text('Start listening'), findsOneWidget);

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
    // Downloads section must stay hidden in "All" when downloads are empty.
    expect(find.byType(HomeDiscoveryCard), findsWidgets);
    expect(find.text('Manage'), findsNothing);
  });

  testWidgets('Home Recents shows local history and excludes current song from M4.8 recs',
      (tester) async {
    final current = _song('cur', title: 'Currently Playing', artist: 'Cur Artist');
    final recA = _song('recA', title: 'Discovery Alpha', artist: 'Alpha Artist');
    final recB = _song('recB', title: 'Discovery Beta', artist: 'Beta Artist');
    final recent1 = _song('his1', title: 'Recent Track', artist: 'Recent Artist');

    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore([recent1]),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    await catalog.init();
    catalog.debugSeedHomeFeed(
      popular: [current, recA, recB],
      recommended: [current, recA, recB],
    );

    final playback = PlaybackController();
    addTearDown(playback.dispose);
    playback.debugSeedYoutubeSession(current);

    await tester.pumpWidget(
      await buildHomeHarness(catalog: catalog, playback: playback),
    );
    await tester.pumpAndSettle();

    // Recents shows real local played song without empty state.
    expect(find.text('No recently played songs yet'), findsNothing);
    expect(find.byType(HomeRecentsCard), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(HomeRecentsCard),
        matching: find.text('Recent Track'),
      ),
      findsOneWidget,
    );

    // Every artwork uses fixed square AspectRatio(1) with BoxFit.cover when present.
    for (final artwork in tester.widgetList<LyrifyArtwork>(find.byType(LyrifyArtwork))) {
      final aspect = tester.widget<AspectRatio>(
        find.descendant(
          of: find.byWidget(artwork),
          matching: find.byType(AspectRatio),
        ),
      );
      expect(aspect.aspectRatio, 1.0);
    }

    // Scroll down to Recommended for you and verify current song is excluded.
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

    expect(find.text('Discovery Alpha'), findsWidgets);
    expect(find.text('Discovery Beta'), findsWidgets);
    final recs = catalog.recommendedFor(excludeSongId: 'cur');
    expect(recs.map((s) => s.id), isNot(contains('cur')));
  });

  testWidgets('Category chips filter sections and See all switches to Recently Played',
      (tester) async {
    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore([
        _song('r1', title: 'History Track', artist: 'History Artist'),
      ]),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    await catalog.init();
    catalog.debugSeedHomeFeed(
      popular: [_song('p1', title: 'Popular Track', artist: 'Pop Artist')],
      recommended: [_song('m1', title: 'Rec Track', artist: 'Rec Artist')],
    );

    final playback = PlaybackController();
    addTearDown(playback.dispose);

    await tester.pumpWidget(
      await buildHomeHarness(catalog: catalog, playback: playback),
    );
    await tester.pumpAndSettle();

    // Tap Music chip -> Recents hidden, Start listening + Popular music shown.
    await tester.tap(find.byKey(const Key('home-chip-music')));
    await tester.pumpAndSettle();
    expect(find.text('Recents'), findsNothing);
    expect(find.text('Start listening'), findsOneWidget);
    expect(find.text('Popular music'), findsOneWidget);

    // Tap Downloads chip when empty -> compact empty banner shown.
    await tester.tap(find.byKey(const Key('home-chip-downloads')));
    await tester.pumpAndSettle();
    expect(find.text('No downloaded songs yet'), findsOneWidget);

    // Return to All and tap See all on Recents.
    await tester.tap(find.byKey(const Key('home-chip-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('See all'));
    await tester.pumpAndSettle();
    expect(find.text('Recently played'), findsOneWidget);
    expect(find.text('History Track'), findsOneWidget);
  });

  testWidgets('Tapping Start listening row and overflow menu uses existing playback flow',
      (tester) async {
    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    catalog.debugSeedHomeFeed(
      popular: [
        _song('q1', title: 'Quick Hit', artist: 'Quick Artist', downloadAllowed: true),
      ],
    );

    final playback = PlaybackController();
    addTearDown(playback.dispose);

    await tester.pumpWidget(
      await buildHomeHarness(catalog: catalog, playback: playback),
    );
    await tester.pumpAndSettle();

    // Open overflow menu on Start listening row.
    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('Play song'), findsOneWidget);
    expect(find.text('Download MP3 for offline'), findsOneWidget);

    // Tap Play song -> opens existing /player/:songId route.
    await tester.tap(find.text('Play song'));
    await tester.pumpAndSettle();
    expect(find.text('Player q1 online'), findsOneWidget);
  });

  testWidgets('Home profile avatar opens Settings route', (tester) async {
    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    catalog.debugSeedHomeFeed(popular: [_song('p1')]);
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    await tester.pumpWidget(
      await buildHomeHarness(catalog: catalog, playback: playback),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('home-profile-avatar')));
    await tester.pumpAndSettle();
    expect(find.text('Settings Route'), findsOneWidget);
  });

  Future<DownloadProvider> createTestDownloads(
    WidgetTester tester, {
    List<DownloadItem> seedItems = const [],
  }) async {
    late Directory tempDir;
    late LocalDb localDb;
    late DownloadProvider downloads;

    await tester.runAsync(() async {
      tempDir = await Directory.systemTemp.createTemp('lyrify_home_dl_');
      PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
      final storage = MediaStorage(
        overrideRoot: Directory('${tempDir.path}/lyrify'),
      );
      localDb = LocalDb(
        database: await databaseFactory.openDatabase(
          '${tempDir.path}/test.db',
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

      for (final item in seedItems) {
        final mp3File = File('${tempDir.path}/${item.songId}.mp3');
        await mp3File.writeAsBytes([0x49, 0x44, 0x33, 0x00]);
        await localDb.upsertDownload(
          DownloadItem(
            songId: item.songId,
            localPath: mp3File.path,
            fileSize: 4,
            downloadedAt: item.downloadedAt,
            title: item.title,
            artist: item.artist,
            durationSeconds: item.durationSeconds,
            thumbnailUrl: item.thumbnailUrl,
            mediaType: item.mediaType,
            fileExtension: item.fileExtension,
          ),
        );
      }

      downloads = DownloadProvider(
        db: localDb,
        storage: storage,
        mediaRepository: MockMediaRepository(),
        manager: DownloadManager(
          db: localDb,
          storage: storage,
          mediaRepository: MockMediaRepository(),
        ),
      );
      await downloads.init();
    });

    addTearDown(() async {
      await tester.runAsync(() async {
        await localDb.close();
        try {
          if (await tempDir.exists()) {
            await tempDir.delete(recursive: true);
          }
        } on PathAccessException {
          // ignore Windows lock in test cleanup
        }
      });
    });

    return downloads;
  }

  testWidgets('Home Downloads section appears when downloads exist and opens offline player',
      (tester) async {
    final downloads = await createTestDownloads(
      tester,
      seedItems: [
        DownloadItem(
          songId: 'dl1',
          localPath: '',
          fileSize: 4,
          downloadedAt: DateTime(2026, 6, 1),
          title: 'Offline Jam',
          artist: 'Offline Artist',
          durationSeconds: 180,
          thumbnailUrl: '',
          mediaType: MediaType.audio,
          fileExtension: 'mp3',
        ),
      ],
    );

    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    catalog.debugSeedHomeFeed(popular: [_song('p1', title: 'Online Hit')]);
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    await tester.pumpWidget(
      await buildHomeHarness(
        catalog: catalog,
        downloads: downloads,
        playback: playback,
      ),
    );
    await tester.pumpAndSettle();

    // Tap Downloads chip to verify downloaded song launches offline playback.
    await tester.tap(find.byKey(const Key('home-chip-downloads')));
    await tester.pumpAndSettle();
    expect(find.text('Offline Jam'), findsOneWidget);

    await tester.tap(find.text('Offline Jam'));
    await tester.pumpAndSettle();
    expect(find.text('Player dl1 offline'), findsOneWidget);
  });

  testWidgets('Home layout handles narrow phones and large text scale without overflow',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 640));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore([
        _song(
          'r1',
          title: 'A Very Long Recently Played Track Title That Must Ellipsize Cleanly',
          artist: 'Very Long Artist Name',
        ),
      ]),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    await catalog.init();
    catalog.debugSeedHomeFeed(
      popular: [
        _song(
          'p1',
          title: 'Another Long Popular Song Title For Narrow Phone Screens',
          artist: 'Popular Artist Name',
        ),
      ],
    );

    final playback = PlaybackController();
    addTearDown(playback.dispose);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 640),
          textScaler: TextScaler.linear(1.3),
        ),
        child: await buildHomeHarness(catalog: catalog, playback: playback),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);

    final homeScroll = tester.widget<CustomScrollView>(
      find.descendant(
        of: find.byType(HomeScreen),
        matching: find.byType(CustomScrollView),
      ),
    );
    expect(homeScroll.physics, kClampedAlwaysScrollablePhysics);
  });

  testWidgets('MiniPlayer persists across Home, Search, Downloads, and Library tabs',
      (tester) async {
    final downloads = await createTestDownloads(tester);

    final auth = AuthProvider(debugBypassAuth: true);
    await auth.init();

    final catalog = CatalogProvider(
      mediaRepository: MockMediaRepository(),
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    await catalog.init();
    catalog.debugSeedHomeFeed(popular: [_song('p1', title: 'Home Song')]);

    final playback = PlaybackController();
    addTearDown(playback.dispose);
    playback.debugSeedYoutubeSession(
      _song('now1', title: 'Persistent Track', artist: 'Persistent Artist'),
    );

    await tester.pumpWidget(
      LyrifyApp(
        authProvider: auth,
        catalogProvider: catalog,
        downloadProvider: downloads,
        lyricsProvider: LyricsProvider(repository: MockLyricsRepository()),
        playbackController: playback,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MiniPlayer), findsOneWidget);
    expect(find.text('Persistent Track'), findsOneWidget);

    for (final tab in ['Search', 'Downloads', 'Library', 'Home']) {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(tab),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(MiniPlayer), findsOneWidget);
      expect(find.text('Persistent Track'), findsOneWidget);
    }
  });
}
