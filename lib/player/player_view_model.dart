import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart' as mk;

import '../app/providers.dart';
import '../data/playback_state_storage.dart';
import '../library/library_repository.dart';
import '../models/display_mode.dart';
import '../models/lyrics_extensions.dart';
import '../models/song_unit.dart';
import '../room/room_state.dart';
import '../sharing/room_view_model.dart';
import '../models/source.dart';
import '../models/source_origin.dart';
import '../src/rust/api/lyrics_api.dart';
import 'platform_media_player.dart';
import 'player_engine.dart';

part 'player_view_model.freezed.dart';

@freezed
abstract class PlayerState with _$PlayerState {
  const factory PlayerState({
    @Default(PlaybackState()) PlaybackState currentState,
    String? error,
    @Default(false) bool isLoading,
    LyricsDocument? currentLyrics,
    @Default(0) int version,
  }) = _PlayerState;

  const PlayerState._();

  SongUnit? get currentSongUnit => currentState.currentUnit;
  bool get isPlaying => currentState.isPlaying;
  Duration get position => currentState.position;
  Duration get duration => currentState.duration;
  AudioMode get audioMode => currentState.audioMode;
  PlaybackStatus get status => currentState.status;
  Source? get activeDisplaySource => currentState.activeDisplaySource;
  Source? get activeAudioSource => currentState.activeAudioSource;
  Source? get activeHoverSource => currentState.activeHoverSource;
}

class PlayerNotifier extends Notifier<PlayerState> {
  late final PlayerEngine _engine;
  late final LibraryRepository _repo;
  late final PlaybackStateStorage _storage;
  StreamSubscription<PlaybackState>? _stateSub;
  StreamSubscription<LibraryEvent>? _librarySub;

  /// Timestamp of the last playback state save (for rate-limiting I/O).
  DateTime _lastSaveTime = DateTime(2000);
  static const _saveThrottleDuration = Duration(seconds: 5);

  void Function()? onPlaybackCompleted;

  @override
  PlayerState build() {
    _engine = ref.watch(playerEngineProvider);
    _repo = ref.watch(libraryRepositoryProvider);
    _storage = ref.watch(playbackStateStorageProvider);

    _stateSub = _engine.stateStream.listen(
      _onPlaybackStateChanged,
      onError: _onPlaybackError,
    );
    _librarySub = _repo.events.listen(
      _onLibraryEvent,
      onError: _onLibraryError,
    );
    ref.onDispose(() {
      _stateSub?.cancel();
      _librarySub?.cancel();
    });
    return const PlayerState();
  }

  // --- Accessors ---
  PlaybackState get currentState => state.currentState;
  SongUnit? get currentSongUnit => state.currentState.currentUnit;
  bool get isPlaying => state.currentState.isPlaying;
  Duration get position => state.currentState.position;
  Duration get duration => state.currentState.duration;
  AudioMode get audioMode => state.currentState.audioMode;
  PlaybackStatus get status => state.currentState.status;
  Source? get activeDisplaySource => state.currentState.activeDisplaySource;
  Source? get activeAudioSource => state.currentState.activeAudioSource;
  Source? get activeHoverSource => state.currentState.activeHoverSource;
  mk.Player? get videoNativePlayer => _engine.videoNativePlayer;
  String? get error => state.error;
  bool get isLoading => state.isLoading;
  LyricsDocument? get currentLyrics => state.currentLyrics;

  // --- State handling ---
  void _onPlaybackStateChanged(PlaybackState ps) {
    try {
      final prevHover = state.currentState.activeHoverSource;
      final prevUnit = state.currentState.currentUnit;
      final prevStatus = state.currentState.status;

      _savePlaybackStateThrottled();
      final hoverChanged = ps.activeHoverSource?.id != prevHover?.id;
      final unitChanged = ps.currentUnit?.id != prevUnit?.id;

      state = state.copyWith(
        currentState: ps,
        isLoading: ps.status == PlaybackStatus.loading,
        error: ps.errorMessage,
      );

      if (hoverChanged || unitChanged) _loadLyrics(ps.activeHoverSource);

      // Check for break skipping
      if (ps.isPlaying && state.currentLyrics != null) {
        _checkAndSkipBreaks(ps.position);
      }

      if (prevStatus != PlaybackStatus.completed &&
          ps.status == PlaybackStatus.completed) {
        onPlaybackCompleted?.call();
      }
    } catch (e, stackTrace) {
      debugPrint('PlayerNotifier: error in _onPlaybackStateChanged: $e');
      debugPrint('PlayerNotifier: stack trace: $stackTrace');
      state = state.copyWith(error: e.toString());
    }
  }

