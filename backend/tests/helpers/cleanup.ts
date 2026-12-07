import { rm } from 'node:fs/promises';

/** Best-effort recursive delete (Windows may briefly lock job workdirs). */
export async function rmBestEffort(path: string): Promise<void> {
  try {
    await rm(path, { recursive: true, force: true });
  } catch {
    // ignore EPERM / ENOENT races after process kill
  }
}
