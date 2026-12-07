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
import 'package:lyrify_app/data/remote/mock_media_repository.dart';
import 'package:lyrify_app/data/storage/download_manager.dart';
import 'package:lyrify_app/data/storage/media_storage.dart';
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

/// Serves a tiny fake MP3 body for any GET/download request.
class _FakeMp3Adapter implements HttpClientAdapter {
  _FakeMp3Adapter(
    this.bytes, {
    this.transferDelay = const Duration(milliseconds: 40),
  });

  final Uint8List bytes;
  final Duration transferDelay;
  bool cancelled = false;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (cancelFuture != null) {
      cancelFuture.then((_) {
        cancelled = true;
      });
    }

    // Simulate a short transfer so progress/cancel can be exercised.
    await Future<void>.delayed(transferDelay);
    if (cancelled ||
        (cancelFuture != null && options.cancelToken?.isCancelled == true)) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.cancel,
        error: 'Cancelled',
      );
    }

    return ResponseBody.fromBytes(
      bytes,
      200,
      headers: {
        Headers.contentTypeHeader: ['audio/mpeg'],
        Headers.contentLengthHeader: ['${bytes.length}'],
      },
    );
  }
}

class _InstantAudioRepo implements MediaRepository {
  _InstantAudioRepo(this.downloadUrl);

  final String downloadUrl;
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
        byteSize: 128,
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
    final job = jobs[jobId];
    if (job == null) {
      throw MediaApiException('missing', code: 'not_found');
    }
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
    tempDir = await Directory.systemTemp.createTemp('lyrify_dl_');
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

  test('Mock audio job becomes ready with download URL', () async {
    final repo = MockMediaRepository(
      jobReadyAfter: const Duration(milliseconds: 50),
      mockMp3Url: 'https://example.com/mock.mp3',
    );

    final started = await repo.requestAudioDownload('dQw4w9WgXcQ');
    expect(started.status, AudioJobStatus.processing);

    await Future<void>.delayed(const Duration(milliseconds: 80));
    final ready = await repo.getAudioJob(started.jobId);
    expect(ready.status, AudioJobStatus.ready);
    expect(ready.result?.downloadUrl, 'https://example.com/mock.mp3');
  });

  test('MP3 download stores under lyrify/audio and appears in provider', () async {
    final fakeBytes = Uint8List.fromList(List<int>.generate(2048, (i) => i % 256));
    final dio = Dio();
    dio.httpClientAdapter = _FakeMp3Adapter(fakeBytes);

    final media = _InstantAudioRepo('https://example.com/track.mp3');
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

    final song = Song(
      id: 'audio_one',
      title: 'Offline Demo',
      artist: 'Mock Artist',
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: 'audio_one',
      duration: const Duration(seconds: 30),
      downloadAllowed: true,
    );

    final progressValues = <double>[];
    await manager.downloadAudio(
      song,
      onProgress: (progress, {required determinate}) {
        progressValues.add(progress);
      },
    );

    final item = await localDb.getBySongId('audio_one');
    expect(item, isNotNull);
    expect(item!.isAudio, isTrue);
    expect(item.fileExtension, 'mp3');
    expect(item.localPath.replaceAll('\\', '/'), contains('/audio/'));
    expect(item.localPath.endsWith('.mp3'), isTrue);
    expect(await File(item.localPath).exists(), isTrue);
    expect(progressValues, isNotEmpty);
    expect(progressValues.last, 1.0);

    await provider.init();
    expect(provider.isDownloaded('audio_one'), isTrue);
    expect(provider.audioCount, 1);
    expect(provider.audioBytes, greaterThan(0));
  });

  test('MP3 download cancellation removes active token', () async {
    final fakeBytes = Uint8List.fromList(List<int>.filled(4096, 7));
    final dio = Dio();
    final adapter = _FakeMp3Adapter(
      fakeBytes,
      transferDelay: const Duration(milliseconds: 250),
    );
    dio.httpClientAdapter = adapter;

    final media = _InstantAudioRepo('https://example.com/slow.mp3');
    final manager = DownloadManager(
      db: localDb,
      storage: storage,
      mediaRepository: media,
      dio: dio,
    );

    final song = Song(
      id: 'cancel_me',
      title: 'Cancel Me',
      artist: 'Mock',
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: 'cancel_me',
      downloadAllowed: true,
    );

    final future = manager.downloadAudio(song);
    // Cancel after the job is ready and file transfer starts.
    await Future<void>.delayed(const Duration(milliseconds: 30));
    manager.cancel('cancel_me');

    await expectLater(future, throwsA(isA<DioException>()));
    expect(await localDb.getBySongId('cancel_me'), isNull);
  });

  test('Delete removes MP3 file and DB row', () async {
    final fakeBytes = Uint8List.fromList(List<int>.filled(512, 1));
    final dio = Dio();
    dio.httpClientAdapter = _FakeMp3Adapter(fakeBytes);

    final media = _InstantAudioRepo('https://example.com/del.mp3');
    final manager = DownloadManager(
      db: localDb,
      storage: storage,
      mediaRepository: media,
      dio: dio,
    );

    final song = Song(
      id: 'delete_me',
      title: 'Delete Me',
      artist: 'Mock',
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: 'delete_me',
      downloadAllowed: true,
    );

    final item = await manager.downloadAudio(song);
    expect(await File(item.localPath).exists(), isTrue);

    await manager.deleteSong('delete_me');
    expect(await File(item.localPath).exists(), isFalse);
    expect(await localDb.getBySongId('delete_me'), isNull);
  });

  test('Legacy MP4 download still works alongside audio storage', () async {
    final fakeBytes = Uint8List.fromList(List<int>.filled(1024, 9));
    final dio = Dio();
    dio.httpClientAdapter = _FakeMp3Adapter(fakeBytes);

    final manager = DownloadManager(
      db: localDb,
      storage: storage,
      mediaRepository: MockMediaRepository(),
      dio: dio,
    );

    final song = Song(
      id: 'legacy_mp4',
      title: 'Legacy Clip',
      artist: 'Hosted',
      thumbnailUrl: '',
      source: SongSource.mp4,
      videoUrl: 'https://example.com/clip.mp4',
      duration: const Duration(seconds: 12),
    );

    final item = await manager.downloadSong(song);
    expect(item.isVideo, isTrue);
    expect(item.fileExtension, 'mp4');
    expect(item.localPath.replaceAll('\\', '/'), contains('/videos/'));
    expect(await File(item.localPath).exists(), isTrue);
    expect(await storage.videoBytes(), greaterThan(0));
  });
}
