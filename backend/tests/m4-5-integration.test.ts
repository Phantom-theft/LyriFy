import { createHmac } from 'node:crypto';
import { mkdir, writeFile } from 'node:fs/promises';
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
import type { LyricsDocument } from '../src/models/lyrics.js';
import type { LyricsProvider } from '../src/services/lyrics/lyrics-provider.js';
import { rmBestEffort } from './helpers/cleanup.js';
import {
  SAMPLE_META_ENTRY,
  createMockYtDlpRunner,
} from './helpers/mock-yt-dlp.js';

/**
 * M4.5 high-level integration (no live YouTube / LRCLIB network):
 * metadata → authenticated audio job → FFmpeg MP3 → signed URL →
 * download bytes → lyrics lookup with synced lines.
 */

const auth = { authorization: 'Bearer m45-integration-token' };
const SECRET = 'm45-signing-secret-value';
const MEDIA_ID = 'm45_integration_media';

const SYNCED_DOC: LyricsDocument = {
  mediaId: MEDIA_ID,
  title: 'Integration Track',
  artist: 'Integration Artist',
  plainText: "We're no strangers to love\nYou know the rules",
  syncedLines: [
    { startMs: 19320, endMs: 23210, text: "We're no strangers to love" },
    { startMs: 23210, endMs: 27620, text: 'You know the rules' },
  ],
  source: {
    provider: 'memory',
    externalId: 'm45',
    attribution: null,
    synced: true,
  },
};

class MemoryLyricsProvider implements LyricsProvider {
  readonly name = 'memory';
  async lookup(request: { mediaId: string }) {
    return request.mediaId === MEDIA_ID ? SYNCED_DOC : null;
  }
}

function isMp3(bytes: Buffer): boolean {
  if (bytes.byteLength < 4) return false;
  if (bytes.subarray(0, 3).toString('ascii').startsWith('ID3')) return true;
  return bytes[0] === 0xff && (bytes[1]! & 0xe0) === 0xe0;
}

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

describe('M4.5 integration: download + lyrics', () => {
  const ffmpegPath = resolveExecutable('ffmpeg');
  let app: FastifyInstance;
  let services: AppServices;
  let tempRoot: string;
  let wavBytes: Buffer;

  beforeAll(async () => {
    if (!ffmpegPath) return;

    tempRoot = join(process.cwd(), '.data', 'm45-integration');
    await rmBestEffort(tempRoot);
    await mkdir(tempRoot, { recursive: true });

    const wavPath = join(tempRoot, 'fixture-tone.wav');
    const gen = defaultProcessRunner(
      ffmpegPath,
      [
        '-y',
        '-f',
        'lavfi',
        '-i',
        'sine=frequency=440:duration=1',
        '-ac',
        '1',
        '-ar',
        '44100',
        wavPath,
      ],
      { timeoutMs: 30_000, label: 'm45-ffmpeg-gen' },
    );
    await gen.promise;
    wavBytes = await (await import('node:fs/promises')).readFile(wavPath);

    const meta = {
      ...SAMPLE_META_ENTRY,
      id: MEDIA_ID,
      title: 'Integration Track',
      uploader: 'Integration Artist',
    };

    services = createServices({
      config: loadConfig({
        ...process.env,
        NODE_ENV: 'test',
        DOWNLOAD_POLICY: 'authenticated',
        AUDIO_URL_SIGNING_SECRET: SECRET,
        PUBLIC_BASE_URL: 'http://127.0.0.1:8787',
        AUDIO_TEMP_DIR: tempRoot,
        AUDIO_DOWNLOAD_TTL_SECONDS: '900',
        LYRICS_PROVIDER: 'null',
      }),
      ytDlpRunner: createMockYtDlpRunner({
        infoStdout: `${JSON.stringify(meta)}\n`,
        searchStdout: `${JSON.stringify(meta)}\n`,
      }),
      downloadRunner: realWavDownloadRunner(wavBytes),
      autoStartWorker: true,
      enableConversion: true,
      lyricsProvider: new MemoryLyricsProvider(),
    });

    app = await buildApp(services);
    await app.ready();
  }, 60_000);

  afterAll(async () => {
    if (app) await app.close();
    if (tempRoot) await rmBestEffort(tempRoot);
  });

  it.skipIf(!ffmpegPath)(
    'search → job → signed MP3 → lyrics synced document',
    async () => {
      const search = await app.inject({
        method: 'GET',
        url: `/v1/search?q=${encodeURIComponent('Integration')}&limit=5`,
      });
      expect(search.statusCode).toBe(200);
      const items = search.json().items as Array<{ id: string; download: { allowed: boolean } }>;
      expect(items.some((i) => i.id === MEDIA_ID && i.download.allowed)).toBe(
        true,
      );

      const create = await app.inject({
        method: 'POST',
        url: `/v1/media/${MEDIA_ID}/audio-jobs`,
        headers: auth,
        payload: { format: 'mp3' },
      });
      expect(create.statusCode).toBe(200);
      const jobId = create.json().jobId as string;
      expect(jobId).toBeTruthy();

      await services.audioJobs.waitForWorker(jobId);
      const status = await app.inject({
        method: 'GET',
        url: `/v1/audio-jobs/${jobId}`,
        headers: auth,
      });
      expect(status.statusCode).toBe(200);
      expect(status.json().status).toBe('ready');
      const downloadUrl = status.json().result.downloadUrl as string;
      expect(downloadUrl).toContain('/v1/audio/download?');

      const dl = await app.inject({
        method: 'GET',
        url: downloadUrl.replace('http://127.0.0.1:8787', ''),
      });
      expect(dl.statusCode).toBe(200);
      expect(isMp3(Buffer.from(dl.rawPayload))).toBe(true);

      // Tampered signature rejected.
      const expires = Math.floor(Date.now() / 1000) + 900;
      const badSig = createHmac('sha256', SECRET)
        .update(`v1|${jobId}|${expires}`)
        .digest('hex')
        .replace(/.$/, (c) => (c === 'a' ? 'b' : 'a'));
      const tampered = await app.inject({
        method: 'GET',
        url: `/v1/audio/download?jobId=${jobId}&expires=${expires}&sig=${badSig}`,
      });
      expect(tampered.statusCode).toBeGreaterThanOrEqual(400);

      const lyrics = await app.inject({
        method: 'GET',
        url: `/v1/media/${MEDIA_ID}/lyrics`,
      });
      expect(lyrics.statusCode).toBe(200);
      const body = lyrics.json();
      expect(body.source.synced).toBe(true);
      expect(body.syncedLines.length).toBeGreaterThanOrEqual(2);
      expect(body.syncedLines[0].startMs).toBe(19320);
      expect(body.title).toBeTruthy();
      expect(JSON.stringify(body)).not.toMatch(/Api-Key|signing|secret/i);

      const missing = await app.inject({
        method: 'GET',
        url: '/v1/media/unknown_media_xyz/lyrics',
      });
      expect(missing.statusCode).toBe(404);
    },
    90_000,
  );
});
