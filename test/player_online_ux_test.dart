import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:lyrify_app/data/local/recently_played_store.dart';
import 'package:lyrify_app/data/local/recently_shown_store.dart';
import 'package:lyrify_app/data/models/download_item.dart';
import 'package:lyrify_app/data/models/lyrics.dart';
import 'package:lyrify_app/data/models/media_type.dart';
import 'package:lyrify_app/data/models/song.dart';
import 'package:lyrify_app/providers/catalog_provider.dart';
import 'package:lyrify_app/providers/download_provider.dart';
import 'package:lyrify_app/providers/lyrics_provider.dart';
import 'package:lyrify_app/providers/playback_controller.dart';
import 'package:lyrify_app/ui/player/full_lyrics_screen.dart';
import 'package:lyrify_app/ui/player/lyrics_preview.dart';
import 'package:lyrify_app/ui/player/offline_playback.dart';
import 'package:lyrify_app/ui/player/player_screen.dart';
import 'package:lyrify_app/ui/player/player_transport_controls.dart';
import 'package:lyrify_app/ui/widgets/no_overscroll_scroll_behavior.dart';
import 'package:lyrify_app/ui/widgets/song_card.dart';

Song _ytSong(
  String id, {
  String title = '',
  String artist = 'Artist',
}) =>
    Song(
      id: id,
      title: title.isEmpty ? 'Title $id' : title,
      artist: artist,
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: id,
      duration: const Duration(minutes: 3),
      downloadAllowed: true,
    );

DownloadItem _audioItem(String id) => DownloadItem(
      songId: id,
      localPath: '/tmp/lyrify_missing_$id.mp3',
      fileSize: 1,
      downloadedAt: DateTime(2026, 1, 1),
      title: 'Offline $id',
      artist: 'Offline Artist',
      durationSeconds: 90,
      thumbnailUrl: '',
      mediaType: MediaType.audio,
      fileExtension: 'mp3',
    );

