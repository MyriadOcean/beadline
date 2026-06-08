import 'package:freezed_annotation/freezed_annotation.dart';
import 'source.dart';

part 'source_collection.freezed.dart';
part 'source_collection.g.dart';

/// Collection of sources for a Song Unit
@freezed
abstract class SourceCollection with _$SourceCollection {

  @JsonSerializable(explicitToJson: true)
  const factory SourceCollection({
    @Default([]) List<DisplaySource> displaySources,
    @Default([]) List<AudioSource> audioSources,
    @Default([]) List<AccompanimentSource> accompanimentSources,
    @Default([]) List<HoverSource> hoverSources,
  }) = _SourceCollection;
  const SourceCollection._();

  factory SourceCollection.fromJson(Map<String, dynamic> json) =>
      _$SourceCollectionFromJson(json);

  /// Get the active source of a given type based on priority
  /// Returns the source with the lowest priority number (highest priority)
  Source? getActiveSource(SourceType type) {
    List<Source> sources;
    switch (type) {
      case SourceType.display:
        sources = displaySources;
        break;
      case SourceType.audio:
        sources = audioSources;
        break;
      case SourceType.accompaniment:
        sources = accompanimentSources;
        break;
      case SourceType.hover:
        sources = hoverSources;
        break;
    }

    if (sources.isEmpty) return null;

    // Sort by priority (lower number = higher priority)
    final sortedSources = List<Source>.from(sources)
      ..sort((a, b) => a.priority.compareTo(b.priority));

    return sortedSources.first;
  }

  /// Get all sources as a flat list
  List<Source> getAllSources() {
    return [
      ...displaySources,
      ...audioSources,
      ...accompanimentSources,
      ...hoverSources,
    ];
  }
}

/// Extension methods for querying video-audio links in a SourceCollection.
extension SourceCollectionVideoAudio on SourceCollection {
  /// Find the extracted AudioSource linked to a given video DisplaySource ID.
  /// Returns null if no linked AudioSource exists.
  AudioSource? getLinkedAudioSource(String videoSourceId) {
    for (final audio in audioSources) {
      if (audio.linkedVideoSourceId == videoSourceId) {
        return audio;
      }
    }
    return null;
  }

  /// Find the video DisplaySource that a given AudioSource was extracted from.
  /// Looks up the AudioSource by [audioSourceId], reads its linkedVideoSourceId,
  /// then finds the DisplaySource with that ID.
  /// Returns null if the audio source is not found, has no link, or the video
  /// source is not found.
  DisplaySource? getLinkedVideoSource(String audioSourceId) {
    // Find the audio source
    AudioSource? audioSource;
    for (final audio in audioSources) {
      if (audio.id == audioSourceId) {
        audioSource = audio;
        break;
      }
    }
    if (audioSource == null || audioSource.linkedVideoSourceId == null) {
      return null;
    }

    // Find the video display source
    for (final display in displaySources) {
      if (display.id == audioSource.linkedVideoSourceId) {
        return display;
      }
    }
    return null;
  }

  /// Check if an extracted AudioSource already exists for a given video
  /// DisplaySource ID.
  bool hasLinkedAudioSource(String videoSourceId) {
    return getLinkedAudioSource(videoSourceId) != null;
  }
}
