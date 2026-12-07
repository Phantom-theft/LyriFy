import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/formatters.dart';
import '../../providers/auth_provider.dart';
import '../../providers/download_provider.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _clearDownloads(BuildContext context) async {
    final downloads = context.read<DownloadProvider>();
    if (!downloads.hasContent) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear all downloads?'),
        content: const Text(
          'This deletes every offline MP3 and legacy MP4 from this device.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Clear'),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      await downloads.clearAll();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('All downloads cleared')),
        );
      }
    }
  }

  Future<void> _signOut(BuildContext context) async {
    final auth = context.read<AuthProvider>();
    await auth.signOut();
    // Router redirect sends the user to /auth; local downloads stay intact.
  }

  String _storageSubtitle(DownloadProvider downloads) {
    if (downloads.downloads.isEmpty) {
      return 'No offline audio or video';
    }

    final parts = <String>[];
    if (downloads.audioCount > 0) {
      parts.add(
        '${downloads.audioCount} MP3 · ${formatFileSize(downloads.audioBytes)}',
      );
    }
    if (downloads.videoCount > 0) {
      parts.add(
        '${downloads.videoCount} MP4 · ${formatFileSize(downloads.videoBytes)}',
      );
    }
    parts.add('Total ${formatFileSize(downloads.usedBytes)}');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final downloads = context.watch<DownloadProvider>();
    final auth = context.watch<AuthProvider>();

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          const ListTile(
            leading: Icon(Icons.info_outline),
            title: Text('About Lyrify'),
            subtitle: Text('Offline MP3 pipeline + required auth'),
          ),
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: const Text('Signed in as'),
            subtitle: Text(auth.email ?? 'Account'),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            subtitle: const Text('Return to the sign-in screen'),
            enabled: !auth.isBusy,
            onTap: () => _signOut(context),
          ),
          const Divider(height: 32),
          ListTile(
            leading: const Icon(Icons.storage_outlined),
            title: const Text('Offline storage'),
            subtitle: Text(_storageSubtitle(downloads)),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('Clear downloads'),
            subtitle: const Text('Remove all offline MP3 and MP4 files'),
            enabled: downloads.downloads.isNotEmpty,
            onTap: () => _clearDownloads(context),
          ),
        ],
      ),
    );
  }
}
