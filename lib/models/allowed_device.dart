import 'package:freezed_annotation/freezed_annotation.dart';

part 'allowed_device.freezed.dart';
part 'allowed_device.g.dart';

/// A device that has been granted "Always Allow" access to this Sharing Server.
@freezed
abstract class AllowedDevice with _$AllowedDevice {
  const factory AllowedDevice({
    required String deviceId,
    required String deviceName,
    required DateTime firstAllowedAt,
    required DateTime lastConnectedAt,
  }) = _AllowedDevice;

  factory AllowedDevice.fromJson(Map<String, dynamic> json) =>
      _$AllowedDeviceFromJson(json);
}
