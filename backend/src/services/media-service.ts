import { notFound, validationError } from '../errors.js';
import type { MediaItem, MediaPlaybackInfo } from '../models/media.js';
import type { DownloadPolicy } from './download-policy.js';
import { MemoryCache } from './memory-cache.js';
import { normalizeMediaItem } from './media-normalize.js';
import type { YtDlpClient } from './yt-dlp-client.js';

export type MediaServiceOptions = {
  downloadPolicy: DownloadPolicy;
  ytDlp: YtDlpClient;
  cacheTtlMs?: number;
};

/**
 * Media catalog / search service backed by yt-dlp metadata.
 * Download flags come from DownloadPolicy (authenticated by default).
 */
export class MediaService {
  private readonly downloadPolicy: DownloadPolicy;
  private readonly ytDlp: YtDlpClient;
  private readonly searchCache: MemoryCache<MediaItem[]>;
  private readonly mediaCache: MemoryCache<MediaItem>;

  constructor(options: MediaServiceOptions) {
    this.downloadPolicy = options.downloadPolicy;
    this.ytDlp = options.ytDlp;
    const ttl = options.cacheTtlMs ?? 120_000;
    this.searchCache = new MemoryCache<MediaItem[]>(ttl);
    this.mediaCache = new MemoryCache<MediaItem>(ttl);
  }

  async search(query: string, limit: number): Promise<MediaItem[]> {
    const q = query.trim();
    if (q.length < 2) {
      throw validationError('Query must be at least 2 characters.');
    }

    const cacheKey = `${q.toLowerCase()}::${limit}`;
    const cached = this.searchCache.get(cacheKey);
    if (cached) return cached;

    const raw = await this.ytDlp.search(q, limit);
    const items = raw
      .map((entry) => normalizeMediaItem(entry, this.downloadPolicy))
      .filter((item): item is MediaItem => item != null)
      .slice(0, limit);

    for (const item of items) {
      this.mediaCache.set(item.id, item);
    }
    this.searchCache.set(cacheKey, items);
    return items;
  }

  async getMedia(id: string): Promise<MediaItem> {
    const mediaId = id.trim();
    if (!mediaId) {
      throw notFound();
    }

    const cached = this.mediaCache.get(mediaId);
    if (cached) {
      // Refresh download policy in case config changed.
      return {
        ...cached,
        download: {
          allowed: this.downloadPolicy.isAllowed(mediaId),
          reason: this.downloadPolicy.reasonFor(mediaId),
        },
      };
    }

    const raw = await this.ytDlp.getInfo(mediaId);
    const item = normalizeMediaItem(raw, this.downloadPolicy);
    if (!item) {
      throw notFound();
    }

    this.mediaCache.set(item.id, item);
    return item;
  }

  async getPlayback(id: string): Promise<MediaPlaybackInfo> {
    const item = await this.getMedia(id);
    return item.playback;
  }

  downloadPolicyFor(mediaId: string): { allowed: boolean; reason: string } {
    const allowed = this.downloadPolicy.isAllowed(mediaId);
    return {
      allowed,
      reason: this.downloadPolicy.reasonFor(mediaId),
    };
  }
}
