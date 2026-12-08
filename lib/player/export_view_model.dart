import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';

import '../app/providers.dart';
import '../i18n/translations.g.dart';
import '../models/lyric_font.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../models/source_origin.dart';
import '../room/room_state.dart' show getRoomSync;
import '../src/rust/api/cast_api.dart'
    show CastMedia, LyricStyle, previewStart, previewStop;
import '../src/rust/api/export_api.dart';
import '../src/rust/api/lyrics_api.dart' show parseLyrics, serializeToBlrc;
import '../src/rust/third_party/beadline_lyrics/model.dart' show LyricsDocument;
import '../src/rust/api/sharing_api.dart' show LyricsMode;
import 'encoder_preference.dart';
import 'player_view_model.dart' show playerViewModelProvider;

/// State of the export editor.
class ExportUiState {
  const ExportUiState({
    this.sourcePath,
    this.unavailableReason,
    this.displayOptions = const [],
    this.displaySourceId,
    this.audioOptions = const [],
    this.audioSourceId,
    this.hoverOptions = const [],
    this.hoverSourceId,
    this.height,
    this.bitrateBps = 8_000_000,
    this.hwEncode = 0,
    this.previewLyrics,
    this.videoOffsetMs = 0,
    this.lyricOffsetMs = 0,
    this.previewAudioPath,
    this.audioOffsetMs = 0,
    this.previewUrl,
    this.previewStartMs = 0,
    this.durationMs = 0,
    this.previewSession = 0,
    this.renderingPreview = false,
    this.previewPath,
    this.previewError,
    this.exporting = false,
    this.progress = 0,
    this.exportError,
    this.exportedPath,
    this.cacheToVideo = false,
    this.cacheCodec = 'avc',
    this.cacheHit = false,
  });

  /// Local file the export would decode; null until [ExportNotifier.prepare]
  /// has resolved it.
  final String? sourcePath;

  /// Set when export is impossible (no local source, no lyrics, …).
  final String? unavailableReason;

  /// Local display sources of this song.
  final List<DisplaySource> displayOptions;
  final String? displaySourceId;

  /// Local audio choices: the song's audio sources and accompaniments.
  /// `audioSourceId == null` means the video's own track.
  final List<Source> audioOptions;
  final String? audioSourceId;

  /// Lyric sources this song can burn in: local lyric files, plus whichever
  /// source the app already parsed (it need not be reachable from here).
  final List<HoverSource> hoverOptions;
  final String? hoverSourceId;

  /// Encoder choice: 0 = auto, 1 = software, 2 = hardware or fail.
  final int hwEncode;

  /// The document the live preview and the export draw.
  final LyricsDocument? previewLyrics;
  /// Display offset and lyric offset of the current selection, so the preview
  /// can place the overlay exactly where the burn-in will.
  final int videoOffsetMs;
  final int lyricOffsetMs;

  /// The audio the export will mux, as a local path; `null` means the display
  /// source's own track. The live preview plays exactly this.
  final String? previewAudioPath;
  final int audioOffsetMs;

  /// The local HLS stream the page plays: the cast pipeline's own output, so
  /// the preview is the picture that will reach the TV and the file.
  final String? previewUrl;
  final int previewStartMs;
  /// The song's duration — a live playlist has none, so the timeline comes
  /// from the unit.
  final int durationMs;
  /// Bumped on every (re)start so the page re-opens the player even when the
  /// URL shape happens to match.
  final int previewSession;

  /// Output height; null keeps the source height.
  final int? height;
  final int bitrateBps;

  final bool renderingPreview;
  /// Rendered preview clip, played by the page.
  final String? previewPath;
  final String? previewError;

  final bool exporting;
  /// 0..1 while exporting.
  final double progress;
  final String? exportError;
  /// Finished file, ready to save.
  final String? exportedPath;

  /// Store the finished render in the video cache.
  final bool cacheToVideo;
  /// 'avc' (implemented) or 'av1' (disabled seam).
  final String cacheCodec;
  /// The export/widget was served from the cache without rendering.
  final bool cacheHit;

  bool get busy => renderingPreview || exporting;

