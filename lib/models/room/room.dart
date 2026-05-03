import 'package:json_annotation/json_annotation.dart';

import 'room_settings.dart';

part 'room.g.dart';

/// A room represents a user's playback environment.
///
/// Every user always has their own room (isShared=false = local/private).
/// Sharing a room makes it joinable on the LAN for other users.
/// When a user joins another room, their own room is dormant.
@JsonSerializable(explicitToJson: true)
class Room {
  const Room({
    required this.id,
    required this.name,
    this.isShared = false,
    this.settings = const RoomSettings(),
    this.port,
  });

  factory Room.fromJson(Map<String, dynamic> json) => _$RoomFromJson(json);

  /// Unique identifier for this room.
  final String id;

  /// Human-readable name for this room (e.g. "Living Room", "Study").
  final String name;

  /// Whether this room is shared (joinable via LAN).
  /// false = local/private, true = LAN server active.
  final bool isShared;

  /// Room-scoped settings (lyrics, display, KTV, playback routing, etc.).
  final RoomSettings settings;

  /// Port the sharing server listens on (only relevant when isShared=true).
  final int? port;

  Map<String, dynamic> toJson() => _$RoomToJson(this);

  Room copyWith({
    String? id,
    String? name,
    bool? isShared,
    RoomSettings? settings,
    Object? port = _unset,
  }) {
    return Room(
      id: id ?? this.id,
      name: name ?? this.name,
      isShared: isShared ?? this.isShared,
      settings: settings ?? this.settings,
      port: identical(port, _unset) ? this.port : port as int?,
    );
  }

  static const _unset = Object();

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Room &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          isShared == other.isShared &&
          settings == other.settings &&
          port == other.port;

  @override
  int get hashCode =>
      Object.hash(id, name, isShared, settings, port);

  @override
  String toString() => 'Room(id: $id, name: $name, isShared: $isShared, '
      'settings: $settings, port: $port)';
}
