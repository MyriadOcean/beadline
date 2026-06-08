// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'room_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_RoomSettings _$RoomSettingsFromJson(Map<String, dynamic> json) =>
    _RoomSettings(
      lyricsMode:
          $enumDecodeNullable(_$LyricsModeEnumMap, json['lyricsMode']) ??
          LyricsMode.off,
      displayMode:
          $enumDecodeNullable(_$DisplayModeEnumMap, json['displayMode']) ??
          DisplayMode.enabled,
      ktvMode: json['ktvMode'] as bool? ?? false,
      enableLyricsProgress: json['enableLyricsProgress'] as bool? ?? false,
      playbackDeviceRouting: json['playbackDeviceRouting'] == null
          ? const PlaybackDeviceRouting()
          : PlaybackDeviceRouting.fromJson(
              json['playbackDeviceRouting'] as Map<String, dynamic>,
            ),
      defaultParticipantPermissions:
          json['defaultParticipantPermissions'] == null
          ? const ParticipantPermissions()
          : ParticipantPermissions.fromJson(
              json['defaultParticipantPermissions'] as Map<String, dynamic>,
            ),
      activeQueueId: json['activeQueueId'] as String?,
    );

Map<String, dynamic> _$RoomSettingsToJson(_RoomSettings instance) =>
    <String, dynamic>{
      'lyricsMode': instance.lyricsMode.toJson(),
      'displayMode': instance.displayMode.toJson(),
      'ktvMode': instance.ktvMode,
      'enableLyricsProgress': instance.enableLyricsProgress,
      'playbackDeviceRouting': instance.playbackDeviceRouting.toJson(),
      'defaultParticipantPermissions': instance.defaultParticipantPermissions
          .toJson(),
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
