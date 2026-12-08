import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import '../app/providers.dart';
import '../models/app_settings.dart';
import '../models/configuration_mode.dart';
import '../models/online_provider_config.dart';
import '../src/rust/api/cache_api.dart' show cacheSetConfig;
import '../src/rust/api/cast_api.dart';
import '../src/rust/api/sharing_api.dart';
import '../sharing/online_source_provider.dart';
import '../sharing/room_view_model.dart';
import 'settings_repository.dart';

part 'settings_view_model.freezed.dart';

@freezed
abstract class SettingsState with _$SettingsState {
  const factory SettingsState({
    AppSettings? settings,
    @Default(true) bool isLoading,
    @Default(false) bool isMigrating,
    String? error,
    @Default('') String migrationProgress,
    @Default(0) int migrationCurrent,
    @Default(0) int migrationTotal,
    @Default(0) int version,
  }) = _SettingsState;

  const SettingsState._();

  String get libraryPath => settings?.libraryPath ?? '';
  bool get metadataWriteBack => settings?.metadataWriteBack ?? false;
  bool get autoDiscoverAudioFiles => settings?.autoDiscoverAudioFiles ?? false;

  String get themeMode => settings?.themeMode ?? 'system';
  String? get languageCode => settings?.languageCode;
  String get username => settings?.username ?? 'User';
  int? get primaryColorSeed => settings?.primaryColorSeed;
  ConfigurationMode get configMode =>
      settings?.configMode ?? ConfigurationMode.centralized;
  bool get isConfigured => settings?.isConfigured ?? false;

  bool get videoCacheEnabled => settings?.videoCacheEnabled ?? true;
  bool get videoCacheAuto => settings?.videoCacheAuto ?? false;
  int get videoCacheMaxBytes => settings?.videoCacheMaxBytes ?? 2147483648;
  int get videoCacheMaxHeight => settings?.videoCacheMaxHeight ?? 0;
  String get videoCacheCodec => settings?.videoCacheCodec ?? 'avc';
  int get videoCachePreRenderNextCount =>
      settings?.videoCachePreRenderNextCount ?? 0;
  int get videoCachePreRenderPrefixSeconds =>
      settings?.videoCachePreRenderPrefixSeconds ?? 20;
}

class SettingsNotifier extends Notifier<SettingsState> {
  SettingsNotifier() : _onlineProviderRegistry = null;

  /// Not `late final`: Riverpod preserves the notifier instance across
  /// rebuilds and re-runs `build()` (e.g. after `ref.invalidateSelf()` when
  /// room settings are applied), so a `late final` field would throw
  /// `LateInitializationError` on the second assignment.
  late SettingsRepository _repo;
  late RoomNotifier _roomNotifier;
  final OnlineSourceProviderRegistry? _onlineProviderRegistry;
  StreamSubscription<SettingsEvent>? _eventSub;
  StreamSubscription<void>? _roomSettingsSub;

  Future<void> Function()? _onAutoDiscoverEnabled;
  Future<void> Function()? _onAutoDiscoverDisabled;

  /// Whether [build] has completed once. On later runs (rebuilds) the current
  /// state is returned instead of resetting to the loading screen.
  bool _initialized = false;

  @override
  SettingsState build() {
    _repo = ref.watch(settingsRepositoryProvider);
    // Room settings are read live through the notifier getters. Subscribe to
    // its plain Dart stream instead of `ref.watch(roomViewModelProvider)`:
    // the watch edge makes this notifier a Riverpod dependent of the room,
    // which trips the debug cycle detector when room methods read this
    // notifier at event time (e.g. `_applySettingsToLocalVMs`). The transient
    // `ref.read` below registers no persistent dependency.
    _roomSettingsSub?.cancel();
    _roomNotifier = ref.read(roomViewModelProvider.notifier);
    _roomSettingsSub = _roomNotifier.roomSettingsChanged.listen((_) {
      ref.invalidateSelf();
    });

    _eventSub = _repo.events.listen(
      _onSettingsEvent,
      onError: _onSettingsError,
    );
    ref.onDispose(() {
      _eventSub?.cancel();
      _roomSettingsSub?.cancel();
    });

    // Idempotent reload. On rebuild the previous state is preserved, so the
    // settings UI does not flash back to the loading screen after a room
    // settings apply.
    _loadInitialSettings();
    if (_initialized) {
      return state;
    }
    _initialized = true;
    return const SettingsState();
  }

