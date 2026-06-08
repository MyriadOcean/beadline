import 'package:freezed_annotation/freezed_annotation.dart';

import 'beadline_url.dart';

part 'remote_library_location.freezed.dart';
part 'remote_library_location.g.dart';

/// A library location backed by a `beadline://` URL pointing to a remote
/// Sharing Server, rather than a local directory path.
///
/// This extends the library location concept for remote access. While a
/// `LibraryLocation` points to a local directory, a `RemoteLibraryLocation`
/// points to a Sharing Server identified by a [BeadlineUrl].
@freezed
abstract class RemoteLibraryLocation with _$RemoteLibraryLocation {
  const factory RemoteLibraryLocation({
    required String id,
    required String name,
    @BeadlineUrlJsonConverter() required BeadlineUrl beadlineUrl,
  }) = _RemoteLibraryLocation;

  factory RemoteLibraryLocation.fromJson(Map<String, dynamic> json) =>
      _$RemoteLibraryLocationFromJson(json);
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
