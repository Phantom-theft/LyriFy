import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../data/models/song.dart';
import '../providers/auth_provider.dart';
import '../ui/auth/auth_screen.dart';
import '../ui/downloads/downloads_screen.dart';
import '../ui/home/home_screen.dart';
import '../ui/library/library_placeholder_screen.dart';
import '../ui/library/library_screen.dart';
import '../ui/player/full_lyrics_screen.dart';
import '../ui/player/offline_playback.dart';
import '../ui/player/player_screen.dart';
import '../ui/search/search_screen.dart';
import '../ui/settings/settings_screen.dart';
import '../ui/shell/main_shell.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

GoRouter createRouter(AuthProvider auth) {
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/auth',
    refreshListenable: auth,
    redirect: (context, state) {
      // Wait until auth has finished the first session check.
      if (!auth.isReady) return null;

      final onAuth = state.matchedLocation == '/auth';
      final signedIn = auth.isAuthenticated;

      if (!signedIn && !onAuth) return '/auth';
      if (signedIn && onAuth) return '/home';
      return null;
    },
    routes: [
      GoRoute(
        path: '/auth',
        builder: (context, state) => const AuthScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return MainShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/search',
                builder: (context, state) => const SearchScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/downloads',
                builder: (context, state) => const DownloadsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/library',
                builder: (context, state) => const LibraryScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/player/:songId',
        // IMPORTANT: go_router's default pageKey is the path *pattern*
        // (`/player/:songId`), so A→B replace would reuse one PlayerScreen
        // State and preserve scroll/recs. Key pages by the concrete song id.
        pageBuilder: (context, state) {
          final songId = state.pathParameters['songId']!;
          final extra = state.extra;
          // NoTransitionPage avoids keeping the previous player page visible
          // during a Material transition (which reused scroll/recs).
          return NoTransitionPage<void>(
            key: ValueKey<String>('player-$songId'),
            name: '/player/$songId',
            child: PlayerScreen(
              songId: songId,
              initialSong: extra is Song
                  ? extra
                  : extra is OfflinePlayback
                      ? extra.toSong()
                      : null,
              offlinePlayback: extra is OfflinePlayback ? extra : null,
            ),
          );
        },
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/lyrics',
        builder: (context, state) => const FullLyricsScreen(),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/library/favorites',
        builder: (context, state) => const LibraryPlaceholderScreen(
          title: 'Favorites',
          icon: Icons.favorite_outline,
          message: 'Favorite songs will appear here in Phase 4.',
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/library/playlists',
        builder: (context, state) => const LibraryPlaceholderScreen(
          title: 'Playlists',
          icon: Icons.queue_music_outlined,
          message: 'Playlists will appear here in Phase 4.',
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/library/recent',
        builder: (context, state) => const LibraryPlaceholderScreen(
          title: 'Recently Played',
          icon: Icons.history,
          message: 'Full recently played history arrives in Phase 4.',
        ),
      ),
      GoRoute(
        parentNavigatorKey: rootNavigatorKey,
        path: '/settings',
        builder: (context, state) => const SettingsScreen(),
      ),
    ],
  );
}
