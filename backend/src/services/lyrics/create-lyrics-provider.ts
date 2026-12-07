import type { AppConfig } from '../../config.js';
import { LrclibLyricsProvider } from './lrclib-provider.js';
import type { LyricsProvider } from './lyrics-provider.js';
import { NullLyricsProvider } from './null-lyrics-provider.js';

/** Build the configured lyrics provider (lrclib by default, null as fallback). */
export function createLyricsProvider(config: AppConfig): LyricsProvider {
  if (config.lyricsProvider === 'null') {
    return new NullLyricsProvider();
  }

  return new LrclibLyricsProvider({
    baseUrl: config.lrclibBaseUrl,
    userAgent: config.lrclibUserAgent,
    apiKey: config.lrclibApiKey || undefined,
    appId: config.lrclibAppId || undefined,
    cacheTtlMs: config.lyricsCacheTtlMs,
    log:
      config.nodeEnv === 'test'
        ? undefined
        : (message, meta) => {
            // Safe operational logs only — never secrets / signed URLs.
            console.info(`[lyrics] ${message}`, meta ?? {});
          },
  });
}
