import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:lyrify_app/data/models/download_item.dart';
import 'package:lyrify_app/data/models/lyrics.dart';
import 'package:lyrify_app/data/models/media_type.dart';
import 'package:lyrify_app/providers/download_provider.dart';
import 'package:lyrify_app/providers/lyrics_provider.dart';
import 'package:lyrify_app/providers/playback_controller.dart';
import 'package:lyrify_app/ui/player/full_lyrics_screen.dart';
import 'package:lyrify_app/ui/player/offline_playback.dart';
import 'package:lyrify_app/ui/player/player_transport_controls.dart';
import 'package:lyrify_app/ui/widgets/no_overscroll_scroll_behavior.dart';

DownloadItem _item(String id) => DownloadItem(
      songId: id,
      localPath: '/tmp/lyrify_missing_$id.mp3',
      fileSize: 1,
      downloadedAt: DateTime(2026, 1, 1),
      title: 'Title $id',
      artist: 'Artist $id',
      durationSeconds: 90,
      thumbnailUrl: '',
      mediaType: MediaType.audio,
      fileExtension: 'mp3',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('full lyrics uses shared playback and shows transport',
      (tester) async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);
    final lyrics = LyricsProvider();
    final downloads = DownloadProvider();

    playback.debugSeedOfflineSession(
      OfflinePlayback(
        item: _item('s1'),
        queueSongIds: const ['s1', 's2'],
      ),
    );

    lyrics.debugSetReadyForTest(
      mediaId: 's1',
      document: const LyricsDocument(
        mediaId: 's1',
        title: 'Title s1',
        artist: 'Artist s1',
        plainText: 'Hello world',
        syncedLines: [
          SyncedLyricLine(startMs: 0, endMs: 2000, text: 'Hello world'),
        ],
        source: LyricsSource(provider: 'test', synced: true),
      ),
    );

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: Text('Home')),
        ),
        GoRoute(
          path: '/lyrics',
          builder: (_, _) => const FullLyricsScreen(),
        ),
      ],
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: playback),
          ChangeNotifierProvider.value(value: lyrics),
          ChangeNotifierProvider.value(value: downloads),
        ],
        child: MaterialApp.router(
          scrollBehavior: const NoOverscrollScrollBehavior(),
          routerConfig: router,
        ),
      ),
    );

    router.push('/lyrics');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Title s1'), findsWidgets);
    expect(find.text('Hello world'), findsOneWidget);
    expect(find.byType(PlayerTransportControls), findsOneWidget);
    expect(find.byIcon(Icons.play_circle_filled), findsOneWidget);
    expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
    expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
    expect(playback.hasSession, isTrue);
    expect(playback.currentSong?.id, 's1');
  });

  testWidgets('full lyrics title updates when shared song changes',
      (tester) async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);
    final lyrics = LyricsProvider();
    final downloads = DownloadProvider();

    playback.debugSeedOfflineSession(
      OfflinePlayback(
        item: _item('a'),
        queueSongIds: const ['a', 'b'],
      ),
    );
    lyrics.debugSetReadyForTest(
      mediaId: 'a',
      document: const LyricsDocument(
        mediaId: 'a',
        title: 'Title a',
        artist: 'Artist a',
        plainText: 'Lyric A',
        syncedLines: [],
        source: LyricsSource(provider: 'test', synced: false),
      ),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: playback),
          ChangeNotifierProvider.value(value: lyrics),
          ChangeNotifierProvider.value(value: downloads),
        ],
        child: const MaterialApp(
          scrollBehavior: NoOverscrollScrollBehavior(),
          home: FullLyricsScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Title a'), findsWidgets);
    expect(find.byType(PlayerTransportControls), findsOneWidget);

    // Simulate Next completing without just_audio (seed next session).
    playback.debugSeedOfflineSession(
      OfflinePlayback(
        item: _item('b'),
        queueSongIds: const ['a', 'b'],
      ),
    );
    lyrics.debugSetReadyForTest(
      mediaId: 'b',
      document: const LyricsDocument(
        mediaId: 'b',
        title: 'Title b',
        artist: 'Artist b',
        plainText: 'Lyric B',
        syncedLines: [],
        source: LyricsSource(provider: 'test', synced: false),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('Title b'), findsWidgets);
    expect(playback.currentSong?.id, 'b');
    expect(find.byType(PlayerTransportControls), findsOneWidget);
  });
}
