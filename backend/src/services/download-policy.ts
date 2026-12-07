import type { AppConfig } from '../config.js';
import { DownloadAllowlist } from './allowlist.js';

/**
 * Server-side download authorization.
 *
 * - `authenticated` (default): any signed-in user may request offline MP3 for
 *   well-formed media IDs that are not denylisted. No per-video .env editing.
 * - `allowlist`: legacy M3 test mode — only IDs in DOWNLOAD_ALLOWLIST (deny-by-default).
 *
 * Audio-job routes still require Bearer auth separately.
 */
export type DownloadPolicyMode = 'authenticated' | 'allowlist';

export class DownloadPolicy {
  private readonly mode: DownloadPolicyMode;
  private readonly allowlist: DownloadAllowlist;
  private readonly denylist: ReadonlySet<string>;

  constructor(options: {
    mode: DownloadPolicyMode;
    allowlist: DownloadAllowlist;
    denylist?: readonly string[];
  }) {
    this.mode = options.mode;
    this.allowlist = options.allowlist;
    this.denylist = new Set(
      (options.denylist ?? []).map((id) => id.trim()).filter(Boolean),
    );
  }

  static fromConfig(config: AppConfig): DownloadPolicy {
    return new DownloadPolicy({
      mode: config.downloadPolicy,
      allowlist: DownloadAllowlist.fromConfig(config),
      denylist: config.downloadDenylist,
    });
  }

  get policyMode(): DownloadPolicyMode {
    return this.mode;
  }

  isAllowed(mediaId: string): boolean {
    const id = mediaId.trim();
    if (!id || !isWellFormedMediaId(id)) {
      return false;
    }
    if (this.denylist.has(id)) {
      return false;
    }

    if (this.mode === 'allowlist') {
      return this.allowlist.isAllowed(id);
    }

    // authenticated mode — job routes still require Bearer separately.
    return true;
  }

  reasonFor(mediaId: string): string {
    const id = mediaId.trim();
    if (!id || !isWellFormedMediaId(id)) {
      return 'Media id is invalid.';
    }
    if (this.denylist.has(id)) {
      return 'This media is blocked for download.';
    }
    if (this.mode === 'allowlist') {
      return this.allowlist.reasonFor(id);
    }
    if (this.isAllowed(id)) {
      return 'Authorized for authenticated offline MP3 extraction.';
    }
    return 'This media is not available for download.';
  }
}

/** Reject path traversal / junk; accept typical YouTube and yt-dlp ids. */
export function isWellFormedMediaId(mediaId: string): boolean {
  return /^[A-Za-z0-9_-]{6,64}$/.test(mediaId.trim());
}
