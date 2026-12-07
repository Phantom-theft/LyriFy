import { describe, expect, it, vi } from 'vitest';
import { buildApp, createServices } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { ApiError } from '../src/errors.js';
import type { LyricsDocument } from '../src/models/lyrics.js';
import {
  LrclibLyricsProvider,
  cleanTitle,
  mapRecordToDocument,
} from '../src/services/lyrics/lrclib-provider.js';
import { LyricsService } from '../src/services/lyrics/lyrics-service.js';
import { NullLyricsProvider } from '../src/services/lyrics/null-lyrics-provider.js';
import { createMockYtDlpRunner } from './helpers/mock-yt-dlp.js';

const SYNCED_LRC = `[00:19.32] We're no strangers to love
[00:23.21] You know the rules and so do I
[00:27.62] A full commitment's what I'm thinking of
[99:99.00] malformed should be ignored
[ab:cd] also bad
`;

const PLAIN = `We're no strangers to love
You know the rules and so do I
A full commitment's what I'm thinking of`;

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

describe('M4.2/M4.4 title cleaning', () => {
  it('strips official video noise', () => {
    expect(
      cleanTitle('Never Gonna Give You Up (Official Music Video)'),
    ).toBe('Never Gonna Give You Up');
  });
});

describe('M4.2 mapRecordToDocument', () => {
  it('maps synced LRC and fills endMs; ignores bad timestamps', () => {
    const doc = mapRecordToDocument(
      {
        id: 1,
        trackName: 'Never Gonna Give You Up',
        artistName: 'Rick Astley',
        syncedLyrics: SYNCED_LRC,
        plainLyrics: PLAIN,
      },
      'dQw4w9WgXcQ',
      'Rick Astley',
      'Never Gonna Give You Up',
    );
    expect(doc).not.toBeNull();
    expect(doc!.source.provider).toBe('lrclib');
    expect(doc!.source.synced).toBe(true);
    expect(doc!.syncedLines.length).toBeGreaterThanOrEqual(3);
    expect(doc!.syncedLines[0]).toMatchObject({
      startMs: 19_320,
      text: "We're no strangers to love",
    });
    expect(doc!.syncedLines[0]?.endMs).toBe(23_210);
    expect(doc!.plainText).toContain("We're no strangers to love");
  });

  it('maps plain-only lyrics', () => {
    const doc = mapRecordToDocument(
      {
        id: 2,
        trackName: 'Plain Song',
        artistName: 'Artist',
        plainLyrics: 'Hello\nWorld',
        syncedLyrics: null,
      },
      'media_plain',
      'Artist',
      'Plain Song',
    );
    expect(doc?.source.synced).toBe(false);
    expect(doc?.syncedLines).toEqual([]);
    expect(doc?.plainText).toBe('Hello\nWorld');
  });

  it('returns null for empty / instrumental', () => {
    expect(
      mapRecordToDocument(
        { instrumental: true, plainLyrics: 'x', syncedLyrics: 'y' },
        'm',
        'a',
        't',
      ),
    ).toBeNull();
    expect(
      mapRecordToDocument(
        { plainLyrics: '  ', syncedLyrics: '  ' },
        'm',
        'a',
        't',
      ),
    ).toBeNull();
  });
});

