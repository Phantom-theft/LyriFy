import type { AppConfig } from '../config.js';

/**
 * Explicit media-ID allowlist used when DOWNLOAD_POLICY=allowlist.
 * Prefer DownloadPolicy for authorization decisions.
 */
export class DownloadAllowlist {
  private readonly ids: ReadonlySet<string>;

  constructor(ids: readonly string[]) {
    this.ids = new Set(ids.map((id) => id.trim()).filter(Boolean));
  }

  static fromConfig(config: AppConfig): DownloadAllowlist {
    return new DownloadAllowlist(config.downloadAllowlist);
  }

  isAllowed(mediaId: string): boolean {
    return this.ids.has(mediaId);
  }

  reasonFor(mediaId: string): string {
    if (this.isAllowed(mediaId)) {
      return 'Authorized for offline MP3 extraction.';
    }
    return 'Media is not on the download allowlist.';
  }

  snapshot(): string[] {
    return [...this.ids].sort();
  }
}
