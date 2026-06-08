import 'package:freezed_annotation/freezed_annotation.dart';

part 'playback_device_routing.freezed.dart';
part 'playback_device_routing.g.dart';

/// Controls which devices play audio for a room.
/// Configured by the host.
@freezed
abstract class PlaybackDeviceRouting with _$PlaybackDeviceRouting {
  const factory PlaybackDeviceRouting({
    @Default(PlaybackRoutingMode.hostOnly) PlaybackRoutingMode mode,
    @Default([]) List<String> customDeviceIds,
  }) = _PlaybackDeviceRouting;

  factory PlaybackDeviceRouting.fromJson(Map<String, dynamic> json) =>
      _$PlaybackDeviceRoutingFromJson(json);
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
