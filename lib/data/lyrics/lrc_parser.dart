import '../models/lyrics.dart';

/// LRC parser aligned with backend M4.4 semantics:
/// metadata tags, [offset:], duplicates, empty lines, chronological order.
class LrcParser {
  LrcParser._();

  static final RegExp _time = RegExp(
    r'^\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\](.*)$',
  );
  static final RegExp _meta = RegExp(
    r'^\[(ar|ti|al|by|offset|length|re|ve|tool):\s*(.*)\]$',
    caseSensitive: false,
  );

  static ({String plainText, List<SyncedLyricLine> syncedLines, int offsetMs})
      parse(String raw) {
    final timed = <({int startMs, String text})>[];
    final plain = <String>[];
    var offsetMs = 0;

    for (final original in raw.split(RegExp(r'\r?\n'))) {
      final trimmed = original.trimRight();
      if (trimmed.trim().isEmpty) continue;
      final line = trimmed.trim();

      final meta = _meta.firstMatch(line);
      if (meta != null) {
        final key = meta.group(1)!.toLowerCase();
        final value = (meta.group(2) ?? '').trim();
        if (key == 'offset') {
          final parsed = int.tryParse(value);
          if (parsed != null) offsetMs = parsed;
        }
        continue;
      }

      final stamps = <int>[];
      var rest = line;
      while (true) {
        final match = _time.firstMatch(rest);
        if (match == null) break;
        final ms = _parseTimestamp(
          match.group(1),
          match.group(2),
          match.group(3),
        );
        if (ms == null) {
          rest = (match.group(4) ?? '').trim();
          break;
        }
        stamps.add(ms);
        rest = (match.group(4) ?? '').trim();
        if (!rest.startsWith('[')) break;
      }

      if (stamps.isEmpty) {
        if (!(line.startsWith('[') && line.contains(']'))) {
          plain.add(line);
        }
        continue;
      }

      final text = rest.trim();
      for (final startMs in stamps) {
        timed.add((startMs: startMs, text: text));
      }
    }

    final adjusted = timed
        .map((e) => (startMs: e.startMs + offsetMs, text: e.text))
        .where((e) => e.startMs >= 0)
        .toList()
      ..sort((a, b) => a.startMs.compareTo(b.startMs));

    final merged = <({int startMs, String text})>[];
    for (final entry in adjusted) {
      if (merged.isNotEmpty && merged.last.startMs == entry.startMs) {
        final prev = merged.removeLast();
        if (prev.text.isEmpty && entry.text.isNotEmpty) {
          merged.add((startMs: prev.startMs, text: entry.text));
        } else if (prev.text.isNotEmpty &&
            entry.text.isNotEmpty &&
            prev.text != entry.text) {
          merged.add((
            startMs: prev.startMs,
            text: '${prev.text} / ${entry.text}',
          ));
        } else {
          merged.add(prev);
        }
        continue;
      }
      merged.add(entry);
    }

    final withEnds = <SyncedLyricLine>[];
    for (var i = 0; i < merged.length; i++) {
      final next = i + 1 < merged.length ? merged[i + 1] : null;
      withEnds.add(
        SyncedLyricLine(
          startMs: merged[i].startMs,
          text: merged[i].text,
          endMs: next?.startMs,
        ),
      );
    }

    final syncedLines =
        withEnds.where((l) => l.text.isNotEmpty).toList(growable: true);
    for (var i = 0; i < syncedLines.length; i++) {
      final next = i + 1 < syncedLines.length ? syncedLines[i + 1] : null;
      syncedLines[i] = SyncedLyricLine(
        startMs: syncedLines[i].startMs,
        text: syncedLines[i].text,
        endMs: next?.startMs ?? syncedLines[i].endMs,
      );
    }

    final plainFromSynced =
        syncedLines.map((l) => l.text).where((t) => t.isNotEmpty).toList();
    final plainText =
        plainFromSynced.isNotEmpty ? plainFromSynced.join('\n') : plain.join('\n');

    return (
      plainText: plainText,
      syncedLines: syncedLines,
      offsetMs: offsetMs,
    );
  }

  static int? _parseTimestamp(
    String? minutesRaw,
    String? secondsRaw,
    String? fractionRaw,
  ) {
    final minutes = int.tryParse(minutesRaw ?? '');
    final seconds = int.tryParse(secondsRaw ?? '');
    if (minutes == null || seconds == null || seconds >= 60) return null;

    var startMs = minutes * 60000 + seconds * 1000;
    if (fractionRaw != null && fractionRaw.isNotEmpty) {
      final padded = fractionRaw.length == 1
          ? '${fractionRaw}00'
          : fractionRaw.length == 2
              ? '${fractionRaw}0'
              : fractionRaw.substring(0, 3);
      final frac = int.tryParse(padded);
      if (frac == null) return null;
      startMs += frac;
    }
    return startMs;
  }
}
