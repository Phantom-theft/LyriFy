import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../data/local/local_db.dart';
import '../data/models/download_item.dart';
import '../data/models/media_type.dart';
import '../data/models/song.dart';
import '../data/remote/media_repository.dart';
import '../data/remote/mock_media_repository.dart';
import '../data/storage/download_errors.dart';
import '../data/storage/download_manager.dart';
import '../data/storage/media_storage.dart';

enum ActiveDownloadStatus { downloading, failed }

class ActiveDownload {
  const ActiveDownload({
    required this.songId,
    required this.status,
    this.progress = 0,
    this.determinate = false,
    this.error,
    this.title,
    this.mediaType = MediaType.audio,
  });

  final String songId;
  final ActiveDownloadStatus status;
  final double progress;

  /// When false, UI should show an indeterminate indicator (no Content-Length).
  final bool determinate;
  final String? error;
  final String? title;
  final MediaType mediaType;

  ActiveDownload copyWith({
    ActiveDownloadStatus? status,
    double? progress,
    bool? determinate,
    String? error,
    String? title,
    MediaType? mediaType,
  }) {
    return ActiveDownload(
      songId: songId,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      determinate: determinate ?? this.determinate,
      error: error,
      title: title ?? this.title,
      mediaType: mediaType ?? this.mediaType,
    );
  }
}

class DownloadProvider extends ChangeNotifier {
  DownloadProvider({
    LocalDb? db,
    MediaStorage? storage,
    DownloadManager? manager,
    MediaRepository? mediaRepository,
  })  : _db = db ?? LocalDb(),
        _storage = storage ?? MediaStorage(),
        _media = mediaRepository ?? MockMediaRepository() {
    _manager = manager ??
        DownloadManager(
          db: _db,
          storage: _storage,
          mediaRepository: _media,
        );
  }

  final LocalDb _db;
  final MediaStorage _storage;
  final MediaRepository _media;
  late final DownloadManager _manager;

  List<DownloadItem> _downloads = [];
  final Map<String, ActiveDownload> _active = {};
  bool _ready = false;
  String? _initError;
  int _usedBytes = 0;
  int _audioBytes = 0;
  int _videoBytes = 0;

  List<DownloadItem> get downloads => List.unmodifiable(_downloads);
  Map<String, ActiveDownload> get activeDownloads => Map.unmodifiable(_active);
  bool get isReady => _ready;
  String? get initError => _initError;
  int get usedBytes => _usedBytes;
  int get audioBytes => _audioBytes;
  int get videoBytes => _videoBytes;
  bool get hasContent => _downloads.isNotEmpty || _active.isNotEmpty;

  int get audioCount => _downloads.where((d) => d.isAudio).length;
  int get videoCount => _downloads.where((d) => d.isVideo).length;

  Future<void> init() async {
    try {
      _downloads = await _db.getDownloads();
      await _pruneMissingFiles();
      await _refreshStorageStats();
      _ready = true;
      _initError = null;
    } catch (e) {
      _ready = true;
      _initError = 'Could not load downloads.';
    }
    notifyListeners();
  }

  Future<void> _refreshStorageStats() async {
    _audioBytes = await _storage.audioBytes();
    _videoBytes = await _storage.videoBytes();
    _usedBytes = _audioBytes + _videoBytes;
  }

  Future<void> _pruneMissingFiles() async {
    final missing = <String>[];
    for (final item in _downloads) {
      if (!await File(item.localPath).exists()) {
        missing.add(item.songId);
      }
    }
    for (final id in missing) {
      await _db.deleteDownload(id);
    }
    if (missing.isNotEmpty) {
      _downloads = await _db.getDownloads();
    }
  }

  bool isDownloaded(String songId) {
    return _downloads.any((item) => item.songId == songId);
  }

  bool isDownloading(String songId) {
    final active = _active[songId];
    return active?.status == ActiveDownloadStatus.downloading;
  }

  ActiveDownload? activeFor(String songId) => _active[songId];

  String? localPathFor(String songId) {
    for (final item in _downloads) {
      if (item.songId == songId) return item.localPath;
    }
    return null;
  }

  DownloadItem? itemFor(String songId) {
    for (final item in _downloads) {
      if (item.songId == songId) return item;
    }
    return null;
  }

  Future<void> download(Song song) async {
    if (!song.canDownload) return;
    if (isDownloaded(song.id) || isDownloading(song.id)) return;

    final mediaType =
        song.canDownloadAudio ? MediaType.audio : MediaType.video;

    _active[song.id] = ActiveDownload(
      songId: song.id,
      status: ActiveDownloadStatus.downloading,
      progress: 0,
      determinate: false,
      title: song.title,
      mediaType: mediaType,
    );
    notifyListeners();

    try {
      final DownloadItem item;
      if (song.canDownloadAudio) {
        item = await _manager.downloadAudio(
          song,
          onProgress: (progress, {required determinate}) {
            final current = _active[song.id];
            if (current == null ||
                current.status != ActiveDownloadStatus.downloading) {
              return;
            }
            _active[song.id] = current.copyWith(
              progress: progress,
              determinate: determinate,
            );
            notifyListeners();
          },
        );
      } else {
        item = await _manager.downloadSong(
          song,
          onProgress: (progress, {required determinate}) {
            final current = _active[song.id];
            if (current == null ||
                current.status != ActiveDownloadStatus.downloading) {
              return;
            }
            _active[song.id] = current.copyWith(
              progress: progress,
              determinate: determinate,
            );
            notifyListeners();
          },
        );
      }

      _active.remove(song.id);
      _downloads = [item, ..._downloads.where((d) => d.songId != item.songId)];
      await _refreshStorageStats();
      notifyListeners();
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        _active.remove(song.id);
        notifyListeners();
        return;
      }
      _active[song.id] = ActiveDownload(
        songId: song.id,
        status: ActiveDownloadStatus.failed,
        progress: _active[song.id]?.progress ?? 0,
        determinate: _active[song.id]?.determinate ?? false,
        title: song.title,
        mediaType: mediaType,
        error: userFacingDownloadError(e),
      );
      notifyListeners();
    } catch (e) {
      _active[song.id] = ActiveDownload(
        songId: song.id,
        status: ActiveDownloadStatus.failed,
        progress: _active[song.id]?.progress ?? 0,
        determinate: _active[song.id]?.determinate ?? false,
        title: song.title,
        mediaType: mediaType,
        error: userFacingDownloadError(e),
      );
      notifyListeners();
    }
  }

  void cancel(String songId) {
    _manager.cancel(songId);
    _active.remove(songId);
    notifyListeners();
  }

  void dismissFailed(String songId) {
    final active = _active[songId];
    if (active?.status == ActiveDownloadStatus.failed) {
      _active.remove(songId);
      notifyListeners();
    }
  }

  Future<void> delete(String songId) async {
    await _manager.deleteSong(songId);
    _downloads = _downloads.where((item) => item.songId != songId).toList();
    _active.remove(songId);
    await _refreshStorageStats();
    notifyListeners();
  }

  Future<void> clearAll() async {
    final ids = _downloads.map((item) => item.songId).toList();
    for (final id in _active.keys.toList()) {
      _manager.cancel(id);
    }
    await _manager.clearAll(ids);
    _downloads = [];
    _active.clear();
    _usedBytes = 0;
    _audioBytes = 0;
    _videoBytes = 0;
    notifyListeners();
  }
}
