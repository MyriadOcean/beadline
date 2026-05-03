// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sharing_permissions.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SharingPermissions _$SharingPermissionsFromJson(Map<String, dynamic> json) =>
    SharingPermissions(
      libraryLocationPermissions:
          (json['libraryLocationPermissions'] as Map<String, dynamic>?)?.map(
                (k, e) => MapEntry(k, e as bool),
              ) ??
              const {},
      queuePermissions:
          (json['queuePermissions'] as Map<String, dynamic>?)?.map(
                (k, e) => MapEntry(k, e as bool),
              ) ??
              const {},
      allowOfflineSave: json['allowOfflineSave'] as bool? ?? false,
    );

Map<String, dynamic> _$SharingPermissionsToJson(
        SharingPermissions instance) =>
    <String, dynamic>{
      'libraryLocationPermissions': instance.libraryLocationPermissions,
      'queuePermissions': instance.queuePermissions,
      'allowOfflineSave': instance.allowOfflineSave,
    };
