import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import { buildApp, createServices, type AppServices } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import {
  SAMPLE_META_ENTRY,
  createMockYtDlpRunner,
} from './helpers/mock-yt-dlp.js';

const auth = { authorization: 'Bearer test-access-token' };

function testConfig(allowlist: string) {
  return loadConfig({
    ...process.env,
    NODE_ENV: 'test',
    // Preserve legacy allowlist assertions for M3.3 job tests.
    DOWNLOAD_POLICY: 'allowlist',
    DOWNLOAD_ALLOWLIST: allowlist,
    AUDIO_URL_SIGNING_SECRET: 'test-secret-value',
    PUBLIC_BASE_URL: 'http://127.0.0.1:8787',
  });
}

describe('M3.3 authorized audio jobs', () => {
  let app: FastifyInstance;
  let services: AppServices;

  beforeAll(async () => {
    services = createServices({
      config: testConfig('allowed_media_1,dQw4w9WgXcQ'),
      ytDlpRunner: createMockYtDlpRunner({
        infoStdout: `${JSON.stringify({ ...SAMPLE_META_ENTRY, id: 'allowed_media_1' })}\n`,
      }),
      autoStartWorker: false,
      // Keep M3.3 lifecycle assertions at awaiting_conversion.
      enableConversion: false,
    });
    app = await buildApp(services);
    await app.ready();
  });

  afterAll(async () => {
    await app.close();
  });

  it('empty allowlist rejects audio-job creation', async () => {
    const empty = createServices({
      config: testConfig(''),
      ytDlpRunner: createMockYtDlpRunner(),
      autoStartWorker: false,
      enableConversion: false,
    });
    const emptyApp = await buildApp(empty);
    await emptyApp.ready();

    const response = await emptyApp.inject({
      method: 'POST',
      url: '/v1/media/anything/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    expect(response.statusCode).toBe(403);
    expect(response.json().code).toBe('not_downloadable');

    await emptyApp.close();
  });

  it('non-allowlisted media returns 403', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/v1/media/not_on_list/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    expect(response.statusCode).toBe(403);
    expect(response.json()).toMatchObject({ code: 'not_downloadable' });
  });

  it('allowlisted media creates a queued job', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/v1/media/allowed_media_1/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    expect(response.statusCode).toBe(200);
    const body = response.json();
    expect(body.jobId).toMatch(/^job_/);
    expect(body.mediaId).toBe('allowed_media_1');
    expect(body.status).toBe('queued');
    expect(body.progress).toBe(0);
    expect(body.result).toBeNull();
  });

  it('job can be retrieved by ID', async () => {
    const created = await app.inject({
      method: 'POST',
      url: '/v1/media/allowed_media_1/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    const { jobId } = created.json();

    const response = await app.inject({
      method: 'GET',
      url: `/v1/audio-jobs/${jobId}`,
      headers: auth,
    });
    expect(response.statusCode).toBe(200);
    expect(response.json()).toMatchObject({
      jobId,
      mediaId: 'allowed_media_1',
      status: 'queued',
    });
  });

  it('job status transitions queued → processing (awaiting_conversion)', async () => {
    const created = await app.inject({
      method: 'POST',
      url: '/v1/media/allowed_media_1/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    const { jobId } = created.json();

    await services.audioJobs.startWorker(jobId);
    await services.audioJobs.waitForWorker(jobId);

    const response = await app.inject({
      method: 'GET',
      url: `/v1/audio-jobs/${jobId}`,
      headers: auth,
    });
    expect(response.statusCode).toBe(200);
    const body = response.json();
    expect(body.status).toBe('processing');
    expect(body.stage).toBe('awaiting_conversion');
    expect(body.progress).toBe(0.5);
    expect(body.result).toBeNull();
    expect(body.status).not.toBe('ready');
  });

  it('queued/processing job can be cancelled', async () => {
    const created = await app.inject({
      method: 'POST',
      url: '/v1/media/allowed_media_1/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    const { jobId } = created.json();

    const response = await app.inject({
      method: 'POST',
      url: `/v1/audio-jobs/${jobId}/cancel`,
      headers: auth,
    });
    expect(response.statusCode).toBe(200);
    expect(response.json()).toMatchObject({
      jobId,
      status: 'cancelled',
      progress: 0,
    });
  });

  it('invalid job ID returns 404', async () => {
    const response = await app.inject({
      method: 'GET',
      url: '/v1/audio-jobs/does-not-exist',
      headers: auth,
    });
    expect(response.statusCode).toBe(404);
    expect(response.json().code).toBe('job_not_found');
  });

  it('authentication is required for create/get/cancel', async () => {
    const create = await app.inject({
      method: 'POST',
      url: '/v1/media/allowed_media_1/audio-jobs',
      payload: { format: 'mp3' },
    });
    expect(create.statusCode).toBe(401);

    const get = await app.inject({
      method: 'GET',
      url: '/v1/audio-jobs/job_x',
    });
    expect(get.statusCode).toBe(401);

    const cancel = await app.inject({
      method: 'POST',
      url: '/v1/audio-jobs/job_x/cancel',
    });
    expect(cancel.statusCode).toBe(401);
  });

  it('invalid state transitions are rejected safely', async () => {
    services.audioJobs.putJobForTests({
      jobId: 'job_ready_1',
      mediaId: 'allowed_media_1',
      status: 'failed',
      progress: 0,
      error: 'Audio preparation failed.',
      result: null,
    });

    const response = await app.inject({
      method: 'POST',
      url: '/v1/audio-jobs/job_ready_1/cancel',
      headers: auth,
    });
    expect(response.statusCode).toBe(409);
    expect(response.json().code).toBe('job_cancelled');
  });

  it('does not return MP3 URLs or filesystem paths', async () => {
    const created = await app.inject({
      method: 'POST',
      url: '/v1/media/allowed_media_1/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    const { jobId } = created.json();
    await services.audioJobs.startWorker(jobId);
    await services.audioJobs.waitForWorker(jobId);

    const response = await app.inject({
      method: 'GET',
      url: `/v1/audio-jobs/${jobId}`,
      headers: auth,
    });
    const text = response.body;
    expect(response.json().result).toBeNull();
    expect(text).not.toMatch(/downloadUrl/);
    expect(text).not.toMatch(/[A-Za-z]:\\/);
    expect(text).not.toMatch(/\/tmp\//);
    expect(text).not.toMatch(/yt-dlp/i);
  });
});
