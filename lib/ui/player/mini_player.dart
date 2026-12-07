import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../providers/playback_controller.dart';
import '../widgets/lyrify_artwork.dart';
import 'artwork_color.dart';
import 'offline_playback.dart';

/// Compact persistent bottom player. Controls the shared [PlaybackController].
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  @override
  Widget build(BuildContext context) {
    final playback = context.watch<PlaybackController>();
    final song = playback.currentSong;
    if (song == null || !playback.hasSession) {
      return const SizedBox.shrink();
    }

    final progress = playback.duration.inMilliseconds <= 0
        ? 0.0
        : (playback.position.inMilliseconds / playback.duration.inMilliseconds)
            .clamp(0.0, 1.0);

    final bg = playback.artworkColor;

    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        elevation: 4,
        child: InkWell(
          onTap: () {
            final offline = playback.offlinePlayback;
            if (offline != null) {
              context.push(
                '/player/${song.id}',
                extra: OfflinePlayback(
                  item: offline.item,
                  queueSongIds: offline.queueSongIds,
                ),
              );
            } else {
              context.push('/player/${song.id}', extra: song);
            }
          },
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 7, 4, 7),
                child: Row(
                  children: [
                    SizedBox(
                      width: 44,
                      child: LyrifyArtwork(
                        url: song.thumbnailUrl,
                        borderRadius: 6,
                        fallbackIconSize: 20,
                        backgroundColor: kArtworkFallbackColor,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.75),
                              fontSize: 12,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: playback.playing ? 'Pause' : 'Play',
                      onPressed: () => playback.togglePlayPause(),
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        playback.playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 28,
                      ),
                    ),
                  ],
                ),
              ),
              LinearProgressIndicator(
                value: progress,
                minHeight: 2,
                backgroundColor: Colors.white.withValues(alpha: 0.14),
                color: Colors.white.withValues(alpha: 0.88),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