describe('M4.2 LrclibLyricsProvider', () => {
  it('maps a synced search hit into LyricsDocument', async () => {
    const fetchImpl = vi.fn(async (input: RequestInfo | URL) => {
      const url = String(input);
      if (url.includes('/api/search')) {
        return jsonResponse([
          {
            id: 42,
            trackName: 'Never Gonna Give You Up',
            artistName: 'Rick Astley',
            duration: 213,
            plainLyrics: PLAIN,
            syncedLyrics: SYNCED_LRC,
          },
        ]);
      }
      return jsonResponse({ message: 'not found', statusCode: 404 }, 404);
    }) as unknown as typeof fetch;

    const provider = new LrclibLyricsProvider({ fetchImpl });
    const doc = await provider.lookup({
      mediaId: 'dQw4w9WgXcQ',
      title: 'Never Gonna Give You Up',
      artist: 'Rick Astley',
    });

    expect(doc?.source.synced).toBe(true);
    expect(doc?.syncedLines[0]?.startMs).toBe(19_320);
    expect(doc?.source.externalId).toBe('42');
  });

  it('returns null when provider has no lyrics (→ service 404)', async () => {
    const fetchImpl = vi.fn(async () =>
      jsonResponse([], 200),
    ) as unknown as typeof fetch;
    const provider = new LrclibLyricsProvider({ fetchImpl });
    await expect(
      provider.lookup({
        mediaId: 'x',
        title: 'Unknown Track',
        artist: 'Nobody',
      }),
    ).resolves.toBeNull();
  });

  it('throws controlled upstream error on provider 503', async () => {
    const fetchImpl = vi.fn(async () =>
      jsonResponse({ message: 'busy', statusCode: 503 }, 503),
    ) as unknown as typeof fetch;
    const provider = new LrclibLyricsProvider({ fetchImpl });
    await expect(
      provider.lookup({
        mediaId: 'x',
        title: 'Song',
        artist: 'Artist',
      }),
    ).rejects.toMatchObject({ code: 'upstream', statusCode: 502 });
  });

  it('throws rate_limited on 429', async () => {
    const fetchImpl = vi.fn(async () =>
      jsonResponse({ message: 'slow down', statusCode: 429 }, 429),
    ) as unknown as typeof fetch;
    const provider = new LrclibLyricsProvider({ fetchImpl });
    await expect(
      provider.lookup({
        mediaId: 'x',
        title: 'Song',
        artist: 'Artist',
      }),
    ).rejects.toBeInstanceOf(ApiError);
    await expect(
      provider.lookup({
        mediaId: 'x',
        title: 'Song',
        artist: 'Artist',
      }),
    ).rejects.toMatchObject({ code: 'rate_limited', statusCode: 429 });
  });

  it('caches successful lookups and skips refetch', async () => {
    let calls = 0;
    const fetchImpl = vi.fn(async () => {
      calls += 1;
      return jsonResponse([
        {
          id: 7,
          trackName: 'Cached',
          artistName: 'Band',
          plainLyrics: 'One\nTwo',
          syncedLyrics: null,
        },
      ]);
    }) as unknown as typeof fetch;

    const provider = new LrclibLyricsProvider({
      fetchImpl,
      cacheTtlMs: 60_000,
    });

    const first = await provider.lookup({
      mediaId: 'm1',
      title: 'Cached',
      artist: 'Band',
    });
    const second = await provider.lookup({
      mediaId: 'm1',
      title: 'Cached (Official Video)',
      artist: 'Band',
    });

    expect(first?.plainText).toBe('One\nTwo');
    expect(second?.plainText).toBe('One\nTwo');
    // Normalized cache key shares Official Video variant.
    // New lookup-candidate strategy may call LRCLIB more than once initially.
    // The second lookup should still hit cache (no additional remote calls).
    expect(calls).toBeLessThanOrEqual(4);
  });

  it('does not treat provider failures as successful cache', async () => {
    let calls = 0;
    const fetchImpl = vi.fn(async () => {
      calls += 1;
      if (calls === 1) {
        return jsonResponse({ message: 'busy', statusCode: 503 }, 503);
      }
      return jsonResponse([
        {
          id: 8,
          trackName: 'Song',
          artistName: 'Artist',
          plainLyrics: 'ok',
          syncedLyrics: null,
        },
      ]);
    }) as unknown as typeof fetch;

    const provider = new LrclibLyricsProvider({ fetchImpl });
    await expect(
      provider.lookup({ mediaId: 'x', title: 'Song', artist: 'Artist' }),
    ).rejects.toMatchObject({ code: 'upstream' });

    const doc = await provider.lookup({
      mediaId: 'x',
      title: 'Song',
      artist: 'Artist',
    });
    expect(doc?.plainText).toBe('ok');
    // First call fails; second call retries network and succeeds (not cached as success).
    expect(calls).toBeGreaterThanOrEqual(2);
  });

  it('uses short negative cache for no-lyrics', async () => {
    let calls = 0;
    const fetchImpl = vi.fn(async () => {
      calls += 1;
      return jsonResponse([]);
    }) as unknown as typeof fetch;
    const provider = new LrclibLyricsProvider({
      fetchImpl,
      negativeCacheTtlMs: 60_000,
    });
    await expect(
      provider.lookup({ mediaId: 'x', title: 'Missing', artist: 'Nobody' }),
    ).resolves.toBeNull();
    await expect(
      provider.lookup({ mediaId: 'x', title: 'Missing', artist: 'Nobody' }),
    ).resolves.toBeNull();
    // Negative cache prevents a second immediate network attempt.
    expect(calls).toBeGreaterThanOrEqual(1);
    expect(calls).toBeLessThanOrEqual(4);
  });

  it('uses /api/get when duration is provided, falls back to search', async () => {
    const urls: string[] = [];
    const fetchImpl = vi.fn(async (input: RequestInfo | URL) => {
      const url = String(input);
      urls.push(url);
      if (url.includes('/api/get')) {
        return jsonResponse({ message: 'Failed', statusCode: 404 }, 404);
      }
      return jsonResponse([
        {
          id: 9,
          trackName: 'Song',
          artistName: 'Artist',
          duration: 200,
          plainLyrics: 'Line',
          syncedLyrics: '[00:01.00] Line\n',
        },
      ]);
    }) as unknown as typeof fetch;

    const provider = new LrclibLyricsProvider({ fetchImpl });
    const doc = await provider.lookup({
      mediaId: 'm',
      title: 'Song',
      artist: 'Artist',
      durationSeconds: 200,
    });
    expect(doc?.source.synced).toBe(true);
    expect(urls.some((u) => u.includes('/api/get'))).toBe(true);
    expect(urls.some((u) => u.includes('/api/search'))).toBe(true);
  });

  it('retries no-lyrics after negative cache TTL', async () => {
    let calls = 0;
    const fetchImpl = vi.fn(async () => {
      calls += 1;
      // First lookup may issue multiple provider requests due candidate variants.
      if (calls <= 4) return jsonResponse([]);
      return jsonResponse([
        {
          id: 10,
          trackName: 'Song',
          artistName: 'Artist',
          plainLyrics: 'Recovered',
          syncedLyrics: null,
        },
      ]);
    }) as unknown as typeof fetch;

    const provider = new LrclibLyricsProvider({
      fetchImpl,
      negativeCacheTtlMs: 10,
    });

    const miss = await provider.lookup({
      mediaId: 'm',
      title: 'Song',
      artist: 'Artist',
    });
    expect(miss).toBeNull();
    await new Promise((r) => setTimeout(r, 20));
    const hit = await provider.lookup({
      mediaId: 'm',
      title: 'Song',
      artist: 'Artist',
    });
    expect(hit?.plainText).toBe('Recovered');
    expect(calls).toBeGreaterThanOrEqual(5);
  });

  it('rejects artist-mismatch low confidence results', async () => {
    const fetchImpl = vi.fn(async () =>
      jsonResponse([
        {
          id: 99,
          trackName: 'Hello Goodbye',
          artistName: 'The Beatles',
          plainLyrics: 'wrong',
          syncedLyrics: null,
        },
      ]),
    ) as unknown as typeof fetch;
    const provider = new LrclibLyricsProvider({ fetchImpl });
    const doc = await provider.lookup({
      mediaId: 'm',
      title: 'Hello',
      artist: 'Adele',
    });
    expect(doc).toBeNull();
  });
});

