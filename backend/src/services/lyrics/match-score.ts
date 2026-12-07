import {
  isUnreliableArtist,
  normalizeKey,
  normalizeTitle,
  primaryArtistKey,
} from './metadata-normalize.js';

export type ScoredCandidate = {
  score: number;
  titleExact: boolean;
  artistExact: boolean;
  artistCompatible: boolean;
};

/** Minimum score to accept a search hit (prefer no lyrics over wrong lyrics). */
export const MIN_ACCEPT_SCORE = 70;

type ScoreInput = {
  queryTitle: string;
  queryArtist: string;
  resultTitle: string;
  resultArtist: string;
  hasSynced: boolean;
  hasPlain: boolean;
  durationSeconds?: number;
  resultDuration?: number | null;
};

/**
 * High-confidence scoring for LRCLIB search results.
 * Prefers exact normalized title+artist; rejects weak similarity-only matches.
 */
export function scoreLyricsCandidate(input: ScoreInput): ScoredCandidate {
  const qTitle = normalizeKey(normalizeTitle(input.queryTitle));
  const rTitle = normalizeKey(normalizeTitle(input.resultTitle));
  const qArtist = primaryArtistKey(input.queryArtist);
  const rArtist = primaryArtistKey(input.resultArtist);
  const unreliable = isUnreliableArtist(input.queryArtist);

  let score = 0;
  const titleExact = Boolean(qTitle && rTitle && qTitle === rTitle);
  const artistExact = Boolean(qArtist && rArtist && qArtist === rArtist);
  const artistCompatible =
    artistExact ||
    (Boolean(qArtist) &&
      Boolean(rArtist) &&
      (rArtist.includes(qArtist) || qArtist.includes(rArtist)));

  if (titleExact) {
    score += 50;
  } else if (qTitle && rTitle) {
    const shorter = qTitle.length <= rTitle.length ? qTitle : rTitle;
    const longer = qTitle.length <= rTitle.length ? rTitle : qTitle;
    const ratio = shorter.length / Math.max(longer.length, 1);
    if (longer.startsWith(shorter) && ratio >= 0.7) {
      score += 25;
    } else if (longer.includes(shorter) && ratio >= 0.85) {
      score += 15;
    } else {
      score -= 40;
    }
  } else {
    score -= 40;
  }

  if (artistExact) {
    score += 40;
  } else if (artistCompatible) {
    score += 25;
  } else if (unreliable && titleExact) {
    // YouTube uploader often ≠ catalog artist; allow title-exact path.
    score += 20;
  } else if (!unreliable) {
    score -= 25;
  }

  // Prefer synced, but keep plain as a valid fallback.
  if (input.hasSynced) score += 10;
  else if (input.hasPlain) score += 5;

  if (
    input.durationSeconds != null &&
    input.resultDuration != null &&
    Number.isFinite(input.resultDuration)
  ) {
    const delta = Math.abs(input.resultDuration - input.durationSeconds);
    if (delta <= 2) score += 20;
    else if (delta <= 5) score += 8;
    else if (delta > 30) score -= 15;
  }

  if (titleExact && artistExact) {
    score = Math.max(score, MIN_ACCEPT_SCORE + 10);
  }
  if (titleExact && artistCompatible) {
    score = Math.max(score, MIN_ACCEPT_SCORE);
  }
  // Exact title + unreliable uploader → accept even without duration
  // (covers common Topic/VEVO channels; still requires exact title).
  if (titleExact && unreliable) {
    score = Math.max(score, MIN_ACCEPT_SCORE);
  }
  if (
    titleExact &&
    unreliable &&
    input.durationSeconds != null &&
    input.resultDuration != null &&
    Math.abs(input.resultDuration - input.durationSeconds) <= 5
  ) {
    score = Math.max(score, MIN_ACCEPT_SCORE + 5);
  }

  return { score, titleExact, artistExact, artistCompatible };
}

export function isAcceptableScore(score: ScoredCandidate): boolean {
  if (score.score < MIN_ACCEPT_SCORE) return false;
  // Never accept without a solid title signal.
  if (!score.titleExact && score.score < MIN_ACCEPT_SCORE + 15) {
    return false;
  }
  // Reject reliable-artist mismatches even if score barely clears.
  if (
    !score.artistCompatible &&
    !score.titleExact
  ) {
    return false;
  }
  return true;
}
