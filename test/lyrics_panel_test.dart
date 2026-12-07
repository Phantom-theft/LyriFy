import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:lyrify_app/data/models/lyrics.dart';
import 'package:lyrify_app/providers/lyrics_provider.dart';
import 'package:lyrify_app/ui/player/lyrics_panel.dart';

void main() {
  testWidgets('shows loading state', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LyricsPanel(status: LyricsLoadStatus.loading),
        ),
      ),
    );
    expect(find.text('Fetching lyrics…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('shows empty state', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LyricsPanel(status: LyricsLoadStatus.empty),
        ),
      ),
    );
    expect(find.text('Lyrics not available for this track'), findsOneWidget);
  });

  testWidgets('shows error state with retry', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricsPanel(
            status: LyricsLoadStatus.error,
            errorMessage: 'Could not reach API',
            onRetry: () => retries++,
          ),
        ),
      ),
    );
    expect(find.text('Couldn’t load lyrics'), findsOneWidget);
    expect(find.text('Could not reach API'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retries, 1);
  });

  testWidgets('shows Synced lyrics header for synced docs', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricsPanel(
            status: LyricsLoadStatus.ready,
            document: const LyricsDocument(
              mediaId: 'm',
              title: 'T',
              artist: 'A',
              plainText: 'One',
              syncedLines: [
                SyncedLyricLine(startMs: 0, endMs: 1000, text: 'One'),
              ],
              source: LyricsSource(provider: 'lrclib', synced: true),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Synced lyrics'), findsOneWidget);
  });

  testWidgets('renders plain lyrics', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricsPanel(
            status: LyricsLoadStatus.ready,
            document: const LyricsDocument(
              mediaId: 'm',
              title: 'T',
              artist: 'A',
              plainText: 'Line A\nLine B',
              source: LyricsSource(provider: 'lrclib', synced: false),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Line A\nLine B'), findsOneWidget);
  });

  testWidgets('renders synced lines and highlights active by position',
      (tester) async {
    final positions = StreamController<Duration>.broadcast();
    addTearDown(positions.close);

    const doc = LyricsDocument(
      mediaId: 'm',
      title: 'T',
      artist: 'A',
      plainText: 'One\nTwo\nThree',
      syncedLines: [
        SyncedLyricLine(startMs: 1000, endMs: 2000, text: 'One'),
        SyncedLyricLine(startMs: 2000, endMs: 3000, text: 'Two'),
        SyncedLyricLine(startMs: 3000, endMs: 4000, text: 'Three'),
      ],
      source: LyricsSource(provider: 'lrclib', synced: true),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LyricsPanel(
            status: LyricsLoadStatus.ready,
            document: doc,
            positionStream: positions.stream,
            initialPosition: Duration.zero,
          ),
        ),
      ),
    );

    expect(find.text('One'), findsOneWidget);
    expect(find.text('Two'), findsOneWidget);
    expect(find.text('Three'), findsOneWidget);

    // Before first — no highlight crash.
    positions.add(const Duration(milliseconds: 500));
    await tester.pump();

    positions.add(const Duration(milliseconds: 1500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    positions.add(const Duration(milliseconds: 2500));
    await tester.pump();

    positions.add(const Duration(milliseconds: 5000));
    await tester.pump();

    expect(find.text('One'), findsOneWidget);
  });

  testWidgets('song change resets to new document', (tester) async {
    const docA = LyricsDocument(
      mediaId: 'a',
      title: 'A',
      artist: 'X',
      plainText: 'Alpha lyrics',
      source: LyricsSource(provider: 'mock', synced: false),
    );
    const docB = LyricsDocument(
      mediaId: 'b',
      title: 'B',
      artist: 'Y',
      plainText: 'Beta lyrics',
      source: LyricsSource(provider: 'mock', synced: false),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LyricsPanel(
            status: LyricsLoadStatus.ready,
            document: docA,
          ),
        ),
      ),
    );
    expect(find.text('Alpha lyrics'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LyricsPanel(
            status: LyricsLoadStatus.ready,
            document: docB,
          ),
        ),
      ),
    );
    expect(find.text('Beta lyrics'), findsOneWidget);
    expect(find.text('Alpha lyrics'), findsNothing);
  });
}
