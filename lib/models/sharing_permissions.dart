import 'package:freezed_annotation/freezed_annotation.dart';

part 'sharing_permissions.freezed.dart';
part 'sharing_permissions.g.dart';

/// Permissions configuration for library sharing.
///
/// Controls which library locations and queues are shared with connected
/// clients, and whether offline saving is permitted globally.
@freezed
abstract class SharingPermissions with _$SharingPermissions {
  const factory SharingPermissions({
    @Default({}) Map<String, bool> libraryLocationPermissions,
    @Default({}) Map<String, bool> queuePermissions,
    @Default(false) bool allowOfflineSave,
  }) = _SharingPermissions;

  factory SharingPermissions.fromJson(Map<String, dynamic> json) =>
      _$SharingPermissionsFromJson(json);
}
