import 'package:freezed_annotation/freezed_annotation.dart';

import 'participant_permissions.dart';
import 'room_role.dart';

part 'room_participant.freezed.dart';
part 'room_participant.g.dart';

/// A participant in a room (host or guest).
@freezed
abstract class RoomParticipant with _$RoomParticipant {

  @JsonSerializable(explicitToJson: true)
  const factory RoomParticipant({
    required String deviceId,
    required String deviceName,
    required RoomRole role,
    required ParticipantPermissions permissions,
  }) = _RoomParticipant;
  const RoomParticipant._();

  factory RoomParticipant.fromJson(Map<String, dynamic> json) =>
      _$RoomParticipantFromJson(json);

  bool get isHost => role == RoomRole.host;
}
