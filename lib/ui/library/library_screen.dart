import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

class LibraryScreen extends StatelessWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 24),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                'Library',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            const SizedBox(height: 16),
            _LibraryTile(
              icon: Icons.favorite_outline,
              title: 'Favorites',
              subtitle: 'Songs you love',
              onTap: () => context.push('/library/favorites'),
            ),
            _LibraryTile(
              icon: Icons.queue_music_outlined,
              title: 'Playlists',
              subtitle: 'Your custom collections',
              onTap: () => context.push('/library/playlists'),
            ),
            _LibraryTile(
              icon: Icons.history,
              title: 'Recently Played',
              subtitle: 'Pick up where you left off',
              onTap: () => context.push('/library/recent'),
            ),
            const SizedBox(height: 8),
            const Divider(height: 32),
            _LibraryTile(
              icon: Icons.settings_outlined,
              title: 'Settings',
              subtitle: 'Account, storage, and preferences',
              onTap: () => context.push('/settings'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LibraryTile extends StatelessWidget {
  const _LibraryTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      ),
    );
  }
}
