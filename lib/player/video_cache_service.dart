import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../app/providers.dart';
import '../models/lyric_font.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../models/source_origin.dart';
import '../room/room_state.dart' show getRoomSync;
import '../tags/tag_view_model.dart' show tagViewModelProvider;
import '../src/rust/api/cache_api.dart'
    show cachePreRenderCancel, cachePreRenderSetPaused, cacheRenderPrefix;
import '../src/rust/api/cast_api.dart'
    show CastMedia, LyricStyle, castPipelineHeadroom;
import '../src/rust/api/export_api.dart';
import '../src/rust/api/lyrics_api.dart' show parseLyrics, serializeToBlrc;
import '../src/rust/api/sharing_api.dart' show LyricsMode, RoomSettings;
import 'encoder_preference.dart';
import 'player_view_model.dart' show playerViewModelProvider;

/// Renders a whole song into the video cache without the export UI.
///
/// This is the producer for manual "Cache video" and for the auto-cache that
/// runs after a cast. It reuses the export pipeline, so the cached file is the
/// same artifact an export produces. Only one job runs at a time and it never
/// competes with an export the user started.
class VideoCacheService {
  VideoCacheService(this._ref);

  final Ref _ref;
  bool _running = false;

  /// Render [unit] into the cache. No-op when caching is disabled, the song has
  /// no usable lyrics/source, or another cache/export job is running.
  Future<void> cacheSong(SongUnit unit) async {
    if (_running) return;
    _running = true;
    try {
      final settings = await _ref
          .read(settingsRepositoryProvider)
          .loadSettings();
      if (!settings.videoCacheEnabled) return;

      final displays = unit.sources.displaySources
          .where((source) => _localPath(source) != null)
          .toList()
        ..sort((a, b) => a.priority.compareTo(b.priority));
      if (displays.isEmpty) return;
      final display = _pickDisplay(unit, displays);

      final hover = _pickHover(unit);
      final loaded = await _documentFor(unit, hover);
      if (loaded == null) return;

      final room = getRoomSync().settings;
      if (room.lyricsMode == LyricsMode.off) return;
      final asset = lyricFontAssetFor(
        resolveLyricFontFamily(room.lyricFontFamily),
      );
      if (asset == null) return;
      final data = await rootBundle.load(asset);
      final fontData = data.buffer.asUint8List(
        data.offsetInBytes,
        data.lengthInBytes,
      );

      final audio = _pickAudio(unit);
      final hwEncode = await loadEncoderMode();
      final request = ExportVideoRequest(
        source: _localPath(display)!,
        lyricsBlrc: loaded.$2,
        fontData: fontData,
        style: _style(room),
        enableProgress: room.enableLyricsProgress,
        videoOffsetMs: PlatformInt64Util.from(display.offset.inMilliseconds),
        accompaniment: audio == null ? null : _localPath(audio),
        audioOffsetMs: PlatformInt64Util.from(
          audio == null ? 0 : _offsetOf(audio),
        ),
        lyricOffsetMs: PlatformInt64Util.from(
          hover == null ? 0 : hover.offset.inMilliseconds,
        ),
        hwEncode: hwEncode,
        outPath: _tempPath(),
        height: 0,
        bitrateBps: _bitrateFor(settings.videoCacheMaxHeight),
        startMs: PlatformInt64Util.from(0),
        durationMs: PlatformInt64Util.from(0),
        cache: true,
        preferCache: true,
        cacheTitle: unit.metadata.title,
        cacheSongId: unit.id,
        cacheMaxHeight: settings.videoCacheMaxHeight,
        cacheCodec: settings.videoCacheCodec == 'av1' ? 2 : 1,
      );
      await _run(request);
    } catch (e) {
      debugPrint('[VideoCacheService] cacheSong failed: $e');
    } finally {
      _running = false;
    }
  }

  /// Called when a cast ends: cache the song if auto-cache is enabled and the
  /// song has exactly one local display source (an unambiguous key).
  Future<void> maybeAutoCacheAfterCast(SongUnit unit) async {
    try {
      final settings = await _ref
          .read(settingsRepositoryProvider)
          .loadSettings();
      if (!settings.videoCacheEnabled || !settings.videoCacheAuto) return;
      final local = unit.sources.displaySources
          .where((source) => _localPath(source) != null)
          .length;
      if (local != 1) return;
      await cacheSong(unit);
    } catch (e) {
      debugPrint('[VideoCacheService] auto-cache failed: $e');
    }
  }