  ExportUiState copyWith({
    String? sourcePath,
    String? unavailableReason,
    List<DisplaySource>? displayOptions,
    String? displaySourceId,
    List<Source>? audioOptions,
    String? audioSourceId,
    bool clearAudioSource = false,
    List<HoverSource>? hoverOptions,
    String? hoverSourceId,
    bool clearUnavailable = false,
    int? height,
    bool clearHeight = false,
    int? bitrateBps,
    int? hwEncode,
    LyricsDocument? previewLyrics,
    int? videoOffsetMs,
    int? lyricOffsetMs,
    String? previewAudioPath,
    bool clearPreviewAudio = false,
    int? audioOffsetMs,
    String? previewUrl,
    bool clearPreviewUrl = false,
    int? previewStartMs,
    int? durationMs,
    int? previewSession,
    bool? renderingPreview,
    String? previewPath,
    String? previewError,
    bool? exporting,
    double? progress,
    String? exportError,
    String? exportedPath,
    bool? cacheToVideo,
    String? cacheCodec,
    bool? cacheHit,
    bool clearPreviewError = false,
    bool clearExportError = false,
  }) {
    return ExportUiState(
      sourcePath: sourcePath ?? this.sourcePath,
      unavailableReason:
          clearUnavailable ? null : (unavailableReason ?? this.unavailableReason),
      displayOptions: displayOptions ?? this.displayOptions,
      displaySourceId: displaySourceId ?? this.displaySourceId,
      audioOptions: audioOptions ?? this.audioOptions,
      audioSourceId: clearAudioSource ? null : (audioSourceId ?? this.audioSourceId),
      hoverOptions: hoverOptions ?? this.hoverOptions,
      hoverSourceId: hoverSourceId ?? this.hoverSourceId,
      height: clearHeight ? null : (height ?? this.height),
      bitrateBps: bitrateBps ?? this.bitrateBps,
      hwEncode: hwEncode ?? this.hwEncode,
      previewLyrics: previewLyrics ?? this.previewLyrics,
      videoOffsetMs: videoOffsetMs ?? this.videoOffsetMs,
      lyricOffsetMs: lyricOffsetMs ?? this.lyricOffsetMs,
      previewAudioPath: clearPreviewAudio
          ? null
          : (previewAudioPath ?? this.previewAudioPath),
      audioOffsetMs: audioOffsetMs ?? this.audioOffsetMs,
      previewUrl: clearPreviewUrl ? null : (previewUrl ?? this.previewUrl),
      previewStartMs: previewStartMs ?? this.previewStartMs,
      durationMs: durationMs ?? this.durationMs,
      previewSession: previewSession ?? this.previewSession,
      renderingPreview: renderingPreview ?? this.renderingPreview,
      previewPath: previewPath ?? this.previewPath,
      previewError: clearPreviewError ? null : (previewError ?? this.previewError),
      exporting: exporting ?? this.exporting,
      progress: progress ?? this.progress,
      exportError: clearExportError ? null : (exportError ?? this.exportError),
      exportedPath: exportedPath ?? this.exportedPath,
      cacheToVideo: cacheToVideo ?? this.cacheToVideo,
      cacheCodec: cacheCodec ?? this.cacheCodec,
      cacheHit: cacheHit ?? this.cacheHit,
    );
  }
}

/// Builds the export requests and owns the preview/export lifecycle.
///
/// The inputs are the same ones the cast path uses — a local display source,
/// the current lyric document, the bundled face and the room's lyric style —
/// so an exported video is the picture the app draws, not a second
/// interpretation of it. The sources are *this screen's* choice: picking one
/// here never changes what the app is playing.
class ExportNotifier extends Notifier<ExportUiState> {
  Timer? _poll;
  int _nonce = 0;

  // Resolved inputs, kept out of the UI state.
  String? _sourcePath;
  String? _accompanimentPath;
  String? _blrc;
  List<int> _fontData = const [];

  /// The bundled face the burn-in uses — the texture preview must draw with
  /// the same bytes.
  List<int> get fontData => _fontData;
  LyricStyle? _style;
  int _videoOffsetMs = 0;
  int _audioOffsetMs = 0;
  int _durationMs = 0;
  int _lyricOffsetMs = 0;
  String? _activeHoverId;
  bool _isPlayingSong = false;
  int _startMs = 0;
  String _title = 'export';
  String _songId = '';

  @override
  ExportUiState build() {
    ref.onDispose(() {
      _poll?.cancel();
    });
    return const ExportUiState();
  }

