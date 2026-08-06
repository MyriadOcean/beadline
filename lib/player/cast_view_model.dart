import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import '../app/providers.dart';
import '../models/source.dart';
import '../models/source_origin.dart';
import '../models/sharing_protocol.dart' show CastStatusSync;
import '../room/room_state.dart';
import '../sharing/room_view_model.dart';
import '../src/rust/api/cast_api.dart';
import '../src/rust/api/lyrics_api.dart';
import '../src/rust/api/sharing_api.dart';
import 'cast_transcode.dart';
import 'player_engine.dart';
import 'player_view_model.dart';

/// Cast UI state. Plain immutable class (no freezed) - the Dart layer stays
/// thin; the authoritative cast state lives in Rust (`CastStatusSnapshot`).
class CastUiState {
  const CastUiState({
    this.devices = const [],
    this.discovering = false,
    this.connectingDeviceId,
    this.snapshot,
    this.error,
  });

  final List<CastDevice> devices;
  final bool discovering;

  /// Device id whose cast start is in flight (immediate tap feedback).
  /// Cleared once a receiver status arrives or the start fails.
  final String? connectingDeviceId;

  /// Latest receiver-pushed status (null until the first push).
  final CastStatusSnapshot? snapshot;

  /// Last user-facing error, cleared on the next successful action.
  final String? error;

  CastUiState copyWith({
    List<CastDevice>? devices,
    bool? discovering,
    String? connectingDeviceId,
    CastStatusSnapshot? snapshot,
    String? error,
    bool clearConnectingDeviceId = false,
    bool clearError = false,
    bool clearSnapshot = false,
  }) {
    return CastUiState(
      devices: devices ?? this.devices,
      discovering: discovering ?? this.discovering,
      connectingDeviceId: clearConnectingDeviceId
          ? null
          : (connectingDeviceId ?? this.connectingDeviceId),
      snapshot: clearSnapshot ? null : (snapshot ?? this.snapshot),
      error: clearError ? null : (error ?? this.error),
    );
  }

  // --- Computed (view-facing) -------------------------------------------------

  CastPhase get phase => snapshot?.phase ?? CastPhase.idle;

  bool get isActive => snapshot != null && snapshot!.phase != CastPhase.idle;

  String? get deviceName => snapshot?.deviceName;
}

/// Active Android FFmpegKit transcode state. Null when no Android transcode
/// is running (desktop casts use the Rust spawn path and have no Dart state).
class AndroidTranscodeState {
  const AndroidTranscodeState({
    required this.dir,
    required this.source,
    this.assPath,
    this.audioSource,
    required this.useMediaCodec,
    this.lyricsTextForCast,
  });

  /// HLS output dir (served by the Rust media server).
  final String dir;

  /// Source file being transcoded.
  final String source;

  /// Karaoke ASS burned into the frames (null = plain transcode).
  final String? assPath;

  /// Optional second input replacing the video's own audio (accompaniment /
  /// separate audio source). Kept so seek restarts keep the remap.
  final String? audioSource;

  /// True when encoding with h264_mediacodec; false after the libx264
  /// fallback retry.
  final bool useMediaCodec;

  /// Lyrics to pass to the Rust cast core (WebVTT track). Null when the
  /// lyrics were burned into the frames (no separate track needed).
  final String? lyricsTextForCast;
}

/// Riverpod notifier bridging the Flutter shell to the Rust cast core.
///
/// All cast protocol logic (discovery, TLS session, media serving, WebVTT
/// lyrics) runs in Rust; this notifier only relays commands and surfaces
/// the receiver-driven status stream. Android HLS transcoding runs in-process
/// via FFmpegKit (Dart) since no ffmpeg binary exists on Android.
class CastNotifier extends Notifier<CastUiState> {
  StreamSubscription<String>? _statusSub;
  PlayerEngine? _engine;

  /// Subscription to the room notifier's settings signal (plain Dart stream,
  /// NOT a Riverpod `ref.listen` — see the note in `build()`).
  StreamSubscription<void>? _roomSettingsSub;

  /// Last device used for a cast session; re-used to switch media.
  CastDevice? _lastDevice;

  /// Settings signature of the currently-loaded cast media. When the room
  /// settings change (audio mode, lyrics mode, source selection) while a
  /// session is active, the media is reloaded on the TV with the new
  /// settings (see [_maybeRecastOnSettingsChange]).
  String _lastCastSettingsSignature = '';

