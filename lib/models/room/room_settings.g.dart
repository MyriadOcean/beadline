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
      countdownDotSize: (json['countdownDotSize'] as num?)?.toDouble() ?? 20,
      countdownThreshold: (json['countdownThreshold'] as num?)?.toInt() ?? 5,
      countdownDisplaySeconds:
          (json['countdownDisplaySeconds'] as num?)?.toInt() ?? 3,
      nextLyricPreviewThreshold:
          (json['nextLyricPreviewThreshold'] as num?)?.toInt() ?? 10,
      lyricFadeDelay: (json['lyricFadeDelay'] as num?)?.toInt() ?? 3,
      skipIntro: json['skipIntro'] as bool? ?? false,
      skipBridge: json['skipBridge'] as bool? ?? false,
      skipOutro: json['skipOutro'] as bool? ?? false,
      breakKeepBeginning: (json['breakKeepBeginning'] as num?)?.toInt() ?? 0,
      breakKeepEnd: (json['breakKeepEnd'] as num?)?.toInt() ?? 0,
    );

Map<String, dynamic> _$RoomSettingsToJson(_RoomSettings instance) =>
    <String, dynamic>{
      'lyricsMode': instance.lyricsMode.toJson(),
      'displayMode': instance.displayMode.toJson(),
      'enableLyricsProgress': instance.enableLyricsProgress,
      'playbackDeviceRouting': instance.playbackDeviceRouting.toJson(),
      'defaultParticipantPermissions': instance.defaultParticipantPermissions
          .toJson(),
      'activeQueueId': instance.activeQueueId,
      'countdownDotSize': instance.countdownDotSize,
      'countdownThreshold': instance.countdownThreshold,
      'countdownDisplaySeconds': instance.countdownDisplaySeconds,
      'nextLyricPreviewThreshold': instance.nextLyricPreviewThreshold,
      'lyricFadeDelay': instance.lyricFadeDelay,
      'skipIntro': instance.skipIntro,
      'skipBridge': instance.skipBridge,
      'skipOutro': instance.skipOutro,
      'breakKeepBeginning': instance.breakKeepBeginning,
      'breakKeepEnd': instance.breakKeepEnd,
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
