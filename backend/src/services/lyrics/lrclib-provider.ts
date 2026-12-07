import { rateLimited, upstream } from '../../errors.js';
import type { LyricsDocument } from '../../models/lyrics.js';
import { MemoryCache } from '../memory-cache.js';
import { parseLrc } from './lrc-parser.js';
import type {
  LyricsLookupRequest,
  LyricsProvider,
} from './lyrics-provider.js';
import {
  isAcceptableScore,
  scoreLyricsCandidate,
} from './match-score.js';
import {
  buildLookupCandidates,
  cacheKeyFor,
  normalizeArtist,
  normalizeTitle,
} from './metadata-normalize.js';

export type LrclibProviderOptions = {
  baseUrl?: string;
  userAgent?: string;
  apiKey?: string;
  appId?: string;
  cacheTtlMs?: number;
  negativeCacheTtlMs?: number;
  timeoutMs?: number;
  fetchImpl?: typeof fetch;
  /** Optional logger — never pass secrets. */
  log?: (message: string, meta?: Record<string, unknown>) => void;
};

type LrclibRecord = {
  id?: number;
  trackName?: string | null;
  artistName?: string | null;
  name?: string | null;
  duration?: number | null;
  instrumental?: boolean;
  plainLyrics?: string | null;
  syncedLyrics?: string | null;
};

const DEFAULT_UA =
  'LyrifyMediaApi/0.13.0 (https://github.com/lyrify-app/lyrify; lyrics)';

/**
 * LRCLIB provider — free public lyrics API with optional synced LRC.
 * @see https://lrclib.net/docs
 */
export class LrclibLyricsProvider implements LyricsProvider {
  readonly name = 'lrclib';

  private readonly baseUrl: string;
  private readonly userAgent: string;
  private readonly apiKey: string;
  private readonly appId: string;
  private readonly timeoutMs: number;
  private readonly fetchImpl: typeof fetch;
  private readonly cache: MemoryCache<LyricsDocument>;
  private readonly negativeCache: MemoryCache<true>;
  private readonly negativeTtlMs: number;
  private readonly log?: (message: string, meta?: Record<string, unknown>) => void;

  constructor(options: LrclibProviderOptions = {}) {
    this.baseUrl = (options.baseUrl ?? 'https://lrclib.net').replace(/\/$/, '');
    this.userAgent = options.userAgent?.trim() || DEFAULT_UA;
    this.apiKey = options.apiKey?.trim() ?? '';
    this.appId = options.appId?.trim() ?? '';
    this.timeoutMs = options.timeoutMs ?? 12_000;
    this.fetchImpl = options.fetchImpl ?? fetch;
    this.cache = new MemoryCache<LyricsDocument>(
      options.cacheTtlMs ?? 3_600_000,
      300,
    );
    this.negativeTtlMs = options.negativeCacheTtlMs ?? 120_000;
    this.negativeCache = new MemoryCache<true>(this.negativeTtlMs, 300);
    this.log = options.log;
  }

  clearCache(): void {
    this.cache.clear();
    this.negativeCache.clear();
  }

  async lookup(request: LyricsLookupRequest): Promise<LyricsDocument | null> {
    const originalTitle = (request.title ?? '').trim();
    const originalArtist = (request.artist ?? '').trim();

    const title = normalizeTitle(originalTitle);
    const artist = normalizeArtist(originalArtist);
    if (!title) {
      return null;
    }

    const cacheKey = cacheKeyFor(artist || originalArtist || 'unknown', title);
    const cached = this.cache.get(cacheKey);
    if (cached) {
      return {
        ...cached,
        mediaId: request.mediaId || cached.mediaId,
        title: originalTitle || cached.title,
        artist: originalArtist || cached.artist,
      };
    }
    if (this.negativeCache.get(cacheKey)) {
      return null;
    }

    const duration =
      request.durationSeconds != null && Number.isFinite(request.durationSeconds)
        ? request.durationSeconds
        : undefined;

    const record = await this.resolveRecord(
      originalArtist,
      originalTitle,
      duration,
    );
    if (!record) {
      this.log?.('lrclib: no acceptable match', {
        mediaId: request.mediaId,
        title,
        artist,
      });
      this.negativeCache.set(cacheKey, true, this.negativeTtlMs);
      return null;
    }

    const doc = mapRecordToDocument(
      record,
      request.mediaId,
      originalArtist || artist,
      originalTitle || title,
    );
    if (!doc) {
      this.negativeCache.set(cacheKey, true, this.negativeTtlMs);
      return null;
    }

    this.log?.('lrclib: matched', {
      mediaId: request.mediaId,
      externalId: record.id ?? null,
      synced: doc.source.synced,
    });
    this.cache.set(cacheKey, doc);
    return doc;
  }

