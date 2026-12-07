import 'dart:async';
import 'dart:io';

import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:youtube_player/youtube_player.dart' as yt;

import '../data/models/download_item.dart';
import '../data/models/song.dart';
import '../ui/player/artwork_color.dart';
import '../ui/player/offline_playback.dart';
import '../ui/player/player_resolver.dart';

/// App-level playback engine. Survives PlayerScreen navigation.
///
/// Owns the single [AudioPlayer] and optional [YoutubePlayerController].
/// PlayerScreen / MiniPlayer are UI only — they must not dispose these.
class PlaybackController extends ChangeNotifier {
  PlaybackController({AudioPlayer? audioPlayer})
      : _audioPlayer = audioPlayer ?? AudioPlayer() {
    _positionSub = _audioPlayer.positionStream.listen((position) {
      _position = position;
      notifyListeners();
    });
    _stateSub = _audioPlayer.playerStateStream.listen((state) {
      if (_kind == PlayerPlaybackKind.audio) {
        _playing = state.playing;
        notifyListeners();
      }
    });
    _ytStateSub = null;
  }

  final AudioPlayer _audioPlayer;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<yt.YoutubeVideoState>? _ytStateSub;
  StreamSubscription<yt.YoutubePlayerValue>? _ytValueSub;

  Song? _currentSong;
  PlayerPlaybackKind? _kind;
  OfflinePlayback? _offline;
  String? _error;
  bool _initializing = false;
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  int _loadEpoch = 0;

  /// True while full PlayerScreen UI is mounted (controls YouTube host placement).
  bool _playerUiVisible = false;

  yt.YoutubePlayerController? _youtube;
  Color _artworkColor = kArtworkFallbackColor;
  String? _artworkColorKey;

  // --- Public getters -------------------------------------------------------

  AudioPlayer get audioPlayer => _audioPlayer;
  yt.YoutubePlayerController? get youtubeController => _youtube;

  Song? get currentSong => _currentSong;
  PlayerPlaybackKind? get kind => _kind;
  OfflinePlayback? get offlinePlayback => _offline;
  String? get error => _error;
  bool get initializing => _initializing;
  bool get playing => _playing;
  Duration get position => _position;
  Duration get duration => _duration;
  bool get hasSession => _currentSong != null && _kind != null;
  bool get isOfflineAudio => _kind == PlayerPlaybackKind.audio;
  bool get isYoutube => _kind == PlayerPlaybackKind.youtube;
  bool get playerUiVisible => _playerUiVisible;
  Color get artworkColor => _artworkColor;

  List<String> get offlineQueueIds =>
      _offline?.queueSongIds ?? const <String>[];

  int get offlineQueueIndex {
    final id = _currentSong?.id;
    if (id == null) return -1;
    return offlineQueueIndexOf(offlineQueueIds, id);
  }

  bool get canPrevOffline =>
      canNavigateOfflineQueue(offlineQueueIds, offlineQueueIndex);
  bool get canNextOffline =>
      canNavigateOfflineQueue(offlineQueueIds, offlineQueueIndex);

  Stream<Duration>? get positionStream {
    switch (_kind) {
      case PlayerPlaybackKind.audio:
        return _audioPlayer.positionStream;
      case PlayerPlaybackKind.youtube:
        return _youtube?.videoStateStream.map((s) => s.position);
      case PlayerPlaybackKind.video:
      case null:
        return null;
    }
  }

  /// Whether [songId]/[offline] matches the already-loaded session.
  bool isSameSession({
    required String songId,
    OfflinePlayback? offline,
  }) {
    if (_currentSong?.id != songId || _kind == null) return false;
    if (offline != null) {
      return _kind == PlayerPlaybackKind.audio &&
          _offline?.item.localPath == offline.item.localPath;
    }
    return _offline == null && _kind == PlayerPlaybackKind.youtube;
  }

  // --- Player UI attachment (does not stop playback) ------------------------

  void setPlayerUiVisible(bool visible) {
    if (_playerUiVisible == visible) return;
    _playerUiVisible = visible;
    notifyListeners();
  }

  // --- Load / play ----------------------------------------------------------

