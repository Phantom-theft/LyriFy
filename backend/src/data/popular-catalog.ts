import type { MediaItem } from '../models/media.js';
import type { DownloadPolicy } from '../services/download-policy.js';

/**
 * Curated popular music catalog for GET /v1/home.
 * Kept server-side so Flutter never hardcodes YouTube IDs in widgets.
 * Override via HOME_POPULAR_JSON (path to a MediaItem[] JSON file) when needed.
 */
const CURATED: ReadonlyArray<Omit<MediaItem, 'download'>> = [
  {
    id: 'dQw4w9WgXcQ',
    title: 'Never Gonna Give You Up',
    artist: 'Rick Astley',
    thumbnailUrl: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
    sourceType: 'youtube',
    playback: {
      mode: 'youtube_iframe',
      youtubeVideoId: 'dQw4w9WgXcQ',
      streamUrl: null,
    },
    durationSeconds: 213,
  },
  {
    id: 'kJQP7kiw5Fk',
    title: 'Despacito',
    artist: 'Luis Fonsi',
    thumbnailUrl: 'https://i.ytimg.com/vi/kJQP7kiw5Fk/hqdefault.jpg',
    sourceType: 'youtube',
    playback: {
      mode: 'youtube_iframe',
      youtubeVideoId: 'kJQP7kiw5Fk',
      streamUrl: null,
    },
    durationSeconds: 282,
  },
  {
    id: '9bZkp7q19f0',
    title: 'Gangnam Style',
    artist: 'PSY',
    thumbnailUrl: 'https://i.ytimg.com/vi/9bZkp7q19f0/hqdefault.jpg',
    sourceType: 'youtube',
    playback: {
      mode: 'youtube_iframe',
      youtubeVideoId: '9bZkp7q19f0',
      streamUrl: null,
    },
    durationSeconds: 252,
  },
  {
    id: 'OPf0YbXqDm0',
    title: 'Uptown Funk',
    artist: 'Mark Ronson ft. Bruno Mars',
    thumbnailUrl: 'https://i.ytimg.com/vi/OPf0YbXqDm0/hqdefault.jpg',
    sourceType: 'youtube',
    playback: {
      mode: 'youtube_iframe',
      youtubeVideoId: 'OPf0YbXqDm0',
      streamUrl: null,
    },
    durationSeconds: 270,
  },
  {
    id: 'fJ9rUzIMcZQ',
    title: 'Bohemian Rhapsody',
    artist: 'Queen',
    thumbnailUrl: 'https://i.ytimg.com/vi/fJ9rUzIMcZQ/hqdefault.jpg',
    sourceType: 'youtube',
    playback: {
      mode: 'youtube_iframe',
      youtubeVideoId: 'fJ9rUzIMcZQ',
      streamUrl: null,
    },
    durationSeconds: 355,
  },
  {
    id: 'hTWKbfoikeg',
    title: 'Smells Like Teen Spirit',
    artist: 'Nirvana',
    thumbnailUrl: 'https://i.ytimg.com/vi/hTWKbfoikeg/hqdefault.jpg',
    sourceType: 'youtube',
    playback: {
      mode: 'youtube_iframe',
      youtubeVideoId: 'hTWKbfoikeg',
      streamUrl: null,
    },
    durationSeconds: 278,
  },
  {
    id: 'YQHsXMglC9A',
    title: 'Hello',
    artist: 'Adele',
    thumbnailUrl: 'https://i.ytimg.com/vi/YQHsXMglC9A/hqdefault.jpg',
    sourceType: 'youtube',
    playback: {
      mode: 'youtube_iframe',
      youtubeVideoId: 'YQHsXMglC9A',
      streamUrl: null,
    },
    durationSeconds: 367,
  },
  {
    id: 'RgKAFK5djSk',
    title: 'See You Again',
    artist: 'Wiz Khalifa ft. Charlie Puth',
    thumbnailUrl: 'https://i.ytimg.com/vi/RgKAFK5djSk/hqdefault.jpg',
    sourceType: 'youtube',
    playback: {
      mode: 'youtube_iframe',
      youtubeVideoId: 'RgKAFK5djSk',
      streamUrl: null,
    },
    durationSeconds: 229,
  },
  {
    id: 'JGwWNGJdvx8',
    title: 'Shape of You',
    artist: 'Ed Sheeran',
    thumbnailUrl: 'https://i.ytimg.com/vi/JGwWNGJdvx8/hqdefault.jpg',
    sourceType: 'youtube',
    playback: {
      mode: 'youtube_iframe',
      youtubeVideoId: 'JGwWNGJdvx8',
      streamUrl: null,
    },
    durationSeconds: 263,
  },
  {
    id: '2Vv-BfVoq4g',
    title: 'Perfect',
    artist: 'Ed Sheeran',
    thumbnailUrl: 'https://i.ytimg.com/vi/2Vv-BfVoq4g/hqdefault.jpg',
    sourceType: 'youtube',
    playback: {
      mode: 'youtube_iframe',
      youtubeVideoId: '2Vv-BfVoq4g',
      streamUrl: null,
    },
    durationSeconds: 263,
  },
  {
    id: '60ItHLz5WEA',
    title: 'Faded',
    artist: 'Alan Walker',
    thumbnailUrl: 'https://i.ytimg.com/vi/60ItHLz5WEA/hqdefault.jpg',
    sourceType: 'youtube',
    playback: {
      mode: 'youtube_iframe',
      youtubeVideoId: '60ItHLz5WEA',
      streamUrl: null,
    },
    durationSeconds: 212,
  },
  {
    id: 'pt8VYOfr8DI',
    title: 'Blinding Lights',
    artist: 'The Weeknd',
    thumbnailUrl: 'https://i.ytimg.com/vi/pt8VYOfr8DI/hqdefault.jpg',
    sourceType: 'youtube',
    playback: {
      mode: 'youtube_iframe',
      youtubeVideoId: 'pt8VYOfr8DI',
      streamUrl: null,
    },
    durationSeconds: 200,
  },
];

