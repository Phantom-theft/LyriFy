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
import 'package:lyrify_app/data/storage/download_errors.dart';
import 'package:lyrify_app/data/storage/download_manager.dart';
import 'package:lyrify_app/data/storage/media_storage.dart';
import 'package:lyrify_app/providers/download_provider.dart';

/// M3.7 Flutter-side end-to-end verification.
///
/// Uses a scripted HTTP adapter that returns a **real MP3** (generated with
/// FFmpeg when available) so DownloadManager → local storage → just_audio
/// can be verified without hitting YouTube / copyrighted media.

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

class _SignedDownloadAdapter implements HttpClientAdapter {
  _SignedDownloadAdapter({
    required this.mp3Bytes,
    this.status = 200,
    this.failWriteAfterHeaders = false,
  });

  final Uint8List mp3Bytes;
  final int status;
  final bool failWriteAfterHeaders;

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

    if (failWriteAfterHeaders) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.unknown,
        error: const FileSystemException('Disk full'),
      );
    }

    return ResponseBody.fromBytes(
      mp3Bytes,
      200,
      headers: {
        Headers.contentTypeHeader: ['audio/mpeg'],
        Headers.contentLengthHeader: ['${mp3Bytes.length}'],
      },
    );
  }
}

class _PipelineRepo implements MediaRepository {
  _PipelineRepo({
    required this.signedUrl,
    this.byteSize = 0,
    this.failJob = false,
    this.omitDownloadUrl = false,
  });

  final String signedUrl;
  final int byteSize;
  final bool failJob;
  final bool omitDownloadUrl;
  final Map<String, AudioJob> jobs = {};

  @override
  Future<List<MediaItem>> search(String query, {int limit = 20}) async {
    return [
      MediaItem(
        id: 'e2e_allowed_media',
        title: 'E2E Fixture Tone',
        artist: 'Lyrify Test',
        thumbnailUrl: '',
        sourceType: MediaSourceType.youtube,
        playback: const MediaPlaybackInfo(
          mode: PlaybackMode.youtubeIframe,
          youtubeVideoId: 'e2e_allowed_media',
        ),
        download: const MediaDownloadInfo(allowed: true),
        durationSeconds: 2,
      ),
    ];
  }

  @override
  Future<MediaItem> getMedia(String id) async => (await search(id)).first;

  @override
  Future<MediaPlaybackInfo> getPlayback(String id) async =>
      (await getMedia(id)).playback;

