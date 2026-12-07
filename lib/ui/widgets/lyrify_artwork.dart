import 'package:material_ui/material_ui.dart';

/// Square, non-stretching album/video artwork widget with graceful dark fallback.
class LyrifyArtwork extends StatelessWidget {
  const LyrifyArtwork({
    super.key,
    required this.url,
    this.borderRadius = 8,
    this.fallbackIcon = Icons.music_note_rounded,
    this.fallbackIconSize = 24,
    this.backgroundColor,
    this.overlay,
  });

  final String url;
  final double borderRadius;
  final IconData fallbackIcon;
  final double fallbackIconSize;
  final Color? backgroundColor;
  final Widget? overlay;

  @override
  Widget build(BuildContext context) {
    final bg = backgroundColor ?? const Color(0xFF1F1F1F);
    final trimmed = url.trim();

    Widget fallback() => ColoredBox(
          color: bg,
          child: Center(
            child: Icon(
              fallbackIcon,
              color: Colors.white.withValues(alpha: 0.45),
              size: fallbackIconSize,
            ),
          ),
        );

    Widget image;
    if (trimmed.isEmpty) {
      image = fallback();
    } else {
      image = Image.network(
        trimmed,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback(),
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;
          return ColoredBox(
            color: bg,
            child: Center(
              child: Icon(
                fallbackIcon,
                color: Colors.white.withValues(alpha: 0.22),
                size: fallbackIconSize,
              ),
            ),
          );
        },
      );
    }

    return AspectRatio(
      aspectRatio: 1,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: overlay == null
            ? image
            : Stack(
                fit: StackFit.expand,
                children: [
                  image,
                  overlay!,
                ],
              ),
      ),
    );
  }
}
