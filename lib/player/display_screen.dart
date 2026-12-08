import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beadline/app/providers.dart' show playerEngineProvider;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show PlatformInt64Util;
import 'package:irondash_engine_context/irondash_engine_context.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../i18n/translations.g.dart';
import '../models/lyric_font.dart';
import '../models/lyrics_extensions.dart';
import '../models/source.dart';
import '../models/source_origin.dart';
import '../room/room_state.dart' show getRoomSync;
import '../sharing/room_view_model.dart';
import '../src/rust/api/cast_api.dart';
import '../src/rust/api/lyrics_layer_api.dart';
import '../src/rust/api/sharing_api.dart';
import 'cast_view_model.dart';
import 'player_view_model.dart';

/// The pixel geometry of a lyric layer.
///
/// `width × height` is the texture; `frameHeight` is the height the lyric
/// layout is authored against (the video's pixel height), so the layer is a
/// uniform scale of what a cast burns in.
class _LayerGeometry {
  const _LayerGeometry(this.width, this.height, this.frameHeight);

  final int width;
  final int height;
  final int frameHeight;

  bool get valid => width > 0 && height > 0;

  @override
  bool operator ==(Object other) =>
      other is _LayerGeometry &&
      other.width == width &&
      other.height == height &&
      other.frameHeight == frameHeight;

  @override
  int get hashCode => Object.hash(width, height, frameHeight);
}

/// Display screen widget for video/image rendering.
///
/// The picture is mpv's (hardware decode, its own clock); the lyric layer is
/// the Rust renderer's, overlaid as a premultiplied transparent texture. Both
/// use the same document, font and style a cast burns in.
class DisplayScreen extends StatefulWidget {
  const DisplayScreen({
    super.key,
    required this.viewModel,
    required this.notifier,
    this.lyrics,
    this.displayMode = DisplayMode.enabled,
    this.isFullscreen = false,
    this.onToggleFullscreen,
  });

  final PlayerState viewModel;
  final PlayerNotifier notifier;
  final LyricsDocument? lyrics;
  final DisplayMode displayMode;
  final bool isFullscreen;
  final VoidCallback? onToggleFullscreen;

  @override
  State<DisplayScreen> createState() => _DisplayScreenState();
}

class _DisplayScreenState extends State<DisplayScreen> {
  VideoController? _videoController;

  LyricsLayerSession? _layer;
  int? _layerTextureId;
  LyricsDocument? _layerDoc;
  LyricStyle? _layerStyle;
  String? _layerFontFamily;
  int _layerWidth = 0;
  int _layerHeight = 0;
  int _layerFrameHeight = 0;
  bool _startingLayer = false;
  bool _layerScheduled = false;
  Timer? _resizeDebounce;
  int _lastClockMs = -1;

  Uint8List? _fontData;
  String? _fontFamily;

  @override
  void initState() {
    super.initState();
    _ensureVideoController();
  }

  @override
  void didUpdateWidget(DisplayScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sourceChanged = _videoSourceId(widget) != _videoSourceId(oldWidget);
    final playerChanged = !identical(
      widget.notifier.videoNativePlayer,
      oldWidget.notifier.videoNativePlayer,
    );
    // Keep the video output across video→video source switches: it is bound
    // to the native player, not the media, and `rect` follows the new video.
    // Recreating it forces a second media open (and a play/pause blink).
    if (widget.displayMode != oldWidget.displayMode ||
        playerChanged ||
        !_shouldRenderVideo()) {
      _videoController = null;
    }
    if (sourceChanged ||
        widget.displayMode != oldWidget.displayMode ||
        playerChanged) {
      _stopLayer();
    }
    _ensureVideoController();

    final session = _layer;
    if (session == null) return;

    // Lyrics arrive after the source (restored playback), or a new document.
    final lyrics = widget.lyrics ?? widget.viewModel.currentLyrics;
    if (!identical(lyrics, _layerDoc)) {
      _layerDoc = lyrics;
      lyricsLayerSetDocument(session: session, doc: lyrics);
      _lastClockMs = -1;
    }

    // A face change is a rebuild: the renderer parses the font per session.
    final family = resolveLyricFontFamily(
      getRoomSync().settings.lyricFontFamily,
    );
    if (family != _layerFontFamily) {
      _stopLayer(); // the build restarts it with the new face
      return;
    }

    final style = _currentStyle();
    if (style != _layerStyle) {
      _layerStyle = style;
      lyricsLayerSetStyle(session: session, style: style);
      _lastClockMs = -1;
    }

    _syncClock();
  }

