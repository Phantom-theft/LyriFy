import { describe, expect, it } from 'vitest';
import { AudioJobService } from '../src/services/audio-job-service.js';
import { DownloadPolicy } from '../src/services/download-policy.js';

describe('M4.5 stuck job cleanup', () => {
  it('marks ancient processing jobs as failed during cleanup', async () => {
    const jobs = new AudioJobService({
      downloadPolicy: DownloadPolicy.fromConfig({
        downloadPolicy: 'authenticated',
        downloadAllowlist: [],
        downloadDenylist: [],
      } as never),
      autoStartWorker: false,
    });

    const old = new Date(Date.now() - 30 * 60 * 1000).toISOString();
    jobs.putJobForTests({
      jobId: 'job_stuck',
      mediaId: 'media_stuck',
      status: 'processing',
      progress: 0.4,
      error: null,
      result: null,
      createdAt: old,
      updatedAt: old,
      stage: 'converting',
      cancelRequested: false,
      format: 'mp3',
    });

    const cleaned = await jobs.cleanupExpiredArtifacts(Date.now());
    expect(cleaned).toBeGreaterThanOrEqual(1);

    const job = await jobs.getJob('job_stuck');
    expect(job.status).toBe('failed');
    expect(job.error).toMatch(/timed out/i);
  });
});