  /// Check if current position is within a break that should be skipped.
  /// Each break is "patched" to [start + keepBeginning, end - keepEnd].
  /// If position lands in the patched zone, seek past it.
  void _checkAndSkipBreaks(Duration position) {
    final lyrics = state.currentLyrics;
    if (lyrics == null || lyrics.breaks.isEmpty) return;

    final roomSettings = ref
        .read(roomViewModelProvider.notifier)
        .effectiveSettings;
    final shouldSkipIntro = roomSettings.skipIntro;
    final shouldSkipBridge = roomSettings.skipBridge;
    final shouldSkipOutro = roomSettings.skipOutro;
    final keepBeginning = Duration(seconds: roomSettings.breakKeepBeginning);
    final keepEnd = Duration(seconds: roomSettings.breakKeepEnd);

    if (!shouldSkipIntro && !shouldSkipBridge && !shouldSkipOutro) return;

    final adj = position + lyrics.metadata.offset;
    for (final brk in lyrics.breaks) {
      final shouldSkip = switch (brk.breakType) {
        BreakType.intro => shouldSkipIntro,
        BreakType.bridge => shouldSkipBridge,
        BreakType.outro => shouldSkipOutro,
      };
      if (!shouldSkip) continue;

      final patchedStart = brk.start + keepBeginning;
      final patchedEnd = brk.end - keepEnd;

      if (patchedEnd <= patchedStart) {
        // keepBeginning + keepEnd covers the whole break — skip entire break
        if (adj >= brk.start && adj < brk.end) {
          _engine.seekTo(brk.end);
          return;
        }
      } else if (adj >= patchedStart && adj < patchedEnd) {
        // Inside the skip zone — jump to patchedEnd
        _engine.seekTo(patchedEnd);
        return;
      }
    }
  }

  void _onLibraryEvent(LibraryEvent event) {
    switch (event) {
      case SongUnitUpdated(songUnit: final u):
        if (state.currentState.currentUnit?.id == u.id)
          _handleCurrentSongUpdated(u);
      case SongUnitDeleted(songUnitId: final id):
        if (state.currentState.currentUnit?.id == id) stop();
      case SongUnitMoved(songUnit: final u):
        if (state.currentState.currentUnit?.id == u.id)
          _handleCurrentSongUpdated(u);
      default:
        break;
    }
  }

  void _onLibraryError(Object e) => debugPrint('Library error in Player: $e');
  void _onPlaybackError(Object e) =>
      state = state.copyWith(error: e.toString(), isLoading: false);

  Future<void> _handleCurrentSongUpdated(SongUnit updated) async {
    final cur = state.currentState;
    final cu = cur.currentUnit;
    if (cu != null && !_needsPlaybackReload(cu, updated)) {
      state = state.copyWith(currentState: cur.copyWith(currentUnit: updated));
      return;
    }
    final pos = cur.position;
    final wasPlaying = cur.isPlaying;
    if (updated.sources.audioSources.isEmpty &&
        updated.sources.displaySources.isEmpty) {
      await stop();
      state = state.copyWith(error: 'Song sources were removed');
      return;
    }
    try {
      await _engine.play(updated);
      await _engine.seekTo(pos);
      if (!wasPlaying) await _engine.pause();
    } catch (e) {
      state = state.copyWith(error: 'Failed to reload updated song: $e');
    }
  }

  bool _needsPlaybackReload(SongUnit cur, SongUnit up) {
    if (cur.sources == up.sources) return false;
    return _sourceMissing(
          cur.sources.displaySources,
          up.sources.displaySources,
          state.currentState.activeDisplaySource,
        ) ||
        _sourceMissing(
          cur.sources.audioSources,
          up.sources.audioSources,
          state.currentState.activeAudioSource,
        ) ||
        _sourceMissing(
          cur.sources.accompanimentSources,
          up.sources.accompanimentSources,
          state.currentState.activeAudioSource,
        ) ||
        _sourceMissing(
          cur.sources.hoverSources,
          up.sources.hoverSources,
          state.currentState.activeHoverSource,
        );
  }

  bool _sourceMissing(
    List<Source> oldList,
    List<Source> newList,
    Source? active,
  ) {
    if (oldList == newList) return false;
    if (active == null) return false;
    return !newList.any((s) => s.id == active.id);
  }

