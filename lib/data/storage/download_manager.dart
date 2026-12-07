import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/supabase_config.dart';
import '../local/local_db.dart';
import '../models/audio_job.dart';
import '../models/download_item.dart';
import '../models/media_type.dart';
import '../models/song.dart';
import '../remote/http_media_repository.dart';
import '../remote/media_repository.dart';
import 'media_storage.dart';
import 'safe_filename.dart';
import 'signed_download_url.dart';

typedef ProgressCallback = void Function(double progress);

/// Progress update. When [determinate] is false, UI should show indeterminate.
typedef DownloadProgressCallback = void Function(
  double progress, {
  required bool determinate,
});

class DownloadManager {
  DownloadManager({
    required this._db,
    required this._storage,
    MediaRepository? mediaRepository,
    Dio? dio,
    String? mediaApiBaseUrl,
  })  : _media = mediaRepository,
        _mediaApiBaseUrl = _resolveMediaApiBase(mediaRepository, mediaApiBaseUrl),
        _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                // Signed MP3 transfer can be large; allow a longer receive window.
                receiveTimeout: const Duration(minutes: 5),
                headers: const {
                  'Accept': '*/*',
                },
              ),
            ) {
    // Signed downloads must not send Bearer even if a shared Dio has auth defaults.
    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.extra['omitAuth'] == true) {
            options.headers.remove('Authorization');
          }
          handler.next(options);
        },
      ),
    );
  }

  final LocalDb _db;
  final MediaStorage _storage;
  final MediaRepository? _media;
  final String _mediaApiBaseUrl;
  final Dio _dio;
  final Map<String, CancelToken> _tokens = {};
  final Map<String, String> _activeAudioJobs = {};

  static String _resolveMediaApiBase(
    MediaRepository? media,
    String? override,
  ) {
    final fromOverride = override?.trim() ?? '';
    if (fromOverride.isNotEmpty) return fromOverride;
    if (media is HttpMediaRepository && media.baseUrl.isNotEmpty) {
      return media.baseUrl;
    }
    return SupabaseConfig.mediaApiBaseUrl.trim();
  }

  bool isDownloading(String songId) => _tokens.containsKey(songId);

  /// Legacy Phase 2: direct MP4 URL download.
  Future<DownloadItem> downloadSong(
    Song song, {
    DownloadProgressCallback? onProgress,
  }) async {
    if (!song.canDownloadMp4 || song.videoUrl == null) {
      throw StateError('This song cannot be downloaded as an MP4.');
    }

    return _downloadUrl(
      song: song,
      url: song.videoUrl!,
      mediaType: MediaType.video,
      onProgress: onProgress,
      attachAuth: false,
    );
  }

  /// M3.6: request an audio job, poll until ready, GET the signed URL, save MP3.
  Future<DownloadItem> downloadAudio(
    Song song, {
    DownloadProgressCallback? onProgress,
  }) async {
    final media = _media;
    if (media == null) {
      throw StateError('MediaRepository is required for audio downloads.');
    }
    if (!song.canDownloadAudio) {
      throw StateError('This media is not authorized for audio download.');
    }

    if (_tokens.containsKey(song.id)) {
      throw StateError('Download already in progress for ${song.id}');
    }

    final existing = await _db.getBySongId(song.id);
    if (existing != null &&
        existing.isAudio &&
        await File(existing.localPath).exists()) {
      return existing;
    }

    final token = CancelToken();
    _tokens[song.id] = token;

    try {
      onProgress?.call(0.02, determinate: false);
      var job = await media.requestAudioDownload(song.id);
      _activeAudioJobs[song.id] = job.jobId;

      job = await _pollAudioJob(
        media: media,
        job: job,
        cancelToken: token,
        onProgress: (jobProgress) {
          // Job phase occupies roughly the first 20% when determinate.
          onProgress?.call(
            0.02 + (jobProgress.clamp(0, 1) * 0.18),
            determinate: false,
          );
        },
      );

      if (token.isCancelled) {
        throw DioException(
          requestOptions: RequestOptions(path: song.id),
          type: DioExceptionType.cancel,
          error: 'Cancelled by user',
        );
      }

      final result = job.result;
      if (result == null || result.downloadUrl.trim().isEmpty) {
        throw StateError('Audio job completed without a download URL.');
      }

      // Use backend result.downloadUrl query as-is (jobId/expires/sig).
      // Only rewrite loopback host → MEDIA_API_BASE_URL for Android emulator
      // (127.0.0.1 on the emulator is not the host machine).
      final signedUrl = resolveSignedDownloadUrl(
        signedUrl: result.downloadUrl.trim(),
        mediaApiBaseUrl: _mediaApiBaseUrl,
      );

      return await _downloadUrl(
        song: song,
        url: signedUrl,
        mediaType: MediaType.audio,
        cancelToken: token,
        reuseToken: true,
        progressStart: 0.2,
        progressEnd: 1.0,
        onProgress: onProgress,
        attachAuth: false,
        jobId: job.jobId,
        expectedByteSize: result.byteSize > 0 ? result.byteSize : null,
      );
    } finally {
      _tokens.remove(song.id);
      _activeAudioJobs.remove(song.id);
    }
  }

  Future<AudioJob> _pollAudioJob({
    required MediaRepository media,
    required AudioJob job,
    required CancelToken cancelToken,
    ProgressCallback? onProgress,
  }) async {
    var current = job;
    while (current.status == AudioJobStatus.queued ||
        current.status == AudioJobStatus.processing) {
      if (cancelToken.isCancelled) {
        try {
          await media.cancelAudioJob(current.jobId);
        } catch (_) {}
        throw DioException(
          requestOptions: RequestOptions(path: current.jobId),
          type: DioExceptionType.cancel,
          error: 'Cancelled by user',
        );
      }

      onProgress?.call(current.progress);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      current = await media.getAudioJob(current.jobId);
    }

    if (current.status == AudioJobStatus.cancelled) {
      throw DioException(
        requestOptions: RequestOptions(path: current.jobId),
        type: DioExceptionType.cancel,
        error: 'Cancelled by user',
      );
    }

    if (current.status == AudioJobStatus.failed) {
      throw StateError(current.error ?? 'Audio job failed.');
    }

    if (current.status != AudioJobStatus.ready) {
      throw StateError('Audio job completed without a download URL.');
    }

    onProgress?.call(1);
    return current;
  }

  Future<DownloadItem> _downloadUrl({
    required Song song,
    required String url,
    required MediaType mediaType,
    CancelToken? cancelToken,
    bool reuseToken = false,
    double progressStart = 0,
    double progressEnd = 1,
    DownloadProgressCallback? onProgress,
    bool attachAuth = false,
    String? jobId,
    int? expectedByteSize,
  }) async {
    if (!reuseToken) {
      if (_tokens.containsKey(song.id)) {
        throw StateError('Download already in progress for ${song.id}');
      }
    }

    final existing = await _db.getBySongId(song.id);
    if (existing != null &&
        existing.mediaType == mediaType &&
        await File(existing.localPath).exists()) {
      return existing;
    }

    final String tempPath;
    final String finalPath;
    if (mediaType == MediaType.audio) {
      finalPath = await _storage.audioPathFor(song, jobId: jobId);
      tempPath = await _storage.audioTempPathFor(song, jobId: jobId);
    } else {
      finalPath = await _storage.pathFor(song.id, mediaType);
      tempPath = await _storage.tempPathFor(song.id, mediaType);
    }

    final tempFile = File(tempPath);
    if (await tempFile.exists()) {
      await tempFile.delete();
    }
    final existingFinal = File(finalPath);
    if (await existingFinal.exists()) {
      await existingFinal.delete();
    }

    final token = cancelToken ?? CancelToken();
    if (!reuseToken) {
      _tokens[song.id] = token;
    }

    try {
      // Signed MP3 URLs authorize via HMAC query params — do not attach Bearer.
      final options = Options(
        followRedirects: false,
        validateStatus: (status) =>
            status != null && status >= 200 && status < 300,
        headers: <String, dynamic>{
          'Accept': mediaType == MediaType.audio ? 'audio/mpeg,*/*' : '*/*',
        },
        // Explicitly avoid inheriting any Authorization from a shared Dio.
        extra: <String, dynamic>{
          'omitAuth': !attachAuth,
        },
      );

      await _dio.download(
        url,
        tempPath,
        cancelToken: token,
        options: options,
        onReceiveProgress: (received, total) {
          if (total <= 0) {
            // No Content-Length — keep indeterminate (do not fake %).
            onProgress?.call(progressStart, determinate: false);
            return;
          }
          final fraction = received / total;
          final mapped = progressStart +
              (fraction.clamp(0, 1) * (progressEnd - progressStart));
          onProgress?.call(mapped, determinate: true);
        },
      );

      if (!await tempFile.exists()) {
        throw StateError('Download was incomplete (missing file).');
      }

      final size = await tempFile.length();
      if (size <= 0) {
        await tempFile.delete();
        throw StateError('Download was empty.');
      }
      if (expectedByteSize != null &&
          expectedByteSize > 0 &&
          size < (expectedByteSize * 0.5).floor()) {
        // Guard against truncated transfers when backend advertised size.
        await tempFile.delete();
        throw StateError('Download was incomplete.');
      }

      final renamed = await tempFile.rename(finalPath);
      final finalSize = await renamed.length();

      final item = DownloadItem(
        songId: song.id,
        localPath: finalPath,
        fileSize: finalSize,
        downloadedAt: DateTime.now(),
        title: song.title,
        artist: song.artist,
        durationSeconds: song.duration?.inSeconds ?? 0,
        thumbnailUrl: song.thumbnailUrl,
        mediaType: mediaType,
        fileExtension: _storage.extensionFor(mediaType),
      );

      await _db.upsertDownload(item);
      onProgress?.call(progressEnd, determinate: true);
      return item;
    } on DioException catch (e) {
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      // Never log the signed query string.
      assert(() {
        // ignore: avoid_print
        print(
          'Download HTTP failure '
          'status=${e.response?.statusCode} '
          'url=${SafeFilename.redactUrl(url)}',
        );
        return true;
      }());
      rethrow;
    } catch (e) {
      if (await tempFile.exists()) {
        await tempFile.delete();
      }
      rethrow;
    } finally {
      if (!reuseToken) {
        _tokens.remove(song.id);
      }
    }
  }

  void cancel(String songId) {
    final token = _tokens.remove(songId);
    token?.cancel('Cancelled by user');

    final jobId = _activeAudioJobs.remove(songId);
    final media = _media;
    if (jobId != null && media != null) {
      media.cancelAudioJob(jobId);
    }
  }

  Future<void> deleteSong(String songId) async {
    cancel(songId);
    final existing = await _db.getBySongId(songId);
    if (existing != null) {
      await _storage.deleteAt(existing.localPath);
      // Also clear legacy mediaId-keyed paths if present.
      await _storage.deleteFiles(songId, existing.mediaType);
    } else {
      await _storage.deleteAllFor(songId);
    }
    await _db.deleteDownload(songId);
  }

  Future<void> clearAll(List<String> songIds) async {
    for (final id in songIds) {
      cancel(id);
      final existing = await _db.getBySongId(id);
      if (existing != null) {
        await _storage.deleteAt(existing.localPath);
      }
      await _storage.deleteAllFor(id);
    }
    await _db.clearDownloads();
  }
}
