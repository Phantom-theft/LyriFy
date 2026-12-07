import { config as loadDotenv } from 'dotenv';
import { join } from 'node:path';
import { z } from 'zod';

loadDotenv();

const envSchema = z.object({
  // 0.0.0.0 so Android emulators can reach the host via 10.0.2.2
  HOST: z.string().default('0.0.0.0'),
  PORT: z.coerce.number().int().positive().default(8787),
  NODE_ENV: z
    .enum(['development', 'test', 'production'])
    .default('development'),
  PUBLIC_BASE_URL: z.string().url().default('http://127.0.0.1:8787'),
  /**
   * Download authorization mode:
   * - authenticated (default): signed-in users may download well-formed media IDs
   * - allowlist: legacy M3 test mode — only DOWNLOAD_ALLOWLIST IDs
   */
  DOWNLOAD_POLICY: z.enum(['authenticated', 'allowlist']).default('authenticated'),
  DOWNLOAD_ALLOWLIST: z.string().default(''),
  /** Always-blocked media IDs (comma-separated), applied in every policy mode. */
  DOWNLOAD_DENYLIST: z.string().default(''),
  AUDIO_URL_SIGNING_SECRET: z.string().min(8).default('dev-only-change-me'),
  /** Signed MP3 download URL lifetime in seconds (default 15 minutes). */
  AUDIO_DOWNLOAD_TTL_SECONDS: z.coerce.number().int().positive().default(900),
  SUPABASE_URL: z.string().optional().default(''),
  SUPABASE_JWT_SECRET: z.string().optional().default(''),
  YTDLP_PATH: z.string().optional(),
  YT_DLP_PATH: z.string().optional(),
  YTDLP_TIMEOUT_MS: z.coerce.number().int().positive().default(45_000),
  YTDLP_DOWNLOAD_TIMEOUT_MS: z.coerce.number().int().positive().default(300_000),
  MEDIA_CACHE_TTL_MS: z.coerce.number().int().positive().default(120_000),
  FFMPEG_PATH: z.string().default('ffmpeg'),
  FFMPEG_TIMEOUT_MS: z.coerce.number().int().positive().default(180_000),
  AUDIO_TEMP_DIR: z.string().optional(),
  /**
   * Lyrics provider:
   * - lrclib (default): free public LRCLIB API (synced LRC when available)
   * - null: always 404 (tests / offline)
   */
  LYRICS_PROVIDER: z.enum(['lrclib', 'null']).default('lrclib'),
  LRCLIB_BASE_URL: z.string().url().default('https://lrclib.net'),
  LRCLIB_USER_AGENT: z
    .string()
    .default('LyrifyMediaApi/0.10.0 (https://github.com/lyrify-app/lyrify; lyrics)'),
  /** Optional registered LRCLIB server API key (never expose to Flutter). */
  LRCLIB_API_KEY: z.string().optional().default(''),
  /** Optional registered LRCLIB app id (public). */
  LRCLIB_APP_ID: z.string().optional().default(''),
  /** Successful lyrics cache TTL (default 1 hour). */
  LYRICS_CACHE_TTL_MS: z.coerce.number().int().positive().default(3_600_000),
  /**
   * Optional global lyrics timing offset in ms (default 0).
   * Positive = shift lyric timestamps later. Not exposed in Flutter UI yet.
   */
  LYRICS_TIMING_OFFSET_MS: z.coerce.number().int().default(0),
  /**
   * Optional path to a JSON array of MediaItem-like objects for Home Popular.
   * When unset, the built-in curated catalog is used.
   */
  HOME_POPULAR_JSON: z.string().optional().default(''),
});

export type AppConfig = {
  host: string;
  port: number;
  nodeEnv: 'development' | 'test' | 'production';
  publicBaseUrl: string;
  downloadPolicy: 'authenticated' | 'allowlist';
  downloadAllowlist: readonly string[];
  downloadDenylist: readonly string[];
  audioUrlSigningSecret: string;
  audioDownloadTtlSeconds: number;
  supabaseUrl: string;
  supabaseJwtSecret: string;
  ytDlpPath: string;
  ytDlpTimeoutMs: number;
  ytDlpDownloadTimeoutMs: number;
  mediaCacheTtlMs: number;
  ffmpegPath: string;
  ffmpegTimeoutMs: number;
  audioTempDir: string;
  lyricsProvider: 'lrclib' | 'null';
  lrclibBaseUrl: string;
  lrclibUserAgent: string;
  lrclibApiKey: string;
  lrclibAppId: string;
  lyricsCacheTtlMs: number;
  lyricsTimingOffsetMs: number;
  homePopularJsonPath: string;
};

function parseAllowlist(raw: string): string[] {
  return raw
    .split(',')
    .map((part) => part.trim())
    .filter((part) => part.length > 0);
}

export function loadConfig(
  env: NodeJS.ProcessEnv = process.env,
): AppConfig {
  const parsed = envSchema.parse(env);
  const ytDlpPath =
    (parsed.YTDLP_PATH && parsed.YTDLP_PATH.trim()) ||
    (parsed.YT_DLP_PATH && parsed.YT_DLP_PATH.trim()) ||
    'yt-dlp';

  const audioTempDir =
    (parsed.AUDIO_TEMP_DIR && parsed.AUDIO_TEMP_DIR.trim()) ||
    join(process.cwd(), '.data', 'audio-jobs');

  return {
    host: parsed.HOST,
    port: parsed.PORT,
    nodeEnv: parsed.NODE_ENV,
    publicBaseUrl: parsed.PUBLIC_BASE_URL.replace(/\/$/, ''),
    downloadPolicy: parsed.DOWNLOAD_POLICY,
    downloadAllowlist: parseAllowlist(parsed.DOWNLOAD_ALLOWLIST),
    downloadDenylist: parseAllowlist(parsed.DOWNLOAD_DENYLIST),
    audioUrlSigningSecret: parsed.AUDIO_URL_SIGNING_SECRET,
    audioDownloadTtlSeconds: parsed.AUDIO_DOWNLOAD_TTL_SECONDS,
    supabaseUrl: parsed.SUPABASE_URL ?? '',
    supabaseJwtSecret: parsed.SUPABASE_JWT_SECRET ?? '',
    ytDlpPath,
    ytDlpTimeoutMs: parsed.YTDLP_TIMEOUT_MS,
    ytDlpDownloadTimeoutMs: parsed.YTDLP_DOWNLOAD_TIMEOUT_MS,
    mediaCacheTtlMs: parsed.MEDIA_CACHE_TTL_MS,
    ffmpegPath: parsed.FFMPEG_PATH,
    ffmpegTimeoutMs: parsed.FFMPEG_TIMEOUT_MS,
    audioTempDir,
    lyricsProvider: parsed.LYRICS_PROVIDER,
    lrclibBaseUrl: parsed.LRCLIB_BASE_URL.replace(/\/$/, ''),
    lrclibUserAgent: parsed.LRCLIB_USER_AGENT.trim(),
    lrclibApiKey: parsed.LRCLIB_API_KEY ?? '',
    lrclibAppId: parsed.LRCLIB_APP_ID ?? '',
    lyricsCacheTtlMs: parsed.LYRICS_CACHE_TTL_MS,
    lyricsTimingOffsetMs: parsed.LYRICS_TIMING_OFFSET_MS,
    homePopularJsonPath: (parsed.HOME_POPULAR_JSON ?? '').trim(),
  };
}
