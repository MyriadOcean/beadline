import 'package:freezed_annotation/freezed_annotation.dart';

import 'metadata.dart';
import 'playback_preferences.dart';
import 'source_collection.dart';

part 'remote_song_unit.freezed.dart';
part 'remote_song_unit.g.dart';

/// A Song Unit received from a remote Sharing Server.
///
/// Wraps the core Song Unit data with remote-specific metadata such as
/// the originating user, server URL, and offline save permission.
/// Sources within the [sources] collection use `RemoteSourceOrigin` to
/// stream via the Source Proxy.
@freezed
@JsonSerializable(explicitToJson: true)
class RemoteSongUnit with _$RemoteSongUnit {
  const RemoteSongUnit({
    required this.id,
    required this.metadata,
    required this.sources,
    required this.originUserId,
    required this.originServerUrl,
    this.offlineSavePermitted = false,
    this.tagIds = const [],
    required this.preferences,
  });

  factory RemoteSongUnit.fromJson(Map<String, dynamic> json) =>
      _$RemoteSongUnitFromJson(json);

  /// The Song Unit ID on the remote server.
  @override
  final String id;

  /// Metadata (title, artists, album, duration, etc.).
  @override
  final Metadata metadata;

  /// Source collection with `RemoteSourceOrigin` entries for proxy streaming.
  @override
  final SourceCollection sources;

  /// The user ID of the Song Unit's owner on the originating server.
  @override
  final String originUserId;

  /// The `beadline://` URL of the originating Sharing Server.
  @override
  final String originServerUrl;

  /// Whether the owner permits saving this Song Unit for offline access.
  @override
  final bool offlineSavePermitted;

  /// Tag IDs associated with this Song Unit on the remote server.
  @override
  final List<String> tagIds;

  /// Playback preferences for this Song Unit.
  @override
  final PlaybackPreferences preferences;

  Map<String, dynamic> toJson() => _$RemoteSongUnitToJson(this);
}
