import 'dart:async';
import 'dart:io';

import 'package:chewie/chewie.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:video_player/video_player.dart';
import '../../data/models/download_item.dart';
import '../../data/models/media_type.dart';
import '../../data/models/song.dart';
import '../../providers/catalog_provider.dart';
import '../../providers/download_provider.dart';
import '../../providers/lyrics_provider.dart';
import '../../providers/playback_controller.dart';
import 'artwork_color.dart';
import '../widgets/section_header.dart';
import '../widgets/song_card.dart';
import 'lyrics_preview.dart';
import 'offline_playback.dart';
import 'player_resolver.dart';
import 'player_transport_controls.dart';
import 'youtube_display_player.dart';

void _playerRecsDebug(String message) {
  if (kDebugMode) {
    debugPrint('[PLAYER_RECS_DEBUG] $message');
  }
}

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({
    super.key,
    required this.songId,
    this.initialSong,
    this.offlinePlayback,
  });

  final String songId;
  final Song? initialSong;

  /// When set, forces local MP3 playback (Downloads entry).
  final OfflinePlayback? offlinePlayback;

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  /// Legacy MP4 only — not part of the shared music session.
  VideoPlayerController? _videoController;
  ChewieController? _chewieController;

  String? _localError;
  bool _legacyInitializing = false;
  PlayerPlaybackKind? _legacyKind;
  int _bootstrapEpoch = 0;
  PlaybackController? _playback;
  final ScrollController _scrollController = ScrollController();

  /// Bumps when the online route song changes so recommendation cards rebuild.
  int _recsGeneration = 0;

  bool get _routeOffline => widget.offlinePlayback != null;

  @override
  void initState() {
    super.initState();
    _playerRecsDebug('PLAYER init songId=${widget.songId}');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _playback = context.read<PlaybackController>();
      _playback!.setPlayerUiVisible(true);
      _scrollPlayerToTop();
      _bootstrap();
    });
  }

  @override
  void didUpdateWidget(covariant PlayerScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final songChanged = oldWidget.songId != widget.songId;
    final offlineChanged =
        oldWidget.offlinePlayback?.item.localPath !=
            widget.offlinePlayback?.item.localPath ||
        oldWidget.offlinePlayback?.item.songId !=
            widget.offlinePlayback?.item.songId;
    if (songChanged || offlineChanged) {
      _playerRecsDebug(
        'PLAYER didUpdateWidget ${oldWidget.songId}→${widget.songId}',
      );
      if (songChanged) {
        _recsGeneration++;
        _scrollPlayerToTop();
      }
      unawaited(_onSongChanged());
    }
  }

  void _scrollPlayerToTop() {
    void jump() {
      if (!mounted) return;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    }

    jump();
    WidgetsBinding.instance.addPostFrameCallback((_) => jump());
  }

  Future<void> _onSongChanged() async {
    // Yield out of didUpdateWidget / route rebuild before notifying providers.
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;

    final playback = context.read<PlaybackController>();
    _playerRecsDebug(
      'PLAYBACK currentSongId=${playback.currentSong?.id} '
      'route=${widget.songId}',
    );
    // Prev/Next already switched the shared session + synced the route.
    // Skip clearCurrent flash / full rebuild when we're already on this song.
    if (playback.hasSession &&
        playback.currentSong?.id == widget.songId &&
        (widget.offlinePlayback == null ||
            playback.isSameSession(
              songId: widget.songId,
              offline: widget.offlinePlayback,
            ))) {
      final song = playback.currentSong;
      if (song != null) {
        unawaited(context.read<LyricsProvider>().loadForSong(song));
      }
      _scrollPlayerToTop();
      if (mounted) setState(() {});
      return;
    }

    final epoch = ++_bootstrapEpoch;
    context.read<LyricsProvider>().clearCurrent();
    await _disposeLegacyMp4();
    if (!mounted || epoch != _bootstrapEpoch) return;
    setState(() {
      _localError = null;
      _legacyInitializing = false;
      _legacyKind = null;
    });
    await _bootstrap(epoch: epoch);
    if (!mounted || epoch != _bootstrapEpoch) return;
    _scrollPlayerToTop();
  }

  Song? _resolveSong() {
    final catalog = context.read<CatalogProvider>();
    final song = resolvePlayerSong(
      songId: widget.songId,
      offlinePlayback: widget.offlinePlayback,
      initialSong: widget.initialSong,
      cachedSong: catalog.songById(widget.songId),
      downloadedItem: context.read<DownloadProvider>().itemFor(widget.songId),
    );
    if (song != null && widget.initialSong != null) {
      catalog.cacheSong(song);
    }
    return song;
  }

  Future<void> _bootstrap({int? epoch}) async {
    final bootEpoch = epoch ?? ++_bootstrapEpoch;
    final playback = context.read<PlaybackController>();
    final song = _resolveSong();
    if (song == null) {
      if (!mounted || bootEpoch != _bootstrapEpoch) return;
      setState(() {
        _localError = 'Song not found';
        _legacyInitializing = false;
      });
      return;
    }

    if (bootEpoch != _bootstrapEpoch) return;

    final download =
        widget.offlinePlayback?.item ??
        context.read<DownloadProvider>().itemFor(song.id);
    final kind = detectPlayerKind(
      hasOfflinePlayback: _routeOffline,
      download: download,
      song: song,
    );

    unawaited(context.read<LyricsProvider>().loadForSong(song));

    if (bootEpoch != _bootstrapEpoch) return;

    // Attach to existing shared session without restarting.
    if (playback.isSameSession(
          songId: song.id,
          offline: widget.offlinePlayback,
        ) ||
        (widget.offlinePlayback == null &&
            playback.currentSong?.id == song.id &&
            playback.kind == kind &&
            kind != PlayerPlaybackKind.video)) {
      if (widget.offlinePlayback != null) {
        await playback.playOffline(widget.offlinePlayback!, autoPlay: false);
      }
      if (!mounted || bootEpoch != _bootstrapEpoch) return;
      // Same session already playing — count as meaningful open (debounced).
      if (playback.error == null) {
        context.read<CatalogProvider>().rememberPlayed(song);
      }
      setState(() {
        _legacyKind = null;
        _localError = null;
        _legacyInitializing = false;
      });
      return;
    }

    switch (kind) {
      case PlayerPlaybackKind.audio:
        if (widget.offlinePlayback != null) {
          await playback.playOffline(widget.offlinePlayback!);
        } else if (download != null && download.isAudio) {
          await playback.playOffline(
            OfflinePlayback(
              item: download,
              queueSongIds: context
                  .read<DownloadProvider>()
                  .downloads
                  .where((d) => d.isAudio)
                  .map((d) => d.songId)
                  .toList(growable: false),
            ),
          );
        } else {
          if (!mounted || bootEpoch != _bootstrapEpoch) return;
          setState(() {
            _localError = 'Downloaded audio file is missing.';
          });
          return;
        }
        if (!mounted || bootEpoch != _bootstrapEpoch) return;
        // Count only when session is established (missing-file still "started"
        // offline intent; fatal "Could not play" skips history).
        final audioError = playback.error;
        if (audioError == null || audioError.contains('missing')) {
          context.read<CatalogProvider>().rememberPlayed(song);
        }
        setState(() {
          _legacyKind = null;
          _localError = audioError;
          _legacyInitializing = false;
        });
        return;
      case PlayerPlaybackKind.youtube:
        await playback.playSong(song, autoPlay: true);
        if (!mounted || bootEpoch != _bootstrapEpoch) return;
        if (playback.error == null) {
          context.read<CatalogProvider>().rememberPlayed(song);
        }
        setState(() {
          _legacyKind = null;
          _localError = playback.error;
          _legacyInitializing = false;
        });
        return;
      case PlayerPlaybackKind.video:
        setState(() {
          _legacyKind = PlayerPlaybackKind.video;
          _legacyInitializing = true;
          _localError = null;
        });
        await _initMp4(song, download, bootEpoch: bootEpoch);
        if (!mounted || bootEpoch != _bootstrapEpoch) return;
        if (_localError == null && _chewieController != null) {
          context.read<CatalogProvider>().rememberPlayed(song);
        }
        return;
    }
  }

  /// Keep route songId in sync after offline queue navigation so deep links /
  /// back stack match the shared session — without remounting a new engine.
  void _syncRouteToPlayback() {
    if (!mounted) return;
    final playback = context.read<PlaybackController>();
    final song = playback.currentSong;
    if (song == null) return;

    unawaited(context.read<LyricsProvider>().loadForSong(song));

    if (song.id == widget.songId &&
        (widget.offlinePlayback == null ||
            widget.offlinePlayback?.item.localPath ==
                playback.offlinePlayback?.item.localPath)) {
      return;
    }

    final offline = playback.offlinePlayback;
    if (offline != null) {
      context.replace('/player/${song.id}', extra: offline);
    } else {
      context.replace('/player/${song.id}', extra: song);
    }
  }

  /// Online recommendation tap — same shared [PlaybackController], route replace.
  void _openRecommendedSong(Song song) {
    _playerRecsDebug('TAP id=${song.id} title=${song.title}');
    final catalog = context.read<CatalogProvider>();
    final playback = context.read<PlaybackController>();
    catalog.cacheSong(song);
    // Start playback immediately so session matches the new route (latest-wins).
    unawaited(playback.playSong(song, autoPlay: true));
    _recsGeneration++;
    _scrollPlayerToTop();
    _playerRecsDebug('NAVIGATED songId=${song.id}');
    _playerRecsDebug(
      'PLAYBACK currentSongId=${playback.currentSong?.id}',
    );
    context.replace('/player/${song.id}', extra: song);
  }

  Future<void> _disposeLegacyMp4() async {
    final chewie = _chewieController;
    final video = _videoController;
    _chewieController = null;
    _videoController = null;
    chewie?.dispose();
    await video?.dispose();
  }

  Future<void> _initMp4(
    Song song,
    DownloadItem? download, {
    int? bootEpoch,
  }) async {
    if (_routeOffline) return;

    final localPath = download?.isVideo == true
        ? download!.localPath
        : context.read<DownloadProvider>().localPathFor(song.id);
    final hasLocal = localPath != null && await File(localPath).exists();

    if (!hasLocal && (song.videoUrl == null || song.videoUrl!.isEmpty)) {
      setState(() {
        _legacyInitializing = false;
        _localError = 'No playable MP4 source found.';
      });
      return;
    }

    final videoController = hasLocal
        ? VideoPlayerController.file(File(localPath))
        : VideoPlayerController.networkUrl(Uri.parse(song.videoUrl!));

    try {
      await videoController.initialize();
      if (!mounted || (bootEpoch != null && bootEpoch != _bootstrapEpoch)) {
        await videoController.dispose();
        return;
      }

      final chewieController = ChewieController(
        videoPlayerController: videoController,
        autoPlay: true,
        looping: false,
        allowFullScreen: true,
        allowMuting: true,
        showControls: false,
        materialProgressColors: ChewieProgressColors(
          playedColor: Theme.of(context).colorScheme.primary,
          handleColor: Theme.of(context).colorScheme.primary,
          backgroundColor: Colors.white24,
          bufferedColor: Colors.white38,
        ),
      );

      setState(() {
        _videoController = videoController;
        _chewieController = chewieController;
        _legacyInitializing = false;
        _localError = null;
      });
    } catch (_) {
      await videoController.dispose();
      if (!mounted || (bootEpoch != null && bootEpoch != _bootstrapEpoch)) {
        return;
      }
      setState(() {
        _legacyInitializing = false;
        _localError = hasLocal
            ? 'Could not play the downloaded video.'
            : 'Could not load video. Check your connection.';
      });
    }
  }

  Future<void> _onDownloadPressed(Song song) async {
    if (!song.canDownload) return;
    final downloads = context.read<DownloadProvider>();
    if (downloads.isDownloading(song.id)) return;

    await downloads.download(song);
    if (!mounted) return;

    if (downloads.isDownloaded(song.id)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            song.canDownloadAudio
                ? 'MP3 saved for offline playback'
                : 'Saved for offline playback',
          ),
        ),
      );
      return;
    }

    final failed = downloads.activeFor(song.id);
    if (failed?.status == ActiveDownloadStatus.failed) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failed?.error ?? 'Download failed')),
      );
    }
  }

  Future<void> _onDeletePressed(Song song) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete download?'),
        content: Text('Remove "${song.title}" from this device?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    final playback = context.read<PlaybackController>();
    final wasSharedAudio =
        playback.currentSong?.id == song.id && playback.isOfflineAudio;
    await context.read<DownloadProvider>().delete(song.id);
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Download deleted')),
    );

    if (_routeOffline || wasSharedAudio) {
      await playback.clearSession();
      if (context.canPop()) context.pop();
      return;
    }

    if (!song.isYoutube) {
      setState(() {
        _legacyInitializing = true;
        _localError = null;
        _legacyKind = PlayerPlaybackKind.video;
      });
      await _disposeLegacyMp4();
      await _initMp4(song, null);
    }
  }

  @override
  void dispose() {
    // Detach UI only — do NOT stop shared playback / dispose AudioPlayer.
    // Defer visibility clear: route replace unmounts during a locked tree, and
    // notifying providers synchronously from dispose asserts in Flutter.
    final playback = _playback;
    _playback = null;
    if (playback != null) {
      scheduleMicrotask(() {
        try {
          playback.setPlayerUiVisible(false);
        } catch (_) {}
      });
    }
    _scrollController.dispose();
    _chewieController?.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Select stable fields so position ticks do not rebuild the whole scroll UI.
    final sessionSongId = context.select<PlaybackController, String?>(
      (p) => p.currentSong?.id,
    );
    final sessionTitle = context.select<PlaybackController, String?>(
      (p) => p.currentSong?.title,
    );
    final sessionArtist = context.select<PlaybackController, String?>(
      (p) => p.currentSong?.artist,
    );
    final sessionThumb = context.select<PlaybackController, String?>(
      (p) => p.currentSong?.thumbnailUrl,
    );
    final kindSelected = context.select<PlaybackController, PlayerPlaybackKind?>(
      (p) => p.kind,
    );
    final initializingSelected =
        context.select<PlaybackController, bool>((p) => p.initializing);
    final errorSelected =
        context.select<PlaybackController, String?>((p) => p.error);
    final artworkColor = context.select<PlaybackController, Color>(
      (p) => p.artworkColor,
    );
    final hasSession =
        context.select<PlaybackController, bool>((p) => p.hasSession);
    final isOfflineAudio =
        context.select<PlaybackController, bool>((p) => p.isOfflineAudio);
    final isYoutube =
        context.select<PlaybackController, bool>((p) => p.isYoutube);
    final playerUiVisible =
        context.select<PlaybackController, bool>((p) => p.playerUiVisible);

    final playback = context.read<PlaybackController>();
    final catalog = context.watch<CatalogProvider>();
    final downloads = context.watch<DownloadProvider>();
    final lyrics = context.watch<LyricsProvider>();

    _playerRecsDebug(
      'PLAYER build songId=${widget.songId} '
      'session=$sessionSongId recsGen=$_recsGeneration',
    );

    // Shared session is the display source of truth (fixes Prev/Next collapse).
    final usingSharedMusic = hasSession &&
        sessionSongId != null &&
        (isOfflineAudio || isYoutube);

    // Prefer route song while session catches up after a recommendation tap so
    // title/recs never stay locked on the previous song.
    final routeSong = _resolveSong() ?? catalog.songById(widget.songId);
    final song = usingSharedMusic
        ? (playback.currentSong?.id == widget.songId
            ? playback.currentSong
            : (routeSong ?? playback.currentSong))
        : routeSong;

    final sharedActive = usingSharedMusic;
    final kind = sharedActive ? kindSelected : _legacyKind;
    final initializing =
        sharedActive ? initializingSelected : _legacyInitializing;
    final error = sharedActive ? (errorSelected ?? _localError) : _localError;
    final playingOffline = sharedActive && isOfflineAudio;
    final offlineAudioUi =
        playingOffline || _routeOffline || kind == PlayerPlaybackKind.audio;
    final showTransport = sharedActive && (isOfflineAudio || isYoutube);
    // Online YouTube player: compact transport, Lyrics CTA, M4.8 recs.
    final onlineYoutubeUi =
        showTransport && isYoutube && !isOfflineAudio && !_routeOffline;

    final downloaded = song != null && downloads.isDownloaded(song.id);
    final active = song == null ? null : downloads.activeFor(song.id);
    final downloading = active?.status == ActiveDownloadStatus.downloading;
    final downloadFailed = active?.status == ActiveDownloadStatus.failed;
    final showDownloadActions = song != null &&
        (song.canDownload || downloaded || downloading || downloadFailed);

    final sessionMatchesRoute =
        usingSharedMusic && sessionSongId == widget.songId;
    final bg = sessionMatchesRoute ? artworkColor : kArtworkFallbackColor;
    final displayTitle = song?.title ??
        (sessionMatchesRoute ? sessionTitle : null) ??
        'Player';
    final displayArtist = song?.artist ??
        (sessionMatchesRoute ? sessionArtist : null) ??
        '';
    final offlineThumb =
        playback.offlinePlayback?.item.thumbnailUrl.trim() ?? '';
    final displayThumb = offlineThumb.isNotEmpty
        ? offlineThumb
        : (song?.thumbnailUrl ??
            (sessionMatchesRoute ? sessionThumb : null) ??
            '');

    return Scaffold(
      backgroundColor: Color.lerp(const Color(0xFF0B0B0B), bg, 0.55),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        title: Text(displayTitle),
        actions: [
          if (song != null && showDownloadActions)
            _DownloadAction(
              downloaded: downloaded,
              downloading: downloading,
              failed: downloadFailed,
              progress: active?.progress ?? 0,
              determinate: active?.determinate ?? false,
              onDownload: () {
                if (downloadFailed) {
                  downloads.dismissFailed(song.id);
                }
                _onDownloadPressed(song);
              },
              onDelete: () => _onDeletePressed(song),
              onCancel: () => downloads.cancel(song.id),
            ),
        ],
      ),
      body: song == null
          ? const Center(child: Text('Song not found'))
          : CustomScrollView(
              key: const Key('player-scroll-view'),
              controller: _scrollController,
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
                    child: AspectRatio(
                      aspectRatio: offlineAudioUi ? 1 : 16 / 9,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: _buildPlayerArea(
                            song: song,
                            playback: playback,
                            kind: kind,
                            initializing: initializing,
                            error: error,
                            offlineAudioUi: offlineAudioUi,
                            artworkUrl: displayThumb,
                            playerUiVisible: playerUiVisible,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          displayTitle,
                          style: Theme.of(context)
                              .textTheme
                              .headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          displayArtist,
                          style:
                              Theme.of(context).textTheme.bodyLarge?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface
                                        .withValues(alpha: 0.7),
                                  ),
                        ),
                        const SizedBox(height: 8),
                        _MetaRow(
                          kind: kind,
                          offline: playingOffline || _routeOffline,
                        ),
                        if (kind == PlayerPlaybackKind.youtube &&
                            !downloaded) ...[
                          const SizedBox(height: 12),
                          Text(
                            song.canDownloadAudio
                                ? 'Watch online on YouTube, or download an authorized MP3 for offline listening.'
                                : 'Online YouTube playback only. Offline audio is not authorized for this title.',
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface
                                          .withValues(alpha: 0.55),
                                      height: 1.35,
                                    ),
                          ),
                        ],
                        if (downloadFailed) ...[
                          const SizedBox(height: 16),
                          Text(
                            active?.error ?? 'Download failed',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                          ),
                        ],
                        if (downloading) ...[
                          const SizedBox(height: 16),
                          LinearProgressIndicator(
                            value: (active?.determinate ?? false)
                                ? (active?.progress ?? 0).clamp(0, 1)
                                : null,
                            borderRadius: BorderRadius.circular(4),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            (active?.determinate ?? false)
                                ? 'Downloading ${(active!.progress * 100).clamp(0, 100).toStringAsFixed(0)}%'
                                    '${active.mediaType == MediaType.audio ? ' (MP3)' : ''}'
                                : 'Downloading...'
                                    '${active?.mediaType == MediaType.audio ? ' (MP3)' : ''}',
                            style: Theme.of(context).textTheme.labelSmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                if (showTransport)
                  SliverToBoxAdapter(
                    child: PlayerTransportControls(
                      onSongChanged: _syncRouteToPlayback,
                      compact: onlineYoutubeUi,
                    ),
                  ),
                if (onlineYoutubeUi)
                  const SliverToBoxAdapter(
                    child: _OnlineLyricsButton(),
                  )
                else if (showTransport || offlineAudioUi)
                  SliverToBoxAdapter(
                    child: LyricsPreview(
                      key: ValueKey<String>('lyrics-preview-${song.id}'),
                      status: lyrics.mediaId == song.id
                          ? lyrics.status
                          : LyricsLoadStatus.loading,
                      document: lyrics.mediaId == song.id
                          ? lyrics.document
                          : null,
                      errorMessage: lyrics.mediaId == song.id
                          ? lyrics.errorMessage
                          : null,
                      positionStream:
                          sharedActive ? playback.positionStream : null,
                      initialPosition:
                          sharedActive ? playback.position : Duration.zero,
                      onRetry: () {
                        unawaited(
                          context.read<LyricsProvider>().retry(song),
                        );
                      },
                      onShowLyrics: () => context.push('/lyrics'),
                    ),
                  ),
                if (onlineYoutubeUi)
                  SliverToBoxAdapter(
                    // Route songId + generation force a full list replace on
                    // every successful online song change.
                    child: _PlayerRecommendedSection(
                      key: ValueKey<String>(
                        'player-recs-${widget.songId}-$_recsGeneration',
                      ),
                      currentSongId: widget.songId,
                      generation: _recsGeneration,
                      onTapSong: _openRecommendedSong,
                    ),
                  ),
                const SliverToBoxAdapter(child: SizedBox(height: 24)),
              ],
            ),
    );
  }

  Widget _buildPlayerArea({
    required Song song,
    required PlaybackController playback,
    required PlayerPlaybackKind? kind,
    required bool initializing,
    required String? error,
    required bool offlineAudioUi,
    required String artworkUrl,
    required bool playerUiVisible,
  }) {
    if (offlineAudioUi || kind == PlayerPlaybackKind.audio) {
      if (error != null) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              error,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
          ),
        );
      }
      return _buildAudioArea(
        artworkUrl: artworkUrl,
        artworkColor: playback.artworkColor,
      );
    }

    if (initializing) {
      return const Center(child: CircularProgressIndicator());
    }

    if (error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            error,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
        ),
      );
    }

    switch (kind) {
      case PlayerPlaybackKind.youtube:
        final youtube = playback.youtubeController;
        if (youtube == null) return const SizedBox.shrink();
        if (!playerUiVisible) return const SizedBox.shrink();
        return YoutubeDisplayPlayer(controller: youtube);
      case PlayerPlaybackKind.audio:
        return _buildAudioArea(
          artworkUrl: artworkUrl,
          artworkColor: playback.artworkColor,
        );
      case PlayerPlaybackKind.video:
        final chewie = _chewieController;
        if (chewie == null) return const SizedBox.shrink();
        // Display-only: Lyrify transport owns playback; block Chewie taps.
        return Stack(
          fit: StackFit.expand,
          children: [
            Chewie(controller: chewie),
            const Positioned.fill(
              child: AbsorbPointer(child: ColoredBox(color: Colors.transparent)),
            ),
          ],
        );
      case null:
        return const SizedBox.shrink();
    }
  }

  Widget _buildAudioArea({
    required String artworkUrl,
    required Color artworkColor,
  }) {
    return ColoredBox(
      color: artworkColor,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: AspectRatio(
            aspectRatio: 1,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: artworkUrl.isEmpty
                  ? const ColoredBox(
                      color: Colors.black26,
                      child: Icon(
                        Icons.audiotrack,
                        color: Colors.white70,
                        size: 56,
                      ),
                    )
                  : Image.network(
                      artworkUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const ColoredBox(
                        color: Colors.black26,
                        child: Icon(
                          Icons.audiotrack,
                          color: Colors.white70,
                          size: 56,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact CTA that opens existing Full Lyrics without restarting playback.
class _OnlineLyricsButton extends StatelessWidget {
  const _OnlineLyricsButton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
      child: Center(
        child: FilledButton.tonal(
          key: const Key('player-lyrics-button'),
          onPressed: () => context.push('/lyrics'),
          style: FilledButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          ),
          child: const Text('Lyrics'),
        ),
      ),
    );
  }
}

/// M4.8 recommendations under the online player (same pipeline as Home).
///
/// [currentSongId] is the Player route song. [generation] changes on every
/// successful online song switch so Flutter cannot reuse stale card elements.
class _PlayerRecommendedSection extends StatelessWidget {
  const _PlayerRecommendedSection({
    super.key,
    required this.currentSongId,
    required this.generation,
    required this.onTapSong,
  });

  final String currentSongId;
  final int generation;
  final ValueChanged<Song> onTapSong;

  @override
  Widget build(BuildContext context) {
    // Rebuild when the shared session advances (play history / title catch-up).
    final sessionSongId = context.select<PlaybackController, String?>(
      (p) => p.isYoutube ? p.currentSong?.id : null,
    );
    final catalog = context.watch<CatalogProvider>();
    final downloads = context.watch<DownloadProvider>();

    // Route songId is authoritative after replace / recommendation tap.
    final excludeId = currentSongId;
    _playerRecsDebug(
      'RECS currentSongId=$currentSongId session=$sessionSongId '
      'gen=$generation',
    );
    _playerRecsDebug('EXCLUDE songId=$excludeId');

    final downloadedSongs = downloads.downloads
        .map(
          (item) => Song(
            id: item.songId,
            title: item.title,
            artist: item.artist,
            thumbnailUrl: item.thumbnailUrl,
            source: SongSource.youtube,
            youtubeVideoId: item.songId,
            duration: item.duration,
            downloadAllowed: item.isAudio,
          ),
        )
        .toList(growable: false);

    // Always recompute from M4.8 — replace the list, never append.
    // Also drop the live session song when it disagrees with the route
    // (transition / lag), so the previous page cannot keep showing the song
    // the user just tapped.
    final recommended = catalog
        .recommendedFor(
          downloaded: downloadedSongs,
          excludeSongId: excludeId,
          limit: 8,
        )
        .where(
          (s) =>
              s.id != excludeId &&
              (sessionSongId == null || s.id != sessionSongId),
        )
        .toList(growable: false);

    _playerRecsDebug(
      'RESULT=[${recommended.map((s) => '${s.id}:${s.title}').join(',')}]',
    );
    for (final card in recommended) {
      _playerRecsDebug('CARD id=${card.id} title=${card.title}');
    }

    if (recommended.isEmpty) return const SizedBox.shrink();

    final rowNamespace = '$excludeId/$generation/${sessionSongId ?? ''}';

    return Padding(
      key: const Key('player-recommended-section'),
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeader(title: 'Recommended for you'),
          const SizedBox(height: 12),
          for (var i = 0; i < recommended.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            SongCard(
              key: ValueKey<String>(
                'rec-card-$rowNamespace-${recommended[i].id}',
              ),
              song: recommended[i],
              onTap: () => onTapSong(recommended[i]),
            ),
          ],
        ],
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({
    required this.kind,
    required this.offline,
  });

  final PlayerPlaybackKind? kind;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final muted =
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.5);
    return Row(
      children: [
        if (kind == PlayerPlaybackKind.youtube)
          Text(
            'YouTube',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: muted,
                ),
          ),
        if (kind == PlayerPlaybackKind.audio)
          Text(
            'MP3',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: muted,
                ),
          ),
        if (offline) ...[
          if (kind == PlayerPlaybackKind.audio ||
              kind == PlayerPlaybackKind.youtube)
            const SizedBox(width: 10),
          Icon(
            Icons.offline_pin,
            size: 16,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 4),
          Text(
            'Offline',
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                ),
          ),
        ],
      ],
    );
  }
}

