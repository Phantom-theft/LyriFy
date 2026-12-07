import 'media_type.dart';

class MediaPlaybackInfo {
  const MediaPlaybackInfo({
    required this.mode,
    this.youtubeVideoId,
    this.streamUrl,
  });

  final PlaybackMode mode;
  final String? youtubeVideoId;
  final String? streamUrl;

  factory MediaPlaybackInfo.fromJson(Map<String, dynamic> json) {
    final modeRaw = (json['mode'] as String?) ?? 'youtube_iframe';
    return MediaPlaybackInfo(
      mode: modeRaw == 'direct_url'
          ? PlaybackMode.directUrl
          : PlaybackMode.youtubeIframe,
      youtubeVideoId: json['youtubeVideoId'] as String?,
      streamUrl: json['streamUrl'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'mode': mode == PlaybackMode.directUrl ? 'direct_url' : 'youtube_iframe',
        'youtubeVideoId': youtubeVideoId,
        'streamUrl': streamUrl,
      };
}

class MediaDownloadInfo {
  const MediaDownloadInfo({
    required this.allowed,
    this.reason,
  });

  final bool allowed;
  final String? reason;

  factory MediaDownloadInfo.fromJson(Map<String, dynamic> json) {
    return MediaDownloadInfo(
      allowed: json['allowed'] as bool? ?? false,
      reason: json['reason'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'allowed': allowed,
        'reason': reason,
      };
}

/// Backend-facing media catalog entry (search / metadata / playback).
class MediaItem {
  const MediaItem({
    required this.id,
    required this.title,
    required this.artist,
    required this.thumbnailUrl,
    required this.sourceType,
    required this.playback,
    required this.download,
    this.durationSeconds,
  });

  final String id;
  final String title;
  final String artist;
  final String thumbnailUrl;
  final MediaSourceType sourceType;
  final MediaPlaybackInfo playback;
  final MediaDownloadInfo download;
  final int? durationSeconds;

  Duration? get duration =>
      durationSeconds == null ? null : Duration(seconds: durationSeconds!);

  factory MediaItem.fromJson(Map<String, dynamic> json) {
    final sourceRaw = (json['sourceType'] as String?) ?? 'youtube';
    final playbackJson = json['playback'];
    final downloadJson = json['download'];

    return MediaItem(
      id: json['id'] as String,
      title: (json['title'] as String?) ?? 'Untitled',
      artist: (json['artist'] as String?) ?? 'Unknown',
      thumbnailUrl: (json['thumbnailUrl'] as String?) ?? '',
      sourceType: sourceRaw == 'hosted'
          ? MediaSourceType.hosted
          : MediaSourceType.youtube,
      playback: playbackJson is Map<String, dynamic>
          ? MediaPlaybackInfo.fromJson(playbackJson)
          : const MediaPlaybackInfo(mode: PlaybackMode.youtubeIframe),
      download: downloadJson is Map<String, dynamic>
          ? MediaDownloadInfo.fromJson(downloadJson)
          : const MediaDownloadInfo(allowed: false),
      durationSeconds: json['durationSeconds'] as int?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'artist': artist,
        'thumbnailUrl': thumbnailUrl,
        'sourceType':
            sourceType == MediaSourceType.hosted ? 'hosted' : 'youtube',
        'playback': playback.toJson(),
        'download': download.toJson(),
        'durationSeconds': durationSeconds,
      };
}
