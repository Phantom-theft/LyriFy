import { randomUUID } from 'node:crypto';
import {
  forbidden,
  jobCancelled,
  jobNotFound,
  notDownloadable,
  notFound,
  unauthorized,
  validationError,
} from '../errors.js';
import type {
  AudioJob,
  AudioJobResult,
  AudioJobStage,
  AudioJobStatus,
} from '../models/audio-job.js';
import type { AudioArtifactStore } from './audio-artifact-store.js';
import type { DownloadPolicy } from './download-policy.js';
import type { ProcessHandle } from './process-runner.js';
import type { SignedDownloadService } from './signed-download.js';
import type { TempAudioStorage } from './temp-audio-storage.js';

export type AudioJobRecord = AudioJob & {
  cancelRequested: boolean;
  format: 'mp3';
  /** Private local MP3 path — never returned in public API. */
  localMp3Path?: string | null;
  localMp3Bytes?: number | null;
  /** Unix seconds when the current signed URL expires (cleanup). */
  downloadExpiresUnix?: number | null;
};

export type AudioJobWorker = {
  run(jobId: string, jobs: AudioJobService): Promise<void>;
};

export type AudioJobServiceOptions = {
  downloadPolicy: DownloadPolicy;
  worker?: AudioJobWorker | null;
  storage?: TempAudioStorage | null;
  artifacts?: AudioArtifactStore | null;
  signer?: SignedDownloadService | null;
  /** When false, createJob only enqueues (tests). Default true. */
  autoStartWorker?: boolean;
};

type TransitionPatch = {
  status?: AudioJobStatus;
  stage?: AudioJobStage;
  progress?: number;
  error?: string | null;
  result?: AudioJob['result'];
};

const TERMINAL: ReadonlySet<AudioJobStatus> = new Set([
  'ready',
  'failed',
  'cancelled',
]);

/** Fail queued/processing jobs older than this (defense against stuck workers). */
const STUCK_JOB_MAX_AGE_MS = 25 * 60 * 1000;

/**
 * Authorized audio extraction jobs (in-memory).
 *
 * Auth + DownloadPolicy gate → prepare → FFmpeg → signed download URL (ready).
 */
export class AudioJobService {
  private readonly jobs = new Map<string, AudioJobRecord>();
  private readonly workers = new Map<string, Promise<void>>();
  private readonly processes = new Map<string, ProcessHandle>();
  private readonly downloadPolicy: DownloadPolicy;
  private readonly worker: AudioJobWorker | null;
  private readonly storage: TempAudioStorage | null;
  private readonly artifacts: AudioArtifactStore | null;
  private readonly signer: SignedDownloadService | null;
  private readonly autoStartWorker: boolean;

  constructor(options: AudioJobServiceOptions) {
    this.downloadPolicy = options.downloadPolicy;
    this.worker = options.worker ?? null;
    this.storage = options.storage ?? null;
    this.artifacts = options.artifacts ?? null;
    this.signer = options.signer ?? null;
    this.autoStartWorker = options.autoStartWorker ?? true;
  }

  async createJob(mediaId: string, format: 'mp3' = 'mp3'): Promise<AudioJob> {
    const id = mediaId.trim();
    if (!id) {
      throw validationError('Media id is required.');
    }

    if (!this.downloadPolicy.isAllowed(id)) {
      throw notDownloadable(
        'This media is not available for download.',
        this.downloadPolicy.reasonFor(id),
      );
    }

    // Opportunistic cleanup of expired ready artifacts.
    void this.cleanupExpiredArtifacts();

    const now = new Date().toISOString();
    const jobId = `job_${randomUUID()}`;
    const record: AudioJobRecord = {
      jobId,
      mediaId: id,
      status: 'queued',
      progress: 0,
      error: null,
      result: null,
      createdAt: now,
      updatedAt: now,
      stage: 'created',
      cancelRequested: false,
      format,
      localMp3Path: null,
      localMp3Bytes: null,
      downloadExpiresUnix: null,
    };

    this.jobs.set(jobId, record);

    if (this.autoStartWorker && this.worker) {
      this.startWorker(jobId);
    }

    return this.toPublic(record);
  }