  /// Signature of the playback settings that change what is sent to the TV:
  /// the audio mode (original/accompaniment), the lyrics mode (off disables
  /// the TV lyrics entirely), and the selected source ids. Read from the
  /// synchronous Rust room cache (the single source of truth; `RoomState`
  /// itself only carries remote playback fields).
  String get _castSettingsSignature {
    try {
      final s = getRoomSync().settings;
      return '${s.audioMode}|${s.lyricsMode.name}|${s.sourceSelection}';
    } catch (_) {
      return '';
    }
  }

  /// Active Android FFmpegKit transcode (window advance/restart in Dart).
  AndroidTranscodeState? _transcode;

  /// Target position of the last Android transcode restart; suppresses
  /// repeated restarts while the new segment window is being rebuilt.
  double? _transcodeRestartTarget;

  /// Serializes session starts: a new start awaits any in-flight one so
  /// rapid switches (e.g. queue clicks while casting) cannot interleave
  /// disconnect/reconnect sequences on the Rust side.
  Future<void> _castChain = Future.value();

  Future<void> _enqueueCast(Future<void> Function() action) {
    final next = _castChain.then((_) => action());
    _castChain = next.catchError((Object _) {});
    return next;
  }

  /// True when local playback was paused for the cast and should resume
  /// when the cast session ends.
  bool _resumeAfterCast = false;

  /// Local timeline position (ms) to restore when the cast session ends.
  int _resumePositionMs = 0;

  /// Whether the TV was playing when the session ended (drives whether the
  /// local player resumes or stays paused).
  bool _tvPlayingAtEnd = true;

  /// Last volume the user set for the current cast session. The receiver
  /// reports its *master* volume in status pushes, which is unrelated to the
  /// session volume we set via `castSetVolume`; once the user touches the
  /// slider, the app-side value is authoritative for the session.
  double _userCastVolume = 1;
  bool _userCastVolumeActive = false;

  /// Rebuilds [snapshot] honoring the user's volume preference.
  CastStatusSnapshot _applyVolumePreference(CastStatusSnapshot snapshot) {
    if (!_userCastVolumeActive) return snapshot;
    return CastStatusSnapshot(
      phase: snapshot.phase,
      deviceName: snapshot.deviceName,
      playerState: snapshot.playerState,
      positionMs: snapshot.positionMs,
      durationMs: snapshot.durationMs,
      volume: _userCastVolume,
      muted: _userCastVolume <= 0,
      message: snapshot.message,
    );
  }

  /// Cancel the active Android FFmpegKit transcode (if any). Desktop casts
  /// have no Dart-side transcode state and no-op here.
  Future<void> _cancelAndroidTranscode() async {
    if (_transcode == null) return;
    await CastTranscodeKit.cancel();
    _transcode = null;
    _transcodeRestartTarget = null;
  }

  /// Surface a mid-session FFmpegKit failure: hand playback back to the local
  /// player and show the ffmpeg error tail.
  void _transcodeFailed(String logTail) {
    final tx = _transcode;
    if (tx == null) return;
    _transcode = null;
    _transcodeRestartTarget = null;
    final detail = logTail.isEmpty
        ? 'ffmpeg error'
        : (logTail.length > 300 ? '${logTail.substring(0, 300)}...' : logTail);
    _restoreLocalPlayback(state.snapshot);
    state = state.copyWith(
      clearSnapshot: true,
      clearConnectingDeviceId: true,
      error: 'Cast transcode failed: $detail',
    );
  }