  /// Load and play an online (typically YouTube) song.
  Future<void> playSong(
    Song song, {
    bool autoPlay = true,
  }) async {
    final epoch = ++_loadEpoch;

    // Same YouTube song already loaded — attach only, do not restart.
    if (_currentSong?.id == song.id &&
        _kind == PlayerPlaybackKind.youtube &&
        _youtube != null &&
        (_error == null)) {
      _currentSong = song;
      notifyListeners();
      unawaited(_refreshArtworkColor(song.thumbnailUrl));
      return;
    }

    await _tearDownMedia(keepAudioPlayer: true);
    if (epoch != _loadEpoch) return;

    _currentSong = song;
    _offline = null;
    _error = null;
    _initializing = true;
    _position = Duration.zero;
    _duration = song.duration ?? Duration.zero;
    _playing = false;
    notifyListeners();
    unawaited(_refreshArtworkColor(song.thumbnailUrl));

    final videoId = song.youtubeVideoId;
    if (videoId == null || videoId.isEmpty) {
      _kind = PlayerPlaybackKind.youtube;
      _initializing = false;
      _error = 'Missing YouTube video id.';
      notifyListeners();
      return;
    }

    final controller = yt.YoutubePlayerController.fromVideoId(
      videoId: videoId,
      autoPlay: autoPlay,
      // Native chrome off — Lyrify transport + YoutubeDisplayPlayer overlay.
      params: const yt.YoutubePlayerParams(
        showControls: false,
        showFullscreenButton: false,
        mute: false,
        appId: 'com.example.lyrify_app',
      ),
    );

    if (epoch != _loadEpoch) {
      controller.close();
      return;
    }

    await _ytStateSub?.cancel();
    await _ytValueSub?.cancel();
    _ytStateSub = controller.videoStateStream.listen((state) {
      _position = state.position;
      final metaDuration = controller.metadata.duration;
      if (metaDuration > Duration.zero) {
        _duration = metaDuration;
      }
      notifyListeners();
    });
    _ytValueSub = controller.listen((value) {
      if (_kind != PlayerPlaybackKind.youtube) return;
      _playing = value.playerState == yt.PlayerState.playing ||
          value.playerState == yt.PlayerState.buffering;
      final metaDuration = value.metaData.duration;
      if (metaDuration > Duration.zero) {
        _duration = metaDuration;
      }
      notifyListeners();
    });

    _youtube = controller;
    _kind = PlayerPlaybackKind.youtube;
    _playing = autoPlay;
    _initializing = false;
    _error = null;
    notifyListeners();
  }

  /// Load and play a local downloaded MP3. Never initializes YouTube.
  ///
  /// Latest-request-wins via [_loadEpoch]: stale loads must not mutate
  /// song/error/playing after a newer [playOffline] has started.
  Future<void> playOffline(
    OfflinePlayback offline, {
    bool autoPlay = true,
  }) async {
    final song = offline.toSong();
    final path = offline.localPath;

    // Same local file already loaded — keep position, do not restart.
    if (_currentSong?.id == song.id &&
        _kind == PlayerPlaybackKind.audio &&
        _offline?.item.localPath == path &&
        _error == null &&
        !_initializing) {
      _currentSong = song;
      _offline = offline;
      notifyListeners();
      unawaited(_refreshArtworkColor(song.thumbnailUrl));
      return;
    }

    final epoch = ++_loadEpoch;

    // Claim queue/UI metadata synchronously so rapid Next/Previous advances
    // before any await (stale loads still gated by [epoch]).
    _currentSong = song;
    _offline = offline;
    _kind = PlayerPlaybackKind.audio;
    _error = null;
    _initializing = true;
    _position = Duration.zero;
    _duration = song.duration ?? Duration.zero;
    _playing = false;
    notifyListeners();
    unawaited(_refreshArtworkColor(song.thumbnailUrl));

    await _tearDownMedia(keepAudioPlayer: true);
    if (!_isActiveLoad(epoch)) return;

    final exists = path.trim().isNotEmpty && await File(path).exists();
    if (!_isActiveLoad(epoch)) return;

    if (!exists) {
      _initializing = false;
      _error = 'Downloaded audio file is missing.';
      notifyListeners();
      return;
    }

    try {
      final duration = await _audioPlayer.setFilePath(path);
      if (!_isActiveLoad(epoch)) return;

      _duration = duration ?? offline.item.duration;
      _initializing = false;
      _error = null;
      notifyListeners();

      if (autoPlay) {
        await _audioPlayer.play();
        if (!_isActiveLoad(epoch)) return;
        _playing = true;
        notifyListeners();
      }
    } catch (_) {
      if (!_isActiveLoad(epoch)) return;
      _initializing = false;
      _playing = false;
      _error = 'Could not play the downloaded audio.';
      notifyListeners();
    }
  }

  bool _isActiveLoad(int epoch) => epoch == _loadEpoch;

  Future<void> togglePlayPause() async {
    if (_kind == PlayerPlaybackKind.audio) {
      if (_audioPlayer.playing) {
        await _audioPlayer.pause();
        _playing = false;
      } else {
        await _audioPlayer.play();
        _playing = true;
      }
      notifyListeners();
      return;
    }
    if (_kind == PlayerPlaybackKind.youtube) {
      final yt = _youtube;
      if (yt == null) return;
      if (_playing) {
        yt.pauseVideo();
        _playing = false;
      } else {
        yt.playVideo();
        _playing = true;
      }
      notifyListeners();
    }
  }

  Future<void> seekFraction(double value) async {
    if (_duration.inMilliseconds <= 0) return;
    final position = Duration(
      milliseconds: (value.clamp(0.0, 1.0) * _duration.inMilliseconds).round(),
    );
    await seekTo(position);
  }

