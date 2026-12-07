import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lyrify_app/data/models/download_item.dart';
import 'package:lyrify_app/data/models/media_type.dart';
import 'package:lyrify_app/providers/playback_controller.dart';
import 'package:lyrify_app/ui/player/offline_playback.dart';
import 'package:lyrify_app/ui/player/player_resolver.dart';

DownloadItem _item(String id, {String? path}) => DownloadItem(
      songId: id,
      localPath: path ?? '${Directory.systemTemp.path}/lyrify_missing_$id.mp3',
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

  test('downloaded song resolves to local audio never youtube', () {
    final item = _item('d1');
    final offline = OfflinePlayback(
      item: item,
      queueSongIds: const ['d1', 'd2', 'd3'],
    );
    final song = offline.toSong();
    expect(song.isYoutube, isFalse);
    expect(
      detectPlayerKind(
        hasOfflinePlayback: true,
        download: item,
        song: song,
      ),
      PlayerPlaybackKind.audio,
    );
  });

  test('previous/next update queue index and current song metadata', () async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    final queue = ['a', 'b', 'c'];
    final items = {
      for (final id in queue) id: _item(id),
    };

    await playback.playOffline(
      OfflinePlayback(item: items['b']!, queueSongIds: queue),
      autoPlay: false,
    );

    expect(playback.currentSong?.id, 'b');
    expect(playback.currentSong?.title, 'Title b');
    expect(playback.offlineQueueIndex, 1);
    expect(playback.kind, PlayerPlaybackKind.audio);
    expect(playback.youtubeController, isNull);

    await playback.playNextOffline((id) => items[id]);
    expect(playback.currentSong?.id, 'c');
    expect(playback.currentSong?.title, 'Title c');
    expect(playback.offlineQueueIndex, 2);
    expect(playback.youtubeController, isNull);

    await playback.playPrevOffline((id) => items[id]);
    expect(playback.currentSong?.id, 'b');
    expect(playback.offlineQueueIndex, 1);
    expect(playback.isOfflineAudio, isTrue);
  });

  test('UI detach after next still keeps shared session', () async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    final queue = ['x', 'y'];
    final items = {for (final id in queue) id: _item(id)};

    await playback.playOffline(
      OfflinePlayback(item: items['x']!, queueSongIds: queue),
      autoPlay: false,
    );
    playback.setPlayerUiVisible(true);
    await playback.playNextOffline((id) => items[id]);
    playback.setPlayerUiVisible(false);

    expect(playback.hasSession, isTrue);
    expect(playback.currentSong?.id, 'y');
    expect(playback.playing, isFalse); // autoPlay false on missing file path
  });

  test('rapid overlapping playOffline keeps latest song (A→B→C→D)', () async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    final a = OfflinePlayback(item: _item('a'));
    final b = OfflinePlayback(item: _item('b'));
    final c = OfflinePlayback(item: _item('c'));
    final d = OfflinePlayback(item: _item('d'));

    // Fire without awaiting between calls — exercises latest-request-wins.
    final f1 = playback.playOffline(a, autoPlay: false);
    final f2 = playback.playOffline(b, autoPlay: false);
    final f3 = playback.playOffline(c, autoPlay: false);
    final f4 = playback.playOffline(d, autoPlay: false);
    await Future.wait([f1, f2, f3, f4]);

    expect(playback.currentSong?.id, 'd');
    expect(playback.currentSong?.title, 'Title d');
    expect(playback.kind, PlayerPlaybackKind.audio);
    expect(playback.youtubeController, isNull);
    // Stale A/B/C failures must not stick; only D's missing-file error is valid.
    expect(playback.error, contains('missing'));
  });

  test('rapid next advances queue to final song', () async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    final queue = ['a', 'b', 'c', 'd'];
    final items = {for (final id in queue) id: _item(id)};

    await playback.playOffline(
      OfflinePlayback(item: items['a']!, queueSongIds: queue),
      autoPlay: false,
    );

    final f1 = playback.playNextOffline((id) => items[id]);
    final f2 = playback.playNextOffline((id) => items[id]);
    final f3 = playback.playNextOffline((id) => items[id]);
    await Future.wait([f1, f2, f3]);

    expect(playback.currentSong?.id, 'd');
    expect(playback.offlineQueueIndex, 3);
  });

  test('rapid previous advances queue to first song', () async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    final queue = ['a', 'b', 'c', 'd'];
    final items = {for (final id in queue) id: _item(id)};

    await playback.playOffline(
      OfflinePlayback(item: items['d']!, queueSongIds: queue),
      autoPlay: false,
    );

    final f1 = playback.playPrevOffline((id) => items[id]);
    final f2 = playback.playPrevOffline((id) => items[id]);
    final f3 = playback.playPrevOffline((id) => items[id]);
    await Future.wait([f1, f2, f3]);

    expect(playback.currentSong?.id, 'a');
    expect(playback.offlineQueueIndex, 0);
  });

  test('stale playOffline does not overwrite newer claimed song', () async {
    final playback = PlaybackController();
    addTearDown(playback.dispose);

    final stale = OfflinePlayback(item: _item('stale'));
    final latest = OfflinePlayback(item: _item('latest'));

    final staleFuture = playback.playOffline(stale, autoPlay: false);
    await playback.playOffline(latest, autoPlay: false);
    await staleFuture;

    expect(playback.currentSong?.id, 'latest');
    expect(playback.currentSong?.title, 'Title latest');
    expect(playback.error, contains('missing'));
  });
}
