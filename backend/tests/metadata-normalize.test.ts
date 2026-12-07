import { describe, expect, it } from 'vitest';
import {
  isAcceptableScore,
  MIN_ACCEPT_SCORE,
  scoreLyricsCandidate,
} from '../src/services/lyrics/match-score.js';
import {
  buildLookupCandidates,
  cacheKeyFor,
  isUnreliableArtist,
  normalizeArtist,
  primaryArtistKey,
  normalizeTitle,
  splitArtistTitle,
} from '../src/services/lyrics/metadata-normalize.js';
import { pickBestRecord } from '../src/services/lyrics/lrclib-provider.js';

describe('M4.4 metadata normalization', () => {
  it('strips common YouTube title noise', () => {
    expect(normalizeTitle('Song (Official Video)')).toBe('Song');
    expect(normalizeTitle('Song (Official Audio)')).toBe('Song');
    expect(normalizeTitle('Song [Lyrics]')).toBe('Song');
    expect(normalizeTitle('Song [Official Music Video]')).toBe('Song');
    expect(normalizeTitle('Song (4K)')).toBe('Song');
    expect(normalizeTitle('Song (HD)')).toBe('Song');
    expect(normalizeTitle('Song (Live)')).toBe('Song');
    expect(normalizeTitle('Song (Remastered)')).toBe('Song');
    expect(normalizeTitle('Song | Official Video')).toBe('Song');
    expect(normalizeTitle('  Song   Name  ')).toBe('Song Name');
  });

  it('normalizes artist duplicates and Topic/VEVO', () => {
    expect(normalizeArtist('Rick Astley, Rick Astley')).toBe('Rick Astley');
    expect(normalizeArtist('Artist - Topic')).toBe('Artist');
    expect(normalizeArtist('ArtistVEVO')).toBe('Artist');
    expect(normalizeArtist('Artist feat. Guest')).toBe('Artist feat. Guest');
    expect(normalizeArtist('  Band   Name  ')).toBe('Band Name');
  });

  it('normalizes feat/ft/featuring artist keys', () => {
    expect(primaryArtistKey('Artist feat. Guest')).toBe('artist');
    expect(primaryArtistKey('Artist ft Guest')).toBe('artist');
    expect(primaryArtistKey('Artist featuring Guest')).toBe('artist');
  });

  it('builds stable cache keys', () => {
    expect(
      cacheKeyFor('Rick Astley', 'Never Gonna Give You Up (Official Video)'),
    ).toBe(cacheKeyFor('rick astley', 'Never Gonna Give You Up'));
  });

  it('splits Artist - Title conservatively', () => {
    expect(splitArtistTitle('Rick Astley - Never Gonna Give You Up')).toEqual({
      artist: 'Rick Astley',
      title: 'Never Gonna Give You Up',
    });
    expect(splitArtistTitle('Just A Title')).toBeNull();
  });

  it('detects unreliable uploaders', () => {
    expect(isUnreliableArtist('SomeChannel - Topic')).toBe(true);
    expect(isUnreliableArtist('ArtistVEVO')).toBe(true);
    expect(isUnreliableArtist('Rick Astley')).toBe(false);
  });

  it('builds lookup candidates for Artist-Title and Title-Artist patterns', () => {
    const a = buildLookupCandidates(
      'Rick Astley - Never Gonna Give You Up (Official Video)',
      'Rick Astley',
    );
    expect(
      a.some(
        (c) =>
          c.artist === 'Rick Astley' &&
          c.title === 'Never Gonna Give You Up',
      ),
    ).toBe(true);

    const b = buildLookupCandidates(
      'Never Gonna Give You Up - Rick Astley',
      'Rick Astley',
    );
    expect(
      b.some(
        (c) =>
          c.artist === 'Rick Astley' &&
          c.title === 'Never Gonna Give You Up',
      ),
    ).toBe(true);
  });
});

describe('M4.4 match scoring', () => {
  it('accepts exact normalized artist + title', () => {
    const score = scoreLyricsCandidate({
      queryTitle: 'Never Gonna Give You Up (Official Video)',
      queryArtist: 'Rick Astley',
      resultTitle: 'Never Gonna Give You Up',
      resultArtist: 'Rick Astley',
      hasSynced: true,
      hasPlain: true,
    });
    expect(score.titleExact).toBe(true);
    expect(score.artistExact).toBe(true);
    expect(isAcceptableScore(score)).toBe(true);
    expect(score.score).toBeGreaterThanOrEqual(MIN_ACCEPT_SCORE);
  });

  it('rejects low-confidence similar titles', () => {
    const score = scoreLyricsCandidate({
      queryTitle: 'Hello',
      queryArtist: 'Adele',
      resultTitle: 'Hello Goodbye',
      resultArtist: 'The Beatles',
      hasSynced: true,
      hasPlain: true,
    });
    expect(isAcceptableScore(score)).toBe(false);
  });

  it('pickBestRecord prefers exact match among multiples', () => {
    const best = pickBestRecord(
      [
        {
          id: 1,
          trackName: 'Blinding Lights (Remix)',
          artistName: 'Someone Else',
          plainLyrics: 'wrong',
          syncedLyrics: null,
        },
        {
          id: 2,
          trackName: 'Blinding Lights',
          artistName: 'The Weeknd',
          plainLyrics: 'right',
          syncedLyrics: '[00:01.00] right\n',
          duration: 200,
        },
      ],
      'The Weeknd',
      'Blinding Lights',
      200,
    );
    expect(best?.id).toBe(2);
  });

  it('pickBestRecord returns null when confidence is too low', () => {
    const best = pickBestRecord(
      [
        {
          id: 9,
          trackName: 'Completely Different Song',
          artistName: 'Other Artist',
          plainLyrics: 'nope',
          syncedLyrics: null,
        },
      ],
      'Target Artist',
      'Target Song',
    );
    expect(best).toBeNull();
  });
});
