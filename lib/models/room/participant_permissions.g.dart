// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'participant_permissions.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_ParticipantPermissions _$ParticipantPermissionsFromJson(
  Map<String, dynamic> json,
) => _ParticipantPermissions(
  canAddToQueue: json['canAddToQueue'] as bool? ?? true,
  canViewLibrary: json['canViewLibrary'] as bool? ?? true,
  canViewPlaylists: json['canViewPlaylists'] as bool? ?? true,
  canControlPlayback: json['canControlPlayback'] as bool? ?? true,
  canSkip: json['canSkip'] as bool? ?? true,
  canSeek: json['canSeek'] as bool? ?? true,
);

Map<String, dynamic> _$ParticipantPermissionsToJson(
  _ParticipantPermissions instance,
) => <String, dynamic>{
  'canAddToQueue': instance.canAddToQueue,
  'canViewLibrary': instance.canViewLibrary,
  'canViewPlaylists': instance.canViewPlaylists,
  'canControlPlayback': instance.canControlPlayback,
  'canSkip': instance.canSkip,
  'canSeek': instance.canSeek,
};
