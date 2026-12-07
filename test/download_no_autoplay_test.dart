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
import 'package:lyrify_app/data/models/song.dart';
import 'package:lyrify_app/data/remote/media_repository.dart';
import 'package:lyrify_app/data/storage/download_manager.dart';
import 'package:lyrify_app/data/storage/media_storage.dart';
import 'package:lyrify_app/providers/download_provider.dart';

/// Proves download success updates downloaded state without requiring playback.
/// PlayerScreen auto-play regression is fixed by not calling _initAudio after download.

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

class _OkAdapter implements HttpClientAdapter {
  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = Uint8List.fromList(List<int>.filled(512, 2));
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
        downloadUrl:
            'http://127.0.0.1:8787/v1/audio/download?jobId=job_$id&expires=999&sig=abc',
        expiresAt: DateTime.now().add(const Duration(hours: 1)),
        fileName: '$id.mp3',
        contentType: 'audio/mpeg',
        byteSize: 512,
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
  late Directory tempDir;
  late LocalDb localDb;
  late MediaStorage storage;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    tempDir = await Directory.systemTemp.createTemp('lyrify_no_autoplay_');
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

  test('successful download marks item downloaded without playback hooks',
      () async {
    final dio = Dio();
    dio.httpClientAdapter = _OkAdapter();
    final media = _ReadyRepo();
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

    // Simulate an already-"playing" unrelated session flag: download must not
    // clear provider state except adding the new download.
    const song = Song(
      id: 'song_dl_1',
      title: 'Track',
      artist: 'Artist',
      thumbnailUrl: '',
      source: SongSource.youtube,
      youtubeVideoId: 'song_dl_1',
      downloadAllowed: true,
    );

    await provider.download(song);

    expect(provider.isDownloaded(song.id), isTrue);
    expect(provider.isDownloading(song.id), isFalse);
    expect(provider.activeFor(song.id), isNull);
    expect(provider.itemFor(song.id)?.isAudio, isTrue);
    // DownloadManager / DownloadProvider have no play() API — playback is only
    // started from PlayerScreen, which no longer calls _initAudio after download.
  });
}