  /// Start an Android FFmpegKit HLS transcode of [source] into a fresh temp
  /// dir. Burns a karaoke ASS track when [lyrics] are present. Returns the
  /// transcode state on readiness (playlist + first segment on disk), null
  /// on failure (the caller cleans up).
  Future<AndroidTranscodeState?> _startAndroidTranscode({
    required String source,
    required String? lyrics,
    required int videoOffsetMs,
    required String? audioSource,
  }) async {
    final dir =
        '${(await getTemporaryDirectory()).path}${Platform.pathSeparator}'
        'beadline_cast_hls${Platform.pathSeparator}${const Uuid().v4()}';
    Directory(dir).createSync(recursive: true);

    String? assPath;
    var lyricsForCast = lyrics;
    if (lyrics != null && lyrics.trim().isNotEmpty) {
      try {
        final ass = await lyricsToAss(
          content: lyrics,
          videoOffsetMs: PlatformInt64Util.from(videoOffsetMs),
        );
        if (ass != null) {
          final assFile =
              File('$dir${Platform.pathSeparator}lyrics.ass')
                ..writeAsStringSync(ass, flush: true);
          assPath = assFile.path;
          // Burned into the frames — no WebVTT track for the receiver.
          lyricsForCast = null;
        }
      } catch (_) {
        // Keep the lyrics for a WebVTT track instead.
      }
    }

    // Try the hardware encoder first; retry once with libx264 when MediaCodec
    // is unavailable (e.g. the emulator) or the session produces nothing.
    var useMediaCodec = true;
    for (var attempt = 0; attempt < 2; attempt++) {
      await CastTranscodeKit.startTranscode(
        args: CastTranscodeKit.buildArgs(
          source: source,
          outDir: dir,
          assPath: assPath,
          audioSource: audioSource,
          useMediaCodec: useMediaCodec,
        ),
        onFailure: _transcodeFailed,
      );
      final ready = await CastTranscodeKit.waitReady(dir);
      if (ready) {
        final tx = AndroidTranscodeState(
          dir: dir,
          source: source,
          assPath: assPath,
          audioSource: audioSource,
          useMediaCodec: useMediaCodec,
          lyricsTextForCast: lyricsForCast,
        );
        _transcode = tx;
        return tx;
      }
      if (useMediaCodec) {
        await CastTranscodeKit.cancel();
        useMediaCodec = false;
        continue;
      }
      break;
    }

    await CastTranscodeKit.cancel();
    _transcode = null;
    try {
      Directory(dir).deleteSync(recursive: true);
    } catch (_) {}
    return null;
  }

  /// Keep the Android HLS transcode window ahead of the receiver's playback
  /// position: when the position approaches the generated edge, restart the
  /// transcode at that position (fast input seek). Mirrors
  /// `maybe_advance_hls_window` in `cast_api.rs` (desktop path).
  Future<void> _maybeAdvanceHlsWindow(CastStatusSnapshot snapshot) async {
    final tx = _transcode;
    if (tx == null) return;
    final positionMs = snapshot.positionMs.toInt();
    if (positionMs <= 0) return;
    final position = positionMs / 1000.0;
    final generated = CastTranscodeKit.generatedSeconds(tx.dir);

    // A restart rebuilds the window from the target; suppress follow-up
    // restarts until the new window covers the position again.
    final target = _transcodeRestartTarget;
    if (target != null) {
      if ((target - position).abs() < 10 && generated < position + 8) {
        return;
      }
      if (generated >= position + 8) {
        _transcodeRestartTarget = null;
      }
    }

    if (position + 8 > generated) {
      final targetPos = position >= 1 ? position : 1.0;
      _transcodeRestartTarget = targetPos;
      await CastTranscodeKit.restartAt(
        source: tx.source,
        outDir: tx.dir,
        assPath: tx.assPath,
        audioSource: tx.audioSource,
        targetSecs: targetPos,
        useMediaCodec: tx.useMediaCodec,
        onFailure: _transcodeFailed,
      );
    }
  }

