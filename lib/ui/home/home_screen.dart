import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../data/models/download_item.dart';
import '../../data/models/song.dart';
import '../../providers/auth_provider.dart';
import '../../providers/catalog_provider.dart';
import '../../providers/download_provider.dart';
import '../../providers/playback_controller.dart';
import '../player/offline_playback.dart';
import '../widgets/lyrify_artwork.dart';
import '../widgets/no_overscroll_scroll_behavior.dart';
import '../widgets/section_header.dart';
import 'home_widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  HomeCategory _selectedCategory = HomeCategory.all;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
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

  void _openDownloadItem(DownloadItem item, List<String> audioQueueIds) {
    final queue = item.isAudio ? audioQueueIds : <String>[item.songId];
    context.push(
      '/player/${item.songId}',
      extra: OfflinePlayback(item: item, queueSongIds: queue),
    );
  }

  void _openSongOrDownload(
    Song song,
    DownloadProvider downloads,
    List<String> audioQueueIds,
  ) {
    final item = downloads.itemFor(song.id);
    if (item != null) {
      _openDownloadItem(item, audioQueueIds);
      return;
    }
    _openSong(song);
  }

  void _selectCategory(HomeCategory category) {
    if (_selectedCategory == category) return;
    setState(() => _selectedCategory = category);
  }

  Future<void> _showSongOptions(Song song) async {
    final downloads = context.read<DownloadProvider>();
    final catalog = context.read<CatalogProvider>();
    final audioQueueIds = downloads.downloads
        .where((d) => d.isAudio)
        .map((d) => d.songId)
        .toList(growable: false);
    final downloadItem = downloads.itemFor(song.id);
    final isDownloading = downloads.isDownloading(song.id);

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF181818),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    SizedBox(
                      width: 48,
                      child: LyrifyArtwork(
                        url: song.thumbnailUrl,
                        borderRadius: 6,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: Colors.white.withValues(alpha: 0.65),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.play_arrow_rounded),
                  title: const Text('Play song'),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    catalog.cacheSong(song);
                    _openSongOrDownload(song, downloads, audioQueueIds);
                  },
                ),
                if (downloadItem != null)
                  ListTile(
                    leading: Icon(
                      Icons.offline_pin_rounded,
                      color: theme.colorScheme.primary,
                    ),
                    title: const Text('Play offline'),
                    subtitle: Text('${downloadItem.typeLabel} stored on device'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _openDownloadItem(downloadItem, audioQueueIds);
                    },
                  )
                else if (isDownloading)
                  const ListTile(
                    enabled: false,
                    leading: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    title: Text('Downloading MP3…'),
                  )
                else if (song.canDownload)
                  ListTile(
                    leading: const Icon(Icons.download_outlined),
                    title: Text(
                      song.canDownloadAudio
                          ? 'Download MP3 for offline'
                          : 'Download for offline',
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      downloads.download(song);
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('Downloading "${song.title}"…'),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  List<Song> _mapDownloadsToSongs(List<DownloadItem> items) {
    return items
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
  }

  List<_RecentEntry> _buildRecentEntries({
    required CatalogProvider catalog,
    required List<Song> downloadedSongs,
  }) {
    if (catalog.playHistory.isEmpty) {
      return const [];
    }

    final seenIds = <String>{};
    final out = <_RecentEntry>[];

    for (final entry in catalog.playHistory) {
      if (!seenIds.add(entry.song.id)) continue;
      final subtitle = entry.playCount >= 2
          ? '${entry.playCount} plays'
          : entry.song.artist;
      out.add(_RecentEntry(song: entry.song, subtitle: subtitle));
    }

    for (final song in catalog.recentSearchSongs) {
      if (!seenIds.add(song.id)) continue;
      out.add(_RecentEntry(song: song, subtitle: 'Recent search'));
    }

    for (final song in downloadedSongs) {
      if (!seenIds.add(song.id)) continue;
      out.add(_RecentEntry(song: song, subtitle: 'Downloaded'));
    }

    return out;
  }

  List<Song> _buildQuickListeningSongs({
    required List<Song> recommended,
    required List<Song> popular,
    required List<Song> recent,
    required List<Song> downloaded,
    required int limit,
  }) {
    final seenIds = <String>{};
    final out = <Song>[];

    void addAll(List<Song> pool) {
      for (final song in pool) {
        if (out.length >= limit) return;
        if (seenIds.add(song.id)) {
          out.add(song);
        }
      }
    }

    addAll(recommended);
    addAll(popular);
    addAll(recent);
    addAll(downloaded);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final catalog = context.watch<CatalogProvider>();
    final downloads = context.watch<DownloadProvider>();
    final userEmail = context.select<AuthProvider, String?>((a) => a.email);
    final currentSongId = context.select<PlaybackController, String?>(
      (p) => p.hasSession ? p.currentSong?.id : null,
    );

    final downloadedSongs = _mapDownloadsToSongs(downloads.downloads);
    final audioQueueIds = downloads.downloads
        .where((d) => d.isAudio)
        .map((d) => d.songId)
        .toList(growable: false);

    // M4.8 personalized recommendations — preserve current-song exclusion.
    final recommended = catalog.recommendedFor(
      downloaded: downloadedSongs,
      excludeSongId: currentSongId,
    );
    final popular = catalog.popular;
    final recentEntries = _buildRecentEntries(
      catalog: catalog,
      downloadedSongs: downloadedSongs,
    );
    final quickSongs = _buildQuickListeningSongs(
      recommended: recommended,
      popular: popular,
      recent: catalog.recentlyPlayed,
      downloaded: downloadedSongs,
      limit: _selectedCategory == HomeCategory.music ? 8 : 4,
    );

    final showInitialSpinner = catalog.homeLoading &&
        !catalog.homeReady &&
        catalog.recentlyPlayed.isEmpty;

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
                      child: HomeTopBar(
                        userEmail: userEmail,
                        onProfileTap: () => context.push('/settings'),
                        onSearchTap: () => context.go('/search'),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 12),
                        child: HomeCategoryChipBar(
                          selected: _selectedCategory,
                          onSelected: _selectCategory,
                        ),
                      ),
                    ),
                    if (catalog.homeError != null)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: _HomeErrorBanner(
                            message: catalog.homeError!,
                            onRetry: catalog.retryHome,
                          ),
                        ),
                      ),
                    ..._buildCategorySlivers(
                      catalog: catalog,
                      downloads: downloads,
                      downloadedSongs: downloadedSongs,
                      audioQueueIds: audioQueueIds,
                      recentEntries: recentEntries,
                      quickSongs: quickSongs,
                      popular: popular,
                      recommended: recommended,
                      currentSongId: currentSongId,
                    ),
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  ],
                ),
              ),
      ),
    );
  }

  List<Widget> _buildCategorySlivers({
    required CatalogProvider catalog,
    required DownloadProvider downloads,
    required List<Song> downloadedSongs,
    required List<String> audioQueueIds,
    required List<_RecentEntry> recentEntries,
    required List<Song> quickSongs,
    required List<Song> popular,
    required List<Song> recommended,
    required String? currentSongId,
  }) {
    switch (_selectedCategory) {
      case HomeCategory.all:
        return [
          ..._buildRecentsSection(
            recentEntries: recentEntries,
            catalog: catalog,
            downloads: downloads,
            audioQueueIds: audioQueueIds,
          ),
          if (quickSongs.isNotEmpty)
            ..._buildQuickListeningSection(
              songs: quickSongs,
              downloads: downloads,
              audioQueueIds: audioQueueIds,
              currentSongId: currentSongId,
            ),
          if (popular.isNotEmpty)
            ..._buildDiscoverySection(
              title: 'Popular music',
              songs: popular,
              downloads: downloads,
              audioQueueIds: audioQueueIds,
            ),
          if (recommended.isNotEmpty)
            ..._buildDiscoverySection(
              title: 'Recommended for you',
              songs: recommended,
              downloads: downloads,
              audioQueueIds: audioQueueIds,
            ),
          if (downloads.downloads.isNotEmpty)
            ..._buildDownloadsHorizontalSection(
              downloadedSongs: downloadedSongs,
              downloads: downloads,
              audioQueueIds: audioQueueIds,
            ),
        ];

      case HomeCategory.music:
        if (quickSongs.isEmpty && popular.isEmpty && recommended.isEmpty) {
          return [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: HomeCompactEmptyBanner(
                  icon: Icons.music_note_rounded,
                  title: 'No music available right now',
                  subtitle: 'Pull down to refresh or search for a song.',
                  actionLabel: 'Search',
                  onAction: () => context.go('/search'),
                ),
              ),
            ),
          ];
        }
        return [
          if (quickSongs.isNotEmpty)
            ..._buildQuickListeningSection(
              songs: quickSongs,
              downloads: downloads,
              audioQueueIds: audioQueueIds,
              currentSongId: currentSongId,
              topPadding: 4,
            ),
          if (popular.isNotEmpty)
            ..._buildDiscoverySection(
              title: 'Popular music',
              songs: popular,
              downloads: downloads,
              audioQueueIds: audioQueueIds,
            ),
          if (recommended.isNotEmpty)
            ..._buildDiscoverySection(
              title: 'Recommended for you',
              songs: recommended,
              downloads: downloads,
              audioQueueIds: audioQueueIds,
            ),
        ];

      case HomeCategory.downloads:
        if (downloads.downloads.isEmpty) {
          return [
            SliverToBoxAdapter(
              child: HomeSectionFadeIn(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: HomeCompactEmptyBanner(
                    icon: Icons.download_outlined,
                    title: 'No downloaded songs yet',
                    subtitle: 'Saved MP3 tracks appear here for offline play.',
                    actionLabel: 'Browse',
                    onAction: () => _selectCategory(HomeCategory.all),
                  ),
                ),
              ),
            ),
          ];
        }
        return [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: SectionHeader(
                title: 'Downloads',
                actionLabel: 'Manage',
                onAction: () => context.go('/downloads'),
              ),
            ),
          ),
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final item = downloads.downloads[index];
                final song = downloadedSongs[index];
                return HomeQuickSongRow(
                  song: song,
                  subtitle: '${item.artist} · ${item.typeLabel}',
                  isPlaying: song.id == currentSongId,
                  isDownloaded: true,
                  onTap: () => _openDownloadItem(item, audioQueueIds),
                  onMoreTap: () => _showSongOptions(song),
                );
              },
              childCount: downloads.downloads.length,
            ),
          ),
        ];

      case HomeCategory.recentlyPlayed:
        final replayedFavorites = catalog.playHistory
            .where((e) => e.playCount >= 2)
            .toList(growable: false)
          ..sort((a, b) => b.playCount.compareTo(a.playCount));

        return [
          if (replayedFavorites.isNotEmpty) ...[
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 10),
                child: SectionHeader(title: 'Most replayed'),
              ),
            ),
            SliverToBoxAdapter(
              child: HomeSectionFadeIn(
                child: _HorizontalRecentRow(
                  entries: [
                    for (final entry in replayedFavorites)
                      _RecentEntry(
                        song: entry.song,
                        subtitle: '${entry.playCount} plays',
                      ),
                  ],
                  downloads: downloads,
                  onTap: (song) => _openSongOrDownload(
                    song,
                    downloads,
                    audioQueueIds,
                  ),
                ),
              ),
            ),
          ],
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                16,
                replayedFavorites.isNotEmpty ? 18 : 4,
                16,
                6,
              ),
              child: const SectionHeader(title: 'Recently played'),
            ),
          ),
          if (catalog.playHistory.isEmpty)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: HomeCompactEmptyBanner(
                  icon: Icons.history_rounded,
                  title: 'No recently played songs yet',
                  subtitle: 'Songs you play will appear here.',
                ),
              ),
            )
          else
            SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final entry = catalog.playHistory[index];
                  final song = entry.song;
                  final sub = entry.playCount >= 2
                      ? '${song.artist} · ${entry.playCount} plays'
                      : song.artist;
                  return HomeQuickSongRow(
                    song: song,
                    subtitle: sub,
                    isPlaying: song.id == currentSongId,
                    isDownloaded: downloads.isDownloaded(song.id),
                    onTap: () => _openSongOrDownload(
                      song,
                      downloads,
                      audioQueueIds,
                    ),
                    onMoreTap: () => _showSongOptions(song),
                  );
                },
                childCount: catalog.playHistory.length,
              ),
            ),
          if (catalog.recentSearchSongs.isNotEmpty) ...[
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 18, 16, 10),
                child: SectionHeader(title: 'Recent searches'),
              ),
            ),
            SliverToBoxAdapter(
              child: _HorizontalRecentRow(
                entries: [
                  for (final song in catalog.recentSearchSongs)
                    _RecentEntry(song: song, subtitle: song.artist),
                ],
                downloads: downloads,
                onTap: (song) => _openSongOrDownload(
                  song,
                  downloads,
                  audioQueueIds,
                ),
              ),
            ),
          ],
        ];
    }
  }

  List<Widget> _buildRecentsSection({
    required List<_RecentEntry> recentEntries,
    required CatalogProvider catalog,
    required DownloadProvider downloads,
    required List<String> audioQueueIds,
  }) {
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: SectionHeader(
            title: 'Recents',
            actionLabel: 'See all',
            onAction: () => _selectCategory(HomeCategory.recentlyPlayed),
          ),
        ),
      ),
      if (recentEntries.isEmpty)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 6),
            child: HomeCompactEmptyBanner(
              icon: Icons.history_rounded,
              title: 'No recently played songs yet',
              subtitle: 'Play a song to build your quick recents strip.',
            ),
          ),
        )
      else
        SliverToBoxAdapter(
          child: HomeSectionFadeIn(
            child: _HorizontalRecentRow(
              entries: recentEntries.take(12).toList(growable: false),
              downloads: downloads,
              onTap: (song) => _openSongOrDownload(
                song,
                downloads,
                audioQueueIds,
              ),
            ),
          ),
        ),
      if (recentEntries.isEmpty && catalog.recentSearchSongs.isNotEmpty) ...[
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: SectionHeader(title: 'Recent searches'),
          ),
        ),
        SliverToBoxAdapter(
          child: _HorizontalRecentRow(
            entries: [
              for (final song in catalog.recentSearchSongs.take(10))
                _RecentEntry(song: song, subtitle: song.artist),
            ],
            downloads: downloads,
            onTap: (song) => _openSongOrDownload(
              song,
              downloads,
              audioQueueIds,
            ),
          ),
        ),
      ],
    ];
  }

  List<Widget> _buildQuickListeningSection({
    required List<Song> songs,
    required DownloadProvider downloads,
    required List<String> audioQueueIds,
    required String? currentSongId,
    double topPadding = 18,
  }) {
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, topPadding, 16, 6),
          child: const SectionHeader(title: 'Start listening'),
        ),
      ),
      SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final song = songs[index];
            return HomeQuickSongRow(
              song: song,
              isPlaying: song.id == currentSongId,
              isDownloaded: downloads.isDownloaded(song.id),
              onTap: () => _openSongOrDownload(song, downloads, audioQueueIds),
              onMoreTap: () => _showSongOptions(song),
            );
          },
          childCount: songs.length,
        ),
      ),
    ];
  }

  List<Widget> _buildDiscoverySection({
    required String title,
    required List<Song> songs,
    required DownloadProvider downloads,
    required List<String> audioQueueIds,
  }) {
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
          child: SectionHeader(title: title),
        ),
      ),
      SliverToBoxAdapter(
        child: HomeSectionFadeIn(
          child: _HorizontalDiscoveryRow(
            songs: songs,
            downloads: downloads,
            onTap: (song) => _openSongOrDownload(
              song,
              downloads,
              audioQueueIds,
            ),
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildDownloadsHorizontalSection({
    required List<Song> downloadedSongs,
    required DownloadProvider downloads,
    required List<String> audioQueueIds,
  }) {
    return [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 10),
          child: SectionHeader(
            title: 'Downloads',
            actionLabel: 'See all',
            onAction: () => context.go('/downloads'),
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: HomeSectionFadeIn(
          child: _HorizontalDiscoveryRow(
            songs: downloadedSongs,
            downloads: downloads,
            onTap: (song) {
              final item = downloads.itemFor(song.id);
              if (item != null) {
                _openDownloadItem(item, audioQueueIds);
              } else {
                _openSong(song);
              }
            },
          ),
        ),
      ),
    ];
  }
}

class _RecentEntry {
  const _RecentEntry({required this.song, this.subtitle});

  final Song song;
  final String? subtitle;
}

class _HorizontalRecentRow extends StatelessWidget {
  const _HorizontalRecentRow({
    required this.entries,
    required this.downloads,
    required this.onTap,
  });

  final List<_RecentEntry> entries;
  final DownloadProvider downloads;
  final ValueChanged<Song> onTap;

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = (constraints.maxWidth * 0.275).clamp(98.0, 114.0);
        final titleH = textScaler.scale(12.5) * 1.2;
        final subH = textScaler.scale(11) * 1.2;
        final height = cardWidth + 6 + titleH + 2 + subH + 6;

        return SizedBox(
          height: height,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            physics: const ClampingScrollPhysics(),
            itemCount: entries.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final entry = entries[index];
              return HomeRecentsCard(
                song: entry.song,
                width: cardWidth,
                subtitle: entry.subtitle,
                isDownloaded: downloads.isDownloaded(entry.song.id),
                onTap: () => onTap(entry.song),
              );
            },
          ),
        );
      },
    );
  }
}

class _HorizontalDiscoveryRow extends StatelessWidget {
  const _HorizontalDiscoveryRow({
    required this.songs,
    required this.downloads,
    required this.onTap,
  });

  final List<Song> songs;
  final DownloadProvider downloads;
  final ValueChanged<Song> onTap;

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final cardWidth = (constraints.maxWidth * 0.39).clamp(138.0, 160.0);
        final titleH = textScaler.scale(13.5) * 1.2 * 2;
        final artistH = textScaler.scale(12) * 1.2;
        final height = cardWidth + 8 + titleH + 2 + artistH + 6;

        return SizedBox(
          height: height,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            scrollDirection: Axis.horizontal,
            physics: const ClampingScrollPhysics(),
            itemCount: songs.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final song = songs[index];
              return HomeDiscoveryCard(
                song: song,
                width: cardWidth,
                isDownloaded: downloads.isDownloaded(song.id),
                onTap: () => onTap(song),
              );
            },
          ),
        );
      },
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
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(
          children: [
            Icon(Icons.error_outline, color: theme.colorScheme.error, size: 20),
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
