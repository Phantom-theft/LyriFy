import 'dart:io';

import '../models/media_type.dart';
import 'media_storage.dart';

/// Legacy Phase 2 video helpers — delegates to [MediaStorage].
class VideoStorage {
  VideoStorage({Directory? overrideRoot})
      : _media = MediaStorage(overrideRoot: overrideRoot);

  VideoStorage.fromMedia(MediaStorage media) : _media = media;

  final MediaStorage _media;

  MediaStorage get media => _media;

  Future<String> pathForSong(String songId) =>
      _media.pathFor(songId, MediaType.video);

  Future<String> tempPathForSong(String songId) =>
      _media.tempPathFor(songId, MediaType.video);

  Future<bool> exists(String songId) =>
      _media.exists(songId, MediaType.video);

  Future<void> deleteSongFiles(String songId) =>
      _media.deleteFiles(songId, MediaType.video);

  Future<int> totalBytes() => _media.videoBytes();
}