export function applyDownloadPolicy(
  items: ReadonlyArray<Omit<MediaItem, 'download'>>,
  policy: DownloadPolicy,
): MediaItem[] {
  return items.map((item) => ({
    ...item,
    download: {
      allowed: policy.isAllowed(item.id),
      reason: policy.reasonFor(item.id),
    },
  }));
}

export function defaultPopularCatalog(policy: DownloadPolicy): MediaItem[] {
  return applyDownloadPolicy(CURATED, policy);
}

/**
 * Fallback "recommended" list: same catalog, rotated so the Home UI
 * is not an exact duplicate of Popular when the client has no history.
 */
export function defaultRecommendedCatalog(
  policy: DownloadPolicy,
  offset = 3,
): MediaItem[] {
  const popular = defaultPopularCatalog(policy);
  if (popular.length === 0) return [];
  const shift = ((offset % popular.length) + popular.length) % popular.length;
  return [...popular.slice(shift), ...popular.slice(0, shift)];
}

export function parsePopularJson(
  raw: unknown,
  policy: DownloadPolicy,
): MediaItem[] | null {
  if (!Array.isArray(raw) || raw.length === 0) return null;
  const items: MediaItem[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== 'object') continue;
    const e = entry as Record<string, unknown>;
    const id = typeof e.id === 'string' ? e.id.trim() : '';
    if (!id) continue;
    const title = typeof e.title === 'string' ? e.title : 'Untitled';
    const artist = typeof e.artist === 'string' ? e.artist : 'Unknown';
    const thumbnailUrl =
      typeof e.thumbnailUrl === 'string' ? e.thumbnailUrl : '';
    const durationSeconds =
      typeof e.durationSeconds === 'number' && Number.isFinite(e.durationSeconds)
        ? Math.max(0, Math.round(e.durationSeconds))
        : null;
    items.push({
      id,
      title,
      artist,
      thumbnailUrl,
      sourceType: 'youtube',
      playback: {
        mode: 'youtube_iframe',
        youtubeVideoId: id,
        streamUrl: null,
      },
      download: {
        allowed: policy.isAllowed(id),
        reason: policy.reasonFor(id),
      },
      durationSeconds,
    });
  }
  return items.length > 0 ? items : null;
}
