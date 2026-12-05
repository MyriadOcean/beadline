import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:media_kit_video/media_kit_video.dart' show VideoController;

import '../models/source.dart';
import '../models/source_origin.dart';

/// Playback status enumeration
enum PlaybackStatus {
  idle,
  loading,
  playing,
  paused,
  stopped,
  completed,
  error,
}

/// Media player state
class MediaPlayerState {
  const MediaPlayerState({
    this.status = PlaybackStatus.idle,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.errorMessage,
  });

  final PlaybackStatus status;
  final Duration position;
  final Duration duration;
  final String? errorMessage;

  MediaPlayerState copyWith({
    PlaybackStatus? status,
    Duration? position,
    Duration? duration,
    String? errorMessage,
  }) {
    return MediaPlayerState(
      status: status ?? this.status,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MediaPlayerState &&
          status == other.status &&
          position == other.position &&
          duration == other.duration &&
          errorMessage == other.errorMessage;

  @override
  int get hashCode =>
      status.hashCode ^
      position.hashCode ^
      duration.hashCode ^
      errorMessage.hashCode;
}

/// Abstract interface for platform media players
abstract class PlatformMediaPlayer {
  Stream<MediaPlayerState> get stateStream;
  MediaPlayerState get currentState;
  Future<void> load(Source source);
  Future<void> play();
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
  Future<void> seekTo(Duration position);
  Future<void> setVolume(double volume);

  /// Clear any reported error message. The message is intentionally NOT
  /// expressible through [MediaPlayerState.copyWith] (its `?? current`
  /// fallback keeps the previous value on null), so implementations must
  /// construct the replacement state directly.
  void clearError();
  Duration get position;
  Duration get duration;
  bool get isPlaying;
  Future<void> dispose();
}

/// A player that can host an external audio track on its own clock (mpv).
///
/// Optional capability: test mocks do not implement it, so the engine falls
/// back to a separate audio player there. In production this is what makes the
/// video's picture and a separate audio file share one clock.
abstract class ExternalAudioHost {
  /// Attach [pathOrUrl] as an external audio track, select it, and shift it by
  /// [delay] (positive = audio later). Returns `false` when the track could
  /// not be added.
  Future<bool> attachExternalAudio(String pathOrUrl, {Duration delay});

  /// Select this player's own embedded audio track and clear any delay.
  Future<void> selectEmbeddedAudio();

  /// Shift the selected audio track by [delay] (positive = later).
  Future<void> setAudioDelay(Duration delay);
}

/// Mock audio player for testing - simulates playback with timers
class MockAudioMediaPlayer implements PlatformMediaPlayer {
  MockAudioMediaPlayer();

  final StreamController<MediaPlayerState> _stateController =
      StreamController<MediaPlayerState>.broadcast();

  MediaPlayerState _currentState = const MediaPlayerState();
  Source? _currentSource;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  Timer? _positionTimer;
  bool _isPlaying = false;

  @override
  Stream<MediaPlayerState> get stateStream => _stateController.stream;

  @override
  MediaPlayerState get currentState => _currentState;

  @override
  void clearError() {
    _updateState(
      MediaPlayerState(
        status: _currentState.status,
        position: _currentState.position,
        duration: _currentState.duration,
      ),
    );
  }

  @override
  Duration get position => _position;

  @override
  Duration get duration => _duration;

  @override
  bool get isPlaying => _isPlaying;

  void _updateState(MediaPlayerState newState) {
    if (_currentState != newState) {
      _currentState = newState;
      if (!_stateController.isClosed) {
        _stateController.add(newState);
      }
    }
  }

  @override
  Future<void> load(Source source) async {
    _currentSource = source;
    _updateState(_currentState.copyWith(status: PlaybackStatus.loading));
    _duration = source.getDuration() ?? const Duration(minutes: 3);
    _position = Duration.zero;
    _updateState(
      _currentState.copyWith(
        status: PlaybackStatus.stopped,
        duration: _duration,
        position: _position,
      ),
    );
  }

  @override
  Future<void> play() async {
    if (_currentSource == null) return;
    _isPlaying = true;
    _updateState(_currentState.copyWith(status: PlaybackStatus.playing));
    _startPositionTracking();
  }

  @override
  Future<void> pause() async {
    _isPlaying = false;
    _stopPositionTracking();
    _updateState(_currentState.copyWith(status: PlaybackStatus.paused));
  }

  @override
  Future<void> resume() async {
    if (_currentSource == null) return;
    _isPlaying = true;
    _updateState(_currentState.copyWith(status: PlaybackStatus.playing));
    _startPositionTracking();
  }

  @override
  Future<void> stop() async {
    _isPlaying = false;
    _stopPositionTracking();
    _position = Duration.zero;
    _updateState(
      _currentState.copyWith(
        status: PlaybackStatus.stopped,
        position: Duration.zero,
      ),
    );
  }

  @override
  Future<void> seekTo(Duration position) async {
    _position = position;
    _updateState(_currentState.copyWith(position: position));
  }

  @override
  Future<void> setVolume(double volume) async {}

  void _startPositionTracking() {
    _stopPositionTracking();
    _positionTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_isPlaying && _position < _duration) {
        _position += const Duration(milliseconds: 100);
        _updateState(_currentState.copyWith(position: _position));
        if (_position >= _duration) {
          _isPlaying = false;
          _stopPositionTracking();
          _updateState(
            _currentState.copyWith(status: PlaybackStatus.completed),
          );
        }
      }
    });
  }

  void _stopPositionTracking() {
    _positionTimer?.cancel();
    _positionTimer = null;
  }

  @override
  Future<void> dispose() async {
    _stopPositionTracking();
    if (!_stateController.isClosed) await _stateController.close();
  }
}

