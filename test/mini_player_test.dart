import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'package:lyrify_app/data/models/download_item.dart';
import 'package:lyrify_app/data/models/media_type.dart';
import 'package:lyrify_app/providers/playback_controller.dart';
import 'package:lyrify_app/ui/player/mini_player.dart';
import 'package:lyrify_app/ui/player/offline_playback.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('MiniPlayer hides when there is no current song', (tester) async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: playback,
        child: const MaterialApp(home: Scaffold(body: MiniPlayer())),
      ),
    );
    await tester.pump();

    expect(find.text('Mini Title'), findsNothing);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
  });

  testWidgets('MiniPlayer shows title artist and opens player route',
      (tester) async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    playback.debugSeedOfflineSession(
      OfflinePlayback(
        item: DownloadItem(
          songId: 's1',
          localPath: '/tmp/lyrify_mini_missing.mp3',
          fileSize: 1,
          downloadedAt: DateTime(2026, 1, 1),
          title: 'Mini Title',
          artist: 'Mini Artist',
          durationSeconds: 90,
          thumbnailUrl: '',
          mediaType: MediaType.audio,
          fileExtension: 'mp3',
        ),
      ),
    );

    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(
            body: MiniPlayer(),
            bottomNavigationBar: SizedBox(height: 56),
          ),
        ),
        GoRoute(
          path: '/player/:songId',
          builder: (_, state) =>
              Scaffold(body: Text('Player ${state.pathParameters['songId']}')),
        ),
      ],
    );

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: playback,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();

    expect(find.text('Mini Title'), findsOneWidget);
    expect(find.text('Mini Artist'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);

    await tester.tap(find.text('Mini Title'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Player s1'), findsOneWidget);
  });
}