  // --- Lyrics ---
  Future<void> _loadLyrics(Source? source) async {
    if (source == null) {
      state = state.copyWith(currentLyrics: null);
      return;
    }
    try {
      final content = await _loadLyricsContent(source);
      if (content == null) {
        state = state.copyWith(currentLyrics: null);
        return;
      }
      final fmt = (source is HoverSource && source.format == LyricsFormat.blrc)
          ? 'blrc'
          : null;
      final doc = await parseLyrics(content: content, formatHint: fmt);
      state = state.copyWith(currentLyrics: doc);
    } catch (e) {
      debugPrint('Failed to load lyrics: $e');
      state = state.copyWith(currentLyrics: null);
    }
  }

  Future<String?> _loadLyricsContent(Source source) async {
    final origin = source.origin;
    return switch (origin) {
      LocalFileOrigin(path: final p) =>
        File(p).existsSync() ? File(p).readAsString() : null,
      UrlOrigin(url: final u) => await _fetchUrl(u),
      RemoteSourceOrigin(proxyUrl: final u) => await _fetchUrl(u),
      _ => null,
    };
  }

  Future<String?> _fetchUrl(String url) async {
    try {
      final r = await http.get(Uri.parse(url));
      return r.statusCode == 200 ? r.body : null;
    } catch (e) {
      return null;
    }
  }