/// Unified media_kit player implementation.
///
/// Used for both audio-only and video playback. Wraps a single [mk.Player]
/// and exposes it via [nativePlayer] so that the UI layer can attach a
/// [VideoController] for rendering without creating a second player instance.
class MediaKitPlayer implements PlatformMediaPlayer, ExternalAudioHost {
  MediaKitPlayer() {
    _setupListeners();
  }

  final mk.Player _player = mk.Player();
  final StreamController<MediaPlayerState> _stateController =
      StreamController<MediaPlayerState>.broadcast();

  MediaPlayerState _currentState = const MediaPlayerState();
  Source? _currentSource;
  StreamSubscription<bool>? _playingSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration>? _durationSubscription;
  StreamSubscription<bool>? _completedSubscription;
  StreamSubscription<String>? _errorSubscription;
  StreamSubscription<mk.PlayerLog>? _logSubscription;
  String? _pendingMediaPath;
  Duration? _pendingSeekPosition;
  bool _isLoadingWithSeek = false;

  /// The media path actually opened in the native player. `load()` only
  /// stages [_pendingMediaPath]; the native open happens later (play /
  /// openPaused). Comparing the two tells us whether the native player is
  /// still holding STALE media (e.g. an image opened before a video switch)
  /// that must be re-opened even when its reported duration is non-zero.
  String? _openedMediaPath;

  /// The underlying media_kit [mk.Player].
  ///
  /// Use this to create a [VideoController] for rendering video frames.
  /// Do NOT call open/play/pause/stop/seek on this directly - go through
  /// the [PlatformMediaPlayer] interface instead.
  mk.Player get nativePlayer => _player;

  /// Snapshot of the current video frame (JPEG bytes) used to freeze the
  /// outgoing picture while the next media opens and seeks.
  Future<Uint8List?> screenshot() async {
    try {
      return await _player.screenshot();
    } catch (e) {
      debugPrint('MediaKitPlayer: screenshot failed: $e');
      return null;
    }
  }

  @override
  Stream<MediaPlayerState> get stateStream => _stateController.stream;

  @override
  MediaPlayerState get currentState => _currentState;

  @override
  void clearError() {
    _updateState(
      MediaPlayerState(
        status: _currentState.status,
        position: _currentState.position,
        duration: _currentState.duration,
      ),
    );
  }

