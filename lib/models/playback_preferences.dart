import 'package:freezed_annotation/freezed_annotation.dart';

part 'playback_preferences.freezed.dart';
part 'playback_preferences.g.dart';

/// Playback preferences for a Song Unit
@freezed
abstract class PlaybackPreferences with _$PlaybackPreferences {
  const factory PlaybackPreferences({
    @Default(false) bool preferAccompaniment,
    String? preferredDisplaySourceId,
    String? preferredAudioSourceId,
    String? preferredAccompanimentSourceId,
    String? preferredHoverSourceId,
  }) = _PlaybackPreferences;

  factory PlaybackPreferences.fromJson(Map<String, dynamic> json) =>
      _$PlaybackPreferencesFromJson(json);

  factory PlaybackPreferences.defaults() {
    return const PlaybackPreferences();
  }
}
