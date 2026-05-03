import 'package:json_annotation/json_annotation.dart';

import 'participant_permissions.dart';
import 'room_role.dart';

part 'room_participant.g.dart';

/// A participant in a room (host or guest).
@JsonSerializable(explicitToJson: true)
class RoomParticipant {
  const RoomParticipant({
    required this.deviceId,
    required this.deviceName,
    required this.role,
    required this.permissions,
  });

  factory RoomParticipant.fromJson(Map<String, dynamic> json) =>
      _$RoomParticipantFromJson(json);

  /// Unique identifier of the participant's device.
  final String deviceId;

  /// Human-readable name of the participant's device.
  final String deviceName;

  /// Role within the room.
  final RoomRole role;

  /// Current permissions for this participant.
  final ParticipantPermissions permissions;

  Map<String, dynamic> toJson() => _$RoomParticipantToJson(this);

  bool get isHost => role == RoomRole.host;

  RoomParticipant copyWith({
    String? deviceId,
    String? deviceName,
    RoomRole? role,
    ParticipantPermissions? permissions,
  }) {
    return RoomParticipant(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      role: role ?? this.role,
      permissions: permissions ?? this.permissions,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RoomParticipant &&
          runtimeType == other.runtimeType &&
          deviceId == other.deviceId &&
          deviceName == other.deviceName &&
          role == other.role &&
          permissions == other.permissions;

  @override
  int get hashCode => Object.hash(deviceId, deviceName, role, permissions);

  @override
  String toString() => 'RoomParticipant('
      'deviceId: $deviceId, '
      'deviceName: $deviceName, '
      'role: $role, '
      'permissions: $permissions)';
}