  @override
  CastUiState build() {
    _engine = ref.watch(playerEngineProvider);
    _lastCastSettingsSignature = _castSettingsSignature;
    // Playback settings apply live to casting: reload the TV media with the
    // new settings (audio mode / lyrics mode / source selection) whenever
    // the room settings change. The signature diff filters out unrelated
    // bumps (queue/playback sync); `getRoomSync()` is refreshed before the
    // notifier emits, so the settings read here is always current.
    //
    // Deliberately NOT `ref.listen(roomViewModelProvider, ...)`: that Riverpod
    // edge (Cast→Room), combined with Room→Player (RoomNotifier's listener)
    // and Player→Cast (PlayerNotifier's event-time `ref.read`s), forms a
    // cycle that Riverpod's debug cycle detection rejects with
    // `CircularDependencyError: ... CastNotifier` whenever playback
    // actions read the cast provider. The room notifier exposes this stream
    // for exactly this reason; the `ref.read` here is transient (build-time)
    // and registers no persistent dependency.
    _roomSettingsSub = ref
        .read(roomViewModelProvider.notifier)
        .roomSettingsChanged
        .listen((_) => unawaited(_maybeRecastOnSettingsChange()));
    _statusSub = watchCastStatus().listen(
      (json) {
        final snapshot = parseCastStatusSnapshot(json);
        if (snapshot == null) return;
        // Mirror the host's cast session onto the room broadcast so guests
        // can show "host is casting". Lives here (not the room layer) because
        // CastViewModel owns the cast status stream; reading it back from
        // RoomNotifier would create a Riverpod dependency cycle.
        unawaited(_mirrorCastStatusToRoom(snapshot));
        final prevPhase = state.snapshot?.phase ?? CastPhase.idle;
        // Session over (disconnected / media ended / failure): hand control
        // back to the local player and clear the active cast UI.
          if (snapshot.phase == CastPhase.idle ||
              snapshot.phase == CastPhase.error) {
            // Session over (disconnected / media ended / failure): stop the
            // Android transcode and hand control back to the local player.
            unawaited(_cancelAndroidTranscode());
            // Ignore the terminal idle snapshot that Rust pushes at the very
            // START of a new cast start (session cleanup). While a start is in
            // flight the optimistic connecting state is still authoritative —
            // clearing it here would drop the "Connecting..." feedback and
            // revert the sheet to the device list for the whole handshake.
            if (snapshot.phase == CastPhase.idle &&
                state.connectingDeviceId != null) {
              return;
            }
            if (prevPhase != CastPhase.idle && prevPhase != CastPhase.error) {
              _restoreLocalPlayback(snapshot);
            }
            state = state.copyWith(
              clearSnapshot: true,
              clearConnectingDeviceId: true,
              error: snapshot.phase == CastPhase.error ? snapshot.message : null,
            );
            return;
          }
          _tvPlayingAtEnd = snapshot.playerState == CastPlayerState.playing;
          state = state.copyWith(
            snapshot: _applyVolumePreference(snapshot),
            clearConnectingDeviceId: true,
            clearError: true,
          );
          // Keep the Android transcode window ahead of the receiver.
          unawaited(_maybeAdvanceHlsWindow(snapshot));
      },
      onError: (Object e) {
        state = state.copyWith(error: 'Cast status stream error: $e');
      },
    );
    ref.onDispose(() {
      _statusSub?.cancel();
      _roomSettingsSub?.cancel();
      // Note: the Rust cast session deliberately outlives this notifier —
      // the TV keeps playing if the user navigates away. `watchCastStatus`
      // re-subscribes to the broadcast when the page is visited again.
    });
    return const CastUiState();
  }

  /// Mirror the host's cast session onto the room broadcast so guests can
  /// show "host is casting". Lives here (not the room layer) because
  /// CastViewModel owns the cast status stream; reading it back from
  /// RoomNotifier would create a Riverpod dependency cycle.
  Future<void> _mirrorCastStatusToRoom(CastStatusSnapshot snapshot) async {
    try {
      final server = ref.read(sharingServerProvider);
      if (!server.isRunning) return;
      server.broadcast(
        CastStatusSync(
          active: snapshot.phase != CastPhase.idle &&
              snapshot.phase != CastPhase.error,
          deviceName: snapshot.deviceName,
          phase: snapshot.phase.name,
          playerState: snapshot.playerState?.name,
          positionMs: snapshot.positionMs.toInt(),
          durationMs: snapshot.durationMs.toInt(),
          isPlaying: snapshot.playerState == CastPlayerState.playing,
          timestamp: DateTime.now().toUtc().toIso8601String(),
        ),
      );
    } catch (_) {}
  }

  // --- Getters ---------------------------------------------------------------

  /// Poll the current status once (e.g. after app start, before the stream
  /// delivers anything).
  Future<void> refreshStatus() async {
    final json = await castStatusPoll();
    final snapshot = parseCastStatusSnapshot(json);
    if (snapshot != null) {
      state = state.copyWith(
        snapshot: _applyVolumePreference(snapshot),
        clearConnectingDeviceId: true,
      );
    }
  }

  // --- Discovery -------------------------------------------------------------

  /// Browse mDNS for cast devices (~2.5s), replacing the current list.
  Future<void> discover() async {
    state = state.copyWith(discovering: true, clearError: true);
    try {
      final devices = await discoverCastDevices();
      state = state.copyWith(devices: devices, discovering: false);
    } catch (e) {
      state = state.copyWith(
        discovering: false,
        error: 'Cast device discovery failed: $e',
      );
    }
  }

  // --- Session lifecycle -----------------------------------------------------

