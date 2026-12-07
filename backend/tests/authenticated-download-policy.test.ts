import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import { buildApp, createServices, type AppServices } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import {
  SAMPLE_META_ENTRY,
  SAMPLE_SEARCH_ENTRY,
  createMockYtDlpRunner,
} from './helpers/mock-yt-dlp.js';

const auth = { authorization: 'Bearer authenticated-user-token' };

/**
 * Default production policy: authenticated users can download well-formed
 * media IDs without maintaining DOWNLOAD_ALLOWLIST in .env.
 */
describe('Authenticated download policy', () => {
  let app: FastifyInstance;
  let services: AppServices;

  beforeAll(async () => {
    const config = loadConfig({
      ...process.env,
      NODE_ENV: 'test',
      DOWNLOAD_POLICY: 'authenticated',
      DOWNLOAD_ALLOWLIST: '',
      DOWNLOAD_DENYLIST: 'blocked_media_x',
      AUDIO_URL_SIGNING_SECRET: 'test-secret-value',
      PUBLIC_BASE_URL: 'http://127.0.0.1:8787',
    });
    services = createServices({
      config,
      ytDlpRunner: createMockYtDlpRunner({
        searchStdout: `${JSON.stringify(SAMPLE_SEARCH_ENTRY)}\n`,
        infoStdout: `${JSON.stringify(SAMPLE_META_ENTRY)}\n`,
      }),
      autoStartWorker: false,
      enableConversion: false,
    });
    app = await buildApp(services);
    await app.ready();
  });

  afterAll(async () => {
    await app.close();
  });

  it('search marks youtube results as downloadable without allowlist', async () => {
    const response = await app.inject({
      method: 'GET',
      url: '/v1/search?q=never&limit=5',
    });
    expect(response.statusCode).toBe(200);
    expect(response.json().items[0].download.allowed).toBe(true);
  });

  it('authenticated user can create an audio job for any well-formed id', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/v1/media/dQw4w9WgXcQ/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    expect(response.statusCode).toBe(200);
    expect(response.json()).toMatchObject({
      mediaId: 'dQw4w9WgXcQ',
      status: 'queued',
    });
  });

  it('still requires Bearer authentication for audio jobs', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/v1/media/dQw4w9WgXcQ/audio-jobs',
      payload: { format: 'mp3' },
    });
    expect(response.statusCode).toBe(401);
    expect(response.json().code).toBe('unauthorized');
  });

  it('denylist still blocks download', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/v1/media/blocked_media_x/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    expect(response.statusCode).toBe(403);
    expect(response.json().code).toBe('not_downloadable');
  });

  it('rejects malformed media ids', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/v1/media/../evil/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    expect(response.statusCode).toBeGreaterThanOrEqual(400);
  });
});
