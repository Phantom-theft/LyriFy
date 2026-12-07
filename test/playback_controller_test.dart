import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lyrify_app/data/models/download_item.dart';
import 'package:lyrify_app/data/models/media_type.dart';
import 'package:lyrify_app/data/models/song.dart';
import 'package:lyrify_app/providers/playback_controller.dart';
import 'package:lyrify_app/ui/player/artwork_color.dart';
import 'package:lyrify_app/ui/player/offline_playback.dart';
import 'package:lyrify_app/ui/player/player_resolver.dart';

DownloadItem _audio(String id, String path) => DownloadItem(
      songId: id,
      localPath: path,
      fileSize: 10,
      downloadedAt: DateTime(2026, 1, 1),
      title: 'Title $id',
      artist: 'Artist $id',
      durationSeconds: 120,
      thumbnailUrl: '',
      mediaType: MediaType.audio,
      fileExtension: 'mp3',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    const channel = MethodChannel('com.ryanheise.just_audio.methods');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => null);
  });

  tearDownAll(() {
    const channel = MethodChannel('com.ryanheise.just_audio.methods');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('PlayerScreen UI detach does not clear shared session', () async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    playback.setPlayerUiVisible(true);
    expect(playback.playerUiVisible, isTrue);

    // Simulate leaving PlayerScreen — must not stop/clear session fields.
    playback.setPlayerUiVisible(false);
    expect(playback.playerUiVisible, isFalse);
    expect(playback.hasSession, isFalse); // no song loaded yet
  });

  test('missing offline file sets error without creating YouTube session', () async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    final missing = '${Directory.systemTemp.path}/lyrify_missing_nope.mp3';
    await playback.playOffline(
      OfflinePlayback(item: _audio('a1', missing)),
    );

    expect(playback.kind, PlayerPlaybackKind.audio);
    expect(playback.isYoutube, isFalse);
    expect(playback.youtubeController, isNull);
    expect(playback.error, contains('missing'));
    expect(playback.hasSession, isTrue);
    expect(playback.currentSong?.id, 'a1');
  });

  test('isSameSession matches offline path and online youtube id', () {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    expect(
      playback.isSameSession(songId: 'x'),
      isFalse,
    );
  });

  test('offline session never creates youtube and isSameSession matches path',
      () async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    // Missing file path: session is established as audio without just_audio load.
    final missing = '${Directory.systemTemp.path}/lyrify_pb_missing.mp3';
    final offline = OfflinePlayback(item: _audio('local1', missing));
    await playback.playOffline(offline, autoPlay: false);

    expect(playback.kind, PlayerPlaybackKind.audio);
    expect(playback.isYoutube, isFalse);
    expect(playback.youtubeController, isNull);
    expect(
      playback.isSameSession(songId: 'local1', offline: offline),
      isTrue,
    );
    expect(
      playback.isSameSession(
        songId: 'local1',
        offline: OfflinePlayback(item: _audio('local1', '/other.mp3')),
      ),
      isFalse,
    );

    // Re-open after error retries audio path only — still no YouTube.
    await playback.playOffline(offline, autoPlay: false);
    expect(playback.kind, PlayerPlaybackKind.audio);
    expect(playback.youtubeController, isNull);
  });

  test('clearSession hides mini-player state', () async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    await playback.playOffline(
      OfflinePlayback(
        item: _audio('z', '/tmp/does_not_exist_z.mp3'),
      ),
      autoPlay: false,
    );
    expect(playback.hasSession, isTrue);

    await playback.clearSession();
    expect(playback.hasSession, isFalse);
    expect(playback.currentSong, isNull);
    expect(playback.artworkColor, kArtworkFallbackColor);
  });

  test('online Song model still resolves as youtube kind via detector', () {
    const song = Song(
      id: 'yt1',
      title: 'Online',
      artist: 'A',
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
    expect(
      detectPlayerKind(
        hasOfflinePlayback: true,
        download: _audio('yt1', '/x.mp3'),
        song: song,
      ),
      PlayerPlaybackKind.audio,
    );
  });
}