  /// Resolve what a song could export. Called when the page opens.
  ///
  /// [unit] is the song the page was opened for; without one the song the
  /// player currently holds is used. Opening the page for a song that is not
  /// playing never touches the player.
  Future<void> prepare({SongUnit? unit}) async {
    final engine = ref.read(playerEngineProvider);
    unit ??= ref.read(playerViewModelProvider).currentSongUnit;
    if (unit == null) {
      state = state.copyWith(unavailableReason: t.export.noLocalSource);
      return;
    }
    final song = unit;
    final encoderMode = await loadEncoderMode();
    final displayOptions = song.sources.displaySources
        .where((s) => _pathOf(s) != null)
        .toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    final audioOptions = <Source>[
      ...song.sources.audioSources.where((s) => _pathOf(s) != null),
      ...song.sources.accompanimentSources.where((s) => _pathOf(s) != null),
    ];

    // The playing song's own choices are the defaults; another song's come
    // from its preferences.
    final playing = ref.read(playerViewModelProvider).currentSongUnit;
    final isPlayingSong = playing?.id == song.id;
    _isPlayingSong = isPlayingSong;
    final info = isPlayingSong ? engine.currentDisplaySource() : null;
    final activeHover =
        isPlayingSong ? engine.currentState.activeHoverSource : null;
    _activeHoverId = activeHover is HoverSource ? activeHover.id : null;
    final preferredHoverId = song.preferences.preferredHoverSourceId;
    final hoverOptions = song.sources.hoverSources
        .where(
          (s) =>
              _pathOf(s) != null ||
              (preferredHoverId != null && preferredHoverId == s.id) ||
              (activeHover is HoverSource && activeHover.id == s.id),
        )
        .toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));

    if (displayOptions.isEmpty) {
      state = state.copyWith(
        displayOptions: displayOptions,
        hoverOptions: hoverOptions,
        unavailableReason: t.export.noLocalSource,
      );
      return;
    }

    final display = displayOptions.firstWhere(
      (s) =>
          _pathOf(s) == info?.pathOrUrl ||
          s.id == song.preferences.preferredDisplaySourceId,
      orElse: () => displayOptions.first,
    );
    final activeAudio = _firstOrNull(
      audioOptions.where(
        (s) =>
            _pathOf(s) == info?.audioPathOrUrl ||
            s.id == song.preferences.preferredAudioSourceId ||
            s.id == song.preferences.preferredAccompanimentSourceId,
      ),
    );
    final hover = hoverOptions.isEmpty
        ? null
        : hoverOptions.firstWhere(
            (s) =>
                (activeHover is HoverSource && activeHover.id == s.id) ||
                s.id == preferredHoverId,
            orElse: () => hoverOptions.first,
          );

    try {
      final settings = getRoomSync().settings;
      final loaded = hover == null ? null : await _docFor(hover);
      final blrc = loaded?.$2;
      final asset = lyricFontAssetFor(
        resolveLyricFontFamily(settings.lyricFontFamily),
      );
      final reason = settings.lyricsMode == LyricsMode.off
          ? t.export.lyricsOff
          : blrc == null
          ? t.export.noLyrics
          : asset == null
          ? t.export.noFont
          : null;
      if (reason != null) {
        state = state.copyWith(
          displayOptions: displayOptions,
          displaySourceId: display.id,
          audioOptions: audioOptions,
          audioSourceId: activeAudio?.id,
          hoverOptions: hoverOptions,
          hoverSourceId: hover?.id,
          unavailableReason: reason,
        );
        return;
      }
      final data = await rootBundle.load(asset!);
      _fontData = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      _blrc = blrc;
      _style = LyricStyle(
        lyricsMode: settings.lyricsMode.name,
        enableProgress: settings.enableLyricsProgress,
        fadeDelayS: settings.lyricFadeDelay,
        previewThresholdS: settings.nextLyricPreviewThreshold,
        countdownThresholdS: settings.countdownThreshold,
        countdownDisplayS: settings.countdownDisplaySeconds,
        countdownDotSize: settings.countdownDotSize,
      );
      _title = song.metadata.title;
      _songId = song.id;
      _durationMs = song.metadata.duration.inMilliseconds;
      _startMs =
          isPlayingSong ? engine.currentState.position.inMilliseconds : 0;
      _applySelection(display, activeAudio);
      _applyHover(hover);
      // "Auto-cache after cast/export": an export of a single-source song is
      // stored in the cache by default when the setting is on. The switch on
      // the page still overrides it.
      final appSettings = await ref
          .read(settingsRepositoryProvider)
          .loadSettings();
      state = ExportUiState(
        sourcePath: _sourcePath,
        cacheToVideo:
            appSettings.videoCacheAuto && displayOptions.length == 1,
        displayOptions: displayOptions,
        displaySourceId: display.id,
        audioOptions: audioOptions,
        audioSourceId: activeAudio?.id,
        hoverOptions: hoverOptions,
        hoverSourceId: hover?.id,
        // A 4K source defaults to 1080p: 4K is still selectable, but an
        // accidental 4K software transcode is not.
        height: state.height ?? 1080,
        bitrateBps: state.bitrateBps,
        hwEncode: encoderMode,
        previewLyrics: loaded?.$1,
        videoOffsetMs: _videoOffsetMs,
        lyricOffsetMs: _lyricOffsetMs,
        previewAudioPath: _accompanimentPath,
        audioOffsetMs: _audioOffsetMs,
        durationMs: _durationMs,
      );
    } catch (e) {
      state = state.copyWith(
        displayOptions: displayOptions,
        displaySourceId: display.id,
        audioOptions: audioOptions,
        hoverOptions: hoverOptions,
        hoverSourceId: hover?.id,
        unavailableReason: t.export.prepareFailed,
      );
    }
  }

  /// The lyric document behind [source], as BLRC.
  ///
  /// The source the app parsed is reused as-is; any other lyric file is read
  /// and parsed here. A source whose bytes are not reachable (a remote one
  /// that is not the active lyric source) has no usable document.
  Future<(LyricsDocument, String)?> _docFor(HoverSource source) async {
    final doc = ref.read(playerViewModelProvider).currentLyrics;
    if (_activeHoverId == source.id && doc != null && doc.lines.isNotEmpty) {
      final blrc = await serializeToBlrc(doc: doc);
      if (blrc.trim().isNotEmpty) return (doc, blrc);
    }
    final path = _pathOf(source);
    if (path == null) return null;
    final file = File(path);
    if (!file.existsSync()) return null;
    final content = await file.readAsString();
    final fmt = source.format == LyricsFormat.blrc ? 'blrc' : null;
    final parsed = await parseLyrics(content: content, formatHint: fmt);
    if (parsed.lines.isEmpty) return null;
    final blrc = await serializeToBlrc(doc: parsed);
    return blrc.trim().isEmpty ? null : (parsed, blrc);
  }

  /// Burn in [source] instead of the one the page opened with.
  Future<void> setHoverSource(String id) async {
    if (state.busy) return;
    final hover = _firstOrNull(state.hoverOptions.where((s) => s.id == id));
    if (hover == null) return;
    if (getRoomSync().settings.lyricsMode == LyricsMode.off) return;
    final loaded = await _docFor(hover);
    if (loaded == null) {
      state = state.copyWith(
        hoverSourceId: id,
        unavailableReason: t.export.noLyrics,
      );
      return;
    }
    _blrc = loaded.$2;
    _applyHover(hover);
    state = state.copyWith(
      hoverSourceId: id,
      previewLyrics: loaded.$1,
      lyricOffsetMs: _lyricOffsetMs,
      clearUnavailable: true,
    );
    _invalidatePreview();
  }

  void setDisplaySource(String id) {
    final display = _firstOrNull(state.displayOptions.where((s) => s.id == id));
    if (display == null) return;
    final audio = _firstOrNull(state.audioOptions.where((s) => s.id == state.audioSourceId));
    _applySelection(display, audio);
    state = state.copyWith(
      displaySourceId: id,
      sourcePath: _sourcePath,
      videoOffsetMs: _videoOffsetMs,
    );
    _invalidatePreview();
  }

  /// `null` restores the video's own audio track.
  void setAudioSource(String? id) {
    final audio =
        id == null ? null : _firstOrNull(state.audioOptions.where((s) => s.id == id));
    final display =
        _firstOrNull(state.displayOptions.where((s) => s.id == state.displaySourceId));
    if (display == null) return;
    _applySelection(display, audio);
    state = state.copyWith(
      audioSourceId: id,
      clearAudioSource: id == null,
      sourcePath: _sourcePath,
      previewAudioPath: _accompanimentPath,
      clearPreviewAudio: _accompanimentPath == null,
      audioOffsetMs: _audioOffsetMs,
    );
    _invalidatePreview();
  }

  void setHeight(int? height) {
    state = state.copyWith(height: height, clearHeight: height == null);
    _invalidatePreview();
  }

  /// Start (or restart) the local preview at [startMs].
  ///
  /// This is the cast pipeline served on 127.0.0.1: same renderer, same
  /// muxed audio, same encoder. Seeking restarts it, which is what a cast
  /// seek does too.
  Future<void> startPreview({int startMs = 0}) async {
    final sourcePath = _sourcePath;
    final style = _style;
    if (sourcePath == null || style == null) return;
    try {
      final url = await previewStart(
        media: CastMedia(
          kind: 'local',
          pathOrUrl: sourcePath,
          title: _title,
          durationMs: PlatformInt64Util.from(_durationMs),
          videoOffsetMs: PlatformInt64Util.from(_videoOffsetMs),
          audioPathOrUrl: _accompanimentPath,
          lyricsBlrc: _blrc,
          style: style,
          fontData: Uint8List.fromList(_fontData),
          mediaId: _title,
          smoothSourceSwitch: false,
          smoothSongSwitch: false,
          audioOffsetMs: PlatformInt64Util.from(_audioOffsetMs),
          lyricOffsetMs: PlatformInt64Util.from(_lyricOffsetMs),
          hwEncode: state.hwEncode,
        ),
        startMs: PlatformInt64Util.from(startMs),
      );
      state = state.copyWith(
        previewUrl: url,
        previewStartMs: startMs,
        durationMs: _durationMs,
        previewSession: state.previewSession + 1,
        clearPreviewError: true,
      );
    } catch (e) {
      state = state.copyWith(previewError: e.toString());
    }
  }

  /// Restart the producer at [ms] — the live playlist has no seek.
  Future<void> seekPreview(int ms) async {
    await startPreview(startMs: ms.clamp(0, _durationMs > 0 ? _durationMs : ms));
  }

  Future<void> stopPreview() async {
    try {
      await previewStop();
    } catch (_) {}
    // Drop the URL so a return to the page can't render a dead stream.
    state = state.copyWith(clearPreviewUrl: true);
  }

  /// Persist the encoder choice; it also applies to casting.
  Future<void> setHwEncode(int mode) async {
    await saveEncoderMode(mode);
    state = state.copyWith(hwEncode: mode);
    _invalidatePreview();
  }

  void setBitrate(int bps) {
    state = state.copyWith(bitrateBps: bps);
    _invalidatePreview();
  }

  void _applySelection(DisplaySource display, Source? audio) {
    _sourcePath = _pathOf(display);
    _accompanimentPath = audio == null ? null : _pathOf(audio);
    _audioOffsetMs = audio == null ? 0 : _offsetOf(audio);
    _videoOffsetMs = display.offset.inMilliseconds;
  }

  /// The lyric source's own alignment: the app draws the widgets at
  /// `song - offset` (positive = delay), so the burn-in must use it too.
  void _applyHover(HoverSource? hover) {
    _lyricOffsetMs = hover?.offset.inMilliseconds ?? 0;
  }

  void _invalidatePreview() {
    if (!state.renderingPreview && !state.exporting) {
      state = state.copyWith(previewPath: '', previewError: null);
    }
  }

  /// Render ~10 s from the current position so the config can be judged
  /// before committing to the whole song.
  Future<void> renderPreview() async {
    if (state.busy || state.unavailableReason != null) return;
    // Preview "from here" means where the song is now, not where it was when
    // the page opened.
    if (_isPlayingSong) {
      _startMs = ref.read(playerEngineProvider).currentState.position.inMilliseconds;
    }
    final out = _tempPath('preview');
    state = state.copyWith(
      renderingPreview: true,
      progress: 0,
      clearPreviewError: true,
      previewPath: '',
    );
    try {
      await exportStart(
        request: _request(out, startMs: _startMs, durationMs: 10_000),
      );
      _watch(
        onDone: (path) {
          state = state.copyWith(
            renderingPreview: false,
            previewPath: path,
            progress: 1,
          );
        },
        onError: (message) {
          state = state.copyWith(
            renderingPreview: false,
            previewError: message,
          );
        },
      );
    } catch (e) {
      state = state.copyWith(renderingPreview: false, previewError: e.toString());
    }
  }

  /// Export the whole song into the temp file the page offers to save.
  Future<void> exportVideo() async {
    if (state.busy || state.unavailableReason != null) return;
    final out = _tempPath('${_sanitize(_title)}_${DateTime.now().millisecondsSinceEpoch}');
    state = state.copyWith(
      exporting: true,
      progress: 0,
      clearExportError: true,
      exportedPath: null,
    );
    try {
      final info = await exportStart(
        request: _request(out, startMs: 0, durationMs: 0),
      );
      state = state.copyWith(cacheHit: info.framesTotal == BigInt.zero);
      _watch(
        onDone: (path) {
          state = state.copyWith(exporting: false, exportedPath: path, progress: 1);
        },
        onError: (message) {
          state = state.copyWith(exporting: false, exportError: message);
        },
      );
    } catch (e) {
      state = state.copyWith(exporting: false, exportError: e.toString());
    }
  }

  /// Render straight into the cache (no save prompt).
  Future<void> cacheVideo() async {
    if (state.busy || state.unavailableReason != null) return;
    if (!state.cacheToVideo) {
      state = state.copyWith(cacheToVideo: true);
    }
    await exportVideo();
  }

  void setCacheToVideo(bool value) {
    state = state.copyWith(cacheToVideo: value);
  }

  void setCacheCodec(String codec) {
    state = state.copyWith(cacheCodec: codec);
  }

  Future<void> cancel() async {
    exportCancel();
  }

  ExportVideoRequest _request(
    String out, {
    required int startMs,
    required int durationMs,
  }) {
    return ExportVideoRequest(
      source: _sourcePath ?? '',
      lyricsBlrc: _blrc ?? '',
      fontData: Uint8List.fromList(_fontData),
      style: _style!,
      enableProgress: _style?.enableProgress ?? true,
      videoOffsetMs: PlatformInt64Util.from(_videoOffsetMs),
      accompaniment: _accompanimentPath,
      audioOffsetMs: PlatformInt64Util.from(_audioOffsetMs),
      lyricOffsetMs: PlatformInt64Util.from(_lyricOffsetMs),
      outPath: out,
      height: state.height ?? 0,
      bitrateBps: state.bitrateBps,
      hwEncode: state.hwEncode,
      startMs: PlatformInt64Util.from(startMs),
      durationMs: PlatformInt64Util.from(durationMs),
      // Whole songs only: never store or serve a cache entry for a preview
      // clip or a seek-based export.
      cache: state.cacheToVideo && durationMs == 0 && startMs == 0,
      preferCache: durationMs == 0 && startMs == 0,
      cacheTitle: _title,
      cacheSongId: _songId,
      cacheMaxHeight: 0,
      cacheCodec: state.cacheCodec == 'av1' ? 2 : 1,
    );
  }

  void _watch({required void Function(String) onDone, required void Function(String) onError}) {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 250), (timer) async {
      final p = await exportProgress();
      if (p.running) {
        final done = p.framesDone.toDouble();
        final total = p.framesTotal.toDouble();
        state = state.copyWith(
          progress: total > 0 ? (done / total).clamp(0.0, 1.0) : 0.0,
        );
        return;
      }
      timer.cancel();
      final error = p.error;
      if (error != null) {
        onError(error);
      } else {
        onDone(p.outPath);
      }
    });
  }

  String _tempPath(String stem) {
    _nonce++;
    final dir = Directory('${Directory.systemTemp.path}/beadline_export');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return '${dir.path}/$stem\_$_nonce.mp4';
  }

  String _sanitize(String name) {
    final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return cleaned.isEmpty ? 'export' : cleaned;
  }
}

/// The source's own alignment on the song timeline, ms.
int _offsetOf(Source source) => switch (source) {
  AudioSource s => s.offset.inMilliseconds,
  AccompanimentSource s => s.offset.inMilliseconds,
  DisplaySource s => s.offset.inMilliseconds,
  HoverSource s => s.offset.inMilliseconds,
  _ => 0,
};

/// Local path of a source; `null` for URL sources (the exporter decodes files).
String? _pathOf(Source source) {
  final origin = source.origin;
  if (origin is LocalFileOrigin) return origin.path;
  return null;
}

T? _firstOrNull<T>(Iterable<T> values) {
  for (final v in values) {
    return v;
  }
  return null;
}

final exportViewModelProvider =
    NotifierProvider.autoDispose<ExportNotifier, ExportUiState>(
      ExportNotifier.new,
    );
