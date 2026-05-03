// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'room_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

RoomSettings _$RoomSettingsFromJson(Map<String, dynamic> json) => RoomSettings(
  lyricsMode: $enumDecodeNullable(
        _$LyricsModeEnumMap, json['lyricsMode'],
      ) ??
      LyricsMode.off,
  displayMode: $enumDecodeNullable(
        _$DisplayModeEnumMap, json['displayMode'],
      ) ??
      DisplayMode.enabled,
  ktvMode: json['ktvMode'] as bool? ?? false,
  hideDisplayPanel: json['hideDisplayPanel'] as bool? ?? false,
  enableLyricsProgress: json['enableLyricsProgress'] as bool? ?? false,
  playbackDeviceRouting:
      json['playbackDeviceRouting'] != null
          ? PlaybackDeviceRouting.fromJson(
            json['playbackDeviceRouting'] as Map<String, dynamic>,
          )
          : const PlaybackDeviceRouting(),
  defaultParticipantPermissions:
      json['defaultParticipantPermissions'] != null
          ? ParticipantPermissions.fromJson(
            json['defaultParticipantPermissions'] as Map<String, dynamic>,
          )
          : const ParticipantPermissions(),
  activeQueueId: json['activeQueueId'] as String?,
);

Map<String, dynamic> _$RoomSettingsToJson(RoomSettings instance) =>
    <String, dynamic>{
      'lyricsMode': _$LyricsModeEnumMap[instance.lyricsMode]!,
      'displayMode': _$DisplayModeEnumMap[instance.displayMode]!,
      'ktvMode': instance.ktvMode,
      'hideDisplayPanel': instance.hideDisplayPanel,
      'enableLyricsProgress': instance.enableLyricsProgress,
      'playbackDeviceRouting': instance.playbackDeviceRouting.toJson(),
      'defaultParticipantPermissions':
          instance.defaultParticipantPermissions.toJson(),
      'activeQueueId': instance.activeQueueId,
    };

const _$LyricsModeEnumMap = {
  LyricsMode.off: 'off',
  LyricsMode.screen: 'screen',
  LyricsMode.floating: 'floating',
  LyricsMode.rolling: 'rolling',
};

const _$DisplayModeEnumMap = {
  DisplayMode.enabled: 'enabled',
  DisplayMode.imageOnly: 'imageOnly',
  DisplayMode.disabled: 'disabled',
  DisplayMode.hidden: 'hidden',
};
