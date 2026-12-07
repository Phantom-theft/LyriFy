import 'package:material_ui/material_ui.dart';

import '../../data/models/song.dart';
import '../widgets/lyrify_artwork.dart';

/// Category filters shown in the Home screen chip bar.
enum HomeCategory {
  all('All'),
  music('Music'),
  downloads('Downloads'),
  recentlyPlayed('Recently Played');

  const HomeCategory(this.label);
  final String label;
}

/// Compact top bar with profile avatar, greeting/Lyrify branding, and search.
class HomeTopBar extends StatelessWidget {
  const HomeTopBar({
    super.key,
    required this.userEmail,
    required this.onProfileTap,
    required this.onSearchTap,
  });

  final String? userEmail;
  final VoidCallback onProfileTap;
  final VoidCallback onSearchTap;

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  String? _initial() {
    final trimmed = userEmail?.trim() ?? '';
    if (trimmed.isEmpty) return null;
    return trimmed.substring(0, 1).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final initial = _initial();

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
      child: Row(
        children: [
          Tooltip(
            message: 'Account & Settings',
            child: Material(
              key: const Key('home-profile-avatar'),
              color: theme.colorScheme.primary,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onProfileTap,
                child: SizedBox(
                  width: 34,
                  height: 34,
                  child: Center(
                    child: initial != null
                        ? Text(
                            initial,
                            style: const TextStyle(
                              color: Color(0xFF0B0B0B),
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          )
                        : const Icon(
                            Icons.person_rounded,
                            color: Color(0xFF0B0B0B),
                            size: 19,
                          ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _greeting(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.55),
                    fontSize: 11,
                    height: 1.15,
                  ),
                ),
                Text(
                  'Lyrify',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontSize: 20,
                    letterSpacing: -0.4,
                    height: 1.15,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Search',
            onPressed: onSearchTap,
            icon: Icon(
              Icons.search_rounded,
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }
}

/// Horizontal category filter chips: All / Music / Downloads / Recently Played.
class HomeCategoryChipBar extends StatelessWidget {
  const HomeCategoryChipBar({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final HomeCategory selected;
  final ValueChanged<HomeCategory> onSelected;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final textScaler = MediaQuery.textScalerOf(context);
    final height = textScaler.scale(13) * 1.2 + 18;

    return SizedBox(
      height: height.clamp(34.0, 52.0),
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        scrollDirection: Axis.horizontal,
        physics: const ClampingScrollPhysics(),
        itemCount: HomeCategory.values.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final category = HomeCategory.values[index];
          final isSelected = category == selected;
          return Semantics(
            button: true,
            selected: isSelected,
            child: Material(
              key: Key('home-chip-${category.name}'),
              color: Colors.transparent,
              child: InkWell(
                onTap: () => onSelected(category),
                borderRadius: BorderRadius.circular(20),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected ? primary : const Color(0xFF1F1F1F),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    category.label,
                    maxLines: 1,
                    style: TextStyle(
                      color: isSelected
                          ? const Color(0xFF0B0B0B)
                          : Colors.white.withValues(alpha: 0.9),
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w500,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Compact square card for the horizontal "Recents" strip.
class HomeRecentsCard extends StatelessWidget {
  const HomeRecentsCard({
    super.key,
    required this.song,
    required this.width,
    required this.onTap,
    this.subtitle,
    this.isDownloaded = false,
  });

  final Song song;
  final double width;
  final VoidCallback onTap;
  final String? subtitle;
  final bool isDownloaded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final caption = (subtitle != null && subtitle!.trim().isNotEmpty)
        ? subtitle!
        : song.artist;

    return SizedBox(
      width: width,
      child: _PressScaleTap(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LyrifyArtwork(
              url: song.thumbnailUrl,
              borderRadius: 8,
              fallbackIconSize: 22,
              overlay: isDownloaded
                  ? const _DownloadedCornerBadge()
                  : null,
            ),
            const SizedBox(height: 6),
            Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 12.5,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              caption,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: Colors.white.withValues(alpha: 0.56),
                fontSize: 11,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact horizontal song row used in "Start listening" and filtered lists.
class HomeQuickSongRow extends StatelessWidget {
  const HomeQuickSongRow({
    super.key,
    required this.song,
    required this.onTap,
    required this.onMoreTap,
    this.subtitle,
    this.isPlaying = false,
    this.isDownloaded = false,
  });

  final Song song;
  final VoidCallback onTap;
  final VoidCallback onMoreTap;
  final String? subtitle;
  final bool isPlaying;
  final bool isDownloaded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final subText = (subtitle != null && subtitle!.trim().isNotEmpty)
        ? subtitle!
        : song.artist;

    return _PressScaleTap(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 48,
              child: LyrifyArtwork(
                url: song.thumbnailUrl,
                borderRadius: 6,
                fallbackIconSize: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    song.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: isPlaying ? primary : Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 14.5,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      if (isDownloaded) ...[
                        Icon(
                          Icons.offline_pin_rounded,
                          size: 13,
                          color: primary,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Text(
                          subText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.6),
                            fontSize: 12.5,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'More options',
              onPressed: onMoreTap,
              visualDensity: VisualDensity.compact,
              iconSize: 20,
              color: Colors.white.withValues(alpha: 0.65),
              icon: const Icon(Icons.more_vert_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

/// Larger square artwork card for "Popular music", "Recommended for you", etc.
class HomeDiscoveryCard extends StatelessWidget {
  const HomeDiscoveryCard({
    super.key,
    required this.song,
    required this.width,
    required this.onTap,
    this.isDownloaded = false,
  });

  final Song song;
  final double width;
  final VoidCallback onTap;
  final bool isDownloaded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SizedBox(
      width: width,
      child: _PressScaleTap(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LyrifyArtwork(
              url: song.thumbnailUrl,
              borderRadius: 10,
              fallbackIconSize: 28,
              overlay: isDownloaded ? const _DownloadedCornerBadge() : null,
            ),
            const SizedBox(height: 8),
            Text(
              song.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
                height: 1.2,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              song.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: Colors.white.withValues(alpha: 0.58),
                fontSize: 12,
                height: 1.2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact inline empty state card so missing content never leaves blank space.
class HomeCompactEmptyBanner extends StatelessWidget {
  const HomeCompactEmptyBanner({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF161616),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: const BoxDecoration(
              color: Color(0xFF222222),
              shape: BoxShape.circle,
            ),
            child: Icon(
              icon,
              size: 18,
              color: Colors.white.withValues(alpha: 0.65),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.56),
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 8),
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              ),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

/// Subtle entrance fade/slide wrapper for Home sections.
class HomeSectionFadeIn extends StatelessWidget {
  const HomeSectionFadeIn({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      builder: (context, value, child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 6),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

class _DownloadedCornerBadge extends StatelessWidget {
  const _DownloadedCornerBadge();

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.bottomRight,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.72),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.download_done_rounded,
            size: 12,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      ),
    );
  }
}

class _PressScaleTap extends StatefulWidget {
  const _PressScaleTap({
    required this.onTap,
    required this.borderRadius,
    required this.child,
  });

  final VoidCallback onTap;
  final BorderRadius borderRadius;
  final Widget child;

  @override
  State<_PressScaleTap> createState() => _PressScaleTapState();
}

class _PressScaleTapState extends State<_PressScaleTap> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: _pressed ? 0.97 : 1.0,
      duration: const Duration(milliseconds: 90),
      curve: Curves.easeOut,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          onHighlightChanged: (value) {
            if (_pressed != value && mounted) {
              setState(() => _pressed = value);
            }
          },
          borderRadius: widget.borderRadius,
          child: widget.child,
        ),
      ),
    );
  }
}
