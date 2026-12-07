import { mkdir, readFile, writeFile } from 'node:fs/promises';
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

const auth = { authorization: 'Bearer test-access-token' };

function testConfig(allowlist: string, tempDir: string) {
  return loadConfig({
    ...process.env,
    NODE_ENV: 'test',
    DOWNLOAD_POLICY: 'allowlist',
    DOWNLOAD_ALLOWLIST: allowlist,
    AUDIO_URL_SIGNING_SECRET: 'test-secret-value',
    PUBLIC_BASE_URL: 'http://127.0.0.1:8787',
    AUDIO_TEMP_DIR: tempDir,
  });
}

function mockDownloadRunner(workFileName = 'source.webm'): ProcessRunner {
  return (executable, args) => {
    const outArgIndex = args.indexOf('-o');
    const template = outArgIndex >= 0 ? String(args[outArgIndex + 1]) : '';
    const workDir = template.includes('source.%(ext)s')
      ? template.replace(/source\.%\(ext\)s$/, '')
      : '';

    let killed = false;
    const promise = (async (): Promise<ProcessRunResult> => {
      await mkdir(workDir, { recursive: true });
      // Tiny non-empty payload; real FFmpeg tests use generated WAV instead.
      await writeFile(join(workDir, workFileName), Buffer.from([0, 1, 2, 3, 4]));
      if (killed) {
        const err = new Error('cancelled');
        (err as { code?: string }).code = 'ECANCELED';
        throw err;
      }
      return { stdout: '', stderr: '', exitCode: 0 };
    })();

    const handle: ProcessHandle = {
      pid: 1,
      promise,
      kill: () => {
        killed = true;
      },
    };
    return handle;
  };
}

function mockFfmpegRunner(behavior: 'ok' | 'fail' | 'missing' = 'ok'): ProcessRunner {
  if (behavior === 'missing') {
    return () => {
      const err = new Error('spawn ffmpeg ENOENT');
      (err as { code?: string }).code = 'ENOENT';
      return {
        pid: undefined,
        kill: () => undefined,
        promise: Promise.reject(err),
      };
    };
  }

  return (_executable, args) => {
    const output = String(args[args.length - 1]);
    let killed = false;
    const promise = (async (): Promise<ProcessRunResult> => {
      if (behavior === 'fail') {
        return { stdout: '', stderr: 'error', exitCode: 1 };
      }
      // Write a minimal file named .mp3 for path/lifecycle tests.
      await writeFile(output, Buffer.from('ID3'));
      if (killed) {
        const err = new Error('cancelled');
        (err as { code?: string }).code = 'ECANCELED';
        throw err;
      }
      return { stdout: '', stderr: '', exitCode: 0 };
    })();
    return {
      pid: 2,
      promise,
      kill: () => {
        killed = true;
      },
    };
  };
}