  @override
  Duration get position => _currentState.position;

  @override
  Duration get duration => _currentState.duration;

  @override
  bool get isPlaying => _currentState.status == PlaybackStatus.playing;

  void _updateState(MediaPlayerState newState) {
    if (_currentState != newState) {
      _currentState = newState;
      if (!_stateController.isClosed) {
        _stateController.add(newState);
      }
    }
  }

  void _setupListeners() {
    _playingSubscription = _player.stream.playing.listen((playing) {
      if (playing) {
        _updateState(_currentState.copyWith(status: PlaybackStatus.playing));
      } else if (_currentState.status == PlaybackStatus.playing) {
        _updateState(_currentState.copyWith(status: PlaybackStatus.paused));
      }
    }, onError: _onPlayerStreamError);

    _positionSubscription = _player.stream.position.listen((pos) {
      if (!_isLoadingWithSeek) {
        _updateState(_currentState.copyWith(position: pos));
      }
    }, onError: _onPlayerStreamError);

    _durationSubscription = _player.stream.duration.listen((dur) {
      if (dur != Duration.zero) {
        _updateState(_currentState.copyWith(duration: dur));
      }
    }, onError: _onPlayerStreamError);

    _completedSubscription = _player.stream.completed.listen((completed) {
      if (completed) {
        _updateState(_currentState.copyWith(status: PlaybackStatus.completed));
      }
    }, onError: _onPlayerStreamError);

    // Subscribe to the native player's error stream for diagnostics.
    // These are informational mpv/libmpv messages - they do NOT block playback.
    _errorSubscription = _player.stream.error.listen((error) {
      debugPrint('MediaKitPlayer: native player message: $error');
    }, onError: _onPlayerStreamError);

    // Log internal player messages for diagnostics (verbose, use debug level).
    _logSubscription = _player.stream.log.listen((log) {
      debugPrint('MediaKitPlayer [${log.prefix}]: ${log.text}');
    }, onError: _onPlayerStreamError);
  }

  /// Handles errors from native player stream subscriptions.
  /// Logs the error but does NOT set the player to error state - stream
  /// subscription errors are infrastructure issues that should not block
  /// playback or trigger a user-visible error.
  void _onPlayerStreamError(Object error, StackTrace stackTrace) {
    debugPrint('MediaKitPlayer: stream subscription error: $error');
    debugPrint('MediaKitPlayer: stack trace: $stackTrace');
  }

  @override
  Future<void> load(Source source) async {
    _currentSource = source;
    _pendingSeekPosition = null;
    _isLoadingWithSeek = false;
    // Starting a new load supersedes any previous error: clear the stale
    // message (constructed directly — copyWith's `?? current` fallback
    // would keep it) so a successful retry doesn't leave a dead banner.
    _updateState(
      MediaPlayerState(
        status: PlaybackStatus.loading,
        position: _currentState.position,
        duration: _currentState.duration,
      ),
    );

    try {
      final origin = source.origin;

      if (origin is LocalFileOrigin) {
        final file = File(origin.path);
        if (!file.existsSync()) {
          _updateState(
            _currentState.copyWith(
              status: PlaybackStatus.error,
              errorMessage: 'File not found: ${origin.path}',
            ),
          );
          return;
        }
        _pendingMediaPath = origin.path;
      } else if (origin is UrlOrigin) {
        final url = origin.url;
        if (url.isEmpty) {
          _updateState(
            _currentState.copyWith(
              status: PlaybackStatus.error,
              errorMessage: 'URL is empty',
            ),
          );
          return;
        }
        try {
          final uri = Uri.parse(url);
          if (!uri.hasScheme ||
              (!uri.isScheme('http') && !uri.isScheme('https'))) {
            _updateState(
              _currentState.copyWith(
                status: PlaybackStatus.error,
                errorMessage:
                    'Invalid URL scheme. Only http and https are supported.',
              ),
            );
            return;
          }
        } catch (e) {
          _updateState(
            _currentState.copyWith(
              status: PlaybackStatus.error,
              errorMessage: 'Invalid URL format: $url',
            ),
          );
          return;
        }
        _pendingMediaPath = url;
      } else if (origin is RemoteSourceOrigin) {
        // Remote sources use the proxy URL directly - media_kit handles HTTP
        final proxyUrl = origin.proxyUrl;
        if (proxyUrl.isEmpty) {
          _updateState(
            _currentState.copyWith(
              status: PlaybackStatus.error,
              errorMessage: 'Remote source proxy URL is empty',
            ),
          );
          return;
        }
        _pendingMediaPath = proxyUrl;
      } else if (origin is ApiOrigin) {
        _updateState(
          _currentState.copyWith(
            status: PlaybackStatus.error,
            errorMessage: 'API sources not yet supported',
          ),
        );
        return;
      }

      final sourceDuration = source.getDuration();
      _updateState(
        _currentState.copyWith(
          status: PlaybackStatus.stopped,
          duration: sourceDuration ?? Duration.zero,
          position: Duration.zero,
        ),
      );
    } catch (e) {
      _updateState(
        _currentState.copyWith(
          status: PlaybackStatus.error,
          errorMessage: 'Failed to load: $e',
        ),
      );
    }
  }

