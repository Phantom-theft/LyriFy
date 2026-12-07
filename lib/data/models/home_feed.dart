import 'media_item.dart';

/// Response for `GET /v1/home`.
class HomeFeed {
  const HomeFeed({
    required this.popular,
    required this.recommended,
    required this.recent,
  });

  final List<MediaItem> popular;
  final List<MediaItem> recommended;

  /// Server-owned recent is usually empty; Flutter fills from local history.
  final List<MediaItem> recent;

  factory HomeFeed.fromJson(Map<String, dynamic> json) {
    List<MediaItem> parseList(Object? raw) {
      if (raw is! List) return const [];
      return raw
          .whereType<Map>()
          .map((e) => MediaItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    }

    return HomeFeed(
      popular: parseList(json['popular']),
      recommended: parseList(json['recommended']),
      recent: parseList(json['recent']),
    );
  }

  Map<String, dynamic> toJson() => {
        'popular': popular.map((e) => e.toJson()).toList(),
        'recommended': recommended.map((e) => e.toJson()).toList(),
        'recent': recent.map((e) => e.toJson()).toList(),
      };
}
