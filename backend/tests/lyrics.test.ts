import { describe, expect, it } from 'vitest';
import { buildApp, createServices } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import type { LyricsDocument } from '../src/models/lyrics.js';
import { parseLrc } from '../src/services/lyrics/lrc-parser.js';
import type { LyricsProvider } from '../src/services/lyrics/lyrics-provider.js';
import { LyricsService } from '../src/services/lyrics/lyrics-service.js';
import { NullLyricsProvider } from '../src/services/lyrics/null-lyrics-provider.js';
import { createMockYtDlpRunner } from './helpers/mock-yt-dlp.js';

class MemoryLyricsProvider implements LyricsProvider {
  readonly name = 'memory';
  constructor(private readonly docs: Map<string, LyricsDocument>) {}

  async lookup(request: { mediaId: string }) {
    return this.docs.get(request.mediaId) ?? null;
  }
}

describe('M4.1 LRC parser', () => {
  it('parses plain (non-timed) lines', () => {
    const result = parseLrc('Line one\nLine two\n');
    expect(result.plainText).toBe('Line one\nLine two');
    expect(result.syncedLines).toEqual([]);
  });

  it('parses synced lines and fills endMs', () => {
    const result = parseLrc(
      '[00:12.00]First line\n[00:15.50]Second line\n[01:00.000]Third\n',
    );
    expect(result.syncedLines).toHaveLength(3);
    expect(result.syncedLines[0]).toMatchObject({
      startMs: 12_000,
      endMs: 15_500,
      text: 'First line',
    });
    expect(result.syncedLines[1]).toMatchObject({
      startMs: 15_500,
      text: 'Second line',
    });
    expect(result.syncedLines[2]?.startMs).toBe(60_000);
    expect(result.plainText).toContain('First line');
    expect(result.offsetMs).toBe(0);
  });

  it('ignores malformed timestamps', () => {
    const result = parseLrc(
      '[99:99.00]bad\n[00:05.00]ok\n[ab:cd]nope\n[]empty\n',
    );
    expect(result.syncedLines).toHaveLength(1);
    expect(result.syncedLines[0]?.text).toBe('ok');
    expect(result.syncedLines[0]?.startMs).toBe(5_000);
  });

  it('handles empty lyrics', () => {
    const result = parseLrc('   \n\n');
    expect(result.plainText).toBe('');
    expect(result.syncedLines).toEqual([]);
  });
});

describe('M4.1 LyricsService', () => {
  it('returns not found for missing lyrics', async () => {
    const service = new LyricsService({ provider: new NullLyricsProvider() });
    await expect(
      service.getForMedia({ mediaId: 'dQw4w9WgXcQ' }),
    ).rejects.toMatchObject({ code: 'not_found' });
  });

  it('returns plain and synced documents from a provider', async () => {
    const plain: LyricsDocument = {
      mediaId: 'media_plain',
      title: 'Plain',
      artist: 'Artist',
      plainText: 'Hello\nWorld',
      syncedLines: [],
      source: { provider: 'memory', synced: false },
    };
    const synced: LyricsDocument = {
      mediaId: 'media_sync',
      title: 'Sync',
      artist: 'Artist',
      plainText: 'A\nB',
      syncedLines: [
        { startMs: 0, endMs: 1000, text: 'A' },
        { startMs: 1000, text: 'B' },
      ],
      source: { provider: 'memory', synced: true },
    };
    const service = new LyricsService({
      provider: new MemoryLyricsProvider(
        new Map([
          ['media_plain', plain],
          ['media_sync', synced],
        ]),
      ),
    });

    const plainDoc = await service.getForMedia({ mediaId: 'media_plain' });
    expect(plainDoc.plainText).toBe('Hello\nWorld');
    expect(plainDoc.syncedLines).toEqual([]);

    const syncDoc = await service.getForMedia({ mediaId: 'media_sync' });
    expect(syncDoc.source.synced).toBe(true);
    expect(syncDoc.syncedLines).toHaveLength(2);
  });
});

describe('M4.1 lyrics route', () => {
  it('GET /v1/media/:id/lyrics returns 404 with null provider', async () => {
    const app = await buildApp(
      createServices({
        config: loadConfig({
          ...process.env,
          NODE_ENV: 'test',
          DOWNLOAD_POLICY: 'authenticated',
          AUDIO_URL_SIGNING_SECRET: 'test-secret-value',
          LYRICS_PROVIDER: 'null',
        }),
        ytDlpRunner: createMockYtDlpRunner(),
        autoStartWorker: false,
        enableConversion: false,
        lyricsProvider: new NullLyricsProvider(),
      }),
    );
    await app.ready();

    const response = await app.inject({
      method: 'GET',
      url: '/v1/media/dQw4w9WgXcQ/lyrics',
    });
    expect(response.statusCode).toBe(404);
    expect(response.json().code).toBe('not_found');

    await app.close();
  });
});