  /// Bumped every time a settings snapshot is applied to state.
  ///
  /// [_loadInitialSettings] is fire-and-forget and re-launched on *every*
  /// rebuild of this notifier (see [build]), so it can be in flight while the
  /// user is clicking a switch. A load that started before a newer write may
  /// resolve with bytes read from disk *before* that write, and would then
  /// silently revert the switch the user just moved. Comparing this counter
  /// across the `await` discards exactly those stale loads.
  int _settingsWriteSeq = 0;

  /// Apply [s] as the current settings and invalidate any load in flight.
  void _applySettings(AppSettings s) {
    _settingsWriteSeq++;
    state = state.copyWith(settings: s);
    _pushCastMediaPort(s);
    _pushVideoCacheConfig(s);
  }

  /// Mirror the persisted cast media port into the Rust media server.
  ///
  /// The server reads this only when it binds, so calling it on every
  /// settings apply is cheap and idempotent. Fire-and-forget: the setting is
  /// already persisted by the time this runs, so a failure here must not
  /// block or roll back the UI.
  void _pushCastMediaPort(AppSettings s) {
    try {
      castSetMediaPort(port: s.castMediaPort).catchError((Object e) {
        debugPrint('[SettingsVM] castSetMediaPort failed: $e');
      });
    } catch (e) {
      // Thrown synchronously when the Rust lib is not initialized (e.g. in
      // unit tests that never call `RustLib.init()`). The port is still
      // persisted; it will be pushed on the next real apply once Rust is up.
      debugPrint('[SettingsVM] castSetMediaPort skipped: $e');
    }
  }

  /// Mirror the persisted cache limits into the Rust store.
  ///
  /// The directory is passed once at startup (`main.dart`); settings changes
  /// keep it and only adjust the limits. Fire-and-forget for the same reason
  /// as [_pushCastMediaPort]: the value is already persisted.
  void _pushVideoCacheConfig(AppSettings s) {
    try {
      cacheSetConfig(
        dir: null,
        enabled: s.videoCacheEnabled,
        maxBytes: BigInt.from(s.videoCacheMaxBytes),
        codec: s.videoCacheCodec == 'av1' ? 2 : 1,
      ).catchError((Object e) {
        debugPrint('[SettingsVM] cacheSetConfig failed: $e');
      });
      castSetPreRender(enabled: s.videoCachePreRenderNextCount > 0);
    } catch (e) {
      debugPrint('[SettingsVM] video cache config skipped: $e');
    }
  }

  Future<void> _loadInitialSettings() async {
    final seq = _settingsWriteSeq;
    try {
      final s = await _repo.loadSettings();
      // Superseded by a newer write while we were loading: keep the newer one.
      if (seq != _settingsWriteSeq) return;
      state = state.copyWith(settings: s, isLoading: false);
      // Apply the persisted port before the first cast can bind the server.
      _pushCastMediaPort(s);
    } catch (_) {
      if (seq != _settingsWriteSeq) return;
      // Never wipe an already-loaded settings object just because a reload
      // failed — that renders every switch at its default while the file on
      // disk still holds the real value.
      state = state.copyWith(
        settings: state.settings ?? AppSettings.defaults(),
        isLoading: false,
      );
    }
  }

  void _onSettingsEvent(SettingsEvent event) {
    switch (event) {
      case SettingsUpdated(settings: final s):
        _applySettings(s);
      case LibraryPathChanged():
      case ConfigurationModeChanged():
        break;
    }
  }

