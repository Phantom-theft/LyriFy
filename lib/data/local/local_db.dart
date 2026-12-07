import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/download_item.dart';

class LocalDb {
  LocalDb({this._database});

  Database? _database;

  static const int schemaVersion = 2;

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _open();
    return _database!;
  }

  Future<Database> _open() async {
    final dbPath = await getDatabasesPath();
    return openDatabase(
      p.join(dbPath, 'lyrify.db'),
      version: schemaVersion,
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
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
            "ALTER TABLE downloaded_videos ADD COLUMN media_type TEXT NOT NULL DEFAULT 'video'",
          );
          await db.execute(
            "ALTER TABLE downloaded_videos ADD COLUMN file_extension TEXT NOT NULL DEFAULT 'mp4'",
          );
        }
      },
    );
  }

  Future<List<DownloadItem>> getDownloads() async {
    final db = await database;
    final rows = await db.query(
      'downloaded_videos',
      orderBy: 'downloaded_at DESC',
    );
    return rows.map(DownloadItem.fromMap).toList();
  }

  Future<DownloadItem?> getBySongId(String songId) async {
    final db = await database;
    final rows = await db.query(
      'downloaded_videos',
      where: 'song_id = ?',
      whereArgs: [songId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return DownloadItem.fromMap(rows.first);
  }

  Future<void> upsertDownload(DownloadItem item) async {
    final db = await database;
    await db.insert(
      'downloaded_videos',
      item.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteDownload(String songId) async {
    final db = await database;
    await db.delete(
      'downloaded_videos',
      where: 'song_id = ?',
      whereArgs: [songId],
    );
  }

  Future<void> clearDownloads() async {
    final db = await database;
    await db.delete('downloaded_videos');
  }

  Future<void> close() async {
    final db = _database;
    if (db != null) {
      await db.close();
      _database = null;
    }
  }
}
