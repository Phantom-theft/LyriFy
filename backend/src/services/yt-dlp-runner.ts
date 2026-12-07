import { spawn } from 'node:child_process';
import { upstream } from '../errors.js';
import { resolveExecutable } from './resolve-executable.js';

export type YtDlpRunResult = {
  stdout: string;
  stderr: string;
  exitCode: number | null;
};

export type YtDlpRunner = (
  executable: string,
  args: readonly string[],
  options: { timeoutMs: number },
) => Promise<YtDlpRunResult>;

/**
 * Safe CLI spawn: argument array only (never shell string concatenation).
 * Resolves the executable against a complete PATH (incl. Windows User PATH)
 * before spawning so winget installs remain discoverable.
 */
export const defaultYtDlpRunner: YtDlpRunner = (
  executable,
  args,
  { timeoutMs },
) => {
  return new Promise<YtDlpRunResult>((resolve, reject) => {
    const resolved = resolveExecutable(executable) ?? executable;

    if (resolved !== executable) {
      console.info(`[yt-dlp] resolved "${executable}" → absolute path`);
    }

    const child = spawn(resolved, [...args], {
      shell: false,
      windowsHide: true,
      stdio: ['ignore', 'pipe', 'pipe'],
    });

    let stdout = '';
    let stderr = '';
    let settled = false;
    let timedOut = false;

    const timer = setTimeout(() => {
      timedOut = true;
      child.kill('SIGTERM');
      // Force-kill if it ignores SIGTERM.
      setTimeout(() => {
        if (!settled) {
          child.kill('SIGKILL');
        }
      }, 2_000).unref();
    }, timeoutMs);

    child.stdout.setEncoding('utf8');
    child.stderr.setEncoding('utf8');
    child.stdout.on('data', (chunk: string) => {
      stdout += chunk;
    });
    child.stderr.on('data', (chunk: string) => {
      stderr += chunk;
    });

    child.on('error', (error) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);

      const code =
        'code' in error && typeof error.code === 'string' ? error.code : '';
      // Server-side only — never put filesystem paths in API responses.
      console.error('[yt-dlp] failed to start worker', {
        code: code || 'unknown',
        configured: executable,
        resolvedDifferently: resolved !== executable,
      });

      reject(
        upstream(
          code === 'ENOENT'
            ? 'Media search worker is unavailable.'
            : 'Media search worker failed to start.',
        ),
      );
    });

    child.on('close', (exitCode) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);

      if (timedOut) {
        reject(upstream('Media search timed out. Please try again.'));
        return;
      }

      resolve({ stdout, stderr, exitCode });
    });
  });
};
