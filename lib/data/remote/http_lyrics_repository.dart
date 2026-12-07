import 'package:dio/dio.dart';

import '../../core/supabase_config.dart';
import '../models/lyrics.dart';
import 'lyrics_repository.dart';
import 'media_repository.dart';

/// HTTPS lyrics client for `GET /v1/media/:id/lyrics`.
class HttpLyricsRepository implements LyricsRepository {
  HttpLyricsRepository({
    Dio? dio,
    String? baseUrl,
  })  : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 20),
                receiveTimeout: const Duration(seconds: 30),
              ),
            ),
        _baseUrl = (baseUrl ?? SupabaseConfig.mediaApiBaseUrl).trim();

  final Dio _dio;
  final String _baseUrl;

  bool get isConfigured => _baseUrl.isNotEmpty;

  Uri _uri(String path, [Map<String, dynamic>? query]) {
    final root = _baseUrl.endsWith('/')
        ? _baseUrl.substring(0, _baseUrl.length - 1)
        : _baseUrl;
    return Uri.parse('$root$path').replace(queryParameters: query);
  }

  @override
  Future<LyricsDocument?> getLyrics(
    String mediaId, {
    String? title,
    String? artist,
  }) async {
    if (!isConfigured) {
      throw MediaApiException(
        'MEDIA_API_BASE_URL is not configured.',
        code: 'validation',
      );
    }

    try {
      final response = await _dio.getUri<Map<String, dynamic>>(
        _uri('/v1/media/$mediaId/lyrics', {
          if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
          if (artist != null && artist.trim().isNotEmpty)
            'artist': artist.trim(),
        }),
        options: Options(headers: {'Accept': 'application/json'}),
      );
      final data = response.data;
      if (data == null) return null;
      return LyricsDocument.fromJson(data);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 404) return null;
      final data = e.response?.data;
      if (data is Map) {
        throw MediaApiException(
          (data['message'] as String?) ?? 'Lyrics request failed.',
          code: (data['code'] as String?) ?? 'upstream',
        );
      }
      throw MediaApiException(
        'Could not reach the media API for lyrics.',
        code: 'upstream',
      );
    }
  }
}
