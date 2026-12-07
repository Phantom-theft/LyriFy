import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../providers/lyrics_provider.dart';
import '../../providers/playback_controller.dart';
import 'lyrics_panel.dart';
import 'player_transport_controls.dart';

/// Full-screen lyrics experience bound to the shared [PlaybackController].
///
/// Does not create audio players or restart playback. Transport controls
/// drive the same session as PlayerScreen / MiniPlayer.
class FullLyricsScreen extends StatefulWidget {
  const FullLyricsScreen({super.key});

  @override
  State<FullLyricsScreen> createState() => _FullLyricsScreenState();
}

class _FullLyricsScreenState extends State<FullLyricsScreen> {
  String? _loadedSongId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _ensureLyricsForCurrentSong();
    });
  }

  void _ensureLyricsForCurrentSong() {
    final playback = context.read<PlaybackController>();
    final song = playback.currentSong;
    if (song == null) return;
    if (_loadedSongId == song.id) {
      // Already requested this id; LyricsProvider cache/epoch handles refresh.
      return;
    }
    _loadedSongId = song.id;
    unawaited(context.read<LyricsProvider>().loadForSong(song));
  }

  void _onQueueSongChanged() {
    final song = context.read<PlaybackController>().currentSong;
    if (song == null) return;
    _loadedSongId = song.id;
    unawaited(context.read<LyricsProvider>().loadForSong(song));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final songId = context.select<PlaybackController, String?>(
      (p) => p.currentSong?.id,
    );
    final title = context.select<PlaybackController, String?>(
      (p) => p.currentSong?.title,
    );
    final artist = context.select<PlaybackController, String?>(
      (p) => p.currentSong?.artist,
    );
    final hasSession =
        context.select<PlaybackController, bool>((p) => p.hasSession);

    final playback = context.read<PlaybackController>();
    final lyrics = context.watch<LyricsProvider>();
    final song = playback.currentSong;

    // Song changed while this screen is open (e.g. Next) — load after frame.
    if (song != null && _loadedSongId != song.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _ensureLyricsForCurrentSong();
      });
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: song == null
            ? const Text('Lyrics')
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title ?? song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  Text(
                    artist ?? song.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.65),
                        ),
                  ),
                ],
              ),
      ),
      body: song == null || !hasSession
          ? const Center(child: Text('Nothing is playing'))
          : Column(
              children: [
                Expanded(
                  child: LyricsPanel(
                    key: ValueKey<String>('full-lyrics-${songId ?? song.id}'),
                    status: lyrics.mediaId == song.id
                        ? lyrics.status
                        : LyricsLoadStatus.loading,
                    document:
                        lyrics.mediaId == song.id ? lyrics.document : null,
                    errorMessage: lyrics.mediaId == song.id
                        ? lyrics.errorMessage
                        : null,
                    positionStream: playback.positionStream,
                    initialPosition: playback.position,
                    onRetry: () {
                      unawaited(context.read<LyricsProvider>().retry(song));
                    },
                  ),
                ),
                const Divider(height: 1),
                SafeArea(
                  top: false,
                  child: PlayerTransportControls(
                    showSeekBar: false,
                    compact: true,
                    onSongChanged: _onQueueSongChanged,
                  ),
                ),
              ],
            ),
    );
  }
}
