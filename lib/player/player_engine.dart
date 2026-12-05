import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' as mk;

import '../models/display_mode.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../models/source_collection.dart';
import '../models/source_origin.dart';
import 'notification_service.dart';
import 'platform_media_player.dart';
import 'playback_policy.dart';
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
    PlaybackPolicy? policy,
  }) : _audioPlayer = audioPlayer ?? MockAudioMediaPlayer(),
       _videoPlayer = videoPlayer ?? MockAudioMediaPlayer(),
       _policy = policy ?? policyFactory(),
       _notificationService = notificationService {
    _setupListeners();
  }

  /// Tests override this: the FRB library is not loaded under `flutter test`.
  /// Production always uses the Rust policy.
  @visibleForTesting
  static PlaybackPolicy Function() policyFactory = RustPlaybackPolicy.new;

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
  final PlaybackPolicy _policy;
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

  /// Whether [_currentUnit] is currently open in the local players.
  ///
  /// A cast song switch selects sources with `openPlayers: false` so libmpv
  /// is never asked to open a file the TV is about to play. If the cast then
  /// ends, the local players still hold the previous song and must be
  /// reopened before playback can be handed back to the phone.
  bool _localPlayersLoaded = true;
  StreamSubscription<MediaPlayerState>? _audioSubscription;
  StreamSubscription<MediaPlayerState>? _videoSubscription;

  /// Whether the active audio source is the video's linked extracted audio.
  /// When true, video plays with its native audio and the separate audio player is suppressed.
  bool _isVideoAudioActive = false;

  /// Song timeline = the video player's timeline + this offset. Non-zero when
  /// the video player is the clock and the display source carries an intro
  /// offset (the video's media time is `song - offset`).
  Duration _videoTimelineOffset = Duration.zero;

  /// Whether the video player's duration is the song's. False when an external
  /// audio track defines the song length (the video may end earlier and hold
  /// its last frame).
  bool _videoDurationIsAuthoritative = true;

  /// The external audio track currently attached to the video player.
  String? _externalAudioUri;

  /// Last frame of the outgoing video, shown while the next media opens.
  final ValueNotifier<ui.Image?> displayFreezeFrame = ValueNotifier(null);
  ui.Image? _freezeFrameImage;
  bool _freezeFramePending = false;
  Duration? _freezeFrameUntil;
  bool _disposed = false;

  /// Operations that stop/open the video player, serialized.
  ///
  /// `refreshDisplaySurface()` (runs when the `VideoController` is created)
  /// and a song open can otherwise interleave two stop/load/open sequences;
  /// libmpv then reports `moov atom not found` and the surface ends up without
  /// the right media.
  Future<void> _videoOps = Future<void>.value();

  Future<T> _serializeVideo<T>(Future<T> Function() op) {
    final next = _videoOps.then((_) => op());
    _videoOps = next.then((_) {}, onError: (_) {});
    return next;
  }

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

  /// Whether the local players hold the current unit and can be resumed
  /// without reopening. False after a cast-path `loadOnly(openPlayers:false)`.
  bool get localPlayersLoaded => _localPlayersLoaded;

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
        audioOffsetMs: _castAudioOffsetMs(p),
        lyricOffsetMs: _castLyricOffsetMs(),
      ),
      UrlOrigin(url: final u) => PlayerCastInfo(
        kind: 'url',
        pathOrUrl: u,
        videoOffsetMs: active.offset.inMilliseconds,
        durationMs: active.duration?.inMilliseconds ?? 0,
        audioPathOrUrl: _castAudioPathOrUrl(u),
        audioOffsetMs: _castAudioOffsetMs(u),
        lyricOffsetMs: _castLyricOffsetMs(),
      ),
      _ => null,
    };
    return info;
  }

  /// The active audio source's local path or URL for a cast audio remap,
  /// or null when it is not a separate, hand-off-able source.
  ///
  /// Mirrors the Rust rule (`prepare_picture_pipeline` in
  /// `ffi_beadline/src/api/cast_api.rs`): the remap only applies when the
  /// active audio is a *different* local file or URL than the display source
  /// — the video's own embedded track needs no remap, and API/remote origins
  /// cannot be used as a separate audio input. The pipeline muxes it in place
  /// of the video's own track (see `Options.accompaniment` in beadline-picture).
  /// The audio source's own alignment, when a remap applies. The app plays it
  /// at `song - offset` (see `_currentAudioOffset`); the cast/export pipeline
  /// must apply the same shift or the TV is a fixed distance off the lyric.
  int _castAudioOffsetMs(String displayPathOrUrl) {
    final active = _currentState.activeAudioSource;
    if (active == null) return 0;
    final path = switch (active.origin) {
      LocalFileOrigin(path: final p) => p,
      UrlOrigin(url: final u) => u,
      _ => null,
    };
    if (path == null || path == displayPathOrUrl) return 0;
    if (active is AudioSource) return active.offset.inMilliseconds;
    if (active is AccompanimentSource) return active.offset.inMilliseconds;
    return 0;
  }

  /// The lyric source's own alignment: the app draws the widgets at
  /// `song - offset` (positive = delay), so the compositor needs it.
  int _castLyricOffsetMs() {
    final hover = _currentState.activeHoverSource;
    return hover is HoverSource ? hover.offset.inMilliseconds : 0;
  }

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

  /// Decide who owns playback, and attach the audio where it belongs.
  ///
  /// One mpv session is preferred: when a video is displayed it becomes the
  /// clock and its own audio track plays. If the selected audio is a *different
  /// file*, it is attached to the same player as an external track, so picture
  /// and sound share one clock and cannot drift. The separate audio player is
  /// only used when there is no video (or the player cannot host tracks, as in
  /// host tests).
  Future<void> _routeAudio() async {
    final activeAudio = _currentState.activeAudioSource;
    final activeDisplay = _currentState.activeDisplaySource;
    final videoDisplay =
        activeDisplay is DisplaySource &&
        activeDisplay.displayType == DisplayType.video;

    final linked =
        videoDisplay &&
        _policy.isLinkedAudio(
          linkedVideoSourceId: activeAudio is AudioSource
              ? activeAudio.linkedVideoSourceId
              : null,
          displayId: activeDisplay.id,
        );

    final host = _videoPlayer is ExternalAudioHost
        ? _videoPlayer as ExternalAudioHost
        : null;

    // AudioSource and AccompanimentSource both carry a file and an offset.
    final audioRef = activeAudio != null
        ? PlaybackAudioRef(
            uri: _sourceUri(activeAudio),
            linked: linked,
            offset: _currentAudioOffset,
          )
        : null;
    final input = PlaybackRouteInput(
      hasVideo: videoDisplay,
      videoOffset: videoDisplay ? activeDisplay.offset : Duration.zero,
      audio: audioRef,
    );

    // The Rust policy decides the owner, the track to attach, the delay and
    // the timeline mapping. This method only applies the decision.
    var decision = _policy.route(input);
    var attached = false;
    if (decision.externalAudioUri != null) {
      if (host != null) {
        attached = await host.attachExternalAudio(
          decision.externalAudioUri!,
          delay: decision.audioDelay,
        );
      }
      if (!attached) {
        // The player cannot host the track (test mock, unsupported origin):
        // re-route as if the audio origin were unusable → two-player fallback.
        decision = _policy.route(
          PlaybackRouteInput(
            hasVideo: videoDisplay,
            videoOffset: videoDisplay ? activeDisplay.offset : Duration.zero,
            audio: PlaybackAudioRef(
              uri: null,
              linked: linked,
              offset: _currentAudioOffset,
            ),
          ),
        );
      }
    }

    if (attached) {
      debugPrint(
        'PlayerEngine: video owns audio (external track, '
        'delay ${decision.audioDelay.inMilliseconds} ms)',
      );
      _externalAudioUri = decision.externalAudioUri;
    } else if (_externalAudioUri != null) {
      _externalAudioUri = null;
      if (host != null) await host.selectEmbeddedAudio();
    }

    _isVideoAudioActive = decision.owner == PlaybackOwner.video;
    _videoTimelineOffset = decision.timelineOffset;
    _videoDurationIsAuthoritative = decision.durationFromVideo;
    await _applyVolumeRouting(
      videoPlaysAudio: _isVideoAudioActive,
      audioPlays: activeAudio != null && !_isVideoAudioActive,
    );
  }

  static String? _sourceUri(Source source) {
    return switch (source.origin) {
      LocalFileOrigin(path: final path) => path,
      UrlOrigin(url: final url) => url,
      _ => null,
    };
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
  /// current routing decision.
  Future<void> _applyCurrentRouting() async {
    await _applyVolumeRouting(
      videoPlaysAudio: _isVideoAudioActive,
      audioPlays: !_isVideoAudioActive,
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

  /// Freshest song position from the player that owns the clock. The UI
  /// snapshot can lag by a notification interval; using it for a switch makes
  /// the new video resume behind the frozen frame ("drag back").
  Duration _liveSongPosition() {
    if (_isVideoAudioActive) {
      return _policy.songPosition(
        _videoPlayer.currentState.position,
        _videoTimelineOffset,
      );
    }
    final audio = _audioPlayer.currentState;
    if (audio.status != PlaybackStatus.idle) {
      return _policy.songPosition(audio.position, _currentAudioOffset);
    }
    return _currentState.position;
  }

  void _onAudioStateChanged(MediaPlayerState state) {
    if (_isVideoAudioActive && state.status != PlaybackStatus.error) return;
    if (_suppressingStateUpdates) return;

    final newDuration =
        (state.duration != Duration.zero &&
            state.duration != const Duration(minutes: 3))
        ? state.duration
        : _currentState.duration;

    final logicalPosition = _policy.songPosition(
      state.position,
      _currentAudioOffset,
    );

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
    // A switch stops/opens video players before the new position is applied;
    // letting those transient 0/stop events through resets the song progress.
    if (_suppressingStateUpdates) return;

    // Hold the outgoing frame until the new video has reached its seek
    // target. A transient 0-position event must not reveal the new surface.
    final freezeUntil = _freezeFrameUntil;
    if (_freezeFramePending) {
      if (state.status == PlaybackStatus.error) {
        _clearFreezeFrame();
      } else if (freezeUntil != null &&
          state.position + const Duration(milliseconds: 250) >= freezeUntil) {
        _releaseFreezeFrameAfterHold();
      }
    }

    // When video is the sole audio source (linked audio track), the video
    // player's state is authoritative for position, playing status, duration,
    // completion, and errors - because the audio player is muted and idle.
    if (_isVideoAudioActive) {
      final now = DateTime.now();

      // With an external audio track the song length comes from that source,
      // not the video (which may be shorter and freeze on its last frame).
      final newDuration =
          _videoDurationIsAuthoritative &&
              state.duration != Duration.zero &&
              state.duration != const Duration(minutes: 3)
          ? state.duration
          : _currentState.duration;

      var logical = _policy.songPosition(
        state.position,
        _videoTimelineOffset,
      );
      if (newDuration > Duration.zero && logical > newDuration) {
        logical = newDuration;
      }

      // Throttle notification updates to avoid per-frame platform calls.
      final shouldNotify =
          now.difference(_lastNotificationUpdate) >= _notificationThrottle;
      if (shouldNotify) _lastNotificationUpdate = now;

      _updateState(
        _currentState.copyWith(
          position: logical,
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

  /// Snapshot the current video frame for the switch transition. The screen
  /// overlays these bytes while the next media opens and seeks.
  Future<void> _captureFreezeFrame() async {
    final vp = _videoPlayer;
    if (vp is! MediaKitPlayer) return;
    final wasSuppressing = _suppressingStateUpdates;
    _suppressingStateUpdates = true;
    try {
      // Freeze the outgoing picture before taking the snapshot. Otherwise the
      // video keeps playing during the screenshot/decode and the frame shown
      // by the overlay is older than the one the user was watching.
      await vp.pause();
      if (_audioPlayer.isPlaying) await _audioPlayer.pause();

      final bytes = await vp.screenshot();
      if (bytes == null || bytes.isEmpty) {
        debugPrint('PlayerEngine: freeze frame unavailable');
        return;
      }
      // Decode before stopping the old video: Image.memory would decode
      // asynchronously after the old surface is already gone, leaving black.
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final image = frame.image;
      codec.dispose();

      if (_disposed) {
        image.dispose();
        return;
      }
      final previous = _freezeFrameImage;
      _freezeFrameImage = image;
      displayFreezeFrame.value = image;
      _freezeFramePending = true;
      _freezeFrameUntil = null;
      debugPrint('PlayerEngine: freeze frame captured (${bytes.length} bytes)');
      // Let the overlay rasterize for one frame before the outgoing surface
      // is torn down; otherwise a black frame can slip through.
      await Future<void>.delayed(const Duration(milliseconds: 60));
      // The overlay has swapped to [image]; the previous image can go.
      if (previous != null) {
        Future<void>.delayed(const Duration(milliseconds: 100), previous.dispose);
      }
    } catch (e) {
      debugPrint('PlayerEngine: freeze frame failed: $e');
    } finally {
      _suppressingStateUpdates = wasSuppressing;
    }
  }

  /// Keep the outgoing frame up briefly after the new video reaches its
  /// target, covering the gap before the first new frame is composited.
  void _releaseFreezeFrameAfterHold() {
    _freezeFramePending = false;
    _freezeFrameUntil = null;
    final image = displayFreezeFrame.value;
    if (image == null) return;
    debugPrint('PlayerEngine: freeze frame holding at target');
    Future<void>.delayed(const Duration(milliseconds: 150), () {
      if (!_disposed && displayFreezeFrame.value == image) {
        _dropFreezeFrame();
      }
    });
  }

  void _dropFreezeFrame() {
    final image = _freezeFrameImage;
    _freezeFrameImage = null;
    if (displayFreezeFrame.value != null) {
      displayFreezeFrame.value = null;
    }
    // Let the overlay rebuild before releasing the texture.
    if (image != null) {
      Future<void>.delayed(const Duration(milliseconds: 100), image.dispose);
    }
  }

  void _clearFreezeFrame() {
    _freezeFramePending = false;
    _freezeFrameUntil = null;
    _dropFreezeFrame();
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
      unawaited(_serializeVideo(_reloadDisplaySource));
    }
  }

  /// Reload display source with current display mode
  Future<void> _reloadDisplaySource() async {
    if (_currentUnit == null) return;

    final wasPlaying = _currentState.isPlaying;
    _clearFreezeFrame();
    _suppressingStateUpdates = true;
    final songPosition = _liveSongPosition();

    try {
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
        _clearFreezeFrame();
        _updateState(_currentState.withoutDisplaySource());
        return;
      }

      final videoPosition =
          _policy
              .seekTargets(
                songPosition: songPosition,
                hasVideo: displaySource.displayType == DisplayType.video,
                videoOffset: displaySource.offset,
                audioOffset: _currentAudioOffset,
              )
              .video ??
          Duration.zero;

      final vp = _videoPlayer;
      if (vp is MediaKitPlayer) {
        await vp.openPaused(seekPosition: videoPosition);
      } else {
        await _videoPlayer.seekTo(videoPosition);
      }

      _updateState(
        _currentState.copyWith(
          activeDisplaySource: displaySource,
          position: songPosition,
          isPlaying: wasPlaying,
          status: wasPlaying ? PlaybackStatus.playing : PlaybackStatus.paused,
        ),
      );

      await _routeAudio();

      // Preserve pause: only resume if the song was playing before the
      // display-mode change.
      if (wasPlaying) {
        if (vp is MediaKitPlayer) {
          await _videoPlayer.resume();
        } else {
          await _videoPlayer.play();
        }
      }
    } finally {
      _suppressingStateUpdates = false;
    }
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
  Future<void> refreshDisplaySurface() =>
      _serializeVideo(_refreshDisplaySurface);

  Future<void> _refreshDisplaySurface() async {
    if (_currentUnit == null) return;

    final vp = _videoPlayer;
    if (vp is! MediaKitPlayer) return;

    final displaySource = _currentState.activeDisplaySource;
    if (displaySource is! DisplaySource) return;

    final wasPlaying = _currentState.isPlaying;
    _clearFreezeFrame();
    _suppressingStateUpdates = true;

    // The stop/open emits transient stopped/0 events; do not let them reset
    // the song's progress while the output is re-attached.
    try {
      await vp.stop();

      // Stage the active source, then open it paused at the sync position
      // (openPaused always opens, unlike play() which resumes a stale open).
      await vp.load(displaySource);
      // The reopen resets mpv's track list; any external audio must re-attach.
      _externalAudioUri = null;

      // The capture paused playback, so the live clock is the frozen instant.
      final videoPosition =
          _policy
              .seekTargets(
                songPosition: _liveSongPosition(),
                hasVideo: true,
                videoOffset: displaySource.offset,
                audioOffset: _currentAudioOffset,
              )
              .video ??
          Duration.zero;

      await vp.openPaused(seekPosition: videoPosition);

      // Re-apply the routing (and the audio delay) before resuming. Use
      // `resume()`: `play()` reopens media whose open is still in flight.
      await _routeAudio();
    } catch (e) {
      debugPrint('PlayerEngine: refreshDisplaySurface failed: $e');
      return;
    } finally {
      _suppressingStateUpdates = false;
    }

    if (wasPlaying) await vp.resume();
  }

  /// Play a Song Unit
  /// Selects sources based on priority and user preferences
  /// If a source fails to load, tries the next available source by priority
  Future<void> play(SongUnit unit) => _serializeVideo(() => _play(unit));

  Future<void> _play(SongUnit unit) async {
    debugPrint('PlayerEngine: play() called for song: ${unit.metadata.title}');

    // Song-unit changes use the normal transition; only a display-source
    // switch pays for the screenshot/freeze frame.
    _clearFreezeFrame();

    // Stop the old players under one suppression window so their stop events
    // do not flash the new song's play/pause control.
    _suppressingStateUpdates = true;
    try {
      if (_currentUnit != null) {
        debugPrint(
          'PlayerEngine: Stopping previous playback before switching songs',
        );
        await _audioPlayer.stop();
        await _videoPlayer.stop();
      }
    } finally {
      _suppressingStateUpdates = false;
    }
    // Until the new sources are opened below, the players no longer match
    // [unit]; a no-source early return must not leave a stale "loaded" flag.
    _localPlayersLoaded = false;

    _currentUnit = unit;

    // Reset audio offset when starting a new song
    // (will be set by the selected audio/accompaniment source)
    _currentAudioOffset = Duration.zero;

    // Select sources based on priority and preferences, with fallback on failure
    final hoverSource = _selectHoverSource(
      unit.sources,
      unit.preferences.preferredHoverSourceId,
    );

    // The policy orders the candidates: preferred mode first, then the other
    // mode when the preferred one cannot load. This also sets the per-source
    // offset for whichever source wins.
    final audioPick = await _loadAudioSelection(
      unit,
      _preferredAudioMode,
      crossModeFallback: true,
      openPlayers: true,
    );
    final audioSource = audioPick.source;
    final audioMode = audioPick.mode ?? _preferredAudioMode;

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

    // The video begins at the policy's seek target for song position zero
    // (negative offsets skip a video intro).
    final videoSeek = displaySource == null
        ? Duration.zero
        : (_policy
                  .seekTargets(
                    songPosition: Duration.zero,
                    hasVideo: displaySource.displayType == DisplayType.video,
                    videoOffset: displaySource.offset,
                    audioOffset: _currentAudioOffset,
                  )
                  .video ??
              Duration.zero);

    // Open the video paused first: mpv only accepts external tracks on open
    // media, and opening also gives the video output its first frames.
    final vp = _videoPlayer;
    _suppressingStateUpdates = true;
    try {
      if (displaySource != null && vp is MediaKitPlayer) {
        await vp.openPaused(
          seekPosition: videoSeek > Duration.zero ? videoSeek : null,
        );
      }

      // Decide who owns playback now that the media is open, so no wrong
      // player emits sound: a video owns its audio (embedded or external).
      await _routeAudio();
    } finally {
      _suppressingStateUpdates = false;
    }

    // Play audio source - but only if it's not the video's linked track
    // (in that case the video player handles audio)
    if (audioSource != null && !_isVideoAudioActive) {
      debugPrint('PlayerEngine: Starting audio playback');
      await _audioPlayer.play();
    }

    // Play display source (already loaded in _tryLoadDisplaySourceWithFallback)
    if (displaySource != null) {
      debugPrint('PlayerEngine: Starting video playback');
      if (vp is MediaKitPlayer) {
        // The media was opened paused above; resume it. `play()` would reopen
        // while that open is still in flight (libmpv: moov atom not found).
        await _videoPlayer.resume();
      } else {
        if (videoSeek > Duration.zero) {
          await _videoPlayer.seekTo(videoSeek);
        }
        await _videoPlayer.play();
      }
    }

    _localPlayersLoaded = true;
    debugPrint('PlayerEngine: play() completed');
  }

  /// Load a Song Unit without starting playback.
  /// Selects sources and resolves duration, but leaves players paused.
  /// If [seekPosition] is provided, seeks both players to the correct position.
  /// Use this for restoring state on app startup so no audio is emitted.
  Future<void> loadOnly(
    SongUnit unit, {
    Duration? seekPosition,
    bool openPlayers = true,
  }) => _serializeVideo(
    () => _loadOnly(unit, seekPosition: seekPosition, openPlayers: openPlayers),
  );

  Future<void> _loadOnly(
    SongUnit unit, {
    Duration? seekPosition,
    bool openPlayers = true,
  }) async {
    debugPrint(
      'PlayerEngine: loadOnly() called for song: ${unit.metadata.title} '
      '(openPlayers=$openPlayers)',
    );
    _currentUnit = unit;
    _currentAudioOffset = Duration.zero;

    final hoverSource = _selectHoverSource(
      unit.sources,
      unit.preferences.preferredHoverSourceId,
    );

    // A cast session only needs the chosen source handed to the Rust
    // pipeline; the TV is the display and no phone-side decoder runs. Opening
    // the same file in libmpv just to discover it, then loading another one,
    // is both wasted work and the path that has crashed libmpv on a media
    // switch. Select from metadata instead and let the cast guard prove the
    // source decodable.
    final audioPick = await _loadAudioSelection(
      unit,
      AudioMode.original,
      // A cast/restore hand-off does not silently switch modes; only `play`
      // and explicit mode switches fall back.
      crossModeFallback: false,
      openPlayers: openPlayers,
    );
    final audioSource = audioPick.source;

    final displaySource = openPlayers
        ? await _tryLoadDisplaySourceWithFallback(
            unit.sources,
            unit.preferences.preferredDisplaySourceId,
          )
        : _selectDisplaySource(
            unit.sources,
            unit.preferences.preferredDisplaySourceId,
          );

    if (audioSource == null && displaySource == null) {
      debugPrint('PlayerEngine: No playable sources found');
      _localPlayersLoaded = false;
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

    // Per-player seek targets come from the policy.
    Duration? audioSeek;
    Duration? videoSeek;
    if (seekPosition != null && seekPosition > Duration.zero) {
      final targets = _policy.seekTargets(
        songPosition: seekPosition,
        hasVideo:
            displaySource is DisplaySource &&
            displaySource.displayType == DisplayType.video,
        videoOffset: displaySource?.offset ?? Duration.zero,
        audioOffset: _currentAudioOffset,
      );
      audioSeek = targets.audio;
      videoSeek = targets.video;
    }

    // Publish the new sources before opening/routing: `_routeAudio` reads them.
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

    if (openPlayers) {
      _suppressingStateUpdates = true;
      try {
        // Open the video first: opening media resets mpv's track list, so the
        // audio routing below must happen after this.
        final videoPlayer = _videoPlayer;
        if (displaySource != null && videoPlayer is MediaKitPlayer) {
          await videoPlayer.openPaused(seekPosition: videoSeek);
        }

        await _routeAudio();

        final audioPlayer = _audioPlayer;
        if (audioSource != null &&
            !_isVideoAudioActive &&
            audioPlayer is MediaKitPlayer) {
          await audioPlayer.openPaused(seekPosition: audioSeek);
        }
      } finally {
        _suppressingStateUpdates = false;
      }
    }

    _localPlayersLoaded = openPlayers;
    debugPrint('PlayerEngine: loadOnly() completed (paused)');
  }

  PlaybackAudioMode _policyAudioMode(AudioMode mode) {
    return mode == AudioMode.original
        ? PlaybackAudioMode.original
        : PlaybackAudioMode.accompaniment;
  }

  AudioMode _engineAudioMode(PlaybackAudioMode mode) {
    return mode == PlaybackAudioMode.original
        ? AudioMode.original
        : AudioMode.accompaniment;
  }

  PlaybackDisplayMode _policyDisplayMode(DisplayMode mode) {
    return switch (mode) {
      DisplayMode.enabled => PlaybackDisplayMode.enabled,
      DisplayMode.imageOnly => PlaybackDisplayMode.imageOnly,
      DisplayMode.disabled => PlaybackDisplayMode.disabled,
      DisplayMode.hidden => PlaybackDisplayMode.hidden,
    };
  }

  /// Both audio source types carry an alignment offset; the base type does
  /// not, so the offset is read through the concrete type.
  static Duration _sourceOffset(Source source) {
    return switch (source) {
      AudioSource(:final offset) => offset,
      AccompanimentSource(:final offset) => offset,
      _ => Duration.zero,
    };
  }

  static List<PlaybackSourceCandidate> _sourceCandidates(
    List<Source> sources,
  ) {
    return [
      for (final source in sources)
        PlaybackSourceCandidate(
          id: source.id,
          priority: source.priority,
          duration: source.getDuration(),
        ),
    ];
  }

  static List<PlaybackDisplayCandidate> _displayCandidates(
    List<DisplaySource> sources,
  ) {
    return [
      for (final source in sources)
        PlaybackDisplayCandidate(
          id: source.id,
          priority: source.priority,
          kind: source.displayType == DisplayType.video
              ? PlaybackDisplayKind.video
              : PlaybackDisplayKind.image,
          duration: source.getDuration(),
        ),
    ];
  }

  /// Load the audio candidates in the policy's order: the preferred mode first,
  /// then the other mode when allowed. Returns the source that loaded and the
  /// mode it belongs to, so the caller reports the effective mode truthfully.
  Future<({Source? source, AudioMode? mode})> _loadAudioSelection(
    SongUnit unit,
    AudioMode preferredMode, {
    required bool crossModeFallback,
    required bool openPlayers,
  }) async {
    final sources = unit.sources;
    final selection = _policy.selectAudio(
      PlaybackAudioSelectionInput(
        preferredMode: _policyAudioMode(preferredMode),
        preferredAudioSourceId: unit.preferences.preferredAudioSourceId,
        preferredAccompanimentSourceId:
            unit.preferences.preferredAccompanimentSourceId,
        audio: _sourceCandidates(sources.audioSources),
        accompaniment: _sourceCandidates(sources.accompanimentSources),
        crossModeFallback: crossModeFallback,
      ),
    );

    Future<({Source? source, AudioMode? mode})> tryGroup(
      PlaybackAudioMode mode,
      List<String> ids,
    ) async {
      final engineMode = _engineAudioMode(mode);
      final group = engineMode == AudioMode.original
          ? sources.audioSources
          : sources.accompanimentSources;
      for (final id in ids) {
        final source = group.where((s) => s.id == id).firstOrNull;
        if (source == null) continue;
        if (!openPlayers) {
          _currentAudioOffset = _sourceOffset(source);
          return (source: source, mode: engineMode);
        }
        await _audioPlayer.load(source);
        if (_audioPlayer.currentState.status != PlaybackStatus.error) {
          // The alignment offset is per source: it feeds the video player's
          // `audio-delay` when the video owns the audio.
          _currentAudioOffset = _sourceOffset(source);
          return (source: source, mode: engineMode);
        }
        // ignore: avoid_print
        print('Audio source failed to load: $id, trying next...');
      }
      return (source: null, mode: null);
    }

    final primary = await tryGroup(selection.primaryMode, selection.primary);
    if (primary.source != null) return primary;
    return tryGroup(selection.fallbackMode, selection.fallback);
  }

  /// Load the display candidates the policy ordered for the current display
  /// mode (it also decides whether the mode shows anything at all).
  Future<DisplaySource?> _tryLoadDisplaySourceWithFallback(
    SourceCollection sources,
    String? preferredId,
  ) async {
    final ids = _policy.selectDisplay(
      PlaybackDisplaySelectionInput(
        mode: _policyDisplayMode(_displayMode),
        preferredId: preferredId,
        sources: _displayCandidates(sources.displaySources),
      ),
    );

    for (final id in ids) {
      final source = sources.displaySources
          .where((s) => s.id == id)
          .firstOrNull;
      if (source == null) continue;
      await _videoPlayer.load(source);
      if (_videoPlayer.currentState.status != PlaybackStatus.error) {
        return source;
      }
      // ignore: avoid_print
      print('Display source failed to load: $id, trying next...');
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
    _clearFreezeFrame();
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

    // Per-player targets come from the Rust policy: each source's own offset
    // maps the song position onto that player's media timeline.
    final displaySource = _currentState.activeDisplaySource;
    final hasVideo =
        displaySource is DisplaySource &&
        displaySource.displayType == DisplayType.video;
    final targets = _policy.seekTargets(
      songPosition: clampedPosition,
      hasVideo: hasVideo,
      videoOffset: hasVideo ? displaySource.offset : Duration.zero,
      audioOffset: _currentAudioOffset,
    );
    if (targets.audio != null) {
      await _audioPlayer.seekTo(targets.audio!);
    }
    if (targets.video != null) {
      await _videoPlayer.seekTo(targets.video!);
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
  Future<void> setAudioMode(AudioMode targetMode) =>
      _serializeVideo(() => _setAudioMode(targetMode));

  Future<void> _setAudioMode(AudioMode targetMode) async {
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

      // Load the target mode's source; when unavailable, the policy's ordered
      // fallback list moves to the other mode.
      final audioPick = await _loadAudioSelection(
        unit,
        targetMode,
        crossModeFallback: true,
        openPlayers: true,
      );
      final source = audioPick.source;
      final effectiveMode = audioPick.mode ?? targetMode;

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

      await _routeAudio();

      // A video that owns the audio already switched track and delay; the
      // separate audio player stays idle.
      if (!_isVideoAudioActive) {
        final seekTarget =
            _policy
                .seekTargets(
                  songPosition: savedPosition,
                  hasVideo: false,
                  videoOffset: Duration.zero,
                  audioOffset: _currentAudioOffset,
                )
                .audio ??
            Duration.zero;

        final ap = _audioPlayer;
        if (ap is MediaKitPlayer) {
          if (wasPlaying) {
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
  Future<void> _reloadActiveSource(Source source, AudioMode mode) =>
      _serializeVideo(() => _reloadActiveSourceUnlocked(source, mode));

  Future<void> _reloadActiveSourceUnlocked(Source source, AudioMode mode) async {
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

      await _routeAudio();

      if (!_isVideoAudioActive) {
        final seekTarget =
            _policy
                .seekTargets(
                  songPosition: savedPosition,
                  hasVideo: false,
                  videoOffset: Duration.zero,
                  audioOffset: _currentAudioOffset,
                )
                .audio ??
            Duration.zero;

        final ap = _audioPlayer;
        if (ap is MediaKitPlayer) {
          if (wasPlaying) {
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
  Future<void> switchDisplaySource(DisplaySource source) =>
      _serializeVideo(() => _switchDisplaySource(source));

  Future<void> _switchDisplaySource(DisplaySource source) async {
    if (_currentUnit == null) return;

    final wasPlaying = _currentState.isPlaying;
    // Keep the capture's pause hidden and the old stopped state from blinking.
    _suppressingStateUpdates = true;
    final oldDisplay = _currentState.activeDisplaySource;
    if (oldDisplay is DisplaySource &&
        oldDisplay.displayType == DisplayType.video &&
        source.displayType == DisplayType.video) {
      await _captureFreezeFrame();
    } else {
      _clearFreezeFrame();
    }

    // The capture pauses the players, so this is the same instant the frozen
    // frame shows. Take it from the player, not the throttled UI snapshot.
    final songPosition = _liveSongPosition();

    // The policy maps the song position onto the new source's timeline.
    final target =
        _policy
            .seekTargets(
              songPosition: songPosition,
              hasVideo: source.displayType == DisplayType.video,
              videoOffset: source.offset,
              audioOffset: _currentAudioOffset,
            )
            .video ??
        Duration.zero;

    if (_freezeFramePending) _freezeFrameUntil = target;

    // Stop/open emits 0-position and stopped events. Suppress them while the
    // switch runs, then publish the preserved song position explicitly.
    _suppressingStateUpdates = true;
    try {
      await _videoPlayer.stop();

      await _videoPlayer.load(source);
      // Re-opening resets mpv's track list; the external audio must re-attach.
      _externalAudioUri = null;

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

      // Publish the new source first: routing reads the display source's
      // offset/news for the audio-delay decision.
      _updateState(
        _currentState.copyWith(
          activeDisplaySource: source,
          position: songPosition,
          isPlaying: wasPlaying,
          status: wasPlaying ? PlaybackStatus.playing : PlaybackStatus.paused,
        ),
        skipNotificationUpdate: false,
      );

      // Re-decide who owns playback for the new source.
      await _routeAudio();

      if (wasPlaying) {
        // Opened paused above; resume rather than reopen in-flight media.
        if (vp is MediaKitPlayer) {
          await _videoPlayer.resume();
        } else {
          await _videoPlayer.play();
        }
      }

      if (!_isVideoAudioActive && wasPlaying) {
        // No video owns the audio now: the separate player takes over.
        final seekTarget =
            _policy
                .seekTargets(
                  songPosition: songPosition,
                  hasVideo: false,
                  videoOffset: Duration.zero,
                  audioOffset: _currentAudioOffset,
                )
                .audio ??
            Duration.zero;
        final ap = _audioPlayer;
        if (ap is MediaKitPlayer) {
          await ap.openPaused(seekPosition: seekTarget);
          await ap.play();
        } else {
          await ap.seekTo(seekTarget);
          await ap.play();
        }
      }

      // The new source is open and at its target; release the outgoing frame.
      if (_freezeFramePending) _releaseFreezeFrameAfterHold();
    } finally {
      _suppressingStateUpdates = false;
    }
  }

  /// Select a display source without opening it (cast hand-off).
  DisplaySource? _selectDisplaySource(
    SourceCollection sources, [
    String? preferredId,
  ]) {
    final ids = _policy.selectDisplay(
      PlaybackDisplaySelectionInput(
        mode: _policyDisplayMode(_displayMode),
        preferredId: preferredId,
        sources: _displayCandidates(sources.displaySources),
      ),
    );
    if (ids.isEmpty) return null;
    return sources.displaySources
        .where((source) => source.id == ids.first)
        .firstOrNull;
  }

  /// Select the hover (lyrics) source without opening it.
  HoverSource? _selectHoverSource(
    SourceCollection sources, [
    String? preferredId,
  ]) {
    final id = _policy.selectHover(
      preferredId: preferredId,
      sources: _sourceCandidates(sources.hoverSources),
    );
    if (id == null) return null;
    return sources.hoverSources
        .where((source) => source.id == id)
        .firstOrNull;
  }

  /// Authoritative duration: the loaded audio, then the first accompaniment,
  /// then the display under the current mode, then three minutes.
  Duration _resolveDuration(SourceCollection sources, Source? audioSource) {
    return _policy.resolveDuration(
      selectedAudioDuration: audioSource?.getDuration(),
      accompaniment: _sourceCandidates(sources.accompanimentSources),
      display: _displayCandidates(sources.displaySources),
      displayMode: _policyDisplayMode(_displayMode),
    );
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
    _disposed = true;
    _clearFreezeFrame();
    await _audioSubscription?.cancel();
    await _videoSubscription?.cancel();
    await _audioPlayer.dispose();
    await _videoPlayer.dispose();
    displayFreezeFrame.dispose();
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
    this.audioOffsetMs = 0,
    this.lyricOffsetMs = 0,
  });

  /// `"local"` → [pathOrUrl] is a file path; `"url"` → a remote URL.
  final String kind;
  final String pathOrUrl;

  /// Display-source offset in milliseconds (video timeline vs audio timeline).
  final int videoOffsetMs;

  /// Display source duration when known, else 0.
  final int durationMs;

  /// Local path or URL of the active audio source when it differs from
  /// [pathOrUrl] (accompaniment / separate audio) and can be served as a
  /// separate audio stream; null uses the display source's
  /// own audio track.
  final String? audioPathOrUrl;

  /// Alignment of [audioPathOrUrl] on the song timeline, ms
  /// (`song = file + audioOffsetMs`). Zero when no remap applies.
  final int audioOffsetMs;

  /// The lyric source's own alignment, ms (positive = lyrics delayed).
  /// The app draws the widgets at `song - lyricOffsetMs`.
  final int lyricOffsetMs;

  /// True when the display source is a non-empty local file path.
  bool get isLocalFile => kind == 'local' && pathOrUrl.isNotEmpty;
}
