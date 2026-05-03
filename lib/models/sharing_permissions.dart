import 'package:json_annotation/json_annotation.dart';

part 'sharing_permissions.g.dart';

/// Permissions configuration for library sharing.
///
/// Controls which library locations and queues are shared with connected
/// clients, and whether offline saving is permitted globally.
@JsonSerializable()
class SharingPermissions {
  const SharingPermissions({
    this.libraryLocationPermissions = const {},
    this.queuePermissions = const {},
    this.allowOfflineSave = false,
  });

  factory SharingPermissions.fromJson(Map<String, dynamic> json) =>
      _$SharingPermissionsFromJson(json);

  /// Per-library-location sharing permission.
  /// Maps locationId to whether that location is shared.
  final Map<String, bool> libraryLocationPermissions;

  /// Per-queue sharing permission.
  /// Maps queueTagId to whether that queue is shared.
  final Map<String, bool> queuePermissions;

  /// Whether offline saving is permitted globally.
  final bool allowOfflineSave;

  Map<String, dynamic> toJson() => _$SharingPermissionsToJson(this);

  SharingPermissions copyWith({
    Map<String, bool>? libraryLocationPermissions,
    Map<String, bool>? queuePermissions,
    bool? allowOfflineSave,
  }) {
    return SharingPermissions(
      libraryLocationPermissions:
          libraryLocationPermissions ?? this.libraryLocationPermissions,
      queuePermissions: queuePermissions ?? this.queuePermissions,
      allowOfflineSave: allowOfflineSave ?? this.allowOfflineSave,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SharingPermissions &&
          runtimeType == other.runtimeType &&
          _mapEquals(
            libraryLocationPermissions,
            other.libraryLocationPermissions,
          ) &&
          _mapEquals(queuePermissions, other.queuePermissions) &&
          allowOfflineSave == other.allowOfflineSave;

  @override
  int get hashCode => Object.hash(
        Object.hashAll(libraryLocationPermissions.entries
            .map((e) => Object.hash(e.key, e.value))),
        Object.hashAll(
            queuePermissions.entries.map((e) => Object.hash(e.key, e.value))),
        allowOfflineSave,
      );

  @override
  String toString() => 'SharingPermissions('
      'libraryLocationPermissions: $libraryLocationPermissions, '
      'queuePermissions: $queuePermissions, '
      'allowOfflineSave: $allowOfflineSave)';

  static bool _mapEquals(Map<String, bool> a, Map<String, bool> b) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || a[key] != b[key]) return false;
    }
    return true;
  }
}
