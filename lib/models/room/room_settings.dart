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
    @Default(false) bool enableLyricsProgress,
    @Default(PlaybackDeviceRouting()) PlaybackDeviceRouting playbackDeviceRouting,
    @Default(ParticipantPermissions()) ParticipantPermissions defaultParticipantPermissions,
    String? activeQueueId,
    /// Diameter (px) of the countdown dot indicator.
    @Default(20) double countdownDotSize,
    /// Gap in seconds required to trigger the countdown indicator.
    @Default(5) int countdownThreshold,
    /// How many seconds of countdown dots to show before the next line.
    @Default(3) int countdownDisplaySeconds,
    /// Gap in seconds to show the next lyric line preview.
    /// When gap <= threshold, show next line as preview on the opposite side.
    @Default(10) int nextLyricPreviewThreshold,
    /// Seconds to keep a completed lyric line visible before it disappears.
    @Default(3) int lyricFadeDelay,
    /// Skip intro breaks (first break event) during playback.
    @Default(false) bool skipIntro,
    /// Skip bridge breaks during playback.
    @Default(false) bool skipBridge,
    /// Skip outro breaks (last break event) during playback.
    @Default(false) bool skipOutro,
    /// Seconds of break to play before jumping (keeps the beginning of the break).
    @Default(1) int breakKeepBeginning,
    /// Seconds before break end to jump to (keeps the end of the break).
    @Default(5) int breakKeepEnd,
  }) = _RoomSettings;

  factory RoomSettings.fromJson(Map<String, dynamic> json) =>
      _$RoomSettingsFromJson(json);

  factory RoomSettings.fromAppSettings({
    required LyricsMode lyricsMode,
    required DisplayMode displayMode,
    required bool enableLyricsProgress,
  }) {
    return RoomSettings(
      lyricsMode: lyricsMode,
      displayMode: displayMode,
      enableLyricsProgress: enableLyricsProgress,
    );
  }
}
