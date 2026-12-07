import { readFile } from 'node:fs/promises';
import type { MediaItem } from '../models/media.js';
import {
  defaultPopularCatalog,
  defaultRecommendedCatalog,
  parsePopularJson,
} from '../data/popular-catalog.js';
import type { DownloadPolicy } from './download-policy.js';

export type HomeFeed = {
  popular: MediaItem[];
  recommended: MediaItem[];
  /** Server does not own device history; always empty. Client fills locally. */
  recent: MediaItem[];
};

export type HomeServiceOptions = {
  downloadPolicy: DownloadPolicy;
  /** Optional absolute/relative path to a MediaItem[] JSON override. */
  popularJsonPath?: string;
};

/**
 * Home discovery feed (M4.7).
 * Popular comes from a curated/configurable catalog — not yt-dlp search.
 * Recommended is a deterministic fallback list; Flutter merges local history.
 */
export class HomeService {
  private readonly downloadPolicy: DownloadPolicy;
  private readonly popularJsonPath?: string;
  private cachedPopular: MediaItem[] | null = null;

  constructor(options: HomeServiceOptions) {
    this.downloadPolicy = options.downloadPolicy;
    this.popularJsonPath = options.popularJsonPath?.trim() || undefined;
  }

  async getHome(): Promise<HomeFeed> {
    const popular = await this.loadPopular();
    const recommended =
      popular.length > 0
        ? rotate(popular, Math.min(3, popular.length))
        : defaultRecommendedCatalog(this.downloadPolicy);

    return {
      popular,
      recommended,
      recent: [],
    };
  }

  private async loadPopular(): Promise<MediaItem[]> {
    if (this.cachedPopular) {
      return this.cachedPopular.map((item) => this.refreshPolicy(item));
    }

    if (this.popularJsonPath) {
      try {
        const text = await readFile(this.popularJsonPath, 'utf8');
        const parsed = parsePopularJson(JSON.parse(text), this.downloadPolicy);
        if (parsed) {
          this.cachedPopular = parsed;
          return parsed;
        }
      } catch {
        // Fall through to built-in curated catalog.
      }
    }

    const popular = defaultPopularCatalog(this.downloadPolicy);
    this.cachedPopular = popular;
    return popular;
  }

  private refreshPolicy(item: MediaItem): MediaItem {
    return {
      ...item,
      download: {
        allowed: this.downloadPolicy.isAllowed(item.id),
        reason: this.downloadPolicy.reasonFor(item.id),
      },
    };
  }
}

function rotate(items: MediaItem[], offset: number): MediaItem[] {
  if (items.length === 0) return [];
  const shift = ((offset % items.length) + items.length) % items.length;
  return [...items.slice(shift), ...items.slice(0, shift)];
}
