/**
 * Deterministic metadata normalization for lyrics lookup (M4.6).
 * Strips common YouTube noise without aggressive rewriting.
 */

const NOISE_PAREN =
  /\s*[\(\[\{][^\)\]\}]*\b(official(?:\s+music)?\s*video|official\s*audio|lyrics?(?:\s+video)?|lyric\s*video|music\s*video|audio|video|mv|hd|4k|uhd|remaster(?:ed)?|live(?:\s+performance|\s+session|\s+at)?|visuali[sz]er|karaoke|with\s+lyrics)\b[^\)\]\}]*[\)\]\}]/gi;

const NOISE_TRAILING =
  /\s*[|\-–—]\s*(official(?:\s+music)?\s*video|official\s*audio|lyrics?(?:\s+video)?|lyric\s*video|music\s*video|audio|video|mv|hd|4k|remaster(?:ed)?|live).*$/i;

const TOPIC_SUFFIX = /\s*-\s*topic\s*$/i;
const VEVO_SUFFIX = /\s*vevo\s*$/i;

/** Collapse whitespace and trim. */
export function collapseWs(value: string): string {
  return value.replace(/\s+/g, ' ').trim();
}

/** Display-safe title cleanup (preserves casing). */
export function normalizeTitle(raw: string): string {
  let title = collapseWs(raw);
  if (!title) return '';

  for (let i = 0; i < 4; i += 1) {
    const next = title
      .replace(NOISE_PAREN, '')
      .replace(NOISE_TRAILING, '');
    if (next === title) break;
    title = collapseWs(next);
  }

  return collapseWs(title);
}

/** Display-safe artist cleanup (preserves casing). */
export function normalizeArtist(raw: string): string {
  let artist = collapseWs(raw);
  if (!artist) return '';

  artist = artist.replace(TOPIC_SUFFIX, '').replace(VEVO_SUFFIX, '');
  // "Rick Astley, Rick Astley" → "Rick Astley"
  const parts = artist
    .split(/\s*,\s*/)
    .map((p) => collapseWs(p))
    .filter(Boolean);
  if (parts.length >= 2) {
    const unique: string[] = [];
    for (const part of parts) {
      if (!unique.some((u) => u.toLowerCase() === part.toLowerCase())) {
        unique.push(part);
      }
    }
    artist = unique.join(', ');
  }

  return collapseWs(artist);
}

/** Lowercase compare key after normalization. */
export function normalizeKey(raw: string): string {
  return collapseWs(raw).toLowerCase();
}

export function cacheKeyFor(artist: string, title: string): string {
  return `${normalizeKey(normalizeArtist(artist))}::${normalizeKey(normalizeTitle(title))}`;
}

/**
 * Detect "Artist - Title" YouTube patterns.
 * Conservative: only when both sides are non-empty after cleanup.
 */
export function splitArtistTitle(
  rawTitle: string,
): { artist: string; title: string } | null {
  const cleaned = collapseWs(rawTitle);
  const match = /^(.+?)\s+[-–—]\s+(.+)$/.exec(cleaned);
  if (!match) return null;

  const left = normalizeArtist(match[1] ?? '');
  const right = normalizeTitle(match[2] ?? '');
  if (!left || !right) return null;
  if (left.length > 64 || right.length < 2) return null;
  return { artist: left, title: right };
}

/**
 * Build lookup candidate pairs from YouTube-style metadata.
 * Tries Artist-Title, Title-Artist (when uploader matches), and cleaned pairs.
 */
export function buildLookupCandidates(
  rawTitle: string,
  rawArtist: string,
): Array<{ artist: string; title: string; reason: string }> {
  const out: Array<{ artist: string; title: string; reason: string }> = [];
  const seen = new Set<string>();

  const push = (artist: string, title: string, reason: string) => {
    const a = normalizeArtist(artist);
    const t = normalizeTitle(title);
    if (!t) return;
    const key = `${normalizeKey(a)}::${normalizeKey(t)}`;
    if (seen.has(key)) return;
    seen.add(key);
    out.push({ artist: a || normalizeArtist(rawArtist), title: t, reason });
  };

  const title = normalizeTitle(rawTitle);
  const artist = normalizeArtist(rawArtist);
  push(artist, title, 'normalized');

  const split = splitArtistTitle(rawTitle);
  if (split) {
    // Common: "Artist - Title"
    push(split.artist, split.title, 'artist-title-split');

    // Alternate: "Title - Artist" when the right side matches the uploader.
    const uploaderKey = primaryArtistKey(rawArtist);
    const rightKey = primaryArtistKey(split.title);
    if (
      uploaderKey &&
      rightKey &&
      (rightKey === uploaderKey ||
        rightKey.includes(uploaderKey) ||
        uploaderKey.includes(rightKey))
    ) {
      push(split.title, split.artist, 'title-artist-split');
    } else if (isUnreliableArtist(rawArtist)) {
      // Unreliable channel: try swapped orientation as a secondary candidate.
      push(split.title, split.artist, 'title-artist-swap-unreliable');
    }
  }

  // Strip featuring from title for alternate lookup.
  const withoutFeat = title.replace(
    /\s*[(\[]?\s*(feat\.?|ft\.?|featuring)\s+.+$/i,
    '',
  ).trim();
  if (withoutFeat && withoutFeat !== title) {
    push(artist, withoutFeat, 'strip-feat-from-title');
  }

  return out;
}

/** Uploader/channel names that are weak artist signals. */
export function isUnreliableArtist(artist: string): boolean {
  const a = normalizeKey(artist);
  if (!a) return true;
  if (TOPIC_SUFFIX.test(artist) || a.endsWith(' topic')) return true;
  if (a.includes('vevo')) return true;
  if (/\bofficial\b/.test(a)) return true;
  if (/\brecords\b/.test(a)) return true;
  if (a === 'various artists' || a === 'unknown') return true;
  return false;
}

/** Primary artist token for comparison (before feat / & / ,). */
export function primaryArtistKey(artist: string): string {
  const normalized = normalizeArtist(artist);
  const cut = normalized.split(/\s*(?:,|&|feat\.?|ft\.?|featuring)\s+/i)[0];
  return normalizeKey(cut ?? normalized);
}
