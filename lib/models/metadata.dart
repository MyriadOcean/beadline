import 'package:freezed_annotation/freezed_annotation.dart';

part 'metadata.freezed.dart';
part 'metadata.g.dart';

/// Metadata for a Song Unit
@freezed
@JsonSerializable()
class Metadata with _$Metadata {
  const Metadata({
    required this.title,
    required this.artists,
    required this.album,
    this.year,
    required this.duration,
    this.thumbnailPath,
    this.thumbnailSourceId,
    this.customThumbnailPaths,
  });

  /// Custom fromJson to handle backward compatibility with old data format
  /// Old format had 'artist' as String, new format has 'artists' as `List<String>`
  factory Metadata.fromJson(Map<String, dynamic> json) {
    // Handle backward compatibility: old data has 'artist' string, new has 'artists' list
    List<String> artists;
    if (json['artists'] != null) {
      artists = (json['artists'] as List<dynamic>)
          .map((e) => e as String)
          .toList();
    } else if (json['artist'] != null) {
      // Old format: single artist string - parse it
      final artistStr = json['artist'] as String;
      artists = artistStr.isEmpty ? [] : _parseArtistString(artistStr);
    } else {
      artists = [];
    }

    return Metadata(
      title: json['title'] as String? ?? '',
      artists: artists,
      album: json['album'] as String? ?? '',
      year: (json['year'] as num?)?.toInt(),
      duration: json['duration'] != null
          ? Duration(microseconds: (json['duration'] as num).toInt())
          : Duration.zero,
      thumbnailPath: json['thumbnailPath'] as String?,
      thumbnailSourceId: json['thumbnailSourceId'] as String?,
      customThumbnailPaths: json['customThumbnailPaths'] != null
          ? (json['customThumbnailPaths'] as List<dynamic>)
                .map((e) => e as String)
                .toList()
          : null,
    );
  }

  /// Create default metadata
  factory Metadata.empty() {
    return const Metadata(
      title: '',
      artists: [],
      album: '',
      duration: Duration.zero,
    );
  }
  @override
  final String title;
  @override
  final List<String> artists;
  @override
  final String album;
  @override
  final int? year;
  @override
  final Duration duration;

  /// Path to thumbnail image (can be local file path or URL)
  /// If null, will attempt to extract from audio file metadata
  /// For custom thumbnails: use relative path like "./thumbnail.jpg" for portability
  /// For extracted thumbnails: use thumbnailSourceId instead
  @JsonKey(includeToJson: true, includeFromJson: true)
  @override
  final String? thumbnailPath;

  /// ID of the source from which the thumbnail was extracted
  /// If set, the thumbnail should be extracted from this source at runtime
  /// This makes the Song Unit portable without absolute paths
  /// Only used for thumbnails extracted from audio sources
  @override
  final String? thumbnailSourceId;

  /// List of custom thumbnail paths added by the user
  /// DEPRECATED: Not saved to JSON anymore - use internal cache
  @Deprecated('Custom thumbnails are not saved to avoid absolute paths')
  @JsonKey(includeToJson: false, includeFromJson: false)
  @override
  final List<String>? customThumbnailPaths;

  /// Parse artist string with multiple separators
  static List<String> _parseArtistString(String artistString) {
    if (artistString.isEmpty) return [];
    final normalized = artistString
        .replaceAll(RegExp(r'\s*[,;/&]\s*'), '|')
        .replaceAll(RegExp(r'\s+feat\.?\s+', caseSensitive: false), '|')
        .replaceAll(RegExp(r'\s+ft\.?\s+', caseSensitive: false), '|')
        .replaceAll(RegExp(r'\s+featuring\s+', caseSensitive: false), '|')
        .replaceAll(RegExp(r'\s+×\s+'), '|')
        .replaceAll(RegExp(r'\s+x\s+', caseSensitive: false), '|');
    return normalized
        .split('|')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  Map<String, dynamic> toJson() => _$MetadataToJson(this);

  /// Get artists as a single string (for display)
  String get artistDisplay => artists.join(', ');

  /// Legacy getter for backward compatibility
  @Deprecated('Use artists list instead')
  String get artist => artistDisplay;
}
