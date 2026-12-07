import '../data/models/lyrics.dart';

/// Default timing offset (ms). Kept at 0 — provider timestamps are authoritative.
/// Small audio/LRC drift is expected; do not invent permanent timestamp rewrites.
const int kDefaultLyricsTimingOffsetMs = 0;

/// Effective end time for [index]: prefer valid [SyncedLyricLine.endMs],
/// else next line's [SyncedLyricLine.startMs], else `null` (open-ended last line).
int? effectiveLyricEndMs(List<SyncedLyricLine> lines, int index) {
  if (index < 0 || index >= lines.length) return null;
  final line = lines[index];
  final end = line.endMs;
  if (end != null && end > line.startMs) {
    return end;
  }
  if (index + 1 < lines.length) {
    return lines[index + 1].startMs;
  }
  return null;
}

/// Returns the active synced lyric index for [positionMs], or `null` when
/// before the first line, after the last line's window, or when empty.
///
/// [offsetMs] shifts comparison only (default 0). Positive offset treats
/// lyrics as starting later relative to audio position.
int? activeLyricIndex(
  List<SyncedLyricLine> lines,
  int positionMs, {
  int offsetMs = kDefaultLyricsTimingOffsetMs,
}) {
  if (lines.isEmpty) return null;

  final adjusted = positionMs - offsetMs;
  if (adjusted < lines.first.startMs) return null;

  for (var i = 0; i < lines.length; i++) {
    final start = lines[i].startMs;
    final end = effectiveLyricEndMs(lines, i);

    if (adjusted < start) {
      return null;
    }

    if (end == null) {
      if (i == lines.length - 1) {
        return i;
      }
      continue;
    }

    if (adjusted >= start && adjusted < end) {
      return i;
    }
  }

  return null;
}
