import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' as mk;

import '../models/display_mode.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../models/source_collection.dart';
import '../models/source_origin.dart';
import 'notification_service.dart';
import 'platform_media_player.dart';
import 'thumbnail_cache.dart';

/// Audio mode for playback
enum AudioMode { original, accompaniment }

/// Playback state for the player engine
class PlaybackState {
  const PlaybackState({
    this.currentUnit,
    this.isPlaying = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.activeDisplaySource,
    this.activeAudioSource,
    this.activeHoverSource,
    this.audioMode = AudioMode.original,
    this.preferredAudioMode = AudioMode.original,
    this.status = PlaybackStatus.idle,
    this.errorMessage,
    this.volume = 1.0,
    this.muted = false,
  });
  final SongUnit? currentUnit;
  final bool isPlaying;
  final Duration position;
  final Duration duration;
  final Source? activeDisplaySource;
  final Source? activeAudioSource;
  final Source? activeHoverSource;
  final AudioMode audioMode;

  /// The user's audio mode preference (priority).
  ///
  /// Unlike [audioMode] (which reflects what is actually playing after
  /// fallback), this keeps the user's selection: when the preferred mode's
  /// source is unavailable, playback falls back to the other mode but the
  /// preference survives for the next song unit.
  final AudioMode preferredAudioMode;
  final PlaybackStatus status;
  final String? errorMessage;

  /// User volume (0..1). Shared between local playback and casting.
  final double volume;

  /// Whether the user muted output. Applied on top of [volume].
  final bool muted;

  PlaybackState copyWith({
    SongUnit? currentUnit,
    bool? isPlaying,
    Duration? position,
    Duration? duration,
    Source? activeDisplaySource,
    Source? activeAudioSource,
    Source? activeHoverSource,
    AudioMode? audioMode,
    AudioMode? preferredAudioMode,
    PlaybackStatus? status,
    String? errorMessage,
    bool clearError = false,
    double? volume,
    bool? muted,
  }) {
    return PlaybackState(
      currentUnit: currentUnit ?? this.currentUnit,
      isPlaying: isPlaying ?? this.isPlaying,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      activeDisplaySource: activeDisplaySource ?? this.activeDisplaySource,
      activeAudioSource: activeAudioSource ?? this.activeAudioSource,
      activeHoverSource: activeHoverSource ?? this.activeHoverSource,
      audioMode: audioMode ?? this.audioMode,
      preferredAudioMode: preferredAudioMode ?? this.preferredAudioMode,
      status: status ?? this.status,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      volume: volume ?? this.volume,
      muted: muted ?? this.muted,
    );
  }

  /// Returns a copy with [activeDisplaySource] explicitly cleared.
  ///
  /// [copyWith] cannot express "set to null" (null means "keep the previous
  /// value" there), so this is required when a display source must be
  /// dropped from the state — e.g. when the display mode no longer allows
  /// one (disabled/hidden, or image-only with no image sources).
  PlaybackState withoutDisplaySource() => PlaybackState(
        currentUnit: currentUnit,
        isPlaying: isPlaying,
        position: position,
        duration: duration,
        activeDisplaySource: null,
        activeAudioSource: activeAudioSource,
        activeHoverSource: activeHoverSource,
        audioMode: audioMode,
        preferredAudioMode: preferredAudioMode,
        status: status,
        errorMessage: errorMessage,
        volume: volume,
        muted: muted,
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackState &&
          runtimeType == other.runtimeType &&
          currentUnit?.id == other.currentUnit?.id &&
          isPlaying == other.isPlaying &&
          position == other.position &&
          duration == other.duration &&
          audioMode == other.audioMode &&
          preferredAudioMode == other.preferredAudioMode &&
          status == other.status &&
          volume == other.volume &&
          muted == other.muted;

  @override
  int get hashCode => Object.hash(
    currentUnit?.id,
    isPlaying,
    position,
    duration,
    audioMode,
    preferredAudioMode,
    status,
    volume,
    muted,
  );
}

/// Player Engine - manages playback of Song Units
/// Handles source selection, audio/accompaniment switching, and output routing
class PlayerEngine {
  /// Creates a PlayerEngine with the given media players.
  /// If not provided, uses MockAudioMediaPlayer for both audio and video (for testing).
  /// For production, use PlayerEngine.withRealPlayers() or inject real players.
  PlayerEngine({
    PlatformMediaPlayer? audioPlayer,
    PlatformMediaPlayer? videoPlayer,
    NotificationService? notificationService,
  }) : _audioPlayer = audioPlayer ?? MockAudioMediaPlayer(),
       _videoPlayer = videoPlayer ?? MockAudioMediaPlayer(),
       _notificationService = notificationService {
    _setupListeners();
  }

  /// Creates a PlayerEngine with real media_kit players for production use.
  factory PlayerEngine.withRealPlayers({
    NotificationService? notificationService,
  }) {
    return PlayerEngine(
      audioPlayer: MediaKitPlayer(),
      videoPlayer: MediaKitPlayer(),
      notificationService: notificationService,
    );
  }
  final PlatformMediaPlayer _audioPlayer;
  final PlatformMediaPlayer _videoPlayer;
  final NotificationService? _notificationService;

  /// The underlying media_kit Player for video rendering.
  /// Returns null if the video player is not a MediaKitPlayer (e.g. in tests).
  mk.Player? get videoNativePlayer {
    final vp = _videoPlayer;
    return vp is MediaKitPlayer ? vp.nativePlayer : null;
  }

  final StreamController<PlaybackState> _stateController =
      StreamController<PlaybackState>.broadcast();

  PlaybackState _currentState = const PlaybackState();
  SongUnit? _currentUnit;
  StreamSubscription<MediaPlayerState>? _audioSubscription;
  StreamSubscription<MediaPlayerState>? _videoSubscription;

  /// Whether the active audio source is the video's linked extracted audio.
  /// When true, video plays with its native audio and the separate audio player is suppressed.
  bool _isVideoAudioActive = false;

  /// User volume (0..1), mirrored into [PlaybackState.volume].
  double _volume = 1.0;

  /// User mute flag, mirrored into [PlaybackState.muted].
  bool _muted = false;

