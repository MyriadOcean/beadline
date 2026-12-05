import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show PlatformInt64Util;

import '../src/rust/api/playback_policy_api.dart' as rust;

/// Who is authoritative for playback state.
enum PlaybackOwner { video, audioPlayer }

/// The selected audio source as the policy needs to see it.
class PlaybackAudioRef {
  const PlaybackAudioRef({
    this.uri,
    this.linked = false,
    this.offset = Duration.zero,
  });

  /// The file the video player would host; `null` when the origin cannot be
  /// opened as a local path/URL.
  final String? uri;

  /// True when this source is the video's own (embedded) track.
  final bool linked;

  /// Alignment offset (`source_media = song_content - offset`).
  final Duration offset;
}

class PlaybackRouteInput {
  const PlaybackRouteInput({
    required this.hasVideo,
    required this.videoOffset,
    this.audio,
  });

  final bool hasVideo;
  final Duration videoOffset;
  final PlaybackAudioRef? audio;
}

class PlaybackRoute {
  const PlaybackRoute({
    required this.owner,
    this.externalAudioUri,
    required this.audioDelay,
    required this.timelineOffset,
    required this.durationFromVideo,
  });

  final PlaybackOwner owner;
  final String? externalAudioUri;
  final Duration audioDelay;
  final Duration timelineOffset;
  final bool durationFromVideo;
}

class PlaybackSeekTargets {
  const PlaybackSeekTargets({this.video, this.audio});

  final Duration? video;
  final Duration? audio;
}

enum PlaybackAudioMode { original, accompaniment }

enum PlaybackDisplayMode { enabled, imageOnly, disabled, hidden }

enum PlaybackDisplayKind { video, image }

class PlaybackSourceCandidate {
  const PlaybackSourceCandidate({
    required this.id,
    required this.priority,
    this.duration,
  });

  final String id;
  final int priority;
  final Duration? duration;
}

class PlaybackDisplayCandidate {
  const PlaybackDisplayCandidate({
    required this.id,
    required this.priority,
    required this.kind,
    this.duration,
  });

  final String id;
  final int priority;
  final PlaybackDisplayKind kind;
  final Duration? duration;
}

class PlaybackAudioSelectionInput {
  const PlaybackAudioSelectionInput({
    required this.preferredMode,
    this.preferredAudioSourceId,
    this.preferredAccompanimentSourceId,
    required this.audio,
    required this.accompaniment,
    this.crossModeFallback = true,
  });

  final PlaybackAudioMode preferredMode;
  final String? preferredAudioSourceId;
  final String? preferredAccompanimentSourceId;
  final List<PlaybackSourceCandidate> audio;
  final List<PlaybackSourceCandidate> accompaniment;
  final bool crossModeFallback;
}

/// Candidates in try-order; the engine loads them and reports the mode that
/// won.
class PlaybackAudioSelection {
  const PlaybackAudioSelection({
    required this.primaryMode,
    required this.primary,
    required this.fallbackMode,
    required this.fallback,
  });

  final PlaybackAudioMode primaryMode;
  final List<String> primary;
  final PlaybackAudioMode fallbackMode;
  final List<String> fallback;
}

class PlaybackDisplaySelectionInput {
  const PlaybackDisplaySelectionInput({
    required this.mode,
    this.preferredId,
    required this.sources,
  });

  final PlaybackDisplayMode mode;
  final String? preferredId;
  final List<PlaybackDisplayCandidate> sources;
}

/// The playback rules the engine applies to the players.
///
/// Production uses [RustPlaybackPolicy]; unit tests (where the FRB library is
/// not loaded) inject a small oracle.
abstract class PlaybackPolicy {
  PlaybackRoute route(PlaybackRouteInput input);

  Duration songPosition(Duration playerPosition, Duration timelineOffset);

  PlaybackSeekTargets seekTargets({
    required Duration songPosition,
    required bool hasVideo,
    required Duration videoOffset,
    required Duration audioOffset,
  });

  PlaybackAudioSelection selectAudio(PlaybackAudioSelectionInput input);

  List<String> selectDisplay(PlaybackDisplaySelectionInput input);

  String? selectHover({
    String? preferredId,
    required List<PlaybackSourceCandidate> sources,
  });

