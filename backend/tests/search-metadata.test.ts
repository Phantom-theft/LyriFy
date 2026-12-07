import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import { buildApp, createServices } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { upstream } from '../src/errors.js';
import { parseNdjson } from '../src/services/yt-dlp-client.js';
import { normalizeMediaItem } from '../src/services/media-normalize.js';
import { DownloadAllowlist } from '../src/services/allowlist.js';
import { DownloadPolicy } from '../src/services/download-policy.js';
import {
  SAMPLE_META_ENTRY,
  SAMPLE_SEARCH_ENTRY,
  createMockYtDlpRunner,
} from './helpers/mock-yt-dlp.js';

describe('M3.2 search / metadata', () => {
  let app: FastifyInstance;

  beforeAll(async () => {
    const config = loadConfig({
      ...process.env,
      NODE_ENV: 'test',
      DOWNLOAD_POLICY: 'allowlist',
      DOWNLOAD_ALLOWLIST: 'dQw4w9WgXcQ',
      AUDIO_URL_SIGNING_SECRET: 'test-secret-value',
      PUBLIC_BASE_URL: 'http://127.0.0.1:8787',
      YTDLP_PATH: 'yt-dlp',
    });
    app = await buildApp(
      createServices({
        config,
        ytDlpRunner: createMockYtDlpRunner({
          searchStdout: `${JSON.stringify(SAMPLE_SEARCH_ENTRY)}\n`,
          infoStdout: `${JSON.stringify(SAMPLE_META_ENTRY)}\n`,
        }),
      }),
    );
    await app.ready();
  });

  afterAll(async () => {
    await app.close();
  });

  it('rejects missing search query', async () => {
    const response = await app.inject({ method: 'GET', url: '/v1/search' });
    expect(response.statusCode).toBe(400);
    expect(response.json().code).toBe('validation');
  });

  it('rejects too-short search query', async () => {
    const response = await app.inject({
      method: 'GET',
      url: '/v1/search?q=a',
    });
    expect(response.statusCode).toBe(400);
    expect(response.json().code).toBe('validation');
  });

  it('returns normalized search results from yt-dlp', async () => {
    const response = await app.inject({
      method: 'GET',
      url: '/v1/search?q=never&limit=5',
    });
    expect(response.statusCode).toBe(200);
    const body = response.json();
    expect(body.items).toHaveLength(1);
    expect(body.items[0]).toMatchObject({
      id: 'dQw4w9WgXcQ',
      title: 'Never Gonna Give You Up',
      artist: 'Rick Astley',
      sourceType: 'youtube',
      playback: {
        mode: 'youtube_iframe',
        youtubeVideoId: 'dQw4w9WgXcQ',
      },
      download: {
        allowed: true,
      },
      durationSeconds: 213,
    });
    expect(body.items[0].thumbnailUrl).toContain('dQw4w9WgXcQ');
  });

  it('keeps non-allowlisted search results not downloadable', async () => {
    const config = loadConfig({
      ...process.env,
      NODE_ENV: 'test',
      DOWNLOAD_POLICY: 'allowlist',
      DOWNLOAD_ALLOWLIST: '',
      AUDIO_URL_SIGNING_SECRET: 'test-secret-value',
      PUBLIC_BASE_URL: 'http://127.0.0.1:8787',
    });
    const deniedApp = await buildApp(
      createServices({
        config,
        ytDlpRunner: createMockYtDlpRunner(),
      }),
    );
    await deniedApp.ready();

    const response = await deniedApp.inject({
      method: 'GET',
      url: '/v1/search?q=never',
    });
    expect(response.statusCode).toBe(200);
    expect(response.json().items[0].download.allowed).toBe(false);

    await deniedApp.close();
  });

  it('returns media metadata by id', async () => {
    const response = await app.inject({
      method: 'GET',
      url: '/v1/media/dQw4w9WgXcQ',
    });
    expect(response.statusCode).toBe(200);
    expect(response.json()).toMatchObject({
      id: 'dQw4w9WgXcQ',
      title: 'Never Gonna Give You Up',
      artist: 'Rick Astley',
      sourceType: 'youtube',
      download: { allowed: true },
    });
  });

  it('returns playback info for youtube_player', async () => {
    const response = await app.inject({
      method: 'GET',
      url: '/v1/media/dQw4w9WgXcQ/playback',
    });
    expect(response.statusCode).toBe(200);
    expect(response.json()).toEqual({
      mode: 'youtube_iframe',
      youtubeVideoId: 'dQw4w9WgXcQ',
      streamUrl: null,
    });
  });

  it('maps yt-dlp failure to upstream without leaking internals', async () => {
    const config = loadConfig({
      ...process.env,
      NODE_ENV: 'test',
      DOWNLOAD_ALLOWLIST: '',
      AUDIO_URL_SIGNING_SECRET: 'test-secret-value',
      PUBLIC_BASE_URL: 'http://127.0.0.1:8787',
    });
    const failingApp = await buildApp(
      createServices({
        config,
        ytDlpRunner: createMockYtDlpRunner({
          exitCode: 1,
          stderr: 'ERROR: [youtube] C:\\secret\\path failed',
        }),
      }),
    );
    await failingApp.ready();

    const response = await failingApp.inject({
      method: 'GET',
      url: '/v1/search?q=fail',
    });
    expect(response.statusCode).toBe(502);
    expect(response.json().code).toBe('upstream');
    expect(response.body).not.toMatch(/C:\\secret/);
    expect(response.body).not.toMatch(/yt-dlp/i);

    await failingApp.close();
  });

  it('maps yt-dlp timeout to upstream', async () => {
    const config = loadConfig({
      ...process.env,
      NODE_ENV: 'test',
      DOWNLOAD_ALLOWLIST: '',
      AUDIO_URL_SIGNING_SECRET: 'test-secret-value',
      PUBLIC_BASE_URL: 'http://127.0.0.1:8787',
    });
    const timeoutApp = await buildApp(
      createServices({
        config,
        ytDlpRunner: createMockYtDlpRunner({
          throwError: upstream('Media search timed out. Please try again.'),
        }),
      }),
    );
    await timeoutApp.ready();

    const response = await timeoutApp.inject({
      method: 'GET',
      url: '/v1/search?q=slow',
    });
    expect(response.statusCode).toBe(502);
    expect(response.json()).toMatchObject({
      code: 'upstream',
      message: 'Media search timed out. Please try again.',
    });

    await timeoutApp.close();
  });
});

