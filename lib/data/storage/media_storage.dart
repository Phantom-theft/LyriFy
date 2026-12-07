import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/media_type.dart';
import '../models/song.dart';
import 'safe_filename.dart';

/// Local file storage for offline media.
///
/// - Audio: `lyrify/audio/<Artist - Title (mediaId)>.mp3`
/// - Video: `lyrify/videos/{mediaId}.mp4` (legacy Phase 2)
class MediaStorage {
  MediaStorage({this._overrideRoot});

  final Directory? _overrideRoot;

  Future<Directory> _baseDir() async {
    final override = _overrideRoot;
    if (override != null) {
      if (!await override.exists()) {
        await override.create(recursive: true);
      }
      return override;
    }

    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'lyrify'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> audioDir() async {
    final base = await _baseDir();
    final dir = Directory(p.join(base.path, 'audio'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> videoDir() async {
    final base = await _baseDir();
    final dir = Directory(p.join(base.path, 'videos'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  String extensionFor(MediaType type) =>
      type == MediaType.audio ? 'mp3' : 'mp4';

  /// Stable legacy path keyed only by media id (video + backward compat).
  Future<String> pathFor(String mediaId, MediaType type) async {
    final root = type == MediaType.audio ? await audioDir() : await videoDir();
    final safeId = SafeFilename.segment(mediaId, maxLength: 64);
    return p.join(root.path, '$safeId.${extensionFor(type)}');
  }

  /// Preferred audio path using sanitized artist/title metadata.
  Future<String> audioPathFor(
    Song song, {
    String? jobId,
  }) async {
    final root = await audioDir();
    final name = SafeFilename.audioMp3(
      mediaId: song.id,
      title: song.title,
      artist: song.artist,
      jobId: jobId,
    );
    return p.join(root.path, name);
  }

  Future<String> tempPathFor(String mediaId, MediaType type) async {
    final finalPath = await pathFor(mediaId, type);
    return '$finalPath.tmp';
  }

  Future<String> audioTempPathFor(
    Song song, {
    String? jobId,
  }) async {
    final finalPath = await audioPathFor(song, jobId: jobId);
    return '$finalPath.tmp';
  }

  Future<bool> exists(String mediaId, MediaType type) async {
    return File(await pathFor(mediaId, type)).exists();
  }

  Future<void> deleteFiles(String mediaId, MediaType type) async {
    final finalFile = File(await pathFor(mediaId, type));
    final tempFile = File(await tempPathFor(mediaId, type));
    if (await finalFile.exists()) await finalFile.delete();
    if (await tempFile.exists()) await tempFile.delete();
  }

  Future<void> deleteAt(String absolutePath) async {
    final file = File(absolutePath);
    if (await file.exists()) {
      await file.delete();
    }
    final temp = File('$absolutePath.tmp');
    if (await temp.exists()) {
      await temp.delete();
    }
  }

  /// Deletes both audio and video artifacts for [mediaId] if present.
  Future<void> deleteAllFor(String mediaId) async {
    await deleteFiles(mediaId, MediaType.audio);
    await deleteFiles(mediaId, MediaType.video);
  }

  Future<int> _sumBytesIn(Directory root, String extension) async {
    if (!await root.exists()) return 0;
    var total = 0;
    await for (final entity in root.list()) {
      if (entity is File && entity.path.endsWith(extension)) {
        total += await entity.length();
      }
    }
    return total;
  }

  Future<int> audioBytes() async =>
      _sumBytesIn(await audioDir(), '.mp3');

  Future<int> videoBytes() async =>
      _sumBytesIn(await videoDir(), '.mp4');

  Future<int> totalBytes() async {
    final audio = await audioBytes();
    final video = await videoBytes();
    return audio + video;
  }
}