  /// Current display mode for filtering display sources
  DisplayMode _displayMode = DisplayMode.enabled;

  /// Audio mode to use when a new song unit starts playing. Seeded from the
  /// room's persisted settings at startup and updated whenever the user
  /// switches mode, so the choice survives song changes and app restarts.
  AudioMode _preferredAudioMode = AudioMode.original;

  /// Current audio source offset (for accompaniment offset handling)
  /// This is used to convert between file position and logical timeline position
  Duration _currentAudioOffset = Duration.zero;

  /// When true, suppress position/playing state updates from audio player.
  /// Used during mode/source switches to prevent the seek bar from blinking to 0.
  bool _suppressingStateUpdates = false;

  /// Separate throttle for notification updates (independent of position updates).
  DateTime _lastNotificationUpdate = DateTime(2000);
  static const _notificationThrottle = Duration(milliseconds: 1000);

  /// Stream of playback state updates
  Stream<PlaybackState> get stateStream => _stateController.stream;

  /// Current playback state
  PlaybackState get currentState => _currentState;

  /// Current playback position
  Duration get currentPosition => _currentState.position;

  /// Total duration (audio source is authoritative)
  Duration get duration => _currentState.duration;

  /// Read-only snapshot of the active display source, for cast hand-off.
  ///
  /// Returns null when nothing is loaded or the active source is not a
  /// local file / URL (e.g. API or remote-proxy origins, which the cast
  /// media server cannot hand off yet).
  PlayerCastInfo? currentDisplaySource() {
    final active = _currentState.activeDisplaySource;
    if (active is! DisplaySource) return null;
    final info = switch (active.origin) {
      LocalFileOrigin(path: final p) => PlayerCastInfo(
        kind: 'local',
        pathOrUrl: p,
        videoOffsetMs: active.offset.inMilliseconds,
        durationMs: active.duration?.inMilliseconds ?? 0,
        audioPathOrUrl: _castAudioPathOrUrl(p),
      ),
      UrlOrigin(url: final u) => PlayerCastInfo(
        kind: 'url',
        pathOrUrl: u,
        videoOffsetMs: active.offset.inMilliseconds,
        durationMs: active.duration?.inMilliseconds ?? 0,
        audioPathOrUrl: _castAudioPathOrUrl(u),
      ),
      _ => null,
    };
    return info;
  }

  /// The active audio source's local path or URL for a cast audio remap,
  /// or null when it is not a separate, hand-off-able source.
  ///
  /// Mirrors the Rust rule (`want_audio_remap` in
  /// `ffi_beadline/src/api/cast_api.rs`): the remap only applies when the
  /// active audio is a *different* local file or URL than the display source
  /// — the video's own embedded track needs no remap, and API/remote origins
  /// cannot be handed to ffmpeg as an input.
  String? _castAudioPathOrUrl(String displayPathOrUrl) {
    final active = _currentState.activeAudioSource;
    if (active == null) return null;
    final audio = switch (active.origin) {
      LocalFileOrigin(path: final p) => p,
      UrlOrigin(url: final u) => u,
      _ => null,
    };
    if (audio == null || audio == displayPathOrUrl) return null;
    return audio;
  }

  /// Determine if the active audio source is the video's linked audio.
  /// If so, unmute video player and suppress the separate audio player.
  /// Otherwise, mute video player and play audio normally.
  Future<void> _updateVideoMuteState() async {
    final activeAudio = _currentState.activeAudioSource;
    final activeDisplay = _currentState.activeDisplaySource;

    if (activeAudio is AudioSource &&
        activeDisplay is DisplaySource &&
        activeDisplay.displayType == DisplayType.video &&
        activeAudio.linkedVideoSourceId != null &&
        activeAudio.linkedVideoSourceId == activeDisplay.id) {
      // Video's own audio is selected - unmute video, suppress audio player
      _isVideoAudioActive = true;
    } else if (activeAudio == null &&
        activeDisplay is DisplaySource &&
        activeDisplay.displayType == DisplayType.video) {
      // No separate audio source - video handles its own audio
      _isVideoAudioActive = false;
    } else {
      // Different audio source - mute video, play audio normally
      _isVideoAudioActive = false;
    }
    await _applyCurrentRouting();
  }

  /// User-facing volume (0..1). Shared between local playback and casting.
  double get volume => _currentState.volume;

  /// Whether the user muted output. Applied on top of [volume].
  bool get muted => _currentState.muted;

  /// Sets the user volume. A value > 0 also unmutes.
  Future<void> setVolume(double value) async {
    final v = value.clamp(0.0, 1.0);
    _volume = v;
    if (v > 0) _muted = false;
    await _applyCurrentRouting();
    _updateState(_currentState.copyWith(volume: _volume, muted: _muted));
  }

  /// Mutes or unmutes output. Unmuting restores the last non-zero volume.
  Future<void> setMuted(bool muted) async {
    _muted = muted;
    if (!muted && _volume <= 0) _volume = 1.0;
    await _applyCurrentRouting();
    _updateState(_currentState.copyWith(volume: _volume, muted: _muted));
  }

  /// Re-applies volume/mute to whichever player owns audio output under the
  /// current routing decision (video for linked audio, audio otherwise).
  Future<void> _applyCurrentRouting() async {
    final activeAudio = _currentState.activeAudioSource;
    final activeDisplay = _currentState.activeDisplaySource;
    final videoOwnsAudio =
        (activeAudio is AudioSource &&
            activeDisplay is DisplaySource &&
            activeDisplay.displayType == DisplayType.video &&
            activeAudio.linkedVideoSourceId != null &&
            activeAudio.linkedVideoSourceId == activeDisplay.id) ||
        (activeAudio == null &&
            activeDisplay is DisplaySource &&
            activeDisplay.displayType == DisplayType.video);
    await _applyVolumeRouting(
      videoPlaysAudio: videoOwnsAudio,
      audioPlays: !videoOwnsAudio,
    );
  }

  /// Applies the user volume/mute to the players. Null parameters leave the
  /// corresponding player untouched.
  Future<void> _applyVolumeRouting({
    bool? videoPlaysAudio,
    bool? audioPlays,
  }) async {
    final effective = _muted ? 0.0 : _volume;
    if (videoPlaysAudio != null) {
      await _videoPlayer.setVolume(videoPlaysAudio ? effective : 0);
    }
    if (audioPlays != null) {
      await _audioPlayer.setVolume(audioPlays ? effective : 0);
    }
  }

