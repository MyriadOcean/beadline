import 'package:freezed_annotation/freezed_annotation.dart';

import 'configuration_mode.dart';

part 'library_location.freezed.dart';
part 'library_location.g.dart';

/// A user-configured directory path where Song Unit data and source files are stored
@freezed
abstract class LibraryLocation with _$LibraryLocation {
  const factory LibraryLocation({
    required String id,
    required String name,
    required String rootPath,
    @Default(false) bool isDefault,
    required DateTime addedAt,
    @JsonKey(includeFromJson: false, includeToJson: false)
    @Default(true)
    bool isAccessible,
    ConfigurationMode? configMode,
  }) = _LibraryLocation;

  factory LibraryLocation.fromJson(Map<String, dynamic> json) =>
      _$LibraryLocationFromJson(json);
}
