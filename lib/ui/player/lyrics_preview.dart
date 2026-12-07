import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/models/lyrics.dart';
import '../../lyrics/active_lyric_index.dart';
import '../../providers/lyrics_provider.dart';

/// Compact lyrics section under player controls + "Show Lyrics" CTA.
class LyricsPreview extends StatefulWidget {
  const LyricsPreview({
    super.key,
    required this.status,
    this.document,
    this.errorMessage,
    this.positionStream,
    this.initialPosition = Duration.zero,
    this.onRetry,
    this.onShowLyrics,
    this.timingOffsetMs = kDefaultLyricsTimingOffsetMs,
  });

  final LyricsLoadStatus status;
  final LyricsDocument? document;
  final String? errorMessage;
  final Stream<Duration>? positionStream;
  final Duration initialPosition;
  final VoidCallback? onRetry;
  final VoidCallback? onShowLyrics;
  final int timingOffsetMs;

  @override
  State<LyricsPreview> createState() => _LyricsPreviewState();
}

class _LyricsPreviewState extends State<LyricsPreview> {
  StreamSubscription<Duration>? _positionSub;
  Duration _position = Duration.zero;
  int? _activeIndex;

  @override
  void initState() {
    super.initState();
    _position = widget.initialPosition;
    _bind(widget.positionStream);
    _recompute();
  }

  @override
  void didUpdateWidget(covariant LyricsPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.positionStream != widget.positionStream) {
      _bind(widget.positionStream);
    }
    if (oldWidget.document?.mediaId != widget.document?.mediaId ||
        oldWidget.status != widget.status ||
        oldWidget.timingOffsetMs != widget.timingOffsetMs) {
      _activeIndex = null;
      _recompute();
    }
  }

  void _bind(Stream<Duration>? stream) {
    _positionSub?.cancel();
    _positionSub = null;
    if (stream == null) return;
    _positionSub = stream.listen((position) {
      if (!mounted) return;
      _position = position;
      _recompute();
    });
  }

  void _recompute() {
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
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.55);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Lyrics',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          _buildPreviewBody(theme, muted),
          if (widget.onShowLyrics != null &&
              widget.status != LyricsLoadStatus.loading &&
              widget.status != LyricsLoadStatus.idle) ...[
            const SizedBox(height: 16),
            FilledButton.tonal(
              onPressed: widget.onShowLyrics,
              child: const Text('Show Lyrics'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPreviewBody(ThemeData theme, Color muted) {
    switch (widget.status) {
      case LyricsLoadStatus.idle:
      case LyricsLoadStatus.loading:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                'Fetching lyrics…',
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
            ],
          ),
        );
      case LyricsLoadStatus.empty:
        return Text(
          'Lyrics unavailable',
          style: theme.textTheme.bodyLarge?.copyWith(color: muted),
        );
      case LyricsLoadStatus.error:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Lyrics unavailable',
              style: theme.textTheme.bodyLarge?.copyWith(color: muted),
            ),
            if (widget.onRetry != null) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: widget.onRetry,
                child: const Text('Retry'),
              ),
            ],
          ],
        );
      case LyricsLoadStatus.ready:
        final doc = widget.document;
        if (doc == null || doc.isEmpty) {
          return Text(
            'Lyrics unavailable',
            style: theme.textTheme.bodyLarge?.copyWith(color: muted),
          );
        }
        if (doc.hasSyncedLines) {
          return _buildSyncedPreview(theme, muted, doc);
        }
        return _buildPlainPreview(theme, muted, doc);
    }
  }

  Widget _buildSyncedPreview(
    ThemeData theme,
    Color muted,
    LyricsDocument doc,
  ) {
    final lines = doc.syncedLines;
    final active = _activeIndex;
    final start = active == null ? 0 : (active - 1).clamp(0, lines.length - 1);
    final end = (start + 3).clamp(0, lines.length);
    final slice = lines.sublist(start, end);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < slice.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              slice[i].text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                height: 1.35,
                fontWeight: (start + i) == active
                    ? FontWeight.w700
                    : FontWeight.w400,
                color: (start + i) == active
                    ? theme.colorScheme.primary
                    : muted,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPlainPreview(
    ThemeData theme,
    Color muted,
    LyricsDocument doc,
  ) {
    final text = doc.plainText.trim();
    final preview = text.length <= 220 ? text : '${text.substring(0, 220)}…';
    return Text(
      preview,
      maxLines: 6,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodyLarge?.copyWith(
        height: 1.45,
        color: theme.colorScheme.onSurface.withValues(alpha: 0.85),
      ),
    );
  }
}
