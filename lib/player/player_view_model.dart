import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart' as mk;

import '../app/providers.dart';
import '../data/playback_state_storage.dart';
import '../library/library_repository.dart';
import '../models/display_mode.dart';
import '../models/lyric_font.dart';
import '../models/lyrics_extensions.dart';
import '../models/song_unit.dart';
import '../room/room_state.dart';
import '../models/source.dart';
import '../models/source_origin.dart';
import '../settings/settings_view_model.dart';
import '../tags/tag_view_model.dart';

import '../src/rust/api/lyrics_api.dart';
import '../src/rust/api/cast_api.dart'
    show CastPhase, CastPlayerState, checkSourceCastable, probeVideoResolution;
import 'cast_view_model.dart';
import 'platform_media_player.dart';
import 'player_engine.dart';
import 'playback_mode.dart';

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
  AudioMode get preferredAudioMode => currentState.preferredAudioMode;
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
  bool _initialized = false;

  /// Timestamp of the last playback state save (for rate-limiting I/O).
  DateTime _lastSaveTime = DateTime(2000);
  static const _saveThrottleDuration = Duration(seconds: 5);

  void Function()? onPlaybackCompleted;

  @override
  PlayerState build() {
    // Init once: Riverpod can re-run build() on the same notifier instance
    // (hot reload, invalidate while listened); re-initializing `late final`
    // fields would throw LateInitializationError.
    if (!_initialized) {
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
      // Restore the persisted user volume/mute so it survives app restarts
      // (independent of any saved song).
      unawaited(_restoreVolumeState());
      _initialized = true;
    }
    return const PlayerState();
  }

  /// Applies the persisted user volume/mute to the engine. Fired once at
  /// startup; defaults apply when nothing was ever saved.
  Future<void> _restoreVolumeState() async {
    try {
      final s = await _storage.getPlaybackState();
      final volume = s['volume'] as double? ?? 1.0;
      final muted = s['muted'] as bool? ?? false;
      await _engine.setVolume(volume);
      if (muted) await _engine.setMuted(true);
    } catch (e) {
      debugPrint('PlayerNotifier: failed to restore volume state: $e');
    }
  }

  // --- Accessors ---
  PlaybackState get currentState => state.currentState;
  SongUnit? get currentSongUnit => state.currentState.currentUnit;
  bool get isPlaying => state.currentState.isPlaying;
  Duration get position => state.currentState.position;
  Duration get duration => state.currentState.duration;
  AudioMode get audioMode => state.currentState.audioMode;
  AudioMode get preferredAudioMode => state.currentState.preferredAudioMode;
  PlaybackStatus get status => state.currentState.status;
  Source? get activeDisplaySource => state.currentState.activeDisplaySource;
  Source? get activeAudioSource => state.currentState.activeAudioSource;
  Source? get activeHoverSource => state.currentState.activeHoverSource;
  mk.Player? get videoNativePlayer => _engine.videoNativePlayer;
  ValueListenable<ui.Image?> get displayFreezeFrame =>
      _engine.displayFreezeFrame;
  String? get error => state.error;
  bool get isLoading => state.isLoading;
  LyricsDocument? get currentLyrics => state.currentLyrics;
  double get volume => state.currentState.volume;
  bool get muted => state.currentState.muted;

  /// Sets the user volume (shared across local playback and casting).
  Future<void> setVolume(double volume) => _engine.setVolume(volume);

  /// Mutes/unmutes output (shared across local playback and casting).
  Future<void> setMuted(bool muted) => _engine.setMuted(muted);

  // --- State handling ---
  // Debug recording state (triggered by BEADLINE_DEBUG_RECORDING env var).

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

    // Read room settings from the Rust cache (synchronously), NOT via
    // `ref.read(roomViewModelProvider.notifier)`: RoomNotifier listens to
    // this notifier in its build, so an event-time read here would make
    // the player depend on a provider that depends on it — Riverpod's
    // debug cycle detection throws CircularDependencyError.
    final roomSettings = getRoomSync().settings;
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
      await _playWithCastRouting(su);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  Future<void> play(SongUnit su) async {
    // Safety: guests should never play locally — only the host plays.
    // `isGuest` comes from the synchronous Rust room cache (room_state.dart):
    // reading `roomViewModelProvider` here would trip Riverpod's debug
    // cycle detection (RoomNotifier listens to this notifier in its build).
    if (isGuest) {
      debugPrint('[PlayerViewModel] play() blocked: guest cannot play locally');
      debugPrint('[PlayerViewModel] Stack: ${StackTrace.current}');
      return;
    }
    state = state.copyWith(isLoading: true, error: null);
    try {
      await _playWithCastRouting(su);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  /// Shared play entry. During an active cast session the TV is the display:
  /// the new unit is loaded into the engine paused (no local audio) and
  /// handed to the cast session instead of being played locally.
  ///
  /// A local file that cannot be composited at all (wrong codec / no video /
  /// missing) is skipped rather than cast: the picture pipeline is asked to
  /// prove the source good *before* the running one is retired, so a bad
  /// song never blanks the TV and the guest queue keeps advancing on its own.
  /// Remote sources and mid-pipeline failures (DLNA, disk, font) are *not*
  /// skipped — they aren't properties of the song, and retrying is correct.
  Future<void> _playWithCastRouting(SongUnit su) async {
    final cast = ref.read(castViewModelProvider);
    if (!cast.isActive) {
      await _engine.play(su);
      return;
    }
    await _playToCastSkippingUncastable(su);
  }

  /// Load-and-cast loop that steps over songs the compositor can never
  /// display, stopping at the first castable one (or at the end of the
  /// queue). Bounded by the queue length so a pathological queue (e.g. all
  /// files bad in `random` mode) can never spin.
  Future<void> _playToCastSkippingUncastable(SongUnit first) async {
    var candidate = first;
    final maxAttempts =
        ref.read(tagViewModelProvider).currentQueueSongs.length + 1;
    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      // Casting: select sources without opening them in libmpv. The TV is
      // the display and the Rust pipeline opens the file itself; opening it
      // here as well is unnecessary and has crashed libmpv on a song switch.
      await _engine.loadOnly(candidate, openPlayers: false);
      if (!(await _currentSourceIsCastable())) {
        // Repeat-one points at the same (bad) file forever; advancing would
        // hand back the identical unit. Stop on the song and surface why.
        if (ref.read(tagViewModelProvider).playbackMode ==
            PlaybackMode.repeatOne) {
          state = state.copyWith(
            isLoading: false,
            error: 'This song can\u2019t be shown on the TV.',
          );
          return;
        }
        final next = await ref
            .read(tagViewModelProvider.notifier)
            .advanceToNext();
        if (next == null || next.id == candidate.id) return;
        candidate = next;
        continue;
      }
      await ref.read(castViewModelProvider.notifier).switchMedia();
      state = state.copyWith(isLoading: false);
      return;
    }
  }

  /// Whether the engine's current display source can be composited for the
  /// TV. `null` when unknown (no source loaded yet) — treated as castable so
  /// the caller falls through to the normal cast path rather than skipping.
  Future<bool> _currentSourceIsCastable() async {
    final info = _engine.currentDisplaySource();
    if (info == null || !info.isLocalFile) return true;
    try {
      await checkSourceCastable(path: info.pathOrUrl);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> pause() async {
    if (_routeToCast()) {
      await ref.read(castViewModelProvider.notifier).pause();
      return;
    }
    try {
      await _engine.pause();
      state = state.copyWith(error: null);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> resume() async {
    if (_routeToCast()) {
      await ref.read(castViewModelProvider.notifier).play();
      return;
    }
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
    if (_routeToCast()) {
      await ref.read(castViewModelProvider.notifier).seek(p.inMilliseconds);
      return;
    }
    try {
      await _engine.seekTo(p);
      state = state.copyWith(error: null);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> togglePlayPause({SongUnit? songUnit}) async {
    // During an active cast session the TV is the playback surface: the
    // toggle drives the receiver, not the local players.
    if (_routeToCast()) {
      final cast = ref.read(castViewModelProvider);
      final isTvPlaying =
          cast.phase == CastPhase.playing ||
          cast.snapshot?.playerState == CastPlayerState.playing;
      if (isTvPlaying) {
        await ref.read(castViewModelProvider.notifier).pause();
      } else {
        await ref.read(castViewModelProvider.notifier).play();
      }
      return;
    }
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

  /// Whether local controls should drive the TV instead of the local
  /// players (media actually handed off: playing/paused/buffering).
  /// During connecting/loading the local players are already paused and
  /// stray commands are ignored.
  bool _routeToCast() {
    final cast = ref.read(castViewModelProvider);
    final phase = cast.phase;
    return phase == CastPhase.playing ||
        phase == CastPhase.paused ||
        phase == CastPhase.buffering;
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

  void clearError() {
    // Clear the source of truth (engine + underlying players), not just the
    // derived view state: `error` is re-derived from the engine on every
    // state tick, so a view-only clear would resurrect the banner on the
    // next emit.
    _engine.clearError();
    state = state.copyWith(error: null);
  }

  void setDisplayMode(DisplayMode m) => _engine.setDisplayMode(m);

  /// Seeds the audio mode preference for subsequently started songs
  /// (original/accompaniment). Mirrored from the room's persisted settings;
  /// see [PlayerEngine.setPreferredAudioMode].
  void setPreferredAudioMode(AudioMode m) => _engine.setPreferredAudioMode(m);

  Future<void> updateSourceSelection({
    String? audioSourceId,
    String? accompanimentSourceId,
    String? hoverSourceId,
    String? displaySourceId,
    bool persist = true,
    bool mirrorOnly = false,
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
      if (mirrorOnly) {
        // Guest mirror: publish the selection into state without touching
        // the engine. Source switches stop/reload media and would reset the
        // mirrored position/playing (blink); the host's PlaybackSync
        // re-publishes the authoritative playback state.
        state = state.copyWith(
          currentState: state.currentState.copyWith(currentUnit: us),
        );
        return;
      }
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
      // Skip DB update for remote/mirrored songs: host-catalog songs carry
      // the host's UUID (no `remote:` prefix) and have no row in this
      // device's DB — persisting errors with "None of the records are
      // updated". Mirror applications pass persist: false.
      if (persist && !us.id.startsWith('remote:')) {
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
        // Persist the user's preference (priority), not the effective mode:
        // a fallback to the other mode must not silently reset the choice.
        audioMode: state.currentState.preferredAudioMode == AudioMode.original
            ? 'original'
            : 'accompaniment',
        volume: state.currentState.volume,
        muted: state.currentState.muted,
      );
    } else {
      _storage.clearPlaybackState();
    }
  }

  /// Throttled version of [_savePlaybackState] for automatic periodic saves.
  /// Prevents excessive SharedPreferences I/O during rapid position updates.
  ///
  /// Never clears persisted state: engine events arrive before the song
  /// restore runs (e.g. the volume restore in build() emits an engine state
  /// while no unit is loaded yet), and an auto-save with a null unit would
  /// wipe the saved song for the next launch. Clearing is explicit only
  /// (savePlaybackStateNow at exit, or when the saved song no longer exists).
  void _savePlaybackStateThrottled() {
    if (state.currentState.currentUnit == null) return;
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
      final wasPlaying = s['isPlaying'] as bool? ?? false;
      final modeStr = s['audioMode'] as String? ?? 'original';
      final su = await _repo.getSongUnit(songId);
      if (su == null) {
        debugPrint(
          'PlayerNotifier: restore: saved song "$songId" not in library, '
          'clearing persisted playback state',
        );
        await _storage.clearPlaybackState();
        return null;
      }
      state = state.copyWith(isLoading: true, error: null);
      final seekPos = posMs > 0 ? Duration(milliseconds: posMs) : null;
      await _engine.loadOnly(su, seekPosition: seekPos);
      state = state.copyWith(isLoading: false);
      // Re-apply the persisted preference. switchToAccompaniment also falls
      // back gracefully when the accompaniment is unavailable, and always
      // refreshes the preference itself.
      if (modeStr == 'accompaniment') {
        await switchToAccompaniment();
      }
      // Resume where the previous session left off. A source must be loaded
      // for resume to be meaningful/legal (media players throw without an
      // opened media).
      if (wasPlaying &&
          (state.currentState.activeAudioSource != null ||
              state.currentState.activeDisplaySource != null)) {
        await _engine.resume();
      }
      return songId;
    } catch (e, stackTrace) {
      debugPrint('PlayerNotifier: restorePlaybackState failed: $e');
      debugPrint('PlayerNotifier: $stackTrace');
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
    // Preserve the mirrored audio mode: PlaybackSync does not carry it, and
    // resetting to the constructor default would flip the guest's audio-mode
    // UI back to "original" on every sync.
    final prev = state.currentState;
    final prevUnit = prev.currentUnit;
    // Preserve the mirrored source selection for the same song: the
    // `room_settings` broadcast is the authoritative source of preferences
    // (the host applies participant changes in real time), while the
    // queue/catalog mirror this unit comes from lags until the host's next
    // catalog push. Without this, every PlaybackSync would revert the
    // selector to the host's previously saved prefs.
    final SongUnit? unit;
    if (songUnit != null && prevUnit != null && prevUnit.id == songUnit.id) {
      unit = songUnit.copyWith(preferences: prevUnit.preferences);
    } else {
      unit = songUnit;
    }
    state = state.copyWith(
      error: null,
      currentState: PlaybackState(
        currentUnit: unit,
        position: position,
        duration: duration,
        isPlaying: isPlaying,
        status: isPlaying ? PlaybackStatus.playing : PlaybackStatus.paused,
        audioMode: prev.audioMode,
        preferredAudioMode: prev.preferredAudioMode,
      ),
    );
  }

  /// Mirror the room's audio mode into state without engine/media ops.
  /// Guests have no local playback session; an engine switch would restart
  /// the (mirrored) session and reset position/playing until the next
  /// PlaybackSync (blink).
  void setMirroredAudioMode(AudioMode mode) {
    state = state.copyWith(
      currentState: state.currentState.copyWith(
        audioMode: mode,
        preferredAudioMode: mode,
      ),
    );
  }

}

final playerViewModelProvider = NotifierProvider<PlayerNotifier, PlayerState>(
  PlayerNotifier.new,
);
