import { z } from 'zod';

/**
 * Lyrics domain models (M4.1).
 * Supports plain text lyrics and optional time-synced lines for later UI.
 */

export const SyncedLyricLineSchema = z.object({
  /** Start time in milliseconds from track start. */
  startMs: z.number().int().nonnegative(),
  /** Optional end time in milliseconds (exclusive). */
  endMs: z.number().int().nonnegative().nullable().optional(),
  text: z.string(),
});

export const LyricsSourceSchema = z.object({
  provider: z.string().min(1),
  /** Provider-specific work / track id when available. */
  externalId: z.string().nullable().optional(),
  /** Human-readable attribution, e.g. license notice. */
  attribution: z.string().nullable().optional(),
  /** True when lines include timing suitable for karaoke-style sync. */
  synced: z.boolean(),
});

export const LyricsDocumentSchema = z.object({
  mediaId: z.string().min(1),
  title: z.string(),
  artist: z.string(),
  /** Full plain lyrics (newline-separated). Always present when found. */
  plainText: z.string(),
  /** Time-synced lines when available; empty/omitted for plain-only. */
  syncedLines: z.array(SyncedLyricLineSchema).default([]),
  source: LyricsSourceSchema,
  language: z.string().nullable().optional(),
  fetchedAt: z.string().datetime().optional(),
});

export const LyricsLookupQuerySchema = z.object({
  title: z.string().min(1).optional(),
  artist: z.string().min(1).optional(),
});

export type SyncedLyricLine = z.infer<typeof SyncedLyricLineSchema>;
export type LyricsSource = z.infer<typeof LyricsSourceSchema>;
export type LyricsDocument = z.infer<typeof LyricsDocumentSchema>;
export type LyricsLookupQuery = z.infer<typeof LyricsLookupQuerySchema>;