  Duration resolveDuration({
    Duration? selectedAudioDuration,
    required List<PlaybackSourceCandidate> accompaniment,
    required List<PlaybackDisplayCandidate> display,
    required PlaybackDisplayMode displayMode,
  });

  bool isLinkedAudio({String? linkedVideoSourceId, String? displayId});

  /// The queue index to play after the current song completes, or `null` to
  /// stop. Random mode never returns the current index.
  int? nextQueueIndex({
    required PlaybackQueueMode mode,
    required int currentIndex,
    required int queueLength,
    int? randomRoll,
  });
}

/// Queue playback mode, mirroring the app's `PlaybackMode`.
enum PlaybackQueueMode { sequential, repeatAll, repeatOne, random }

/// The Rust implementation: one copy of the rules for every frontend.
class RustPlaybackPolicy implements PlaybackPolicy {
  const RustPlaybackPolicy();

  static int _ms(Duration value) => value.inMilliseconds;

  @override
  PlaybackRoute route(PlaybackRouteInput input) {
    final audio = input.audio;
    final decision = rust.playbackRoute(
      input: rust.RouteInput(
        hasVideo: input.hasVideo,
        videoOffsetMs: PlatformInt64Util.from(_ms(input.videoOffset)),
        audio: audio == null
            ? null
            : rust.AudioSourceRef(
                uri: audio.uri,
                linked: audio.linked,
                offsetMs: PlatformInt64Util.from(_ms(audio.offset)),
              ),
      ),
    );
    return PlaybackRoute(
      owner: decision.owner == rust.RouteOwner.video
          ? PlaybackOwner.video
          : PlaybackOwner.audioPlayer,
      externalAudioUri: decision.externalAudioUri,
      audioDelay: Duration(milliseconds: decision.audioDelayMs.toInt()),
      timelineOffset: Duration(
        milliseconds: decision.timelineOffsetMs.toInt(),
      ),
      durationFromVideo: decision.durationFromVideo,
    );
  }

  @override
  Duration songPosition(Duration playerPosition, Duration timelineOffset) {
    final ms = rust.playbackSongPosition(
      playerPositionMs: PlatformInt64Util.from(_ms(playerPosition)),
      timelineOffsetMs: PlatformInt64Util.from(_ms(timelineOffset)),
    );
    return Duration(milliseconds: ms.toInt());
  }

  @override
  PlaybackSeekTargets seekTargets({
    required Duration songPosition,
    required bool hasVideo,
    required Duration videoOffset,
    required Duration audioOffset,
  }) {
    final targets = rust.playbackSeekTargets(
      songMs: PlatformInt64Util.from(_ms(songPosition)),
      hasVideo: hasVideo,
      videoOffsetMs: PlatformInt64Util.from(_ms(videoOffset)),
      audioOffsetMs: PlatformInt64Util.from(_ms(audioOffset)),
    );
    return PlaybackSeekTargets(
      video: targets.videoMs == null
          ? null
          : Duration(milliseconds: targets.videoMs!.toInt()),
      audio: targets.audioMs == null
          ? null
          : Duration(milliseconds: targets.audioMs!.toInt()),
    );
  }

  static rust.AudioMode _audioMode(PlaybackAudioMode mode) {
    return mode == PlaybackAudioMode.original
        ? rust.AudioMode.original
        : rust.AudioMode.accompaniment;
  }

  static PlaybackAudioMode _playbackAudioMode(rust.AudioMode mode) {
    return mode == rust.AudioMode.original
        ? PlaybackAudioMode.original
        : PlaybackAudioMode.accompaniment;
  }

  static rust.DisplayFilter _displayMode(PlaybackDisplayMode mode) {
    return switch (mode) {
      PlaybackDisplayMode.enabled => rust.DisplayFilter.enabled,
      PlaybackDisplayMode.imageOnly => rust.DisplayFilter.imageOnly,
      PlaybackDisplayMode.disabled => rust.DisplayFilter.disabled,
      PlaybackDisplayMode.hidden => rust.DisplayFilter.hidden,
    };
  }

  static rust.SourceCandidate _candidate(PlaybackSourceCandidate source) {
    return rust.SourceCandidate(
      id: source.id,
      priority: PlatformInt64Util.from(source.priority),
      durationMs: source.duration == null
          ? null
          : PlatformInt64Util.from(_ms(source.duration!)),
    );
  }