  Future<void> _run(ExportVideoRequest request) async {
    try {
      if (await exportIsActive()) {
        debugPrint('[VideoCacheService] an export is already running; skipped');
        return;
      }
      await exportStart(request: request);
      while (true) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        final progress = await exportProgress();
        if (!progress.running) {
          if (progress.error != null) {
            debugPrint(
              '[VideoCacheService] cache render failed: ${progress.error}',
            );
          } else {
            debugPrint(
              '[VideoCacheService] cached ${request.cacheTitle} '
              '(${progress.outPath})',
            );
          }
          return;
        }
      }
    } catch (e) {
      debugPrint('[VideoCacheService] render failed: $e');
    }
  }

  DisplaySource _pickDisplay(SongUnit unit, List<DisplaySource> displays) {
    final preferred = unit.preferences.preferredDisplaySourceId;
    for (final display in displays) {
      if (display.id == preferred) return display;
    }
    return displays.first;
  }

  HoverSource? _pickHover(SongUnit unit) {
    final local = unit.sources.hoverSources
        .where((source) => _localPath(source) != null)
        .toList();
    if (local.isEmpty) return null;
    final preferred = unit.preferences.preferredHoverSourceId;
    for (final hover in local) {
      if (hover.id == preferred) return hover;
    }
    final player = _ref.read(playerViewModelProvider);
    if (player.currentSongUnit?.id == unit.id) {
      final active = player.activeHoverSource;
      for (final hover in local) {
        if (active is HoverSource && hover.id == active.id) return hover;
      }
    }
    return local.first;
  }

  Source? _pickAudio(SongUnit unit) {
    final options = <Source>[
      ...unit.sources.audioSources.where((s) => _localPath(s) != null),
      ...unit.sources.accompanimentSources.where((s) => _localPath(s) != null),
    ];
    if (options.isEmpty) return null;
    final preferred =
        unit.preferences.preferredAudioSourceId ??
        unit.preferences.preferredAccompanimentSourceId;
    for (final source in options) {
      if (source.id == preferred) return source;
    }
    return options.first;
  }

  /// The lyric document and its BLRC text.
  Future<(dynamic, String)?> _documentFor(
    SongUnit unit,
    HoverSource? hover,
  ) async {
    final player = _ref.read(playerViewModelProvider);
    final playing = player.currentSongUnit;
    final active = player.currentLyrics;
    if (playing?.id == unit.id && active != null && active.lines.isNotEmpty) {
      final blrc = await serializeToBlrc(doc: active);
      if (blrc.trim().isNotEmpty) return (active, blrc);
    }
    final path = hover == null ? null : _localPath(hover);
    if (path == null) return null;
    final file = File(path);
    if (!file.existsSync()) return null;
    final content = await file.readAsString();
    final format = hover!.format == LyricsFormat.blrc ? 'blrc' : null;
    final parsed = await parseLyrics(content: content, formatHint: format);
    if (parsed.lines.isEmpty) return null;
    final blrc = await serializeToBlrc(doc: parsed);
    return blrc.trim().isEmpty ? null : (parsed, blrc);
  }

  LyricStyle _style(RoomSettings settings) {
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

  static String _tempPath() {
    final dir = Directory('${Directory.systemTemp.path}/beadline_export');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return '${dir.path}/cache_${DateTime.now().microsecondsSinceEpoch}.mp4';
  }

  static int _bitrateFor(int height) {
    return switch (height) {
      >= 2160 => 28_000_000,
      >= 1440 => 16_000_000,
      >= 1080 => 8_000_000,
      >= 720 => 4_000_000,
      _ => 2_000_000,
    };
  }

  static int _offsetOf(Source source) => switch (source) {
    AudioSource s => s.offset.inMilliseconds,
    AccompanimentSource s => s.offset.inMilliseconds,
    _ => 0,
  };

  static String? _localPath(Source source) {
    final origin = source.origin;
    if (origin is LocalFileOrigin) return origin.path;
    return null;
  }

  // -------------------------------------------------------------------------
  // Look-ahead prefix scheduler (same-channel warm start)
  // -------------------------------------------------------------------------

  Timer? _preRenderTimer;
  bool _preRendering = false;
  bool _lookAheadActive = false;
  final Set<String> _preRenderAttempted = {};

  /// Start watching the cast + queue. Called when a cast session begins.
  void startLookAhead() {
    if (_lookAheadActive) return;
    _lookAheadActive = true;
    _preRendering = false;
    _preRenderAttempted.clear();
    _preRenderTimer?.cancel();
    _preRenderTimer = Timer.periodic(
      const Duration(milliseconds: 400),
      (_) => unawaited(_lookAheadTick()),
    );
  }

  /// Stop the scheduler and cancel any prefix render in flight.
  void stopLookAhead() {
    _lookAheadActive = false;
    _preRenderTimer?.cancel();
    _preRenderTimer = null;
    _preRendering = false;
    _preRenderAttempted.clear();
    unawaited(cachePreRenderCancel());
  }

  Future<void> _lookAheadTick() async {
    if (!_lookAheadActive) return;
    try {
      final settings = await _ref
          .read(settingsRepositoryProvider)
          .loadSettings();
      final count = settings.videoCachePreRenderNextCount;
      if (!settings.videoCacheEnabled || count <= 0) return;

      final headroom = await castPipelineHeadroom();
      final ok = headroom.active &&
          !headroom.paused &&
          !headroom.done &&
          headroom.leadMs.toInt() >= 3000 &&
          headroom.height > 0;
      if (_preRendering) {
        // The live cast needs the CPU: freeze the background renderer.
        await cachePreRenderSetPaused(paused: !ok);
        return;
      }
      if (!ok) return;

      final queue = _ref.read(tagViewModelProvider);
      final songs = queue.currentQueueSongs;
      final index = queue.cachedCurrentIndex;
      if (index < 0 || songs.isEmpty) return;

      for (final unit in songs.skip(index + 1).take(count)) {
        if (_preRenderAttempted.contains(unit.id)) continue;
        final localDisplays = unit.sources.displaySources
            .where((source) => _localPath(source) != null)
            .length;
        // Only an unambiguous single-source song is pre-rendered.
        if (localDisplays != 1) continue;
        _preRenderAttempted.add(unit.id);
        // Mark before the awaits below so a second tick cannot start a
        // concurrent render while this one is still building its inputs.
        _preRendering = true;
        final media = await _buildCastMedia(unit);
        if (!_lookAheadActive) {
          _preRendering = false;
          return;
        }
        if (media == null) {
          _preRendering = false;
          continue;
        }
        final started = DateTime.now();
        final stored = await cacheRenderPrefix(
          media: media,
          height: headroom.height,
          seconds: settings.videoCachePreRenderPrefixSeconds,
        );
        _preRendering = false;
        debugPrint(
          '[VideoCacheService] prefix ${stored ? 'stored' : 'skipped'} for '
          '${unit.metadata.title} (${DateTime.now().difference(started).inSeconds}s)',
        );
        // Only one prefix per headroom window; the next tick picks the next
        // song if the cast still has room.
        break;
      }
    } catch (e) {
      _preRendering = false;
      debugPrint('[VideoCacheService] look-ahead failed: $e');
    }
  }

  Future<CastMedia?> _buildCastMedia(SongUnit unit) async {
    final displays = unit.sources.displaySources
        .where((source) => _localPath(source) != null)
        .toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    if (displays.isEmpty) return null;
    final display = _pickDisplay(unit, displays);
    final hover = _pickHover(unit);
    final loaded = await _documentFor(unit, hover);
    if (loaded == null) return null;
    final room = getRoomSync().settings;
    if (room.lyricsMode == LyricsMode.off) return null;
    final asset = lyricFontAssetFor(
      resolveLyricFontFamily(room.lyricFontFamily),
    );
    if (asset == null) return null;
    final data = await rootBundle.load(asset);
    final fontData = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final audio = _pickAudio(unit);
    return CastMedia(
      kind: 'local',
      pathOrUrl: _localPath(display)!,
      title: unit.metadata.title,
      durationMs: PlatformInt64Util.from(unit.metadata.duration.inMilliseconds),
      videoOffsetMs: PlatformInt64Util.from(display.offset.inMilliseconds),
      audioPathOrUrl: audio == null ? null : _localPath(audio),
      lyricsBlrc: loaded.$2,
      style: _style(room),
      fontData: fontData,
      mediaId: unit.id,
      smoothSourceSwitch: false,
      smoothSongSwitch: false,
      audioOffsetMs: PlatformInt64Util.from(
        audio == null ? 0 : _offsetOf(audio),
      ),
      lyricOffsetMs: PlatformInt64Util.from(
        hover == null ? 0 : hover.offset.inMilliseconds,
      ),
      hwEncode: await loadEncoderMode(),
    );
  }
}

final videoCacheServiceProvider = Provider<VideoCacheService>(
  (ref) => VideoCacheService(ref),
);