  @override
  Future<void> play() async {
    if (_currentSource == null || _pendingMediaPath == null) return;
    if (_currentState.status == PlaybackStatus.error) return;

    // Resume only when the requested media IS the one currently opened.
    // The duration check alone is unreliable: after `load()` staged a new
    // source (e.g. video after an image), the native player may still hold
    // the OLD media with a non-zero duration — resuming would play the
    // stale media and the new source would never open (black screen).
    if (_openedMediaPath == _pendingMediaPath &&
        _player.state.duration != Duration.zero) {
      await resume();
      return;
    }

    // Apply workarounds before opening media to prevent native crashes
    // with problematic codecs (e.g. AV1 hardware decoding failures).
    await _applyPlayerWorkarounds();

    _updateState(_currentState.copyWith(status: PlaybackStatus.loading));
    try {
      await _player.open(mk.Media(_pendingMediaPath!));
      _openedMediaPath = _pendingMediaPath;
      clearError();
      if (_pendingSeekPosition != null) {
        await _player.seek(_pendingSeekPosition!);
        _pendingSeekPosition = null;
        _isLoadingWithSeek = false;
      }
    } catch (e) {
      _updateState(
        _currentState.copyWith(
          status: PlaybackStatus.error,
          errorMessage: 'Failed to play: $e',
        ),
      );
    }
  }

  /// Apply player workarounds before opening media to mitigate native crashes
  /// with certain codecs (e.g. AV1, VP9) on specific GPU/driver combinations.
  ///
  /// Windows only: the hardware decoders that crashed were the Windows
  /// D3D11VA ones, and forcing software decode there also caps whole-frame
  /// CPU work. Elsewhere media_kit's own `hwdec=auto` (desktop) or the Android
  /// controller's default is left intact — required for 4K headroom.
  Future<void> _applyPlayerWorkarounds() async {
    if (!Platform.isWindows) return;
    try {
      final platform = _player.platform;
      if (platform is mk.NativePlayer) {
        // hwdec=no: force software-only video decoding. Hardware decoders
        // for AV1/VP9 can be unstable on Windows with certain drivers.
        await platform.setProperty('hwdec', 'no');

        // Limit video decoder threads to reduce memory pressure and avoid
        // thread-related crashes with dav1d software decoder.
        await platform.setProperty('vd-lavc-threads', '2');
      }
    } catch (e) {
      // Setting mpv properties is best-effort; failures are non-fatal.
      debugPrint('MediaKitPlayer: workaround apply failed: $e');
    }
  }

