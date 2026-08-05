import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import '../data/settings_storage.dart';
import '../models/allowed_device.dart';
import '../models/sharing_permissions.dart';
import '../models/song_unit.dart';
import '../models/tag.dart';

/// Default port for the Beadline sharing server.
const int defaultSharingPort = 61173;

/// Persisted sharing settings data.
///
/// Stored as a separate JSON file alongside the main app settings.
class _SharingSettingsData {
  _SharingSettingsData({
    SharingPermissions? permissions,
    List<AllowedDevice>? allowedDevices,
    int? port,
  }) : permissions = permissions ?? const SharingPermissions(),
       allowedDevices = allowedDevices ?? const [],
       port = port ?? defaultSharingPort;

  factory _SharingSettingsData.fromJson(Map<String, dynamic> json) {
    return _SharingSettingsData(
      permissions: json.containsKey('permissions')
          ? SharingPermissions.fromJson(
              json['permissions'] as Map<String, dynamic>,
            )
          : null,
      allowedDevices: json.containsKey('allowedDevices')
          ? (json['allowedDevices'] as List<dynamic>)
                .map((e) => AllowedDevice.fromJson(e as Map<String, dynamic>))
                .toList()
          : null,
      port: json['port'] as int?,
    );
  }

  final SharingPermissions permissions;
  final List<AllowedDevice> allowedDevices;
  final int port;

  Map<String, dynamic> toJson() => {
    'permissions': permissions.toJson(),
    'allowedDevices': allowedDevices.map((d) => d.toJson()).toList(),
    'port': port,
  };

  _SharingSettingsData copyWith({
    SharingPermissions? permissions,
    List<AllowedDevice>? allowedDevices,
    int? port,
  }) {
    return _SharingSettingsData(
      permissions: permissions ?? this.permissions,
      allowedDevices: allowedDevices ?? this.allowedDevices,
      port: port ?? this.port,
    );
  }
}

/// Manages sharing-related settings: permissions, allowed devices, and port.
///
/// Persists data to a `sharing_settings.json` file in the platform-appropriate
/// settings directory (obtained from [SettingsStorage]).
class SharingSettingsManager {
  SharingSettingsManager(this._settingsStorage);

  final SettingsStorage _settingsStorage;

  static const String _fileName = 'sharing_settings.json';

  /// Cached data to avoid repeated disk reads.
  _SharingSettingsData? _cached;

  // ---------------------------------------------------------------------------
  // Permissions
  // ---------------------------------------------------------------------------

  /// The current sharing permissions.
  Future<SharingPermissions> get permissions async {
    final data = await _load();
    return data.permissions;
  }

  /// Replace the sharing permissions and persist.
  Future<void> setPermissions(SharingPermissions permissions) async {
    final data = await _load();
    await _save(data.copyWith(permissions: permissions));
  }

  // ---------------------------------------------------------------------------
  // Catalog filtering
  // ---------------------------------------------------------------------------

  /// Returns only Song Units whose [SongUnit.libraryLocationId] maps to `true`
  /// in the current [SharingPermissions.libraryLocationPermissions].
  ///
  /// Song Units with a null `libraryLocationId`, or whose location ID is not
  /// present in the permissions map, or maps to `false`, are excluded.
  Future<List<SongUnit>> filterCatalog(List<SongUnit> songUnits) async {
    final perms = await permissions;
    // If no permissions configured, share everything
    if (perms.libraryLocationPermissions.isEmpty) return songUnits;
    return songUnits.where((unit) {
      final locationId = unit.libraryLocationId;
      if (locationId == null) return false;
      return perms.libraryLocationPermissions[locationId] == true;
    }).toList();
  }

  /// Returns only queues (tags) whose [Tag.id] maps to `true` in the current
  /// [SharingPermissions.queuePermissions].
  ///
  /// Queues whose ID is not present in the permissions map, or maps to
  /// `false`, are excluded.
  Future<List<Tag>> filterQueues(List<Tag> queues) async {
    final perms = await permissions;
    return queues.where((queue) {
      return perms.queuePermissions[queue.id] == true;
    }).toList();
  }

  // ---------------------------------------------------------------------------
  // Port
  // ---------------------------------------------------------------------------

  /// The configured sharing port (default [defaultSharingPort]).
  Future<int> get port async {
    final data = await _load();
    return data.port;
  }

  /// Set the sharing port and persist.
  Future<void> setPort(int port) async {
    final data = await _load();
    await _save(data.copyWith(port: port));
  }

  // ---------------------------------------------------------------------------
  // Allowed devices
  // ---------------------------------------------------------------------------

  /// Add a device to the always-allowed list.
  ///
  /// If a device with the same [deviceId] already exists, its
  /// [AllowedDevice.lastConnectedAt] is updated.
  Future<void> addAllowedDevice({
    required String deviceId,
    required String deviceName,
  }) async {
    final data = await _load();
    final now = DateTime.now().toUtc();

    final existingIndex = data.allowedDevices.indexWhere(
      (d) => d.deviceId == deviceId,
    );

    List<AllowedDevice> updated;
    if (existingIndex >= 0) {
      // Update existing device.
      updated = [...data.allowedDevices];
      updated[existingIndex] = updated[existingIndex].copyWith(
        deviceName: deviceName,
        lastConnectedAt: now,
      );
    } else {
      updated = [
        ...data.allowedDevices,
        AllowedDevice(
          deviceId: deviceId,
          deviceName: deviceName,
          firstAllowedAt: now,
          lastConnectedAt: now,
        ),
      ];
    }

    await _save(data.copyWith(allowedDevices: updated));
  }

  /// Revoke a previously allowed device by its [deviceId].
  ///
  /// No-op if the device is not in the list.
  Future<void> revokeDevice(String deviceId) async {
    final data = await _load();
    final updated = data.allowedDevices
        .where((d) => d.deviceId != deviceId)
        .toList();
    await _save(data.copyWith(allowedDevices: updated));
  }

  /// Whether a device with the given [deviceId] is in the allowed list.
  Future<bool> isDeviceAllowed(String deviceId) async {
    final data = await _load();
    return data.allowedDevices.any((d) => d.deviceId == deviceId);
  }

  /// Return all currently allowed devices.
  Future<List<AllowedDevice>> getAllowedDevices() async {
    final data = await _load();
    return List.unmodifiable(data.allowedDevices);
  }

  // ---------------------------------------------------------------------------
  // Persistence helpers
  // ---------------------------------------------------------------------------

  Future<String> _filePath() async {
    final dir = await _settingsStorage.getSettingsDirectoryPath();
    return path.join(dir, _fileName);
  }

  Future<_SharingSettingsData> _load() async {
    if (_cached != null) return _cached!;

    try {
      final filePath = await _filePath();
      final file = File(filePath);
      if (!file.existsSync()) {
        _cached = _SharingSettingsData();
        return _cached!;
      }
      final jsonString = await file.readAsString();
      final jsonMap = json.decode(jsonString) as Map<String, dynamic>;
      _cached = _SharingSettingsData.fromJson(jsonMap);
    } catch (_) {
      _cached = _SharingSettingsData();
    }
    return _cached!;
  }

  Future<void> _save(_SharingSettingsData data) async {
    _cached = data;
    final filePath = await _filePath();
    final file = File(filePath);
    await file.parent.create(recursive: true);
    final jsonString = const JsonEncoder.withIndent(
      '  ',
    ).convert(data.toJson());
    await file.writeAsString(jsonString);
  }

  /// Clear the in-memory cache (useful for testing).
  void clearCache() {
    _cached = null;
  }
}
