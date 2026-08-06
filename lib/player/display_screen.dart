import 'dart:async';
import 'dart:io';

import 'package:beadline/player/player_engine.dart' show PlayerEngine;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart' hide PlayerState;
import 'package:media_kit_video/media_kit_video.dart';

import '../i18n/translations.g.dart';
import '../models/lyrics_extensions.dart';
import '../models/source.dart';
import '../models/source_origin.dart';
import '../sharing/room_view_model.dart';
import '../src/rust/api/cast_api.dart';
import '../src/rust/api/sharing_api.dart';
import 'cast_view_model.dart';
import 'lyrics_widgets.dart' show RollingLyricsWidget, ScreenLyricsWidget;
import 'player_view_model.dart';

/// Display screen widget for video/image rendering.
///
/// Uses the shared media_kit [Player] owned by [PlayerEngine]
/// (exposed via [PlayerNotifier.videoNativePlayer]) so that
/// volume / mute routing from PlayerEngine affects rendered video.
class DisplayScreen extends StatefulWidget {
  const DisplayScreen({
    super.key,
    required this.viewModel,
    required this.notifier,
    this.lyrics,
    this.lyricsMode = LyricsMode.off,
    this.displayMode = DisplayMode.enabled,
    this.enableProgress = false,
    this.countdownDotSize = 20,
    this.countdownThreshold = 5,
    this.countdownDisplaySeconds = 3,
    this.nextLyricPreviewThreshold = 10,
    this.lyricFadeDelay = 3,
    this.isFullscreen = false,
    this.onToggleFullscreen,
  });

  final PlayerState viewModel;
  final PlayerNotifier notifier;
  final LyricsDocument? lyrics;
  final LyricsMode lyricsMode;
  final DisplayMode displayMode;
  final bool enableProgress;
  final double countdownDotSize;
  final int countdownThreshold;
  final int countdownDisplaySeconds;
  final int nextLyricPreviewThreshold;
  final int lyricFadeDelay;
  final bool isFullscreen;
  final VoidCallback? onToggleFullscreen;

  @override
  State<DisplayScreen> createState() => _DisplayScreenState();
}

class _DisplayScreenState extends State<DisplayScreen> {
  VideoController? _videoController;

  @override
  void initState() {
    super.initState();

    // Display mode is managed through settings/room layer.

    _ensureVideoController();
  }

  @override
  void didUpdateWidget(DisplayScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Recreate the video controller whenever the configuration that governs
    // whether the [Video] widget is actually mounted in the tree changes
    // (display mode, native player identity, or active video source id).
    // Keeping a stale controller around after the [Video] widget has been
    // unmounted leaves a render surface that media_kit has torn down, which
    // manifests as a black screen when the user switches back from image-only
    // mode to enabled mode.
    if (_videoController != null &&
        (widget.displayMode != oldWidget.displayMode ||
            !identical(
              widget.notifier.videoNativePlayer,
              oldWidget.notifier.videoNativePlayer,
            ) ||
            _videoSourceId(widget) != _videoSourceId(oldWidget))) {
      _videoController = null;
    }
    _ensureVideoController();
  }

  /// The id of the currently active video display source (if any).
  /// Used to detect that the underlying video has been swapped, in which
  /// case the [VideoController] must be rebuilt.
  static String? _videoSourceId(DisplayScreen w) {
    final src = w.viewModel.activeDisplaySource;
    return src is DisplaySource && src.displayType == DisplayType.video
        ? src.id
        : null;
  }

  /// Whether the [Video] widget will actually be rendered in the current
  /// build, i.e. we are in [DisplayMode.enabled] (not image-only/disabled/
  /// hidden) and the active source is a video source.
  bool _shouldRenderVideo() {
    if (widget.displayMode != DisplayMode.enabled) return false;
    final src = widget.viewModel.activeDisplaySource;
    return src is DisplaySource && src.displayType == DisplayType.video;
  }