  /// The id of the currently active video display source (if any).
  static String? _videoSourceId(DisplayScreen w) {
    final src = w.viewModel.activeDisplaySource;
    return src is DisplaySource && src.displayType == DisplayType.video
        ? src.id
        : null;
  }

  bool _shouldRenderVideo() {
    if (widget.displayMode != DisplayMode.enabled) return false;
    final src = widget.viewModel.activeDisplaySource;
    return src is DisplaySource && src.displayType == DisplayType.video;
  }

  /// Create the media_kit video output for the current source.
  void _ensureVideoController() {
    if (!_shouldRenderVideo()) {
      if (_videoController != null) {
        _videoController = null;
        if (mounted) setState(() {});
      }
      return;
    }
    final nativePlayer = widget.notifier.videoNativePlayer;
    if (nativePlayer == null || _videoController != null) return;

    _videoController = VideoController(nativePlayer);

    // media_kit only routes frames to a video output registered when the
    // media was opened; re-open at the current position so a restored session
    // or a return from image-only mode gets a picture.
    unawaited(widget.notifier.refreshDisplaySurface());

    if (mounted) setState(() {});
  }

  LyricStyle _currentStyle() {
    final settings = getRoomSync().settings;
    return LyricStyle(
      lyricsMode: settings.lyricsMode.name,
      enableProgress: settings.enableLyricsProgress,
      fadeDelayS: PlatformInt64Util.from(settings.lyricFadeDelay),
      previewThresholdS: PlatformInt64Util.from(
        settings.nextLyricPreviewThreshold,
      ),
      countdownThresholdS: PlatformInt64Util.from(settings.countdownThreshold),
      countdownDisplayS: PlatformInt64Util.from(
        settings.countdownDisplaySeconds,
      ),
      countdownDotSize: settings.countdownDotSize,
    );
  }

  Future<Uint8List> _loadFont(String family) async {
    if (_fontFamily == family && _fontData != null) return _fontData!;
    final asset = lyricFontAssetFor(family);
    final data = asset == null
        ? Uint8List(0)
        : (await rootBundle.load(asset)).buffer.asUint8List();
    _fontFamily = family;
    _fontData = data;
    return data;
  }

  /// Layer geometry for the current display box.
  ///
  /// The layer never exceeds the source's pixel size and never goes below the
  /// widget's physical pixels, so text sharpness tracks the video. Growing the
  /// window re-rasterizes; shrinking keeps the larger texture (downscaling is
  /// crisp). For images and placeholders the whole box is the frame.
  _LayerGeometry _geometryForBox(Size logical, {required bool video}) {
    if (logical.width <= 0 || logical.height <= 0) {
      return const _LayerGeometry(1, 1, 1);
    }
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final boxW = (logical.width * dpr).round().clamp(1, 1 << 16);
    final boxH = (logical.height * dpr).round().clamp(1, 1 << 16);
    if (!video) return _LayerGeometry(boxW, boxH, boxH);

    final params = widget.notifier.videoNativePlayer?.state.videoParams;
    final videoW = params?.dw ?? params?.w ?? boxW;
    final videoH = params?.dh ?? params?.h ?? boxH;
    if (videoW <= 0 || videoH <= 0) {
      return _LayerGeometry(boxW, boxH, boxH);
    }
    final scale = math.min(1.0, math.min(boxW / videoW, boxH / videoH));
    return _LayerGeometry(
      math.max(1, (videoW * scale).round()),
      math.max(1, (videoH * scale).round()),
      videoH,
    );
  }