  void _setupListeners() {
    _audioSubscription = _audioPlayer.stateStream.listen(_onAudioStateChanged);
    _videoSubscription = _videoPlayer.stateStream.listen(_onVideoStateChanged);
  }

  void _onAudioStateChanged(MediaPlayerState state) {
    if (_isVideoAudioActive && state.status != PlaybackStatus.error) return;
    if (_suppressingStateUpdates) return;

    final newDuration =
        (state.duration != Duration.zero &&
            state.duration != const Duration(minutes: 3))
        ? state.duration
        : _currentState.duration;

    final logicalPosition = state.position + _currentAudioOffset;

    _updateState(
      _currentState.copyWith(
        position: logicalPosition,
        duration: newDuration,
        isPlaying: state.status == PlaybackStatus.playing,
        status: state.status,
        errorMessage: state.errorMessage,
      ),
    );
  }

  void _onVideoStateChanged(MediaPlayerState state) {
    // When video is the sole audio source (linked audio track), the video
    // player's state is authoritative for position, playing status, duration,
    // completion, and errors - because the audio player is muted and idle.
    if (_isVideoAudioActive) {
      final now = DateTime.now();

      final newDuration =
          (state.duration != Duration.zero &&
              state.duration != const Duration(minutes: 3))
          ? state.duration
          : _currentState.duration;

      // Throttle notification updates to avoid per-frame platform calls.
      final shouldNotify =
          now.difference(_lastNotificationUpdate) >= _notificationThrottle;
      if (shouldNotify) _lastNotificationUpdate = now;

      _updateState(
        _currentState.copyWith(
          position: state.position,
          duration: newDuration,
          isPlaying: state.status == PlaybackStatus.playing,
          status: state.status,
          errorMessage: state.errorMessage,
        ),
        skipNotificationUpdate: !shouldNotify,
      );
      return;
    }

    // When audio and video are separate, the audio player is authoritative.
    // Video state is only used for display rendering - continuous seeking
    // on every state change would cause lag, so sync-seeking is handled
    // explicitly in seekTo(), play(), and _reloadDisplaySource().
  }

  void _updateState(
    PlaybackState newState, {
    bool skipNotificationUpdate = false,
  }) {
    _currentState = newState;
    if (!_stateController.isClosed) {
      _stateController.add(newState);
    }

    // Skip notification on high-frequency position updates from video
    // to avoid per-frame platform calls. Other callers always notify.
    if (skipNotificationUpdate) return;

    _updateNotification().catchError((Object error) {
      debugPrint('PlayerEngine: Notification update error: $error');
    });
  }

    /// Clear any reported playback error (e.g. banner dismissal). Clears the
  /// underlying platform players too, otherwise the next state tick
  /// re-derives the same error and the banner would reappear immediately.
  void clearError() {
    _audioPlayer.clearError();
    _videoPlayer.clearError();
    if (_currentState.errorMessage == null) return;
    _updateState(_currentState.copyWith(clearError: true));
  }

  /// Update the notification based on current playback state
  Future<void> _updateNotification() async {
    if (_notificationService == null) return;

    final unit = _currentState.currentUnit;
    if (unit == null) {
      // No song playing, hide notification
      debugPrint('PlayerEngine: Hiding notification (no song playing)');
      await _notificationService.hideNotification();
      return;
    }

    // Show notification with current song info
    final title = unit.metadata.title.isNotEmpty
        ? unit.metadata.title
        : 'Unknown Title';
    final artist = unit.metadata.artists.isNotEmpty
        ? unit.metadata.artists.join(', ')
        : 'Unknown Artist';

    // debugPrint('PlayerEngine: Updating notification - title: $title, isPlaying: ${_currentState.isPlaying}, position: ${_currentState.position.inMilliseconds}ms');

    // Get thumbnail path if available
    String? thumbnailPath;
    if (unit.metadata.thumbnailSourceId != null) {
      try {
        thumbnailPath = await ThumbnailCache.instance.getThumbnail(
          unit.metadata.thumbnailSourceId!,
        );
      } catch (e) {
        debugPrint(
          'PlayerEngine: Failed to get thumbnail for notification: $e',
        );
      }
    }

    // Get position and duration in milliseconds
    final position = _currentState.position.inMilliseconds;
    final duration = _currentState.duration.inMilliseconds;

    await _notificationService.showNotification(
      title: title,
      artist: artist,
      isPlaying: _currentState.isPlaying,
      thumbnailPath: thumbnailPath,
      position: position > 0 ? position : null,
      duration: duration > 0 ? duration : null,
    );

    // debugPrint('PlayerEngine: Notification updated successfully');
  }

  /// Set display mode for filtering display sources
  void setDisplayMode(DisplayMode mode) {
    if (_displayMode == mode) return;
    _displayMode = mode;
    // If currently playing, reload display source with new mode
    if (_currentUnit != null) {
      _reloadDisplaySource();
    }
  }

  /// Reload display source with current display mode
  Future<void> _reloadDisplaySource() async {
    if (_currentUnit == null) return;

    // Stop current video before loading the new source.
    await _videoPlayer.stop();

    final displaySource = await _tryLoadDisplaySourceWithFallback(
      _currentUnit!.sources,
      _currentUnit!.preferences.preferredDisplaySourceId,
    );

    if (displaySource == null) {
      // The current mode (disabled/hidden, or image-only with no image
      // sources) no longer yields a display source. Drop the stale source
      // from state so the UI shows "no display source" truthfully instead
      // of a dead video surface. (copyWith cannot clear it: null keeps the
      // previous value.)
      _updateState(_currentState.withoutDisplaySource());
      return;
    }

    // Seek the video to sync with audio BEFORE notifying the UI,
    // so the VideoController is only created once the correct frame is ready.
    final videoOffset = displaySource.offset;
    final currentPosition = _audioPlayer.isPlaying
        ? _audioPlayer.currentState.position
        : _currentState.position;
    var videoPosition = currentPosition - videoOffset;
    if (videoPosition < Duration.zero) videoPosition = Duration.zero;

    final vp = _videoPlayer;
    if (vp is MediaKitPlayer) {
      await vp.openPaused(seekPosition: videoPosition);
    } else {
      await _videoPlayer.seekTo(videoPosition);
    }

    // Now notify the UI that the display source is ready (at the correct position).
    _updateState(_currentState.copyWith(activeDisplaySource: displaySource));

    await _videoPlayer.play();
  }

