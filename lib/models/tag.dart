import 'package:freezed_annotation/freezed_annotation.dart';
import 'playlist_metadata.dart';

part 'tag.freezed.dart';
part 'tag.g.dart';

/// Tag type enumeration
enum TagType {
  builtIn, // System tags: name, artist, album, time, duration, user
  user, // User-created tags (can have playlistMetadata to become collections)
  automatic, // System-generated tags: user:xx
}

/// Tag model for organizing and searching Song Units
@freezed
abstract class Tag with _$Tag {

  const factory Tag({
    required String id,
    required String name,
    @Default(TagType.builtIn) TagType type,
    String? parentId,
    @Default([]) List<String> aliasNames,
    @Default(true) bool includeChildren,
    PlaylistMetadata? playlistMetadata,
    @Default(false) bool isGroup,
  }) = _Tag;
  const Tag._();

  factory Tag.fromJson(Map<String, dynamic> json) => _$TagFromJson(json);

  /// Check if this tag matches a query string
  /// Supports exact match and wildcard matching
  bool matches(String query) {
    // Remove wildcards for comparison
    final cleanQuery = query.replaceAll('*', '');

    if (query.startsWith('*') && query.endsWith('*')) {
      // Contains match: *hello*
      return name.toLowerCase().contains(cleanQuery.toLowerCase());
    } else if (query.startsWith('*')) {
      // Ends with match: *hello
      return name.toLowerCase().endsWith(cleanQuery.toLowerCase());
    } else if (query.endsWith('*')) {
      // Starts with match: hello*
      return name.toLowerCase().startsWith(cleanQuery.toLowerCase());
    } else {
      // Exact match
      return name.toLowerCase() == query.toLowerCase();
    }
  }

  /// Whether this tag is a collection (has playlist metadata)
  bool get isCollection => playlistMetadata != null;

  /// Whether this tag is locked (collection is locked)
  bool get isLocked => playlistMetadata?.isLocked ?? false;

  /// Whether this tag is the active queue (currently playing)
  bool get isActiveQueue => playlistMetadata?.isPlaying ?? false;

  /// Whether this tag is a playlist (not a queue or group)
  bool get isPlaylist => !isGroup && (playlistMetadata != null);

  /// Get all descendant tag IDs (requires tag repository for full traversal)
  /// This is a placeholder - actual implementation needs access to all tags
  List<String> getDescendantIds(Map<String, Tag> allTags) {
    final descendants = <String>[];

    void collectDescendants(String tagId) {
      for (final tag in allTags.values) {
        if (tag.parentId == tagId) {
          descendants.add(tag.id);
          collectDescendants(tag.id);
        }
      }
    }

    collectDescendants(id);
    return descendants;
  }
}
