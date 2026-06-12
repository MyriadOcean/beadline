import 'package:freezed_annotation/freezed_annotation.dart';

part 'participant_permissions.freezed.dart';
part 'participant_permissions.g.dart';

/// Granular permissions for a participant in a room.
/// Configured by the host per-participant or as defaults for new joiners.
@freezed
abstract class ParticipantPermissions with _$ParticipantPermissions {
  const factory ParticipantPermissions({
    @Default(true) bool canAddToQueue,
    @Default(true) bool canViewLibrary,
    @Default(true) bool canViewPlaylists,
    @Default(true) bool canControlPlayback,
    @Default(true) bool canSkip,
    @Default(true) bool canSeek,
    @Default(true) bool canRemoveFromQueue,
    @Default(true) bool canRearrangeQueue,
    @Default(true) bool canShuffleQueue,
    @Default(true) bool canUseRemoveAfterPlay,
  }) = _ParticipantPermissions;

  factory ParticipantPermissions.fromJson(Map<String, dynamic> json) =>
      _$ParticipantPermissionsFromJson(json);
}