Future<void> _pumpPlayer({
  required WidgetTester tester,
  required PlaybackController playback,
  required CatalogProvider catalog,
  required LyricsProvider lyrics,
  required DownloadProvider downloads,
  required Widget home,
  GoRouter? router,
}) async {
  // Player media + metadata exceed the default 600px test height; grow the
  // surface so transport / lyrics / recommendations are built in-viewport.
  await tester.binding.setSurfaceSize(const Size(800, 1800));
  addTearDown(() async {
    await tester.binding.setSurfaceSize(null);
  });

  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: playback),
        ChangeNotifierProvider.value(value: catalog),
        ChangeNotifierProvider.value(value: lyrics),
        ChangeNotifierProvider.value(value: downloads),
      ],
      child: router == null
          ? MaterialApp(
              scrollBehavior: const NoOverscrollScrollBehavior(),
              home: home,
            )
          : MaterialApp.router(
              scrollBehavior: const NoOverscrollScrollBehavior(),
              routerConfig: router,
            ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    const channel = MethodChannel('com.ryanheise.just_audio.methods');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => null);
  });

  tearDownAll(() {
    const channel = MethodChannel('com.ryanheise.just_audio.methods');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets(
      'online player uses compact transport, Lyrics button, and M4.8 recs',
      (tester) async {
    final current = _ytSong('cur', title: 'Current Song', artist: 'Cur Artist');
    final recA = _ytSong('recA', title: 'Rec Song A', artist: 'Artist A');
    final recB = _ytSong('recB', title: 'Rec Song B', artist: 'Artist B');

    final playback = PlaybackController();
    playback.debugSeedYoutubeSession(
      current,
      position: const Duration(seconds: 42),
    );

    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    catalog.cacheSong(current);
    catalog.debugSeedHomeFeed(popular: [current, recA, recB]);

    final lyrics = LyricsProvider();
    final downloads = DownloadProvider();

    await _pumpPlayer(
      tester: tester,
      playback: playback,
      catalog: catalog,
      lyrics: lyrics,
      downloads: downloads,
      home: PlayerScreen(songId: current.id, initialSong: current),
    );

    expect(find.text('Current Song'), findsWidgets);
    expect(find.byType(PlayerTransportControls), findsOneWidget);
    final transport = tester.widget<PlayerTransportControls>(
      find.byType(PlayerTransportControls),
    );
    expect(transport.compact, isTrue);
    expect(transport.showSeekBar, isTrue);

    final playBtn = tester.widget<IconButton>(
      find.byKey(const Key('transport-play-pause')),
    );
    expect(playBtn.iconSize, 40);

    expect(find.byKey(const Key('transport-prev')), findsOneWidget);
    expect(find.byKey(const Key('transport-next')), findsOneWidget);

    expect(find.byKey(const Key('player-lyrics-button')), findsOneWidget);
    expect(find.text('Lyrics'), findsOneWidget);
    expect(find.byType(LyricsPreview), findsNothing);

    expect(find.byKey(const Key('player-recommended-section')), findsOneWidget);
    expect(find.text('Recommended for you'), findsOneWidget);
    expect(find.text('Rec Song A'), findsOneWidget);
    expect(find.text('Rec Song B'), findsOneWidget);
    expect(find.byType(SongCard), findsNWidgets(2));
    expect(
      find.descendant(
        of: find.byKey(const Key('player-recommended-section')),
        matching: find.text('Current Song'),
      ),
      findsNothing,
    );

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.scrollBehavior, isA<NoOverscrollScrollBehavior>());

    await _unmount(tester);
    playback.dispose();
  });

  testWidgets('play/pause uses shared PlaybackController AudioPlayer only',
      (tester) async {
    final current = _ytSong('play1');
    final playback = PlaybackController();
    playback.debugSeedYoutubeSession(current);
    final audioBefore = playback.audioPlayer;

    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    catalog.cacheSong(current);
    catalog.debugSeedHomeFeed(popular: [current]);

    await _pumpPlayer(
      tester: tester,
      playback: playback,
      catalog: catalog,
      lyrics: LyricsProvider(),
      downloads: DownloadProvider(),
      home: PlayerScreen(songId: current.id, initialSong: current),
    );

    expect(find.byKey(const Key('transport-play-pause')), findsOneWidget);
    await tester.tap(find.byKey(const Key('transport-play-pause')));
    await tester.pump();
    expect(identical(playback.audioPlayer, audioBefore), isTrue);

    await _unmount(tester);
    playback.dispose();
  });

  testWidgets('Lyrics button opens Full Lyrics without restarting playback',
      (tester) async {
    final current = _ytSong('lyr1', title: 'Lyric Song');
    final playback = PlaybackController();
    const seededPosition = Duration(seconds: 77);
    playback.debugSeedYoutubeSession(current, position: seededPosition);

    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    catalog.cacheSong(current);
    catalog.debugSeedHomeFeed(popular: [current]);

    final lyrics = LyricsProvider();
    lyrics.debugSetReadyForTest(
      mediaId: current.id,
      document: LyricsDocument(
        mediaId: current.id,
        title: current.title,
        artist: current.artist,
        plainText: 'Line one',
        syncedLines: const [
          SyncedLyricLine(startMs: 0, endMs: 2000, text: 'Line one'),
        ],
        source: const LyricsSource(provider: 'test', synced: true),
      ),
    );

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              PlayerScreen(songId: current.id, initialSong: current),
        ),
        GoRoute(
          path: '/lyrics',
          builder: (_, _) => const FullLyricsScreen(),
        ),
      ],
    );

    await _pumpPlayer(
      tester: tester,
      playback: playback,
      catalog: catalog,
      lyrics: lyrics,
      downloads: DownloadProvider(),
      home: const SizedBox.shrink(),
      router: router,
    );

    final songIdBefore = playback.currentSong?.id;
    final positionBefore = playback.position;

    expect(find.byKey(const Key('player-lyrics-button')), findsOneWidget);
    await tester.tap(find.byKey(const Key('player-lyrics-button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(FullLyricsScreen), findsOneWidget);
    expect(find.text('Line one'), findsOneWidget);
    expect(find.byType(PlayerTransportControls), findsWidgets);
    expect(playback.currentSong?.id, songIdBefore);
    expect(playback.position, positionBefore);
    expect(playback.hasSession, isTrue);

    await _unmount(tester);
    playback.dispose();
  });

  testWidgets('tapping recommended song replaces player route', (tester) async {
    final current = _ytSong('cur2', title: 'Now Playing');
    final next = _ytSong('next2', title: 'Next Rec', artist: 'Next Artist');

    final playback = PlaybackController();
    playback.debugSeedYoutubeSession(current);
    final audioBefore = playback.audioPlayer;

    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    catalog.cacheSong(current);
    catalog.cacheSong(next);
    catalog.debugSeedHomeFeed(popular: [current, next]);

    String? openedId;
    Song? openedExtra;
    var playerBuilds = 0;

    final router = GoRouter(
      initialLocation: '/player/${current.id}',
      routes: [
        GoRoute(
          path: '/player/:songId',
          builder: (context, state) {
            openedId = state.pathParameters['songId'];
            openedExtra = state.extra is Song ? state.extra as Song : null;
            final id = state.pathParameters['songId']!;
            playerBuilds += 1;
            // First mount: real PlayerScreen. After replace: lightweight page so
            // tests do not spin up a YouTube iframe controller.
            if (playerBuilds == 1) {
              return PlayerScreen(
                songId: id,
                initialSong: current,
              );
            }
            return Scaffold(
              body: Text('Opened $id'),
            );
          },
        ),
      ],
    );

    await _pumpPlayer(
      tester: tester,
      playback: playback,
      catalog: catalog,
      lyrics: LyricsProvider(),
      downloads: DownloadProvider(),
      home: const SizedBox.shrink(),
      router: router,
    );

    expect(find.text('Next Rec'), findsOneWidget);
    await tester.ensureVisible(find.text('Next Rec'));
    await tester.tap(find.text('Next Rec'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(openedId, 'next2');
    expect(openedExtra?.id, 'next2');
    expect(find.text('Opened next2'), findsOneWidget);
    expect(identical(playback.audioPlayer, audioBefore), isTrue);

    await _unmount(tester);
    playback.dispose();
  });

  testWidgets('offline player keeps lyrics preview and skips online recs',
      (tester) async {
    final item = _audioItem('off1');
    final offline = OfflinePlayback(
      item: item,
      queueSongIds: const ['off1', 'off2'],
    );

    final playback = PlaybackController();
    playback.debugSeedOfflineSession(offline);

    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    catalog.debugSeedHomeFeed(
      popular: [
        _ytSong('off1', title: 'Offline off1'),
        _ytSong('recX', title: 'Should Not Show'),
      ],
    );

    final lyrics = LyricsProvider();
    lyrics.debugSetReadyForTest(
      mediaId: 'off1',
      document: const LyricsDocument(
        mediaId: 'off1',
        title: 'Offline off1',
        artist: 'Offline Artist',
        plainText: 'Offline line',
        syncedLines: [
          SyncedLyricLine(startMs: 0, endMs: 1000, text: 'Offline line'),
        ],
        source: LyricsSource(provider: 'test', synced: true),
      ),
    );

    await _pumpPlayer(
      tester: tester,
      playback: playback,
      catalog: catalog,
      lyrics: lyrics,
      downloads: DownloadProvider(),
      home: PlayerScreen(
        songId: 'off1',
        initialSong: offline.toSong(),
        offlinePlayback: offline,
      ),
    );

    final transport = tester.widget<PlayerTransportControls>(
      find.byType(PlayerTransportControls),
    );
    expect(transport.compact, isFalse);
    expect(find.byType(LyricsPreview), findsOneWidget);
    expect(find.byKey(const Key('player-lyrics-button')), findsNothing);
    expect(find.byKey(const Key('player-recommended-section')), findsNothing);
    expect(find.text('Should Not Show'), findsNothing);

    final nextBtn = tester.widget<IconButton>(
      find.byKey(const Key('transport-next')),
    );
    expect(nextBtn.onPressed, isNotNull);

    await _unmount(tester);
    playback.dispose();
  });

  test('recommendedFor excludes current song for player section', () {
    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    final a = _ytSong('a');
    final b = _ytSong('b');
    final c = _ytSong('c');
    catalog.debugSeedHomeFeed(popular: [a, b, c]);

    final recs = catalog.recommendedFor(excludeSongId: 'a', limit: 10);
    expect(recs.map((s) => s.id), isNot(contains('a')));
    expect(recs, isNotEmpty);
  });

  testWidgets(
      'recommendations refresh when current online song changes A→B',
      (tester) async {
    final songA = _ytSong('songA', title: 'Song A Title', artist: 'Artist A');
    final songB = _ytSong('songB', title: 'Song B Title', artist: 'Artist B');
    final songC = _ytSong('songC', title: 'Song C Title', artist: 'Artist C');
    final songD = _ytSong('songD', title: 'Song D Title', artist: 'Artist D');

    final playback = PlaybackController();
    playback.debugSeedYoutubeSession(songA);

    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    catalog.debugSeedHomeFeed(popular: [songA, songB, songC, songD]);

    final lyrics = LyricsProvider();
    final downloads = DownloadProvider();

    await _pumpPlayer(
      tester: tester,
      playback: playback,
      catalog: catalog,
      lyrics: lyrics,
      downloads: downloads,
      home: PlayerScreen(songId: songA.id, initialSong: songA),
    );

    expect(find.byKey(const Key('player-recommended-section')), findsOneWidget);
    expect(find.text('Song B Title'), findsOneWidget);
    expect(find.text('Song C Title'), findsOneWidget);
    expect(find.text('Song D Title'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('player-recommended-section')),
        matching: find.text('Song A Title'),
      ),
      findsNothing,
    );

    // Simulate replace to B: route songId + shared session both move to B.
    playback.debugSeedYoutubeSession(songB);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: playback),
          ChangeNotifierProvider.value(value: catalog),
          ChangeNotifierProvider.value(value: lyrics),
          ChangeNotifierProvider.value(value: downloads),
        ],
        child: MaterialApp(
          scrollBehavior: const NoOverscrollScrollBehavior(),
          home: PlayerScreen(songId: songB.id, initialSong: songB),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byKey(const Key('player-recommended-section')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('player-recommended-section')),
        matching: find.text('Song B Title'),
      ),
      findsNothing,
    );
    expect(find.text('Song A Title'), findsOneWidget);
    expect(find.text('Song C Title'), findsOneWidget);
    expect(find.text('Song D Title'), findsOneWidget);

    final recsForB = catalog.recommendedFor(excludeSongId: 'songB', limit: 8);
    expect(recsForB.map((s) => s.id), isNot(contains('songB')));
    expect(recsForB.map((s) => s.id), contains('songA'));

    await _unmount(tester);
    playback.dispose();
  });

  testWidgets(
      'rapid A→B→C online song changes keep only C recommendations',
      (tester) async {
    final songA = _ytSong('raA', title: 'Rapid A');
    final songB = _ytSong('raB', title: 'Rapid B');
    final songC = _ytSong('raC', title: 'Rapid C');
    final songD = _ytSong('raD', title: 'Rapid D');
    final songE = _ytSong('raE', title: 'Rapid E');

    final playback = PlaybackController();
    playback.debugSeedYoutubeSession(songA);

    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    catalog.debugSeedHomeFeed(
      popular: [songA, songB, songC, songD, songE],
    );

    final lyrics = LyricsProvider();
    final downloads = DownloadProvider();

    Future<void> openSong(Song song) async {
      playback.debugSeedYoutubeSession(song);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: playback),
            ChangeNotifierProvider.value(value: catalog),
            ChangeNotifierProvider.value(value: lyrics),
            ChangeNotifierProvider.value(value: downloads),
          ],
          child: MaterialApp(
            scrollBehavior: const NoOverscrollScrollBehavior(),
            home: PlayerScreen(songId: song.id, initialSong: song),
          ),
        ),
      );
    }

    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() async {
      await tester.binding.setSurfaceSize(null);
    });

    await openSong(songA);
    await openSong(songB);
    await openSong(songC);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(playback.currentSong?.id, 'raC');
    expect(find.byKey(const Key('player-recommended-section')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('player-recommended-section')),
        matching: find.text('Rapid C'),
      ),
      findsNothing,
    );
    // Prior currents can appear as recommendations for C.
    expect(find.text('Rapid A'), findsOneWidget);
    expect(find.text('Rapid B'), findsOneWidget);
    expect(find.text('Rapid D'), findsOneWidget);

    final recs = catalog.recommendedFor(excludeSongId: 'raC', limit: 8);
    expect(recs.map((s) => s.id), isNot(contains('raC')));

    await _unmount(tester);
    playback.dispose();
  });

  testWidgets(
      'tapping recommendation refreshes section and scrolls to top',
      (tester) async {
    final songA = _ytSong('tapA', title: 'Tap Song A', artist: 'AA');
    final songB = _ytSong('tapB', title: 'Tap Song B', artist: 'BB');
    final songC = _ytSong('tapC', title: 'Tap Song C', artist: 'CC');
    final songD = _ytSong('tapD', title: 'Tap Song D', artist: 'DD');

    final playback = PlaybackController();
    playback.debugSeedYoutubeSession(songA);
    final audioBefore = playback.audioPlayer;

    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    catalog.debugSeedHomeFeed(popular: [songA, songB, songC, songD]);

    final lyrics = LyricsProvider();
    final downloads = DownloadProvider();

    // Mirror production: page keyed by concrete song id.
    final router = GoRouter(
      initialLocation: '/player/${songA.id}',
      routes: [
        GoRoute(
          path: '/player/:songId',
          pageBuilder: (context, state) {
            final id = state.pathParameters['songId']!;
            final extra = state.extra is Song ? state.extra as Song : null;
            final song = extra ??
                catalog.songById(id) ??
                (id == songA.id ? songA : songB);
            WidgetsBinding.instance.addPostFrameCallback((_) {
              // Avoid creating a real YouTube iframe in widget tests.
              if (playback.currentSong?.id != song.id ||
                  playback.youtubeController != null) {
                playback.debugSeedYoutubeSession(song);
              }
            });
            return NoTransitionPage<void>(
              key: ValueKey<String>('player-$id'),
              child: PlayerScreen(songId: id, initialSong: song),
            );
          },
        ),
      ],
    );

    await _pumpPlayer(
      tester: tester,
      playback: playback,
      catalog: catalog,
      lyrics: lyrics,
      downloads: downloads,
      home: const SizedBox.shrink(),
      router: router,
    );

    ScrollPosition playerScrollPosition() => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byKey(const Key('player-scroll-view')),
            matching: find.byType(Scrollable),
          ),
        )
        .position;

    // Shrink viewport so content overflows, then scroll to the recommendation
    // list (non-zero offset) before tapping — matching the real A→scroll→tap UX.
    await tester.binding.setSurfaceSize(const Size(800, 500));
    await tester.pump();
    expect(playerScrollPosition().maxScrollExtent, greaterThan(0));
    playerScrollPosition().jumpTo(playerScrollPosition().maxScrollExtent);
    await tester.pump();
    expect(playerScrollPosition().pixels, greaterThan(0));
    expect(find.text('Tap Song B'), findsOneWidget);

    await tester.tap(find.text('Tap Song B'));
    await tester.pump();
    // playSong may start; seed overrides iframe in post-frame.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(router.state.uri.path, '/player/tapB');
    expect(identical(playback.audioPlayer, audioBefore), isTrue);
    expect(find.byType(PlayerScreen), findsOneWidget);

    // New page / scroll-to-top lands at offset 0.
    expect(playerScrollPosition().pixels, 0);

    // Expand viewport so the recommendation sliver is built for assertions.
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    await tester.pump();
    expect(find.byKey(const Key('player-recommended-section')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('player-recommended-section')),
        matching: find.text('Tap Song B'),
      ),
      findsNothing,
    );
    // Previous song can appear in the new recommendation list.
    expect(find.text('Tap Song A'), findsWidgets);
    expect(playback.currentSong?.id, 'tapB');

    await _unmount(tester);
    playback.dispose();
  });

  testWidgets('player scrolls to top when online song changes', (tester) async {
    final songA = _ytSong('scA', title: 'Scroll A');
    final songB = _ytSong('scB', title: 'Scroll B');
    final songC = _ytSong('scC', title: 'Scroll C');

    final playback = PlaybackController();
    playback.debugSeedYoutubeSession(songA);

    final catalog = CatalogProvider(
      recentlyPlayedStore: MemoryRecentlyPlayedStore(),
      recentlyShownStore: MemoryRecentlyShownStore(),
    );
    catalog.debugSeedHomeFeed(popular: [songA, songB, songC]);

    final lyrics = LyricsProvider();
    final downloads = DownloadProvider();

    await _pumpPlayer(
      tester: tester,
      playback: playback,
      catalog: catalog,
      lyrics: lyrics,
      downloads: downloads,
      home: PlayerScreen(songId: songA.id, initialSong: songA),
    );

    ScrollPosition playerScrollPosition() => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byKey(const Key('player-scroll-view')),
            matching: find.byType(Scrollable),
          ),
        )
        .position;

    // Shrink viewport so the player content can actually scroll.
    await tester.binding.setSurfaceSize(const Size(800, 500));
    await tester.pump();
    expect(playerScrollPosition().maxScrollExtent, greaterThan(0));
    playerScrollPosition().jumpTo(120);
    await tester.pump();
    expect(playerScrollPosition().pixels, greaterThan(0));

    // Same State path (didUpdateWidget): must jump to top.
    playback.debugSeedYoutubeSession(songB);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: playback),
          ChangeNotifierProvider.value(value: catalog),
          ChangeNotifierProvider.value(value: lyrics),
          ChangeNotifierProvider.value(value: downloads),
        ],
        child: MaterialApp(
          scrollBehavior: const NoOverscrollScrollBehavior(),
          home: PlayerScreen(songId: songB.id, initialSong: songB),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(playerScrollPosition().pixels, 0);
    expect(
      find.descendant(
        of: find.byKey(const Key('player-recommended-section')),
        matching: find.text('Scroll B'),
      ),
      findsNothing,
    );

    await _unmount(tester);
    playback.dispose();
  });

  test('rapid offline playOffline keeps latest request (latest-request-wins)',
      () async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    final a = OfflinePlayback(item: _audioItem('ra'));
    final b = OfflinePlayback(item: _audioItem('rb'));
    final c = OfflinePlayback(item: _audioItem('rc'));

    final f1 = playback.playOffline(a, autoPlay: false);
    final f2 = playback.playOffline(b, autoPlay: false);
    final f3 = playback.playOffline(c, autoPlay: false);
    await Future.wait([f1, f2, f3]);

    expect(playback.currentSong?.id, 'rc');
    expect(identical(playback.audioPlayer, playback.audioPlayer), isTrue);
  });
}
