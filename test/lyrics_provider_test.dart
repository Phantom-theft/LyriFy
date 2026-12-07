import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:lyrify_app/data/models/lyrics.dart';
import 'package:lyrify_app/data/models/song.dart';
import 'package:lyrify_app/data/remote/lyrics_repository.dart';
import 'package:lyrify_app/data/remote/media_repository.dart';
import 'package:lyrify_app/providers/lyrics_provider.dart';

class _DelayedRepo implements LyricsRepository {
  _DelayedRepo(this.results);

  final Map<String, Future<LyricsDocument?> Function()> results;
  final List<String> calls = [];

  @override
  Future<LyricsDocument?> getLyrics(
    String mediaId, {
    String? title,
    String? artist,
  }) async {
    calls.add(mediaId);
    final fn = results[mediaId];
    if (fn == null) return null;
    return fn();
  }
}

class _ThrowRepo implements LyricsRepository {
  @override
  Future<LyricsDocument?> getLyrics(
    String mediaId, {
    String? title,
    String? artist,
  }) async {
    throw MediaApiException('upstream boom', code: 'upstream');
  }
}

Song _song(String id, {String title = 'T', String artist = 'A'}) => Song(
      id: id,
      title: title,
      artist: artist,
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: id,
    );

void main() {
  test('loading → ready with synced lyrics', () async {
    final repo = _DelayedRepo({
      'm1': () async => const LyricsDocument(
            mediaId: 'm1',
            title: 'T',
            artist: 'A',
            plainText: 'Hi',
            syncedLines: [
              SyncedLyricLine(startMs: 0, endMs: 1000, text: 'Hi'),
            ],
            source: LyricsSource(provider: 'lrclib', synced: true),
          ),
    });
    final provider = LyricsProvider(repository: repo);

    final future = provider.loadForSong(_song('m1'));
    expect(provider.status, LyricsLoadStatus.loading);
    await future;

    expect(provider.status, LyricsLoadStatus.ready);
    expect(provider.document?.hasSyncedLines, isTrue);
    expect(provider.isSynced, isTrue);
  });

  test('plain lyrics ready without synced lines', () async {
    final repo = _DelayedRepo({
      'm2': () async => const LyricsDocument(
            mediaId: 'm2',
            title: 'T',
            artist: 'A',
            plainText: 'Plain only',
            source: LyricsSource(provider: 'lrclib', synced: false),
          ),
    });
    final provider = LyricsProvider(repository: repo);
    await provider.loadForSong(_song('m2'));
    expect(provider.status, LyricsLoadStatus.ready);
    expect(provider.document?.hasSyncedLines, isFalse);
    expect(provider.document?.plainText, 'Plain only');
  });

  test('empty / missing → empty status', () async {
    final repo = _DelayedRepo({'m3': () async => null});
    final provider = LyricsProvider(repository: repo);
    await provider.loadForSong(_song('m3'));
    expect(provider.status, LyricsLoadStatus.empty);
    expect(provider.document, isNull);
  });

  test('error state does not crash', () async {
    final provider = LyricsProvider(repository: _ThrowRepo());
    await provider.loadForSong(_song('m4'));
    expect(provider.status, LyricsLoadStatus.error);
    expect(provider.errorMessage, contains('boom'));
  });

  test('caches successful lookup — second load does not refetch', () async {
    var fetches = 0;
    final repo = _DelayedRepo({
      'm5': () async {
        fetches++;
        return const LyricsDocument(
          mediaId: 'm5',
          title: 'T',
          artist: 'A',
          plainText: 'Cached',
          source: LyricsSource(provider: 'mock', synced: false),
        );
      },
    });
    final provider = LyricsProvider(repository: repo);
    await provider.loadForSong(_song('m5'));
    await provider.loadForSong(_song('m5'));
    expect(fetches, 1);
    expect(provider.document?.plainText, 'Cached');
  });

  test('empty lyrics use short negative cache, not permanent success cache',
      () async {
    var fetches = 0;
    final repo = _DelayedRepo({
      'mEmpty': () async {
        fetches++;
        return null;
      },
    });
    final provider = LyricsProvider(repository: repo);
    await provider.loadForSong(_song('mEmpty'));
    expect(provider.status, LyricsLoadStatus.empty);
    await provider.loadForSong(_song('mEmpty'));
    expect(fetches, 1); // still within empty TTL
    expect(provider.status, LyricsLoadStatus.empty);
  });

  test('song change clears current and ignores stale response', () async {
    final completerA = Completer<LyricsDocument?>();
    final repo = _DelayedRepo({
      'a': () => completerA.future,
      'b': () async => const LyricsDocument(
            mediaId: 'b',
            title: 'B',
            artist: 'A',
            plainText: 'Song B',
            source: LyricsSource(provider: 'mock', synced: false),
          ),
    });
    final provider = LyricsProvider(repository: repo);

    final loadA = provider.loadForSong(_song('a', title: 'A'));
    expect(provider.status, LyricsLoadStatus.loading);

    await provider.loadForSong(_song('b', title: 'B'));
    expect(provider.status, LyricsLoadStatus.ready);
    expect(provider.document?.plainText, 'Song B');
    expect(provider.mediaId, 'b');

    // Late response for A must not overwrite B.
    completerA.complete(
      const LyricsDocument(
        mediaId: 'a',
        title: 'A',
        artist: 'A',
        plainText: 'STALE A',
        source: LyricsSource(provider: 'mock', synced: false),
      ),
    );
    await loadA;
    expect(provider.mediaId, 'b');
    expect(provider.document?.plainText, 'Song B');
  });

  test('clearCurrent resets UI state', () async {
    final repo = _DelayedRepo({
      'm6': () async => const LyricsDocument(
            mediaId: 'm6',
            title: 'T',
            artist: 'A',
            plainText: 'X',
            source: LyricsSource(provider: 'mock', synced: false),
          ),
    });
    final provider = LyricsProvider(repository: repo);
    await provider.loadForSong(_song('m6'));
    provider.clearCurrent();
    expect(provider.status, LyricsLoadStatus.idle);
    expect(provider.document, isNull);
    expect(provider.mediaId, isNull);
  });

  test('retry clears cache entry and refetches', () async {
    var fetches = 0;
    final repo = _DelayedRepo({
      'm7': () async {
        fetches++;
        if (fetches == 1) {
          throw MediaApiException('fail once', code: 'upstream');
        }
        return const LyricsDocument(
          mediaId: 'm7',
          title: 'T',
          artist: 'A',
          plainText: 'Recovered',
          source: LyricsSource(provider: 'mock', synced: false),
        );
      },
    });
    final provider = LyricsProvider(repository: repo);
    await provider.loadForSong(_song('m7'));
    expect(provider.status, LyricsLoadStatus.error);

    await provider.retry(_song('m7'));
    expect(provider.status, LyricsLoadStatus.ready);
    expect(provider.document?.plainText, 'Recovered');
    expect(fetches, 2);
  });

  test('downloaded MP3 metadata path uses song id/title/artist', () async {
    String? seenTitle;
    String? seenArtist;
    final repo = _DelayedRepo({
      'offline1': () async {
        return LyricsDocument(
          mediaId: 'offline1',
          title: seenTitle ?? '',
          artist: seenArtist ?? '',
          plainText: 'Offline lyrics',
          syncedLines: const [
            SyncedLyricLine(startMs: 500, endMs: 1500, text: 'Offline lyrics'),
          ],
          source: const LyricsSource(provider: 'lrclib', synced: true),
        );
      },
    });
    // Wrap to capture title/artist
    final capturing = _CapturingRepo(repo, onCall: (id, title, artist) {
      seenTitle = title;
      seenArtist = artist;
    });
    final provider = LyricsProvider(repository: capturing);

    // Mirrors DownloadItem → Song reconstruction in PlayerScreen._resolveSong.
    final offlineSong = _song(
      'offline1',
      title: 'Never Gonna Give You Up',
      artist: 'Rick Astley',
    );
    await provider.loadForSong(offlineSong);

    expect(seenTitle, 'Never Gonna Give You Up');
    expect(seenArtist, 'Rick Astley');
    expect(provider.status, LyricsLoadStatus.ready);
    expect(provider.document?.hasSyncedLines, isTrue);
  });
}

class _CapturingRepo implements LyricsRepository {
  _CapturingRepo(this.inner, {required this.onCall});

  final LyricsRepository inner;
  final void Function(String id, String? title, String? artist) onCall;

  @override
  Future<LyricsDocument?> getLyrics(
    String mediaId, {
    String? title,
    String? artist,
  }) {
    onCall(mediaId, title, artist);
    return inner.getLyrics(mediaId, title: title, artist: artist);
  }
}
