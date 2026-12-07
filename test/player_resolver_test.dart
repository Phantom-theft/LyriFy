import 'package:flutter_test/flutter_test.dart';

import 'package:lyrify_app/data/models/download_item.dart';
import 'package:lyrify_app/data/models/media_type.dart';
import 'package:lyrify_app/data/models/song.dart';
import 'package:lyrify_app/ui/player/offline_playback.dart';
import 'package:lyrify_app/ui/player/player_resolver.dart';

DownloadItem _audioItem(String id, {String path = ''}) => DownloadItem(
      songId: id,
      localPath: path.isEmpty ? '/tmp/$id.mp3' : path,
      fileSize: 123,
      downloadedAt: DateTime(2026, 1, 1),
      title: 'Track $id',
      artist: 'Artist $id',
      durationSeconds: 200,
      thumbnailUrl: 'https://example.com/$id.jpg',
      mediaType: MediaType.audio,
      fileExtension: 'mp3',
    );

DownloadItem _videoItem(String id) => DownloadItem(
      songId: id,
      localPath: '/tmp/$id.mp4',
      fileSize: 456,
      downloadedAt: DateTime(2026, 1, 1),
      title: 'Video $id',
      artist: 'Artist $id',
      durationSeconds: 200,
      thumbnailUrl: '',
      mediaType: MediaType.video,
      fileExtension: 'mp4',
    );

