import { constants } from 'node:fs';
import { access, readFile, writeFile } from 'node:fs/promises';
import type { AudioJobResult } from '../models/audio-job.js';
import type { SignedDownloadService } from './signed-download.js';
import type { TempAudioStorage } from './temp-audio-storage.js';

/**
 * Storage abstraction for authorized audio artifacts.
 * Local temp today; swappable for object storage later without rewriting AudioJobService.
 */
export interface AudioArtifactStore {
  put(jobId: string, data: Buffer): Promise<string>;
  get(jobId: string): Promise<Buffer>;
  delete(jobId: string): Promise<void>;
  exists(jobId: string): Promise<boolean>;
  /** Absolute local path for FFmpeg output — never expose to clients. */
  localPath(jobId: string): string;
  createSignedDownloadUrl(
    jobId: string,
    meta: { fileName: string; byteSize: number; contentType?: string },
  ): AudioJobResult;
}

/**
 * Local temporary implementation backed by TempAudioStorage + HMAC signed URLs.
 * Files live under AUDIO_TEMP_DIR and are never statically served.
 */
export class LocalAudioArtifactStore implements AudioArtifactStore {
  constructor(
    private readonly storage: TempAudioStorage,
    private readonly signer: SignedDownloadService,
  ) {}

  localPath(jobId: string): string {
    return this.storage.mp3Path(jobId);
  }

  async put(jobId: string, data: Buffer): Promise<string> {
    await this.storage.ensureJobDirs(jobId);
    const path = this.localPath(jobId);
    await writeFile(path, data);
    return path;
  }

  async get(jobId: string): Promise<Buffer> {
    return readFile(this.localPath(jobId));
  }

  async delete(jobId: string): Promise<void> {
    await this.storage.removeJob(jobId);
  }

  async exists(jobId: string): Promise<boolean> {
    try {
      await access(this.localPath(jobId), constants.R_OK);
      return true;
    } catch {
      return false;
    }
  }

  createSignedDownloadUrl(
    jobId: string,
    meta: { fileName: string; byteSize: number; contentType?: string },
  ): AudioJobResult {
    return this.signer.mint(jobId, meta);
  }
}
