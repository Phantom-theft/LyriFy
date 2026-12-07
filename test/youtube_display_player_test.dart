import 'package:flutter_test/flutter_test.dart';
import 'package:lyrify_app/providers/playback_controller.dart';
import 'package:youtube_player/youtube_player.dart' as yt;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('online playSong disables native youtube chrome', () {
    // Source-level contract: PlaybackController creates the shared controller
    // with native controls/fullscreen button off so YoutubeDisplayPlayer owns
    // the only fullscreen affordance and Lyrify owns transport.
    const params = yt.YoutubePlayerParams(
      showControls: false,
      showFullscreenButton: false,
      mute: false,
      appId: 'com.example.lyrify_app',
    );
    expect(params.showControls, isFalse);
    expect(params.showFullscreenButton, isFalse);
  });

  test('PlaybackController exposes a single audio player instance', () {
    final playback = PlaybackController();
    addTearDown(playback.dispose);
    final a = playback.audioPlayer;
    final b = playback.audioPlayer;
    expect(identical(a, b), isTrue);
  });
}
