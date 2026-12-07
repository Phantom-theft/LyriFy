import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lyrify_app/ui/player/artwork_color.dart';

void main() {
  test('missing artwork uses fallback', () async {
    final color = await deriveArtworkBackgroundColor(null);
    expect(color, kArtworkFallbackColor);
  });

  test('darkenForReadableBackground darkens bright colors', () {
    final bright = darkenForReadableBackground(const Color(0xFFFFFFFF));
    final hsl = HSLColor.fromColor(bright);
    expect(hsl.lightness, lessThan(0.5));
  });

  test('darkenForReadableBackground keeps saturated hues readable', () {
    final red = darkenForReadableBackground(const Color(0xFFE53935));
    final blue = darkenForReadableBackground(const Color(0xFF1E88E5));
    expect(red, isNot(equals(blue)));
    expect(HSLColor.fromColor(red).lightness, lessThan(0.45));
    expect(HSLColor.fromColor(blue).lightness, lessThan(0.45));
  });

  test('artworkImageProvider returns NetworkImage for http urls', () {
    expect(
      artworkImageProvider('https://example.com/a.jpg'),
      isA<NetworkImage>(),
    );
    expect(artworkImageProvider(''), isNull);
    expect(artworkImageProvider(null), isNull);
  });
}
