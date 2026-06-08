import 'package:freezed_annotation/freezed_annotation.dart';

import '../display_mode.dart';
import '../lyrics_mode.dart';
import 'participant_permissions.dart';
import 'playback_device_routing.dart';

part 'room_settings.freezed.dart';
part 'room_settings.g.dart';

/// Room-scoped settings that override personal preferences when in a room.
/// Owned by the room host; participants read these values from the host.
@freezed
abstract class RoomSettings with _$RoomSettings {
  @JsonSerializable(explicitToJson: true)
  const factory RoomSettings({
    @Default(LyricsMode.off) LyricsMode lyricsMode,
    @Default(DisplayMode.enabled) DisplayMode displayMode,
    @Default(false) bool ktvMode,
    @Default(false) bool enableLyricsProgress,
    @Default(PlaybackDeviceRouting()) PlaybackDeviceRouting playbackDeviceRouting,
    @Default(ParticipantPermissions()) ParticipantPermissions defaultParticipantPermissions,
    String? activeQueueId,
  }) = _RoomSettings;

  factory RoomSettings.fromJson(Map<String, dynamic> json) =>
      _$RoomSettingsFromJson(json);

  factory RoomSettings.fromAppSettings({
    required LyricsMode lyricsMode,
    required DisplayMode displayMode,
    required bool ktvMode,
    required bool enableLyricsProgress,
  }) {
    return RoomSettings(
      lyricsMode: lyricsMode,
      displayMode: displayMode,
      ktvMode: ktvMode,
      enableLyricsProgress: enableLyricsProgress,
    );
  }
}
