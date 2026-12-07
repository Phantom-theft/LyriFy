import 'package:material_ui/material_ui.dart';

/// Default mini-player / fallback surface when artwork color is unavailable.
const Color kArtworkFallbackColor = Color(0xFF181818);

/// Derives a readable dark accent from artwork for mini-player backgrounds.
///
/// Uses Material [ColorScheme.fromImageProvider] (no extra dependencies).
/// Call only when song/artwork changes — never per position tick.
Future<Color> deriveArtworkBackgroundColor(
  ImageProvider? provider, {
  Color fallback = kArtworkFallbackColor,
}) async {
  if (provider == null) return fallback;
  try {
    final scheme = await ColorScheme.fromImageProvider(
      provider: ResizeImage(provider, width: 112, height: 112),
      brightness: Brightness.dark,
    );
    return darkenForReadableBackground(scheme.primary, fallback: fallback);
  } catch (_) {
    return fallback;
  }
}

/// Darkens / clamps a color so white foreground stays readable.
@visibleForTesting
Color darkenForReadableBackground(
  Color source, {
  Color fallback = kArtworkFallbackColor,
}) {
  final hsl = HSLColor.fromColor(source);
  // Near-white / very light → force a dark neutral-tinted surface.
  if (hsl.lightness > 0.72 || (hsl.saturation < 0.08 && hsl.lightness > 0.55)) {
    return Color.lerp(fallback, source, 0.25) ?? fallback;
  }
  final darkened = hsl
      .withLightness(hsl.lightness.clamp(0.12, 0.32))
      .withSaturation(hsl.saturation.clamp(0.35, 0.85))
      .toColor();
  return Color.alphaBlend(darkened.withValues(alpha: 0.92), fallback);
}

ImageProvider? artworkImageProvider(String? thumbnailUrl) {
  final url = thumbnailUrl?.trim() ?? '';
  if (url.isEmpty) return null;
  if (url.startsWith('http://') || url.startsWith('https://')) {
    return NetworkImage(url);
  }
  // Local file path support for offline artwork if present later.
  return null;
}
