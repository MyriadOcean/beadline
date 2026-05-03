// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'shared_queue_entry.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SharedQueueEntry _$SharedQueueEntryFromJson(Map<String, dynamic> json) =>
    SharedQueueEntry(
      id: json['id'] as String,
      songUnitId: json['songUnitId'] as String,
      addedByUserId: json['addedByUserId'] as String,
      addedByDeviceName: json['addedByDeviceName'] as String,
      addedAt: DateTime.parse(json['addedAt'] as String),
      order: (json['order'] as num).toInt(),
      originServerUrl: json['originServerUrl'] as String?,
    );

Map<String, dynamic> _$SharedQueueEntryToJson(SharedQueueEntry instance) =>
    <String, dynamic>{
      'id': instance.id,
      'songUnitId': instance.songUnitId,
      'addedByUserId': instance.addedByUserId,
      'addedByDeviceName': instance.addedByDeviceName,
      'addedAt': instance.addedAt.toIso8601String(),
      'order': instance.order,
      'originServerUrl': instance.originServerUrl,
    };
