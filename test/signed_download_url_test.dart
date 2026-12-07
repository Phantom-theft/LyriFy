import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:lyrify_app/data/local/local_db.dart';
import 'package:lyrify_app/data/models/audio_job.dart';
import 'package:lyrify_app/data/models/media_item.dart';
import 'package:lyrify_app/data/models/home_feed.dart';
import 'package:lyrify_app/data/models/song.dart';
import 'package:lyrify_app/data/remote/media_repository.dart';
import 'package:lyrify_app/data/storage/download_manager.dart';
import 'package:lyrify_app/data/storage/media_storage.dart';
import 'package:lyrify_app/data/storage/signed_download_url.dart';

import 'dart:io';

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this.root);
  final String root;

  @override
  Future<String?> getApplicationDocumentsPath() async => root;

  @override
  Future<String?> getApplicationSupportPath() async => root;

  @override
  Future<String?> getTemporaryPath() async => root;
}

class _CaptureAdapter implements HttpClientAdapter {
  String? lastUrl;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastUrl = options.uri.toString();
    final body = Uint8List.fromList(List<int>.filled(256, 1));
    return ResponseBody.fromBytes(
      body,
      200,
      headers: {
        Headers.contentTypeHeader: ['audio/mpeg'],
        Headers.contentLengthHeader: ['${body.length}'],
      },
    );
  }
}

class _ReadyRepo implements MediaRepository {
  _ReadyRepo(this.downloadUrl);
  final String downloadUrl;

  @override
  Future<List<MediaItem>> search(String query, {int limit = 20}) async => [];

  @override
  Future<MediaItem> getMedia(String id) async => throw UnimplementedError();

  @override
  Future<MediaPlaybackInfo> getPlayback(String id) async =>
      throw UnimplementedError();

  @override
  Future<AudioJob> requestAudioDownload(
    String id, {
    String format = 'mp3',
  }) async {
    return AudioJob(
      jobId: 'job_$id',
      mediaId: id,
      status: AudioJobStatus.ready,
      progress: 1,
      result: AudioJobResult(
        downloadUrl: downloadUrl,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        fileName: '$id.mp3',
        contentType: 'audio/mpeg',
        byteSize: 256,
      ),
    );
  }

  @override
  Future<AudioJob> getAudioJob(String jobId) async =>
      requestAudioDownload(jobId.replaceFirst('job_', ''));


  @override
  Future<HomeFeed> getHome() async {
    return const HomeFeed(
      popular: [],
      recommended: [],
      recent: [],
    );
  }
  @override
  Future<AudioJob> cancelAudioJob(String jobId) async {
    return AudioJob(
      jobId: jobId,
      mediaId: 'x',
      status: AudioJobStatus.cancelled,
      progress: 0,
    );
  }
}

void main() {
  test('resolveSignedDownloadUrl rewrites loopback to MEDIA_API_BASE_URL', () {
    const signed =
        'http://127.0.0.1:8787/v1/audio/download?jobId=job_abc&expires=999&sig=deadbeef';
    final resolved = resolveSignedDownloadUrl(
      signedUrl: signed,
      mediaApiBaseUrl: 'http://10.0.2.2:8787',
    );
    expect(
      resolved,
      'http://10.0.2.2:8787/v1/audio/download?jobId=job_abc&expires=999&sig=deadbeef',
    );
  });

  test('resolveSignedDownloadUrl preserves non-loopback hosts', () {
    const signed =
        'http://10.0.2.2:8787/v1/audio/download?jobId=job_abc&expires=999&sig=deadbeef';
    final resolved = resolveSignedDownloadUrl(
      signedUrl: signed,
      mediaApiBaseUrl: 'http://10.0.2.2:8787',
    );
    expect(resolved, signed);
  });

  test('resolveSignedDownloadUrl does not drop query params', () {
    const signed =
        'http://localhost:8787/v1/audio/download?jobId=job_1&expires=1&sig=abc123';
    final resolved = resolveSignedDownloadUrl(
      signedUrl: signed,
      mediaApiBaseUrl: 'http://10.0.2.2:8787',
    );
    final uri = Uri.parse(resolved);
    expect(uri.queryParameters['jobId'], 'job_1');
    expect(uri.queryParameters['expires'], '1');
    expect(uri.queryParameters['sig'], 'abc123');
  });

  group('DownloadManager host rewrite', () {
    late Directory tempDir;
    late LocalDb localDb;
    late MediaStorage storage;

    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      tempDir = await Directory.systemTemp.createTemp('lyrify_rewrite_');
      PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
      storage = MediaStorage(overrideRoot: Directory('${tempDir.path}/lyrify'));
      localDb = LocalDb(
        database: await databaseFactory.openDatabase(
          '${tempDir.path}/db.sqlite',
          options: OpenDatabaseOptions(
            version: LocalDb.schemaVersion,
            onCreate: (db, version) async {
              await db.execute('''
                CREATE TABLE downloaded_videos (
                  song_id TEXT PRIMARY KEY,
                  local_path TEXT NOT NULL,
                  file_size INTEGER NOT NULL,
                  downloaded_at TEXT NOT NULL,
                  title TEXT NOT NULL,
                  artist TEXT NOT NULL,
                  duration_seconds INTEGER NOT NULL,
                  thumbnail_url TEXT NOT NULL,
                  media_type TEXT NOT NULL DEFAULT 'video',
                  file_extension TEXT NOT NULL DEFAULT 'mp4'
                )
              ''');
            },
          ),
        ),
      );
    });

    tearDown(() async {
      await localDb.close();
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    });

    test('downloadAudio uses rewritten 10.0.2.2 host with full signed query',
        () async {
      const backendSigned =
          'http://127.0.0.1:8787/v1/audio/download?jobId=job_track&expires=999999&sig=cafebabe';
      final adapter = _CaptureAdapter();
      final dio = Dio();
      dio.httpClientAdapter = adapter;

      final manager = DownloadManager(
        db: localDb,
        storage: storage,
        mediaRepository: _ReadyRepo(backendSigned),
        dio: dio,
        mediaApiBaseUrl: 'http://10.0.2.2:8787',
      );

      await manager.downloadAudio(
        const Song(
          id: 'trackid01',
          title: 'Tone',
          artist: 'Test',
          thumbnailUrl: '',
          source: SongSource.youtube,
          youtubeVideoId: 'trackid01',
          downloadAllowed: true,
        ),
      );

      expect(adapter.lastUrl, isNotNull);
      expect(adapter.lastUrl, startsWith('http://10.0.2.2:8787/v1/audio/download?'));
      expect(adapter.lastUrl, contains('jobId=job_track'));
      expect(adapter.lastUrl, contains('expires=999999'));
      expect(adapter.lastUrl, contains('sig=cafebabe'));
      expect(adapter.lastUrl, isNot(contains('127.0.0.1')));
    });
  });
}
