import type { SyncedLyricLine } from '../../models/lyrics.js';

/**
 * LRC parser (M4.4): metadata tags, [offset:], duplicates, empty lines,
 * out-of-order timestamps. Offset is applied once.
 */
const LRC_TIME = /^\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\](.*)$/;
const LRC_META = /^\[(ar|ti|al|by|offset|length|re|ve|tool):\s*(.*)\]$/i;

export type ParseLrcResult = {
  plainText: string;
  syncedLines: SyncedLyricLine[];
  /** Milliseconds from [offset:] (applied to line times; not double-applied). */
  offsetMs: number;
};

export function parseLrc(raw: string): ParseLrcResult {
  const timed: { startMs: number; text: string }[] = [];
  const plainParts: string[] = [];
  let offsetMs = 0;

  for (const original of raw.split(/\r?\n/)) {
    const line = original.trimEnd();
    if (!line.trim()) continue;

    const trimmed = line.trim();

    const meta = LRC_META.exec(trimmed);
    if (meta) {
      const key = (meta[1] ?? '').toLowerCase();
      const value = (meta[2] ?? '').trim();
      if (key === 'offset') {
        const parsed = Number(value);
        if (Number.isFinite(parsed)) {
          offsetMs = Math.trunc(parsed);
        }
      }
      continue;
    }

    // Multi-timestamp lines: [00:01.00][00:05.00]text
    const stamps: number[] = [];
    let rest = trimmed;
    while (true) {
      const match = LRC_TIME.exec(rest);
      if (!match) break;
      const ms = parseTimestamp(match[1], match[2], match[3]);
      if (ms == null) {
        rest = (match[4] ?? '').trim();
        break;
      }
      stamps.push(ms);
      rest = (match[4] ?? '').trim();
      // Continue only if another timestamp immediately follows.
      if (!rest.startsWith('[')) break;
    }

    if (stamps.length === 0) {
      if (!trimmed.startsWith('[') || !trimmed.includes(']')) {
        plainParts.push(trimmed);
      }
      continue;
    }

    const text = rest.trim();
    for (const startMs of stamps) {
      timed.push({ startMs, text });
    }
  }

  // Apply offset once, then sort chronologically.
  const adjusted = timed
    .map((entry) => ({
      startMs: entry.startMs + offsetMs,
      text: entry.text,
    }))
    .filter((entry) => entry.startMs >= 0)
    .sort((a, b) => a.startMs - b.startMs);

  // Merge duplicate timestamps (same startMs): keep non-empty text.
  const merged: { startMs: number; text: string }[] = [];
  for (const entry of adjusted) {
    const prev = merged[merged.length - 1];
    if (prev && prev.startMs === entry.startMs) {
      if (!prev.text && entry.text) {
        prev.text = entry.text;
      } else if (prev.text && entry.text && prev.text !== entry.text) {
        prev.text = `${prev.text} / ${entry.text}`;
      }
      continue;
    }
    merged.push({ ...entry });
  }

  // Build synced lines with endMs; drop empty-text lines from output
  // after using them as timing anchors for neighbors.
  const withEnds: SyncedLyricLine[] = [];
  for (let i = 0; i < merged.length; i += 1) {
    const cur = merged[i]!;
    const next = merged[i + 1];
    withEnds.push({
      startMs: cur.startMs,
      text: cur.text,
      endMs: next ? next.startMs : null,
    });
  }

  const syncedLines = withEnds.filter((line) => line.text.length > 0);

  // Re-fill endMs after filtering empty anchors.
  for (let i = 0; i < syncedLines.length; i += 1) {
    const next = syncedLines[i + 1];
    syncedLines[i] = {
      ...syncedLines[i]!,
      endMs: next ? next.startMs : syncedLines[i]!.endMs,
    };
  }

  const plainFromSynced = syncedLines.map((l) => l.text).filter(Boolean);
  const plainText =
    plainFromSynced.length > 0
      ? plainFromSynced.join('\n')
      : plainParts.join('\n');

  return {
    plainText,
    syncedLines,
    offsetMs,
  };
}

function parseTimestamp(
  minutesRaw: string | undefined,
  secondsRaw: string | undefined,
  fractionRaw: string | undefined,
): number | null {
  const minutes = Number(minutesRaw);
  const seconds = Number(secondsRaw);
  if (!Number.isFinite(minutes) || !Number.isFinite(seconds)) return null;
  if (seconds >= 60 || minutes < 0) return null;

  let startMs = minutes * 60_000 + seconds * 1_000;
  if (fractionRaw != null && fractionRaw.length > 0) {
    const padded =
      fractionRaw.length === 1
        ? `${fractionRaw}00`
        : fractionRaw.length === 2
          ? `${fractionRaw}0`
          : fractionRaw.slice(0, 3);
    const frac = Number(padded);
    if (!Number.isFinite(frac)) return null;
    startMs += frac;
  }
  return startMs;
}