  private async resolveRecord(
    originalArtist: string,
    originalTitle: string,
    durationSeconds?: number,
  ): Promise<LrclibRecord | null> {
    const candidates = buildLookupCandidates(originalTitle, originalArtist);
    const collected: LrclibRecord[] = [];

    for (const candidate of candidates) {
      if (
        candidate.artist &&
        durationSeconds != null &&
        Number.isFinite(durationSeconds) &&
        durationSeconds >= 1 &&
        durationSeconds <= 3600
      ) {
        const exact = await this.getExact(
          candidate.artist,
          candidate.title,
          Math.round(durationSeconds),
        );
        if (exact && !exact.instrumental) {
          const accepted = pickBestRecord(
            [exact],
            candidate.artist,
            candidate.title,
            durationSeconds,
          );
          if (accepted) return accepted;
        }
      }

      const results = await this.search(candidate.artist, candidate.title);
      collected.push(...results);
    }

    // Title-only search when structured artist+title produced nothing usable.
    const primaryTitle = normalizeTitle(originalTitle);
    if (primaryTitle) {
      const titleOnly = await this.search('', primaryTitle);
      collected.push(...titleOnly);

      const q = [normalizeArtist(originalArtist), primaryTitle]
        .filter(Boolean)
        .join(' ')
        .trim();
      if (q) {
        const keyword = await this.searchKeyword(q);
        collected.push(...keyword);
      }
    }

    const merged = dedupeRecords(collected);
    // Score against the best candidate identity (prefer primary normalized).
    const primary = candidates[0] ?? {
      artist: normalizeArtist(originalArtist),
      title: primaryTitle,
    };
    return pickBestRecord(
      merged,
      primary.artist || originalArtist,
      primary.title || primaryTitle,
      durationSeconds,
    );
  }

  private async getExact(
    artist: string,
    title: string,
    durationSeconds: number,
  ): Promise<LrclibRecord | null> {
    const url = new URL(`${this.baseUrl}/api/get`);
    url.searchParams.set('artist_name', artist);
    url.searchParams.set('track_name', title);
    url.searchParams.set('duration', String(durationSeconds));

    const response = await this.request(url);
    if (response.status === 404) return null;
    if (!response.ok) {
      this.throwForStatus(response.status);
    }

    const body = await this.readJson(response);
    if (!body || typeof body !== 'object' || Array.isArray(body)) {
      throw upstream('Lyrics provider returned an unexpected response.');
    }
    return body as LrclibRecord;
  }

  private async search(
    artist: string,
    title: string,
  ): Promise<LrclibRecord[]> {
    const url = new URL(`${this.baseUrl}/api/search`);
    url.searchParams.set('track_name', title);
    if (artist.trim()) {
      url.searchParams.set('artist_name', artist);
    }

    const response = await this.request(url);
    if (response.status === 404) return [];
    if (!response.ok) {
      this.throwForStatus(response.status);
    }

    const body = await this.readJson(response);
    if (!Array.isArray(body)) {
      throw upstream('Lyrics provider returned an unexpected response.');
    }
    return body as LrclibRecord[];
  }

  private async searchKeyword(q: string): Promise<LrclibRecord[]> {
    const url = new URL(`${this.baseUrl}/api/search`);
    url.searchParams.set('q', q);

    const response = await this.request(url);
    if (response.status === 404) return [];
    if (!response.ok) {
      this.throwForStatus(response.status);
    }

    const body = await this.readJson(response);
    if (!Array.isArray(body)) {
      throw upstream('Lyrics provider returned an unexpected response.');
    }
    return body as LrclibRecord[];
  }

