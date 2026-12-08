import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app/providers.dart';
import '../models/lyric_font.dart';
import '../models/sharing_protocol.dart' show CastStatusSync;

import '../room/room_state.dart';

import '../sharing/room_view_model.dart';
import '../src/rust/api/cast_api.dart';
import '../src/rust/api/lyrics_api.dart';
import '../src/rust/api/sharing_api.dart' show LyricsMode;

import 'encoder_preference.dart';
import 'player_engine.dart';
import 'video_cache_service.dart';
import 'player_view_model.dart' show playerViewModelProvider;

/// Cast UI state. Plain immutable class (no freezed) - the Dart layer stays
/// thin; the authoritative cast state lives in Rust (`CastStatusSnapshot`).
class CastUiState {
  const CastUiState({
    this.devices = const [],
    this.discovering = false,
    this.connectingDeviceId,
    this.snapshot,
    this.error,
    this.smoothSourceSwitch = true,
    this.smoothSongSwitch = false,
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

  /// Change source *inside* the running stream when the cast can: the
  /// already-buffered seconds stay on the old source and the producer carries
  /// on with the new one at the same URL. When false (or when the stream
  /// cannot continue — different picture size/frame rate), the cast restarts
  /// the stream at a fresh URL, which makes the TV reload.
  final bool smoothSourceSwitch;

  /// Extend the seamless switch across a **song** change: the old song's
  /// buffered tail plays out and the next song continues in the same stream.
  /// Off by default — DLNA carries the title/cover with the URI push, so the
  /// TV would keep showing the previous song's metadata.
  final bool smoothSongSwitch;

  CastUiState copyWith({
    List<CastDevice>? devices,
    bool? discovering,
    String? connectingDeviceId,
    CastStatusSnapshot? snapshot,
    String? error,
    bool? smoothSourceSwitch,
    bool? smoothSongSwitch,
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
      smoothSourceSwitch: smoothSourceSwitch ?? this.smoothSourceSwitch,
      smoothSongSwitch: smoothSongSwitch ?? this.smoothSongSwitch,
    );
  }

  // --- Computed (view-facing) -------------------------------------------------

  CastPhase get phase => snapshot?.phase ?? CastPhase.idle;

  bool get isActive => snapshot != null && snapshot!.phase != CastPhase.idle;

  String? get deviceName => snapshot?.deviceName;
}

/// Riverpod notifier bridging the Flutter shell to the Rust cast core.
///
/// All cast protocol logic (discovery, TLS session, media serving) runs in
/// Rust; this notifier only relays commands and surfaces the receiver-driven
/// status stream. When casting, lyrics are pre-recorded into the video
/// (faster than real-time) before handoff — no Dart-side transcode needed.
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

  /// Dedupe/throttle state for the host→guests cast mirror.
  ///
  /// The cast status stream also ticks position while playing; forwarding
  /// every frame put a full `cast_status_sync` payload on the wire to every
  /// guest several times a second. Guests only render the device/phase and a
  /// coarse position, so transitions go out immediately while position-only
  /// updates are throttled.
  String? _lastCastMirrorSignature;
  int _lastCastMirrorPositionMs = 0;
  DateTime? _lastCastMirrorAt;

  /// Minimum gap between position-only mirror broadcasts.
  static const _castMirrorMinInterval = Duration(seconds: 2);

  /// Position movement that makes a refresh worth sending.
  static const _castMirrorPositionStepMs = 1000;

  /// Signature of the playback settings that change what is sent to the TV:
  /// the audio mode (original/accompaniment), the lyrics mode (off disables
  /// the TV lyrics entirely), the selected source ids, and every display
  /// setting the receiver's lyric layer depends on — changing any of them
  /// must trigger a recast so the TV's drawn lyrics track the settings. Read from
  /// the synchronous Rust room cache (the single source of truth; `RoomState`
  /// itself only carries remote playback fields).
  String get _castSettingsSignature {
    try {
      final s = getRoomSync().settings;
      return '${s.audioMode}|${s.lyricsMode.name}|${s.sourceSelection}|'
          'sim=${s.enableLyricsProgress}|dm=${s.displayMode.name}|'
          'fade=${s.lyricFadeDelay}|prev=${s.nextLyricPreviewThreshold}|'
          'cd=${s.countdownThreshold}/${s.countdownDisplaySeconds}'
          '/${s.countdownDotSize}';
    } catch (_) {
      return '';
    }
  }

  /// Serializes session starts: a new start awaits any in-flight one so
  /// rapid switches (e.g. queue clicks while casting) cannot interleave
  /// disconnect/reconnect sequences on the Rust side.
  Future<void> _castChain = Future.value();

  Future<void> _enqueueCast(Future<void> Function() action) {
    debugPrint('[CastVM] _enqueueCast: queueing action');
    final next = _castChain.then((_) {
      debugPrint('[CastVM] _enqueueCast: executing action');
      return action();
    });
    _castChain = next.catchError((Object e) {
      debugPrint(
        '[CastVM] _enqueueCast: action error (swallowed for chain): $e',
      );
    });
    return next;
  }

  /// Raise the phone-side foreground service for an active cast.
  ///
  /// The local player is paused for the whole session, so audio_service's
  /// foreground state (which stops on pause by default) cannot own this
  /// lifetime. Refusals are logged by the service wrapper and must not turn a
  /// working cast into a failed one.
  Future<void> _startCastForeground(String deviceName) =>
      ref.read(castForegroundServiceProvider).start(deviceName);

  Future<void> _stopCastForeground() =>
      ref.read(castForegroundServiceProvider).stop();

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

  /// Persisted cast preference (device-local: the cast belongs to this
  /// phone, not to the room).
  static const _kSmoothSwitchPref = 'cast.smoothSourceSwitch';
  static const _kSmoothSongSwitchPref = 'cast.smoothSongSwitch';

  Future<void> _loadCastPreferences() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final smooth = prefs.getBool(_kSmoothSwitchPref) ?? true;
      final acrossSongs = prefs.getBool(_kSmoothSongSwitchPref) ?? false;
      state = state.copyWith(
        smoothSourceSwitch: smooth,
        smoothSongSwitch: acrossSongs,
      );
    } catch (_) {
      // Defaults are fine; a failed read must not break the sheet.
    }
  }

  /// Store the cross-song preference; the next song change obeys it.
  Future<void> setSmoothSongSwitch(bool value) async {
    state = state.copyWith(smoothSongSwitch: value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kSmoothSongSwitchPref, value);
    } catch (_) {}
  }

  /// Store the seamless-switch preference; the next source change obeys it.
  Future<void> setSmoothSourceSwitch(bool value) async {
    state = state.copyWith(smoothSourceSwitch: value);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kSmoothSwitchPref, value);
    } catch (_) {}
  }

  @override
  CastUiState build() {
    _engine = ref.watch(playerEngineProvider);
    unawaited(_loadCastPreferences());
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
          // Ignore the terminal idle snapshot that Rust pushes at the very
          // START of a new cast start (session cleanup). While a start is in
          // flight the optimistic connecting state is still authoritative —
          // clearing it here would drop the "Connecting..." feedback and
          // revert the sheet to the device list for the whole handshake.
          if (snapshot.phase == CastPhase.idle &&
              state.connectingDeviceId != null) {
            return;
          }
          unawaited(_stopCastForeground());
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
        // A cast that outlived a Flutter restart (the Rust session is static
        // native state) reaches this listener with no local foreground
        // service. Re-adopt it; the start path below already raised it for
        // every normal session.
        if (prevPhase == CastPhase.idle) {
          unawaited(_startCastForeground(snapshot.deviceName ?? 'TV'));
        }
        _tvPlayingAtEnd = snapshot.playerState == CastPlayerState.playing;
        state = state.copyWith(
          snapshot: _applyVolumePreference(snapshot),
          clearConnectingDeviceId: true,
          clearError: true,
        );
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
  ///
  /// Deduped and throttled: a cast status tick with the same device/phase/
  /// player state only crosses the wire when the position moved a whole
  /// second AND the minimum interval elapsed. Every transition (start,
  /// pause, buffering, song end, idle) is a signature change and is sent
  /// immediately.
  Future<void> _mirrorCastStatusToRoom(CastStatusSnapshot snapshot) async {
    try {
      final server = ref.read(sharingServerProvider);
      if (!server.isRunning) return;
      final active =
          snapshot.phase != CastPhase.idle && snapshot.phase != CastPhase.error;
      final positionMs = snapshot.positionMs.toInt();
      final signature =
          '$active|${snapshot.deviceName}|${snapshot.phase.name}|'
          '${snapshot.playerState?.name}|${snapshot.durationMs.toInt()}';
      final now = DateTime.now();
      final transitioned = signature != _lastCastMirrorSignature;
      final positionAdvanced =
          (positionMs - _lastCastMirrorPositionMs).abs() >=
          _castMirrorPositionStepMs;
      final intervalElapsed =
          _lastCastMirrorAt == null ||
          now.difference(_lastCastMirrorAt!) >= _castMirrorMinInterval;
      if (!transitioned && !(positionAdvanced && intervalElapsed)) return;
      _lastCastMirrorSignature = signature;
      _lastCastMirrorPositionMs = positionMs;
      _lastCastMirrorAt = now;
      server.broadcast(
        CastStatusSync(
          active: active,
          deviceName: snapshot.deviceName,
          phase: snapshot.phase.name,
          playerState: snapshot.playerState?.name,
          positionMs: positionMs,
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

  /// Browse for DLNA renderers.
  ///
  /// Rust returns its passive-listener cache instantly (that cache sees the
  /// unicast SSDP `NOTIFY` KTV/hotel TVs send after the venue's QR auth) and
  /// otherwise waits for the first renderer found by the multicast, broadcast
  /// or unicast LAN scan. [force] drops the cache first, for "search again"
  /// after moving to another room.
  Future<void> discover({bool force = false}) async {
    if (force) castForgetDevices();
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

  /// Debug-build-only escape hatch: probe a single host directly (no SSDP)
  /// and hand off the media to the first renderer it serves.
  ///
  /// This is for a local renderer plus `adb reverse`, or a host firewall that
  /// blocks the phone from reaching the PC. It is **not** the normal cast
  /// path, is hidden from release builds, and must never be described as
  /// discovery or as requirement 1/4 evidence. Given a bare `ip`, `ip:port`,
  /// or a full description URL, Rust TCP-probes the host's common UPnP
  /// description paths and returns the first MediaRenderer it finds.
  Future<void> probeAndStart(String target) async {
    final trimmed = target.trim();
    if (trimmed.isEmpty) return;
    state = state.copyWith(discovering: true, clearError: true);
    try {
      final device = await castProbeManual(target: trimmed);
      state = state.copyWith(discovering: false);
      await startCast(device);
    } catch (e) {
      state = state.copyWith(
        discovering: false,
        error: 'No renderer found at "$trimmed": $e',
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
      () => _startCast(
        device,
        preserveTvState: true,
        startAtMs: positionMs,
        survivingSnapshot: state.snapshot,
      ),
    );
  }

  /// Hand off the currently-playing media to [device].
  ///
  /// Sets the optimistic "connecting" state synchronously so the sheet gives
  /// immediate tap feedback (spinner on the row / mini remote) — the TLS
  /// handshake can take several seconds and Rust only pushes status once the
  /// session is established.
  Future<void> startCast(CastDevice device) {
    debugPrint(
      '[CastVM] startCast called: ${device.friendlyName} (${device.host}:${device.port})',
    );
    _lastDevice = device;
    // A fresh session (no active cast before this start) starts from the
    // receiver's own volume; once the user touches the slider the app-side
    // value wins for the rest of the session.
    if (!state.isActive) _userCastVolumeActive = false;
    // Whether a cast session is already running when this start is issued:
    // a media switch must preserve the TV's own state, while a fresh session
    // preserves the local player's state.
    final wasCasting = state.isActive;
    // A failed mid-session start has to fall back to the live session's
    // status: the optimistic "connecting" state below replaces it, but on a
    // refusal (e.g. an undecodable codec) Rust keeps the previous session
    // running — the sheet must show that session again, not a stuck spinner.
    final survivingSnapshot = wasCasting ? state.snapshot : null;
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
    return _enqueueCast(
      () => _startCast(
        device,
        preserveTvState: wasCasting,
        survivingSnapshot: survivingSnapshot,
      ),
    );
  }

  /// Switch the media on the TV to the engine's current display source
  /// (e.g. after selecting a queue item while casting). The session is
  /// re-created on the same device: register the new media and reload the
  /// receiver, with no local playback involved.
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

  // ── Recording for cast ────────────────────────────────────────────────

  /// BLRC lyrics plus the lyric-layer style for the TV.
  ///
  /// `blrc` and `style` are null when the receiver must not draw a lyric
  /// layer (mode `off`, no lyrics loaded, or serialization failed), but the
  /// font is always returned: a downscale-only pipeline still builds a
  /// renderer, and the TV is a black box with no copy of our face.
  Future<({String? blrc, LyricStyle? style, Uint8List fontData})>
  _castLyricsPayload() async {
    var fontData = Uint8List(0);
    try {
      final settings = getRoomSync().settings;
      fontData = await _castLyricFontData(settings.lyricFontFamily);
      // `LyricsMode.off` means the TV must not carry a lyric layer at all —
      // sending one would draw lyrics the in-app display does not show.
      if (settings.lyricsMode == LyricsMode.off) {
        debugPrint('[CastVM] _castLyricsPayload: lyrics mode OFF');
        return (blrc: null, style: null, fontData: fontData);
      }
      // currentLyrics lives on PlayerState (the Riverpod state), not PlaybackState.
      final lyrics = ref.read(playerViewModelProvider).currentLyrics;
      if (lyrics == null || lyrics.lines.isEmpty) {
        debugPrint(
          '[CastVM] _castLyricsPayload: no lyrics '
          '(lineCount=${lyrics?.lines.length ?? 0})',
        );
        return (blrc: null, style: null, fontData: fontData);
      }
      final blrc = await serializeToBlrc(doc: lyrics);
      if (blrc.trim().isEmpty) {
        debugPrint('[CastVM] _castLyricsPayload: empty BLRC');
        return (blrc: null, style: null, fontData: fontData);
      }
      debugPrint(
        '[CastVM] _castLyricsPayload: ${lyrics.lines.length} lines, '
        '${blrc.length} chars (mode=${settings.lyricsMode.name}, '
        'font=${fontData.length} bytes)',
      );
      return (
        blrc: blrc,
        fontData: fontData,
        style: LyricStyle(
          lyricsMode: settings.lyricsMode.name,
          enableProgress: settings.enableLyricsProgress,
          fadeDelayS: PlatformInt64Util.from(settings.lyricFadeDelay),
          previewThresholdS: PlatformInt64Util.from(
            settings.nextLyricPreviewThreshold,
          ),
          countdownThresholdS: PlatformInt64Util.from(
            settings.countdownThreshold,
          ),
          countdownDisplayS: PlatformInt64Util.from(
            settings.countdownDisplaySeconds,
          ),
          countdownDotSize: settings.countdownDotSize,
        ),
      );
    } catch (e) {
      debugPrint('[CastVM] _castLyricsPayload: $e');
      return (blrc: null, style: null, fontData: fontData);
    }
  }

  /// The lyric face the app draws with, as bytes for the compositor.
  ///
  /// The TV is a black box (requirement 4): it has no copy of our fonts and
  /// no way to be given one. The burned-in layer can only match the on-screen
  /// display if both are drawn from the same file, and that file lives inside
  /// the app — so the layer which already resolves it for the widgets is the
  /// one that sends it across the bridge.
  ///
  /// Returns empty bytes when nothing is bundled, which Rust treats as "no
  /// picture stream" rather than silently falling back to a different face.
  Future<Uint8List> _castLyricFontData(String? family) async {
    final asset = lyricFontAssetFor(resolveLyricFontFamily(family));
    if (asset == null) {
      debugPrint('[CastVM] _castLyricFontData: no bundled asset for "$family"');
      return Uint8List(0);
    }
    try {
      final data = await rootBundle.load(asset);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } catch (e) {
      debugPrint('[CastVM] _castLyricFontData: failed to load $asset: $e');
      return Uint8List(0);
    }
  }

  Future<void> _startCast(
    CastDevice device, {
    bool preserveTvState = false,
    int? startAtMs,
    CastStatusSnapshot? survivingSnapshot,
  }) async {
    debugPrint('[CastVM] _startCast: entered');
    final engine = _engine;
    if (engine == null) {
      debugPrint('[CastVM] _startCast: engine is null, aborting');
      state = state.copyWith(
        clearConnectingDeviceId: true,
        clearSnapshot: true,
        error: 'Player engine not ready.',
      );
      return;
    }

    try {
      // The settings snapshot this session's media was built from; a later
      // settings change reloads the TV via [_maybeRecastOnSettingsChange].
      _lastCastSettingsSignature = _castSettingsSignature;

      debugPrint('[CastVM] _startCast: getting display source');
      final info = engine.currentDisplaySource();
      if (info == null) {
        debugPrint('[CastVM] _startCast: display source is null, aborting');
        state = state.copyWith(
          clearConnectingDeviceId: true,
          clearSnapshot: true,
          error: 'No display source is active to cast.',
        );
        return;
      }
      debugPrint(
        '[CastVM] _startCast: display source = ${info.pathOrUrl} (kind=${info.kind}, isLocal=${info.isLocalFile})',
      );

      // Remember where playback was so it can be restored when the cast
      // session ends (disconnect, failure, or media end). A fresh session
      // preserves the local player's state; a media switch preserves the
      // TV's state (the local engine is paused underneath an active cast).
      final wasPlaying = preserveTvState
          ? _tvPlayingAtEnd
          : engine.currentState.isPlaying;
      _resumeAfterCast = wasPlaying;
      _resumePositionMs = engine.currentState.position.inMilliseconds;
      _tvPlayingAtEnd = true;

      // Own the process/network lifetime before the local player pauses:
      // audio_service drops its foreground state on pause, and without this
      // service Android can freeze the Rust producer the moment beadline is
      // backgrounded.
      await _startCastForeground(device.friendlyName);

      // The TV becomes the display: pause the local players so there is no
      // independent playback underneath the cast session.
      debugPrint('[CastVM] _startCast: pausing engine');
      await engine.pause();
      debugPrint('[CastVM] _startCast: engine paused');

      final unit = engine.currentState.currentUnit;
      final hover = engine.currentState.activeHoverSource;
      debugPrint(
        '[CastVM] _startCast: currentUnit=${unit?.metadata.title}, hover=$hover',
      );

      final videoOffsetMs = info.videoOffsetMs;
      final lyricOffsetMs = info.lyricOffsetMs;
      debugPrint(
        '[CastVM] _startCast: videoOffsetMs=$videoOffsetMs '
        'lyricOffsetMs=$lyricOffsetMs',
      );

      // Lyrics travel as BLRC alongside the media. A DLNA renderer cannot
      // draw anything itself, so this is the compositor's input: the lyric
      // layer will be burned into the picture on the phone before it is
      // encoded and served.
      final lyricsPayload = await _castLyricsPayload();
      final hwEncode = await loadEncoderMode();

      debugPrint(
        '[CastVM] _startCast: building CastMedia (kind=${info.kind}, '
        'url=${info.pathOrUrl}, lyrics=${lyricsPayload.blrc != null}, '
        'font=${lyricsPayload.fontData.length})',
      );
      final songDurationMs = unit?.metadata.duration.inMilliseconds ?? 0;
      final media = CastMedia(
        kind: info.kind,
        pathOrUrl: info.pathOrUrl,
        // Same song + same id is what makes an in-place source change safe:
        // the stream continues its own timeline instead of jumping songs.
        mediaId: unit?.id ?? '',
        hwEncode: hwEncode,
        smoothSourceSwitch: state.smoothSourceSwitch,
        smoothSongSwitch: state.smoothSongSwitch,
        audioPathOrUrl: info.audioPathOrUrl,
        title: unit?.metadata.title ?? '',
        // `info.durationMs` is the display source's container duration; the
        // seek bar and the unit are authoritative on the audio timeline.
        durationMs: songDurationMs > 0
            ? PlatformInt64Util.from(songDurationMs)
            : info.durationMs > 0
            ? PlatformInt64Util.from(info.durationMs)
            : null,
        videoOffsetMs: PlatformInt64Util.from(videoOffsetMs),
        audioOffsetMs: PlatformInt64Util.from(info.audioOffsetMs),
        lyricOffsetMs: PlatformInt64Util.from(lyricOffsetMs),
        lyricsBlrc: lyricsPayload.blrc,
        style: lyricsPayload.style,
        fontData: lyricsPayload.fontData,
      );

      // Fresh session resumes at the local position; media switch / settings
      // recast keeps the TV's own position when one was given, else starts at 0.
      final startPos = preserveTvState
          ? (startAtMs == null ? null : PlatformInt64Util.from(startAtMs))
          : PlatformInt64Util.from(_resumePositionMs);

      debugPrint(
        '[CastVM] _startCast: calling castStart to ${device.host}:${device.port}',
      );
      await castStart(
        device: device,
        media: media,
        startPlaying: wasPlaying,
        startPositionMs: startPos,
      );
      // The receiver's status stream takes over the UI from here.
      debugPrint(
        '[CastVM] _startCast: FRB call succeeded, clearing connectingDeviceId',
      );
      state = state.copyWith(clearConnectingDeviceId: true);
      // A cast is live: allow the look-ahead scheduler to warm the queue.
      ref.read(videoCacheServiceProvider).startLookAhead();
    } catch (e, st) {
      debugPrint('[CastVM] _startCast: EXCEPTION: $e');
      debugPrint('[CastVM] _startCast: stacktrace: $st');
      // A failed fresh start has no session behind it; stop owning the
      // foreground. A mid-session refusal that reports a surviving snapshot
      // must keep it: the TV is still playing the previous pipeline.
      if (!preserveTvState || survivingSnapshot == null) {
        unawaited(_stopCastForeground());
      }
      if (preserveTvState) {
        // A mid-session switch/recast that Rust refused before retiring the
        // previous pipeline (undecodable codec, missing file/face — every
        // check that can refuse runs first for exactly this reason): the TV
        // is still playing the previous song. Restore that session's status
        // in place of the optimistic "connecting" state, keep the local
        // engine paused underneath the live session, and surface the
        // refusal — resuming local playback here would put a second audio
        // source under the TV. If the stream did die anyway (a failure after
        // teardown), the renderer's poller reports the dead transport and
        // the status listener restores local playback through its normal
        // path.
        state = state.copyWith(
          clearConnectingDeviceId: true,
          snapshot: survivingSnapshot ?? state.snapshot,
          error: 'Cast start failed: $e',
        );
        return;
      }
      // Fresh start: nothing is playing anywhere. Back out of the optimistic
      // connecting state so the sheet returns to the device list with the
      // failure visible — and hand playback back to the local player.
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
    try {
      await castStop();
    } catch (e) {
      state = state.copyWith(error: 'Cast stop failed: $e');
    }
    await _stopCastForeground();
    // The status stream delivers a terminal idle snapshot; it triggers the
    // local playback restore. In case it never arrives (e.g. stream hiccup),
    // restore here as well — the session is gone either way.
    _restoreLocalPlayback(snapshot);

    // Auto-cache the song that was cast, now that the TV has released it.
    final unit = _engine?.currentState.currentUnit;
    if (unit != null) {
      unawaited(
        ref.read(videoCacheServiceProvider).maybeAutoCacheAfterCast(unit),
      );
    }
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
    // The session is over; stop warming the queue.
    ref.read(videoCacheServiceProvider).stopLookAhead();
    final engine = _engine;
    final shouldResume = _resumeAfterCast && _tvPlayingAtEnd;
    _resumeAfterCast = false;
    if (engine == null) return;

    // Prefer the TV's last known position over the stale local one.
    final posMs = (snapshot?.positionMs.toInt() ?? 0) > 0
        ? snapshot!.positionMs.toInt()
        : _resumePositionMs;

    unawaited(() async {
      final unit = engine.currentState.currentUnit;
      if (!engine.localPlayersLoaded && unit != null) {
        // The cast path selected a new song without opening libmpv. Reopen it
        // locally now that the TV no longer owns playback, at the position the
        // TV reported, rather than seeking the previous song's players.
        await engine.stop();
        await engine.loadOnly(
          unit,
          seekPosition: posMs > 0 ? Duration(milliseconds: posMs) : null,
          openPlayers: true,
        );
      } else if (posMs > 0) {
        await engine.seekTo(Duration(milliseconds: posMs));
      }
      if (shouldResume) {
        await engine.resume();
      } else if (engine.currentState.isPlaying) {
        await engine.pause();
      }
    }());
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
