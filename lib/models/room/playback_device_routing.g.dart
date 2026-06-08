// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'playback_device_routing.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_PlaybackDeviceRouting _$PlaybackDeviceRoutingFromJson(
  Map<String, dynamic> json,
) => _PlaybackDeviceRouting(
  mode:
      $enumDecodeNullable(_$PlaybackRoutingModeEnumMap, json['mode']) ??
      PlaybackRoutingMode.hostOnly,
  customDeviceIds:
      (json['customDeviceIds'] as List<dynamic>?)
          ?.map((e) => e as String)
          .toList() ??
      const [],
);

Map<String, dynamic> _$PlaybackDeviceRoutingToJson(
  _PlaybackDeviceRouting instance,
) => <String, dynamic>{
  'mode': _$PlaybackRoutingModeEnumMap[instance.mode]!,
  'customDeviceIds': instance.customDeviceIds,
};

const _$PlaybackRoutingModeEnumMap = {
  PlaybackRoutingMode.hostOnly: 'hostOnly',
  PlaybackRoutingMode.all: 'all',
  PlaybackRoutingMode.custom: 'custom',
};
