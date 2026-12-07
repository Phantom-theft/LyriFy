import { spawn, type ChildProcessWithoutNullStreams } from 'node:child_process';
import { resolveExecutable } from './resolve-executable.js';

export type ProcessRunResult = {
  stdout: string;
  stderr: string;
  exitCode: number | null;
};

export type ProcessHandle = {
  promise: Promise<ProcessRunResult>;
  kill: (signal?: NodeJS.Signals) => void;
  pid: number | undefined;
};

export type ProcessRunner = (
  executable: string,
  args: readonly string[],
  options: { timeoutMs: number; label?: string },
) => ProcessHandle;

/**
 * Safe cancellable spawn (argument array only, never shell concatenation).
 * Resolves bare executable names via User/Machine PATH on Windows.
 */
export const defaultProcessRunner: ProcessRunner = (
  executable,
  args,
  { timeoutMs, label = 'process' },
) => {
  const resolved = resolveExecutable(executable) ?? executable;
  if (resolved !== executable) {
    console.info(`[${label}] resolved "${executable}" → absolute path`);
  }

  let child: ChildProcessWithoutNullStreams;
  try {
    child = spawn(resolved, [...args], {
      shell: false,
      windowsHide: true,
      stdio: ['ignore', 'pipe', 'pipe'],
    });
  } catch (error) {
    const err = error instanceof Error ? error : new Error(String(error));
    return {
      pid: undefined,
      kill: () => undefined,
      promise: Promise.reject(err),
    };
  }

  let stdout = '';
  let stderr = '';
  let settled = false;
  let timedOut = false;
  let killed = false;

  const timer = setTimeout(() => {
    timedOut = true;
    killTree(child, 'SIGTERM');
    setTimeout(() => {
      if (!settled) killTree(child, 'SIGKILL');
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

  const promise = new Promise<ProcessRunResult>((resolve, reject) => {
    child.on('error', (error) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);
      reject(error);
    });

    child.on('close', (exitCode) => {
      if (settled) return;
      settled = true;
      clearTimeout(timer);

      if (timedOut) {
        const err = new Error(`${label} timed out`);
        (err as { code?: string }).code = 'ETIMEDOUT';
        reject(err);
        return;
      }

      if (killed && exitCode !== 0) {
        const err = new Error(`${label} cancelled`);
        (err as { code?: string }).code = 'ECANCELED';
        reject(err);
        return;
      }

      resolve({ stdout, stderr, exitCode });
    });
  });

  return {
    pid: child.pid,
    promise,
    kill: (signal: NodeJS.Signals = 'SIGTERM') => {
      killed = true;
      killTree(child, signal);
    },
  };
};

function killTree(
  child: ChildProcessWithoutNullStreams,
  signal: NodeJS.Signals,
): void {
  try {
    child.kill(signal);
  } catch {
    // ignore
  }
}
