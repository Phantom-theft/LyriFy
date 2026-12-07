import 'media_item.dart';
import 'media_type.dart';

enum SongSource {
  /// Online lyrics video — play via youtube_player (video id from MediaItem).
  youtube,

  /// Hosted / local MP4 (legacy Phase 2 offline downloads).
  mp4,
}

class Song {
  const Song({
    required this.id,
    required this.title,
    required this.artist,
    required this.thumbnailUrl,
    required this.source,
    this.videoUrl,
    this.youtubeVideoId,
    this.duration,
    this.downloadAllowed = false,
    this.downloadReason,
  });

  final String id;
  final String title;
  final String artist;
  final String thumbnailUrl;
  final SongSource source;

  /// Direct MP4 URL or local file path (legacy offline).
  final String? videoUrl;

  /// YouTube video id for online iframe playback.
  final String? youtubeVideoId;

  final Duration? duration;

  /// Backend download policy flag (`MediaItem.download.allowed`).
  final bool downloadAllowed;
  final String? downloadReason;

  bool get isYoutube => source == SongSource.youtube;
  bool get isMp4 => source == SongSource.mp4;

  /// Offline MP4 download (Phase 2 legacy). YouTube never uses this path.
  bool get canDownloadMp4 =>
      isMp4 && videoUrl != null && videoUrl!.trim().isNotEmpty;

  /// Authorized offline MP3 via MediaRepository audio jobs.
  bool get canDownloadAudio => downloadAllowed;

  /// True when either legacy MP4 or authorized MP3 download is available.
  bool get canDownload => canDownloadMp4 || canDownloadAudio;

  factory Song.fromMediaItem(MediaItem item) {
    final youtubeId = item.playback.youtubeVideoId ??
        (item.sourceType == MediaSourceType.youtube ? item.id : null);

    return Song(
      id: item.id,
      title: item.title,
      artist: item.artist,
      thumbnailUrl: item.thumbnailUrl,
      source: item.sourceType == MediaSourceType.hosted
          ? SongSource.mp4
          : SongSource.youtube,
      videoUrl: item.playback.streamUrl,
      youtubeVideoId: youtubeId,
      duration: item.duration,
      downloadAllowed: item.download.allowed,
      downloadReason: item.download.reason,
    );
  }

  Song copyWith({
    String? id,
    String? title,
    String? artist,
    String? thumbnailUrl,
    SongSource? source,
    String? videoUrl,
    String? youtubeVideoId,
    Duration? duration,
    bool? downloadAllowed,
    String? downloadReason,
  }) {
    return Song(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      source: source ?? this.source,
      videoUrl: videoUrl ?? this.videoUrl,
      youtubeVideoId: youtubeVideoId ?? this.youtubeVideoId,
      duration: duration ?? this.duration,
      downloadAllowed: downloadAllowed ?? this.downloadAllowed,
      downloadReason: downloadReason ?? this.downloadReason,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'thumbnailUrl': thumbnailUrl,
        'source': source == SongSource.mp4 ? 'mp4' : 'youtube',
        'videoUrl': videoUrl,
        'youtubeVideoId': youtubeVideoId,
        'durationSeconds': duration?.inSeconds,
        'downloadAllowed': downloadAllowed,
        'downloadReason': downloadReason,
      };

  factory Song.fromJson(Map<String, dynamic> json) {
    final sourceRaw = (json['source'] as String?) ?? 'youtube';
    final durationSeconds = json['durationSeconds'];
    return Song(
      id: json['id'] as String,
      title: (json['title'] as String?) ?? 'Untitled',
      artist: (json['artist'] as String?) ?? 'Unknown',
      thumbnailUrl: (json['thumbnailUrl'] as String?) ?? '',
      source: sourceRaw == 'mp4' ? SongSource.mp4 : SongSource.youtube,
      videoUrl: json['videoUrl'] as String?,
      youtubeVideoId: json['youtubeVideoId'] as String?,
      duration: durationSeconds is int
          ? Duration(seconds: durationSeconds)
          : null,
      downloadAllowed: json['downloadAllowed'] as bool? ?? false,
      downloadReason: json['downloadReason'] as String?,
    );
  }
}
