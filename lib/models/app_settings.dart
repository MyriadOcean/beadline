import 'package:freezed_annotation/freezed_annotation.dart';

import 'configuration_mode.dart';
import 'library_location.dart';
import 'online_provider_config.dart';
import 'room/room.dart';

part 'app_settings.freezed.dart';
part 'app_settings.g.dart';

@freezed
abstract class AppSettings with _$AppSettings {

  @JsonSerializable(explicitToJson: true)
  const factory AppSettings({
    required String libraryPath,
    @Default(false) bool metadataWriteBack,
    @Default('system') String themeMode,
    String? languageCode,
    @Default('User') String username,
    int? primaryColorSeed,
    @Default(ConfigurationMode.centralized) ConfigurationMode configMode,
    @Default([]) List<LibraryLocation> libraryLocations,
    @Default(false) bool isConfigured,
    @Default(false) bool useThumbnailBackgroundInQueue,
    @Default(false) bool useThumbnailBackgroundInLibrary,
    @Default([]) List<OnlineProviderConfig> onlineProviders,
    @Default(false) bool autoDiscoverAudioFiles,
    @Default(true) bool nameAutoSearch,
    @Default([]) List<Room> rooms,
    String? activeRoomId,
  }) = _AppSettings;
  const AppSettings._();

  factory AppSettings.defaults() {
    return const AppSettings(libraryPath: '');
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) =>
      _$AppSettingsFromJson(json);
}