describe('yt-dlp parsing helpers', () => {
  it('parses NDJSON dump-json output', () => {
    const stdout = `${JSON.stringify(SAMPLE_SEARCH_ENTRY)}\n${JSON.stringify({
      id: 'abc',
      title: 'Second',
      uploader: 'Ch',
      duration: 10,
      extractor_key: 'Youtube',
    })}\n`;
    const entries = parseNdjson(stdout);
    expect(entries).toHaveLength(2);
    expect(entries[0]?.id).toBe('dQw4w9WgXcQ');
  });

  it('normalizes media with allowlist deny-by-default download', () => {
    const item = normalizeMediaItem(
      SAMPLE_SEARCH_ENTRY,
      new DownloadPolicy({
        mode: 'allowlist',
        allowlist: new DownloadAllowlist([]),
      }),
    );
    expect(item).not.toBeNull();
    expect(item!.download.allowed).toBe(false);
    expect(item!.playback.mode).toBe('youtube_iframe');
    expect(item!.playback.youtubeVideoId).toBe('dQw4w9WgXcQ');
  });

  it('normalizes media as downloadable under authenticated policy', () => {
    const item = normalizeMediaItem(
      SAMPLE_SEARCH_ENTRY,
      new DownloadPolicy({
        mode: 'authenticated',
        allowlist: new DownloadAllowlist([]),
      }),
    );
    expect(item).not.toBeNull();
    expect(item!.download.allowed).toBe(true);
  });
});