  async getJob(jobId: string): Promise<AudioJob> {
    const job = this.jobs.get(jobId);
    if (!job) {
      throw jobNotFound();
    }
    return this.toPublic(job);
  }

  async cancelJob(jobId: string): Promise<AudioJob> {
    const job = this.jobs.get(jobId);
    if (!job) {
      throw jobNotFound();
    }

    if (TERMINAL.has(job.status) && job.status !== 'cancelled') {
      throw jobCancelled(`Cannot cancel a job in '${job.status}' state.`);
    }

    if (job.status === 'cancelled') {
      return this.toPublic(job);
    }

    // Completed local conversion (pre-ready) or ready: not cancellable.
    if (job.stage === 'completed' || job.stage === 'done' || job.stage === 'uploading') {
      throw jobCancelled(`Cannot cancel a job in '${job.stage}' state.`);
    }

    job.cancelRequested = true;
    this.killProcesses(jobId);

    if (job.status === 'queued' || job.status === 'processing') {
      return this.markCancelled(jobId);
    }

    return this.toPublic(job);
  }

  startWorker(jobId: string): Promise<void> {
    const existing = this.workers.get(jobId);
    if (existing) return existing;

    const worker = this.worker;
    if (!worker) {
      return Promise.resolve();
    }

    const run = worker
      .run(jobId, this)
      .catch(() => {
        const job = this.jobs.get(jobId);
        if (!job || TERMINAL.has(job.status)) return;
        if (job.cancelRequested) {
          this.markCancelled(jobId);
          return;
        }
        this.killProcesses(jobId);
        try {
          this.transition(jobId, {
            status: 'failed',
            progress: 0,
            error: 'Audio processing failed.',
            result: null,
          });
        } catch {
          // ignore transition races
        }
      })
      .finally(() => {
        this.workers.delete(jobId);
        this.unregisterProcess(jobId);
      });
    this.workers.set(jobId, run);
    return run;
  }

  async waitForWorker(jobId: string): Promise<void> {
    const run = this.workers.get(jobId);
    if (run) await run;
  }

  getJobRecord(jobId: string): AudioJobRecord | undefined {
    return this.jobs.get(jobId);
  }

  /** Test/internal: local MP3 path (never sent to clients). */
  getLocalMp3Path(jobId: string): string | null {
    return this.jobs.get(jobId)?.localMp3Path ?? null;
  }

  isCancelRequested(jobId: string): boolean {
    return this.jobs.get(jobId)?.cancelRequested === true;
  }

  registerProcess(jobId: string, handle: ProcessHandle): void {
    this.killProcesses(jobId);
    this.processes.set(jobId, handle);
    if (this.isCancelRequested(jobId)) {
      this.killProcesses(jobId);
    }
  }

  unregisterProcess(jobId: string): void {
    this.processes.delete(jobId);
  }

  killProcesses(jobId: string): void {
    const handle = this.processes.get(jobId);
    if (!handle) return;
    try {
      handle.kill('SIGTERM');
    } catch {
      // ignore
    }
    this.processes.delete(jobId);
  }

  setLocalMp3(
    jobId: string,
    info: { localMp3Path: string; byteSize: number },
  ): void {
    const job = this.jobs.get(jobId);
    if (!job) return;
    job.localMp3Path = info.localMp3Path;
    job.localMp3Bytes = info.byteSize;
    job.updatedAt = new Date().toISOString();
  }

  clearLocalMp3(jobId: string): void {
    const job = this.jobs.get(jobId);
    if (!job) return;
    job.localMp3Path = null;
    job.localMp3Bytes = null;
    job.downloadExpiresUnix = null;
  }

