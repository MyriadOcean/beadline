import 'package:json_annotation/json_annotation.dart';

import 'configuration_mode.dart';
import 'library_location.dart';
import 'online_provider_config.dart';
import 'room/room.dart';
import 'room/room_settings.dart';

part 'app_settings.g.dart';

/// Application settings (personal preferences, not room-scoped).
///
/// Room-scoped settings (lyrics mode, display mode, KTV, etc.) are stored in
/// [Room.settings]. When a user joins a remote room, the effective values
/// come from the host's room. When the user returns to their own room, their
/// own room settings are restored.
@JsonSerializable(explicitToJson: true)
class AppSettings {
  const AppSettings({
    required this.libraryPath,
    this.metadataWriteBack = false,
    this.themeMode = 'system',
    this.languageCode,
    this.username = 'User',
    this.primaryColorSeed,
    this.configMode = ConfigurationMode.centralized,
    this.libraryLocations = const [],
    this.isConfigured = false,
    this.useThumbnailBackgroundInQueue = false,
    this.useThumbnailBackgroundInLibrary = false,
    this.onlineProviders = const [],
    this.autoDiscoverAudioFiles = false,
    this.nameAutoSearch = true,
    this.ownRoom,
    this.activeRoomId,
  });

  /// Create default settings
  factory AppSettings.defaults() {
    return AppSettings(
      libraryPath: '',
      ownRoom: Room(
        id: 'default',
        name: 'My Room',
        settings: const RoomSettings(),
      ),
    );
  }

  /// Create from JSON
  factory AppSettings.fromJson(Map<String, dynamic> json) =>
      _$AppSettingsFromJson(json);

  /// Path to the Song Unit library
  final String libraryPath;

  /// Whether to write metadata back to source files
  final bool metadataWriteBack;

  /// Theme mode (light, dark, system)
  final String themeMode;

  /// Selected language code
  final String? languageCode;

  /// Username for song requests and user tags
  final String username;

  /// Primary color seed for theme
  final int? primaryColorSeed;

  /// Configuration storage mode (centralized or in-place)
  final ConfigurationMode configMode;

  /// List of configured library locations
  final List<LibraryLocation> libraryLocations;

  /// Whether the initial configuration has been completed
  final bool isConfigured;

  /// Whether to use thumbnail as background in queue
  final bool useThumbnailBackgroundInQueue;

  /// Whether to use thumbnail as background in library
  final bool useThumbnailBackgroundInLibrary;

  /// Configured online source providers
  final List<OnlineProviderConfig> onlineProviders;

  /// Whether to automatically discover and add audio files from library locations
  final bool autoDiscoverAudioFiles;

  /// Whether bare keywords also match the `name` built-in tag (default: true)
  final bool nameAutoSearch;

  /// The user's own room definition (always exists).
  /// Contains room-scoped settings: lyrics mode, display mode, KTV, etc.
  final Room? ownRoom;

  /// ID of the currently active room (null = use own room).
  /// Set to a remote room ID when the user joins another room.
  final String? activeRoomId;

  // Sentinel for nullable fields that need to be explicitly set to null
  static const _unset = Object();

  /// Create a copy with updated fields.
  /// For nullable fields (languageCode, primaryColorSeed, activeRoomId),
  /// pass the sentinel [_unset] to keep the current value, or pass null to
  /// explicitly clear the field.
  AppSettings copyWith({
    String? libraryPath,
    bool? metadataWriteBack,
    String? themeMode,
    Object? languageCode = _unset,
    String? username,
    Object? primaryColorSeed = _unset,
    ConfigurationMode? configMode,
    List<LibraryLocation>? libraryLocations,
    bool? isConfigured,
    bool? useThumbnailBackgroundInQueue,
    bool? useThumbnailBackgroundInLibrary,
    List<OnlineProviderConfig>? onlineProviders,
    bool? autoDiscoverAudioFiles,
    bool? nameAutoSearch,
    Room? ownRoom,
    Object? activeRoomId = _unset,
  }) {
    return AppSettings(
      libraryPath: libraryPath ?? this.libraryPath,
      metadataWriteBack: metadataWriteBack ?? this.metadataWriteBack,
      themeMode: themeMode ?? this.themeMode,
      languageCode: identical(languageCode, _unset)
          ? this.languageCode
          : languageCode as String?,
      username: username ?? this.username,
      primaryColorSeed: identical(primaryColorSeed, _unset)
          ? this.primaryColorSeed
          : primaryColorSeed as int?,
      configMode: configMode ?? this.configMode,
      libraryLocations: libraryLocations ?? this.libraryLocations,
      isConfigured: isConfigured ?? this.isConfigured,
      useThumbnailBackgroundInQueue:
          useThumbnailBackgroundInQueue ?? this.useThumbnailBackgroundInQueue,
      useThumbnailBackgroundInLibrary:
          useThumbnailBackgroundInLibrary ??
          this.useThumbnailBackgroundInLibrary,
      onlineProviders: onlineProviders ?? this.onlineProviders,
      autoDiscoverAudioFiles:
          autoDiscoverAudioFiles ?? this.autoDiscoverAudioFiles,
      nameAutoSearch: nameAutoSearch ?? this.nameAutoSearch,
      ownRoom: ownRoom ?? this.ownRoom,
      activeRoomId: identical(activeRoomId, _unset)
          ? this.activeRoomId
          : activeRoomId as String?,
    );
  }

  /// Convert to JSON
  Map<String, dynamic> toJson() => _$AppSettingsToJson(this);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is AppSettings &&
        other.libraryPath == libraryPath &&
        other.metadataWriteBack == metadataWriteBack &&
        other.themeMode == themeMode &&
        other.languageCode == languageCode &&
        other.username == username &&
        other.primaryColorSeed == primaryColorSeed &&
        other.configMode == configMode &&
        _listEquals(other.libraryLocations, libraryLocations) &&
        other.isConfigured == isConfigured;
  }

  @override
  int get hashCode {
    return Object.hash(
      libraryPath,
      metadataWriteBack,
      themeMode,
      languageCode,
      username,
      primaryColorSeed,
      configMode,
      Object.hashAll(libraryLocations),
      isConfigured,
    );
  }

  bool _listEquals(List<LibraryLocation> a, List<LibraryLocation> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

// LyricsMode and DisplayMode enums are now in their own files:
//   models/lyrics_mode.dart
//   models/display_mode.dart
//
// Room-scoped settings (lyrics, display, KTV, etc.) are in:
//   models/room/room_settings.dart

