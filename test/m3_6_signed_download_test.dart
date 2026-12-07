import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:lyrify_app/data/local/local_db.dart';
import 'package:lyrify_app/data/models/audio_job.dart';
import 'package:lyrify_app/data/models/media_item.dart';
import 'package:lyrify_app/data/models/home_feed.dart';
import 'package:lyrify_app/data/models/media_type.dart';
import 'package:lyrify_app/data/models/song.dart';
import 'package:lyrify_app/data/remote/media_repository.dart';
import 'package:lyrify_app/data/storage/download_manager.dart';
import 'package:lyrify_app/data/storage/media_storage.dart';
import 'package:lyrify_app/data/storage/safe_filename.dart';
import 'package:lyrify_app/providers/download_provider.dart';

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

class _StatusAdapter implements HttpClientAdapter {
  _StatusAdapter({
    required this.status,
    this.bytes,
    this.includeContentLength = true,
  });

  final int status;
  final Uint8List? bytes;
  final bool includeContentLength;

  String? lastUrl;
  Map<String, dynamic>? lastHeaders;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastUrl = options.uri.toString();
    lastHeaders = Map<String, dynamic>.from(options.headers);

    if (status < 200 || status >= 300) {
      return ResponseBody.fromString(
        '{"code":"unauthorized","message":"Invalid download URL."}',
        status,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        },
      );
    }

    final body = bytes ?? Uint8List.fromList(List<int>.filled(1024, 3));
    final headers = <String, List<String>>{
      Headers.contentTypeHeader: ['audio/mpeg'],
    };
    if (includeContentLength) {
      headers[Headers.contentLengthHeader] = ['${body.length}'];
    }
    return ResponseBody.fromBytes(body, status, headers: headers);
  }
}

class _ReadyRepo implements MediaRepository {
  _ReadyRepo(this.downloadUrl, {this.byteSize = 1024});

  final String downloadUrl;
  final int byteSize;
  final Map<String, AudioJob> jobs = {};

  @override
  Future<List<MediaItem>> search(String query, {int limit = 20}) async => [];

  @override
  Future<MediaItem> getMedia(String id) async {
    return MediaItem(
      id: id,
      title: 'Test Track',
      artist: 'Tester',
      thumbnailUrl: '',
      sourceType: MediaSourceType.youtube,
      playback: MediaPlaybackInfo(
        mode: PlaybackMode.youtubeIframe,
        youtubeVideoId: id,
      ),
      download: const MediaDownloadInfo(allowed: true),
      durationSeconds: 30,
    );
  }

  @override
  Future<MediaPlaybackInfo> getPlayback(String id) async =>
      (await getMedia(id)).playback;

  @override
  Future<AudioJob> requestAudioDownload(
    String id, {
    String format = 'mp3',
  }) async {
    final jobId = 'job_$id';
    final job = AudioJob(
      jobId: jobId,
      mediaId: id,
      status: AudioJobStatus.ready,
      progress: 1,
      result: AudioJobResult(
        downloadUrl: downloadUrl,
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        fileName: '$id.mp3',
        contentType: 'audio/mpeg',
        byteSize: byteSize,
      ),
    );
    jobs[jobId] = job;
    return job;
  }

  @override
  Future<AudioJob> getAudioJob(String jobId) async {
    final job = jobs[jobId];
    if (job == null) {
      throw MediaApiException('missing', code: 'not_found');
    }
    return job;
  }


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
    final job = jobs[jobId]!;
    final cancelled = AudioJob(
      jobId: job.jobId,
      mediaId: job.mediaId,
      status: AudioJobStatus.cancelled,
      progress: 0,
      error: 'Cancelled',
    );
    jobs[jobId] = cancelled;
    return cancelled;
  }
}

class _MissingUrlRepo implements MediaRepository {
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
      result: null,
    );
  }

  @override
  Future<AudioJob> getAudioJob(String jobId) async {
    return AudioJob(
      jobId: jobId,
      mediaId: 'x',
      status: AudioJobStatus.ready,
      progress: 1,
      result: null,
    );
  }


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

