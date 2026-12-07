import '../models/audio_job.dart';
import '../models/home_feed.dart';
import '../models/media_item.dart';
import '../models/media_type.dart';
import 'media_repository.dart';

class _MockJob {
  _MockJob({
    required this.jobId,
    required this.mediaId,
    required this.createdAt,
  });

  final String jobId;
  final String mediaId;
  final DateTime createdAt;
  bool cancelled = false;
}

/// In-memory catalog + fake audio-job pipeline for M2 (no yt-dlp backend yet).
class MockMediaRepository implements MediaRepository {
  MockMediaRepository({
    this.jobReadyAfter = const Duration(milliseconds: 350),
    this.mockMp3Url =
        'https://www.soundhelix.com/examples/mp3/SoundHelix-Song-1.mp3',
  });

  /// Delay before a mock audio job becomes ready.
  final Duration jobReadyAfter;

  /// Public sample MP3 used so the Flutter download pipeline can be tested.
  final String mockMp3Url;

  final Map<String, _MockJob> _jobs = {};

  static final List<MediaItem> _catalog = [
    MediaItem(
      id: 'dQw4w9WgXcQ',
      title: 'Never Gonna Give You Up (Lyrics)',
      artist: 'Rick Astley',
      thumbnailUrl: 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
      sourceType: MediaSourceType.youtube,
      playback: const MediaPlaybackInfo(
        mode: PlaybackMode.youtubeIframe,
        youtubeVideoId: 'dQw4w9WgXcQ',
      ),
      download: const MediaDownloadInfo(
        allowed: true,
        reason: 'Mock-authorized for offline MP3 (M2 pipeline test).',
      ),
      durationSeconds: 213,
    ),
    MediaItem(
      id: 'kJQP7kiw5Fk',
      title: 'Despacito (Lyrics)',
      artist: 'Luis Fonsi',
      thumbnailUrl: 'https://i.ytimg.com/vi/kJQP7kiw5Fk/hqdefault.jpg',
      sourceType: MediaSourceType.youtube,
      playback: const MediaPlaybackInfo(
        mode: PlaybackMode.youtubeIframe,
        youtubeVideoId: 'kJQP7kiw5Fk',
      ),
      download: const MediaDownloadInfo(allowed: false),
      durationSeconds: 282,
    ),
    MediaItem(
      id: 'fJ9rUzIMcZQ',
      title: 'Bohemian Rhapsody (Lyrics)',
      artist: 'Queen',
      thumbnailUrl: 'https://i.ytimg.com/vi/fJ9rUzIMcZQ/hqdefault.jpg',
      sourceType: MediaSourceType.youtube,
      playback: const MediaPlaybackInfo(
        mode: PlaybackMode.youtubeIframe,
        youtubeVideoId: 'fJ9rUzIMcZQ',
      ),
      download: const MediaDownloadInfo(
        allowed: true,
        reason: 'Mock-authorized for offline MP3 (M2 pipeline test).',
      ),
      durationSeconds: 354,
    ),
    MediaItem(
      id: 'OPf0YbXqDm0',
      title: 'Uptown Funk (Lyrics)',
      artist: 'Mark Ronson',
      thumbnailUrl: 'https://i.ytimg.com/vi/OPf0YbXqDm0/hqdefault.jpg',
      sourceType: MediaSourceType.youtube,
      playback: const MediaPlaybackInfo(
        mode: PlaybackMode.youtubeIframe,
        youtubeVideoId: 'OPf0YbXqDm0',
      ),
      download: const MediaDownloadInfo(allowed: false),
      durationSeconds: 270,
    ),
    MediaItem(
      id: 'hT_nvWreIhg',
      title: 'Counting Stars (Lyrics)',
      artist: 'OneRepublic',
      thumbnailUrl: 'https://i.ytimg.com/vi/hT_nvWreIhg/hqdefault.jpg',
      sourceType: MediaSourceType.youtube,
      playback: const MediaPlaybackInfo(
        mode: PlaybackMode.youtubeIframe,
        youtubeVideoId: 'hT_nvWreIhg',
      ),
      download: const MediaDownloadInfo(allowed: false),
      durationSeconds: 257,
    ),
  ];

  @override
  Future<List<MediaItem>> search(String query, {int limit = 20}) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return const [];

    final matches = _catalog.where((item) {
      return item.title.toLowerCase().contains(q) ||
          item.artist.toLowerCase().contains(q);
    }).toList();

    return matches.take(limit.clamp(1, 50)).toList();
  }

  @override
  Future<MediaItem> getMedia(String id) async {
    await Future<void>.delayed(const Duration(milliseconds: 80));
    for (final item in _catalog) {
      if (item.id == id) return item;
    }
    throw MediaApiException('Media not found.', code: 'not_found');
  }

  @override
  Future<MediaPlaybackInfo> getPlayback(String id) async {
    final item = await getMedia(id);
    return item.playback;
  }

  @override
  Future<HomeFeed> getHome() async {
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final popular = List<MediaItem>.unmodifiable(_catalog);
    final recommended = [
      ...popular.skip(2),
      ...popular.take(2),
    ];
    return HomeFeed(
      popular: popular,
      recommended: recommended,
      recent: const [],
    );
  }

  @override
  Future<AudioJob> requestAudioDownload(
    String id, {
    String format = 'mp3',
  }) async {
    final item = await getMedia(id);
    if (!item.download.allowed) {
      throw MediaApiException(
        item.download.reason ?? 'This media is not available for download.',
        code: 'not_downloadable',
      );
    }

    final jobId =
        'mock_${id}_${DateTime.now().millisecondsSinceEpoch}';
    _jobs[jobId] = _MockJob(
      jobId: jobId,
      mediaId: id,
      createdAt: DateTime.now(),
    );

    return AudioJob(
      jobId: jobId,
      mediaId: id,
      status: AudioJobStatus.processing,
      progress: 0.05,
    );
  }

  @override
  Future<AudioJob> getAudioJob(String jobId) async {
    final job = _jobs[jobId];
    if (job == null) {
      throw MediaApiException('Audio job not found.', code: 'not_found');
    }

    if (job.cancelled) {
      return AudioJob(
        jobId: job.jobId,
        mediaId: job.mediaId,
        status: AudioJobStatus.cancelled,
        progress: 0,
        error: 'Cancelled',
      );
    }

    final elapsed = DateTime.now().difference(job.createdAt);
    if (elapsed < jobReadyAfter) {
      final ratio =
          (elapsed.inMilliseconds / jobReadyAfter.inMilliseconds).clamp(0, 1);
      return AudioJob(
        jobId: job.jobId,
        mediaId: job.mediaId,
        status: AudioJobStatus.processing,
        progress: 0.05 + (ratio * 0.45),
      );
    }

    return AudioJob(
      jobId: job.jobId,
      mediaId: job.mediaId,
      status: AudioJobStatus.ready,
      progress: 1,
      result: AudioJobResult(
        downloadUrl: mockMp3Url,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        fileName: '${job.mediaId}.mp3',
        contentType: 'audio/mpeg',
        byteSize: 0,
      ),
    );
  }

  @override
  Future<AudioJob> cancelAudioJob(String jobId) async {
    final job = _jobs[jobId];
    if (job == null) {
      throw MediaApiException('Audio job not found.', code: 'not_found');
    }
    job.cancelled = true;
    return AudioJob(
      jobId: job.jobId,
      mediaId: job.mediaId,
      status: AudioJobStatus.cancelled,
      progress: 0,
      error: 'Cancelled',
    );
  }
}
