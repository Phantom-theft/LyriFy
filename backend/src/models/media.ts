import { z } from 'zod';

/** Matches Flutter `MediaItem` / `HttpMediaRepository` JSON contract. */

export const PlaybackModeSchema = z.enum(['youtube_iframe', 'direct_url']);
export const SourceTypeSchema = z.enum(['youtube', 'hosted']);

export const MediaPlaybackInfoSchema = z.object({
  mode: PlaybackModeSchema,
  youtubeVideoId: z.string().nullable().optional(),
  streamUrl: z.string().nullable().optional(),
});

export const MediaDownloadInfoSchema = z.object({
  allowed: z.boolean(),
  reason: z.string().nullable().optional(),
});

export const MediaItemSchema = z.object({
  id: z.string().min(1),
  title: z.string(),
  artist: z.string(),
  thumbnailUrl: z.string(),
  sourceType: SourceTypeSchema,
  playback: MediaPlaybackInfoSchema,
  download: MediaDownloadInfoSchema,
  durationSeconds: z.number().int().nonnegative().nullable().optional(),
});

export const SearchResponseSchema = z.object({
  items: z.array(MediaItemSchema),
});

export type MediaPlaybackInfo = z.infer<typeof MediaPlaybackInfoSchema>;
export type MediaDownloadInfo = z.infer<typeof MediaDownloadInfoSchema>;
export type MediaItem = z.infer<typeof MediaItemSchema>;
export type SearchResponse = z.infer<typeof SearchResponseSchema>;

export const SearchQuerySchema = z.object({
  q: z
    .string()
    .trim()
    .min(2, 'Query must be at least 2 characters.'),
  limit: z.coerce.number().int().min(1).max(50).default(20),
});