  /// Re-open the currently open video so its frames render into the
  /// `VideoController` that is currently attached to the native player.
  ///
  /// media_kit only routes decoded frames to a video output that was
  /// registered when the media was opened. If a `VideoController` is
  /// attached AFTER the media was already opened (app-launch restore that
  /// completes before the display widget builds, or switching back from
  /// image-only mode), no frames reach the Flutter texture and the screen
  /// stays black. Re-opening the media at the correct sync position
  /// re-attaches the output and makes the video visible.
  ///
  /// Re-opens the CURRENTLY ACTIVE display source — not a preference-based
  /// re-selection. `_tryLoadDisplaySourceWithFallback` can pick a different
  /// source than the one the UI is showing (e.g. the previously preferred
  /// image right after a selector switch to video), which would leave the
  /// video surface rendering the wrong — or no — media.
  Future<void> refreshDisplaySurface() async {
    if (_currentUnit == null) return;

    final vp = _videoPlayer;
    if (vp is! MediaKitPlayer) return;

    final displaySource = _currentState.activeDisplaySource;
    if (displaySource is! DisplaySource) return;

    final wasPlaying = vp.isPlaying || _audioPlayer.isPlaying;

    try {
      await vp.stop();

      // Stage the active source, then open it paused at the sync position
      // (openPaused always opens, unlike play() which resumes a stale open).
      await vp.load(displaySource);

      final currentPosition = _audioPlayer.isPlaying
          ? _audioPlayer.currentState.position
          : _currentState.position;
      final videoOffset = displaySource.offset;
      var videoPosition = currentPosition - videoOffset;
      if (videoPosition < Duration.zero) videoPosition = Duration.zero;

      await vp.openPaused(seekPosition: videoPosition);

      if (wasPlaying) await vp.play();
    } catch (e) {
      debugPrint('PlayerEngine: refreshDisplaySurface failed: $e');
    }
  }

  /// Play a Song Unit
  /// Selects sources based on priority and user preferences
  /// If a source fails to load, tries the next available source by priority
  Future<void> play(SongUnit unit) async {
    debugPrint('PlayerEngine: play() called for song: ${unit.metadata.title}');

    // Stop any currently playing media before starting new song
    // This ensures clean state transition and prevents audio overlap
    if (_currentUnit != null) {
      debugPrint(
        'PlayerEngine: Stopping previous playback before switching songs',
      );
      await _audioPlayer.stop();
      await _videoPlayer.stop();
    }

    _currentUnit = unit;

    // Reset audio offset when starting a new song
    // (will be set by the selected audio/accompaniment source)
    _currentAudioOffset = Duration.zero;

    // Select sources based on priority and preferences, with fallback on failure
    final hoverSource = _selectHoverSource(
      unit.sources,
      unit.preferences.preferredHoverSourceId,
    );

    // Try to load audio source with fallback.
    // This will set _currentAudioOffset based on the selected source.
    // Honors the preferred audio mode (from the room's persisted settings).
    // Audio mode is a priority, not a hard switch: when the preferred mode's
    // source is unavailable, fall back to the other mode (and vice versa).
    var audioMode = _preferredAudioMode;
    var audioSource = await _tryLoadAudioSourceWithFallback(
      unit.sources,
      audioMode,
      audioMode == AudioMode.accompaniment
          ? unit.preferences.preferredAccompanimentSourceId
          : unit.preferences.preferredAudioSourceId,
    );
    if (audioSource == null) {
      audioMode = audioMode == AudioMode.accompaniment
          ? AudioMode.original
          : AudioMode.accompaniment;
      audioSource = await _tryLoadAudioSourceWithFallback(
        unit.sources,
        audioMode,
        audioMode == AudioMode.accompaniment
            ? unit.preferences.preferredAccompanimentSourceId
            : unit.preferences.preferredAudioSourceId,
      );
    }

    // Try to load display source with fallback
    final displaySource = await _tryLoadDisplaySourceWithFallback(
      unit.sources,
      unit.preferences.preferredDisplaySourceId,
    );

    // Check if there's any playable source
    if (audioSource == null && displaySource == null) {
      debugPrint('PlayerEngine: No playable sources found');
      _updateState(
        PlaybackState(
          currentUnit: unit,
          activeDisplaySource: displaySource,
          activeAudioSource: audioSource,
          activeHoverSource: hoverSource,
          preferredAudioMode: _preferredAudioMode,
          status: PlaybackStatus.error,
          errorMessage: 'No playable audio or video source found',
        ),
      );
      return;
    }

    // Determine duration from audio source (authoritative)
    final duration = _resolveDuration(unit.sources, audioSource);

    debugPrint('PlayerEngine: Sources loaded, updating state to loading');
    _updateState(
      PlaybackState(
        currentUnit: unit,
        activeDisplaySource: displaySource,
        activeAudioSource: audioSource,
        activeHoverSource: hoverSource,
        audioMode: audioMode,
        preferredAudioMode: _preferredAudioMode,
        duration: duration,
        status: PlaybackStatus.loading,
      ),
    );

    // Determine mute state BEFORE starting playback to avoid any audio burst.
    // When the active audio is the video's linked track, we let the video
    // handle audio and suppress the separate audio player entirely.
    await _updateVideoMuteState();

    // Play audio source - but only if it's not the video's linked track
    // (in that case the video player handles audio)
    if (audioSource != null && !_isVideoAudioActive) {
      debugPrint('PlayerEngine: Starting audio playback');
      await _audioPlayer.play();
    }

    // Play display source (already loaded in _tryLoadDisplaySourceWithFallback)
    if (displaySource != null) {
      // Apply video offset: negative offset means video starts ahead
      // e.g., offset = -7000ms means when audio is at 0, video should be at 7000ms
      final videoOffset = displaySource.offset;
      if (videoOffset != Duration.zero) {
        final videoStartPosition = -videoOffset; // Negate: -(-7000) = 7000
        if (videoStartPosition > Duration.zero) {
          await _videoPlayer.seekTo(videoStartPosition);
        }
      }
      debugPrint('PlayerEngine: Starting video playback');
      await _videoPlayer.play();
    }

    debugPrint('PlayerEngine: play() completed');
  }