  /// Reload the media on the TV when playback settings changed mid-session
  /// (audio mode, lyrics mode, source selection). The reload preserves the
  /// TV's current position; the local engine already switched to the new
  /// sources (the settings sheet / room sync apply them before this runs).
  Future<void> _maybeRecastOnSettingsChange() async {
    final signature = _castSettingsSignature;
    if (signature == _lastCastSettingsSignature) return;
    _lastCastSettingsSignature = signature;
    // No active session: just remember the signature so the next start
    // (which reads live settings) is not treated as a change.
    if (!state.isActive) return;
    final device = _lastDevice;
    if (device == null) return;
    final positionMs = state.snapshot?.positionMs.toInt() ?? 0;
    await _enqueueCast(
      () => _startCast(device, preserveTvState: true, startAtMs: positionMs),
    );
  }

  /// Hand off the currently-playing media to [device].
  ///
  /// Sets the optimistic "connecting" state synchronously so the sheet gives
  /// immediate tap feedback (spinner on the row / mini remote) — the TLS
  /// handshake can take several seconds and Rust only pushes status once the
  /// session is established.
  Future<void> startCast(CastDevice device) {
    _lastDevice = device;
    // A fresh session (no active cast before this start) starts from the
    // receiver's own volume; once the user touches the slider the app-side
    // value wins for the rest of the session.
    if (!state.isActive) _userCastVolumeActive = false;
    // Whether a cast session is already running when this start is issued:
    // a media switch must preserve the TV's own state, while a fresh session
    // preserves the local player's state.
    final wasCasting = state.isActive;
    state = state.copyWith(
      connectingDeviceId: device.uuid,
      snapshot: CastStatusSnapshot(
        phase: CastPhase.connecting,
        deviceName: device.friendlyName,
        playerState: CastPlayerState.idle,
        positionMs: PlatformInt64Util.from(0),
        durationMs: PlatformInt64Util.from(0),
        volume: 1,
        muted: false,
      ),
      clearError: true,
    );
    return _enqueueCast(() => _startCast(device, preserveTvState: wasCasting));
  }

  /// Switch the media on the TV to the engine's current display source
  /// (e.g. after selecting a queue item while casting). The session is
  /// re-created on the same device: register the new media (with transcode
  /// if needed) and reload the receiver, with no local playback involved.
  Future<void> switchMedia() async {
    final device = _lastDevice;
    if (device == null) {
      state = state.copyWith(error: 'No active cast device.');
      return;
    }
    await startCast(device);
    // Failed switches surface the error in the cast sheet; keep local
    // playback paused with the new unit loaded.
    if (state.error != null) return;
    // The TV is the display; when the session ends, continue on the phone
    // with the newly-selected media where the TV left off.
    _resumeAfterCast = true;
    _resumePositionMs = 0;
  }

