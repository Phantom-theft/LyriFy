import { mkdir, rm, stat, writeFile } from 'node:fs/promises';
import { join } from 'node:path';

/**
 * Local-only temporary filesystem layout for authorized audio-job artifacts.
 * Never mount this directory as a static/public HTTP root — downloads go
 * through HMAC-signed routes (see LocalAudioArtifactStore).
 */
export class TempAudioStorage {
  constructor(private readonly rootDir: string) {}

  get root(): string {
    return this.rootDir;
  }

  jobDir(jobId: string): string {
    return join(this.rootDir, sanitize(jobId));
  }

  workDir(jobId: string): string {
    return join(this.jobDir(jobId), 'work');
  }

  mp3Path(jobId: string): string {
    return join(this.jobDir(jobId), `${sanitize(jobId)}.mp3`);
  }

  async ensureJobDirs(jobId: string): Promise<{ workDir: string; mp3Path: string }> {
    const workDir = this.workDir(jobId);
    await mkdir(workDir, { recursive: true });
    return { workDir, mp3Path: this.mp3Path(jobId) };
  }

  async removeJob(jobId: string): Promise<void> {
    try {
      await rm(this.jobDir(jobId), { recursive: true, force: true });
    } catch {
      // Windows may briefly lock workdirs after process kill — best-effort.
    }
  }

  async fileSize(filePath: string): Promise<number> {
    const info = await stat(filePath);
    return info.size;
  }

  /** Test helper — write a marker file under the job work dir. */
  async writeWorkFile(jobId: string, name: string, data: Buffer): Promise<string> {
    const { workDir } = await this.ensureJobDirs(jobId);
    const path = join(workDir, name);
    await writeFile(path, data);
    return path;
  }
}

function sanitize(jobId: string): string {
  return jobId.replace(/[^a-zA-Z0-9_-]/g, '_');
}
