import 'package:json_annotation/json_annotation.dart';

import '../display_mode.dart';
import '../lyrics_mode.dart';
import 'participant_permissions.dart';
import 'playback_device_routing.dart';

part 'room_settings.g.dart';

/// Room-scoped settings that override personal preferences when in a room.
/// Owned by the room host; participants read these values from the host.
@JsonSerializable(explicitToJson: true)
class RoomSettings {
  const RoomSettings({
    this.lyricsMode = LyricsMode.off,
    this.displayMode = DisplayMode.enabled,
    this.ktvMode = false,
    this.enableLyricsProgress = false,
    this.playbackDeviceRouting = const PlaybackDeviceRouting(),
    this.defaultParticipantPermissions = const ParticipantPermissions(),
    this.activeQueueId,
  });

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

  final LyricsMode lyricsMode;
  final DisplayMode displayMode;
  final bool ktvMode;
  final bool enableLyricsProgress;
  final PlaybackDeviceRouting playbackDeviceRouting;
  final ParticipantPermissions defaultParticipantPermissions;
  final String? activeQueueId;

  Map<String, dynamic> toJson() => _$RoomSettingsToJson(this);

  RoomSettings copyWith({
    LyricsMode? lyricsMode,
    DisplayMode? displayMode,
    bool? ktvMode,
    bool? enableLyricsProgress,
    PlaybackDeviceRouting? playbackDeviceRouting,
    ParticipantPermissions? defaultParticipantPermissions,
    Object? activeQueueId = _unset,
  }) {
    return RoomSettings(
      lyricsMode: lyricsMode ?? this.lyricsMode,
      displayMode: displayMode ?? this.displayMode,
      ktvMode: ktvMode ?? this.ktvMode,
      enableLyricsProgress: enableLyricsProgress ?? this.enableLyricsProgress,
      playbackDeviceRouting:
          playbackDeviceRouting ?? this.playbackDeviceRouting,
      defaultParticipantPermissions:
          defaultParticipantPermissions ?? this.defaultParticipantPermissions,
      activeQueueId: identical(activeQueueId, _unset)
          ? this.activeQueueId
          : activeQueueId as String?,
    );
  }

  static const _unset = Object();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RoomSettings &&
          runtimeType == other.runtimeType &&
          lyricsMode == other.lyricsMode &&
          displayMode == other.displayMode &&
          ktvMode == other.ktvMode &&
          enableLyricsProgress == other.enableLyricsProgress &&
          playbackDeviceRouting == other.playbackDeviceRouting &&
          defaultParticipantPermissions == other.defaultParticipantPermissions &&
          activeQueueId == other.activeQueueId;

  @override
  int get hashCode => Object.hash(
        lyricsMode, displayMode, ktvMode, enableLyricsProgress,
        playbackDeviceRouting, defaultParticipantPermissions, activeQueueId,
      );

  @override
  String toString() => 'RoomSettings('
      'lyricsMode: $lyricsMode, '
      'displayMode: $displayMode, '
      'ktvMode: $ktvMode, '
      'enableLyricsProgress: $enableLyricsProgress, '
      'playbackDeviceRouting: $playbackDeviceRouting, '
      'defaultParticipantPermissions: $defaultParticipantPermissions, '
      'activeQueueId: $activeQueueId)';
}
