import '../models/audio_job.dart';
import '../models/home_feed.dart';
import '../models/media_item.dart';

class MediaApiException implements Exception {
  MediaApiException(this.message, {this.code = 'internal'});

  final String message;
  final String code;

  @override
  String toString() => message;
}

/// Abstraction over the Lyrify media backend (yt-dlp worker later).
///
/// UI / providers depend on this interface only — never on yt-dlp directly.
abstract class MediaRepository {
  Future<List<MediaItem>> search(String query, {int limit = 20});

  Future<MediaItem> getMedia(String id);

  Future<MediaPlaybackInfo> getPlayback(String id);

  /// M4.7 home discovery feed (popular / recommended / recent).
  Future<HomeFeed> getHome();

  /// M2: request authorized MP3 extract. Mock may throw not_downloadable.
  Future<AudioJob> requestAudioDownload(String id, {String format = 'mp3'});

  Future<AudioJob> getAudioJob(String jobId);

  Future<AudioJob> cancelAudioJob(String jobId);
}
