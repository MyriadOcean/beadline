import 'package:beadline/player/playback_policy.dart';

/// Dart oracle for the Rust playback policy.
///
/// The real rules live in `crates/beadline-core/src/playback.rs` and are pinned
/// by its unit tests. This exists only because the FRB library is not loaded
/// under `flutter test`; production always uses [RustPlaybackPolicy].
class FakePlaybackPolicy implements PlaybackPolicy {
  const FakePlaybackPolicy();

  @override
  PlaybackRoute route(PlaybackRouteInput input) {
    if (!input.hasVideo) {
      return PlaybackRoute(
        owner: PlaybackOwner.audioPlayer,
        audioDelay: Duration.zero,
        timelineOffset: input.audio?.offset ?? Duration.zero,
        durationFromVideo: false,
      );
    }
    final audio = input.audio;
    if (audio == null || audio.linked) {
      return const PlaybackRoute(
        owner: PlaybackOwner.video,
        audioDelay: Duration.zero,
        timelineOffset: Duration.zero,
        durationFromVideo: true,
      );
    }
    if (audio.uri == null) {
      return PlaybackRoute(
        owner: PlaybackOwner.audioPlayer,
        audioDelay: Duration.zero,
        timelineOffset: audio.offset,
        durationFromVideo: false,
      );
    }
    return PlaybackRoute(
      owner: PlaybackOwner.video,
      externalAudioUri: audio.uri,
      audioDelay: audio.offset - input.videoOffset,
      timelineOffset: input.videoOffset,
      durationFromVideo: false,
    );
  }

  @override
  Duration songPosition(Duration playerPosition, Duration timelineOffset) {
    final ms = playerPosition.inMilliseconds + timelineOffset.inMilliseconds;
    return Duration(milliseconds: ms < 0 ? 0 : ms);
  }

  @override
  PlaybackSeekTargets seekTargets({
    required Duration songPosition,
    required bool hasVideo,
    required Duration videoOffset,
    required Duration audioOffset,
  }) {
    Duration clamp(Duration value) =>
        value < Duration.zero ? Duration.zero : value;
    return PlaybackSeekTargets(
      video: hasVideo ? clamp(songPosition - videoOffset) : null,
      audio: clamp(songPosition - audioOffset),
    );
  }

  static List<String> _ordered(
    List<PlaybackSourceCandidate> sources,
    String? preferredId,
  ) {
    final sorted = List<PlaybackSourceCandidate>.from(sources)
      ..sort((a, b) => a.priority.compareTo(b.priority));
    final index = preferredId == null
        ? -1
        : sorted.indexWhere((source) => source.id == preferredId);
    if (index >= 0) {
      final preferred = sorted.removeAt(index);
      sorted.insert(0, preferred);
    }
    return sorted.map((source) => source.id).toList();
  }

  @override
  PlaybackAudioSelection selectAudio(PlaybackAudioSelectionInput input) {
    final fallbackMode = input.preferredMode == PlaybackAudioMode.original
        ? PlaybackAudioMode.accompaniment
        : PlaybackAudioMode.original;
    List<String> orderedFor(PlaybackAudioMode mode) {
      return mode == PlaybackAudioMode.original
          ? _ordered(input.audio, input.preferredAudioSourceId)
          : _ordered(
              input.accompaniment,
              input.preferredAccompanimentSourceId,
            );
    }

    return PlaybackAudioSelection(
      primaryMode: input.preferredMode,
      primary: orderedFor(input.preferredMode),
      fallbackMode: fallbackMode,
      fallback: input.crossModeFallback ? orderedFor(fallbackMode) : const [],
    );
  }

  @override
  List<String> selectDisplay(PlaybackDisplaySelectionInput input) {
    if (input.mode == PlaybackDisplayMode.disabled ||
        input.mode == PlaybackDisplayMode.hidden) {
      return const [];
    }
    final sorted = input.sources
        .where(
          (source) =>
              input.mode != PlaybackDisplayMode.imageOnly ||
              source.kind == PlaybackDisplayKind.image,
        )
        .toList()
      ..sort((a, b) => a.priority.compareTo(b.priority));
    final index = input.preferredId == null
        ? -1
        : sorted.indexWhere((source) => source.id == input.preferredId);
    if (index >= 0) {
      final preferred = sorted.removeAt(index);
      sorted.insert(0, preferred);
    }
    return sorted.map((source) => source.id).toList();
  }

  @override
  String? selectHover({
    String? preferredId,
    required List<PlaybackSourceCandidate> sources,
  }) {
    final ordered = _ordered(sources, preferredId);
    return ordered.isEmpty ? null : ordered.first;
  }

  static PlaybackSourceCandidate? _firstByPriority(
    List<PlaybackSourceCandidate> sources,
  ) {
    PlaybackSourceCandidate? first;
    for (final source in sources) {
      if (first == null || source.priority < first.priority) first = source;
    }
    return first;
  }

  @override
  Duration resolveDuration({
    Duration? selectedAudioDuration,
    required List<PlaybackSourceCandidate> accompaniment,
    required List<PlaybackDisplayCandidate> display,
    required PlaybackDisplayMode displayMode,
  }) {
    if (selectedAudioDuration != null) return selectedAudioDuration;

    final accompanimentDuration = _firstByPriority(accompaniment)?.duration;
    if (accompanimentDuration != null) return accompanimentDuration;

    if (displayMode == PlaybackDisplayMode.disabled ||
        displayMode == PlaybackDisplayMode.hidden) {
      return const Duration(minutes: 3);
    }
    PlaybackDisplayCandidate? first;
    for (final source in display) {
      if (displayMode == PlaybackDisplayMode.imageOnly &&
          source.kind != PlaybackDisplayKind.image) {
        continue;
      }
      if (first == null || source.priority < first.priority) first = source;
    }
    return first?.duration ?? const Duration(minutes: 3);
  }

  @override
  bool isLinkedAudio({String? linkedVideoSourceId, String? displayId}) {
    return linkedVideoSourceId != null &&
        displayId != null &&
        linkedVideoSourceId == displayId;
  }

  @override
  int? nextQueueIndex({
    required PlaybackQueueMode mode,
    required int currentIndex,
    required int queueLength,
    int? randomRoll,
  }) {
    if (queueLength <= 0) return null;
    final hasCurrent = currentIndex >= 0 && currentIndex < queueLength;
    switch (mode) {
      case PlaybackQueueMode.sequential:
        final next = hasCurrent ? currentIndex + 1 : 0;
        return next < queueLength ? next : null;
      case PlaybackQueueMode.repeatAll:
        return hasCurrent ? (currentIndex + 1) % queueLength : 0;
      case PlaybackQueueMode.repeatOne:
        return hasCurrent ? currentIndex : 0;
      case PlaybackQueueMode.random:
        if (queueLength == 1) return 0;
        if (randomRoll == null) return null;
        final roll = randomRoll.clamp(0, queueLength - 2);
        if (!hasCurrent) return roll;
        return roll >= currentIndex ? roll + 1 : roll;
    }
  }
}
