import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../recommendations/play_history_entry.dart';
import '../models/song.dart';

/// Persists play history (song + playCount + lastPlayedAt) as local JSON.
///
/// Still exposes [load]/[save] Song lists for UI/backward compatibility, plus
/// [loadEntries]/[saveEntries] for the recommendation engine.
abstract class RecentlyPlayedStore {
  Future<List<Song>> load();
  Future<void> save(List<Song> songs);

  Future<List<PlayHistoryEntry>> loadEntries();
  Future<void> saveEntries(List<PlayHistoryEntry> entries);
}

class FileRecentlyPlayedStore implements RecentlyPlayedStore {
  FileRecentlyPlayedStore({this.rootDirectory, this.maxItems = 40});

  final Directory? rootDirectory;
  final int maxItems;

  Future<File> _file() async {
    final root = rootDirectory ?? await getApplicationDocumentsDirectory();
    return File(p.join(root.path, 'lyrify_recently_played.json'));
  }

  @override
  Future<List<PlayHistoryEntry>> loadEntries() async {
    try {
      final file = await _file();
      if (!await file.exists()) return const [];
      final raw = jsonDecode(await file.readAsString());
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => PlayHistoryEntry.fromJson(Map<String, dynamic>.from(e)))
          .take(maxItems)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> saveEntries(List<PlayHistoryEntry> entries) async {
    final file = await _file();
    final trimmed =
        entries.take(maxItems).map((e) => e.toJson()).toList(growable: false);
    await file.writeAsString(jsonEncode(trimmed));
  }

  @override
  Future<List<Song>> load() async {
    final entries = await loadEntries();
    return entries.map((e) => e.song).toList(growable: false);
  }

  @override
  Future<void> save(List<Song> songs) async {
    final existing = await loadEntries();
    final byId = {for (final e in existing) e.song.id: e};
    final now = DateTime.now();
    final merged = <PlayHistoryEntry>[];
    for (final song in songs.take(maxItems)) {
      final prev = byId[song.id];
      merged.add(
        PlayHistoryEntry(
          song: song,
          playCount: prev?.playCount ?? 1,
          lastPlayedAt: prev?.lastPlayedAt ?? now,
        ),
      );
    }
    await saveEntries(merged);
  }
}

/// In-memory store for unit/widget tests.
class MemoryRecentlyPlayedStore implements RecentlyPlayedStore {
  MemoryRecentlyPlayedStore([List<Song>? initial])
      : _entries = [
          for (final song in initial ?? const <Song>[])
            PlayHistoryEntry(
              song: song,
              playCount: 1,
              lastPlayedAt: DateTime.now(),
            ),
        ];

  List<PlayHistoryEntry> _entries;

  @override
  Future<List<Song>> load() async =>
      _entries.map((e) => e.song).toList(growable: false);

  @override
  Future<void> save(List<Song> songs) async {
    final byId = {for (final e in _entries) e.song.id: e};
    final now = DateTime.now();
    _entries = [
      for (final song in songs)
        PlayHistoryEntry(
          song: song,
          playCount: byId[song.id]?.playCount ?? 1,
          lastPlayedAt: byId[song.id]?.lastPlayedAt ?? now,
        ),
    ];
  }

  @override
  Future<List<PlayHistoryEntry>> loadEntries() async =>
      List.unmodifiable(_entries);

  @override
  Future<void> saveEntries(List<PlayHistoryEntry> entries) async {
    _entries = [...entries];
  }
}
