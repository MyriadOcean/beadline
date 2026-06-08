import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:media_kit/media_kit.dart' as mk;

import '../core/providers.dart';
import '../data/playback_state_storage.dart';
import '../models/display_mode.dart';
import '../models/lyrics_extensions.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../models/source_origin.dart';
import '../repositories/library_repository.dart';
import '../services/platform_media_player.dart';
import '../services/player_engine.dart';
import '../src/rust/api/lyrics_api.dart';

class PlayerState {
  const PlayerState({
    this.currentState = const PlaybackState(),
    this.error,
    this.isLoading = false,
    this.currentLyrics,
    this.version = 0,
  });

  final PlaybackState currentState;
  final String? error;
  final bool isLoading;
  final LyricsDocument? currentLyrics;
  final int version;

  PlayerState copyWith({
    PlaybackState? currentState,
    String? error,
    bool? isLoading,
    LyricsDocument? currentLyrics,
    bool clearError = false,
    bool clearLyrics = false,
    int? version,
  }) {
    return PlayerState(
      currentState: currentState ?? this.currentState,
      error: clearError ? null : (error ?? this.error),
      isLoading: isLoading ?? this.isLoading,
      currentLyrics: clearLyrics ? null : (currentLyrics ?? this.currentLyrics),
      version: version ?? this.version + 1,
    );
  }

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

  void Function()? onPlaybackCompleted;

  @override
  PlayerState build() {
    _engine = ref.watch(playerEngineProvider);
    _repo = ref.watch(libraryRepositoryProvider);
    _storage = ref.watch(playbackStateStorageProvider);

    _stateSub = _engine.stateStream.listen(_onPlaybackStateChanged, onError: _onPlaybackError);
    _librarySub = _repo.events.listen(_onLibraryEvent, onError: _onLibraryError);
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
    final prevHover = state.currentState.activeHoverSource;
    final prevUnit = state.currentState.currentUnit;
    final prevStatus = state.currentState.status;

    _savePlaybackState();
    final hoverChanged = ps.activeHoverSource?.id != prevHover?.id;
    final unitChanged = ps.currentUnit?.id != prevUnit?.id;

    state = state.copyWith(currentState: ps, isLoading: ps.status == PlaybackStatus.loading, error: ps.errorMessage, clearError: ps.errorMessage == null);

    if (hoverChanged || unitChanged) _loadLyrics(ps.activeHoverSource);

    if (prevStatus != PlaybackStatus.completed && ps.status == PlaybackStatus.completed) {
      onPlaybackCompleted?.call();
    }
  }

  void _onLibraryEvent(LibraryEvent event) {
    switch (event) {
      case SongUnitUpdated(songUnit: final u):
        if (state.currentState.currentUnit?.id == u.id) _handleCurrentSongUpdated(u);
      case SongUnitDeleted(songUnitId: final id):
        if (state.currentState.currentUnit?.id == id) stop();
      case SongUnitMoved(songUnit: final u):
        if (state.currentState.currentUnit?.id == u.id) _handleCurrentSongUpdated(u);
      default: break;
    }
  }

  void _onLibraryError(Object e) => debugPrint('Library error in Player: $e');
  void _onPlaybackError(Object e) => state = state.copyWith(error: e.toString(), isLoading: false);