  Future<void> _startCast(CastDevice device,
      {bool preserveTvState = false, int? startAtMs}) async {
    final engine = _engine;
    if (engine == null) return;

    // The settings snapshot this session's media was built from; a later
    // settings change reloads the TV via [_maybeRecastOnSettingsChange].
    _lastCastSettingsSignature = _castSettingsSignature;

    final info = engine.currentDisplaySource();
    if (info == null) {
      state = state.copyWith(
        clearConnectingDeviceId: true,
        clearSnapshot: true,
        error: 'No display source is active to cast.',
      );
      return;
    }

    // Remember where playback was so it can be restored when the cast
    // session ends (disconnect, failure, or media end). A fresh session
    // preserves the local player's state; a media switch preserves the
    // TV's state (the local engine is paused underneath an active cast).
    final wasPlaying =
        preserveTvState ? _tvPlayingAtEnd : engine.currentState.isPlaying;
    _resumeAfterCast = wasPlaying;
    _resumePositionMs = engine.currentState.position.inMilliseconds;
    _tvPlayingAtEnd = true;

    // The TV becomes the display: pause the local players so there is no
    // independent playback underneath the cast session.
    await engine.pause();

    final unit = engine.currentState.currentUnit;
    final hover = engine.currentState.activeHoverSource;
    // Lyrics mode off disables the TV lyrics entirely (no burn-in, no WebVTT
    // track); otherwise ship the same lyrics the phone displays.
    final settings = getRoomSync().settings;
    final lyrics = settings.lyricsMode == LyricsMode.off
        ? null
        : await _readLyricsForCast(info);
    final videoOffsetMs =
        info.videoOffsetMs +
        (hover is HoverSource ? hover.offset.inMilliseconds : 0);

    // --- Android: probe and transcode AV1 via FFmpegKit (Dart) -------------
    // No ffmpeg binary exists on Android; the Rust cast core accepts a
    // pre-transcoded HLS dir (`castStartExternalHls`). Desktop keeps the
    // Rust spawn path (probe inside `cast_start`). An audio remap (separate
    // accompaniment source) also forces the transcode, mirroring
    // `want_audio_remap` in `cast_api.rs`.
    String? hlsDir;
    var lyricsForCast = lyrics;
    if (Platform.isAndroid && info.isLocalFile) {
      await _cancelAndroidTranscode();
      final codec = await CastTranscodeKit.probeVideoCodec(info.pathOrUrl);
      final wantsRemap = info.audioPathOrUrl != null;
      if ((codec != null && CastTranscodeKit.needsTranscode(codec)) ||
          wantsRemap) {
        final tx = await _startAndroidTranscode(
          source: info.pathOrUrl,
          lyrics: lyrics,
          videoOffsetMs: videoOffsetMs,
          audioSource: info.audioPathOrUrl,
        );
        if (tx == null) {
          _restoreLocalPlayback(state.snapshot);
          state = state.copyWith(
            clearSnapshot: true,
            clearConnectingDeviceId: true,
            error: 'Cast transcode failed: no HLS output was produced.',
          );
          return;
        }
        hlsDir = tx.dir;
        lyricsForCast = tx.lyricsTextForCast;
      }
    }

    final media = CastMedia(
      kind: info.kind,
      pathOrUrl: info.pathOrUrl,
      audioPathOrUrl: info.audioPathOrUrl,
      title: unit?.metadata.title ?? '',
      durationMs: info.durationMs > 0
          ? PlatformInt64Util.from(info.durationMs)
          : null,
      lyricsText: lyricsForCast,
      videoOffsetMs: PlatformInt64Util.from(videoOffsetMs),
    );

    // Fresh session: resume the TV at the local position. Media switch /
    // settings recast: the local position is stale (the previous media) —
    // start at the TV's own position when one was given, else at 0.
    final startPos = preserveTvState
        ? (startAtMs == null ? null : PlatformInt64Util.from(startAtMs))
        : PlatformInt64Util.from(_resumePositionMs);

    try {
      if (hlsDir != null) {
        // Android: the FFmpegKit pipeline already produced the HLS stream.
        await castStartExternalHls(
          device: device,
          media: media,
          startPlaying: wasPlaying,
          startPositionMs: startPos,
          hlsDir: hlsDir,
        );
      } else {
        await castStart(
          device: device,
          media: media,
          startPlaying: wasPlaying,
          startPositionMs: startPos,
        );
      }
      // The receiver's status stream takes over the UI from here.
      state = state.copyWith(clearConnectingDeviceId: true);
    } catch (e) {
      // Back out of the optimistic connecting state so the sheet returns
      // to the device list with the failure visible — and hand playback
      // back to the local player.
      await _cancelAndroidTranscode();
      _restoreLocalPlayback(state.snapshot);
      state = state.copyWith(
        clearSnapshot: true,
        clearConnectingDeviceId: true,
        error: 'Cast start failed: $e',
      );
    }
  }

  /// Stop the cast session (TV returns to its home screen; phone resumes
  /// as the display).
  Future<void> stop() async {
    final snapshot = state.snapshot;
    if (snapshot != null) {
      _tvPlayingAtEnd =
          snapshot.playerState == CastPlayerState.playing ||
          snapshot.phase == CastPhase.playing;
      final pos = snapshot.positionMs.toInt();
      if (pos > 0) _resumePositionMs = pos;
    }
    // Stop the Android FFmpegKit session before Rust removes its output dir.
    await _cancelAndroidTranscode();
    try {
      await castStop();
    } catch (e) {
      state = state.copyWith(error: 'Cast stop failed: $e');
    }
    // The status stream delivers a terminal idle snapshot; it triggers the
    // local playback restore. In case it never arrives (e.g. stream hiccup),
    // restore here as well — the session is gone either way.
    _restoreLocalPlayback(snapshot);
  }

  // --- Remote control --------------------------------------------------------

  Future<void> play() async {
    try {
      await castPlay();
    } catch (e) {
      state = state.copyWith(error: '$e');
    }
  }

