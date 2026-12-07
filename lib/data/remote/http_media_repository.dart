import 'package:dio/dio.dart';

import '../../core/supabase_config.dart';
import '../models/audio_job.dart';
import '../models/home_feed.dart';
import '../models/media_item.dart';
import 'media_repository.dart';

/// HTTPS client for the Lyrify media backend (`MEDIA_API_BASE_URL`).
class HttpMediaRepository implements MediaRepository {
  HttpMediaRepository({
    Dio? dio,
    String? baseUrl,
    this._accessTokenProvider,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 60),
              ),
            ),
        _baseUrl = (baseUrl ?? SupabaseConfig.mediaApiBaseUrl).trim();

  final Dio _dio;
  final String _baseUrl;
  final Future<String?> Function()? _accessTokenProvider;

  bool get isConfigured => _baseUrl.isNotEmpty;
  String get baseUrl => _baseUrl;

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final root = _baseUrl.endsWith('/')
        ? _baseUrl.substring(0, _baseUrl.length - 1)
        : _baseUrl;
    return Uri.parse('$root$path').replace(queryParameters: query);
  }

  Future<Options> _options() async {
    final headers = <String, dynamic>{
      'Accept': 'application/json',
    };
    final token = await _accessTokenProvider?.call();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return Options(headers: headers);
  }

  Never _throwFromDio(DioException e) {
    final data = e.response?.data;
    if (data is Map) {
      final code = (data['code'] as String?) ?? 'upstream';
      final message = (data['message'] as String?) ??
          'Media API request failed.';
      throw MediaApiException(message, code: code);
    }

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        throw MediaApiException(
          'The media API timed out. Check that the backend is running.',
          code: 'upstream',
        );
      case DioExceptionType.connectionError:
        throw MediaApiException(
          'Could not reach the media API. Check MEDIA_API_BASE_URL '
          '(Android emulator: use http://10.0.2.2:<port>).',
          code: 'upstream',
        );
      case DioExceptionType.cancel:
        throw MediaApiException('Request cancelled.', code: 'upstream');
      default:
        throw MediaApiException(
          'Could not reach the media API. Check MEDIA_API_BASE_URL.',
          code: 'upstream',
        );
    }
  }

  @override
  Future<List<MediaItem>> search(String query, {int limit = 20}) async {
    if (!isConfigured) {
      throw MediaApiException(
        'MEDIA_API_BASE_URL is not configured.',
        code: 'validation',
      );
    }

    try {
      final response = await _dio.getUri<Map<String, dynamic>>(
        _uri('/v1/search', {
          'q': query,
          'limit': '$limit',
        }),
        options: await _options(),
      );
      final items = response.data?['items'];
      if (items is! List) return const [];
      return items
          .whereType<Map>()
          .map((raw) => MediaItem.fromJson(Map<String, dynamic>.from(raw)))
          .toList();
    } on DioException catch (e) {
      _throwFromDio(e);
    }
  }

  @override
  Future<MediaItem> getMedia(String id) async {
    try {
      final response = await _dio.getUri<Map<String, dynamic>>(
        _uri('/v1/media/$id'),
        options: await _options(),
      );
      final data = response.data;
      if (data == null) {
        throw MediaApiException('Media not found.', code: 'not_found');
      }
      return MediaItem.fromJson(data);
    } on DioException catch (e) {
      _throwFromDio(e);
    }
  }

  @override
  Future<MediaPlaybackInfo> getPlayback(String id) async {
    try {
      final response = await _dio.getUri<Map<String, dynamic>>(
        _uri('/v1/media/$id/playback'),
        options: await _options(),
      );
      final data = response.data;
      if (data == null) {
        throw MediaApiException('Playback info missing.', code: 'not_found');
      }
      return MediaPlaybackInfo.fromJson(data);
    } on DioException catch (e) {
      _throwFromDio(e);
    }
  }

  @override
  Future<HomeFeed> getHome() async {
    if (!isConfigured) {
      throw MediaApiException(
        'MEDIA_API_BASE_URL is not configured.',
        code: 'validation',
      );
    }

    try {
      final response = await _dio.getUri<Map<String, dynamic>>(
        _uri('/v1/home'),
        options: await _options(),
      );
      final data = response.data;
      if (data == null) {
        throw MediaApiException('Empty home feed response.', code: 'internal');
      }
      return HomeFeed.fromJson(data);
    } on DioException catch (e) {
      _throwFromDio(e);
    }
  }

  @override
  Future<AudioJob> requestAudioDownload(
    String id, {
    String format = 'mp3',
  }) async {
    try {
      final response = await _dio.postUri<Map<String, dynamic>>(
        _uri('/v1/media/$id/audio-jobs'),
        data: {'format': format},
        options: await _options(),
      );
      final data = response.data;
      if (data == null) {
        throw MediaApiException('Empty audio job response.', code: 'internal');
      }
      return AudioJob.fromJson(data);
    } on DioException catch (e) {
      _throwFromDio(e);
    }
  }

  @override
  Future<AudioJob> getAudioJob(String jobId) async {
    try {
      final response = await _dio.getUri<Map<String, dynamic>>(
        _uri('/v1/audio-jobs/$jobId'),
        options: await _options(),
      );
      final data = response.data;
      if (data == null) {
        throw MediaApiException('Audio job not found.', code: 'not_found');
      }
      return AudioJob.fromJson(data);
    } on DioException catch (e) {
      _throwFromDio(e);
    }
  }

  @override
  Future<AudioJob> cancelAudioJob(String jobId) async {
    try {
      final response = await _dio.postUri<Map<String, dynamic>>(
        _uri('/v1/audio-jobs/$jobId/cancel'),
        options: await _options(),
      );
      final data = response.data;
      if (data == null) {
        throw MediaApiException('Cancel failed.', code: 'internal');
      }
      return AudioJob.fromJson(data);
    } on DioException catch (e) {
      _throwFromDio(e);
    }
  }
}
