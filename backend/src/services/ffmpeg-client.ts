import { conversionFailed, upstream } from '../errors.js';
import { resolveExecutable } from './resolve-executable.js';
import {
  defaultProcessRunner,
  type ProcessHandle,
  type ProcessRunner,
} from './process-runner.js';

export type FfmpegClientOptions = {
  executable: string;
  timeoutMs?: number;
  runner?: ProcessRunner;
};

/**
 * FFmpeg wrapper for authorized MP3 conversion only.
 */
export class FfmpegClient {
  private readonly configuredExecutable: string;
  private readonly timeoutMs: number;
  private readonly runner: ProcessRunner;
  private readonly usesCustomRunner: boolean;
  private resolvedPath: string | null | undefined;

  constructor(options: FfmpegClientOptions) {
    this.configuredExecutable = options.executable;
    this.timeoutMs = options.timeoutMs ?? 180_000;
    this.usesCustomRunner = options.runner != null;
    this.runner = options.runner ?? defaultProcessRunner;
  }

  /** Returns absolute path when FFmpeg is discoverable. */
  detect(): string | null {
    if (this.usesCustomRunner) {
      return this.configuredExecutable;
    }
    if (this.resolvedPath !== undefined) return this.resolvedPath;
    this.resolvedPath = resolveExecutable(this.configuredExecutable);
    return this.resolvedPath;
  }

  assertAvailable(): string {
    const path = this.detect();
    if (!path) {
      throw upstream('Audio conversion worker is unavailable.');
    }
    return path;
  }

  /**
   * Convert any FFmpeg-readable audio/video input to MP3.
   * Returns a kill handle so jobs can cancel mid-conversion.
   */
  convertToMp3(inputPath: string, outputPath: string): ProcessHandle {
    const executable = this.assertAvailable();
    return this.runner(
      executable,
      [
        '-y',
        '-i',
        inputPath,
        '-vn',
        '-acodec',
        'libmp3lame',
        '-q:a',
        '2',
        outputPath,
      ],
      { timeoutMs: this.timeoutMs, label: 'ffmpeg' },
    );
  }

  async convertToMp3AndWait(
    inputPath: string,
    outputPath: string,
    onStarted?: (handle: ProcessHandle) => void,
  ): Promise<void> {
    const handle = this.convertToMp3(inputPath, outputPath);
    onStarted?.(handle);

    let result;
    try {
      result = await handle.promise;
    } catch (error) {
      const code =
        error && typeof error === 'object' && 'code' in error
          ? String((error as { code?: string }).code)
          : '';
      if (code === 'ENOENT') {
        throw upstream('Audio conversion worker is unavailable.');
      }
      if (code === 'ECANCELED') {
        throw error;
      }
      if (code === 'ETIMEDOUT') {
        throw conversionFailed('Audio conversion timed out.');
      }
      throw conversionFailed('Audio conversion failed.');
    }

    if (result.exitCode !== 0) {
      throw conversionFailed('Audio conversion failed.');
    }
  }
}