  /// Load a Song Unit without starting playback.
  /// Selects sources and resolves duration, but leaves players paused.
  /// If [seekPosition] is provided, seeks both players to the correct position.
  /// Use this for restoring state on app startup so no audio is emitted.
  Future<void> loadOnly(SongUnit unit, {Duration? seekPosition}) async {
    debugPrint(
      'PlayerEngine: loadOnly() called for song: ${unit.metadata.title}',
    );
    _currentUnit = unit;
    _currentAudioOffset = Duration.zero;

    final hoverSource = _selectHoverSource(
      unit.sources,
      unit.preferences.preferredHoverSourceId,
    );

    final audioSource = await _tryLoadAudioSourceWithFallback(
      unit.sources,
      AudioMode.original,
      unit.preferences.preferredAudioSourceId,
    );

    final displaySource = await _tryLoadDisplaySourceWithFallback(
      unit.sources,
      unit.preferences.preferredDisplaySourceId,
    );

    if (audioSource == null && displaySource == null) {
      debugPrint('PlayerEngine: No playable sources found');
      _updateState(
        PlaybackState(
          currentUnit: unit,
          activeDisplaySource: displaySource,
          activeAudioSource: audioSource,
          activeHoverSource: hoverSource,
          preferredAudioMode: _preferredAudioMode,
          status: PlaybackStatus.error,
          errorMessage: 'No playable audio or video source found',
        ),
      );
      return;
    }

    final duration = _resolveDuration(unit.sources, audioSource);

    await _updateVideoMuteState();

    // Calculate seek positions for each player
    Duration? audioSeek;
    Duration? videoSeek;
    if (seekPosition != null && seekPosition > Duration.zero) {
      // Audio file position = logical position - audio offset
      final audioFilePos = seekPosition - _currentAudioOffset;
      audioSeek = audioFilePos >= Duration.zero ? audioFilePos : Duration.zero;

      // Video position = logical position - video offset
      if (displaySource != null) {
        final videoOffset = displaySource.offset;
        final videoPos = seekPosition - videoOffset;
        videoSeek = videoPos >= Duration.zero ? videoPos : Duration.zero;
      } else {
        videoSeek = seekPosition;
      }
    }

    // Open media in players without starting playback, with seek positions
    final audioPlayer = _audioPlayer;
    if (audioSource != null &&
        !_isVideoAudioActive &&
        audioPlayer is MediaKitPlayer) {
      await audioPlayer.openPaused(seekPosition: audioSeek);
    }

    final videoPlayer = _videoPlayer;
    if (displaySource != null && videoPlayer is MediaKitPlayer) {
      await videoPlayer.openPaused(seekPosition: videoSeek);
    }

    _updateState(
      PlaybackState(
        currentUnit: unit,
        activeDisplaySource: displaySource,
        activeAudioSource: audioSource,
        activeHoverSource: hoverSource,
        preferredAudioMode: _preferredAudioMode,
        duration: duration,
        position: seekPosition ?? Duration.zero,
        status: PlaybackStatus.paused,
      ),
    );

    debugPrint('PlayerEngine: loadOnly() completed (paused)');
  }

  /// Try to load an audio source, falling back to next priority source on failure
  Future<Source?> _tryLoadAudioSourceWithFallback(
    SourceCollection sources,
    AudioMode mode,
    String? preferredId,
  ) async {
    if (mode == AudioMode.accompaniment) {
      return _tryLoadAccompanimentSourceWithFallback(sources, preferredId);
    }

    if (sources.audioSources.isEmpty) return null;

    // Get sources sorted by priority
    final sortedSources = List<AudioSource>.from(sources.audioSources)
      ..sort((a, b) => a.priority.compareTo(b.priority));

    // If preferred ID is set, try it first
    if (preferredId != null) {
      final preferred = sortedSources
          .where((s) => s.id == preferredId)
          .firstOrNull;
      if (preferred != null) {
        // Move preferred to front
        sortedSources
          ..remove(preferred)
          ..insert(0, preferred);
      }
    }

    // Try each source until one works
    for (final source in sortedSources) {
      await _audioPlayer.load(source);
      if (_audioPlayer.currentState.status != PlaybackStatus.error) {
        // Set the audio offset for this source
        _currentAudioOffset = source.offset;
        return source;
      }
      // Log the failure and try next
      // ignore: avoid_print
      print('Audio source failed to load: ${source.id}, trying next...');
    }

    return null;
  }

  /// Try to load an accompaniment source, falling back to next priority source on failure
  Future<AccompanimentSource?> _tryLoadAccompanimentSourceWithFallback(
    SourceCollection sources,
    String? preferredId,
  ) async {
    if (sources.accompanimentSources.isEmpty) return null;

    // Get sources sorted by priority
    final sortedSources = List<AccompanimentSource>.from(
      sources.accompanimentSources,
    )..sort((a, b) => a.priority.compareTo(b.priority));

    // If preferred ID is set, try it first
    if (preferredId != null) {
      final preferred = sortedSources
          .where((s) => s.id == preferredId)
          .firstOrNull;
      if (preferred != null) {
        // Move preferred to front
        sortedSources
          ..remove(preferred)
          ..insert(0, preferred);
      }
    }

    // Try each source until one works
    for (final source in sortedSources) {
      await _audioPlayer.load(source);
      if (_audioPlayer.currentState.status != PlaybackStatus.error) {
        return source;
      }
      // Log the failure and try next
      // ignore: avoid_print
      print(
        'Accompaniment source failed to load: ${source.id}, trying next...',
      );
    }

    return null;
  }

