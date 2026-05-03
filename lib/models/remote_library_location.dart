import 'package:json_annotation/json_annotation.dart';

import 'beadline_url.dart';

part 'remote_library_location.g.dart';

/// A library location backed by a `beadline://` URL pointing to a remote
/// Sharing Server, rather than a local directory path.
///
/// This extends the library location concept for remote access. While a
/// `LibraryLocation` points to a local directory, a `RemoteLibraryLocation`
/// points to a Sharing Server identified by a [BeadlineUrl].
@JsonSerializable()
class RemoteLibraryLocation {
  const RemoteLibraryLocation({
    required this.id,
    required this.name,
    required this.beadlineUrl,
  });

  factory RemoteLibraryLocation.fromJson(Map<String, dynamic> json) =>
      _$RemoteLibraryLocationFromJson(json);

  /// Unique identifier for this remote library location.
  final String id;

  /// Human-readable name for this remote library location.
  final String name;

  /// The `beadline://` URL of the remote Sharing Server.
  @BeadlineUrlJsonConverter()
  final BeadlineUrl beadlineUrl;

  Map<String, dynamic> toJson() => _$RemoteLibraryLocationToJson(this);

  RemoteLibraryLocation copyWith({
    String? id,
    String? name,
    BeadlineUrl? beadlineUrl,
  }) {
    return RemoteLibraryLocation(
      id: id ?? this.id,
      name: name ?? this.name,
      beadlineUrl: beadlineUrl ?? this.beadlineUrl,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RemoteLibraryLocation &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          beadlineUrl == other.beadlineUrl;

  @override
  int get hashCode => Object.hash(id, name, beadlineUrl);

  @override
  String toString() => 'RemoteLibraryLocation('
      'id: $id, '
      'name: $name, '
      'beadlineUrl: $beadlineUrl)';
}

/// JSON converter for [BeadlineUrl] that serializes to/from the URL string
/// representation.
class BeadlineUrlJsonConverter extends JsonConverter<BeadlineUrl, String> {
  const BeadlineUrlJsonConverter();

  @override
  BeadlineUrl fromJson(String json) => BeadlineUrl.parse(json);

  @override
  String toJson(BeadlineUrl object) => object.toUrlString();
}