  Future<void> seekTo(Duration position) async {
    if (_kind == PlayerPlaybackKind.audio) {
      await _audioPlayer.seek(position);
      _position = position;
      notifyListeners();
      return;
    }
    if (_kind == PlayerPlaybackKind.youtube) {
      _youtube?.seekTo(
        seconds: position.inMilliseconds / 1000.0,
        allowSeekAhead: true,
      );
      _position = position;
      notifyListeners();
    }
  }

  Future<void> playOfflineAtIndex(
    int index,
    DownloadItem? Function(String id) resolveItem, {
    bool autoPlay = true,
  }) async {
    final ids = offlineQueueIds;
    if (index < 0 || index >= ids.length) return;
    final item = resolveItem(ids[index]);
    if (item == null) return;
    await playOffline(
      OfflinePlayback(item: item, queueSongIds: ids),
      autoPlay: autoPlay,
    );
  }

  Future<void> playPrevOffline(
    DownloadItem? Function(String id) resolveItem,
  ) async {
    // Snapshot queue against the currently claimed song (sync metadata).
    final ids = offlineQueueIds;
    final id = previousOfflineSongId(ids, offlineQueueIndex);
    if (id == null) return;
    final item = resolveItem(id);
    if (item == null) return;
    await playOffline(
      OfflinePlayback(item: item, queueSongIds: ids),
    );
  }

  Future<void> playNextOffline(
    DownloadItem? Function(String id) resolveItem,
  ) async {
    final ids = offlineQueueIds;
    final id = nextOfflineSongId(ids, offlineQueueIndex);
    if (id == null) return;
    final item = resolveItem(id);
    if (item == null) return;
    await playOffline(
      OfflinePlayback(item: item, queueSongIds: ids),
    );
  }

  /// Clears the session (used rarely; not on PlayerScreen dispose).
  Future<void> clearSession() async {
    ++_loadEpoch;
    await _tearDownMedia(keepAudioPlayer: true);
    _currentSong = null;
    _kind = null;
    _offline = null;
    _error = null;
    _initializing = false;
    _playing = false;
    _position = Duration.zero;
    _duration = Duration.zero;
    _artworkColor = kArtworkFallbackColor;
    _artworkColorKey = null;
    notifyListeners();
  }

  /// Seeds an offline session without touching [AudioPlayer] (widget tests).
  @visibleForTesting
  void debugSeedOfflineSession(OfflinePlayback offline) {
    final song = offline.toSong();
    _currentSong = song;
    _offline = offline;
    _kind = PlayerPlaybackKind.audio;
    _error = null;
    _initializing = false;
    _playing = false;
    _position = Duration.zero;
    _duration = song.duration ?? Duration.zero;
    _artworkColor = kArtworkFallbackColor;
    _artworkColorKey = song.thumbnailUrl.trim();
    notifyListeners();
  }

  /// Seeds an online YouTube session without creating a real iframe (widget tests).
  @visibleForTesting
  void debugSeedYoutubeSession(Song song, {Duration position = Duration.zero}) {
    _currentSong = song;
    _offline = null;
    _kind = PlayerPlaybackKind.youtube;
    _youtube = null;
    _error = null;
    _initializing = false;
    _playing = false;
    _position = position;
    _duration = song.duration ?? Duration.zero;
    _artworkColor = kArtworkFallbackColor;
    _artworkColorKey = song.thumbnailUrl.trim();
    notifyListeners();
  }

  Future<void> _tearDownMedia({required bool keepAudioPlayer}) async {
    await _ytStateSub?.cancel();
    _ytStateSub = null;
    await _ytValueSub?.cancel();
    _ytValueSub = null;
    final youtube = _youtube;
    _youtube = null;
    youtube?.close();

    try {
      await _audioPlayer.stop().timeout(const Duration(milliseconds: 250));
    } catch (_) {
      // Platform channel may be absent / hang in unit tests.
    }
    // Keep the AudioPlayer instance itself alive across song changes.
    if (!keepAudioPlayer) {
      // reserved for app dispose
    }
  }

  Future<void> _refreshArtworkColor(String? thumbnailUrl) async {
    final key = thumbnailUrl?.trim() ?? '';
    if (key == _artworkColorKey) return;
    _artworkColorKey = key;
    final provider = artworkImageProvider(key);
    final color = await deriveArtworkBackgroundColor(provider);
    if (_artworkColorKey != key) return;
    _artworkColor = color;
    notifyListeners();
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _stateSub?.cancel();
    _ytStateSub?.cancel();
    _ytValueSub?.cancel();
    _youtube?.close();
    _youtube = null;
    try {
      // ignore: discarded_futures — ChangeNotifier.dispose is sync.
      _audioPlayer.dispose();
    } catch (_) {
      // Platform channel may be absent in unit tests.
    }
    super.dispose();
  }
}