class _DownloadAction extends StatelessWidget {
  const _DownloadAction({
    required this.downloaded,
    required this.downloading,
    required this.failed,
    required this.progress,
    required this.determinate,
    required this.onDownload,
    required this.onDelete,
    required this.onCancel,
  });

  final bool downloaded;
  final bool downloading;
  final bool failed;
  final double progress;
  final bool determinate;
  final VoidCallback onDownload;
  final VoidCallback onDelete;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    if (downloading) {
      return IconButton(
        tooltip: 'Cancel download',
        onPressed: onCancel,
        icon: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: determinate ? progress.clamp(0.0, 1.0) : null,
              ),
            ),
            const Icon(Icons.close, size: 12),
          ],
        ),
      );
    }

    if (downloaded) {
      return IconButton(
        tooltip: 'Downloaded',
        onPressed: onDelete,
        icon: const Icon(Icons.download_done),
      );
    }

    if (failed) {
      return IconButton(
        tooltip: 'Download failed — tap to retry',
        onPressed: onDownload,
        icon: Icon(
          Icons.refresh,
          color: Theme.of(context).colorScheme.error,
        ),
      );
    }

    return IconButton(
      tooltip: 'Download',
      onPressed: onDownload,
      icon: const Icon(Icons.download_outlined),
    );
  }
}
