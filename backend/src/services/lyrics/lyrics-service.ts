import { notFound, validationError } from '../../errors.js';
import type { LyricsDocument } from '../../models/lyrics.js';
import type { MediaService } from '../media-service.js';
import type { LyricsProvider } from './lyrics-provider.js';
import { NullLyricsProvider } from './null-lyrics-provider.js';

export type LyricsServiceOptions = {
  provider?: LyricsProvider;
  /** Used to resolve artist/title/duration from media id when query omits them. */
  mediaService?: MediaService;
  /** Global timing shift in ms (default 0). Does not alter LRC [offset:]. */
  timingOffsetMs?: number;
};

/**
 * Application lyrics facade. Resolves media metadata, then delegates to provider.
 * Lookup uses normalized title/artist; response keeps original display metadata.
 */
export class LyricsService {
  private readonly provider: LyricsProvider;
  private readonly mediaService: MediaService | null;
  private readonly timingOffsetMs: number;

  constructor(options: LyricsServiceOptions = {}) {
    this.provider = options.provider ?? new NullLyricsProvider();
    this.mediaService = options.mediaService ?? null;
    this.timingOffsetMs = options.timingOffsetMs ?? 0;
  }

  get providerName(): string {
    return this.provider.name;
  }

  async getForMedia(params: {
    mediaId: string;
    title?: string;
    artist?: string;
  }): Promise<LyricsDocument> {
    const mediaId = params.mediaId.trim();
    if (!mediaId) {
      throw validationError('Media id is required.');
    }

    let originalTitle = params.title?.trim() || '';
    let originalArtist = params.artist?.trim() || '';
    let durationSeconds: number | null | undefined;

    if ((!originalTitle || !originalArtist) && this.mediaService) {
      const media = await this.mediaService.getMedia(mediaId);
      originalTitle = originalTitle || media.title;
      originalArtist = originalArtist || media.artist;
      durationSeconds = media.durationSeconds ?? null;
    }

    // Pass original YouTube-style metadata; provider normalizes + tries variants.
    const doc = await this.provider.lookup({
      mediaId,
      title: originalTitle || undefined,
      artist: originalArtist || undefined,
      durationSeconds,
    });

    if (!doc || isEmptyDoc(doc)) {
      throw notFound('Lyrics not found.');
    }

    const syncedLines = applyTimingOffset(
      doc.syncedLines ?? [],
      this.timingOffsetMs,
    );

    return {
      ...doc,
      mediaId: doc.mediaId || mediaId,
      // Keep original media/query title & artist in the API response.
      title: originalTitle || doc.title,
      artist: originalArtist || doc.artist,
      syncedLines,
      source: {
        ...doc.source,
        synced: syncedLines.length > 0,
      },
      fetchedAt: doc.fetchedAt ?? new Date().toISOString(),
    };
  }
}

function applyTimingOffset<
  T extends { startMs: number; endMs?: number | null },
>(lines: T[], offsetMs: number): T[] {
  if (!offsetMs || lines.length === 0) return lines;
  return lines.map((line) => ({
    ...line,
    startMs: Math.max(0, line.startMs + offsetMs),
    endMs:
      line.endMs == null ? line.endMs : Math.max(0, line.endMs + offsetMs),
  }));
}

function isEmptyDoc(doc: LyricsDocument): boolean {
  const plain = (doc.plainText ?? '').trim();
  const synced = doc.syncedLines ?? [];
  return !plain && synced.length === 0;
}
