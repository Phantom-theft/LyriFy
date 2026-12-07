import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/router.dart';
import 'core/theme.dart';
import 'providers/auth_provider.dart';
import 'providers/catalog_provider.dart';
import 'providers/download_provider.dart';
import 'providers/lyrics_provider.dart';
import 'providers/playback_controller.dart';
import 'ui/widgets/no_overscroll_scroll_behavior.dart';

class LyrifyApp extends StatefulWidget {
  const LyrifyApp({
    super.key,
    this._downloadProvider,
    this._authProvider,
    this._catalogProvider,
    this._lyricsProvider,
    this._playbackController,
  });

  final DownloadProvider? _downloadProvider;
  final AuthProvider? _authProvider;
  final CatalogProvider? _catalogProvider;
  final LyricsProvider? _lyricsProvider;
  final PlaybackController? _playbackController;

  @override
  State<LyrifyApp> createState() => _LyrifyAppState();
}

class _LyrifyAppState extends State<LyrifyApp> {
  late final AuthProvider _auth;
  late final DownloadProvider _downloads;
  late final CatalogProvider _catalog;
  late final LyricsProvider _lyrics;
  late final PlaybackController _playback;
  late final RouterConfig<Object> _router;
  late final bool _ownsPlayback;

  @override
  void initState() {
    super.initState();
    _auth = widget._authProvider ?? AuthProvider();
    _catalog = widget._catalogProvider ??
        CatalogProvider(
          accessTokenProvider: () async => _auth.accessToken,
        );
    _downloads = widget._downloadProvider ??
        DownloadProvider(mediaRepository: _catalog.mediaRepository);
    _lyrics = widget._lyricsProvider ?? LyricsProvider();
    _ownsPlayback = widget._playbackController == null;
    _playback = widget._playbackController ?? PlaybackController();
    _router = createRouter(_auth);
    _auth.init();
    _downloads.init();
    _catalog.init();
  }

  @override
  void dispose() {
    if (_ownsPlayback) {
      _playback.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _catalog),
        ChangeNotifierProvider.value(value: _downloads),
        ChangeNotifierProvider.value(value: _auth),
        ChangeNotifierProvider.value(value: _lyrics),
        ChangeNotifierProvider.value(value: _playback),
      ],
      child: MaterialApp.router(
        title: 'Lyrify',
        debugShowCheckedModeBanner: false,
        theme: buildLyrifyTheme(),
        scrollBehavior: const NoOverscrollScrollBehavior(),
        routerConfig: _router,
      ),
    );
  }
}
