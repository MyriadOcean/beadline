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
    /// Cache rendered videos at all (lookups, writes, look-ahead).
    @Default(true) bool videoCacheEnabled,
    /// Cache automatically after a cast/export when the song has one local
    /// display source.
    @Default(false) bool videoCacheAuto,
    /// Maximum bytes on disk; 0 = unlimited.
    @Default(2147483648) int videoCacheMaxBytes,
    /// Cache rendition height cap; 0 = source height (capped at 2160).
    @Default(0) int videoCacheMaxHeight,
    /// Cache/export output codec: 'avc' (implemented) or 'av1' (seam only).
    @Default('avc') String videoCacheCodec,
    /// While casting, pre-render the first N queued songs (0 = off).
    @Default(0) int videoCachePreRenderNextCount,
    /// Seconds of each queued song to pre-render (look-ahead prefix).
    @Default(20) int videoCachePreRenderPrefixSeconds,
  }) = _AppSettings;
  const AppSettings._();

  factory AppSettings.defaults() {
    return const AppSettings(libraryPath: '');
  }

  factory AppSettings.fromJson(Map<String, dynamic> json) =>
      _$AppSettingsFromJson(json);
}
