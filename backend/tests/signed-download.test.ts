import { mkdir, writeFile } from 'node:fs/promises';
import { createHmac } from 'node:crypto';
import { join } from 'node:path';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import { buildApp, createServices, type AppServices } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import {
  SAMPLE_META_ENTRY,
  createMockYtDlpRunner,
} from './helpers/mock-yt-dlp.js';
import { rmBestEffort } from './helpers/cleanup.js';
import type {
  ProcessHandle,
  ProcessRunner,
  ProcessRunResult,
} from '../src/services/process-runner.js';

const auth = { authorization: 'Bearer test-access-token' };
const SECRET = 'test-secret-value-m35';

function testConfig(allowlist: string, tempDir: string, ttlSeconds = 900) {
  return loadConfig({
    ...process.env,
    NODE_ENV: 'test',
    DOWNLOAD_POLICY: 'allowlist',
    DOWNLOAD_ALLOWLIST: allowlist,
    AUDIO_URL_SIGNING_SECRET: SECRET,
    PUBLIC_BASE_URL: 'http://127.0.0.1:8787',
    AUDIO_TEMP_DIR: tempDir,
    AUDIO_DOWNLOAD_TTL_SECONDS: String(ttlSeconds),
  });
}

function mockDownloadRunner(workFileName = 'source.webm'): ProcessRunner {
  return (_executable, args) => {
    const outArgIndex = args.indexOf('-o');
    const template = outArgIndex >= 0 ? String(args[outArgIndex + 1]) : '';
    const workDir = template.includes('source.%(ext)s')
      ? template.replace(/source\.%\(ext\)s$/, '')
      : '';

    const promise = (async (): Promise<ProcessRunResult> => {
      await mkdir(workDir, { recursive: true });
      await writeFile(join(workDir, workFileName), Buffer.from([0, 1, 2, 3, 4]));
      return { stdout: '', stderr: '', exitCode: 0 };
    })();

    const handle: ProcessHandle = {
      pid: 1,
      promise,
      kill: () => undefined,
    };
    return handle;
  };
}

function mockFfmpegRunner(): ProcessRunner {
  return (_executable, args) => {
    const output = String(args[args.length - 1]);
    const promise = (async (): Promise<ProcessRunResult> => {
      await writeFile(output, Buffer.from('ID3fake-mp3-bytes'));
      return { stdout: '', stderr: '', exitCode: 0 };
    })();
    return {
      pid: 2,
      promise,
      kill: () => undefined,
    };
  };
}

function sign(jobId: string, expiresUnix: number, secret = SECRET): string {
  return createHmac('sha256', secret)
    .update(`v1|${jobId}|${expiresUnix}`)
    .digest('hex');
}

function parseDownloadUrl(url: string): {
  path: string;
  jobId: string;
  expires: string;
  sig: string;
} {
  const parsed = new URL(url);
  return {
    path: `${parsed.pathname}${parsed.search}`,
    jobId: parsed.searchParams.get('jobId') ?? '',
    expires: parsed.searchParams.get('expires') ?? '',
    sig: parsed.searchParams.get('sig') ?? '',
  };
}

