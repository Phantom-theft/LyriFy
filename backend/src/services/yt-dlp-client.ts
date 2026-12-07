import { readdir } from 'node:fs/promises';
import { join } from 'node:path';
import { extractionFailed, notFound, upstream } from '../errors.js';
import {
  defaultProcessRunner,
  type ProcessHandle,
  type ProcessRunner,
} from './process-runner.js';
import {
  defaultYtDlpRunner,
  type YtDlpRunner,
  type YtDlpRunResult,
} from './yt-dlp-runner.js';

/** Raw fields we care about from yt-dlp `--dump-json` output. */
export type YtDlpRawEntry = {
  id?: string;
  title?: string;
  uploader?: string;
  channel?: string;
  channel_id?: string;
  duration?: number | null;
  thumbnail?: string;
  thumbnails?: Array<{ url?: string }>;
  extractor?: string;
  extractor_key?: string;
  webpage_url?: string;
  ie_key?: string;
};

export type YtDlpClientOptions = {
  executable: string;
  timeoutMs: number;
  runner?: YtDlpRunner;
  /** Optional process runner used for audio downloads (cancellable). */
  downloadRunner?: ProcessRunner;
  downloadTimeoutMs?: number;
};

/**
 * yt-dlp CLI wrapper.
 * - search/getInfo: metadata only (--skip-download)
 * - downloadAudioSource: allowlisted jobs only (M3.4), writes into a private work dir
 */
export class YtDlpClient {
  private readonly executable: string;
  private readonly timeoutMs: number;
  private readonly runner: YtDlpRunner;
  private readonly downloadRunner: ProcessRunner;
  private readonly downloadTimeoutMs: number;

  constructor(options: YtDlpClientOptions) {
    this.executable = options.executable;
    this.timeoutMs = options.timeoutMs;
    this.runner = options.runner ?? defaultYtDlpRunner;
    this.downloadRunner = options.downloadRunner ?? defaultProcessRunner;
    this.downloadTimeoutMs = options.downloadTimeoutMs ?? 300_000;
  }

  async search(query: string, limit: number): Promise<YtDlpRawEntry[]> {
    const safeLimit = Math.min(Math.max(limit, 1), 50);
    const target = `ytsearch${safeLimit}:${query}`;
    const result = await this.run([
      target,
      '--dump-json',
      '--flat-playlist',
      '--skip-download',
      '--no-warnings',
      '--no-playlist',
    ]);

    return parseNdjson(result.stdout);
  }

  async getInfo(mediaId: string): Promise<YtDlpRawEntry> {
    const id = mediaId.trim();
    if (!id) {
      throw notFound();
    }

    const target = mediaUrl(id);
    const result = await this.run([
      target,
      '--dump-json',
      '--skip-download',
      '--no-warnings',
      '--no-playlist',
    ]);

    const entries = parseNdjson(result.stdout);
    const entry = entries[0];
    if (!entry?.id) {
      throw notFound('Media not found.');
    }
    return entry;
  }

  /**
   * Download best audio stream into `workDir` (private). Returns the source file path.
   * Does not produce MP3 — FFmpeg handles conversion in M3.4.
   */
  downloadAudioSource(
    mediaId: string,
    workDir: string,
    onStarted?: (handle: ProcessHandle) => void,
  ): {
    handle: ProcessHandle;
    findOutput: () => Promise<string>;
  } {
    const outputTemplate = join(workDir, 'source.%(ext)s');
    const handle = this.downloadRunner(
      this.executable,
      [
        mediaUrl(mediaId),
        '-f',
        'bestaudio/best',
        '-o',
        outputTemplate,
        '--no-playlist',
        '--no-warnings',
        '--newline',
      ],
      { timeoutMs: this.downloadTimeoutMs, label: 'yt-dlp-download' },
    );
    onStarted?.(handle);

    return {
      handle,
      findOutput: async () => {
        let result: YtDlpRunResult;
        try {
          result = await handle.promise;
        } catch (error) {
          const code =
            error && typeof error === 'object' && 'code' in error
              ? String((error as { code?: string }).code)
              : '';
          if (code === 'ENOENT') {
            throw upstream('Media search worker is unavailable.');
          }
          if (code === 'ECANCELED') {
            throw error;
          }
          throw extractionFailed('Audio extraction failed.');
        }

        if (result.exitCode !== 0) {
          if (/not available|unavailable|private|removed/i.test(result.stderr)) {
            throw notFound('Media not found.');
          }
          throw extractionFailed('Audio extraction failed.');
        }

        const files = await readdir(workDir);
        const source = files.find(
          (name) => name.startsWith('source.') && !name.endsWith('.part'),
        );
        if (!source) {
          throw extractionFailed('Audio extraction failed.');
        }
        return join(workDir, source);
      },
    };
  }

  private async run(args: readonly string[]): Promise<YtDlpRunResult> {
    let result: YtDlpRunResult;
    try {
      result = await this.runner(this.executable, args, {
        timeoutMs: this.timeoutMs,
      });
    } catch (error) {
      throw error;
    }

    if (result.exitCode !== 0) {
      if (/not available|unavailable|private|removed/i.test(result.stderr)) {
        throw notFound('Media not found.');
      }
      throw upstream('Media search worker failed.');
    }

    return result;
  }
}

function mediaUrl(id: string): string {
  if (/^https?:\/\//i.test(id)) return id;
  return `https://www.youtube.com/watch?v=${id}`;
}

export function parseNdjson(stdout: string): YtDlpRawEntry[] {
  const lines = stdout
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line.length > 0);

  const entries: YtDlpRawEntry[] = [];
  for (const line of lines) {
    try {
      const parsed = JSON.parse(line) as YtDlpRawEntry;
      if (parsed && typeof parsed === 'object') {
        entries.push(parsed);
      }
    } catch {
      // Skip malformed lines from noisy CLI output.
    }
  }
  return entries;
}

export function pickThumbnail(entry: YtDlpRawEntry): string {
  if (entry.thumbnail && entry.thumbnail.trim()) {
    return entry.thumbnail.trim();
  }
  const thumbs = entry.thumbnails ?? [];
  for (let i = thumbs.length - 1; i >= 0; i -= 1) {
    const url = thumbs[i]?.url;
    if (url && url.trim()) return url.trim();
  }
  if (entry.id) {
    return `https://i.ytimg.com/vi/${entry.id}/hqdefault.jpg`;
  }
  return '';
}
