import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lyrify_app/data/models/lyrics.dart';
import 'package:lyrify_app/providers/lyrics_provider.dart';
import 'package:lyrify_app/ui/player/lyrics_preview.dart';

void main() {
  testWidgets('lyrics preview shows unavailable empty state', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LyricsPreview(status: LyricsLoadStatus.empty),
        ),
      ),
    );
    expect(find.text('Lyrics unavailable'), findsOneWidget);
    expect(find.text('Show Lyrics'), findsNothing);
  });

  testWidgets('lyrics preview shows Show Lyrics for ready synced',
      (tester) async {
    var opened = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricsPreview(
            status: LyricsLoadStatus.ready,
            document: const LyricsDocument(
              mediaId: 'm1',
              title: 'T',
              artist: 'A',
              plainText: 'One\nTwo',
              syncedLines: [
                SyncedLyricLine(startMs: 0, endMs: 1000, text: 'One'),
                SyncedLyricLine(startMs: 1000, endMs: 2000, text: 'Two'),
              ],
              source: LyricsSource(provider: 'lrclib', synced: true),
            ),
            initialPosition: const Duration(milliseconds: 100),
            onShowLyrics: () => opened = true,
          ),
        ),
      ),
    );

    expect(find.text('One'), findsOneWidget);
    expect(find.text('Show Lyrics'), findsOneWidget);
    await tester.tap(find.text('Show Lyrics'));
    expect(opened, isTrue);
  });

  testWidgets('lyrics preview shows plain text snippet', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricsPreview(
            status: LyricsLoadStatus.ready,
            document: const LyricsDocument(
              mediaId: 'm2',
              title: 'T',
              artist: 'A',
              plainText: 'Line A\nLine B\nLine C',
              syncedLines: [],
              source: LyricsSource(provider: 'lrclib', synced: false),
            ),
            onShowLyrics: () {},
          ),
        ),
      ),
    );
    expect(find.textContaining('Line A'), findsOneWidget);
    expect(find.text('Show Lyrics'), findsOneWidget);
  });
}