  /// Open the media file and immediately pause.
  /// This makes the first video frame available and allows seeking,
  /// without producing any audible output.
  /// If [seekPosition] is provided, seeks to that position after opening.
  Future<void> openPaused({Duration? seekPosition}) async {
    if (_currentSource == null || _pendingMediaPath == null) return;
    if (_currentState.status == PlaybackStatus.error) return;

    try {
      await _applyPlayerWorkarounds();
      // `start` seeks at load, so the first frame is the requested position
      // instead of position 0 followed by a visible seek.
      await _player.open(
        mk.Media(
          _pendingMediaPath!,
          start: seekPosition != null && seekPosition > Duration.zero
              ? seekPosition
              : null,
        ),
        play: false,
      );
      _openedMediaPath = _pendingMediaPath;
      clearError();

      // `start` seeks at load, but fall back to an explicit seek if the
      // backend ignored it. The freeze overlay hides this from the user.
      if (seekPosition != null && seekPosition > Duration.zero) {
        var attempts = 0;
        while (attempts < 30) {
          if (_player.state.duration != Duration.zero) break;
          await Future<void>.delayed(const Duration(milliseconds: 50));
          attempts++;
        }
        final delta = (_player.state.position - seekPosition).inMilliseconds;
        if (delta.abs() > 500) {
          await _player.seek(seekPosition);
        }
      }

      _updateState(_currentState.copyWith(status: PlaybackStatus.paused));
    } catch (e) {
      _updateState(
        _currentState.copyWith(
          status: PlaybackStatus.error,
          errorMessage: 'Failed to openPaused: $e',
        ),
      );
    }
  }

  @override
  Future<void> pause() async {
    try {
      await _player.pause();
    } catch (e) {
      _updateState(
        _currentState.copyWith(
          status: PlaybackStatus.error,
          errorMessage: 'Failed to pause: $e',
        ),
      );
    }
  }

  @override
  Future<void> resume() async {
    if (_currentSource == null) return;
    if (_currentState.status == PlaybackStatus.error) return;
    try {
      await _player.play();
    } catch (e) {
      _updateState(
        _currentState.copyWith(
          status: PlaybackStatus.error,
          errorMessage: 'Failed to resume: $e',
        ),
      );
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _player.stop();
      _openedMediaPath = null;
      _pendingSeekPosition = null;
      _isLoadingWithSeek = false;
      _updateState(
        _currentState.copyWith(
          status: PlaybackStatus.stopped,
          position: Duration.zero,
        ),
      );
    } catch (e) {
      _updateState(
        _currentState.copyWith(
          status: PlaybackStatus.error,
          errorMessage: 'Failed to stop: $e',
        ),
      );
    }
  }

  @override
  Future<void> seekTo(Duration position) async {
    try {
      // Nothing loaded yet (no source, or the staged media differs from the
      // opened one): remember the requested position and reflect it in
      // state. The native `seek` on an unopened player would throw — and
      // the duration-based check alone is unreliable because the native
      // player may still report the duration of a PREVIOUSLY opened media
      // (e.g. an image) while the staged video is not open yet. The pending
      // position is honored when the staged media opens (see play()).
      if (_currentSource == null ||
          _openedMediaPath != _pendingMediaPath ||
          _player.state.duration == Duration.zero) {
        _pendingSeekPosition = position;
        _isLoadingWithSeek = true;
        _updateState(_currentState.copyWith(position: position));
        return;
      }

      await _player.seek(position);
      _updateState(_currentState.copyWith(position: position));
      _pendingSeekPosition = null;
      _isLoadingWithSeek = false;
    } catch (e) {
      _updateState(
        _currentState.copyWith(
          status: PlaybackStatus.error,
          errorMessage: 'Failed to seek: $e',
        ),
      );
    }
  }

  @override
  Future<void> setVolume(double volume) async {
    final clampedVolume = volume.clamp(0.0, 1.0);
    try {
      await _player.setVolume(clampedVolume * 100);
    } catch (e) {
      _updateState(
        _currentState.copyWith(
          status: PlaybackStatus.error,
          errorMessage: 'Failed to set volume: $e',
        ),
      );
    }
  }