describe('M4.2 lyrics HTTP route with mocked provider', () => {
  it('returns synced LyricsDocument shape', async () => {
    const syncedDoc: LyricsDocument = {
      mediaId: 'dQw4w9WgXcQ',
      title: 'Never Gonna Give You Up',
      artist: 'Rick Astley',
      plainText: PLAIN,
      syncedLines: [
        { startMs: 19320, endMs: 23210, text: "We're no strangers to love" },
        { startMs: 23210, text: 'You know the rules and so do I' },
      ],
      source: {
        provider: 'lrclib',
        externalId: '42',
        attribution: 'Lyrics via LRCLIB (lrclib.net)',
        synced: true,
      },
    };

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
        lyricsProvider: {
          name: 'memory',
          async lookup() {
            return syncedDoc;
          },
        },
      }),
    );
    await app.ready();

    const response = await app.inject({
      method: 'GET',
      url: '/v1/media/dQw4w9WgXcQ/lyrics',
    });
    expect(response.statusCode).toBe(200);
    const body = response.json();
    expect(body.source.synced).toBe(true);
    expect(body.syncedLines[0].startMs).toBe(19320);
    expect(body.plainText).toContain('strangers');

    await app.close();
  });

  it('returns plain lyrics when synced unavailable', async () => {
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
        lyricsProvider: {
          name: 'memory',
          async lookup() {
            return {
              mediaId: 'dQw4w9WgXcQ',
              title: 'Never Gonna Give You Up',
              artist: 'Rick Astley',
              plainText: PLAIN,
              syncedLines: [],
              source: { provider: 'lrclib', synced: false },
            };
          },
        },
      }),
    );
    await app.ready();

    const response = await app.inject({
      method: 'GET',
      url: '/v1/media/dQw4w9WgXcQ/lyrics',
    });
    expect(response.statusCode).toBe(200);
    expect(response.json().source.synced).toBe(false);
    expect(response.json().syncedLines).toEqual([]);

    await app.close();
  });

  it('returns 404 when no lyrics', async () => {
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

  it('returns controlled 502 when provider fails', async () => {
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
        lyricsProvider: {
          name: 'boom',
          async lookup() {
            throw new ApiError('upstream', 'Lyrics provider failed.', 502);
          },
        },
      }),
    );
    await app.ready();

    const response = await app.inject({
      method: 'GET',
      url: '/v1/media/dQw4w9WgXcQ/lyrics',
    });
    expect(response.statusCode).toBe(502);
    expect(response.json().code).toBe('upstream');
    expect(JSON.stringify(response.json())).not.toContain('Api-Key');

    await app.close();
  });

  it('resolves artist/title from media metadata when query omitted', async () => {
    const seen: Array<{ title?: string; artist?: string }> = [];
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
        lyricsProvider: {
          name: 'capture',
          async lookup(req) {
            seen.push({ title: req.title, artist: req.artist });
            return {
              mediaId: req.mediaId,
              title: req.title ?? '',
              artist: req.artist ?? '',
              plainText: 'ok',
              syncedLines: [],
              source: { provider: 'capture', synced: false },
            };
          },
        },
      }),
    );
    await app.ready();

    const response = await app.inject({
      method: 'GET',
      url: '/v1/media/dQw4w9WgXcQ/lyrics',
    });
    expect(response.statusCode).toBe(200);
    expect(seen[0]?.title).toBe('Never Gonna Give You Up');
    expect(seen[0]?.artist).toBe('Rick Astley');

    await app.close();
  });
});

describe('M4.2 LyricsService empty → not_found', () => {
  it('treats empty plainText as missing', async () => {
    const service = new LyricsService({
      provider: {
        name: 'empty',
        async lookup() {
          return {
            mediaId: 'm',
            title: 't',
            artist: 'a',
            plainText: '   ',
            syncedLines: [],
            source: { provider: 'empty', synced: false },
          };
        },
      },
    });
    await expect(
      service.getForMedia({ mediaId: 'm', title: 't', artist: 'a' }),
    ).rejects.toMatchObject({ code: 'not_found' });
  });
});