  void _onSettingsError(Object error) {
    state = state.copyWith(error: error.toString());
  }

  // --- Callbacks ---
  void setAutoDiscoverCallback(Future<void> Function() cb) =>
      _onAutoDiscoverEnabled = cb;
  void setAutoDiscoverDisabledCallback(Future<void> Function() cb) =>
      _onAutoDiscoverDisabled = cb;

  // --- Getters ---
  AppSettings? get settings => state.settings;
  String get libraryPath => state.settings?.libraryPath ?? '';
  bool get metadataWriteBack => state.settings?.metadataWriteBack ?? false;
  bool get autoDiscoverAudioFiles =>
      state.settings?.autoDiscoverAudioFiles ?? false;
  LyricsMode get lyricsMode => _roomNotifier.lyricsMode;
  DisplayMode get displayMode => _roomNotifier.displayMode;
  bool get enableLyricsProgress => _roomNotifier.enableLyricsProgress;
  double get countdownDotSize =>
      _roomNotifier.effectiveSettings.countdownDotSize;
  int get countdownThreshold =>
      _roomNotifier.effectiveSettings.countdownThreshold;
  int get countdownDisplaySeconds =>
      _roomNotifier.effectiveSettings.countdownDisplaySeconds;
  int get nextLyricPreviewThreshold =>
      _roomNotifier.effectiveSettings.nextLyricPreviewThreshold;
  int get lyricFadeDelay => _roomNotifier.effectiveSettings.lyricFadeDelay;

  /// Typeface the lyric layer draws with. Always a known family, so the
  /// phone and the cast picture cannot split onto different faces.
  String get lyricFontFamily => _roomNotifier.lyricFontFamily;

  String get themeMode => state.settings?.themeMode ?? 'system';
  String? get languageCode => state.settings?.languageCode;
  String get username => state.settings?.username ?? 'User';
  int? get primaryColorSeed => state.settings?.primaryColorSeed;
  ConfigurationMode get configMode =>
      state.settings?.configMode ?? ConfigurationMode.centralized;
  bool get isConfigured => state.settings?.isConfigured ?? false;
  bool get videoCacheEnabled => state.settings?.videoCacheEnabled ?? true;
  bool get videoCacheAuto => state.settings?.videoCacheAuto ?? false;
  int get videoCacheMaxBytes =>
      state.settings?.videoCacheMaxBytes ?? 2147483648;
  int get videoCacheMaxHeight => state.settings?.videoCacheMaxHeight ?? 0;
  String get videoCacheCodec => state.settings?.videoCacheCodec ?? 'avc';
  int get videoCachePreRenderNextCount =>
      state.settings?.videoCachePreRenderNextCount ?? 0;
  int get videoCachePreRenderPrefixSeconds =>
      state.settings?.videoCachePreRenderPrefixSeconds ?? 20;
  bool get isLoading => state.isLoading;
  bool get isMigrating => state.isMigrating;
  String get migrationProgress => state.migrationProgress;
  int get migrationCurrent => state.migrationCurrent;
  int get migrationTotal => state.migrationTotal;
  String? get error => state.error;

