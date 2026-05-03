import 'package:json_annotation/json_annotation.dart';

part 'participant_permissions.g.dart';

/// Granular permissions for a participant in a room.
/// Configured by the host per-participant or as defaults for new joiners.
@JsonSerializable()
class ParticipantPermissions {
  const ParticipantPermissions({
    this.canAddToQueue = true,
    this.canViewLibrary = true,
    this.canViewPlaylists = true,
    this.canControlPlayback = true,
    this.canSkip = true,
    this.canSeek = true,
  });

  factory ParticipantPermissions.fromJson(Map<String, dynamic> json) =>
      _$ParticipantPermissionsFromJson(json);

  /// Whether the participant can add song units to the room queue.
  final bool canAddToQueue;

  /// Whether the participant can view the host's library.
  final bool canViewLibrary;

  /// Whether the participant can view the host's playlists.
  final bool canViewPlaylists;

  /// Whether the participant can control playback (play/pause).
  final bool canControlPlayback;

  /// Whether the participant can skip to next/previous track.
  final bool canSkip;

  /// Whether the participant can seek within the current track.
  final bool canSeek;

  Map<String, dynamic> toJson() => _$ParticipantPermissionsToJson(this);

  ParticipantPermissions copyWith({
    bool? canAddToQueue,
    bool? canViewLibrary,
    bool? canViewPlaylists,
    bool? canControlPlayback,
    bool? canSkip,
    bool? canSeek,
  }) {
    return ParticipantPermissions(
      canAddToQueue: canAddToQueue ?? this.canAddToQueue,
      canViewLibrary: canViewLibrary ?? this.canViewLibrary,
      canViewPlaylists: canViewPlaylists ?? this.canViewPlaylists,
      canControlPlayback: canControlPlayback ?? this.canControlPlayback,
      canSkip: canSkip ?? this.canSkip,
      canSeek: canSeek ?? this.canSeek,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ParticipantPermissions &&
          runtimeType == other.runtimeType &&
          canAddToQueue == other.canAddToQueue &&
          canViewLibrary == other.canViewLibrary &&
          canViewPlaylists == other.canViewPlaylists &&
          canControlPlayback == other.canControlPlayback &&
          canSkip == other.canSkip &&
          canSeek == other.canSeek;

  @override
  int get hashCode => Object.hash(
        canAddToQueue,
        canViewLibrary,
        canViewPlaylists,
        canControlPlayback,
        canSkip,
        canSeek,
      );

  @override
  String toString() => 'ParticipantPermissions('
      'canAddToQueue: $canAddToQueue, '
      'canViewLibrary: $canViewLibrary, '
      'canViewPlaylists: $canViewPlaylists, '
      'canControlPlayback: $canControlPlayback, '
      'canSkip: $canSkip, '
      'canSeek: $canSeek)';
}
