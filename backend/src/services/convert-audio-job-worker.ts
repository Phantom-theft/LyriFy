import { access } from 'node:fs/promises';
import { ApiError, conversionFailed, extractionFailed } from '../errors.js';
import type { AudioJobService } from './audio-job-service.js';
import type { DownloadPolicy } from './download-policy.js';
import type { FfmpegClient } from './ffmpeg-client.js';
import type { TempAudioStorage } from './temp-audio-storage.js';
import type { YtDlpClient } from './yt-dlp-client.js';

export type ConvertAudioJobWorkerOptions = {
  ytDlp: YtDlpClient;
  ffmpeg: FfmpegClient;
  storage: TempAudioStorage;
  downloadPolicy: DownloadPolicy;
};

/**
 * M3.4–M3.5 worker: extract authorized audio via yt-dlp, convert with FFmpeg
 * to a private local MP3, then mint a short-lived signed download URL.
 */
export class ConvertAudioJobWorker {
  private readonly ytDlp: YtDlpClient;
  private readonly ffmpeg: FfmpegClient;
  private readonly storage: TempAudioStorage;
  private readonly downloadPolicy: DownloadPolicy;

  constructor(options: ConvertAudioJobWorkerOptions) {
    this.ytDlp = options.ytDlp;
    this.ffmpeg = options.ffmpeg;
    this.storage = options.storage;
    this.downloadPolicy = options.downloadPolicy;
  }

  async run(jobId: string, jobs: AudioJobService): Promise<void> {
    const job = jobs.getJobRecord(jobId);
    if (!job) return;

    if (job.cancelRequested || job.status === 'cancelled') {
      await this.cleanup(jobId, jobs);
      jobs.markCancelled(jobId);
      return;
    }

    if (job.status === 'failed' || job.stage !== 'awaiting_conversion') {
      return;
    }

    // Defense in depth — never convert media rejected by policy.
    if (!this.downloadPolicy.isAllowed(job.mediaId)) {
      jobs.transition(jobId, {
        status: 'failed',
        stage: 'converting',
        progress: 0,
        error: 'This media is not available for download.',
        result: null,
      });
      await this.cleanup(jobId, jobs);
      return;
    }

    jobs.transition(jobId, {
      status: 'processing',
      stage: 'converting',
      progress: 0.6,
      error: null,
    });

    let workDir: string | undefined;
    let mp3Path: string | undefined;

    try {
      this.ffmpeg.assertAvailable();
      const dirs = await this.storage.ensureJobDirs(jobId);
      workDir = dirs.workDir;
      mp3Path = dirs.mp3Path;

      if (jobs.isCancelRequested(jobId)) {
        await this.cleanup(jobId, jobs);
        jobs.markCancelled(jobId);
        return;
      }

      jobs.transition(jobId, { progress: 0.7 });

      const download = this.ytDlp.downloadAudioSource(
        job.mediaId,
        workDir,
        (handle) => jobs.registerProcess(jobId, handle),
      );

      let sourcePath: string;
      try {
        sourcePath = await download.findOutput();
      } finally {
        jobs.unregisterProcess(jobId);
      }

      if (jobs.isCancelRequested(jobId)) {
        await this.cleanup(jobId, jobs);
        jobs.markCancelled(jobId);
        return;
      }

      jobs.transition(jobId, { progress: 0.85 });

      try {
        await this.ffmpeg.convertToMp3AndWait(sourcePath, mp3Path, (handle) =>
          jobs.registerProcess(jobId, handle),
        );
      } finally {
        jobs.unregisterProcess(jobId);
      }

      if (jobs.isCancelRequested(jobId)) {
        await this.cleanup(jobId, jobs);
        jobs.markCancelled(jobId);
        return;
      }

      await access(mp3Path);
      const byteSize = await this.storage.fileSize(mp3Path);

      jobs.setLocalMp3(jobId, {
        localMp3Path: mp3Path,
        byteSize,
      });

      jobs.transition(jobId, {
        status: 'processing',
        stage: 'completed',
        progress: 1,
        error: null,
        result: null,
      });

      // M3.5 — private artifact → short-lived signed URL (status ready).
      if (jobs.isCancelRequested(jobId)) {
        await this.cleanup(jobId, jobs);
        jobs.markCancelled(jobId);
        return;
      }

      jobs.publishSignedResult(jobId);
    } catch (error) {
      if (jobs.isCancelRequested(jobId)) {
        await this.cleanup(jobId, jobs);
        jobs.markCancelled(jobId);
        return;
      }

      const code =
        error && typeof error === 'object' && 'code' in error
          ? String((error as { code?: string }).code)
          : '';
      if (code === 'ECANCELED') {
        await this.cleanup(jobId, jobs);
        jobs.markCancelled(jobId);
        return;
      }

      await this.cleanup(jobId, jobs);

      let message = 'Audio conversion failed.';
      if (error instanceof ApiError) {
        if (error.code === 'extraction_failed') {
          message = extractionFailed().message;
        } else if (error.code === 'conversion_failed') {
          message = conversionFailed().message;
        } else if (error.code === 'upstream') {
          message = error.message;
        } else if (error.code === 'not_found') {
          message = 'Media not found.';
        } else {
          message = error.message;
        }
      }

      jobs.transition(jobId, {
        status: 'failed',
        stage: 'converting',
        progress: 0,
        error: message,
        result: null,
      });
    }
  }

  private async cleanup(jobId: string, jobs: AudioJobService): Promise<void> {
    jobs.killProcesses(jobId);
    try {
      await this.storage.removeJob(jobId);
    } catch {
      // best-effort
    }
    jobs.clearLocalMp3(jobId);
  }
}
