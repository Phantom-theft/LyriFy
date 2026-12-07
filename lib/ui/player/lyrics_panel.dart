import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/models/lyrics.dart';
import '../../lyrics/active_lyric_index.dart';
import '../../providers/lyrics_provider.dart';

/// Player lyrics section: plain text or synced highlighting + auto-scroll.
///
/// Listens to [positionStream] in isolation so position ticks do not rebuild
/// the rest of [PlayerScreen].
class LyricsPanel extends StatefulWidget {
  const LyricsPanel({
    super.key,
    required this.status,
    this.document,
    this.errorMessage,
    this.positionStream,
    this.initialPosition = Duration.zero,
    this.onRetry,
    this.timingOffsetMs = kDefaultLyricsTimingOffsetMs,
  });

  final LyricsLoadStatus status;
  final LyricsDocument? document;
  final String? errorMessage;
  final Stream<Duration>? positionStream;
  final Duration initialPosition;
  final VoidCallback? onRetry;
  final int timingOffsetMs;

  @override
  State<LyricsPanel> createState() => _LyricsPanelState();
}

class _LyricsPanelState extends State<LyricsPanel> {
  final ScrollController _scrollController = ScrollController();
  StreamSubscription<Duration>? _positionSub;

  int? _activeIndex;
  Duration _position = Duration.zero;
  bool _userScrolling = false;
  Timer? _userScrollCooldown;
  String? _boundMediaId;

  static const _manualScrollPause = Duration(seconds: 3);

  @override
  void initState() {
    super.initState();
    _position = widget.initialPosition;
    _bindPositionStream(widget.positionStream);
    _recomputeActive(forceScroll: false);
  }

  @override
  void didUpdateWidget(covariant LyricsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);

    final mediaChanged =
        oldWidget.document?.mediaId != widget.document?.mediaId ||
            oldWidget.status != widget.status;

    if (oldWidget.positionStream != widget.positionStream) {
      _bindPositionStream(widget.positionStream);
    }

    if (mediaChanged) {
      _activeIndex = null;
      _userScrolling = false;
      _userScrollCooldown?.cancel();
      _boundMediaId = widget.document?.mediaId;
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
      _recomputeActive(forceScroll: false);
    } else if (oldWidget.document?.syncedLines.length !=
            widget.document?.syncedLines.length ||
        oldWidget.timingOffsetMs != widget.timingOffsetMs) {
      _recomputeActive(forceScroll: false);
    }
  }

  void _bindPositionStream(Stream<Duration>? stream) {
    _positionSub?.cancel();
    _positionSub = null;
    if (stream == null) return;
    _positionSub = stream.listen((position) {
      if (!mounted) return;
      _position = position;
      _recomputeActive(forceScroll: true);
    });
  }

  void _recomputeActive({required bool forceScroll}) {
    final doc = widget.document;
    if (widget.status != LyricsLoadStatus.ready ||
        doc == null ||
        !doc.hasSyncedLines) {
      if (_activeIndex != null) {
        setState(() => _activeIndex = null);
      }
      return;
    }

    final next = activeLyricIndex(
      doc.syncedLines,
      _position.inMilliseconds,
      offsetMs: widget.timingOffsetMs,
    );
    if (next == _activeIndex) return;

    setState(() => _activeIndex = next);
    // Never fight manual scroll; only auto-scroll when index changes and idle.
    if (forceScroll && next != null && !_userScrolling) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _userScrolling) return;
        _scrollToIndex(next);
      });
    }
  }

  void _scrollToIndex(int index) {
    if (!_scrollController.hasClients) return;
    final keyContext = _lineKey(index).currentContext;
    if (keyContext == null) return;
    Scrollable.ensureVisible(
      keyContext,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      alignment: 0.35,
    );
  }

  final Map<int, GlobalKey> _lineKeys = {};

  GlobalKey _lineKey(int index) =>
      _lineKeys.putIfAbsent(index, GlobalKey.new);

  void _onScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _userScrolling = true;
      _userScrollCooldown?.cancel();
    } else if (notification is ScrollEndNotification) {
      _userScrollCooldown?.cancel();
      _userScrollCooldown = Timer(_manualScrollPause, () {
        if (!mounted) return;
        _userScrolling = false;
        // Resume gently once — only if there is an active line.
        final index = _activeIndex;
        if (index != null) {
          _scrollToIndex(index);
        }
      });
    }
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _userScrollCooldown?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  String get _headerLabel {
    if (widget.status == LyricsLoadStatus.ready &&
        widget.document != null &&
        widget.document!.hasSyncedLines) {
      return 'Synced lyrics';
    }
    return 'Lyrics';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
          child: Text(
            _headerLabel,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
        Expanded(child: _buildBody(context)),
      ],
    );
  }

  Widget _buildBody(BuildContext context) {
    switch (widget.status) {
      case LyricsLoadStatus.idle:
      case LyricsLoadStatus.loading:
        return Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 28,
                height: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'Fetching lyrics…',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context)
                          .colorScheme
                          .onSurface
                          .withValues(alpha: 0.7),
                    ),
              ),
            ],
          ),
        );
      case LyricsLoadStatus.empty:
        return const _LyricsMessage(
          icon: Icons.lyrics_outlined,
          message: 'Lyrics not available for this track',
          detail: 'Try another song, or play one with published lyrics.',
        );
      case LyricsLoadStatus.error:
        return _LyricsMessage(
          icon: Icons.error_outline,
          message: 'Couldn’t load lyrics',
          detail: widget.errorMessage ?? 'Check your connection and try again.',
          actionLabel: widget.onRetry != null ? 'Retry' : null,
          onAction: widget.onRetry,
        );
      case LyricsLoadStatus.ready:
        final doc = widget.document;
        if (doc == null || doc.isEmpty) {
          return const _LyricsMessage(
            icon: Icons.lyrics_outlined,
            message: 'Lyrics not available for this track',
          );
        }
        if (doc.hasSyncedLines) {
          return _buildSynced(context, doc);
        }
        return _buildPlain(context, doc);
    }
  }

  Widget _buildPlain(BuildContext context, LyricsDocument doc) {
    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      child: Text(
        doc.plainText,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              height: 1.55,
              color: Theme.of(context)
                  .colorScheme
                  .onSurface
                  .withValues(alpha: 0.85),
            ),
      ),
    );
  }

  Widget _buildSynced(BuildContext context, LyricsDocument doc) {
    final lines = doc.syncedLines;
    if (_boundMediaId != doc.mediaId) {
      _lineKeys.clear();
      _boundMediaId = doc.mediaId;
    }

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        _onScrollNotification(notification);
        return false;
      },
      child: ListView.builder(
        controller: _scrollController,
        physics: const ClampingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
        itemCount: lines.length,
        itemBuilder: (context, index) {
          final line = lines[index];
          final active = index == _activeIndex;
          final style = Theme.of(context).textTheme.titleMedium?.copyWith(
                height: 1.45,
                fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                color: active
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.55),
              );

          return KeyedSubtree(
            key: _lineKey(index),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 180),
                style: style ?? const TextStyle(),
                child: Text(line.text),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LyricsMessage extends StatelessWidget {
  const _LyricsMessage({
    required this.icon,
    required this.message,
    this.detail,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? detail;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final muted =
        Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 36, color: muted),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: Theme.of(context)
                        .colorScheme
                        .onSurface
                        .withValues(alpha: 0.85),
                  ),
            ),
            if (detail != null) ...[
              const SizedBox(height: 8),
              Text(
                detail!,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: muted,
                      height: 1.35,
                    ),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: onAction,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