  /// Ensure the video controller exists and matches the current render
  /// configuration. Uses the shared Player from PlayerEngine.
  void _ensureVideoController() {
    final shouldRender = _shouldRenderVideo();
    if (!shouldRender) {
      // The [Video] widget is not going to be mounted; drop any stale
      // controller so the next time we do render it we get a fresh surface.
      if (_videoController != null) {
        _videoController = null;
        if (mounted) setState(() {});
      }
      return;
    }
    final nativePlayer = widget.notifier.videoNativePlayer;
    if (nativePlayer == null) return;
    if (_videoController != null) return;

    _videoController = VideoController(nativePlayer);

    // media_kit only routes frames to a video output that was registered
    // when the media was opened. If this controller is attached AFTER the
    // media was already opened (app-launch restore that completed before
    // this widget built, or switching back from image-only mode), no frames
    // reach the texture and the screen stays black. Re-open the media so
    // it renders into the fresh controller. The engine no-ops if no media
    // is open yet.
    unawaited(widget.notifier.refreshDisplaySurface());

    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeSource = widget.viewModel.activeDisplaySource;

    return Card(
      margin: widget.isFullscreen ? EdgeInsets.zero : const EdgeInsets.all(8),
      clipBehavior: Clip.antiAlias,
      child: GestureDetector(
        onDoubleTap: widget.onToggleFullscreen,
        behavior: HitTestBehavior.opaque,
        child: Container(
          color: Colors.black,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildDisplayContent(context, activeSource),

              // During an active cast session the TV renders the lyrics
              // (burned-in karaoke or its text track); the local overlay is
              // suppressed so no stale, frozen line lingers on the phone.
              Consumer(
                builder: (context, ref, _) {
                  final cast = ref.watch(castViewModelProvider);
                  if (cast.isActive) return const SizedBox.shrink();
                  return _buildLyricsOverlay(context);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDisplayContent(BuildContext context, Source? source) {
    if (widget.displayMode == DisplayMode.disabled ||
        widget.displayMode == DisplayMode.hidden) {
      return const SizedBox.shrink();
    }

    if (source == null) {
      return _buildPlaceholder(context);
    }

    if (source is DisplaySource) {
      switch (source.displayType) {
        case DisplayType.video:
          if (widget.displayMode == DisplayMode.imageOnly) {
            return _buildImagePlaceholder(context, source);
          }
          // During an active cast session the TV is the display: the local
          // surface becomes a "casting" placeholder instead of the video.
          // Guests see the same placeholder when the HOST is casting
          // (their local engine stays paused; the status is mirrored via
          // `CastStatusSync` → `RoomState.hostCast*`).
          return Consumer(
            builder: (context, ref, _) {
              final cast = ref.watch(castViewModelProvider);
              if (cast.isActive) {
                return _buildCastPlaceholder(context, cast);
              }
              final room = ref.watch(roomViewModelProvider);
              if (room.hostCastActive) {
                return _buildHostCastingPlaceholder(context, room);
              }
              return _buildVideoPlayer(context, source);
            },
          );

        case DisplayType.image:
          return _buildImageDisplay(context, source);
      }
    }

    return _buildPlaceholder(context);
  }

  Widget _buildImagePlaceholder(BuildContext context, DisplaySource source) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.image,
            size: 64,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 16),
          Text(
            context.t.display.imageOnlyMode,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
            ),
          ),
          if (source.displayName != null) ...[
            const SizedBox(height: 8),
            Text(
              source.displayName!,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.3),
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPlaceholder(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.music_video,
            size: 64,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.3),
          ),
          const SizedBox(height: 16),
          Text(
            context.t.display.noSource,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.5),
            ),
          ),
        ],
      ),
    );
  }

  /// Replaces the local video while a cast session is active: the TV is the
  /// display now, this surface just confirms the hand-off.
  Widget _buildCastPlaceholder(BuildContext context, CastUiState cast) {
    final theme = Theme.of(context);
    final deviceName = cast.deviceName;

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.cast_connected,
            size: 80,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 16),
          Text(
            deviceName != null
                ? '${context.t.cast.casting} · $deviceName'
                : context.t.cast.casting,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _castPhaseLabel(context, cast.phase),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }

  String _castPhaseLabel(BuildContext context, CastPhase phase) {
    switch (phase) {
      case CastPhase.connecting:
        return context.t.cast.connecting;
      case CastPhase.connected:
        return context.t.cast.connected;
      case CastPhase.loading:
        return context.t.cast.loadingMedia;
      case CastPhase.playing:
        return context.t.cast.playing;
      case CastPhase.paused:
        return context.t.cast.paused;
      case CastPhase.buffering:
        return context.t.cast.buffering;
      case CastPhase.error:
        return context.t.cast.error;
      case CastPhase.idle:
        return context.t.cast.idle;
    }
  }

  /// Guest mirror of [_buildCastPlaceholder]: the host's cast session is
  /// active (the wire `CastStatusSync` phase is an opaque camelCase string).
  Widget _buildHostCastingPlaceholder(BuildContext context, RoomState room) {
    final theme = Theme.of(context);
    final deviceName = room.hostCastDeviceName;

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.cast_connected,
            size: 80,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 16),
          Text(
            deviceName != null && deviceName.isNotEmpty
                ? '${context.t.cast.hostCasting} · $deviceName'
                : context.t.cast.hostCasting,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            _hostCastPhaseLabel(context, room.hostCastPhase),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }

  String _hostCastPhaseLabel(BuildContext context, String phase) {
    switch (phase) {
      case 'connecting':
        return context.t.cast.connecting;
      case 'connected':
        return context.t.cast.connected;
      case 'loading':
        return context.t.cast.loadingMedia;
      case 'playing':
        return context.t.cast.playing;
      case 'paused':
        return context.t.cast.paused;
      case 'buffering':
        return context.t.cast.buffering;
      case 'error':
        return context.t.cast.error;
      default:
        return context.t.cast.idle;
    }
  }

  Widget _buildCleanBackground(BuildContext context) {
    final theme = Theme.of(context);

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            theme.colorScheme.surfaceContainerHighest,
            theme.colorScheme.surfaceContainer,
          ],
        ),
      ),
    );
  }

  Widget _buildVideoPlayer(BuildContext context, DisplaySource source) {
    if (_videoController == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(color: Colors.white54),
            const SizedBox(height: 16),
            Text(
              context.t.display.loading.replaceAll(
                '{name}',
                _getSourceName(source),
              ),
              style: const TextStyle(color: Colors.white70),
            ),
          ],
        ),
      );
    }

    return Center(
      child: SizedBox(
        width: MediaQuery.of(context).size.width,
        height: MediaQuery.of(context).size.width * 9.0 / 16.0,
        // Use [Video] widget to display video output.
        child: Video(
          controller: _videoController!,
          controls: (state) => const SizedBox.shrink(),
        ),
      ),
    );
  }

  Widget _buildImageDisplay(BuildContext context, DisplaySource source) {
    final origin = source.origin;

    Widget imageWidget;

    switch (origin) {
      case LocalFileOrigin(path: final path):
        final file = File(path);

        if (file.existsSync()) {
          imageWidget = Image.file(
            file,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => _buildImageError(context, source),
          );
        } else {
          imageWidget = _buildImageError(context, source);
        }

      case UrlOrigin(url: final url):
        imageWidget = Image.network(
          url,
          fit: BoxFit.contain,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;

            return const Center(
              child: CircularProgressIndicator(color: Colors.white54),
            );
          },
          errorBuilder: (_, _, _) => _buildImageError(context, source),
        );

      case ApiOrigin():
        imageWidget = _buildImageError(context, source);

      case RemoteSourceOrigin(proxyUrl: final proxyUrl):
        imageWidget = Image.network(
          proxyUrl,
          fit: BoxFit.contain,
          loadingBuilder: (context, child, progress) {
            if (progress == null) return child;

            return const Center(
              child: CircularProgressIndicator(color: Colors.white54),
            );
          },
          errorBuilder: (_, _, _) => _buildImageError(context, source),
        );
    }

    return Center(child: imageWidget);
  }

  Widget _buildImageError(BuildContext context, DisplaySource source) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.broken_image, size: 64, color: Colors.white54),
          const SizedBox(height: 16),
          Text(
            context.t.display.failedToLoad.replaceAll(
              '{name}',
              _getSourceName(source),
            ),
            style: const TextStyle(color: Colors.white70),
          ),
        ],
      ),
    );
  }

  Widget _buildLyricsOverlay(BuildContext context) {
    if (widget.lyricsMode == LyricsMode.off ||
        widget.lyricsMode == LyricsMode.floating) {
      return const SizedBox.shrink();
    }

    final lyrics = widget.lyrics ?? widget.viewModel.currentLyrics;

    if (lyrics == null || lyrics.isEmpty) {
      return const SizedBox.shrink();
    }

    final audioPosition = widget.viewModel.position;

    final activeHoverSource = widget.viewModel.activeHoverSource;

    final lyricsOffset = (activeHoverSource is HoverSource)
        ? activeHoverSource.offset
        : Duration.zero;

    final lyricsPosition = audioPosition - lyricsOffset;

    if (widget.lyricsMode == LyricsMode.rolling) {
      return Positioned.fill(
        child: IgnorePointer(
          child: RollingLyricsWidget(lyrics: lyrics, position: lyricsPosition),
        ),
      );
    }

    // screen mode
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: IgnorePointer(
        child: ScreenLyricsWidget(
          lyrics: lyrics,
          position: lyricsPosition,
          enableProgress: widget.enableProgress,
          countdownDotSize: widget.countdownDotSize,
          countdownThreshold: widget.countdownThreshold,
          countdownDisplaySeconds: widget.countdownDisplaySeconds,
          nextLyricPreviewThreshold: widget.nextLyricPreviewThreshold,
          lyricFadeDelay: widget.lyricFadeDelay,
        ),
      ),
    );
  }

  String _getSourceName(Source source) {
    final origin = source.origin;

    switch (origin) {
      case LocalFileOrigin(path: final path):
        return path.split('/').last;

      case UrlOrigin(url: final url):
        return Uri.parse(url).pathSegments.lastOrNull ?? 'URL';

      case ApiOrigin(provider: final provider):
        return provider;

      case RemoteSourceOrigin(:final proxyUrl):
        return Uri.parse(proxyUrl).pathSegments.lastOrNull ?? 'Remote';
    }
  }
}
