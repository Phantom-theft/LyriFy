import type { AudioJobService } from './audio-job-service.js';
import type { ConvertAudioJobWorker } from './convert-audio-job-worker.js';
import type { PrepareAudioJobWorker } from './audio-job-worker.js';

/**
 * Full authorized audio-job pipeline:
 * M3.3 prepare → M3.4 convert → M3.5 signed download URL (ready).
 */
export class AudioJobPipelineWorker {
  constructor(
    private readonly prepare: PrepareAudioJobWorker,
    private readonly convert: ConvertAudioJobWorker | null,
  ) {}

  async run(jobId: string, jobs: AudioJobService): Promise<void> {
    try {
      await this.prepare.run(jobId, jobs);

      const job = jobs.getJobRecord(jobId);
      if (!job) return;
      if (
        job.cancelRequested ||
        job.status === 'cancelled' ||
        job.status === 'failed'
      ) {
        return;
      }
      if (!this.convert) return;
      if (job.stage !== 'awaiting_conversion') return;

      await this.convert.run(jobId, jobs);
    } catch {
      // Never leave jobs permanently stuck in processing on unexpected throws.
      const job = jobs.getJobRecord(jobId);
      if (!job) return;
      if (
        job.status === 'ready' ||
        job.status === 'failed' ||
        job.status === 'cancelled'
      ) {
        return;
      }
      if (job.cancelRequested) {
        jobs.markCancelled(jobId);
        return;
      }
      jobs.killProcesses(jobId);
      jobs.transition(jobId, {
        status: 'failed',
        progress: 0,
        error: 'Audio processing failed.',
        result: null,
      });
    }
  }
}