  Future<void> pause() async {
    try {
      await castPause();
    } catch (e) {
      state = state.copyWith(error: '$e');
    }
  }

  Future<void> seek(int positionMs) async {
    // Android: a forward seek beyond the generated window must restart the
    // transcode at the target first, otherwise the receiver stalls at the
    // last generated segment (mirrors `cast_seek` on desktop).
    final tx = _transcode;
    if (tx != null) {
      final posSecs = positionMs / 1000.0;
      final generated = CastTranscodeKit.generatedSeconds(tx.dir);
      if (posSecs > generated + 8) {
        final target = posSecs >= 1 ? posSecs : 1.0;
        _transcodeRestartTarget = target;
        await CastTranscodeKit.restartAt(
          source: tx.source,
          outDir: tx.dir,
          assPath: tx.assPath,
          audioSource: tx.audioSource,
          targetSecs: target,
          useMediaCodec: tx.useMediaCodec,
          onFailure: _transcodeFailed,
        );
      }
    }
    try {
      await castSeek(positionMs: PlatformInt64Util.from(positionMs));
    } catch (e) {
      state = state.copyWith(error: '$e');
    }
  }

  Future<void> setVolume(double level) async {
    final clamped = level.clamp(0.0, 1.0);
    // The receiver reports its master volume in status pushes, which is not
    // the session volume we set: once the user touches the slider, the
    // app-side value is authoritative and survives status updates.
    _userCastVolume = clamped;
    _userCastVolumeActive = true;
    final snap = state.snapshot;
    if (snap != null) {
      state = state.copyWith(
        snapshot: CastStatusSnapshot(
          phase: snap.phase,
          deviceName: snap.deviceName,
          playerState: snap.playerState,
          positionMs: snap.positionMs,
          durationMs: snap.durationMs,
          volume: clamped,
          muted: clamped <= 0,
          message: snap.message,
        ),
        clearError: true,
      );
    }
    try {
      await castSetVolume(level: clamped);
    } catch (e) {
      state = state.copyWith(error: '$e');
    }
  }

  // --- Local hand-off --------------------------------------------------------

  /// Resume local playback where it left off, synced to the TV's final
  /// position. Runs when the cast session ends (disconnect / failure / stop).
  void _restoreLocalPlayback(CastStatusSnapshot? snapshot) {
    final engine = _engine;
    final shouldResume = _resumeAfterCast && _tvPlayingAtEnd;
    _resumeAfterCast = false;
    if (engine == null) return;

    // Prefer the TV's last known position over the stale local one.
    final posMs = (snapshot?.positionMs.toInt() ?? 0) > 0
        ? snapshot!.positionMs.toInt()
        : _resumePositionMs;

    unawaited(() async {
      if (posMs > 0) {
        await engine.seekTo(Duration(milliseconds: posMs));
      }
      if (shouldResume) {
        await engine.resume();
      } else if (engine.currentState.isPlaying) {
        await engine.pause();
      }
    }());
  }

  // --- Lyrics feed ------------------------------------------------------------

  /// Read the lyrics to ship to the TV, in priority order:
  /// 1. the active hover source's raw text (local file or proxied URL) —
  ///    the same lyrics the phone displays;
  /// 2. the already-parsed lyrics document (covers API-sourced lyrics,
  ///    which have no readable raw text) re-serialized to BLRC;
  /// 3. a companion `<media>.lrc` / `.blrc` / `.txt` file next to the
  ///    display source file.
  ///
  /// Returns null when no lyrics exist. Conversion to WebVTT happens in
  /// Rust (`lyrics_to_webvtt`), which auto-detects LRC and BLRC.
  Future<String?> _readLyricsForCast(PlayerCastInfo info) async {
    final hover = _engine?.currentState.activeHoverSource;
    if (hover != null) {
      try {
        final raw = await _readLyricsContent(hover);
        if (raw != null && raw.trim().isNotEmpty) return raw;
      } catch (_) {
        // Fall through to the parsed doc / sidecar probe.
      }
      final parsed = ref.read(playerViewModelProvider.notifier).currentLyrics;
      if (parsed != null && parsed.lines.isNotEmpty) {
        try {
          return await serializeToBlrc(doc: parsed);
        } catch (_) {
          // Fall through to the sidecar probe.
        }
      }
    }
    return _readSidecarLyrics(info);
  }

