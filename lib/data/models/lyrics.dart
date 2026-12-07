/// Lyrics domain models (M4.1). Plain + optional time-synced lines.
library;

class SyncedLyricLine {
  const SyncedLyricLine({
    required this.startMs,
    required this.text,
    this.endMs,
  });

  final int startMs;
  final int? endMs;
  final String text;

  factory SyncedLyricLine.fromJson(Map<String, dynamic> json) {
    return SyncedLyricLine(
      startMs: (json['startMs'] as num).toInt(),
      endMs: (json['endMs'] as num?)?.toInt(),
      text: (json['text'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toJson() => {
        'startMs': startMs,
        'endMs': endMs,
        'text': text,
      };
}

class LyricsSource {
  const LyricsSource({
    required this.provider,
    required this.synced,
    this.externalId,
    this.attribution,
  });

  final String provider;
  final String? externalId;
  final String? attribution;
  final bool synced;

  factory LyricsSource.fromJson(Map<String, dynamic> json) {
    return LyricsSource(
      provider: (json['provider'] as String?) ?? 'unknown',
      externalId: json['externalId'] as String?,
      attribution: json['attribution'] as String?,
      synced: json['synced'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toJson() => {
        'provider': provider,
        'externalId': externalId,
        'attribution': attribution,
        'synced': synced,
      };
}

class LyricsDocument {
  const LyricsDocument({
    required this.mediaId,
    required this.title,
    required this.artist,
    required this.plainText,
    required this.source,
    this.syncedLines = const [],
    this.language,
    this.fetchedAt,
  });

  final String mediaId;
  final String title;
  final String artist;
  final String plainText;
  final List<SyncedLyricLine> syncedLines;
  final LyricsSource source;
  final String? language;
  final DateTime? fetchedAt;

  bool get hasSyncedLines => syncedLines.isNotEmpty;
  bool get isEmpty => plainText.trim().isEmpty && syncedLines.isEmpty;

  factory LyricsDocument.fromJson(Map<String, dynamic> json) {
    final linesRaw = json['syncedLines'];
    final lines = <SyncedLyricLine>[];
    if (linesRaw is List) {
      for (final entry in linesRaw) {
        if (entry is Map<String, dynamic>) {
          lines.add(SyncedLyricLine.fromJson(entry));
        } else if (entry is Map) {
          lines.add(
            SyncedLyricLine.fromJson(Map<String, dynamic>.from(entry)),
          );
        }
      }
    }

    final fetchedRaw = json['fetchedAt'] as String?;
    return LyricsDocument(
      mediaId: json['mediaId'] as String? ?? '',
      title: json['title'] as String? ?? '',
      artist: json['artist'] as String? ?? '',
      plainText: json['plainText'] as String? ?? '',
      syncedLines: lines,
      source: json['source'] is Map
          ? LyricsSource.fromJson(
              Map<String, dynamic>.from(json['source'] as Map),
            )
          : const LyricsSource(provider: 'unknown', synced: false),
      language: json['language'] as String?,
      fetchedAt: fetchedRaw != null ? DateTime.tryParse(fetchedRaw) : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'mediaId': mediaId,
        'title': title,
        'artist': artist,
        'plainText': plainText,
        'syncedLines': syncedLines.map((l) => l.toJson()).toList(),
        'source': source.toJson(),
        'language': language,
        'fetchedAt': fetchedAt?.toIso8601String(),
      };
}
