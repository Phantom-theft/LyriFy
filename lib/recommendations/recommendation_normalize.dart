/// Lightweight text normalization for affinity / similarity matching.
String normalizeRecommendationToken(String? raw) {
  final value = (raw ?? '').trim().toLowerCase();
  if (value.isEmpty) return '';
  return value
      .replaceAll(RegExp(r'[^\w\s]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

Set<String> recommendationKeywords(String? raw) {
  final normalized = normalizeRecommendationToken(raw);
  if (normalized.isEmpty) return {};
  return normalized
      .split(' ')
      .where((w) => w.length >= 3)
      .toSet();
}
