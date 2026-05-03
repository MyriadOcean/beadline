// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'room.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

Room _$RoomFromJson(Map<String, dynamic> json) => Room(
  id: json['id'] as String,
  name: json['name'] as String,
  isShared: json['isShared'] as bool? ?? false,
  settings:
      json['settings'] != null
          ? RoomSettings.fromJson(
            json['settings'] as Map<String, dynamic>,
          )
          : const RoomSettings(),
  port: (json['port'] as num?)?.toInt(),
);

Map<String, dynamic> _$RoomToJson(Room instance) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
  'isShared': instance.isShared,
  'settings': instance.settings.toJson(),
  'port': instance.port,
};