Song _song(String id) => Song(
      id: id,
      title: 'Never Gonna Give You Up',
      artist: 'Rick Astley',
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: id,
      duration: const Duration(seconds: 213),
      downloadAllowed: true,
    );

void main() {
  late Directory tempDir;
  late LocalDb localDb;
  late MediaStorage storage;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = await Directory.systemTemp.createTemp('lyrify_m36_');
    PathProviderPlatform.instance = _FakePathProvider(tempDir.path);
    storage = MediaStorage(overrideRoot: Directory('${tempDir.path}/lyrify'));

    localDb = LocalDb(
      database: await databaseFactory.openDatabase(
        '${tempDir.path}/lyrify_test.db',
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
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    } on PathAccessException {
      // ignore
    }
  });

  test('filename sanitizes path traversal and keeps .mp3', () {
    final name = SafeFilename.audioMp3(
      mediaId: 'abc123',
      title: '../evil/Title?',
      artist: 'Art|ist',
      jobId: 'job_1',
    );
    expect(name.endsWith('.mp3'), isTrue);
    expect(name.contains('..'), isFalse);
    expect(name.contains('/'), isFalse);
    expect(name.contains('\\'), isFalse);
    expect(name, contains('Artist'));
    expect(name, contains('evilTitle'));
    expect(name, contains('abc123'));
  });

  test('filename falls back when metadata missing', () {
    final name = SafeFilename.audioMp3(
      mediaId: 'mid',
      title: '',
      artist: '',
      jobId: 'job_xyz',
    );
    expect(name, 'Lyrify Download job_xyz (mid).mp3');
  });

  test('redactUrl keeps jobId/expires but redacts sig', () {
    const url =
        'http://127.0.0.1:8787/v1/audio/download?jobId=job_1&expires=1&sig=deadbeef';
    final redacted = SafeFilename.redactUrl(url);
    expect(redacted, contains('jobId=job_1'));
    expect(redacted, contains('expires=1'));
    expect(redacted, contains('sig=%5Bredacted%5D'));
    expect(redacted, isNot(contains('deadbeef')));
    expect(redacted, contains('/v1/audio/download'));
  });

  test('ready job with downloadUrl downloads exact signed URL without Bearer',
      () async {
    const signed =
        'http://127.0.0.1:8787/v1/audio/download?jobId=job_track1&expires=9999999999&sig=abc123sig';
    final adapter = _StatusAdapter(
      status: 200,
      bytes: Uint8List.fromList(List<int>.filled(2048, 9)),
    );
    final dio = Dio(
      BaseOptions(headers: {'Authorization': 'Bearer should-not-send'}),
    );
    dio.httpClientAdapter = adapter;

    final media = _ReadyRepo(signed, byteSize: 2048);
    final manager = DownloadManager(
      db: localDb,
      storage: storage,
      mediaRepository: media,
      dio: dio,
    );

    final item = await manager.downloadAudio(_song('track1'));
    expect(adapter.lastUrl, signed);
    expect(adapter.lastHeaders?['Authorization'], isNull);
    expect(item.isAudio, isTrue);
    expect(item.localPath.endsWith('.mp3'), isTrue);
    expect(item.localPath, contains('Rick Astley - Never Gonna Give You Up'));
    expect(await File(item.localPath).exists(), isTrue);
    expect(await File(item.localPath).length(), 2048);
  });

  test('provider shows downloading then completed; blocks duplicates', () async {
    const signed =
        'http://example.com/v1/audio/download?jobId=j&expires=9&sig=s';
    final adapter = _StatusAdapter(
      status: 200,
      bytes: Uint8List.fromList(List<int>.filled(512, 1)),
    );
    final dio = Dio();
    dio.httpClientAdapter = adapter;

    final media = _ReadyRepo(signed, byteSize: 512);
    final manager = DownloadManager(
      db: localDb,
      storage: storage,
      mediaRepository: media,
      dio: dio,
    );
    final provider = DownloadProvider(
      db: localDb,
      storage: storage,
      mediaRepository: media,
      manager: manager,
    );
    await provider.init();

    final song = _song('dup1');
    final first = provider.download(song);
    expect(provider.isDownloading('dup1'), isTrue);

    // Duplicate while active is ignored.
    await provider.download(song);
    await first;

    expect(provider.isDownloaded('dup1'), isTrue);
    expect(provider.isDownloading('dup1'), isFalse);
    expect(provider.activeFor('dup1'), isNull);
  });

  test('HTTP 403/404/410 map to failed state with friendly errors', () async {
    for (final status in [403, 404, 410]) {
      final dir = await Directory.systemTemp.createTemp('lyrify_m36_err_');
      PathProviderPlatform.instance = _FakePathProvider(dir.path);
      final errStorage =
          MediaStorage(overrideRoot: Directory('${dir.path}/lyrify'));
      final errDb = LocalDb(
        database: await databaseFactory.openDatabase(
          '${dir.path}/db.sqlite',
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

      final adapter = _StatusAdapter(status: status);
      final dio = Dio();
      dio.httpClientAdapter = adapter;
      final media = _ReadyRepo(
        'http://example.com/v1/audio/download?jobId=j&expires=9&sig=s',
      );
      final manager = DownloadManager(
        db: errDb,
        storage: errStorage,
        mediaRepository: media,
        dio: dio,
      );
      final provider = DownloadProvider(
        db: errDb,
        storage: errStorage,
        mediaRepository: media,
        manager: manager,
      );
      await provider.init();

      final song = _song('err_$status');
      await provider.download(song);

      final active = provider.activeFor(song.id);
      expect(active?.status, ActiveDownloadStatus.failed);
      expect(active?.error, isNotNull);
      expect(active!.error!.toLowerCase(), isNot(contains('sig=')));
      expect(provider.isDownloaded(song.id), isFalse);

      await errDb.close();
      await dir.delete(recursive: true);
    }
  });

  test('missing downloadUrl does not crash', () async {
    final dio = Dio();
    dio.httpClientAdapter = _StatusAdapter(status: 200);
    final manager = DownloadManager(
      db: localDb,
      storage: storage,
      mediaRepository: _MissingUrlRepo(),
      dio: dio,
    );
    final provider = DownloadProvider(
      db: localDb,
      storage: storage,
      mediaRepository: _MissingUrlRepo(),
      manager: manager,
    );
    await provider.init();

    await provider.download(_song('nourl'));
    final active = provider.activeFor('nourl');
    expect(active?.status, ActiveDownloadStatus.failed);
    expect(active?.error, contains('not ready'));
  });

  test('progress is determinate only when Content-Length is present', () async {
    final seen = <bool>[];
    final adapter = _StatusAdapter(
      status: 200,
      bytes: Uint8List.fromList(List<int>.filled(800, 2)),
      includeContentLength: false,
    );
    final dio = Dio();
    dio.httpClientAdapter = adapter;
    final media = _ReadyRepo(
      'http://example.com/v1/audio/download?jobId=j&expires=9&sig=s',
      byteSize: 800,
    );
    final manager = DownloadManager(
      db: localDb,
      storage: storage,
      mediaRepository: media,
      dio: dio,
    );

    await manager.downloadAudio(
      _song('indet'),
      onProgress: (p, {required determinate}) {
        seen.add(determinate);
      },
    );

    // File phase without Content-Length must report indeterminate.
    expect(seen.contains(false), isTrue);
  });

  test('Flutter sources do not contain signing secret', () async {
    final lib = Directory('lib');
    expect(await lib.exists(), isTrue);
    await for (final entity in lib.list(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final text = await entity.readAsString();
      expect(text, isNot(contains('AUDIO_URL_SIGNING_SECRET')));
      expect(text, isNot(contains('createHmac')));
      expect(text.toLowerCase(), isNot(contains('hmac-sha256')));
    }
  });
}
