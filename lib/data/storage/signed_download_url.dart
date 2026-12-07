/// Helpers for consuming backend M3.5 signed download URLs on the device.
///
/// HMAC covers `jobId` + `expires` only — never the host — so rewriting a
/// loopback host to the Flutter media API base (e.g. Android `10.0.2.2`) is safe.
library;

/// True for hosts that point at the machine running the Flutter process itself.
bool isLoopbackHost(String host) {
  final h = host.toLowerCase();
  return h == '127.0.0.1' || h == 'localhost' || h == '::1';
}

/// Rewrites loopback hosts in [signedUrl] to [mediaApiBaseUrl]'s authority.
///
/// Preserves path and the exact signed query string (`jobId`, `expires`, `sig`).
/// Returns [signedUrl] unchanged when rewrite is unnecessary or inputs are invalid.
String resolveSignedDownloadUrl({
  required String signedUrl,
  required String mediaApiBaseUrl,
}) {
  final signed = Uri.tryParse(signedUrl.trim());
  if (signed == null || !signed.hasScheme || signed.host.isEmpty) {
    return signedUrl;
  }
  if (!isLoopbackHost(signed.host)) {
    return signedUrl;
  }

  final api = Uri.tryParse(mediaApiBaseUrl.trim());
  if (api == null || !api.hasScheme || api.host.isEmpty) {
    return signedUrl;
  }
  if (isLoopbackHost(api.host)) {
    // MEDIA_API_BASE_URL itself is loopback — keep original (desktop/dev).
    return signedUrl;
  }

  return Uri(
    scheme: api.scheme,
    host: api.host,
    port: api.hasPort ? api.port : null,
    path: signed.path,
    // Keep the raw query so sig/jobId/expires are not re-encoded or dropped.
    query: signed.hasQuery ? signed.query : null,
  ).toString();
}
