import { describe, expect, it } from 'vitest';
import { LrclibLyricsProvider } from '../src/services/lyrics/lrclib-provider.js';

/**
 * Optional live LRCLIB probe. Skipped unless LYRICS_LIVE=1.
 * Does not hardcode lyrics into app logic — only verifies the public API.
 */
describe('M4.2 live LRCLIB (optional)', () => {
  const enabled = process.env.LYRICS_LIVE === '1';

  it.skipIf(!enabled)(
    'fetches real synced lyrics for a well-known public track',
    async () => {
      const provider = new LrclibLyricsProvider({
        userAgent:
          'LyrifyMediaApi/0.10.0-live-test (https://github.com/lyrify-app/lyrify)',
        cacheTtlMs: 60_000,
      });

      const doc = await provider.lookup({
        mediaId: 'live-probe',
        title: 'Never Gonna Give You Up',
        artist: 'Rick Astley',
        durationSeconds: 213,
      });

      expect(doc).not.toBeNull();
      expect(doc!.plainText.length).toBeGreaterThan(20);
      expect(doc!.source.provider).toBe('lrclib');
      // Prefer synced when LRCLIB has LRC for this track.
      if (doc!.syncedLines.length > 0) {
        expect(doc!.syncedLines[0]!.startMs).toBeGreaterThanOrEqual(0);
        expect(doc!.syncedLines[0]!.text.length).toBeGreaterThan(0);
      }
    },
    20_000,
  );
});
