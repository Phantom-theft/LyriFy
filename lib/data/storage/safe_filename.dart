/// Sanitizes user/metadata strings for local filesystem names.
/// Never treats title/artist as path components — strips separators and traversal.
class SafeFilename {
  SafeFilename._();

  static final RegExp _invalidChars = RegExp(r'[<>:"/\\|?*\x00-\x1f]');
  static final RegExp _whitespace = RegExp(r'\s+');

  /// Single path segment — no directories, no traversal.
  static String segment(String raw, {int maxLength = 80}) {
    var value = raw
        .replaceAll(_invalidChars, '')
        .replaceAll('..', '')
        .replaceAll(_whitespace, ' ')
        .trim();

    // Strip leading dots (hidden / relative quirks on some platforms).
    while (value.startsWith('.')) {
      value = value.substring(1).trimLeft();
    }

    if (value.length > maxLength) {
      value = value.substring(0, maxLength).trimRight();
    }
    return value;
  }

  /// Safe MP3 basename: `Artist - Title (<mediaId>).mp3`
  /// Falls back to `Lyrify Download <jobOrMediaId>.mp3`.
  static String audioMp3({
    required String mediaId,
    required String title,
    required String artist,
    String? jobId,
  }) {
    final safeArtist = segment(artist);
    final safeTitle = segment(title);
    final safeId = segment(mediaId, maxLength: 40);
    final safeJob = jobId == null ? '' : segment(jobId, maxLength: 40);

    late final String base;
    if (safeArtist.isNotEmpty && safeTitle.isNotEmpty) {
      base = '$safeArtist - $safeTitle';
    } else if (safeTitle.isNotEmpty) {
      base = safeTitle;
    } else if (safeJob.isNotEmpty) {
      base = 'Lyrify Download $safeJob';
    } else if (safeId.isNotEmpty) {
      base = 'Lyrify Download $safeId';
    } else {
      base = 'Lyrify Download';
    }

    // mediaId keeps names unique without allowing path control.
    final withId = safeId.isEmpty ? base : '$base ($safeId)';
    return '$withId.mp3';
  }

  /// Redacts the HMAC `sig` for safe debug logging.
  /// Keeps `jobId` / `expires` so incomplete-URL bugs are still visible.
  static String redactUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.hasQuery) return url;
    final params = Map<String, String>.from(uri.queryParameters);
    if (params.containsKey('sig')) {
      params['sig'] = '[redacted]';
    }
    return uri.replace(queryParameters: params).toString();
  }
}
