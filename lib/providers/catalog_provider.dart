import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/local/recently_played_store.dart';
import '../data/local/recently_shown_store.dart';
import '../data/models/song.dart';
import '../data/remote/http_media_repository.dart';
import '../data/remote/media_repository.dart';
import '../data/remote/media_repository_factory.dart';
import '../recommendations/play_history_entry.dart';
import '../ui/home/local_recommendations.dart';

class CatalogProvider extends ChangeNotifier {
  CatalogProvider({
    MediaRepository? mediaRepository,
    Future<String?> Function()? accessTokenProvider,
    RecentlyPlayedStore? recentlyPlayedStore,
    RecentlyShownStore? recentlyShownStore,
    this.recentLimit = 40,
    this.playRecordDebounce = const Duration(seconds: 30),
  })  : _media = mediaRepository ??
            createMediaRepository(accessTokenProvider: accessTokenProvider),
        _recentStore = recentlyPlayedStore ?? FileRecentlyPlayedStore(),
        _shownStore = recentlyShownStore ?? FileRecentlyShownStore();

  final MediaRepository _media;
  final RecentlyPlayedStore _recentStore;
  final RecentlyShownStore _shownStore;
  final int recentLimit;

  /// Ignore duplicate play recordings for the same song within this window.
  final Duration playRecordDebounce;

  final Map<String, Song> _byId = {};
  final List<PlayHistoryEntry> _playHistory = [];
  final List<Song> _recentSearchSongs = [];
  final List<String> _recentSearchQueries = [];
  final List<String> _recentlyShownIds = [];
  String _lastRecommendedFingerprint = '';

  List<Song> _searchResults = const [];
  bool _isSearching = false;
  String? _searchError;
  String? _searchErrorCode;
  String _lastQuery = '';

  List<Song> _popular = const [];
  List<Song> _serverRecommended = const [];
  bool _homeLoading = false;
  bool _homeReady = false;
  String? _homeError;
  bool _recentReady = false;

  MediaRepository get mediaRepository => _media;

  /// MRU song list for Home "Recently Played" (derived from play history).
  List<Song> get recentlyPlayed =>
      List.unmodifiable(_playHistory.map((e) => e.song));

  List<PlayHistoryEntry> get playHistory => List.unmodifiable(_playHistory);
  List<Song> get searchResults => List.unmodifiable(_searchResults);
  List<Song> get popular => List.unmodifiable(_popular);
  List<Song> get serverRecommended => List.unmodifiable(_serverRecommended);
  List<Song> get recentSearchSongs => List.unmodifiable(_recentSearchSongs);
  List<String> get recentSearchQueries =>
      List.unmodifiable(_recentSearchQueries);
  List<String> get recentlyShownIds => List.unmodifiable(_recentlyShownIds);

  bool get isSearching => _isSearching;
  String? get searchError => _searchError;
  String? get searchErrorCode => _searchErrorCode;
  String get lastQuery => _lastQuery;

  bool get homeLoading => _homeLoading;
  bool get homeReady => _homeReady;
  String? get homeError => _homeError;
  bool get recentReady => _recentReady;

  /// True when a real HTTP media API base URL is configured.
  bool get usesHttpMediaApi {
    final media = _media;
    return media is HttpMediaRepository && media.isConfigured;
  }

  Song? songById(String id) => _byId[id];

  void cacheSong(Song song) {
    _byId[song.id] = song;
  }

  Future<void> init() async {
    await Future.wait([
      loadRecentlyPlayed(),
      _loadRecentlyShown(),
    ]);
  }

  Future<void> loadRecentlyPlayed() async {
    final loaded = await _recentStore.loadEntries();
    _playHistory
      ..clear()
      ..addAll(loaded.take(recentLimit));
    for (final entry in _playHistory) {
      cacheSong(entry.song);
    }
    _recentReady = true;
    notifyListeners();
  }

  Future<void> _loadRecentlyShown() async {
    final loaded = await _shownStore.load();
    _recentlyShownIds
      ..clear()
      ..addAll(loaded);
  }

  /// Record a meaningful playback start (not every position tick / failed load).
  ///
  /// Debounces rapid re-entry for the same song so PlayerScreen rebuilds do
  /// not inflate [PlayHistoryEntry.playCount].
  void rememberPlayed(Song song) {
    cacheSong(song);
    final now = DateTime.now();
    final existingIndex =
        _playHistory.indexWhere((e) => e.song.id == song.id);

    if (existingIndex >= 0) {
      final existing = _playHistory[existingIndex];
      if (now.difference(existing.lastPlayedAt) < playRecordDebounce) {
        // Same song re-opened too soon — keep list order, skip count bump.
        if (existingIndex != 0) {
          _playHistory.removeAt(existingIndex);
          _playHistory.insert(0, existing);
          notifyListeners();
          unawaited(_recentStore.saveEntries(_playHistory));
        }
        return;
      }
      _playHistory.removeAt(existingIndex);
      _playHistory.insert(
        0,
        existing.copyWith(
          song: song,
          playCount: existing.playCount + 1,
          lastPlayedAt: now,
        ),
      );
    } else {
      _playHistory.insert(
        0,
        PlayHistoryEntry(song: song, playCount: 1, lastPlayedAt: now),
      );
    }

    if (_playHistory.length > recentLimit) {
      _playHistory.removeRange(recentLimit, _playHistory.length);
    }
    notifyListeners();
    unawaited(_recentStore.saveEntries(_playHistory));
  }

