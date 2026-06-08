// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sharing_session.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_SharingSession _$SharingSessionFromJson(Map<String, dynamic> json) =>
    _SharingSession(
      sessionToken: json['sessionToken'] as String,
      deviceId: json['deviceId'] as String,
      deviceName: json['deviceName'] as String,
      connectedAt: DateTime.parse(json['connectedAt'] as String),
      mode: $enumDecode(_$SessionModeEnumMap, json['mode']),
      connectionState: $enumDecode(
        _$ConnectionStateEnumMap,
        json['connectionState'],
      ),
    );

Map<String, dynamic> _$SharingSessionToJson(_SharingSession instance) =>
    <String, dynamic>{
      'sessionToken': instance.sessionToken,
      'deviceId': instance.deviceId,
      'deviceName': instance.deviceName,
      'connectedAt': instance.connectedAt.toIso8601String(),
      'mode': _$SessionModeEnumMap[instance.mode]!,
      'connectionState': _$ConnectionStateEnumMap[instance.connectionState]!,
    };

const _$SessionModeEnumMap = {
  SessionMode.normal: 'normal',
  SessionMode.listenTogether: 'listenTogether',
  SessionMode.ktv: 'ktv',
};

const _$ConnectionStateEnumMap = {
  ConnectionState.connecting: 'connecting',
  ConnectionState.connected: 'connected',
  ConnectionState.reconnecting: 'reconnecting',
  ConnectionState.disconnected: 'disconnected',
};