  /**
   * M3.5: mint a short-lived signed URL and mark the job ready.
   * Requires a private local MP3 already produced by M3.4.
   */
  publishSignedResult(jobId: string): AudioJob {
    const job = this.jobs.get(jobId);
    if (!job) {
      throw jobNotFound();
    }

    if (!this.artifacts || !this.signer) {
      throw validationError('Signed download is not configured.');
    }

    if (job.cancelRequested || job.status === 'cancelled') {
      throw jobCancelled();
    }

    if (job.stage !== 'completed' && job.stage !== 'uploading') {
      throw forbidden('Audio is not ready for download.');
    }

    if (!job.localMp3Path || job.localMp3Bytes == null) {
      throw notFound('Audio artifact is missing.');
    }

    // Defense in depth — never publish for media that policy rejects.
    if (!this.downloadPolicy.isAllowed(job.mediaId)) {
      throw notDownloadable(
        'This media is not available for download.',
        this.downloadPolicy.reasonFor(job.mediaId),
      );
    }

    this.transition(jobId, {
      status: 'processing',
      stage: 'uploading',
      progress: 1,
      error: null,
    });

    const fileName = `${sanitizeFileName(job.mediaId)}.mp3`;
    const result = this.artifacts.createSignedDownloadUrl(jobId, {
      fileName,
      byteSize: job.localMp3Bytes,
      contentType: 'audio/mpeg',
    });

    const expiresUnix = Math.floor(
      new Date(result.expiresAt).getTime() / 1000,
    );
    job.downloadExpiresUnix = expiresUnix;
    job.result = result;

    return this.transition(jobId, {
      status: 'ready',
      stage: 'done',
      progress: 1,
      error: null,
      result,
    });
  }

  /**
   * Authorize + load bytes for a signed download request.
   * Path is always resolved server-side from jobId — never from the URL.
   */
  async openSignedDownload(query: {
    jobId?: string;
    expires?: string;
    sig?: string;
  }): Promise<{
    jobId: string;
    buffer: Buffer;
    fileName: string;
    contentType: string;
    byteSize: number;
    localPath: string | null;
  }> {
    if (!this.signer || !this.artifacts) {
      throw unauthorized('Invalid download URL.');
    }

    const verified = this.signer.verify(query);
    const job = this.jobs.get(verified.jobId);
    if (!job) {
      throw jobNotFound();
    }

    if (job.status !== 'ready' || !job.result) {
      throw forbidden('Audio is not available for download.');
    }

    if (!this.downloadPolicy.isAllowed(job.mediaId)) {
      throw notDownloadable(
        'This media is not available for download.',
        this.downloadPolicy.reasonFor(job.mediaId),
      );
    }

    // Ensure the signed URL still refers to this job's current artifact window.
    if (
      job.downloadExpiresUnix != null &&
      verified.expiresUnix > job.downloadExpiresUnix
    ) {
      throw unauthorized('Invalid download URL.');
    }

    const exists = await this.artifacts.exists(verified.jobId);
    if (!exists) {
      throw notFound('Audio artifact is missing.');
    }

    const buffer = await this.artifacts.get(verified.jobId);
    const result: AudioJobResult = job.result;

    return {
      jobId: verified.jobId,
      buffer,
      fileName: result.fileName,
      contentType: result.contentType,
      byteSize: result.byteSize || buffer.byteLength,
      localPath: job.localMp3Path ?? this.artifacts.localPath(verified.jobId),
    };
  }