  /// Try to load a display source, falling back to next priority source on failure
  Future<DisplaySource?> _tryLoadDisplaySourceWithFallback(
    SourceCollection sources,
    String? preferredId,
  ) async {
    if (sources.displaySources.isEmpty) return null;

    // Filter sources based on display mode
    var availableSources = sources.displaySources;
    if (_displayMode == DisplayMode.imageOnly) {
      // In image-only mode, filter out video sources
      availableSources = availableSources
          .where((s) => s.displayType == DisplayType.image)
          .toList();
      if (availableSources.isEmpty) return null;
    } else if (_displayMode == DisplayMode.disabled ||
        _displayMode == DisplayMode.hidden) {
      // In disabled or hidden mode, return null (no display source)
      return null;
    }

    // Get sources sorted by priority (first occurrence is at ~line 638)
    final sortedSources = List<DisplaySource>.from(availableSources)
      ..sort((a, b) => a.priority.compareTo(b.priority));

    // If preferred ID is set, try it first
    if (preferredId != null) {
      final preferred = sortedSources
          .where((s) => s.id == preferredId)
          .firstOrNull;
      if (preferred != null) {
        // Move preferred to front
        sortedSources
          ..remove(preferred)
          ..insert(0, preferred);
      }
    }

    // Try each source until one works
    for (final source in sortedSources) {
      await _videoPlayer.load(source);
      if (_videoPlayer.currentState.status != PlaybackStatus.error) {
        return source;
      }
      // Log the failure and try next
      // ignore: avoid_print
      print('Display source failed to load: ${source.id}, trying next...');
    }

    return null;
  }

  /// Pause playback
  Future<void> pause() async {
    await _audioPlayer.pause();
    await _videoPlayer.pause();
    _updateState(
      _currentState.copyWith(isPlaying: false, status: PlaybackStatus.paused),
      skipNotificationUpdate: false,
    );
  }

  /// Resume playback
  Future<void> resume() async {
    await _audioPlayer.resume();
    await _videoPlayer.resume();
    _updateState(
      _currentState.copyWith(isPlaying: true, status: PlaybackStatus.playing),
      skipNotificationUpdate: false,
    );
  }

  /// Stop playback
  Future<void> stop() async {
    await _audioPlayer.stop();
    await _videoPlayer.stop();
    _updateState(
      _currentState.copyWith(
        isPlaying: false,
        position: Duration.zero,
        status: PlaybackStatus.stopped,
      ),
      skipNotificationUpdate: false,
    );
  }

  /// Seek to a specific position (logical timeline position)
  /// Applies offset for video/display sources and audio sources
  Future<void> seekTo(Duration position) async {
    // Clamp position to valid range. Without loaded media the state
    // duration is zero; fall back to the song's metadata duration so a
    // seek while idle (e.g. a guest seeking before media finishes
    // loading) keeps its target instead of collapsing to zero.
    var duration = _currentState.duration;
    if (duration == Duration.zero) {
      duration = _currentUnit?.metadata.duration ?? Duration.zero;
    }
    final clampedPosition = position < Duration.zero
        ? Duration.zero
        : (position > duration ? duration : position);

    // Convert logical position to audio file position
    // File position = logical position - offset
    final audioFilePosition = clampedPosition - _currentAudioOffset;
    if (audioFilePosition >= Duration.zero) {
      await _audioPlayer.seekTo(audioFilePosition);
    } else {
      await _audioPlayer.seekTo(Duration.zero);
    }

    // Apply video offset when seeking
    final displaySource = _currentState.activeDisplaySource;
    if (displaySource != null && displaySource is DisplaySource) {
      final videoOffset = displaySource.offset;
      // Video position = audio position - offset
      // e.g., if offset = -7000ms and audio is at 5000ms, video should be at 5000 - (-7000) = 12000ms
      final videoPosition = clampedPosition - videoOffset;
      if (videoPosition >= Duration.zero) {
        await _videoPlayer.seekTo(videoPosition);
      } else {
        // Video hasn't started yet (audio position is before video should start)
        await _videoPlayer.seekTo(Duration.zero);
      }
    } else {
      await _videoPlayer.seekTo(position);
    }

    _updateState(
      _currentState.copyWith(position: clampedPosition),
      skipNotificationUpdate: false,
    );
  }

  /// Set the audio mode to use when the next song unit starts playing.
  ///
  /// Seeded from the room's persisted settings at startup so the user's
  /// original/accompaniment choice survives app restarts.
  void setPreferredAudioMode(AudioMode mode) => _setPreferredAudioMode(mode);

  /// Updates the preferred audio mode and mirrors it into the playback
  /// state so the UI can show the user's selection even when the current
  /// song unit forced a fallback to the other mode.
  void _setPreferredAudioMode(AudioMode mode) {
    if (_preferredAudioMode == mode) return;
    _preferredAudioMode = mode;
    _updateState(_currentState.copyWith(preferredAudioMode: mode));
  }

