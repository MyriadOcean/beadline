import 'package:freezed_annotation/freezed_annotation.dart';

import 'room_settings.dart';

part 'room.freezed.dart';
part 'room.g.dart';

/// A room represents a user's playback environment.
///
/// Every user always has their own room (isShared=false = local/private).
/// Sharing a room makes it joinable on the LAN for other users.
/// When a user joins another room, their own room is dormant.
@freezed
abstract class Room with _$Room {
  @JsonSerializable(explicitToJson: true)
  const factory Room({
    required String id,
    required String name,
    @Default(false) bool isShared,
    @Default(RoomSettings()) RoomSettings settings,
    int? port,
  }) = _Room;

  factory Room.fromJson(Map<String, dynamic> json) => _$RoomFromJson(json);
}
