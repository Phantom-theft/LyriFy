import type { MediaItem, MediaPlaybackInfo } from '../models/media.js';
import type { DownloadPolicy } from './download-policy.js';
import {
  pickThumbnail,
  type YtDlpRawEntry,
} from './yt-dlp-client.js';

export function normalizeMediaItem(
  entry: YtDlpRawEntry,
  policy: DownloadPolicy,
): MediaItem | null {
  const id = (entry.id ?? '').trim();
  if (!id) return null;

  const sourceType = resolveSourceType(entry);
  const playback = buildPlayback(id, sourceType);
  const allowed = policy.isAllowed(id);

  return {
    id,
    title: (entry.title ?? 'Untitled').trim() || 'Untitled',
    artist:
      (entry.uploader ?? entry.channel ?? 'Unknown').trim() || 'Unknown',
    thumbnailUrl: pickThumbnail(entry),
    sourceType,
    playback,
    download: {
      allowed,
      reason: policy.reasonFor(id),
    },
    durationSeconds:
      typeof entry.duration === 'number' && Number.isFinite(entry.duration)
        ? Math.max(0, Math.round(entry.duration))
        : null,
  };
}

function resolveSourceType(entry: YtDlpRawEntry): MediaItem['sourceType'] {
  const key = (
    entry.extractor_key ??
    entry.extractor ??
    entry.ie_key ??
    ''
  ).toLowerCase();
  if (key.includes('youtube') || key === 'youtu.be') {
    return 'youtube';
  }
  // Default to youtube-style iframe playback for search results from ytsearch.
  return 'youtube';
}

function buildPlayback(
  id: string,
  sourceType: MediaItem['sourceType'],
): MediaPlaybackInfo {
  if (sourceType === 'youtube') {
    return {
      mode: 'youtube_iframe',
      youtubeVideoId: id,
      streamUrl: null,
    };
  }
  return {
    mode: 'direct_url',
    youtubeVideoId: null,
    streamUrl: null,
  };
}