  /// Resolve a lyrics source's raw text: local file or (proxied) remote
  /// URL. Returns null for origins without readable text (e.g. API
  /// sources, which are only available as the parsed document).
  Future<String?> _readLyricsContent(Source source) async {
    return switch (source.origin) {
      LocalFileOrigin(path: final p) =>
        File(p).existsSync() ? File(p).readAsString() : null,
      UrlOrigin(url: final u) => await _fetchUrl(u),
      RemoteSourceOrigin(proxyUrl: final u) => await _fetchUrl(u),
      _ => null,
    };
  }

  Future<String?> _fetchUrl(String url) async {
    try {
      final res = await http.get(Uri.parse(url));
      return res.statusCode == 200 ? res.body : null;
    } catch (_) {
      return null;
    }
  }

  /// Read a companion lyrics file (`<media>.lrc` / `.blrc` / `.txt`) next to
  /// the display source file so the TV shows synchronized lyrics. Returns
  /// null when none exists.
  Future<String?> _readSidecarLyrics(PlayerCastInfo info) async {
    if (!info.isLocalFile) return null;
    final base = info.pathOrUrl;
    for (final ext in const ['.lrc', '.blrc', '.txt']) {
      final candidate = '${_stripExtension(base)}$ext';
      try {
        final file = File(candidate);
        if (file.existsSync()) {
          final text = file.readAsStringSync();
          if (text.trim().isNotEmpty) return text;
        }
      } catch (_) {
        // Ignore unreadable sidecars; cast without lyrics.
      }
    }
    return null;
  }

  String _stripExtension(String path) {
    final lastDot = path.lastIndexOf('.');
    final lastSep = path.lastIndexOf(RegExp(r'[/\\]'));
    if (lastDot > lastSep) return path.substring(0, lastDot);
    return path;
  }
}

/// Decode the status JSON string into a map, or null when malformed.
Map<String, dynamic>? _tryDecodeStatusMap(String json) {
  try {
    final decoded = jsonDecode(json);
    return decoded is Map<String, dynamic> ? decoded : null;
  } catch (_) {
    return null;
  }
}

/// Parse a serde-camelCase `CastStatusSnapshot` JSON string into the typed
/// FRB mirror. Returns null for malformed payloads (e.g. the empty string).
CastStatusSnapshot? parseCastStatusSnapshot(String json) {
  if (json.trim().isEmpty) return null;
  final map = _tryDecodeStatusMap(json);
  if (map == null) return null;

  var phase = CastPhase.idle;
  switch (map['phase'] as String?) {
    case 'connecting':
      phase = CastPhase.connecting;
    case 'connected':
      phase = CastPhase.connected;
    case 'loading':
      phase = CastPhase.loading;
    case 'playing':
      phase = CastPhase.playing;
    case 'paused':
      phase = CastPhase.paused;
    case 'buffering':
      phase = CastPhase.buffering;
    case 'error':
      phase = CastPhase.error;
    default:
      phase = CastPhase.idle;
  }

  CastPlayerState? playerState;
  // The Rust side serializes `CastPlayerState` with
  // `#[serde(rename_all = "SCREAMING_SNAKE_CASE")]`, so the wire values are
  // `IDLE`/`PLAYING`/`PAUSED`/`BUFFERING`. Compare case-insensitively; the
  // exact case no longer matters for `_tvPlayingAtEnd` (which drives whether
  // a media switch on the TV resumes playing or pauses).
  switch ((map['playerState'] as String?)?.toUpperCase()) {
    case 'IDLE':
      playerState = CastPlayerState.idle;
    case 'PLAYING':
      playerState = CastPlayerState.playing;
    case 'PAUSED':
      playerState = CastPlayerState.paused;
    case 'BUFFERING':
      playerState = CastPlayerState.buffering;
    default:
      playerState = null;
  }

  return CastStatusSnapshot(
    phase: phase,
    deviceName: map['deviceName'] as String?,
    playerState: playerState,
    positionMs: PlatformInt64Util.from(_asInt(map['positionMs'])),
    durationMs: PlatformInt64Util.from(_asInt(map['durationMs'])),
    volume: (map['volume'] as num?)?.toDouble() ?? 1.0,
    muted: map['muted'] as bool? ?? false,
    message: map['message'] as String?,
  );
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return 0;
}

/// Global provider for the cast notifier.
final castViewModelProvider = NotifierProvider<CastNotifier, CastUiState>(
  CastNotifier.new,
);
