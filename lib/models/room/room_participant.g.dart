// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'room_participant.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

RoomParticipant _$RoomParticipantFromJson(Map<String, dynamic> json) =>
    RoomParticipant(
      deviceId: json['deviceId'] as String,
      deviceName: json['deviceName'] as String,
      role: $enumDecode(_$RoomRoleEnumMap, json['role']),
      permissions: ParticipantPermissions.fromJson(
        json['permissions'] as Map<String, dynamic>,
      ),
    );

Map<String, dynamic> _$RoomParticipantToJson(RoomParticipant instance) =>
    <String, dynamic>{
      'deviceId': instance.deviceId,
      'deviceName': instance.deviceName,
      'role': _$RoomRoleEnumMap[instance.role]!,
      'permissions': instance.permissions.toJson(),
    };

const _$RoomRoleEnumMap = {
  RoomRole.host: 'host',
  RoomRole.participant: 'participant',
};
