import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models/song.dart';
import '../../providers/catalog_provider.dart';
import '../../providers/download_provider.dart';
import '../widgets/empty_state.dart';
import '../widgets/no_overscroll_scroll_behavior.dart';
import '../widgets/section_header.dart';
import '../widgets/song_card.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final catalog = context.read<CatalogProvider>();
      if (!catalog.recentReady) {
        catalog.init();
      }
      if (!catalog.homeReady && !catalog.homeLoading) {
        catalog.loadHome();
      }
    });
  }

  void _openSong(Song song) {
    // Do not mark as recently played on tap — PlayerScreen does that when
    // playback actually starts.
    context.read<CatalogProvider>().cacheSong(song);
    context.push('/player/${song.id}', extra: song);
  }

  @override
  Widget build(BuildContext context) {
    final catalog = context.watch<CatalogProvider>();
    final downloads = context.watch<DownloadProvider>();
    final theme = Theme.of(context);

    final downloadedSongs = downloads.downloads
        .map(
          (item) => Song(
            id: item.songId,
            title: item.title,
            artist: item.artist,
            thumbnailUrl: item.thumbnailUrl,
            source: SongSource.youtube,
            youtubeVideoId: item.songId,
            duration: item.duration,
            downloadAllowed: item.isAudio,
          ),
        )
        .toList(growable: false);

    final recommended = catalog.recommendedFor(downloaded: downloadedSongs);
    final recent = catalog.recentlyPlayed;
    final popular = catalog.popular;

    final showInitialSpinner =
        catalog.homeLoading && !catalog.homeReady && recent.isEmpty;

    return Scaffold(
      body: SafeArea(
        child: showInitialSpinner
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: () => catalog.retryHome(),
                child: CustomScrollView(
                  physics: kClampedAlwaysScrollablePhysics,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Lyrify',
                                style: theme.textTheme.headlineMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Search',
                              onPressed: () => context.go('/search'),
                              icon: const Icon(Icons.search),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (catalog.homeError != null)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                          child: _HomeErrorBanner(
                            message: catalog.homeError!,
                            onRetry: catalog.retryHome,
                          ),
                        ),
                      ),
                    if (popular.isNotEmpty) ...[
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(20, 8, 20, 8),
                          child: SectionHeader(title: 'Popular Music'),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: _HorizontalSongRow(
                          songs: popular,
                          onTap: _openSong,
                        ),
                      ),
                    ],
                    if (recommended.isNotEmpty) ...[
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(20, 20, 20, 8),
                          child: SectionHeader(title: 'Recommended for You'),
                        ),
                      ),
                      SliverToBoxAdapter(
                        child: _HorizontalSongRow(
                          songs: recommended,
                          onTap: _openSong,
                        ),
                      ),
                    ],
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(20, 20, 20, 8),
                        child: SectionHeader(title: 'Recently Played'),
                      ),
                    ),
                    if (recent.isEmpty)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(20, 8, 20, 24),
                          child: EmptyState(
                            icon: Icons.history,
                            title: 'No recent plays yet',
                            message:
                                'Play a song from Popular, Recommended, or Search and it will show up here.',
                          ),
                        ),
                      )
                    else
                      SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final song = recent[index];
                            return Padding(
                              padding: EdgeInsets.fromLTRB(
                                20,
                                index == 0 ? 0 : 0,
                                20,
                                10,
                              ),
                              child: SongCard(
                                song: song,
                                onTap: () => _openSong(song),
                              ),
                            );
                          },
                          childCount: recent.length,
                        ),
                      ),
                    const SliverToBoxAdapter(child: SizedBox(height: 28)),
                  ],
                ),
              ),
      ),
    );
  }
}

class _HorizontalSongRow extends StatelessWidget {
  const _HorizontalSongRow({
    required this.songs,
    required this.onTap,
  });

  final List<Song> songs;
  final void Function(Song song) onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 190,
      child: ListView.separated(
        padding: const EdgeInsets.symmetric(horizontal: 20),
        scrollDirection: Axis.horizontal,
        physics: const ClampingScrollPhysics(),
        itemCount: songs.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, index) {
          final song = songs[index];
          return SongCard(
            song: song,
            compact: true,
            onTap: () => onTap(song),
          );
        },
      ),
    );
  }
}

class _HomeErrorBanner extends StatelessWidget {
  const _HomeErrorBanner({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.errorContainer.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: theme.colorScheme.error),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: theme.textTheme.bodySmall,
              ),
            ),
            TextButton(
              onPressed: () => onRetry(),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}
