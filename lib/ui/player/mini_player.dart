import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../providers/playback_controller.dart';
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

    return Material(
      color: bg,
      elevation: 8,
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
            LinearProgressIndicator(
              value: progress,
              minHeight: 2,
              backgroundColor: Colors.white.withValues(alpha: 0.12),
              color: Colors.white.withValues(alpha: 0.85),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: SizedBox(
                      width: 48,
                      height: 48,
                      child: _Artwork(url: song.thumbnailUrl),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          song.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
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
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: playback.playing ? 'Pause' : 'Play',
                    onPressed: () => playback.togglePlayPause(),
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
          ],
        ),
      ),
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    if (url.trim().isEmpty) {
      return const ColoredBox(
        color: kArtworkFallbackColor,
        child: Icon(Icons.music_note, color: Colors.white70, size: 22),
      );
    }
    return Image.network(
      url,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const ColoredBox(
        color: kArtworkFallbackColor,
        child: Icon(Icons.music_note, color: Colors.white70, size: 22),
      ),
    );
  }
}