describe('M3.4 FFmpeg conversion', () => {
  let app: FastifyInstance;
  let services: AppServices;
  let tempRoot: string;

  beforeAll(async () => {
    tempRoot = join(process.cwd(), '.data', 'test-audio-jobs');
    await rmBestEffort(tempRoot);
    await mkdir(tempRoot, { recursive: true });

    services = createServices({
      config: testConfig('allowed_media_1', tempRoot),
      ytDlpRunner: createMockYtDlpRunner({
        infoStdout: `${JSON.stringify({ ...SAMPLE_META_ENTRY, id: 'allowed_media_1' })}\n`,
      }),
      downloadRunner: mockDownloadRunner(),
      ffmpegRunner: mockFfmpegRunner('ok'),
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

  it('unauthorized media never reaches FFmpeg / stays rejected', async () => {
    const response = await app.inject({
      method: 'POST',
      url: '/v1/media/not_allowed/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    expect(response.statusCode).toBe(403);
  });

  it('authorized job reaches FFmpeg and completes with private MP3 + signed URL', async () => {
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
    expect(body.status).toBe('ready');
    expect(body.stage).toBe('done');
    expect(body.progress).toBe(1);
    expect(body.result).toMatchObject({
      contentType: 'audio/mpeg',
      fileName: 'allowed_media_1.mp3',
    });
    expect(body.result.downloadUrl).toContain('/v1/audio/download?');
    expect(body.result.downloadUrl).toContain(`jobId=${encodeURIComponent(jobId)}`);
    expect(response.body).not.toMatch(/[A-Za-z]:\\/);
    expect(response.body).not.toMatch(/AUDIO_TEMP_DIR/);

    const localPath = services.audioJobs.getLocalMp3Path(jobId);
    expect(localPath).toBeTruthy();
    expect(localPath!.endsWith('.mp3')).toBe(true);
    const bytes = await readFile(localPath!);
    expect(bytes.byteLength).toBeGreaterThan(0);
  });

  it('missing FFmpeg is handled as failure without public paths', async () => {
    const dir = join(tempRoot, 'missing-ffmpeg');
    const cfg = testConfig('allowed_media_1', dir);
    const svc = createServices({
      config: { ...cfg, ffmpegPath: 'ffmpeg-not-installed-xyz' },
      ytDlpRunner: createMockYtDlpRunner({
        infoStdout: `${JSON.stringify({ ...SAMPLE_META_ENTRY, id: 'allowed_media_1' })}\n`,
      }),
      // No custom ffmpeg runner — real resolveExecutable must fail.
      autoStartWorker: false,
      enableConversion: true,
    });
    const localApp = await buildApp(svc);
    await localApp.ready();

    const created = await localApp.inject({
      method: 'POST',
      url: '/v1/media/allowed_media_1/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    const { jobId } = created.json();
    await svc.audioJobs.startWorker(jobId);
    await svc.audioJobs.waitForWorker(jobId);

    const status = await localApp.inject({
      method: 'GET',
      url: `/v1/audio-jobs/${jobId}`,
      headers: auth,
    });
    expect(status.json().status).toBe('failed');
    expect(status.body).not.toMatch(/[A-Za-z]:\\/);

    await localApp.close();
    await rmBestEffort(dir);
  });

  it('FFmpeg non-zero exit fails and cleans temp artifacts', async () => {
    const dir = join(tempRoot, 'ffmpeg-fail');
    const svc = createServices({
      config: testConfig('allowed_media_1', dir),
      ytDlpRunner: createMockYtDlpRunner({
        infoStdout: `${JSON.stringify({ ...SAMPLE_META_ENTRY, id: 'allowed_media_1' })}\n`,
      }),
      downloadRunner: mockDownloadRunner(),
      ffmpegRunner: mockFfmpegRunner('fail'),
      autoStartWorker: false,
      enableConversion: true,
    });
    const localApp = await buildApp(svc);
    await localApp.ready();

    const created = await localApp.inject({
      method: 'POST',
      url: '/v1/media/allowed_media_1/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    const { jobId } = created.json();
    await svc.audioJobs.startWorker(jobId);
    await svc.audioJobs.waitForWorker(jobId);

    expect((await localApp.inject({
      method: 'GET',
      url: `/v1/audio-jobs/${jobId}`,
      headers: auth,
    })).json().status).toBe('failed');
    expect(svc.audioJobs.getLocalMp3Path(jobId)).toBeNull();

    await localApp.close();
    await rmBestEffort(dir);
  });

  it('cancellation during conversion does not expose paths', async () => {
    let killCount = 0;
    let resolveStarted: () => void = () => undefined;
    const ffmpegStarted = new Promise<void>((resolve) => {
      resolveStarted = resolve;
    });
    const slowFfmpeg: ProcessRunner = () => {
      let rejectFn: (error: Error) => void = () => undefined;
      const promise = new Promise<ProcessRunResult>((_resolve, reject) => {
        rejectFn = reject;
      });
      // Signal that conversion has actually begun before the test cancels.
      resolveStarted();
      return {
        pid: 99,
        promise,
        kill: () => {
          killCount += 1;
          const err = new Error('cancelled');
          (err as { code?: string }).code = 'ECANCELED';
          rejectFn(err);
        },
      };
    };

    const dir = join(tempRoot, 'cancel-ffmpeg');
    const svc = createServices({
      config: testConfig('allowed_media_1', dir),
      ytDlpRunner: createMockYtDlpRunner({
        infoStdout: `${JSON.stringify({ ...SAMPLE_META_ENTRY, id: 'allowed_media_1' })}\n`,
      }),
      downloadRunner: mockDownloadRunner(),
      ffmpegRunner: slowFfmpeg,
      autoStartWorker: false,
      enableConversion: true,
    });
    const localApp = await buildApp(svc);
    await localApp.ready();

    const created = await localApp.inject({
      method: 'POST',
      url: '/v1/media/allowed_media_1/audio-jobs',
      payload: { format: 'mp3' },
      headers: auth,
    });
    const { jobId } = created.json();
    const running = svc.audioJobs.startWorker(jobId);
    // Wait until FFmpeg process is registered, then cancel during conversion.
    await ffmpegStarted;
    await localApp.inject({
      method: 'POST',
      url: `/v1/audio-jobs/${jobId}/cancel`,
      headers: auth,
    });
    await running;

    const status = await localApp.inject({
      method: 'GET',
      url: `/v1/audio-jobs/${jobId}`,
      headers: auth,
    });
    expect(status.json().status).toBe('cancelled');
    expect(killCount).toBeGreaterThan(0);
    expect(status.body).not.toMatch(/[A-Za-z]:\\/);

    await localApp.close();
    await rmBestEffort(dir);
  });
});

describe('M3.4 real FFmpeg conversion (integration)', () => {
  const ffmpegPath = resolveExecutable('ffmpeg');

  it.skipIf(!ffmpegPath)('converts a generated WAV into a real MP3 via FFmpeg', async () => {
    const dir = join(process.cwd(), '.data', 'real-ffmpeg-test');
    await rmBestEffort(dir);
    await mkdir(dir, { recursive: true });

    const wavPath = join(dir, 'tone.wav');
    const mp3Path = join(dir, 'tone.mp3');

    // Generate a short silent/tone WAV with FFmpeg, then convert to MP3.
    const gen = defaultProcessRunner(
      'ffmpeg',
      ['-y', '-f', 'lavfi', '-i', 'sine=frequency=440:duration=1', wavPath],
      { timeoutMs: 60_000, label: 'ffmpeg-gen' },
    );
    const genResult = await gen.promise;
    expect(genResult.exitCode).toBe(0);

    const convert = defaultProcessRunner(
      'ffmpeg',
      ['-y', '-i', wavPath, '-vn', '-acodec', 'libmp3lame', '-q:a', '2', mp3Path],
      { timeoutMs: 60_000, label: 'ffmpeg-mp3' },
    );
    const convertResult = await convert.promise;
    expect(convertResult.exitCode).toBe(0);

    const mp3 = await readFile(mp3Path);
    expect(mp3.byteLength).toBeGreaterThan(500);
    // MP3/LAME files typically start with ID3 or an MPEG frame sync.
    const head = mp3.subarray(0, 3).toString('ascii');
    const hasId3 = head.startsWith('ID3');
    const hasFrameSync = mp3[0] === 0xff && (mp3[1] & 0xe0) === 0xe0;
    expect(hasId3 || hasFrameSync).toBe(true);

    await rmBestEffort(dir);
  });
});