  Future<void> _handleCurrentSongUpdated(SongUnit updated) async {
    final cur = state.currentState;
    final cu = cur.currentUnit;
    if (cu != null && !_needsPlaybackReload(cu, updated)) {
      state = state.copyWith(currentState: cur.copyWith(currentUnit: updated));
      return;
    }
    final pos = cur.position;
    final wasPlaying = cur.isPlaying;
    if (updated.sources.audioSources.isEmpty && updated.sources.displaySources.isEmpty) {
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
    return _sourceMissing(cur.sources.displaySources, up.sources.displaySources, state.currentState.activeDisplaySource) ||
        _sourceMissing(cur.sources.audioSources, up.sources.audioSources, state.currentState.activeAudioSource) ||
        _sourceMissing(cur.sources.accompanimentSources, up.sources.accompanimentSources, state.currentState.activeAudioSource) ||
        _sourceMissing(cur.sources.hoverSources, up.sources.hoverSources, state.currentState.activeHoverSource);
  }

  bool _sourceMissing(List<Source> oldList, List<Source> newList, Source? active) {
    if (oldList == newList) return false;
    if (active == null) return false;
    return !newList.any((s) => s.id == active.id);
  }

  // --- Lyrics ---
  Future<void> _loadLyrics(Source? source) async {
    if (source == null) { state = state.copyWith(clearLyrics: true); return; }
    try {
      final content = await _loadLyricsContent(source);
      if (content == null) { state = state.copyWith(clearLyrics: true); return; }
      final fmt = (source is HoverSource && source.format == LyricsFormat.blrc) ? 'blrc' : null;
      final doc = await parseLyrics(content: content, formatHint: fmt);
      state = state.copyWith(currentLyrics: doc);
    } catch (e) {
      debugPrint('Failed to load lyrics: $e');
      state = state.copyWith(clearLyrics: true);
    }
  }

  Future<String?> _loadLyricsContent(Source source) async {
    final origin = source.origin;
    return switch (origin) {
      LocalFileOrigin(path: final p) => File(p).existsSync() ? File(p).readAsString() : null,
      UrlOrigin(url: final u) => await _fetchUrl(u),
      RemoteSourceOrigin(proxyUrl: final u) => await _fetchUrl(u),
      _ => null,
    };
  }

  Future<String?> _fetchUrl(String url) async {
    try {
      final r = await http.get(Uri.parse(url));
      return r.statusCode == 200 ? r.body : null;
    } catch (e) { return null; }
  }

  // --- Playback actions ---
  Future<void> playSongUnit(String id) async {
    state = state.copyWith(isLoading: true, clearError: true);
    final su = await _repo.getSongUnit(id);
    if (su == null) { state = state.copyWith(error: 'Song Unit not found', isLoading: false); return; }
    try { await _engine.play(su); } catch (e) { state = state.copyWith(error: e.toString(), isLoading: false); }
  }

  Future<void> play(SongUnit su) async {
    state = state.copyWith(isLoading: true, clearError: true);
    try { await _engine.play(su); } catch (e) { state = state.copyWith(error: e.toString(), isLoading: false); }
  }

  Future<void> pause() async { try { await _engine.pause(); state = state.copyWith(clearError: true); } catch (e) { state = state.copyWith(error: e.toString()); } }
  Future<void> resume() async { try { await _engine.resume(); state = state.copyWith(clearError: true); } catch (e) { state = state.copyWith(error: e.toString()); } }
  Future<void> stop() async { try { await _engine.stop(); state = state.copyWith(clearError: true); } catch (e) { state = state.copyWith(error: e.toString()); } }
  Future<void> seekTo(Duration p) async { try { await _engine.seekTo(p); state = state.copyWith(clearError: true); } catch (e) { state = state.copyWith(error: e.toString()); } }

  Future<void> togglePlayPause({SongUnit? songUnit}) async {
    if (isPlaying) { await pause(); }
    else if (currentSongUnit != null) { if (status == PlaybackStatus.completed) {
      await play(currentSongUnit!);
    } else {
      await resume();
    } }
    else if (songUnit != null) { await play(songUnit); }
  }

  Future<void> switchToAccompaniment() async { try { await _engine.switchToAccompaniment(); state = state.copyWith(clearError: true); } catch (e) { state = state.copyWith(error: e.toString()); } }
  Future<void> switchToOriginal() async { try { await _engine.switchToOriginal(); state = state.copyWith(clearError: true); } catch (e) { state = state.copyWith(error: e.toString()); } }
  Future<void> toggleAudioMode() async => audioMode == AudioMode.original ? await switchToAccompaniment() : await switchToOriginal();
  Future<void> switchDisplaySource(DisplaySource s) async { try { await _engine.switchDisplaySource(s); state = state.copyWith(clearError: true); } catch (e) { state = state.copyWith(error: e.toString()); } }

  List<Source> getDisplaySources() => _engine.getSourcesByPriority(SourceType.display);
  List<Source> getAudioSources() => _engine.getSourcesByPriority(SourceType.audio);
  List<Source> getAccompanimentSources() => _engine.getSourcesByPriority(SourceType.accompaniment);
  List<Source> getHoverSources() => _engine.getSourcesByPriority(SourceType.hover);

  void clearError() => state = state.copyWith(clearError: true);
  void setDisplayMode(DisplayMode m) => _engine.setDisplayMode(m);

  Future<void> updateSourceSelection({String? audioSourceId, String? accompanimentSourceId, String? hoverSourceId, String? displaySourceId}) async {
    final su = state.currentState.currentUnit;
    if (su == null) return;
    try {
      state = state.copyWith(clearError: true);
      final up = su.preferences.copyWith(
        preferredAudioSourceId: audioSourceId,
        preferredAccompanimentSourceId: accompanimentSourceId,
        preferredHoverSourceId: hoverSourceId,
        preferredDisplaySourceId: displaySourceId,
      );
      final us = su.copyWith(preferences: up);
      if (accompanimentSourceId != null && accompanimentSourceId != su.preferences.preferredAccompanimentSourceId) {
        final src = us.sources.accompanimentSources.where((s) => s.id == accompanimentSourceId).firstOrNull;
        if (src != null && state.currentState.audioMode == AudioMode.accompaniment) await _engine.switchAccompanimentSource(src);
      }
      if (audioSourceId != null && audioSourceId != su.preferences.preferredAudioSourceId) {
        final src = us.sources.audioSources.where((s) => s.id == audioSourceId).firstOrNull;
        if (src != null && state.currentState.audioMode == AudioMode.original) await _engine.switchAudioSource(src);
      }
      if (displaySourceId != null && displaySourceId != su.preferences.preferredDisplaySourceId) {
        final src = us.sources.displaySources.where((s) => s.id == displaySourceId).firstOrNull;
        if (src != null) await _engine.switchDisplaySource(src);
      }
      if (hoverSourceId != null && hoverSourceId != su.preferences.preferredHoverSourceId) {
        final src = us.sources.hoverSources.where((s) => s.id == hoverSourceId).firstOrNull;
        if (src != null) { await _engine.switchHoverSource(src); await _loadLyrics(src); }
      }
      _engine.updateCurrentUnit(us);
      await _repo.updateSongUnit(us);
    } catch (e) { state = state.copyWith(error: e.toString()); }
  }

  void _savePlaybackState() {
    final su = state.currentState.currentUnit;
    if (su != null) {
      _storage.savePlaybackState(
        currentSongId: su.id,
        currentPositionMs: state.currentState.position.inMilliseconds,
        isPlaying: state.currentState.isPlaying,
        audioMode: state.currentState.audioMode == AudioMode.original ? 'original' : 'accompaniment',
      );
    } else { _storage.clearPlaybackState(); }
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
      if (su == null) { await _storage.clearPlaybackState(); return null; }
      state = state.copyWith(isLoading: true, clearError: true);
      final seekPos = posMs > 0 ? Duration(milliseconds: posMs) : null;
      await _engine.loadOnly(su, seekPosition: seekPos);
      state = state.copyWith(isLoading: false);
      if (modeStr == 'accompaniment' && audioMode == AudioMode.original) await switchToAccompaniment();
      return songId;
    } catch (e) { return null; }
  }
}

final playerViewModelProvider =
    NotifierProvider<PlayerNotifier, PlayerState>(PlayerNotifier.new);
