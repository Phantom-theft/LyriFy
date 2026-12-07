import 'package:flutter_test/flutter_test.dart';

import 'package:lyrify_app/data/models/lyrics.dart';
import 'package:lyrify_app/lyrics/active_lyric_index.dart';

void main() {
  const lines = [
    SyncedLyricLine(startMs: 1000, endMs: 2000, text: 'One'),
    SyncedLyricLine(startMs: 2000, endMs: 3000, text: 'Two'),
    SyncedLyricLine(startMs: 3000, endMs: 4000, text: 'Three'),
  ];

  group('activeLyricIndex', () {
    test('before first lyric → null', () {
      expect(activeLyricIndex(lines, 0), isNull);
      expect(activeLyricIndex(lines, 999), isNull);
    });

    test('middle lyric', () {
      expect(activeLyricIndex(lines, 1000), 0);
      expect(activeLyricIndex(lines, 1500), 0);
      expect(activeLyricIndex(lines, 2000), 1);
      expect(activeLyricIndex(lines, 2500), 1);
      expect(activeLyricIndex(lines, 3000), 2);
    });

    test('after last lyric → null', () {
      expect(activeLyricIndex(lines, 4000), isNull);
      expect(activeLyricIndex(lines, 99999), isNull);
    });

    test('empty lines → null', () {
      expect(activeLyricIndex(const [], 1000), isNull);
    });

    test('missing endMs uses next startMs', () {
      const open = [
        SyncedLyricLine(startMs: 0, text: 'A'),
        SyncedLyricLine(startMs: 1000, text: 'B'),
        SyncedLyricLine(startMs: 2000, endMs: 3000, text: 'C'),
      ];
      expect(activeLyricIndex(open, 500), 0);
      expect(activeLyricIndex(open, 1000), 1);
      expect(activeLyricIndex(open, 1999), 1);
      expect(activeLyricIndex(open, 2000), 2);
      expect(activeLyricIndex(open, 3000), isNull);
    });

    test('seek backward/forward', () {
      expect(activeLyricIndex(lines, 3500), 2);
      expect(activeLyricIndex(lines, 1200), 0);
      expect(activeLyricIndex(lines, 2200), 1);
      expect(activeLyricIndex(lines, 500), isNull);
    });

    test('timing offset shifts active window (default 0)', () {
      expect(activeLyricIndex(lines, 1000, offsetMs: 0), 0);
      // Positive offset → lyrics appear later relative to audio.
      expect(activeLyricIndex(lines, 1000, offsetMs: 500), isNull);
      expect(activeLyricIndex(lines, 1500, offsetMs: 500), 0);
    });
  });

  group('effectiveLyricEndMs', () {
    test('prefers endMs then next start', () {
      expect(effectiveLyricEndMs(lines, 0), 2000);
      const noEnd = [
        SyncedLyricLine(startMs: 0, text: 'A'),
        SyncedLyricLine(startMs: 500, text: 'B'),
      ];
      expect(effectiveLyricEndMs(noEnd, 0), 500);
      expect(effectiveLyricEndMs(noEnd, 1), isNull);
    });
  });
}
