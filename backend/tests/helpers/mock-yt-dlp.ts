import { ApiError } from '../../src/errors.js';
import type { YtDlpRunner, YtDlpRunResult } from '../../src/services/yt-dlp-runner.js';

export const SAMPLE_SEARCH_ENTRY = {
  id: 'dQw4w9WgXcQ',
  title: 'Never Gonna Give You Up',
  uploader: 'Rick Astley',
  channel: 'Rick Astley',
  duration: 213,
  thumbnail: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
  extractor_key: 'Youtube',
};

export const SAMPLE_META_ENTRY = {
  ...SAMPLE_SEARCH_ENTRY,
  webpage_url: 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
};

export type MockYtDlpBehavior = {
  searchStdout?: string;
  infoStdout?: string;
  exitCode?: number;
  stderr?: string;
  throwError?: ApiError;
  delayMs?: number;
};

export function createMockYtDlpRunner(
  behavior: MockYtDlpBehavior = {},
): YtDlpRunner {
  return async (_executable, args) => {
    if (behavior.throwError) {
      throw behavior.throwError;
    }

    if (behavior.delayMs && behavior.delayMs > 0) {
      await new Promise((resolve) => setTimeout(resolve, behavior.delayMs));
    }

    const isSearch = args.some((arg) => arg.startsWith('ytsearch'));
    const stdout = isSearch
      ? (behavior.searchStdout ?? `${JSON.stringify(SAMPLE_SEARCH_ENTRY)}\n`)
      : (behavior.infoStdout ?? `${JSON.stringify(SAMPLE_META_ENTRY)}\n`);

    const result: YtDlpRunResult = {
      stdout,
      stderr: behavior.stderr ?? '',
      exitCode: behavior.exitCode ?? 0,
    };
    return result;
  };
}
