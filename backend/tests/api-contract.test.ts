import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import { buildApp, createServices, type AppServices } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { createMockYtDlpRunner } from './helpers/mock-yt-dlp.js';

const auth = { authorization: 'Bearer test-token' };

describe('Media API contract (jobs + allowlist)', () => {
  let app: FastifyInstance;
  let services: AppServices;

  beforeAll(async () => {
    const config = loadConfig({
      ...process.env,
      NODE_ENV: 'test',
      DOWNLOAD_POLICY: 'allowlist',
      DOWNLOAD_ALLOWLIST: 'allowed_media_1',
      AUDIO_URL_SIGNING_SECRET: 'test-secret-value',
      PUBLIC_BASE_URL: 'http://127.0.0.1:8787',
    });
    services = createServices({
      config,
      ytDlpRunner: createMockYtDlpRunner(),
      autoStartWorker: false,
      enableConversion: false,
    });
    app = await buildApp(services);
    await app.ready();
  });

  afterAll(async () => {
    await app.close();
  });

  it('POST /v1/media/:id/audio-jobs rejects non-allowlisted media', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/v1/media/not_allowed/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    expect(response.statusCode).toBe(403);
    expect(response.json()).toMatchObject({
      code: 'not_downloadable',
    });
  });

  it('POST /v1/media/:id/audio-jobs requires authentication', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/v1/media/allowed_media_1/audio-jobs',
      payload: { format: 'mp3' },
    });
    expect(response.statusCode).toBe(401);
    expect(response.json().code).toBe('unauthorized');
  });

  it('GET /v1/audio-jobs/:id returns job_not_found', async () => {
    const response = await app.inject({
      method: 'GET',
      url: '/v1/audio-jobs/missing-job',
      headers: auth,
    });
    expect(response.statusCode).toBe(404);
    expect(response.json().code).toBe('job_not_found');
  });

  it('POST /v1/audio-jobs/:id/cancel returns job_not_found for unknown jobs', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/v1/audio-jobs/missing-job/cancel',
      headers: auth,
    });
    expect(response.statusCode).toBe(404);
    expect(response.json().code).toBe('job_not_found');
  });

  it('POST /v1/audio-jobs/:id/cancel cancels a stored job', async () => {
    services.audioJobs.putJobForTests({
      jobId: 'job_test_1',
      mediaId: 'allowed_media_1',
      status: 'processing',
      progress: 0.4,
      error: null,
      result: null,
    });

    const response = await app.inject({
      method: 'POST',
      url: '/v1/audio-jobs/job_test_1/cancel',
      headers: auth,
    });
    expect(response.statusCode).toBe(200);
    expect(response.json()).toMatchObject({
      jobId: 'job_test_1',
      status: 'cancelled',
    });
  });

  it('error responses never include secrets or worker commands', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/v1/media/allowed_media_1/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    const text = response.body;
    expect(text).not.toMatch(/yt-dlp/i);
    expect(text).not.toMatch(/ffmpeg/i);
    expect(text).not.toMatch(/AUDIO_URL_SIGNING_SECRET/);
    expect(text).not.toMatch(/test-secret-value/);
  });
});