  /// Set the audio mode (original or accompaniment).
  ///
  /// Audio mode is a priority, not a hard switch: when the target mode's
  /// source is unavailable for the current song unit, playback falls back to
  /// the other mode and the state reflects the *effective* mode. The user's
  /// choice ([_preferredAudioMode]) is retained so the next song that has
  /// the requested mode plays it again.
  ///
  /// Stops, loads the appropriate source, seeks to current position, and
  /// resumes if was playing.
  Future<void> setAudioMode(AudioMode targetMode) async {
    if (_currentUnit == null) return;
    if (_currentState.audioMode == targetMode &&
        _currentState.activeAudioSource != null) {
      // Already playing in the target mode; just refresh the preference.
      _setPreferredAudioMode(targetMode);
      return;
    }

    final unit = _currentUnit!;
    final savedPosition = _currentState.position;
    final wasPlaying = _currentState.isPlaying;
    final savedDisplaySource = _currentState.activeDisplaySource;
    final savedHoverSource = _currentState.activeHoverSource;
    final savedDuration = _currentState.duration;

    _suppressingStateUpdates = true;
    try {
      // Stop current audio (suppressed from propagating to UI)
      await _audioPlayer.stop();

      // Load the target mode's source; when unavailable, fall back to the
      // other mode.
      var effectiveMode = targetMode;
      var source = await _tryLoadAudioSourceWithFallback(
        unit.sources,
        targetMode,
        targetMode == AudioMode.accompaniment
            ? unit.preferences.preferredAccompanimentSourceId
            : unit.preferences.preferredAudioSourceId,
      );
      if (source == null) {
        effectiveMode = targetMode == AudioMode.accompaniment
            ? AudioMode.original
            : AudioMode.accompaniment;
        source = await _tryLoadAudioSourceWithFallback(
          unit.sources,
          effectiveMode,
          effectiveMode == AudioMode.accompaniment
              ? unit.preferences.preferredAccompanimentSourceId
              : unit.preferences.preferredAudioSourceId,
        );
      }

      if (source == null) {
        _updateState(
          _currentState.copyWith(
            status: PlaybackStatus.error,
            errorMessage: 'No audio source available',
          ),
        );
        return;
      }

      // Remember the choice for subsequently started songs — even when this
      // song forced a fallback to the other mode.
      _preferredAudioMode = targetMode;

      // Emit state with the effective mode and preserved position (no blink)
      _updateState(
        _currentState.copyWith(
          activeAudioSource: source,
          audioMode: effectiveMode,
          preferredAudioMode: targetMode,
          activeDisplaySource: savedDisplaySource,
          activeHoverSource: savedHoverSource,
          duration: savedDuration,
          position: savedPosition,
          isPlaying: wasPlaying,
          status: wasPlaying ? PlaybackStatus.playing : PlaybackStatus.paused,
        ),
      );

      await _updateVideoMuteState();

      final filePos = savedPosition - _currentAudioOffset;
      final seekTarget = filePos >= Duration.zero ? filePos : Duration.zero;

      final ap = _audioPlayer;
      if (ap is MediaKitPlayer) {
        if (wasPlaying && !_isVideoAudioActive) {
          await ap.openPaused(seekPosition: seekTarget);
          await ap.play();
        } else {
          await ap.openPaused(seekPosition: seekTarget);
        }
      } else {
        await ap.play();
        if (seekTarget > Duration.zero) {
          await ap.seekTo(seekTarget);
        }
        if (!wasPlaying) {
          await ap.stop();
        }
      }
    } finally {
      _suppressingStateUpdates = false;
    }
  }

  /// Switch to accompaniment audio (delegates to setAudioMode).
  Future<void> switchToAccompaniment() async =>
      setAudioMode(AudioMode.accompaniment);

  /// Switch to original audio (delegates to setAudioMode).
  Future<void> switchToOriginal() async => setAudioMode(AudioMode.original);

  /// Switch to a specific accompaniment source during playback.
  Future<void> switchAccompanimentSource(AccompanimentSource source) async {
    await _reloadActiveSource(source, AudioMode.accompaniment);
  }

  /// Switch to a specific audio source during playback.
  Future<void> switchAudioSource(AudioSource source) async {
    await _reloadActiveSource(source, AudioMode.original);
  }

  /// Switch to a specific hover (lyrics) source.
  Future<void> switchHoverSource(HoverSource source) async {
    _updateState(_currentState.copyWith(activeHoverSource: source));
  }

  /// Reload the active audio source preserving position and playback state.
  Future<void> _reloadActiveSource(Source source, AudioMode mode) async {
    if (_currentUnit == null) return;

    final savedPosition = _currentState.position;
    final wasPlaying = _currentState.isPlaying;
    final savedDuration = _currentState.duration;

    _suppressingStateUpdates = true;
    try {
      await _audioPlayer.stop();
      await _audioPlayer.load(source);
      if (_audioPlayer.currentState.status == PlaybackStatus.error) {
        _updateState(
          _currentState.copyWith(
            status: PlaybackStatus.error,
            errorMessage: 'Failed to load source',
          ),
        );
        return;
      }

      _currentAudioOffset = (source is AudioSource)
          ? source.offset
          : Duration.zero;

      _updateState(
        _currentState.copyWith(
          activeAudioSource: source,
          audioMode: mode,
          duration: savedDuration,
          position: savedPosition,
          isPlaying: wasPlaying,
          status: wasPlaying ? PlaybackStatus.playing : PlaybackStatus.paused,
        ),
      );

      await _updateVideoMuteState();

      final filePos = savedPosition - _currentAudioOffset;
      final seekTarget = filePos >= Duration.zero ? filePos : Duration.zero;

      final ap = _audioPlayer;
      if (ap is MediaKitPlayer) {
        if (wasPlaying && !_isVideoAudioActive) {
          await ap.openPaused(seekPosition: seekTarget);
          await ap.play();
        } else {
          await ap.openPaused(seekPosition: seekTarget);
        }
      } else {
        await ap.play();
        if (seekTarget > Duration.zero) {
          await ap.seekTo(seekTarget);
        }
        if (!wasPlaying) {
          await ap.stop();
        }
      }
    } finally {
      _suppressingStateUpdates = false;
    }
  }

  /// Update the current song unit reference without reloading playback
  /// Used when metadata changes but sources remain the same
  void updateCurrentUnit(SongUnit unit) {
    if (_currentUnit?.id == unit.id) {
      _currentUnit = unit;
      _updateState(_currentState.copyWith(currentUnit: unit));
    }
  }

  /// Switch display source during playback
  /// Maintains playback position during switch, applying offset
  Future<void> switchDisplaySource(DisplaySource source) async {
    if (_currentUnit == null) return;

    final audioPosition = _audioPlayer.position;
    final wasPlaying = _videoPlayer.isPlaying;

    // Stop current video
    await _videoPlayer.stop();

    // Load new display source
    await _videoPlayer.load(source);

    // Apply offset when seeking to current position
    final videoOffset = source.offset;
    final videoPosition = audioPosition - videoOffset;
    final target = videoPosition >= Duration.zero
        ? videoPosition
        : Duration.zero;

    // Open the media even when paused: `load()` only stages the path and
    // `play()` early-returns on a stale open (e.g. an image opened in the
    // video player) — without this, a paused switch never opens the media
    // and the surface stays black until the user hits play.
    final vp = _videoPlayer;
    if (vp is MediaKitPlayer) {
      await vp.openPaused(seekPosition: target);
    } else {
      await _videoPlayer.seekTo(target);
    }

    if (wasPlaying) {
      await _videoPlayer.play();
    }

    _updateState(
      _currentState.copyWith(
        activeDisplaySource: source,
        position: audioPosition,
      ),
      skipNotificationUpdate: false,
    );

    // Update video mute state based on new display source
    await _updateVideoMuteState();
  }

