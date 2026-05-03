// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'allowed_device.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

AllowedDevice _$AllowedDeviceFromJson(Map<String, dynamic> json) =>
    AllowedDevice(
      deviceId: json['deviceId'] as String,
      deviceName: json['deviceName'] as String,
      firstAllowedAt:
          DateTime.parse(json['firstAllowedAt'] as String),
      lastConnectedAt:
          DateTime.parse(json['lastConnectedAt'] as String),
    );

Map<String, dynamic> _$AllowedDeviceToJson(AllowedDevice instance) =>
    <String, dynamic>{
      'deviceId': instance.deviceId,
      'deviceName': instance.deviceName,
      'firstAllowedAt': instance.firstAllowedAt.toIso8601String(),
      'lastConnectedAt': instance.lastConnectedAt.toIso8601String(),
    };