  /**
   * Remove local artifacts whose signed URL lifetime has elapsed.
   * Does not delete files while the current signed URL is still valid.
   */
  async cleanupExpiredArtifacts(nowMs: number = Date.now()): Promise<number> {
    const nowUnix = Math.floor(nowMs / 1000);
    let cleaned = 0;

    for (const job of this.jobs.values()) {
      // Mark long-running non-terminal jobs as failed so clients are not stuck.
      if (
        (job.status === 'queued' || job.status === 'processing') &&
        Date.parse(job.createdAt) > 0 &&
        nowMs - Date.parse(job.createdAt) > STUCK_JOB_MAX_AGE_MS
      ) {
        this.killProcesses(job.jobId);
        try {
          if (this.artifacts) {
            await this.artifacts.delete(job.jobId);
          } else if (this.storage) {
            await this.storage.removeJob(job.jobId);
          }
        } catch {
          // best-effort
        }
        this.clearLocalMp3(job.jobId);
        job.status = 'failed';
        job.error = 'Audio processing timed out.';
        job.result = null;
        job.progress = 0;
        job.updatedAt = new Date().toISOString();
        cleaned += 1;
        continue;
      }

      if (job.downloadExpiresUnix == null) continue;
      if (job.downloadExpiresUnix >= nowUnix) continue;

      try {
        if (this.artifacts) {
          await this.artifacts.delete(job.jobId);
        } else if (this.storage) {
          await this.storage.removeJob(job.jobId);
        }
      } catch {
        // best-effort
      }

      this.clearLocalMp3(job.jobId);
      if (job.status === 'ready') {
        job.result = null;
        job.error = 'Download expired.';
        job.updatedAt = new Date().toISOString();
      }
      cleaned += 1;
    }

    return cleaned;
  }

  transition(jobId: string, patch: TransitionPatch): AudioJob {
    const job = this.jobs.get(jobId);
    if (!job) {
      throw jobNotFound();
    }

    if (TERMINAL.has(job.status) && patch.status && patch.status !== job.status) {
      throw validationError(
        `Invalid transition from '${job.status}' to '${patch.status}'.`,
      );
    }

    if (job.cancelRequested && patch.status === 'processing') {
      return this.markCancelled(jobId);
    }

    if (patch.status !== undefined) job.status = patch.status;
    if (patch.stage !== undefined) job.stage = patch.stage;
    if (patch.progress !== undefined) {
      job.progress = Math.min(1, Math.max(0, patch.progress));
    }
    if (patch.error !== undefined) job.error = patch.error;
    if (patch.result !== undefined) job.result = patch.result;
    job.updatedAt = new Date().toISOString();

    return this.toPublic(job);
  }

  markCancelled(jobId: string): AudioJob {
    const job = this.jobs.get(jobId);
    if (!job) {
      throw jobNotFound();
    }

    this.killProcesses(jobId);
    void this.artifacts?.delete(jobId).catch(() => undefined);
    void this.storage?.removeJob(jobId).catch(() => undefined);
    this.clearLocalMp3(jobId);

    job.status = 'cancelled';
    job.stage = job.stage ?? 'created';
    job.progress = 0;
    job.error = 'Cancelled';
    job.result = null;
    job.cancelRequested = true;
    job.updatedAt = new Date().toISOString();
    return this.toPublic(job);
  }

  putJobForTests(
    job: AudioJob & {
      cancelRequested?: boolean;
      format?: 'mp3';
      localMp3Path?: string | null;
      localMp3Bytes?: number | null;
      downloadExpiresUnix?: number | null;
    },
  ): void {
    this.jobs.set(job.jobId, {
      ...job,
      progress: job.progress ?? 0,
      error: job.error ?? null,
      result: job.result ?? null,
      createdAt: job.createdAt ?? new Date().toISOString(),
      updatedAt: job.updatedAt ?? new Date().toISOString(),
      stage: job.stage ?? 'created',
      cancelRequested: job.cancelRequested ?? false,
      format: job.format ?? 'mp3',
      localMp3Path: job.localMp3Path ?? null,
      localMp3Bytes: job.localMp3Bytes ?? null,
      downloadExpiresUnix: job.downloadExpiresUnix ?? null,
    });
  }

  private toPublic(job: AudioJobRecord): AudioJob {
    // Never expose local filesystem paths or private artifact locations.
    return {
      jobId: job.jobId,
      mediaId: job.mediaId,
      status: job.status,
      progress: job.progress,
      error: job.error,
      result: job.result,
      createdAt: job.createdAt,
      updatedAt: job.updatedAt,
      stage: job.stage,
    };
  }
}

function sanitizeFileName(name: string): string {
  const cleaned = name.replace(/[^\w.\-]+/g, '_').slice(0, 80);
  return cleaned.length > 0 ? cleaned : 'audio';
}
