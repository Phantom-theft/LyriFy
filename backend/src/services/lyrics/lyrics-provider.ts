import type { LyricsDocument } from '../../models/lyrics.js';

export type LyricsLookupRequest = {
  mediaId: string;
  title?: string;
  artist?: string;
  /** Optional track duration in seconds (improves LRCLIB matching). */
  durationSeconds?: number | null;
};

/**
 * Pluggable lyrics source.
 * Implementations must not scrape providers in violation of their terms,
 * and must not use YouTube captions as a lyrics source.
 */
export interface LyricsProvider {
  readonly name: string;
  lookup(request: LyricsLookupRequest): Promise<LyricsDocument | null>;
}