  /// Remove the external tracks this player added earlier (audio-mode switches
  /// would otherwise pile them up, each holding its own demuxer).
  Future<void> _removeExternalTracks() async {
    final platform = _player.platform;
    if (platform is! mk.NativePlayer) return;
    final stale = _player.state.tracks.audio
        .where((track) => track.title == 'beadline-external')
        .map((track) => track.id)
        .toList();
    for (final id in stale) {
      await platform.command(['audio-remove', id]);
    }
  }

  /// Add and select the external track, then confirm mpv really accepted it.
  ///
  /// media_kit's command path only *logs* libmpv command errors, so the call
  /// succeeding proves nothing; the track list is the ground truth.
  Future<bool> _addExternalTrack(String pathOrUrl) async {
    final before = _player.state.tracks.audio.length;
    await _player.setAudioTrack(
      mk.AudioTrack.uri(pathOrUrl, title: 'beadline-external'),
    );
    for (var i = 0; i < 20; i++) {
      if (_player.state.tracks.audio.length > before) return true;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    return false;
  }

  @override
  Future<bool> attachExternalAudio(
    String pathOrUrl, {
    Duration delay = Duration.zero,
  }) async {
    try {
      // `audio-add` needs an open file; `openPaused` only sends the open
      // command. Waiting for "non-zero duration" is not enough — the previous
      // song's duration is still there until the new file loads, and sending
      // the command then fails (media_kit only logs that error). Wait for the
      // duration to *change* (mpv resets it to zero and then reports the new
      // value), bounded so same-length media still proceeds.
      final previous = _player.state.duration;
      final deadline = DateTime.now().add(const Duration(milliseconds: 800));
      while (DateTime.now().isBefore(deadline)) {
        final current = _player.state.duration;
        if (current != Duration.zero && current != previous) break;
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      await _removeExternalTracks();
      var added = await _addExternalTrack(pathOrUrl);
      if (!added) {
        // One retry after the demuxer has settled.
        await Future<void>.delayed(const Duration(milliseconds: 150));
        added = await _addExternalTrack(pathOrUrl);
      }
      if (!added) {
        debugPrint('MediaKitPlayer: audio-add did not take: $pathOrUrl');
        return false;
      }
      await setAudioDelay(delay);
      return true;
    } catch (e) {
      debugPrint('MediaKitPlayer: attachExternalAudio failed: $e');
      return false;
    }
  }

  @override
  Future<void> setAudioDelay(Duration delay) async {
    final seconds = delay.inMicroseconds / Duration.microsecondsPerSecond;
    try {
      final platform = _player.platform;
      if (platform is mk.NativePlayer) {
        await platform.setProperty('audio-delay', seconds.toStringAsFixed(6));
      }
    } catch (e) {
      debugPrint('MediaKitPlayer: setAudioDelay failed: $e');
    }
  }

  @override
  Future<void> selectEmbeddedAudio() async {
    final embedded = _player.state.tracks.audio
        .where((track) => !track.uri)
        .firstOrNull;
    try {
      await _player.setAudioTrack(embedded ?? mk.AudioTrack.no());
      await setAudioDelay(Duration.zero);
      await _removeExternalTracks();
    } catch (e) {
      debugPrint('MediaKitPlayer: selectEmbeddedAudio failed: $e');
    }
  }

  @override
  Future<void> dispose() async {
    await _playingSubscription?.cancel();
    await _positionSubscription?.cancel();
    await _durationSubscription?.cancel();
    await _completedSubscription?.cancel();
    await _errorSubscription?.cancel();
    await _logSubscription?.cancel();
    await _player.dispose();
    if (!_stateController.isClosed) await _stateController.close();
  }
}

/// Factory for creating media players
class MediaPlayerFactory {
  static PlatformMediaPlayer createPlayer(SourceType sourceType) {
    switch (sourceType) {
      case SourceType.display:
      case SourceType.audio:
      case SourceType.accompaniment:
        return MediaKitPlayer();
      case SourceType.hover:
        throw ArgumentError('Hover sources do not require a media player');
    }
  }
}
