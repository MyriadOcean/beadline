import 'package:freezed_annotation/freezed_annotation.dart';

import 'metadata.dart';
import 'playback_preferences.dart';

part 'entry_point_file.freezed.dart';
part 'entry_point_file.g.dart';

/// Reference to a source in an entry point file.
/// Uses relative paths for portability.
@freezed
@JsonSerializable()
class SourceReference with _$SourceReference {
  const SourceReference({
    required this.id,
    required this.sourceType,
    required this.originType,
    required this.path,
    required this.priority,
    this.metadata = const {},
  });

  factory SourceReference.fromJson(Map<String, dynamic> json) =>
      _$SourceReferenceFromJson(json);

  /// Unique identifier for this source
  @override
  final String id;

  /// Type of source: 'display', 'audio', 'accompaniment', 'hover'
  @override
  final String sourceType;

  /// Type of origin: 'localFile', 'url', 'api'
  @override
  final String originType;

  /// Path or URL to the source.
  /// For local files, this is a relative path (./file.mp3 or @storage/path/file.mp3)
  @override
  final String path;

  /// Priority for source selection (lower = higher priority)
  @override
  final int priority;

  /// Type-specific metadata (format, duration, displayType, etc.)
  @override
  final Map<String, dynamic> metadata;

  Map<String, dynamic> toJson() => _$SourceReferenceToJson(this);
}

/// Entry point file model representing a discoverable Song Unit definition.
/// Stored as `beadline-[name].json` files alongside source files.
@freezed
@JsonSerializable(explicitToJson: true)
class EntryPointFile with _$EntryPointFile {
  const EntryPointFile({
    this.version = currentVersion,
    required this.songUnitId,
    required this.name,
    required this.metadata,
    required this.sources,
    this.tagIds = const [],
    this.tagNames = const [],
    this.playbackPreferences,
    required this.createdAt,
    required this.modifiedAt,
  });

  factory EntryPointFile.fromJson(Map<String, dynamic> json) =>
      _$EntryPointFileFromJson(json);

  /// Current version of the entry point file format
  static const int currentVersion = 1;

  /// File prefix for entry point files
  static const String filePrefix = 'beadline-';

  /// Legacy file prefix (hidden files, caused permission issues on Android)
  static const String legacyFilePrefix = '.beadline-';

  /// File extension for entry point files
  static const String fileExtension = '.json';

  /// Version of the entry point file format
  @JsonKey(defaultValue: 1)
  @override
  final int version;

  /// Unique identifier for the Song Unit
  @override
  final String songUnitId;

  /// Display name of the Song Unit
  @override
  final String name;

  /// Song Unit metadata (title, artists, album, etc.)
  @override
  final Metadata metadata;

  /// List of source references with relative paths
  @override
  final List<SourceReference> sources;

  /// List of tag IDs associated with this Song Unit
  @override
  final List<String> tagIds;

  /// List of tag names for portability (resolved on import)
  @JsonKey(defaultValue: [])
  @override
  final List<String> tagNames;

  /// Playback preferences for this Song Unit
  @override
  final PlaybackPreferences? playbackPreferences;

  /// When this Song Unit was created
  @override
  final DateTime createdAt;

  /// When this Song Unit was last modified
  @override
  final DateTime modifiedAt;

  Map<String, dynamic> toJson() => _$EntryPointFileToJson(this);
}