  Future<void> loadHome() async {
    _homeLoading = true;
    _homeError = null;
    notifyListeners();

    try {
      final feed = await _media.getHome();
      _popular = feed.popular.map(Song.fromMediaItem).toList(growable: false);
      _serverRecommended =
          feed.recommended.map(Song.fromMediaItem).toList(growable: false);
      for (final song in [..._popular, ..._serverRecommended]) {
        cacheSong(song);
      }
      _homeReady = true;
      _homeError = null;
    } on MediaApiException catch (e) {
      _homeError = e.message;
    } catch (_) {
      _homeError = 'Could not load Home. Check that the media API is running.';
    } finally {
      _homeLoading = false;
      notifyListeners();
    }
  }

  Future<void> retryHome() => loadHome();

  /// Seeds popular / server-recommended pools for widget tests.
  @visibleForTesting
  void debugSeedHomeFeed({
    List<Song> popular = const [],
    List<Song> recommended = const [],
  }) {
    _popular = List<Song>.from(popular);
    _serverRecommended = List<Song>.from(recommended);
    for (final song in [..._popular, ..._serverRecommended]) {
      cacheSong(song);
    }
    _homeReady = true;
    _homeLoading = false;
    _homeError = null;
    notifyListeners();
  }

  /// Personalized Home recommendations (local scoring; privacy-preserving).
  List<Song> recommendedFor({
    List<Song> downloaded = const [],
    String? excludeSongId,
    int limit = 10,
  }) {
    final result = buildLocalRecommendations(
      recent: recentlyPlayed,
      playHistory: _playHistory,
      searched: _recentSearchSongs,
      searchQueries: _recentSearchQueries,
      downloaded: downloaded,
      popular: _popular,
      fallbackRecommended: _serverRecommended,
      recentlyShownIds: _recentlyShownIds,
      excludeSongId: excludeSongId,
      limit: limit,
    );
    // Include excludeSongId so Player song A→B feeds do not collide with each
    // other (or Home) when the visible id list happens to match.
    final fingerprint =
        '${excludeSongId ?? ''}#${result.map((s) => s.id).join('|')}';
    if (result.isNotEmpty && fingerprint != _lastRecommendedFingerprint) {
      _lastRecommendedFingerprint = fingerprint;
      _recordShown(result);
    }
    return result;
  }

  void _recordShown(List<Song> songs) {
    if (songs.isEmpty) return;
    for (final song in songs.reversed) {
      _recentlyShownIds.remove(song.id);
      _recentlyShownIds.insert(0, song.id);
    }
    if (_recentlyShownIds.length > 50) {
      _recentlyShownIds.removeRange(50, _recentlyShownIds.length);
    }
    unawaited(() async {
      try {
        await _shownStore.save(_recentlyShownIds);
      } catch (_) {
        // Path-provider may be unavailable in some unit tests.
      }
    }());
  }

  Future<void> search(String query) async {
    final trimmed = query.trim();
    _lastQuery = trimmed;

    if (trimmed.isEmpty) {
      _searchResults = const [];
      _searchError = null;
      _searchErrorCode = null;
      _isSearching = false;
      notifyListeners();
      return;
    }

    if (trimmed.length < 2) {
      _searchResults = const [];
      _searchError = 'Enter at least 2 characters to search.';
      _searchErrorCode = 'validation';
      _isSearching = false;
      notifyListeners();
      return;
    }

    _isSearching = true;
    _searchError = null;
    _searchErrorCode = null;
    notifyListeners();

    try {
      final items = await _media.search(trimmed);
      if (_lastQuery != trimmed) return;

      final songs = items.map(Song.fromMediaItem).toList();
      for (final song in songs) {
        cacheSong(song);
      }
      _searchResults = songs;
      _rememberSearchResults(songs, trimmed);
      _searchError = null;
      _searchErrorCode = null;
    } on MediaApiException catch (e) {
      if (_lastQuery != trimmed) return;
      _searchResults = const [];
      _searchError = e.message;
      _searchErrorCode = e.code;
    } catch (_) {
      if (_lastQuery != trimmed) return;
      _searchResults = const [];
      _searchError = 'Search failed. Please try again.';
      _searchErrorCode = 'upstream';
    } finally {
      if (_lastQuery == trimmed) {
        _isSearching = false;
        notifyListeners();
      }
    }
  }

  void _rememberSearchResults(List<Song> songs, String query) {
    for (final song in songs.take(5)) {
      _recentSearchSongs.removeWhere((s) => s.id == song.id);
      _recentSearchSongs.insert(0, song);
    }
    if (_recentSearchSongs.length > 20) {
      _recentSearchSongs.removeRange(20, _recentSearchSongs.length);
    }

    final q = query.trim();
    if (q.isNotEmpty) {
      _recentSearchQueries.removeWhere(
        (existing) => existing.toLowerCase() == q.toLowerCase(),
      );
      _recentSearchQueries.insert(0, q);
      if (_recentSearchQueries.length > 20) {
        _recentSearchQueries.removeRange(20, _recentSearchQueries.length);
      }
    }
  }

  Future<void> retrySearch() async {
    if (_lastQuery.trim().isEmpty) return;
    await search(_lastQuery);
  }

  void clearSearch() {
    _lastQuery = '';
    _searchResults = const [];
    _searchError = null;
    _searchErrorCode = null;
    _isSearching = false;
    notifyListeners();
  }
}
