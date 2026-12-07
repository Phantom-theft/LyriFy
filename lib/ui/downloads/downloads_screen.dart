import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../data/models/download_item.dart';
import '../../data/models/media_type.dart';
import '../../providers/download_provider.dart';
import '../player/offline_playback.dart';
import '../widgets/empty_state.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final downloads = context.watch<DownloadProvider>();

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Downloads',
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                  if (downloads.usedBytes > 0)
                    Text(
                      formatFileSize(downloads.usedBytes),
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurface
                                .withValues(alpha: 0.55),
                          ),
                    ),
                ],
              ),
            ),
            Expanded(child: _DownloadsBody(downloads: downloads)),
          ],
        ),
      ),
    );
  }
}

class _DownloadsBody extends StatelessWidget {
  const _DownloadsBody({required this.downloads});

  final DownloadProvider downloads;

  @override
  Widget build(BuildContext context) {
    if (!downloads.isReady) {
      return const Center(child: CircularProgressIndicator());
    }

    if (downloads.initError != null && !downloads.hasContent) {
      return EmptyState(
        icon: Icons.error_outline,
        title: 'Downloads unavailable',
        message: downloads.initError!,
      );
    }

    if (!downloads.hasContent) {
      return const EmptyState(
        icon: Icons.download_outlined,
        title: 'No downloads yet',
        message:
            'Authorized MP3s you download will appear here for offline listening. Legacy MP4s stay available too.',
      );
    }

    final active = downloads.activeDownloads.values.toList();
    final items = downloads.downloads;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        ...active.map((entry) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ActiveDownloadTile(active: entry),
            )),
        ...items.map((item) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _DownloadedTile(
                item: item,
                // Offline player queue: downloaded songIds only (resolved via
                // DownloadProvider.itemFor). Prefer audio tracks for MP3 prev/next.
                offlineQueueIds: items
                    .where((d) => d.isAudio)
                    .map((d) => d.songId)
                    .toList(growable: false),
              ),
            )),
      ],
    );
  }
}

class _ActiveDownloadTile extends StatelessWidget {
  const _ActiveDownloadTile({required this.active});

  final ActiveDownload active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final downloads = context.read<DownloadProvider>();
    final failed = active.status == ActiveDownloadStatus.failed;
    final typeLabel =
        active.mediaType == MediaType.audio ? 'MP3' : 'MP4';

    return Material(
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  failed ? Icons.error_outline : Icons.downloading,
                  color: failed
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        active.title ?? 'Downloading…',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        typeLabel,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurface
                              .withValues(alpha: 0.55),
                        ),
                      ),
                    ],
                  ),
                ),
                if (failed)
                  IconButton(
                    tooltip: 'Dismiss',
                    onPressed: () => downloads.dismissFailed(active.songId),
                    icon: const Icon(Icons.close),
                  )
                else
                  IconButton(
                    tooltip: 'Cancel',
                    onPressed: () => downloads.cancel(active.songId),
                    icon: const Icon(Icons.close),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (failed)
              Text(
                active.error ?? 'Download failed.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              )
            else ...[
              LinearProgressIndicator(
                value: active.determinate
                    ? active.progress.clamp(0, 1)
                    : null,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 6),
              Text(
                active.determinate
                    ? 'Downloading ${(active.progress * 100).clamp(0, 100).toStringAsFixed(0)}%'
                    : 'Downloading...',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DownloadedTile extends StatelessWidget {
  const _DownloadedTile({
    required this.item,
    required this.offlineQueueIds,
  });

  final DownloadItem item;
  final List<String> offlineQueueIds;

  Future<void> _confirmDelete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete download?'),
        content: Text('Remove "${item.title}" from this device?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      await context.read<DownloadProvider>().delete(item.songId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: () {
          // Always OfflinePlayback → local audio UI (image + just_audio).
          // Never open YouTube/Chewie video players from Downloads.
          final queue = item.isAudio
              ? offlineQueueIds
              : <String>[item.songId];
          context.push(
            '/player/${item.songId}',
            extra: OfflinePlayback(
              item: item,
              queueSongIds: queue,
            ),
          );
        },
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 64,
                  height: 64,
                  child: item.thumbnailUrl.isEmpty
                      ? ColoredBox(
                          color: theme.colorScheme.surfaceContainerHighest,
                          child: Icon(
                            item.isAudio
                                ? Icons.audiotrack
                                : Icons.movie_outlined,
                            color: Colors.white54,
                          ),
                        )
                      : Image.network(
                          item.thumbnailUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: theme.colorScheme.surfaceContainerHighest,
                            child: Icon(
                              item.isAudio
                                  ? Icons.audiotrack
                                  : Icons.movie_outlined,
                              color: Colors.white54,
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.65,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${item.typeLabel} · ${formatDuration(item.duration)} · ${formatFileSize(item.fileSize)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurface.withValues(
                          alpha: 0.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Delete download',
                onPressed: () => _confirmDelete(context),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