  private async request(url: URL): Promise<Response> {
    const headers: Record<string, string> = {
      Accept: 'application/json',
      'User-Agent': this.userAgent,
      'Lrclib-Client': this.userAgent,
    };
    if (this.appId) {
      headers['Lrclib-App-Id'] = this.appId;
    }
    if (this.apiKey) {
      headers['Lrclib-Api-Key'] = this.apiKey;
    }

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), this.timeoutMs);
    try {
      return await this.fetchImpl(url, {
        method: 'GET',
        headers,
        signal: controller.signal,
      });
    } catch (error) {
      if (error instanceof Error && error.name === 'AbortError') {
        throw upstream('Lyrics provider timed out.');
      }
      throw upstream('Lyrics provider is unavailable.');
    } finally {
      clearTimeout(timer);
    }
  }

  private async readJson(response: Response): Promise<unknown> {
    try {
      return await response.json();
    } catch {
      throw upstream('Lyrics provider returned malformed data.');
    }
  }

  private throwForStatus(status: number): never {
    if (status === 429) {
      throw rateLimited('Lyrics provider rate limit exceeded. Try again later.');
    }
    if (status === 503) {
      throw upstream('Lyrics provider is temporarily unavailable.');
    }
    if (status >= 500) {
      throw upstream('Lyrics provider failed.');
    }
    if (status === 401) {
      throw upstream('Lyrics provider rejected the request.');
    }
    throw upstream('Lyrics provider request failed.');
  }
}

/** @deprecated Use normalizeTitle from metadata-normalize. */
export function cleanTitle(raw: string): string {
  return normalizeTitle(raw);
}

export { cacheKeyFor } from './metadata-normalize.js';

export function mapRecordToDocument(
  record: LrclibRecord,
  mediaId: string,
  fallbackArtist: string,
  fallbackTitle: string,
): LyricsDocument | null {
  if (record.instrumental) {
    return null;
  }

  const syncedRaw = (record.syncedLyrics ?? '').trim();
  const plainRaw = (record.plainLyrics ?? '').trim();

  let syncedLines = syncedRaw ? parseLrc(syncedRaw).syncedLines : [];
  let plainText = plainRaw;

  if (!plainText && syncedLines.length > 0) {
    plainText = syncedLines.map((line) => line.text).join('\n');
  }

  if (syncedLines.length === 0 && syncedRaw) {
    syncedLines = [];
  }

  // Prefer synced; plain-only is still a valid document (not 404).
  if (!plainText.trim() && syncedLines.length === 0) {
    return null;
  }

  const title =
    fallbackTitle.trim() ||
    (record.trackName ?? record.name ?? '').trim() ||
    'Unknown';
  const artist =
    fallbackArtist.trim() || (record.artistName ?? '').trim() || 'Unknown';

  return {
    mediaId,
    title,
    artist,
    plainText: plainText.trim(),
    syncedLines,
    source: {
      provider: 'lrclib',
      externalId: record.id != null ? String(record.id) : null,
      attribution: 'Lyrics via LRCLIB (lrclib.net)',
      synced: syncedLines.length > 0,
    },
    fetchedAt: new Date().toISOString(),
  };
}

export function pickBestRecord(
  records: LrclibRecord[],
  artist: string,
  title: string,
  durationSeconds?: number,
): LrclibRecord | null {
  const usable = records.filter((r) => {
    if (r.instrumental) return false;
    const hasPlain = Boolean((r.plainLyrics ?? '').trim());
    const hasSynced = Boolean((r.syncedLyrics ?? '').trim());
    return hasPlain || hasSynced;
  });
  if (usable.length === 0) return null;

  const scored = usable.map((record) => {
    const result = scoreLyricsCandidate({
      queryTitle: title,
      queryArtist: artist,
      resultTitle: record.trackName ?? record.name ?? '',
      resultArtist: record.artistName ?? '',
      hasSynced: Boolean((record.syncedLyrics ?? '').trim()),
      hasPlain: Boolean((record.plainLyrics ?? '').trim()),
      durationSeconds,
      resultDuration: record.duration,
    });
    return { record, result };
  });

  scored.sort((a, b) => {
    if (b.result.score !== a.result.score) {
      return b.result.score - a.result.score;
    }
    // Prefer synced when scores tie.
    const aSync = (a.record.syncedLyrics ?? '').trim() ? 1 : 0;
    const bSync = (b.record.syncedLyrics ?? '').trim() ? 1 : 0;
    return bSync - aSync;
  });

  const best = scored[0];
  if (!best || !isAcceptableScore(best.result)) {
    return null;
  }
  return best.record;
}

function dedupeRecords(records: LrclibRecord[]): LrclibRecord[] {
  const seen = new Set<string>();
  const out: LrclibRecord[] = [];
  for (const record of records) {
    const key =
      record.id != null
        ? `id:${record.id}`
        : `${record.trackName ?? ''}::${record.artistName ?? ''}::${record.duration ?? ''}`;
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(record);
  }
  return out;
}