void main() {
  test('OfflinePlayback resolves to local audio Song (never YouTube id)', () {
    final item = _audioItem('song1', path: '/data/song1.mp3');
    final offline = OfflinePlayback(item: item, queueSongIds: const ['song1']);
    final resolved = resolvePlayerSong(
      songId: 'song1',
      offlinePlayback: offline,
      initialSong: const Song(
        id: 'song1',
        title: 'Initial',
        artist: 'Init',
        thumbnailUrl: '',
        source: SongSource.youtube,
        youtubeVideoId: 'song1',
      ),
      cachedSong: const Song(
        id: 'song1',
        title: 'Cached',
        artist: 'Cached',
        thumbnailUrl: '',
        source: SongSource.youtube,
        youtubeVideoId: 'song1',
      ),
    );

    expect(resolved, isNotNull);
    expect(resolved!.id, 'song1');
    expect(resolved.youtubeVideoId, isNull);
    expect(resolved.videoUrl, isNull);
    expect(resolved.isYoutube, isFalse);
    expect(offline.localPath, '/data/song1.mp3');
  });

  test('OfflinePlayback forces PlayerPlaybackKind.audio (not YouTube/MP4)', () {
    final item = _audioItem('song1');
    final song = OfflinePlayback(item: item).toSong();
    final kind = detectPlayerKind(
      hasOfflinePlayback: true,
      download: item,
      song: song,
    );
    expect(kind, PlayerPlaybackKind.audio);

    // Even if a YouTube-shaped Song sneaks in, OfflinePlayback wins.
    const youtubeSong = Song(
      id: 'song1',
      title: 'Online',
      artist: 'Artist',
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: 'song1',
    );
    expect(
      detectPlayerKind(
        hasOfflinePlayback: true,
        download: null,
        song: youtubeSong,
      ),
      PlayerPlaybackKind.audio,
    );
  });

  test('OfflinePlayback does not select YouTube or MP4 video kinds', () {
    final audio = _audioItem('a');
    final video = _videoItem('v');

    expect(
      detectPlayerKind(
        hasOfflinePlayback: true,
        download: audio,
        song: songFromDownloadItem(audio),
      ),
      isNot(PlayerPlaybackKind.youtube),
    );
    expect(
      detectPlayerKind(
        hasOfflinePlayback: true,
        download: video,
        song: songFromDownloadItem(video),
      ),
      isNot(PlayerPlaybackKind.video),
    );
    expect(
      detectPlayerKind(
        hasOfflinePlayback: true,
        download: video,
        song: songFromDownloadItem(video),
      ),
      PlayerPlaybackKind.audio,
    );
  });

  test('offline audio path is preserved from DownloadItem', () {
    final item = _audioItem('song2', path: '/offline/tracks/song2.mp3');
    expect(
      resolveOfflineAudioPath(
        offlinePlayback: OfflinePlayback(item: item),
        download: null,
      ),
      '/offline/tracks/song2.mp3',
    );
    expect(
      resolveOfflineAudioPath(offlinePlayback: null, download: item),
      '/offline/tracks/song2.mp3',
    );
  });

  test('downloaded item beats cached online song for same id', () {
    final resolved = resolvePlayerSong(
      songId: 'song2',
      cachedSong: const Song(
        id: 'song2',
        title: 'Cached',
        artist: 'Cached Artist',
        thumbnailUrl: '',
        source: SongSource.youtube,
        youtubeVideoId: 'song2',
      ),
      downloadedItem: _audioItem('song2'),
    );
    expect(resolved, isNotNull);
    expect(resolved!.title, 'Track song2');
    expect(resolved.youtubeVideoId, isNull);
    expect(resolved.isYoutube, isFalse);
  });

  test('without OfflinePlayback, audio download still selects local audio kind', () {
    final item = _audioItem('song3');
    final song = songFromDownloadItem(item);
    expect(
      detectPlayerKind(
        hasOfflinePlayback: false,
        download: item,
        song: song,
      ),
      PlayerPlaybackKind.audio,
    );
  });

  test('online YouTube still works when not offline and not downloaded', () {
    const song = Song(
      id: 'yt1',
      title: 'Online',
      artist: 'Artist',
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: 'yt1',
    );
    expect(
      detectPlayerKind(
        hasOfflinePlayback: false,
        download: null,
        song: song,
      ),
      PlayerPlaybackKind.youtube,
    );
  });

  test('offline queue previous/next uses download songIds (not YouTube bootstrap)', () {
    const queue = ['dlA', 'dlB', 'dlC'];
    expect(offlineQueueIndexOf(queue, 'dlB'), 1);
    expect(previousOfflineSongId(queue, 1), 'dlA');
    expect(nextOfflineSongId(queue, 1), 'dlC');
    expect(previousOfflineSongId(queue, 0), 'dlC');
    expect(nextOfflineSongId(queue, 2), 'dlA');
    expect(canNavigateOfflineQueue(queue, 1), isTrue);
    expect(canNavigateOfflineQueue(['only'], 0), isFalse);
    expect(previousOfflineSongId(['only'], 0), isNull);
    expect(nextOfflineSongId(['only'], 0), isNull);
  });

  test('offline queue ids are DownloadItem.songId values', () {
    final a = _audioItem('aaa');
    final b = _audioItem('bbb');
    final queue = [a.songId, b.songId];
    final offline = OfflinePlayback(item: b, queueSongIds: queue);
    expect(offline.queueSongIds, ['aaa', 'bbb']);
    expect(offline.queueSongIds.contains(b.songId), isTrue);
    // These are media/download ids used for itemFor lookup — not a separate YouTube-only keyspace.
    expect(offline.item.songId, 'bbb');
    expect(nextOfflineSongId(queue, 1), 'aaa');
    expect(previousOfflineSongId(queue, 1), 'aaa');
  });

  test('fallback to initial then cached', () {
    const initial = Song(
      id: 'song3',
      title: 'Initial',
      artist: 'Artist',
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: 'song3',
    );
    final fromInitial = resolvePlayerSong(
      songId: 'song3',
      initialSong: initial,
    );
    expect(fromInitial?.title, 'Initial');

    const cached = Song(
      id: 'song4',
      title: 'Cached',
      artist: 'Artist',
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: 'song4',
    );
    final fromCached = resolvePlayerSong(songId: 'song4', cachedSong: cached);
    expect(fromCached?.title, 'Cached');
  });
}
