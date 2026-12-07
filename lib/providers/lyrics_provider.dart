import 'package:material_ui/material_ui.dart';

import '../data/models/lyrics.dart';
import '../data/models/song.dart';
import '../data/remote/lyrics_repository.dart';
import '../data/remote/lyrics_repository_factory.dart';
import '../data/remote/media_repository.dart';

enum LyricsLoadStatus {
  idle,
  loading,
  ready,
  empty,
  error,
}

/// Cached lyrics loader for the player. Never talks to LRCLIB directly.
class LyricsProvider extends ChangeNotifier {
  LyricsProvider({LyricsRepository? repository})
      : _repository = repository ?? createLyricsRepository();

  final LyricsRepository _repository;

  final Map<String, LyricsDocument> _cache = {};
  final Map<String, DateTime> _emptyUntil = {};

  /// Short negative cache for 404/empty (aligned with backend intent).
  static const Duration emptyCacheTtl = Duration(minutes: 2);

  String? _mediaId;
  LyricsLoadStatus _status = LyricsLoadStatus.idle;
  LyricsDocument? _document;
  String? _errorMessage;
  int _requestEpoch = 0;

  String? get mediaId => _mediaId;
  LyricsLoadStatus get status => _status;
  LyricsDocument? get document => _document;
  String? get errorMessage => _errorMessage;

  bool get isSynced =>
      _document != null && _document!.hasSyncedLines;

  /// Clear UI state when leaving a song (keeps cache).
  void clearCurrent() {
    _requestEpoch++;
    _mediaId = null;
    _status = LyricsLoadStatus.idle;
    _document = null;
    _errorMessage = null;
    notifyListeners();
  }

  /// Load lyrics for [song]. Uses in-memory cache; ignores stale responses.
  Future<void> loadForSong(Song song) async {
    final mediaId = song.id.trim();
    if (mediaId.isEmpty) {
      clearCurrent();
      return;
    }

    final epoch = ++_requestEpoch;
    _mediaId = mediaId;
    _errorMessage = null;

    final cached = _cache[mediaId];
    if (cached != null) {
      _status = LyricsLoadStatus.ready;
      _document = cached;
      _errorMessage = null;
      notifyListeners();
      return;
    }

    final emptyUntil = _emptyUntil[mediaId];
    if (emptyUntil != null && emptyUntil.isAfter(DateTime.now())) {
      _status = LyricsLoadStatus.empty;
      _document = null;
      _errorMessage = null;
      notifyListeners();
      return;
    }
    _emptyUntil.remove(mediaId);

    _status = LyricsLoadStatus.loading;
    _document = null;
    notifyListeners();

    try {
      final doc = await _repository.getLyrics(
        mediaId,
        title: song.title,
        artist: song.artist,
      );

      if (epoch != _requestEpoch || _mediaId != mediaId) {
        return;
      }

      if (doc == null || doc.isEmpty) {
        _emptyUntil[mediaId] = DateTime.now().add(emptyCacheTtl);
        _status = LyricsLoadStatus.empty;
        _document = null;
        _errorMessage = null;
      } else {
        _cache[mediaId] = doc;
        _emptyUntil.remove(mediaId);
        _status = LyricsLoadStatus.ready;
        _document = doc;
        _errorMessage = null;
      }
      notifyListeners();
    } catch (e) {
      if (epoch != _requestEpoch || _mediaId != mediaId) {
        return;
      }
      // Do not cache failures as success/empty.
      final message = e is MediaApiException
          ? e.message
          : 'Could not load lyrics.';
      _status = LyricsLoadStatus.error;
      _document = null;
      _errorMessage = message;
      notifyListeners();
    }
  }

  /// Retry after an error (or force-refresh empty). Does not treat failures
  /// as successful cache entries.
  Future<void> retry(Song song) async {
    final mediaId = song.id.trim();
    if (mediaId.isNotEmpty) {
      _cache.remove(mediaId);
      _emptyUntil.remove(mediaId);
    }
    await loadForSong(song);
  }

  /// Test helper — drop caches.
  @visibleForTesting
  void resetCache() {
    _cache.clear();
    _emptyUntil.clear();
    clearCurrent();
  }

  /// Test helper — seed ready lyrics without network.
  @visibleForTesting
  void debugSetReadyForTest({
    required String mediaId,
    required LyricsDocument document,
  }) {
    _mediaId = mediaId;
    _document = document;
    _status = LyricsLoadStatus.ready;
    _errorMessage = null;
    _cache[mediaId] = document;
    notifyListeners();
  }
}