  /// Select display source based on priority and user preference
  /// If preferredId is set and exists, use it; otherwise use highest priority
  /// Filters out video sources when in image-only mode
  DisplaySource? _selectDisplaySource(
    SourceCollection sources, [
    String? preferredId,
  ]) {
    if (sources.displaySources.isEmpty) return null;

    // Filter sources based on display mode
    var availableSources = sources.displaySources;
    if (_displayMode == DisplayMode.imageOnly) {
      // In image-only mode, filter out video sources
      availableSources = availableSources
          .where((s) => s.displayType == DisplayType.image)
          .toList();
      if (availableSources.isEmpty) return null;
    } else if (_displayMode == DisplayMode.disabled ||
        _displayMode == DisplayMode.hidden) {
      // In disabled or hidden mode, do not load any display source.
      return null;
    }

    // If preferred ID is set, try to find it in available sources
    if (preferredId != null) {
      final preferred = availableSources
          .where((s) => s.id == preferredId)
          .firstOrNull;
      if (preferred != null) return preferred;
    }

    // Fall back to priority-based selection from available sources
    final sorted = List<DisplaySource>.from(availableSources)
      ..sort((a, b) => a.priority.compareTo(b.priority));

    return sorted.first;
  }

  /// Select accompaniment source based on priority and user preference
  AccompanimentSource? _selectAccompanimentSource(
    SourceCollection sources, [
    String? preferredId,
  ]) {
    if (sources.accompanimentSources.isEmpty) return null;

    // If preferred ID is set, try to find it
    if (preferredId != null) {
      final preferred = sources.accompanimentSources
          .where((s) => s.id == preferredId)
          .firstOrNull;
      if (preferred != null) return preferred;
    }

    // Fall back to priority-based selection
    final sorted = List<AccompanimentSource>.from(sources.accompanimentSources)
      ..sort((a, b) => a.priority.compareTo(b.priority));

    return sorted.first;
  }

  /// Select hover source (lyrics) based on priority and user preference
  HoverSource? _selectHoverSource(
    SourceCollection sources, [
    String? preferredId,
  ]) {
    if (sources.hoverSources.isEmpty) return null;

    // If preferred ID is set, try to find it
    if (preferredId != null) {
      final preferred = sources.hoverSources
          .where((s) => s.id == preferredId)
          .firstOrNull;
      if (preferred != null) return preferred;
    }

    // Fall back to priority-based selection
    final sorted = List<HoverSource>.from(sources.hoverSources)
      ..sort((a, b) => a.priority.compareTo(b.priority));

    return sorted.first;
  }

  /// Resolve duration - audio source is authoritative
  /// Falls back to other sources if audio duration is not available
  Duration _resolveDuration(SourceCollection sources, Source? audioSource) {
    // Audio source duration is authoritative
    if (audioSource != null) {
      final audioDuration = audioSource.getDuration();
      if (audioDuration != null) {
        return audioDuration;
      }
    }

    // Fallback to accompaniment source
    final accompaniment = _selectAccompanimentSource(sources);
    if (accompaniment != null) {
      final accDuration = accompaniment.getDuration();
      if (accDuration != null) {
        return accDuration;
      }
    }

    // Fallback to display source
    final display = _selectDisplaySource(sources);
    if (display != null) {
      final displayDuration = display.getDuration();
      if (displayDuration != null) {
        return displayDuration;
      }
    }

    // Default duration
    return const Duration(minutes: 3);
  }

  /// Get sources sorted by priority for a given type
  List<Source> getSourcesByPriority(SourceType type) {
    if (_currentUnit == null) return [];

    List<Source> sources;
    switch (type) {
      case SourceType.display:
        sources = List.from(_currentUnit!.sources.displaySources);
        break;
      case SourceType.audio:
        sources = List.from(_currentUnit!.sources.audioSources);
        break;
      case SourceType.accompaniment:
        sources = List.from(_currentUnit!.sources.accompanimentSources);
        break;
      case SourceType.hover:
        sources = List.from(_currentUnit!.sources.hoverSources);
        break;
    }

    sources.sort((a, b) => a.priority.compareTo(b.priority));
    return sources;
  }

  /// Check if audio and accompaniment are mutually exclusive
  /// Returns true if only one is active at a time
  bool isAudioAccompanimentMutuallyExclusive() {
    final activeSource = _currentState.activeAudioSource;
    if (activeSource == null) return true;

    // Check that active source is either audio OR accompaniment, not both
    final isAudio = activeSource is AudioSource;
    final isAccompaniment = activeSource is AccompanimentSource;

    return isAudio != isAccompaniment; // XOR - exactly one should be true
  }

  /// Release resources
  Future<void> dispose() async {
    await _audioSubscription?.cancel();
    await _videoSubscription?.cancel();
    await _audioPlayer.dispose();
    await _videoPlayer.dispose();
    await _stateController.close();
  }
}

/// Immutable snapshot of the active display source for cast hand-off.
/// Kept plain (no freezed) so `player_engine.dart` stays dependency-free.
class PlayerCastInfo {
  const PlayerCastInfo({
    required this.kind,
    required this.pathOrUrl,
    required this.videoOffsetMs,
    this.durationMs = 0,
    this.audioPathOrUrl,
  });

  /// `"local"` → [pathOrUrl] is a file path; `"url"` → a remote URL.
  final String kind;
  final String pathOrUrl;

  /// Display-source offset in milliseconds (video timeline vs audio timeline).
  final int videoOffsetMs;

  /// Display source duration when known, else 0.
  final int durationMs;

  /// Local path or URL of the active audio source when it differs from
  /// [pathOrUrl] (accompaniment / separate audio) and can be handed to the
  /// cast transcode as a second ffmpeg input; null uses the display source's
  /// own audio track. Mirrors `want_audio_remap` in
  /// `ffi_beadline/src/api/cast_api.rs`.
  final String? audioPathOrUrl;

  /// True when the display source is a non-empty local file path.
  bool get isLocalFile => kind == 'local' && pathOrUrl.isNotEmpty;
}