describe('M3.5 signed MP3 download', () => {
  let app: FastifyInstance;
  let services: AppServices;
  let tempRoot: string;

  beforeAll(async () => {
    tempRoot = join(process.cwd(), '.data', 'test-signed-download');
    await rmBestEffort(tempRoot);
    await mkdir(tempRoot, { recursive: true });

    services = createServices({
      config: testConfig('allowed_media_1', tempRoot),
      ytDlpRunner: createMockYtDlpRunner({
        infoStdout: `${JSON.stringify({ ...SAMPLE_META_ENTRY, id: 'allowed_media_1' })}\n`,
      }),
      downloadRunner: mockDownloadRunner(),
      ffmpegRunner: mockFfmpegRunner(),
      autoStartWorker: false,
      enableConversion: true,
    });
    app = await buildApp(services);
    await app.ready();
  });

  afterAll(async () => {
    await app.close();
    await rmBestEffort(tempRoot);
  });

  async function completeJob(): Promise<{
    jobId: string;
    downloadUrl: string;
    expiresAt: string;
  }> {
    const created = await app.inject({
      method: 'POST',
      url: '/v1/media/allowed_media_1/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    expect(created.statusCode).toBe(200);
    const { jobId } = created.json();
    await services.audioJobs.startWorker(jobId);
    await services.audioJobs.waitForWorker(jobId);

    const job = await app.inject({
      method: 'GET',
      url: `/v1/audio-jobs/${jobId}`,
      headers: auth,
    });
    const body = job.json();
    expect(body.status).toBe('ready');
    expect(body.result?.downloadUrl).toBeTruthy();
    return {
      jobId,
      downloadUrl: body.result.downloadUrl as string,
      expiresAt: body.result.expiresAt as string,
    };
  }

  it('completed authorized job can obtain a signed URL', async () => {
    const { downloadUrl, expiresAt } = await completeJob();
    expect(downloadUrl).toMatch(/^http:\/\/127\.0\.0\.1:8787\/v1\/audio\/download\?/);
    expect(Date.parse(expiresAt)).toBeGreaterThan(Date.now());
    expect(downloadUrl).not.toMatch(/[A-Za-z]:\\/);
    expect(downloadUrl).not.toMatch(/\.data/);
  });

  it('valid signed URL downloads the correct MP3 before expiration', async () => {
    const { downloadUrl, jobId } = await completeJob();
    const { path } = parseDownloadUrl(downloadUrl);

    const response = await app.inject({ method: 'GET', url: path });
    expect(response.statusCode).toBe(200);
    expect(response.headers['content-type']).toMatch(/audio\/mpeg/);
    expect(response.headers['cache-control']).toMatch(/no-store/);
    expect(Buffer.from(response.rawPayload).subarray(0, 3).toString('ascii')).toBe(
      'ID3',
    );

    // Bearer is not required for signed downloads.
    expect(response.statusCode).toBe(200);

    const local = services.audioJobs.getLocalMp3Path(jobId);
    expect(local).toBeTruthy();
  });

  it('tampered signature is rejected', async () => {
    const { downloadUrl } = await completeJob();
    const parts = parseDownloadUrl(downloadUrl);
    const bad =
      `/v1/audio/download?jobId=${encodeURIComponent(parts.jobId)}` +
      `&expires=${parts.expires}&sig=${'0'.repeat(parts.sig.length)}`;

    const response = await app.inject({ method: 'GET', url: bad });
    expect(response.statusCode).toBe(401);
    expect(response.json().code).toBe('unauthorized');
  });

  it('modified job ID is rejected', async () => {
    const { downloadUrl } = await completeJob();
    const parts = parseDownloadUrl(downloadUrl);
    const bad =
      `/v1/audio/download?jobId=${encodeURIComponent('job_other')}` +
      `&expires=${parts.expires}&sig=${parts.sig}`;

    const response = await app.inject({ method: 'GET', url: bad });
    expect(response.statusCode).toBe(401);
  });

  it('modified expiration is rejected', async () => {
    const { downloadUrl } = await completeJob();
    const parts = parseDownloadUrl(downloadUrl);
    const later = String(Number(parts.expires) + 3600);
    const bad =
      `/v1/audio/download?jobId=${encodeURIComponent(parts.jobId)}` +
      `&expires=${later}&sig=${parts.sig}`;

    const response = await app.inject({ method: 'GET', url: bad });
    expect(response.statusCode).toBe(401);
  });

  it('expired URL is rejected', async () => {
    const { jobId } = await completeJob();
    const past = Math.floor(Date.now() / 1000) - 10;
    const sig = sign(jobId, past);
    const url =
      `/v1/audio/download?jobId=${encodeURIComponent(jobId)}` +
      `&expires=${past}&sig=${sig}`;

    const response = await app.inject({ method: 'GET', url });
    expect(response.statusCode).toBe(401);
    expect(response.json().message).toMatch(/expired/i);
  });

  it('unknown token / missing params rejected', async () => {
    const missing = await app.inject({
      method: 'GET',
      url: '/v1/audio/download',
    });
    expect(missing.statusCode).toBe(400);

    const junk = await app.inject({
      method: 'GET',
      url: '/v1/audio/download?jobId=x&expires=1&sig=deadbeef',
    });
    expect(junk.statusCode).toBe(401);
  });

  it('missing artifact is rejected', async () => {
    const { jobId, downloadUrl } = await completeJob();
    await services.artifacts.delete(jobId);
    services.audioJobs.clearLocalMp3(jobId);

    const { path } = parseDownloadUrl(downloadUrl);
    // Re-set ready state without file for the openSignedDownload checks.
    const record = services.audioJobs.getJobRecord(jobId)!;
    services.audioJobs.putJobForTests({
      ...record,
      status: 'ready',
      stage: 'done',
      result: record.result,
      localMp3Path: services.artifacts.localPath(jobId),
      localMp3Bytes: 16,
      downloadExpiresUnix: Math.floor(Date.now() / 1000) + 900,
    });

    const response = await app.inject({ method: 'GET', url: path });
    expect(response.statusCode).toBe(404);
  });

  it('non-ready job states cannot download', async () => {
    const expires = Math.floor(Date.now() / 1000) + 600;

    for (const stage of [
      'created',
      'validating',
      'awaiting_conversion',
      'converting',
      'completed',
    ] as const) {
      const jobId = `job_state_${stage}`;
      const sig = sign(jobId, expires);
      services.audioJobs.putJobForTests({
        jobId,
        mediaId: 'allowed_media_1',
        status: stage === 'created' ? 'queued' : 'processing',
        stage,
        progress: 0.1,
        error: null,
        result: null,
        localMp3Path: null,
        localMp3Bytes: null,
      });

      const response = await app.inject({
        method: 'GET',
        url:
          `/v1/audio/download?jobId=${encodeURIComponent(jobId)}` +
          `&expires=${expires}&sig=${sig}`,
      });
      expect(response.statusCode).toBeGreaterThanOrEqual(400);
    }

    for (const status of ['failed', 'cancelled'] as const) {
      const jobId = `job_status_${status}`;
      const sig = sign(jobId, expires);
      services.audioJobs.putJobForTests({
        jobId,
        mediaId: 'allowed_media_1',
        status,
        stage: 'converting',
        progress: 0,
        error: status,
        result: null,
      });

      const response = await app.inject({
        method: 'GET',
        url:
          `/v1/audio/download?jobId=${encodeURIComponent(jobId)}` +
          `&expires=${expires}&sig=${sig}`,
      });
      expect(response.statusCode).toBeGreaterThanOrEqual(400);
    }
  });

  it('one job cannot use another job signed URL', async () => {
    const a = await completeJob();
    const b = await completeJob();
    const aParts = parseDownloadUrl(a.downloadUrl);

    // Reuse job A's signature/expiry with job B's id — must fail.
    const cross =
      `/v1/audio/download?jobId=${encodeURIComponent(b.jobId)}` +
      `&expires=${aParts.expires}&sig=${aParts.sig}`;
    const response = await app.inject({ method: 'GET', url: cross });
    expect(response.statusCode).toBe(401);
  });

  it('unauthorized media cannot produce a downloadable artifact', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/v1/media/not_allowed/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    expect(response.statusCode).toBe(403);
    expect(response.json().code).toBe('not_downloadable');
  });

  it('Bearer auth remains required on audio-job routes', async () => {
    const response = await app.inject({
      method: 'GET',
      url: '/v1/audio-jobs/job_x',
    });
    expect(response.statusCode).toBe(401);
  });

  it('cleanup removes expired artifacts and rejects their URLs', async () => {
    const { jobId, downloadUrl } = await completeJob();
    const record = services.audioJobs.getJobRecord(jobId)!;
    // Force expiry window into the past without waiting.
    record.downloadExpiresUnix = Math.floor(Date.now() / 1000) - 5;

    const cleaned = await services.audioJobs.cleanupExpiredArtifacts();
    expect(cleaned).toBeGreaterThanOrEqual(1);
    expect(await services.artifacts.exists(jobId)).toBe(false);

    const { path } = parseDownloadUrl(downloadUrl);
    // Even with a still-"future" signature relative to mint time, artifact is gone
    // and job result cleared after cleanup — download must fail.
    const response = await app.inject({ method: 'GET', url: path });
    expect(response.statusCode).toBeGreaterThanOrEqual(400);
  });

  it('cancelled jobs clean up files and cannot download', async () => {
    const created = await app.inject({
      method: 'POST',
      url: '/v1/media/allowed_media_1/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    const { jobId } = created.json();

    const cancelled = await app.inject({
      method: 'POST',
      url: `/v1/audio-jobs/${jobId}/cancel`,
      headers: auth,
    });
    expect(cancelled.statusCode).toBe(200);
    expect(cancelled.json().status).toBe('cancelled');
    expect(await services.artifacts.exists(jobId)).toBe(false);

    const expires = Math.floor(Date.now() / 1000) + 600;
    const sig = sign(jobId, expires);
    const response = await app.inject({
      method: 'GET',
      url:
        `/v1/audio/download?jobId=${encodeURIComponent(jobId)}` +
        `&expires=${expires}&sig=${sig}`,
    });
    expect(response.statusCode).toBeGreaterThanOrEqual(400);
  });
});