  // --- Playback actions ---
  Future<void> playSongUnit(String id) async {
    state = state.copyWith(isLoading: true, error: null);
    final su = await _repo.getSongUnit(id);
    if (su == null) {
      state = state.copyWith(error: 'Song Unit not found', isLoading: false);
      return;
    }
    try {
      await _engine.play(su);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  Future<void> play(SongUnit su) async {
    // Safety: guests should never play locally — only the host plays.
    try {
      final roomVM = ref.read(roomViewModelProvider.notifier);
      if (roomVM.isGuest) {
        debugPrint(
          '[PlayerViewModel] play() blocked: guest cannot play locally',
        );
        debugPrint('[PlayerViewModel] Stack: ${StackTrace.current}');
        return;
      }
    } catch (_) {}
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _engine.play(su);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  Future<void> pause() async {
    try {
      await _engine.pause();
      state = state.copyWith(error: null);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> resume() async {
    try {
      await _engine.resume();
      state = state.copyWith(error: null);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> stop() async {
    try {
      await _engine.stop();
      state = state.copyWith(error: null);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> seekTo(Duration p) async {
    try {
      await _engine.seekTo(p);
      state = state.copyWith(error: null);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> togglePlayPause({SongUnit? songUnit}) async {
    if (isPlaying) {
      await pause();
    } else if (currentSongUnit != null) {
      if (status == PlaybackStatus.completed) {
        await play(currentSongUnit!);
      } else {
        await resume();
      }
    } else if (songUnit != null) {
      await play(songUnit);
    }
  }

  Future<void> setAudioMode(AudioMode mode) async {
    try {
      await _engine.setAudioMode(mode);
      state = state.copyWith(error: null, currentState: _engine.currentState);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> switchToAccompaniment() async =>
      setAudioMode(AudioMode.accompaniment);
  Future<void> switchToOriginal() async => setAudioMode(AudioMode.original);
  Future<void> toggleAudioMode() async => audioMode == AudioMode.original
      ? await switchToAccompaniment()
      : await switchToOriginal();
  Future<void> switchDisplaySource(DisplaySource s) async {
    try {
      await _engine.switchDisplaySource(s);
      state = state.copyWith(error: null);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Re-open the currently open video so frames render into the video
  /// surface. Used when a [VideoController] is attached after the media
  /// was already opened (app-launch restore or switching back from
  /// image-only mode). See [PlayerEngine.refreshDisplaySurface].
  Future<void> refreshDisplaySurface() async {
    try {
      await _engine.refreshDisplaySurface();
      state = state.copyWith(error: null);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  List<Source> getDisplaySources() =>
      _engine.getSourcesByPriority(SourceType.display);
  List<Source> getAudioSources() =>
      _engine.getSourcesByPriority(SourceType.audio);
  List<Source> getAccompanimentSources() =>
      _engine.getSourcesByPriority(SourceType.accompaniment);
  List<Source> getHoverSources() =>
      _engine.getSourcesByPriority(SourceType.hover);

  void clearError() => state = state.copyWith(error: null);
  void setDisplayMode(DisplayMode m) => _engine.setDisplayMode(m);

  Future<void> updateSourceSelection({
    String? audioSourceId,
    String? accompanimentSourceId,
    String? hoverSourceId,
    String? displaySourceId,
  }) async {
    final su = state.currentState.currentUnit;
    if (su == null) return;
    try {
      state = state.copyWith(error: null);
      final up = su.preferences.copyWith(
        preferredAudioSourceId: audioSourceId,
        preferredAccompanimentSourceId: accompanimentSourceId,
        preferredHoverSourceId: hoverSourceId,
        preferredDisplaySourceId: displaySourceId,
      );
      final us = su.copyWith(preferences: up);
      if (accompanimentSourceId != null &&
          accompanimentSourceId !=
              su.preferences.preferredAccompanimentSourceId) {
        final src = us.sources.accompanimentSources
            .where((s) => s.id == accompanimentSourceId)
            .firstOrNull;
        if (src != null &&
            state.currentState.audioMode == AudioMode.accompaniment)
          await _engine.switchAccompanimentSource(src);
      }
      if (audioSourceId != null &&
          audioSourceId != su.preferences.preferredAudioSourceId) {
        final src = us.sources.audioSources
            .where((s) => s.id == audioSourceId)
            .firstOrNull;
        if (src != null && state.currentState.audioMode == AudioMode.original)
          await _engine.switchAudioSource(src);
      }
      if (displaySourceId != null &&
          displaySourceId != su.preferences.preferredDisplaySourceId) {
        final src = us.sources.displaySources
            .where((s) => s.id == displaySourceId)
            .firstOrNull;
        if (src != null) await _engine.switchDisplaySource(src);
      }
      if (hoverSourceId != null &&
          hoverSourceId != su.preferences.preferredHoverSourceId) {
        final src = us.sources.hoverSources
            .where((s) => s.id == hoverSourceId)
            .firstOrNull;
        if (src != null) {
          await _engine.switchHoverSource(src);
          await _loadLyrics(src);
        }
      }
      _engine.updateCurrentUnit(us);
      // Skip DB update for remote songs (from host catalog, not in local DB)
      if (!us.id.startsWith('remote:')) {
        await _repo.updateSongUnit(us);
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  void _savePlaybackState() {
    final su = state.currentState.currentUnit;
    if (su != null) {
      _storage.savePlaybackState(
        currentSongId: su.id,
        currentPositionMs: state.currentState.position.inMilliseconds,
        isPlaying: state.currentState.isPlaying,
        audioMode: state.currentState.audioMode == AudioMode.original
            ? 'original'
            : 'accompaniment',
      );
    } else {
      _storage.clearPlaybackState();
    }
  }

  /// Throttled version of [_savePlaybackState] for automatic periodic saves.
  /// Prevents excessive SharedPreferences I/O during rapid position updates.
  void _savePlaybackStateThrottled() {
    final now = DateTime.now();
    if (now.difference(_lastSaveTime) < _saveThrottleDuration) return;
    _lastSaveTime = now;
    _savePlaybackState();
  }

  void savePlaybackStateNow() => _savePlaybackState();

  Future<String?> restorePlaybackState() async {
    try {
      final s = await _storage.getPlaybackState();
      final songId = s['currentSongId'] as String?;
      if (songId == null) return null;
      final posMs = s['currentPositionMs'] as int? ?? 0;
      final modeStr = s['audioMode'] as String? ?? 'original';
      final su = await _repo.getSongUnit(songId);
      if (su == null) {
        await _storage.clearPlaybackState();
        return null;
      }
      state = state.copyWith(isLoading: true, error: null);
      final seekPos = posMs > 0 ? Duration(milliseconds: posMs) : null;
      await _engine.loadOnly(su, seekPosition: seekPos);
      state = state.copyWith(isLoading: false);
      if (modeStr == 'accompaniment' && audioMode == AudioMode.original)
        await switchToAccompaniment();
      return songId;
    } catch (e) {
      return null;
    }
  }

  /// Update the player state from remote room playback data (guest mode).
  /// Does not interact with the audio engine.
  void setRemotePlaybackState({
    SongUnit? songUnit,
    required Duration position,
    required Duration duration,
    required bool isPlaying,
  }) {
    state = state.copyWith(
      error: null,
      currentState: PlaybackState(
        currentUnit: songUnit,
        position: position,
        duration: duration,
        isPlaying: isPlaying,
        status: isPlaying ? PlaybackStatus.playing : PlaybackStatus.paused,
      ),
    );
  }
}

final playerViewModelProvider = NotifierProvider<PlayerNotifier, PlayerState>(
  PlayerNotifier.new,
);
