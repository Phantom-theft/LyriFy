import 'media_type.dart';

class DownloadItem {
  const DownloadItem({
    required this.songId,
    required this.localPath,
    required this.fileSize,
    required this.downloadedAt,
    required this.title,
    required this.artist,
    required this.durationSeconds,
    required this.thumbnailUrl,
    this.mediaType = MediaType.video,
    this.fileExtension = 'mp4',
  });

  final String songId;
  final String localPath;
  final int fileSize;
  final DateTime downloadedAt;
  final String title;
  final String artist;
  final int durationSeconds;
  final String thumbnailUrl;
  final MediaType mediaType;
  final String fileExtension;

  Duration get duration => Duration(seconds: durationSeconds);

  bool get isAudio => mediaType == MediaType.audio;
  bool get isVideo => mediaType == MediaType.video;

  String get typeLabel => isAudio ? 'MP3' : 'MP4';

  Map<String, Object?> toMap() {
    return {
      'song_id': songId,
      'local_path': localPath,
      'file_size': fileSize,
      'downloaded_at': downloadedAt.toIso8601String(),
      'title': title,
      'artist': artist,
      'duration_seconds': durationSeconds,
      'thumbnail_url': thumbnailUrl,
      'media_type': mediaType == MediaType.audio ? 'audio' : 'video',
      'file_extension': fileExtension,
    };
  }

  factory DownloadItem.fromMap(Map<String, Object?> map) {
    final typeRaw = (map['media_type'] as String?) ?? 'video';
    final ext = (map['file_extension'] as String?) ??
        (typeRaw == 'audio' ? 'mp3' : 'mp4');

    return DownloadItem(
      songId: map['song_id']! as String,
      localPath: map['local_path']! as String,
      fileSize: map['file_size']! as int,
      downloadedAt: DateTime.parse(map['downloaded_at']! as String),
      title: map['title']! as String,
      artist: map['artist']! as String,
      durationSeconds: map['duration_seconds']! as int,
      thumbnailUrl: map['thumbnail_url']! as String,
      mediaType: typeRaw == 'audio' ? MediaType.audio : MediaType.video,
      fileExtension: ext,
    );
  }
}
