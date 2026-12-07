import '../../data/models/download_item.dart';
import '../../data/models/song.dart';
import 'player_resolver.dart';

/// Navigation extra when opening a downloaded local file from Downloads.
class OfflinePlayback {
  const OfflinePlayback({
    required this.item,
    this.queueSongIds = const [],
  });

  final DownloadItem item;
  final List<String> queueSongIds;

  /// Local absolute path for just_audio. Never a YouTube/network URL.
  String get localPath => item.localPath;

  Song toSong() => songFromDownloadItem(item);
}
