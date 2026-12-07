import { ApiError } from '../errors.js';
import type { AudioJobService } from './audio-job-service.js';
import type { YtDlpClient } from './yt-dlp-client.js';

/**
 * M3.3 worker: validate allowlisted media and advance the job to
 * `awaiting_conversion`. Does NOT download audio or produce an MP3.
 * The pipeline worker continues into M3.4 conversion afterward.
 */
export class PrepareAudioJobWorker {
  constructor(private readonly ytDlp: YtDlpClient) {}

  async run(jobId: string, jobs: AudioJobService): Promise<void> {
    const job = jobs.getJobRecord(jobId);
    if (!job) return;

    if (job.cancelRequested || job.status === 'cancelled') {
      jobs.markCancelled(jobId);
      return;
    }

    jobs.transition(jobId, {
      status: 'processing',
      stage: 'validating',
      progress: 0.1,
      error: null,
    });

    if (jobs.isCancelRequested(jobId)) {
      jobs.markCancelled(jobId);
      return;
    }

    try {
      // Metadata-only validation via existing yt-dlp client (skip-download).
      await this.ytDlp.getInfo(job.mediaId);
    } catch (error) {
      if (jobs.isCancelRequested(jobId)) {
        jobs.markCancelled(jobId);
        return;
      }
      const message =
        error instanceof ApiError && error.code === 'not_found'
          ? 'Media not found.'
          : 'Audio preparation failed.';
      jobs.transition(jobId, {
        status: 'failed',
        stage: 'validating',
        progress: 0,
        error: message,
        result: null,
      });
      return;
    }

    if (jobs.isCancelRequested(jobId)) {
      jobs.markCancelled(jobId);
      return;
    }

    // Stop here for M3.3 — conversion/storage arrive in M3.4 / M3.5.
    // Status stays `processing` (not `ready`) and `result` stays null.
    jobs.transition(jobId, {
      status: 'processing',
      stage: 'awaiting_conversion',
      progress: 0.5,
      error: null,
      result: null,
    });
  }
}