  void _scheduleLayer(_LayerGeometry geo) {
    if (!geo.valid || _layerScheduled || _startingLayer) return;
    _layerScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _layerScheduled = false;
      if (mounted) _ensureLayer(geo);
    });
  }

  void _ensureLayer(_LayerGeometry geo) {
    if (!mounted || !geo.valid) return;
    if (_layer == null) {
      unawaited(_startLayer(geo));
      return;
    }
    // A larger texture is never worse, so only growing re-rasterizes.
    if (geo.width <= _layerWidth &&
        geo.height <= _layerHeight &&
        geo.frameHeight == _layerFrameHeight) {
      return;
    }
    _resizeDebounce?.cancel();
    _resizeDebounce = Timer(const Duration(milliseconds: 150), () {
      final session = _layer;
      if (session == null || !mounted) return;
      lyricsLayerResize(
        session: session,
        width: geo.width,
        height: geo.height,
        frameHeight: geo.frameHeight,
      );
      setState(() {
        _layerWidth = geo.width;
        _layerHeight = geo.height;
        _layerFrameHeight = geo.frameHeight;
      });
    });
  }

  Future<void> _startLayer(_LayerGeometry geo) async {
    if (_startingLayer || !mounted) return;
    _startingLayer = true;
    try {
      final family = resolveLyricFontFamily(
        getRoomSync().settings.lyricFontFamily,
      );
      final fontData = await _loadFont(family);
      if (!mounted) return;
      final style = _currentStyle();
      final doc = widget.lyrics ?? widget.viewModel.currentLyrics;
      final info = ProviderScope.containerOf(
        context,
        listen: false,
      ).read(playerEngineProvider).currentDisplaySource();
      final handle = await EngineContext.instance.getEngineHandle();
      final session = lyricsLayerStart(
        engineHandle: handle,
        doc: doc,
        fontData: fontData,
        style: style,
        lyricOffsetMs: info?.lyricOffsetMs ?? 0,
        width: geo.width,
        height: geo.height,
        frameHeight: geo.frameHeight,
      );
      if (!mounted) {
        lyricsLayerStop(session: session);
        return;
      }
      setState(() {
        _layer = session;
        _layerTextureId = lyricsLayerTextureId(session: session);
        _layerDoc = doc;
        _layerStyle = style;
        _layerFontFamily = family;
        _layerWidth = geo.width;
        _layerHeight = geo.height;
        _layerFrameHeight = geo.frameHeight;
        _lastClockMs = widget.viewModel.position.inMilliseconds;
      });
      lyricsLayerSetClock(session: session, positionMs: _lastClockMs);
    } catch (e) {
      debugPrint('[display] lyric layer failed: $e');
    } finally {
      _startingLayer = false;
    }
  }

  void _syncClock() {
    final session = _layer;
    if (session == null) return;
    final ms = widget.viewModel.position.inMilliseconds;
    if (ms == _lastClockMs) return;
    _lastClockMs = ms;
    lyricsLayerSetClock(session: session, positionMs: ms);
  }

  void _stopLayer() {
    _resizeDebounce?.cancel();
    final layer = _layer;
    _layer = null;
    _layerTextureId = null;
    _layerDoc = null;
    _layerStyle = null;
    _layerFontFamily = null;
    _layerWidth = 0;
    _layerHeight = 0;
    _layerFrameHeight = 0;
    _lastClockMs = -1;
    if (layer != null) lyricsLayerStop(session: layer);
  }

  @override
  void dispose() {
    _resizeDebounce?.cancel();
    _stopLayer();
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
            children: [_buildDisplayContent(context, activeSource)],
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

  Widget _buildVideoPlayer(BuildContext context, DisplaySource source) {
    final controller = _videoController;
    final hasLyrics =
        (widget.lyrics ?? widget.viewModel.currentLyrics)?.lines.isNotEmpty ??
        false;
    if (controller == null) {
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
      child: ValueListenableBuilder<Rect?>(
        valueListenable: controller.rect,
        builder: (context, rect, _) {
          final aspect = rect != null && rect.height > 0
              ? rect.width / rect.height
              : 16 / 9;
          return AspectRatio(
            aspectRatio: aspect,
            child: LayoutBuilder(
              builder: (context, constraints) {
                _scheduleLayer(
                  _geometryForBox(constraints.biggest, video: true),
                );
                return ValueListenableBuilder(
                  valueListenable: widget.notifier.displayFreezeFrame,
                  builder: (context, freeze, _) => Stack(
                    fit: StackFit.expand,
                    children: [
                      Video(
                        controller: controller,
                        controls: (_) => const SizedBox.shrink(),
                      ),
                      // Only mount the layer when there are lyric lines: an
                      // empty layer has nothing to draw and adds a texture
                      // sample to every frame.
                      if (hasLyrics && _layerTextureId != null)
                        Texture(textureId: _layerTextureId!),
                      if (freeze != null)
                        Positioned.fill(
                          child: RawImage(
                            image: freeze,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.low,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          );
        },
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

    return LayoutBuilder(
      builder: (context, constraints) {
        _scheduleLayer(_geometryForBox(constraints.biggest, video: false));
        return Stack(
          fit: StackFit.expand,
          children: [
            Center(child: imageWidget),
            if (_layerTextureId != null) Texture(textureId: _layerTextureId!),
          ],
        );
      },
    );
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
