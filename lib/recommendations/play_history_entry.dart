import '../data/models/song.dart';

/// Local play signal for one media id (stays on-device).
class PlayHistoryEntry {
  const PlayHistoryEntry({
    required this.song,
    required this.playCount,
    required this.lastPlayedAt,
  });

  final Song song;
  final int playCount;
  final DateTime lastPlayedAt;

  PlayHistoryEntry copyWith({
    Song? song,
    int? playCount,
    DateTime? lastPlayedAt,
  }) {
    return PlayHistoryEntry(
      song: song ?? this.song,
      playCount: playCount ?? this.playCount,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'song': song.toJson(),
        'playCount': playCount,
        'lastPlayedAt': lastPlayedAt.toIso8601String(),
      };

  /// Accepts M4.8 entry maps or legacy bare [Song] JSON maps.
  factory PlayHistoryEntry.fromJson(Map<String, dynamic> json) {
    if (json.containsKey('song') && json['song'] is Map) {
      final songMap = Map<String, dynamic>.from(json['song'] as Map);
      final playedRaw = json['lastPlayedAt'] as String?;
      return PlayHistoryEntry(
        song: Song.fromJson(songMap),
        playCount: (json['playCount'] as num?)?.toInt().clamp(1, 999999) ?? 1,
        lastPlayedAt: playedRaw != null
            ? (DateTime.tryParse(playedRaw) ?? DateTime.now())
            : DateTime.now(),
      );
    }
    // Legacy: list of Song maps.
    return PlayHistoryEntry(
      song: Song.fromJson(json),
      playCount: 1,
      lastPlayedAt: DateTime.now(),
    );
  }
}
