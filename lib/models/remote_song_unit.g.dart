// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'remote_song_unit.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

RemoteSongUnit _$RemoteSongUnitFromJson(Map<String, dynamic> json) =>
    RemoteSongUnit(
      id: json['id'] as String,
      metadata: Metadata.fromJson(json['metadata'] as Map<String, dynamic>),
      sources:
          SourceCollection.fromJson(json['sources'] as Map<String, dynamic>),
      originUserId: json['originUserId'] as String,
      originServerUrl: json['originServerUrl'] as String,
      offlineSavePermitted: json['offlineSavePermitted'] as bool? ?? false,
      tagIds: (json['tagIds'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList() ??
          const [],
      preferences: PlaybackPreferences.fromJson(
          json['preferences'] as Map<String, dynamic>),
    );

Map<String, dynamic> _$RemoteSongUnitToJson(RemoteSongUnit instance) =>
    <String, dynamic>{
      'id': instance.id,
      'metadata': instance.metadata.toJson(),
      'sources': instance.sources.toJson(),
      'originUserId': instance.originUserId,
      'originServerUrl': instance.originServerUrl,
      'offlineSavePermitted': instance.offlineSavePermitted,
      'tagIds': instance.tagIds,
      'preferences': instance.preferences.toJson(),
    };
