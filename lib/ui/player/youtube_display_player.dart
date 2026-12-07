import 'package:material_ui/material_ui.dart';
import 'package:youtube_player/youtube_player.dart';

/// YouTube surface that is display-only except for a small fullscreen control.
///
/// Uses [YoutubePlayer.controlsBuilder] so native iframe controls are off and
/// pointer events do not reach the WebView. Playback is owned exclusively by
/// Lyrify's [PlaybackController] transport (seek / play / pause / skip).
class YoutubeDisplayPlayer extends StatelessWidget {
  const YoutubeDisplayPlayer({
    super.key,
    required this.controller,
  });

  final YoutubePlayerController controller;

  @override
  Widget build(BuildContext context) {
    return YoutubePlayer(
      controller: controller,
      // Replaces native controls; iframe ignores pointers (package behavior).
      controlsBuilder: (context, value) {
        return Stack(
          fit: StackFit.expand,
          children: [
            // Absorb taps everywhere except the fullscreen control below.
            const ColoredBox(color: Colors.transparent),
            Positioned(
              top: 6,
              right: 6,
              child: Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: IconButton(
                  tooltip: 'Fullscreen',
                  iconSize: 22,
                  padding: const EdgeInsets.all(8),
                  constraints: const BoxConstraints(
                    minWidth: 40,
                    minHeight: 40,
                  ),
                  color: Colors.white,
                  onPressed: () {
                    // Platform fullscreen; does not recreate the player.
                    controller.enterFullScreen();
                  },
                  icon: Icon(
                    value.isFullScreen
                        ? Icons.fullscreen_exit_rounded
                        : Icons.fullscreen_rounded,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
