import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../providers/playback_controller.dart';
import 'player_resolver.dart';
import 'youtube_display_player.dart';

/// Keeps the YouTube WebView alive when PlayerScreen is not mounted.
///
/// Only one [YoutubePlayer] may bind the shared controller at a time.
/// When [PlaybackController.playerUiVisible] is true, PlayerScreen owns the
/// visible player and this host stays empty.
///
/// Must use the same [YoutubeDisplayPlayer] / controlsBuilder as PlayerScreen
/// so native-controls mode stays consistent for the shared controller.
class YoutubePlaybackHost extends StatelessWidget {
  const YoutubePlaybackHost({super.key});

  @override
  Widget build(BuildContext context) {
    final playback = context.watch<PlaybackController>();
    final controller = playback.youtubeController;
    final showHidden = playback.kind == PlayerPlaybackKind.youtube &&
        controller != null &&
        !playback.playerUiVisible;

    if (!showHidden) return const SizedBox.shrink();

    return Offstage(
      offstage: true,
      child: SizedBox(
        width: 1,
        height: 1,
        child: YoutubeDisplayPlayer(controller: controller),
      ),
    );
  }
}
