import 'package:flutter_test/flutter_test.dart';

import 'package:lyrify_app/data/lyrics/lrc_parser.dart';
import 'package:lyrify_app/data/models/lyrics.dart';
import 'package:lyrify_app/data/remote/mock_lyrics_repository.dart';

void main() {
  group('LyricsDocument', () {
    test('parses plain lyrics json', () {
      final doc = LyricsDocument.fromJson({
        'mediaId': 'm1',
        'title': 'Song',
        'artist': 'Artist',
        'plainText': 'Hello\nWorld',
        'syncedLines': [],
        'source': {'provider': 'test', 'synced': false},
      });
      expect(doc.plainText, 'Hello\nWorld');
      expect(doc.hasSyncedLines, isFalse);
      expect(doc.isEmpty, isFalse);
    });

    test('parses synced lyrics json', () {
      final doc = LyricsDocument.fromJson({
        'mediaId': 'm2',
        'title': 'Song',
        'artist': 'Artist',
        'plainText': 'A\nB',
        'syncedLines': [
          {'startMs': 0, 'endMs': 1000, 'text': 'A'},
          {'startMs': 1000, 'text': 'B'},
        ],
        'source': {'provider': 'test', 'synced': true},
      });
      expect(doc.hasSyncedLines, isTrue);
      expect(doc.syncedLines.first.startMs, 0);
      expect(doc.syncedLines.first.endMs, 1000);
      expect(doc.source.synced, isTrue);
    });

    test('empty lyrics detected', () {
      const doc = LyricsDocument(
        mediaId: 'm3',
        title: '',
        artist: '',
        plainText: '  ',
        source: LyricsSource(provider: 'test', synced: false),
      );
      expect(doc.isEmpty, isTrue);
    });
  });

  group('LrcParser', () {
    test('parses synced LRC', () {
      final result = LrcParser.parse(
        '[00:12.00]First\n[00:15.50]Second\n',
      );
      expect(result.syncedLines, hasLength(2));
      expect(result.syncedLines[0].startMs, 12000);
      expect(result.syncedLines[0].endMs, 15500);
      expect(result.plainText, contains('First'));
      expect(result.offsetMs, 0);
    });

    test('applies offset and skips metadata', () {
      final result = LrcParser.parse(
        '[ar:A]\n[offset:500]\n[00:01.00]Hi\n',
      );
      expect(result.offsetMs, 500);
      expect(result.syncedLines.single.startMs, 1500);
    });

    test('ignores malformed timestamps', () {
      final result = LrcParser.parse(
        '[99:99]bad\n[00:01.00]ok\n[xx:yy]no\n',
      );
      expect(result.syncedLines, hasLength(1));
      expect(result.syncedLines.single.text, 'ok');
    });

    test('empty input yields empty lyrics', () {
      final result = LrcParser.parse('\n  \n');
      expect(result.plainText, isEmpty);
      expect(result.syncedLines, isEmpty);
    });
  });

  group('MockLyricsRepository', () {
    test('returns null for missing lyrics', () async {
      final repo = MockLyricsRepository();
      expect(await repo.getLyrics('missing'), isNull);
    });

    test('returns stored document', () async {
      final repo = MockLyricsRepository(documents: {
        'm1': const LyricsDocument(
          mediaId: 'm1',
          title: 'T',
          artist: 'A',
          plainText: 'Hi',
          source: LyricsSource(provider: 'mock', synced: false),
        ),
      });
      final doc = await repo.getLyrics('m1');
      expect(doc?.plainText, 'Hi');
    });
  });
}
