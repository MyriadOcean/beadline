// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'remote_library_location.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

_RemoteLibraryLocation _$RemoteLibraryLocationFromJson(
  Map<String, dynamic> json,
) => _RemoteLibraryLocation(
  id: json['id'] as String,
  name: json['name'] as String,
  beadlineUrl: const BeadlineUrlJsonConverter().fromJson(
    json['beadlineUrl'] as String,
  ),
);

Map<String, dynamic> _$RemoteLibraryLocationToJson(
  _RemoteLibraryLocation instance,
) => <String, dynamic>{
  'id': instance.id,
  'name': instance.name,
  'beadlineUrl': const BeadlineUrlJsonConverter().toJson(instance.beadlineUrl),
};