  @override
  Future<AudioJob> requestAudioDownload(
    String id, {
    String format = 'mp3',
  }) async {
    final jobId = 'job_$id';
    if (failJob) {
      final failed = AudioJob(
        jobId: jobId,
        mediaId: id,
        status: AudioJobStatus.failed,
        progress: 0,
        error: 'Audio conversion failed.',
      );
      jobs[jobId] = failed;
      return failed;
    }

    final job = AudioJob(
      jobId: jobId,
      mediaId: id,
      status: AudioJobStatus.ready,
      progress: 1,
      result: omitDownloadUrl
          ? null
          : AudioJobResult(
              downloadUrl: signedUrl,
              expiresAt: DateTime.now().add(const Duration(minutes: 15)),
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
      throw MediaApiException('missing', code: 'job_not_found');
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

Song _song() => const Song(
      id: 'e2e_allowed_media',
      title: 'E2E Fixture Tone',
      artist: 'Lyrify Test',
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: 'e2e_allowed_media',
      duration: Duration(seconds: 2),
      downloadAllowed: true,
    );

Future<String?> _resolveFfmpeg() async {
  final fromEnv = Platform.environment['FFMPEG_PATH'];
  if (fromEnv != null && fromEnv.trim().isNotEmpty) {
    return fromEnv.trim();
  }

  final probe = await Process.run(
    Platform.isWindows ? 'where' : 'which',
    ['ffmpeg'],
    runInShell: true,
  );
  if (probe.exitCode == 0) {
    final line = probe.stdout.toString().trim().split(RegExp(r'\r?\n')).first;
    if (line.isNotEmpty) return line.trim();
  }

  if (Platform.isWindows) {
    final local = Platform.environment['LOCALAPPDATA'];
    if (local != null) {
      final root = Directory('$local\\Microsoft\\WinGet\\Packages');
      if (await root.exists()) {
        await for (final entity in root.list(recursive: true)) {
          if (entity is File &&
              entity.path.toLowerCase().endsWith('ffmpeg.exe')) {
            return entity.path;
          }
        }
      }
    }
  }
  return null;
}

Future<Uint8List?> _generateRealMp3(Directory work) async {
  try {
    final ffmpeg = await _resolveFfmpeg();
    if (ffmpeg == null) return null;

    final wav = File('${work.path}/tone.wav');
    final mp3 = File('${work.path}/tone.mp3');
    final gen = await Process.run(ffmpeg, [
      '-y',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=440:duration=1',
      wav.path,
    ]);
    if (gen.exitCode != 0) return null;
    final convert = await Process.run(ffmpeg, [
      '-y',
      '-i',
      wav.path,
      '-vn',
      '-acodec',
      'libmp3lame',
      '-q:a',
      '4',
      mp3.path,
    ]);
    if (convert.exitCode != 0) return null;
    if (!await mp3.exists()) return null;
    final bytes = await mp3.readAsBytes();
    if (bytes.length < 200) return null;
    return Uint8List.fromList(bytes);
  } catch (_) {
    return null;
  }
}

bool _looksLikeMp3(Uint8List bytes) {
  if (bytes.length < 4) return false;
  final head = String.fromCharCodes(bytes.sublist(0, 3));
  if (head.startsWith('ID3')) return true;
  return bytes[0] == 0xff && (bytes[1] & 0xe0) == 0xe0;
}

void main() {
  late Directory tempDir;
  late LocalDb localDb;
  late MediaStorage storage;
  Uint8List? realMp3;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    TestWidgetsFlutterBinding.ensureInitialized();

    final genDir = await Directory.systemTemp.createTemp('lyrify_m37_gen_');
    realMp3 = await _generateRealMp3(genDir);
    try {
      await genDir.delete(recursive: true);
    } catch (_) {}
  });

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('lyrify_m37_');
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

  test('search results mark allowlisted media as downloadable', () async {
    final repo = _PipelineRepo(
      signedUrl:
          'http://127.0.0.1:8787/v1/audio/download?jobId=job_x&expires=9&sig=s',
    );
    final items = await repo.search('fixture');
    expect(items, hasLength(1));
    expect(items.first.download.allowed, isTrue);
    expect(Song.fromMediaItem(items.first).canDownloadAudio, isTrue);
  });

  test(
    'ready signed URL is downloaded without Bearer and saved as safe .mp3',
    () async {
      final mp3 = realMp3;
      if (mp3 == null) {
        // ignore: avoid_print
        print('SKIP file save assertion detail: ffmpeg not available for fixture');
      }
      final bytes = mp3 ??
          Uint8List.fromList([
            0x49, 0x44, 0x33, // ID3
            ...List<int>.filled(800, 0),
          ]);

      const signed =
          'http://127.0.0.1:8787/v1/audio/download?jobId=job_e2e_allowed_media&expires=9999999999&sig=deadbeefcafebabe';
      final adapter = _SignedDownloadAdapter(mp3Bytes: bytes);
      final dio = Dio(
        BaseOptions(headers: {'Authorization': 'Bearer should-not-send'}),
      );
      dio.httpClientAdapter = adapter;

      final media = _PipelineRepo(signedUrl: signed, byteSize: bytes.length);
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

      final song = _song();
      expect(song.canDownloadAudio, isTrue);

      final future = provider.download(song);
      expect(provider.isDownloading(song.id), isTrue);
      await future;

      expect(provider.isDownloaded(song.id), isTrue);
      expect(adapter.lastUrl, signed);
      expect(adapter.lastHeaders?['Authorization'], isNull);

      final item = provider.itemFor(song.id)!;
      expect(item.localPath.endsWith('.mp3'), isTrue);
      expect(item.localPath, contains('Lyrify Test - E2E Fixture Tone'));
      final basename =
          item.localPath.split(Platform.pathSeparator).last;
      expect(basename.contains('..'), isFalse);
      expect(basename.contains('/'), isFalse);
      expect(await File(item.localPath).exists(), isTrue);
      expect(await File(item.localPath).length(), greaterThan(0));
      if (mp3 != null) {
        expect(_looksLikeMp3(await File(item.localPath).readAsBytes()), isTrue);
      }
    },
  );

  test(
    'downloaded real MP3 is valid for the existing offline player',
    () async {
      final mp3 = realMp3;
      if (mp3 == null) {
        // ignore: avoid_print
        print('SKIP MP3 fixture: ffmpeg unavailable on this machine');
        return;
      }

      const signed =
          'http://127.0.0.1:8787/v1/audio/download?jobId=job_play&expires=9999999999&sig=play01';
      final adapter = _SignedDownloadAdapter(mp3Bytes: mp3);
      final dio = Dio();
      dio.httpClientAdapter = adapter;
      final media = _PipelineRepo(signedUrl: signed, byteSize: mp3.length);
      final manager = DownloadManager(
        db: localDb,
        storage: storage,
        mediaRepository: media,
        dio: dio,
      );

      final item = await manager.downloadAudio(_song());
      expect(await File(item.localPath).exists(), isTrue);
      expect(item.localPath.endsWith('.mp3'), isTrue);
      expect(item.isAudio, isTrue);

      final saved = await File(item.localPath).readAsBytes();
      expect(_looksLikeMp3(saved), isTrue);
      expect(saved.length, greaterThan(500));

      // just_audio requires a real device/emulator plugin channel; playback is
      // verified manually via PlayerScreen offline MP3 path (see M3.7 report).
    },
  );

  test('error: HTTP 403/404/expired map to friendly failures', () async {
    for (final status in [403, 404, 410]) {
      final adapter = _SignedDownloadAdapter(
        mp3Bytes: Uint8List(0),
        status: status,
      );
      final dio = Dio();
      dio.httpClientAdapter = adapter;
      final media = _PipelineRepo(
        signedUrl:
            'http://127.0.0.1:8787/v1/audio/download?jobId=j&expires=9&sig=s',
      );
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
      await provider.download(_song());
      final active = provider.activeFor(_song().id);
      expect(active?.status, ActiveDownloadStatus.failed);
      expect(active?.error, isNot(contains('sig=')));
      expect(active?.error, isNot(contains('Exception')));
      provider.dismissFailed(_song().id);
    }
  });

  test('error: failed audio job and missing downloadUrl', () async {
    final dio = Dio();
    dio.httpClientAdapter = _SignedDownloadAdapter(mp3Bytes: Uint8List(4));

    final failedProvider = DownloadProvider(
      db: localDb,
      storage: storage,
      mediaRepository: _PipelineRepo(
        signedUrl: 'http://example.com/x',
        failJob: true,
      ),
      manager: DownloadManager(
        db: localDb,
        storage: storage,
        mediaRepository: _PipelineRepo(
          signedUrl: 'http://example.com/x',
          failJob: true,
        ),
        dio: dio,
      ),
    );
    await failedProvider.init();
    await failedProvider.download(_song());
    expect(
      failedProvider.activeFor(_song().id)?.status,
      ActiveDownloadStatus.failed,
    );

    final missingProvider = DownloadProvider(
      db: localDb,
      storage: storage,
      mediaRepository: _PipelineRepo(
        signedUrl: 'http://example.com/x',
        omitDownloadUrl: true,
      ),
      manager: DownloadManager(
        db: localDb,
        storage: storage,
        mediaRepository: _PipelineRepo(
          signedUrl: 'http://example.com/x',
          omitDownloadUrl: true,
        ),
        dio: dio,
      ),
    );
    await missingProvider.init();
    await missingProvider.download(_song());
    expect(
      missingProvider.activeFor(_song().id)?.error,
      contains('not ready'),
    );
  });

  test('error: backend unavailable surfaces friendly message', () {
    final err = DioException(
      requestOptions: RequestOptions(path: '/v1/media/x/audio-jobs'),
      type: DioExceptionType.connectionError,
    );
    expect(
      userFacingDownloadError(err),
      contains('Could not connect'),
    );
  });

  test('error: filesystem write failure does not crash', () async {
    final bytes = realMp3 ?? Uint8List.fromList(List<int>.filled(400, 1));
    final adapter = _SignedDownloadAdapter(
      mp3Bytes: bytes,
      failWriteAfterHeaders: true,
    );
    final dio = Dio();
    dio.httpClientAdapter = adapter;
    final media = _PipelineRepo(
      signedUrl:
          'http://127.0.0.1:8787/v1/audio/download?jobId=j&expires=9&sig=s',
      byteSize: bytes.length,
    );
    final provider = DownloadProvider(
      db: localDb,
      storage: storage,
      mediaRepository: media,
      manager: DownloadManager(
        db: localDb,
        storage: storage,
        mediaRepository: media,
        dio: dio,
      ),
    );
    await provider.init();
    await provider.download(_song());
    expect(provider.activeFor(_song().id)?.status, ActiveDownloadStatus.failed);
    expect(provider.isDownloaded(_song().id), isFalse);
  });
}
