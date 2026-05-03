import 'package:json_annotation/json_annotation.dart';

import 'metadata.dart';
import 'playback_preferences.dart';
import 'source_collection.dart';

part 'remote_song_unit.g.dart';

/// A Song Unit received from a remote Sharing Server.
///
/// Wraps the core Song Unit data with remote-specific metadata such as
/// the originating user, server URL, and offline save permission.
/// Sources within the [sources] collection use `RemoteSourceOrigin` to
/// stream via the Source Proxy.
@JsonSerializable(explicitToJson: true)
class RemoteSongUnit {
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
  final String id;

  /// Metadata (title, artists, album, duration, etc.).
  final Metadata metadata;

  /// Source collection with `RemoteSourceOrigin` entries for proxy streaming.
  final SourceCollection sources;

  /// The user ID of the Song Unit's owner on the originating server.
  final String originUserId;

  /// The `beadline://` URL of the originating Sharing Server.
  final String originServerUrl;

  /// Whether the owner permits saving this Song Unit for offline access.
  final bool offlineSavePermitted;

  /// Tag IDs associated with this Song Unit on the remote server.
  final List<String> tagIds;

  /// Playback preferences for this Song Unit.
  final PlaybackPreferences preferences;

  Map<String, dynamic> toJson() => _$RemoteSongUnitToJson(this);

  RemoteSongUnit copyWith({
    String? id,
    Metadata? metadata,
    SourceCollection? sources,
    String? originUserId,
    String? originServerUrl,
    bool? offlineSavePermitted,
    List<String>? tagIds,
    PlaybackPreferences? preferences,
  }) {
    return RemoteSongUnit(
      id: id ?? this.id,
      metadata: metadata ?? this.metadata,
      sources: sources ?? this.sources,
      originUserId: originUserId ?? this.originUserId,
      originServerUrl: originServerUrl ?? this.originServerUrl,
      offlineSavePermitted: offlineSavePermitted ?? this.offlineSavePermitted,
      tagIds: tagIds ?? this.tagIds,
      preferences: preferences ?? this.preferences,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RemoteSongUnit &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          metadata == other.metadata &&
          sources == other.sources &&
          originUserId == other.originUserId &&
          originServerUrl == other.originServerUrl &&
          offlineSavePermitted == other.offlineSavePermitted &&
          _listEquals(tagIds, other.tagIds) &&
          preferences == other.preferences;

  @override
  int get hashCode => Object.hash(
        id,
        metadata,
        sources,
        originUserId,
        originServerUrl,
        offlineSavePermitted,
        Object.hashAll(tagIds),
        preferences,
      );

  @override
  String toString() => 'RemoteSongUnit('
      'id: $id, '
      'metadata: $metadata, '
      'originUserId: $originUserId, '
      'originServerUrl: $originServerUrl, '
      'offlineSavePermitted: $offlineSavePermitted, '
      'tagIds: $tagIds)';

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
