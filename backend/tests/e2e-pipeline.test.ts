import { createHmac } from 'node:crypto';
import { mkdir, readFile, writeFile, access } from 'node:fs/promises';
import { join } from 'node:path';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import type { FastifyInstance } from 'fastify';
import { buildApp, createServices, type AppServices } from '../src/app.js';
import { loadConfig } from '../src/config.js';
import { resolveExecutable } from '../src/services/resolve-executable.js';
import {
  defaultProcessRunner,
  type ProcessHandle,
  type ProcessRunner,
  type ProcessRunResult,
} from '../src/services/process-runner.js';
import { rmBestEffort } from './helpers/cleanup.js';
import {
  SAMPLE_META_ENTRY,
  createMockYtDlpRunner,
} from './helpers/mock-yt-dlp.js';

/**
 * M3.7 end-to-end pipeline verification.
 *
 * Exercises the real allowlist → audio-job → convert worker → FFmpeg →
 * signed URL → HTTP download path.
 *
 * yt-dlp network/YouTube is not hit (copyright-safe). The download runner
 * writes a real FFmpeg-generated WAV into the worker work dir so extraction →
 * conversion remains a real audio pipeline.
 */

const auth = { authorization: 'Bearer e2e-test-token' };
const SECRET = 'e2e-signing-secret-value';
const ALLOWED_ID = 'e2e_allowed_media';

function testConfig(tempDir: string) {
  return loadConfig({
    ...process.env,
    NODE_ENV: 'test',
    DOWNLOAD_POLICY: 'allowlist',
    DOWNLOAD_ALLOWLIST: ALLOWED_ID,
    AUDIO_URL_SIGNING_SECRET: SECRET,
    PUBLIC_BASE_URL: 'http://127.0.0.1:8787',
    AUDIO_TEMP_DIR: tempDir,
    AUDIO_DOWNLOAD_TTL_SECONDS: '900',
  });
}

function isMp3(bytes: Buffer): boolean {
  if (bytes.byteLength < 4) return false;
  const head = bytes.subarray(0, 3).toString('ascii');
  if (head.startsWith('ID3')) return true;
  return bytes[0] === 0xff && (bytes[1]! & 0xe0) === 0xe0;
}

function sign(jobId: string, expiresUnix: number): string {
  return createHmac('sha256', SECRET)
    .update(`v1|${jobId}|${expiresUnix}`)
    .digest('hex');
}

