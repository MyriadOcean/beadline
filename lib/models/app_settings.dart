import 'package:json_annotation/json_annotation.dart';

import 'configuration_mode.dart';
import 'library_location.dart';
import 'online_provider_config.dart';
import 'room/room.dart';

part 'app_settings.g.dart';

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
    this.rooms = const [],
    this.activeRoomId,
  });

  factory AppSettings.defaults() {
    return const AppSettings(libraryPath: '');
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) =>
      _$AppSettingsFromJson(json);

  final String libraryPath;
  final bool metadataWriteBack;
  final String themeMode;
  final String? languageCode;
  final String username;
  final int? primaryColorSeed;
  final ConfigurationMode configMode;
  final List<LibraryLocation> libraryLocations;
  final bool isConfigured;
  final bool useThumbnailBackgroundInQueue;
  final bool useThumbnailBackgroundInLibrary;
  final List<OnlineProviderConfig> onlineProviders;
  final bool autoDiscoverAudioFiles;
  final bool nameAutoSearch;
  final List<Room> rooms;
  final String? activeRoomId;

  static const _unset = Object();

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
    List<Room>? rooms,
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
          useThumbnailBackgroundInLibrary ?? this.useThumbnailBackgroundInLibrary,
      onlineProviders: onlineProviders ?? this.onlineProviders,
      autoDiscoverAudioFiles:
          autoDiscoverAudioFiles ?? this.autoDiscoverAudioFiles,
      nameAutoSearch: nameAutoSearch ?? this.nameAutoSearch,
      rooms: rooms ?? this.rooms,
      activeRoomId: identical(activeRoomId, _unset)
          ? this.activeRoomId
          : activeRoomId as String?,
    );
  }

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
      libraryPath, metadataWriteBack, themeMode, languageCode,
      username, primaryColorSeed, configMode,
      Object.hashAll(libraryLocations), isConfigured,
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
