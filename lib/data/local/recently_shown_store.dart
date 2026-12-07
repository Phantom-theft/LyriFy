import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Remembers recently recommended media ids to reduce feed repetition.
abstract class RecentlyShownStore {
  Future<List<String>> load();
  Future<void> save(List<String> ids);
}

class FileRecentlyShownStore implements RecentlyShownStore {
  FileRecentlyShownStore({this.rootDirectory, this.maxItems = 50});

  final Directory? rootDirectory;
  final int maxItems;

  Future<File> _file() async {
    final root = rootDirectory ?? await getApplicationDocumentsDirectory();
    return File(p.join(root.path, 'lyrify_recently_shown.json'));
  }

  @override
  Future<List<String>> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return const [];
      final raw = jsonDecode(await file.readAsString());
      if (raw is! List) return const [];
      return raw
          .whereType<String>()
          .where((id) => id.trim().isNotEmpty)
          .take(maxItems)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> save(List<String> ids) async {
    final file = await _file();
    final trimmed = <String>[];
    final seen = <String>{};
    for (final id in ids) {
      final value = id.trim();
      if (value.isEmpty || !seen.add(value)) continue;
      trimmed.add(value);
      if (trimmed.length >= maxItems) break;
    }
    await file.writeAsString(jsonEncode(trimmed));
  }
}

class MemoryRecentlyShownStore implements RecentlyShownStore {
  MemoryRecentlyShownStore([List<String>? initial]) : _ids = [...?initial];

  List<String> _ids;

  @override
  Future<List<String>> load() async => List.unmodifiable(_ids);

  @override
  Future<void> save(List<String> ids) async {
    _ids = [...ids];
  }
}
