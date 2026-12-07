import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../providers/download_provider.dart';
import '../../providers/playback_controller.dart';

/// Seek bar + Previous / Play-Pause / Next bound to the shared controller.
///
/// Watches [PlaybackController] locally so position ticks do not rebuild
/// the rest of PlayerScreen. Set [showSeekBar] false for compact Full Lyrics.
class PlayerTransportControls extends StatelessWidget {
  const PlayerTransportControls({
    super.key,
    this.onSongChanged,
    this.showSeekBar = true,
    this.compact = false,
  });

  /// Called after offline Previous/Next changes the shared session.
  final VoidCallback? onSongChanged;

  /// When false, only Previous / Play-Pause / Next are shown.
  final bool showSeekBar;

  /// Slightly smaller hit targets for the Full Lyrics bottom bar.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final playback = context.watch<PlaybackController>();
    final progress = playback.duration.inMilliseconds <= 0
        ? 0.0
        : (playback.position.inMilliseconds / playback.duration.inMilliseconds)
            .clamp(0.0, 1.0);

    // Offline queue only — online has no shared skip queue today.
    final canPrev = playback.isOfflineAudio && playback.canPrevOffline;
    final canNext = playback.isOfflineAudio && playback.canNextOffline;

    // Compact: YouTube-style online player + Full Lyrics bottom bar.
    final skipSize = compact ? 28.0 : 36.0;
    final playSize = compact ? 40.0 : 64.0;

    return Padding(
      padding: EdgeInsets.fromLTRB(16, compact ? 0 : 4, 16, compact ? 4 : 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showSeekBar) ...[
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: compact ? 2.5 : 3,
                thumbShape: RoundSliderThumbShape(
                  enabledThumbRadius: compact ? 6 : 7,
                ),
                overlayShape: RoundSliderOverlayShape(
                  overlayRadius: compact ? 12 : 14,
                ),
              ),
              child: Slider(
                value: progress,
                onChanged: (v) => playback.seekFraction(v),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  Text(
                    formatDuration(playback.position),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.65),
                        ),
                  ),
                  const Spacer(),
                  Text(
                    formatDuration(playback.duration),
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: Theme.of(context)
                              .colorScheme
                              .onSurface
                              .withValues(alpha: 0.65),
                        ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                key: const Key('transport-prev'),
                tooltip: 'Previous',
                iconSize: skipSize,
                visualDensity: compact
                    ? VisualDensity.compact
                    : VisualDensity.standard,
                onPressed: canPrev
                    ? () async {
                        await playback.playPrevOffline(
                          context.read<DownloadProvider>().itemFor,
                        );
                        onSongChanged?.call();
                      }
                    : null,
                icon: const Icon(Icons.skip_previous_rounded),
              ),
              SizedBox(width: compact ? 6 : 12),
              IconButton(
                key: const Key('transport-play-pause'),
                tooltip: playback.playing ? 'Pause' : 'Play',
                iconSize: playSize,
                visualDensity: compact
                    ? VisualDensity.compact
                    : VisualDensity.standard,
                onPressed: playback.togglePlayPause,
                icon: Icon(
                  playback.playing
                      ? Icons.pause_circle_filled
                      : Icons.play_circle_filled,
                ),
              ),
              SizedBox(width: compact ? 6 : 12),
              IconButton(
                key: const Key('transport-next'),
                tooltip: 'Next',
                iconSize: skipSize,
                visualDensity: compact
                    ? VisualDensity.compact
                    : VisualDensity.standard,
                onPressed: canNext
                    ? () async {
                        await playback.playNextOffline(
                          context.read<DownloadProvider>().itemFor,
                        );
                        onSongChanged?.call();
                      }
                    : null,
                icon: const Icon(Icons.skip_next_rounded),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