/** yt-dlp download mock: place a real WAV (from FFmpeg) at source.wav. */
function realWavDownloadRunner(wavBytes: Buffer): ProcessRunner {
  return (_executable, args) => {
    const outArgIndex = args.indexOf('-o');
    const template = outArgIndex >= 0 ? String(args[outArgIndex + 1]) : '';
    const workDir = template.includes('source.%(ext)s')
      ? template.replace(/source\.%\(ext\)s$/, '')
      : '';

    const promise = (async (): Promise<ProcessRunResult> => {
      await mkdir(workDir, { recursive: true });
      await writeFile(join(workDir, 'source.wav'), wavBytes);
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

describe('M3.7 end-to-end pipeline', () => {
  const ffmpegPath = resolveExecutable('ffmpeg');
  let app: FastifyInstance;
  let services: AppServices;
  let tempRoot: string;
  let wavBytes: Buffer;

  beforeAll(async () => {
    if (!ffmpegPath) return;

    tempRoot = join(process.cwd(), '.data', 'e2e-pipeline');
    await rmBestEffort(tempRoot);
    await mkdir(tempRoot, { recursive: true });

    const wavPath = join(tempRoot, 'fixture-tone.wav');
    const gen = defaultProcessRunner(
      'ffmpeg',
      ['-y', '-f', 'lavfi', '-i', 'sine=frequency=440:duration=1.5', wavPath],
      { timeoutMs: 60_000, label: 'e2e-ffmpeg-gen' },
    );
    const genResult = await gen.promise;
    expect(genResult.exitCode).toBe(0);
    wavBytes = await readFile(wavPath);

    services = createServices({
      config: testConfig(tempRoot),
      ytDlpRunner: createMockYtDlpRunner({
        searchStdout: `${JSON.stringify({
          ...SAMPLE_META_ENTRY,
          id: ALLOWED_ID,
          title: 'E2E Fixture Tone',
          uploader: 'Lyrify Test',
        })}\n`,
        infoStdout: `${JSON.stringify({
          ...SAMPLE_META_ENTRY,
          id: ALLOWED_ID,
          title: 'E2E Fixture Tone',
          uploader: 'Lyrify Test',
        })}\n`,
      }),
      downloadRunner: realWavDownloadRunner(wavBytes),
      // Real FFmpeg conversion (no mock runner).
      autoStartWorker: false,
      enableConversion: true,
    });
    app = await buildApp(services);
    await app.ready();
  }, 120_000);

  afterAll(async () => {
    if (app) await app.close();
    if (tempRoot) {
      await rmBestEffort(tempRoot);
    }
  });

  it.skipIf(!ffmpegPath)('health responds successfully', async () => {
    const response = await app.inject({ method: 'GET', url: '/health' });
    expect(response.statusCode).toBe(200);
    expect(response.json()).toMatchObject({
      status: 'ok',
      service: 'lyrify-media-api',
    });
  });

  it.skipIf(!ffmpegPath)('search returns allowlisted-capable items', async () => {
    const response = await app.inject({
      method: 'GET',
      url: '/v1/search?q=fixture&limit=5',
    });
    expect(response.statusCode).toBe(200);
    const body = response.json();
    expect(body.items.length).toBeGreaterThan(0);
    expect(body.items[0].id).toBe(ALLOWED_ID);
    expect(body.items[0].download.allowed).toBe(true);
  });

  it.skipIf(!ffmpegPath)('non-allowlisted media cannot create an audio job', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/v1/media/not_on_allowlist/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    expect(response.statusCode).toBe(403);
    expect(response.json().code).toBe('not_downloadable');
  });

  it.skipIf(!ffmpegPath)(
    'full pipeline: job → FFmpeg MP3 → signed URL → download bytes',
    async () => {
      const created = await app.inject({
        method: 'POST',
        url: `/v1/media/${ALLOWED_ID}/audio-jobs`,
        payload: { format: 'mp3' },
        headers: auth,
      });
      expect(created.statusCode).toBe(200);
      expect(created.json().status).toBe('queued');
      const { jobId } = created.json();

      await services.audioJobs.startWorker(jobId);
      await services.audioJobs.waitForWorker(jobId);

      const status = await app.inject({
        method: 'GET',
        url: `/v1/audio-jobs/${jobId}`,
        headers: auth,
      });
      expect(status.statusCode).toBe(200);
      const job = status.json();

      expect(job.status).toBe('ready');
      expect(job.stage).toBe('done');
      expect(job.progress).toBe(1);
      expect(job.result).toBeTruthy();
      expect(job.result.downloadUrl).toMatch(
        /^http:\/\/127\.0\.0\.1:8787\/v1\/audio\/download\?/,
      );
      expect(job.result.contentType).toBe('audio/mpeg');
      expect(job.result.byteSize).toBeGreaterThan(500);
      expect(status.body).not.toMatch(/[A-Za-z]:\\/);
      expect(status.body).not.toMatch(/AUDIO_TEMP_DIR/);

      // Private artifact exists and is a real MP3.
      const localPath = services.audioJobs.getLocalMp3Path(jobId);
      expect(localPath).toBeTruthy();
      await access(localPath!);
      const localBytes = await readFile(localPath!);
      expect(localBytes.byteLength).toBeGreaterThan(500);
      expect(isMp3(localBytes)).toBe(true);

      // Signed URL downloads the same bytes (no Bearer).
      const downloadUrl = new URL(job.result.downloadUrl as string);
      const downloadPath = `${downloadUrl.pathname}${downloadUrl.search}`;
      const file = await app.inject({ method: 'GET', url: downloadPath });
      expect(file.statusCode).toBe(200);
      expect(file.headers['content-type']).toMatch(/audio\/mpeg/);
      const downloaded = Buffer.from(file.rawPayload);
      expect(downloaded.byteLength).toBeGreaterThan(500);
      expect(isMp3(downloaded)).toBe(true);
      expect(downloaded.equals(localBytes)).toBe(true);
    },
    180_000,
  );

  it.skipIf(!ffmpegPath)('signed URL tampering / expiry / cross-job remain rejected', async () => {
    const created = await app.inject({
      method: 'POST',
      url: `/v1/media/${ALLOWED_ID}/audio-jobs`,
      payload: { format: 'mp3' },
      headers: auth,
    });
    const { jobId } = created.json();
    await services.audioJobs.startWorker(jobId);
    await services.audioJobs.waitForWorker(jobId);

    const ready = (
      await app.inject({
        method: 'GET',
        url: `/v1/audio-jobs/${jobId}`,
        headers: auth,
      })
    ).json();

    const url = new URL(ready.result.downloadUrl as string);
    const expires = url.searchParams.get('expires')!;
    const sig = url.searchParams.get('sig')!;

    const tamperedSig = await app.inject({
      method: 'GET',
      url:
        `/v1/audio/download?jobId=${encodeURIComponent(jobId)}` +
        `&expires=${expires}&sig=${'ab'.repeat(32)}`,
    });
    expect(tamperedSig.statusCode).toBe(401);

    const later = String(Number(expires) + 9999);
    const tamperedExp = await app.inject({
      method: 'GET',
      url:
        `/v1/audio/download?jobId=${encodeURIComponent(jobId)}` +
        `&expires=${later}&sig=${sig}`,
    });
    expect(tamperedExp.statusCode).toBe(401);

    const past = Math.floor(Date.now() / 1000) - 30;
    const expired = await app.inject({
      method: 'GET',
      url:
        `/v1/audio/download?jobId=${encodeURIComponent(jobId)}` +
        `&expires=${past}&sig=${sign(jobId, past)}`,
    });
    expect(expired.statusCode).toBe(401);

    // Second job — first job's signature must not authorize it.
    const other = await app.inject({
      method: 'POST',
      url: `/v1/media/${ALLOWED_ID}/audio-jobs`,
      payload: { format: 'mp3' },
      headers: auth,
    });
    const otherId = other.json().jobId as string;
    await services.audioJobs.startWorker(otherId);
    await services.audioJobs.waitForWorker(otherId);

    const cross = await app.inject({
      method: 'GET',
      url:
        `/v1/audio/download?jobId=${encodeURIComponent(otherId)}` +
        `&expires=${expires}&sig=${sig}`,
    });
    expect(cross.statusCode).toBe(401);
  }, 180_000);
});
