// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_AppSettings _$AppSettingsFromJson(Map<String, dynamic> json) => _AppSettings(
  libraryPath: json['libraryPath'] as String,
  metadataWriteBack: json['metadataWriteBack'] as bool? ?? false,
  themeMode: json['themeMode'] as String? ?? 'system',
  languageCode: json['languageCode'] as String?,
  username: json['username'] as String? ?? 'User',
  primaryColorSeed: (json['primaryColorSeed'] as num?)?.toInt(),
  configMode:
      $enumDecodeNullable(_$ConfigurationModeEnumMap, json['configMode']) ??
      ConfigurationMode.centralized,
  libraryLocations:
      (json['libraryLocations'] as List<dynamic>?)
          ?.map((e) => LibraryLocation.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
  isConfigured: json['isConfigured'] as bool? ?? false,
  onlineProviders:
      (json['onlineProviders'] as List<dynamic>?)
          ?.map((e) => OnlineProviderConfig.fromJson(e as Map<String, dynamic>))
          .toList() ??
      const [],
  autoDiscoverAudioFiles: json['autoDiscoverAudioFiles'] as bool? ?? false,
  nameAutoSearch: json['nameAutoSearch'] as bool? ?? true,
  activeRoomId: json['activeRoomId'] as String?,
  providerShareSongs: json['providerShareSongs'] as bool? ?? false,
  providerSharePlaylists: json['providerSharePlaylists'] as bool? ?? false,
  castMediaPort:
      (json['castMediaPort'] as num?)?.toInt() ?? kDefaultCastMediaPort,
  videoCacheEnabled: json['videoCacheEnabled'] as bool? ?? true,
  videoCacheAuto: json['videoCacheAuto'] as bool? ?? false,
  videoCacheMaxBytes:
      (json['videoCacheMaxBytes'] as num?)?.toInt() ?? 2147483648,
  videoCacheMaxHeight: (json['videoCacheMaxHeight'] as num?)?.toInt() ?? 0,
  videoCacheCodec: json['videoCacheCodec'] as String? ?? 'avc',
  videoCachePreRenderNextCount:
      (json['videoCachePreRenderNextCount'] as num?)?.toInt() ?? 0,
  videoCachePreRenderPrefixSeconds:
      (json['videoCachePreRenderPrefixSeconds'] as num?)?.toInt() ?? 20,
);

Map<String, dynamic> _$AppSettingsToJson(
  _AppSettings instance,
) => <String, dynamic>{
  'libraryPath': instance.libraryPath,
  'metadataWriteBack': instance.metadataWriteBack,
  'themeMode': instance.themeMode,
  'languageCode': instance.languageCode,
  'username': instance.username,
  'primaryColorSeed': instance.primaryColorSeed,
  'configMode': instance.configMode.toJson(),
  'libraryLocations': instance.libraryLocations.map((e) => e.toJson()).toList(),
  'isConfigured': instance.isConfigured,
  'onlineProviders': instance.onlineProviders.map((e) => e.toJson()).toList(),
  'autoDiscoverAudioFiles': instance.autoDiscoverAudioFiles,
  'nameAutoSearch': instance.nameAutoSearch,
  'activeRoomId': instance.activeRoomId,
  'providerShareSongs': instance.providerShareSongs,
  'providerSharePlaylists': instance.providerSharePlaylists,
  'castMediaPort': instance.castMediaPort,
  'videoCacheEnabled': instance.videoCacheEnabled,
  'videoCacheAuto': instance.videoCacheAuto,
  'videoCacheMaxBytes': instance.videoCacheMaxBytes,
  'videoCacheMaxHeight': instance.videoCacheMaxHeight,
  'videoCacheCodec': instance.videoCacheCodec,
  'videoCachePreRenderNextCount': instance.videoCachePreRenderNextCount,
  'videoCachePreRenderPrefixSeconds': instance.videoCachePreRenderPrefixSeconds,
};

const _$ConfigurationModeEnumMap = {
  ConfigurationMode.centralized: 'centralized',
  ConfigurationMode.inPlace: 'inPlace',
};
