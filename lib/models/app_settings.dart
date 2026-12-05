import 'package:freezed_annotation/freezed_annotation.dart';

import 'configuration_mode.dart';
import 'library_location.dart';
import 'online_provider_config.dart';

part 'app_settings.freezed.dart';
part 'app_settings.g.dart';

/// Default cast media port: the first five letters of "beadline" on a phone
/// keypad (`beadl` → 2-3-2-3-5). A fixed default rather than an ephemeral
/// port, so the number is stable across runs and a host firewall can be
/// configured to allow it — an ephemeral port changes every run and can never
/// be allow-listed ahead of time.
///
/// `0` means "automatic": the media server falls back to the
/// `BEADLINE_CAST_PORT` env var if set, otherwise an OS-assigned ephemeral
/// port.
const kDefaultCastMediaPort = 23235;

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
    @Default([]) List<OnlineProviderConfig> onlineProviders,
    @Default(false) bool autoDiscoverAudioFiles,
    @Default(true) bool nameAutoSearch,
    String? activeRoomId,
    /// Guest consent: share this device's songs with the current room when
    /// the host grants it. Device-local, never room settings.
    @Default(false) bool providerShareSongs,
    /// Guest consent: share this device's playlists (and their songs).
    @Default(false) bool providerSharePlaylists,
    /// Fixed TCP port the cast media HTTP server binds. `0` = automatic
    /// (ephemeral, or `BEADLINE_CAST_PORT` when set); otherwise the port is
    /// pinned. Defaults to [kDefaultCastMediaPort] so the port is stable and
    /// a firewall can allow-list it. Non-nullable so a real port (including
    /// the `0` sentinel) survives a JSON round-trip — a nullable field with a
    /// default cannot distinguish "absent" from an explicit "automatic".
    @Default(kDefaultCastMediaPort) int castMediaPort,
  }) = _AppSettings;
  const AppSettings._();

  factory AppSettings.defaults() {
    return const AppSettings(libraryPath: '');
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) =>
      _$AppSettingsFromJson(json);
}
