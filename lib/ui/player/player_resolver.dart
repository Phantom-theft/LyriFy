import '../../data/models/download_item.dart';
import '../../data/models/song.dart';
import 'offline_playback.dart';

/// Playback mode for PlayerScreen.
enum PlayerPlaybackKind { youtube, audio, video }

/// Pure resolver used by PlayerScreen and tests.
Song? resolvePlayerSong({
  required String songId,
  OfflinePlayback? offlinePlayback,
  Song? initialSong,
  Song? cachedSong,
  DownloadItem? downloadedItem,
}) {
  if (offlinePlayback != null) {
    return offlinePlayback.toSong();
  }
  if (downloadedItem != null) {
    return songFromDownloadItem(downloadedItem);
  }
  if (initialSong != null) return initialSong;
  if (cachedSong != null) return cachedSong;
  return null;
}

/// Build a Song for a local download without enabling YouTube/MP4 video bootstrap.
Song songFromDownloadItem(DownloadItem item) {
  return Song(
    id: item.songId,
    title: item.title,
    artist: item.artist,
    thumbnailUrl: item.thumbnailUrl,
    // Never SongSource.youtube — that would allow YouTube player bootstrap
    // if OfflinePlayback is lost and only Song metadata remains.
    source: SongSource.mp4,
    // Never feed the video player a local path for the offline/downloads flow.
    videoUrl: null,
    youtubeVideoId: null,
    duration: item.duration,
    downloadAllowed: item.isAudio,
  );
}

/// Decide player kind. OfflinePlayback always wins and forces local audio UI.
PlayerPlaybackKind detectPlayerKind({
  required bool hasOfflinePlayback,
  DownloadItem? download,
  required Song song,
}) {
  if (hasOfflinePlayback) {
    return PlayerPlaybackKind.audio;
  }
  if (download != null && download.isAudio) {
    return PlayerPlaybackKind.audio;
  }
  if (download != null && download.isVideo) {
    return PlayerPlaybackKind.video;
  }
  if (song.isYoutube) {
    return PlayerPlaybackKind.youtube;
  }
  return PlayerPlaybackKind.video;
}

/// Local file path for offline/local audio, or null if not available.
String? resolveOfflineAudioPath({
  OfflinePlayback? offlinePlayback,
  DownloadItem? download,
}) {
  final item = offlinePlayback?.item ?? download;
  if (item == null) return null;
  final path = item.localPath.trim();
  if (path.isEmpty) return null;
  return path;
}

int offlineQueueIndexOf(List<String> queueSongIds, String songId) {
  return queueSongIds.indexOf(songId);
}

bool canNavigateOfflineQueue(List<String> queueSongIds, int index) {
  return queueSongIds.length > 1 && index >= 0 && index < queueSongIds.length;
}

String? previousOfflineSongId(List<String> queueSongIds, int index) {
  if (!canNavigateOfflineQueue(queueSongIds, index)) return null;
  final prev = (index - 1 + queueSongIds.length) % queueSongIds.length;
  return queueSongIds[prev];
}

String? nextOfflineSongId(List<String> queueSongIds, int index) {
  if (!canNavigateOfflineQueue(queueSongIds, index)) return null;
  final next = (index + 1) % queueSongIds.length;
  return queueSongIds[next];
}
