import 'package:json_annotation/json_annotation.dart';

part 'allowed_device.g.dart';

/// A device that has been granted "Always Allow" access to this Sharing Server.
///
/// When a connecting client is approved with "Always Allow," its device
/// identifier and name are persisted so that future connections from the
/// same device are approved automatically.
@JsonSerializable()
class AllowedDevice {
  const AllowedDevice({
    required this.deviceId,
    required this.deviceName,
    required this.firstAllowedAt,
    required this.lastConnectedAt,
  });

  factory AllowedDevice.fromJson(Map<String, dynamic> json) =>
      _$AllowedDeviceFromJson(json);

  /// Unique identifier of the allowed device.
  final String deviceId;

  /// Human-readable name of the device (e.g., "My Phone").
  final String deviceName;

  /// When this device was first granted "Always Allow" access.
  final DateTime firstAllowedAt;

  /// When this device last connected to the Sharing Server.
  final DateTime lastConnectedAt;

  Map<String, dynamic> toJson() => _$AllowedDeviceToJson(this);

  AllowedDevice copyWith({
    String? deviceId,
    String? deviceName,
    DateTime? firstAllowedAt,
    DateTime? lastConnectedAt,
  }) {
    return AllowedDevice(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      firstAllowedAt: firstAllowedAt ?? this.firstAllowedAt,
      lastConnectedAt: lastConnectedAt ?? this.lastConnectedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AllowedDevice &&
          runtimeType == other.runtimeType &&
          deviceId == other.deviceId &&
          deviceName == other.deviceName &&
          firstAllowedAt == other.firstAllowedAt &&
          lastConnectedAt == other.lastConnectedAt;

  @override
  int get hashCode =>
      Object.hash(deviceId, deviceName, firstAllowedAt, lastConnectedAt);

  @override
  String toString() => 'AllowedDevice('
      'deviceId: $deviceId, '
      'deviceName: $deviceName, '
      'firstAllowedAt: $firstAllowedAt, '
      'lastConnectedAt: $lastConnectedAt)';
}