  static rust.DisplayCandidate _displayCandidate(
    PlaybackDisplayCandidate source,
  ) {
    return rust.DisplayCandidate(
      id: source.id,
      priority: PlatformInt64Util.from(source.priority),
      durationMs: source.duration == null
          ? null
          : PlatformInt64Util.from(_ms(source.duration!)),
      kind: source.kind == PlaybackDisplayKind.video
          ? rust.DisplayKind.video
          : rust.DisplayKind.image,
    );
  }

  @override
  PlaybackAudioSelection selectAudio(PlaybackAudioSelectionInput input) {
    final selection = rust.playbackSelectAudio(
      input: rust.AudioSelectionInput(
        preferredMode: _audioMode(input.preferredMode),
        preferredAudioSourceId: input.preferredAudioSourceId,
        preferredAccompanimentSourceId: input.preferredAccompanimentSourceId,
        audio: input.audio.map(_candidate).toList(),
        accompaniment: input.accompaniment.map(_candidate).toList(),
        crossModeFallback: input.crossModeFallback,
      ),
    );
    return PlaybackAudioSelection(
      primaryMode: _playbackAudioMode(selection.primaryMode),
      primary: selection.primary,
      fallbackMode: _playbackAudioMode(selection.fallbackMode),
      fallback: selection.fallback,
    );
  }

  @override
  List<String> selectDisplay(PlaybackDisplaySelectionInput input) {
    return rust.playbackSelectDisplay(
      input: rust.DisplaySelectionInput(
        mode: _displayMode(input.mode),
        preferredId: input.preferredId,
        sources: input.sources.map(_displayCandidate).toList(),
      ),
    );
  }

  @override
  String? selectHover({
    String? preferredId,
    required List<PlaybackSourceCandidate> sources,
  }) {
    return rust.playbackSelectHover(
      preferredId: preferredId,
      sources: sources.map(_candidate).toList(),
    );
  }

  @override
  Duration resolveDuration({
    Duration? selectedAudioDuration,
    required List<PlaybackSourceCandidate> accompaniment,
    required List<PlaybackDisplayCandidate> display,
    required PlaybackDisplayMode displayMode,
  }) {
    final ms = rust.playbackResolveDuration(
      input: rust.DurationInput(
        selectedAudioDurationMs: selectedAudioDuration == null
            ? null
            : PlatformInt64Util.from(_ms(selectedAudioDuration)),
        accompaniment: accompaniment.map(_candidate).toList(),
        display: display.map(_displayCandidate).toList(),
        displayMode: _displayMode(displayMode),
      ),
    );
    return Duration(milliseconds: ms.toInt());
  }

  @override
  bool isLinkedAudio({String? linkedVideoSourceId, String? displayId}) {
    return rust.playbackIsLinkedAudio(
      linkedVideoSourceId: linkedVideoSourceId,
      displayId: displayId,
    );
  }

  static rust.PlaybackMode _queueMode(PlaybackQueueMode mode) {
    return switch (mode) {
      PlaybackQueueMode.sequential => rust.PlaybackMode.sequential,
      PlaybackQueueMode.repeatAll => rust.PlaybackMode.repeatAll,
      PlaybackQueueMode.repeatOne => rust.PlaybackMode.repeatOne,
      PlaybackQueueMode.random => rust.PlaybackMode.random,
    };
  }

  @override
  int? nextQueueIndex({
    required PlaybackQueueMode mode,
    required int currentIndex,
    required int queueLength,
    int? randomRoll,
  }) {
    final index = rust.playbackAdvance(
      input: rust.AdvanceInput(
        mode: _queueMode(mode),
        currentIndex: PlatformInt64Util.from(currentIndex),
        queueLen: PlatformInt64Util.from(queueLength),
        randomRoll: randomRoll == null
            ? null
            : PlatformInt64Util.from(randomRoll),
      ),
    );
    return index?.toInt();
  }
}

/// Policy for non-engine callers (queue advancement). Tests replace this with
/// the oracle because the FRB library is not loaded under `flutter test`;
/// production uses the Rust rules.
PlaybackPolicy defaultPlaybackPolicy = const RustPlaybackPolicy();
