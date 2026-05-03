import 'package:json_annotation/json_annotation.dart';

part 'playback_device_routing.g.dart';

/// Controls which devices play audio for a room.
/// Configured by the host.
@JsonSerializable()
class PlaybackDeviceRouting {
  const PlaybackDeviceRouting({
    this.mode = PlaybackRoutingMode.hostOnly,
    this.customDeviceIds = const [],
  });

  factory PlaybackDeviceRouting.fromJson(Map<String, dynamic> json) =>
      _$PlaybackDeviceRoutingFromJson(json);

  /// The routing mode.
  final PlaybackRoutingMode mode;

  /// Specific device IDs to route playback to (only used when mode is custom).
  final List<String> customDeviceIds;

  Map<String, dynamic> toJson() => _$PlaybackDeviceRoutingToJson(this);

  PlaybackDeviceRouting copyWith({
    PlaybackRoutingMode? mode,
    List<String>? customDeviceIds,
  }) {
    return PlaybackDeviceRouting(
      mode: mode ?? this.mode,
      customDeviceIds: customDeviceIds ?? this.customDeviceIds,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaybackDeviceRouting &&
          runtimeType == other.runtimeType &&
          mode == other.mode &&
          _listEquals(customDeviceIds, other.customDeviceIds);

  @override
  int get hashCode => Object.hash(mode, Object.hashAll(customDeviceIds));

  @override
  String toString() => 'PlaybackDeviceRouting('
      'mode: $mode, '
      'customDeviceIds: $customDeviceIds)';

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Playback routing mode.
enum PlaybackRoutingMode {
  /// Only the host device plays audio.
  hostOnly,

  /// All participants play audio simultaneously.
  all,

  /// Only specific devices (by device ID) play audio.
  custom;
}