  // --- Methods ---
  Future<void> loadSettings() async {
    try {
      state = state.copyWith(isLoading: true);
      final s = await _repo.loadSettings();
      state = state.copyWith(settings: s, isLoading: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  Future<void> updateLibraryPath(String newPath) async {
    try {
      state = state.copyWith(isLoading: true);
      await _repo.updateLibraryPath(newPath);
      state = state.copyWith(isLoading: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  Future<void> setMetadataWriteBack(bool enabled) async {
    try {
      state = state.copyWith();
      await _repo.setMetadataWriteBack(enabled);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setAutoDiscoverAudioFiles(bool enabled) async {
    try {
      state = state.copyWith();
      final current = await _repo.loadSettings();
      await _repo.saveSettings(
        current.copyWith(autoDiscoverAudioFiles: enabled),
      );
      if (enabled) {
        await _onAutoDiscoverEnabled?.call();
      } else {
        await _onAutoDiscoverDisabled?.call();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setLyricsMode(LyricsMode mode) async {
    try {
      state = state.copyWith();
      // Lyrics mode is a room setting — Rust-side persistence handles
      // surviving app restarts.
      await _roomNotifier.setLyricsMode(mode);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Change the lyric-layer typeface.
  ///
  /// Room setting like the rest of the lyric display config, so it survives
  /// restarts and propagates to guests. The cast path re-pushes the font
  /// alongside the style, which is what keeps the picture in step with the
  /// screen (requirement 3).
  Future<void> setLyricFontFamily(String value) async {
    try {
      state = state.copyWith();
      await _roomNotifier.setLyricFontFamily(value);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setDisplayMode(DisplayMode mode) async {
    try {
      state = state.copyWith();
      // Display mode is a room setting — Rust-side persistence handles
      // surviving app restarts.
      await _roomNotifier.setDisplayMode(mode);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setEnableLyricsProgress(bool enabled) async {
    try {
      state = state.copyWith();
      await _roomNotifier.setEnableLyricsProgress(enabled);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setThemeMode(String mode) async {
    try {
      state = state.copyWith();
      await _repo.setThemeMode(mode);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setLanguageCode(String? code) async {
    try {
      state = state.copyWith();
      await _repo.setLanguageCode(code);
      if (state.settings != null) {
        state = state.copyWith(
          settings: state.settings!.copyWith(languageCode: code),
        );
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setUsername(String username) async {
    try {
      state = state.copyWith();
      await _repo.setUsername(username);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setPrimaryColorSeed(int? colorSeed) async {
    try {
      state = state.copyWith();
      await _repo.setPrimaryColorSeed(colorSeed);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> completeInitialConfiguration(ConfigurationMode mode) async {
    try {
      state = state.copyWith(isLoading: true);
      final c = await _repo.loadSettings();
      await _repo.saveSettings(
        c.copyWith(configMode: mode, isConfigured: true),
      );
      state = state.copyWith(isLoading: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  Future<void> setConfigMode(ConfigurationMode mode) async {
    try {
      state = state.copyWith();
      final c = await _repo.loadSettings();
      await _repo.saveSettings(c.copyWith(configMode: mode));
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<bool> changeConfigurationModeWithMigration(
    ConfigurationMode newMode,
  ) async {
    final ms = ref.read(configurationMigrationServiceProvider);
    try {
      state = state.copyWith(
        isMigrating: true,
        migrationProgress: 'Starting...',
        migrationCurrent: 0,
        migrationTotal: 0,
      );
      _repo.clearCache();
      final c = await _repo.loadSettings();
      if (c.configMode == newMode) {
        state = state.copyWith(isMigrating: false);
        return true;
      }

      final success = await ms.migrateEntryPoints(
        fromMode: c.configMode,
        toMode: newMode,
        libraryLocations: c.libraryLocations,
        onProgress: (cur, total, msg) {
          state = state.copyWith(
            migrationCurrent: cur,
            migrationTotal: total,
            migrationProgress: msg,
          );
        },
      );

      if (!success) {
        state = state.copyWith(error: 'Migration failed', isMigrating: false);
        return false;
      }

      final ns = c.copyWith(configMode: newMode);
      await _repo.saveSettings(ns);
      state = state.copyWith(
        settings: ns,
        isMigrating: false,
        migrationProgress: '',
      );
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString(), isMigrating: false);
      return false;
    }
  }

  // `copyWith()` with no arguments keeps every field as-is, so it does NOT
  // clear a nullable field. Without an explicit `error: null` the banner set by
  // a failed write could never be dismissed (Retry + a successful reload call
  // `_applySettings`, which also leaves `error` untouched).
  void clearError() => state = state.copyWith(error: null);

  Future<List<OnlineProviderConfig>> getOnlineProviders() async {
    try {
      return await _repo.getOnlineProviders();
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return [];
    }
  }

  Future<void> saveOnlineProvider(OnlineProviderConfig provider) async {
    try {
      state = state.copyWith(isLoading: true);
      await _repo.saveOnlineProvider(provider);
      final s = await _repo.loadSettings();
      _onlineProviderRegistry?.updateProvider(provider);
      state = state.copyWith(settings: s, isLoading: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  Future<void> removeOnlineProvider(String providerId) async {
    try {
      state = state.copyWith(isLoading: true);
      await _repo.removeOnlineProvider(providerId);
      final s = await _repo.loadSettings();
      _onlineProviderRegistry?.updateProvider(
        OnlineProviderConfig(
          providerId: providerId,
          displayName: '',
          baseUrl: '',
          enabled: false,
        ),
      );
      state = state.copyWith(settings: s, isLoading: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  Future<void> setOnlineProviderEnabled(String providerId, bool enabled) async {
    try {
      await _repo.setOnlineProviderEnabled(providerId, enabled);
      final s = await _repo.loadSettings();
      final providers = await _repo.getOnlineProviders();
      final p = providers.firstWhere(
        (x) => x.providerId == providerId,
        orElse: () => OnlineProviderConfig(
          providerId: providerId,
          displayName: '',
          baseUrl: '',
          enabled: false,
        ),
      );
      _onlineProviderRegistry?.updateProvider(p);
      state = state.copyWith(settings: s);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<bool> testOnlineProviderConnection(OnlineProviderConfig config) async {
    try {
      final registry = OnlineSourceProviderRegistry(configs: [config]);
      final provider = registry.getProvider(config.providerId);
      if (provider == null) return false;
      return await provider.testConnection();
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }


  /// Pin the cast media server to a fixed TCP port, or `0` for automatic.
  ///
  /// Optimistically mirrors the value into the Rust media server so it is in
  /// effect before the next cast binds; on a persist failure the UI rolls back
  /// and the Rust side is re-pushed with the previous value.
  Future<void> setCastMediaPort(int port) async {
    final before = state.settings;
    _applySettings(
      (before ?? AppSettings.defaults()).copyWith(castMediaPort: port),
    );
    try {
      await _repo.setCastMediaPort(port);
      // Reconcile with what the repository actually persisted.
      _applySettings(await _repo.loadSettings());
    } catch (e) {
      debugPrint('[SettingsVM] setCastMediaPort: ERROR: $e');
      if (before != null) {
        _applySettings(before); // roll back the optimistic flip
      }
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setVideoCacheEnabled(bool enabled) async {
    try {
      await _repo.setVideoCacheEnabled(enabled);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setVideoCacheAuto(bool enabled) async {
    try {
      await _repo.setVideoCacheAuto(enabled);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setVideoCacheMaxBytes(int bytes) async {
    try {
      await _repo.setVideoCacheMaxBytes(bytes);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setVideoCacheMaxHeight(int height) async {
    try {
      await _repo.setVideoCacheMaxHeight(height);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setVideoCacheCodec(String codec) async {
    try {
      await _repo.setVideoCacheCodec(codec);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setVideoCachePreRenderNextCount(int count) async {
    try {
      await _repo.setVideoCachePreRenderNextCount(count);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setVideoCachePreRenderPrefixSeconds(int seconds) async {
    try {
      await _repo.setVideoCachePreRenderPrefixSeconds(seconds);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> resetToFactory() async {
    try {
      state = state.copyWith(isLoading: true);
      await _repo.resetToFactory();
      state = state.copyWith(
        settings: AppSettings.defaults(),
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }
}

final settingsViewModelProvider =
    NotifierProvider<SettingsNotifier, SettingsState>(SettingsNotifier.new);
