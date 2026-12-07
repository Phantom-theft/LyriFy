import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:lyrify_app/data/models/media_type.dart';
import 'package:lyrify_app/data/models/song.dart';
import 'package:lyrify_app/data/remote/http_media_repository.dart';
import 'package:lyrify_app/data/remote/media_repository.dart';
import 'package:lyrify_app/providers/catalog_provider.dart';

class _ScriptedAdapter implements HttpClientAdapter {
  _ScriptedAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    return handler(options);
  }
}

ResponseBody _json(Object data, {int status = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    status,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );
}

void main() {
  const sampleItem = {
    'id': 'dQw4w9WgXcQ',
    'title': 'Never Gonna Give You Up',
    'artist': 'Rick Astley',
    'thumbnailUrl': 'https://i.ytimg.com/vi/dQw4w9WgXcQ/hqdefault.jpg',
    'sourceType': 'youtube',
    'playback': {
      'mode': 'youtube_iframe',
      'youtubeVideoId': 'dQw4w9WgXcQ',
      'streamUrl': null,
    },
    'download': {
      'allowed': false,
      'reason': 'Media is not on the download allowlist.',
    },
    'durationSeconds': 213,
  };

  test('search parses MediaItem list and sends bearer token', () async {
    String? authHeader;
    final dio = Dio();
    dio.httpClientAdapter = _ScriptedAdapter((options) async {
      authHeader = options.headers['Authorization'] as String?;
      expect(options.uri.path, '/v1/search');
      expect(options.uri.queryParameters['q'], 'never');
      return _json({'items': [sampleItem]});
    });

    final repo = HttpMediaRepository(
      dio: dio,
      baseUrl: 'http://10.0.2.2:8787',
      accessTokenProvider: () async => 'test-access-token',
    );

    final items = await repo.search('never');
    expect(items, hasLength(1));
    expect(items.first.id, 'dQw4w9WgXcQ');
    expect(items.first.playback.mode, PlaybackMode.youtubeIframe);
    expect(items.first.playback.youtubeVideoId, 'dQw4w9WgXcQ');
    expect(items.first.download.allowed, isFalse);
    expect(authHeader, 'Bearer test-access-token');

    final song = Song.fromMediaItem(items.first);
    expect(song.isYoutube, isTrue);
    expect(song.youtubeVideoId, 'dQw4w9WgXcQ');
    expect(song.canDownloadAudio, isFalse);
    expect(song.canDownload, isFalse);
  });

  test('search maps empty items', () async {
    final dio = Dio();
    dio.httpClientAdapter = _ScriptedAdapter((options) async {
      return _json({'items': []});
    });

    final repo = HttpMediaRepository(
      dio: dio,
      baseUrl: 'http://example.com',
    );
    expect(await repo.search('zz'), isEmpty);
  });

  test('search maps backend error JSON', () async {
    final dio = Dio();
    dio.httpClientAdapter = _ScriptedAdapter((options) async {
      return _json(
        {'code': 'validation', 'message': 'Query must be at least 2 characters.'},
        status: 400,
      );
    });

    final repo = HttpMediaRepository(
      dio: dio,
      baseUrl: 'http://example.com',
    );

    expect(
      () => repo.search('x'),
      throwsA(
        isA<MediaApiException>()
            .having((e) => e.code, 'code', 'validation')
            .having(
              (e) => e.message,
              'message',
              'Query must be at least 2 characters.',
            ),
      ),
    );
  });

  test('search maps connection failure', () async {
    final dio = Dio();
    dio.httpClientAdapter = _ScriptedAdapter((options) async {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        error: 'SocketException',
      );
    });

    final repo = HttpMediaRepository(
      dio: dio,
      baseUrl: 'http://10.0.2.2:8787',
    );

    expect(
      () => repo.search('hello'),
      throwsA(
        isA<MediaApiException>().having((e) => e.code, 'code', 'upstream'),
      ),
    );
  });

  test('getPlayback returns youtube iframe payload', () async {
    final dio = Dio();
    dio.httpClientAdapter = _ScriptedAdapter((options) async {
      expect(options.uri.path, '/v1/media/dQw4w9WgXcQ/playback');
      return _json({
        'mode': 'youtube_iframe',
        'youtubeVideoId': 'dQw4w9WgXcQ',
        'streamUrl': null,
      });
    });

    final repo = HttpMediaRepository(
      dio: dio,
      baseUrl: 'http://example.com',
    );
    final playback = await repo.getPlayback('dQw4w9WgXcQ');
    expect(playback.mode, PlaybackMode.youtubeIframe);
    expect(playback.youtubeVideoId, 'dQw4w9WgXcQ');
  });

  test('CatalogProvider uses HttpMediaRepository search results', () async {
    final dio = Dio();
    dio.httpClientAdapter = _ScriptedAdapter((options) async {
      return _json({'items': [sampleItem]});
    });
    final repo = HttpMediaRepository(
      dio: dio,
      baseUrl: 'http://example.com',
    );
    final catalog = CatalogProvider(mediaRepository: repo);

    await catalog.search('never');
    expect(catalog.usesHttpMediaApi, isTrue);
    expect(catalog.searchResults, hasLength(1));
    expect(catalog.searchResults.first.youtubeVideoId, 'dQw4w9WgXcQ');
    // sampleItem simulates a blocked/denied payload.
    expect(catalog.searchResults.first.canDownloadAudio, isFalse);
  });

  test('download.allowed true enables Flutter Download button gating', () async {
    final allowedItem = {
      ...sampleItem,
      'download': {
        'allowed': true,
        'reason': 'Authorized for authenticated offline MP3 extraction.',
      },
    };
    final dio = Dio();
    dio.httpClientAdapter = _ScriptedAdapter((options) async {
      return _json({'items': [allowedItem]});
    });
    final catalog = CatalogProvider(
      mediaRepository: HttpMediaRepository(
        dio: dio,
        baseUrl: 'http://example.com',
      ),
    );

    await catalog.search('never');
    expect(catalog.searchResults.first.canDownloadAudio, isTrue);
    expect(catalog.searchResults.first.canDownload, isTrue);
  });

  test('CatalogProvider validates short queries without calling API', () async {
    var called = false;
    final dio = Dio();
    dio.httpClientAdapter = _ScriptedAdapter((options) async {
      called = true;
      return _json({'items': []});
    });
    final catalog = CatalogProvider(
      mediaRepository: HttpMediaRepository(
        dio: dio,
        baseUrl: 'http://example.com',
      ),
    );

    await catalog.search('a');
    expect(called, isFalse);
    expect(catalog.searchErrorCode, 'validation');
    expect(catalog.searchResults, isEmpty);
  });

  test('CatalogProvider retrySearch reuses last query', () async {
    var calls = 0;
    final dio = Dio();
    dio.httpClientAdapter = _ScriptedAdapter((options) async {
      calls += 1;
      if (calls == 1) {
        return _json(
          {'code': 'upstream', 'message': 'Media search worker failed.'},
          status: 502,
        );
      }
      return _json({'items': [sampleItem]});
    });
    final catalog = CatalogProvider(
      mediaRepository: HttpMediaRepository(
        dio: dio,
        baseUrl: 'http://example.com',
      ),
    );

    await catalog.search('never');
    expect(catalog.searchError, isNotNull);

    await catalog.retrySearch();
    expect(catalog.searchError, isNull);
    expect(catalog.searchResults, hasLength(1));
    expect(calls, 2);
  });
}
