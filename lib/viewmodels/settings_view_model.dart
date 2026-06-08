import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../models/app_settings.dart';
import '../models/configuration_mode.dart';
import '../models/display_mode.dart';
import '../models/lyrics_mode.dart';
import '../models/online_provider_config.dart';
import '../repositories/settings_repository.dart';
import '../services/configuration_migration_service.dart';
import '../services/online_source_provider.dart';
import 'room_view_model.dart';

class SettingsState {
  const SettingsState({
    this.settings,
    this.isLoading = true,
    this.isMigrating = false,
    this.error,
    this.migrationProgress = '',
    this.migrationCurrent = 0,
    this.migrationTotal = 0,
    this.version = 0,
  });

  final AppSettings? settings;
  final bool isLoading;
  final bool isMigrating;
  final String? error;
  final String migrationProgress;
  final int migrationCurrent;
  final int migrationTotal;
  final int version;

  SettingsState copyWith({
    AppSettings? settings,
    bool? isLoading,
    bool? isMigrating,
    String? error,
    String? migrationProgress,
    int? migrationCurrent,
    int? migrationTotal,
    int? version,
  }) {
    return SettingsState(
      settings: settings ?? this.settings,
      isLoading: isLoading ?? this.isLoading,
      isMigrating: isMigrating ?? this.isMigrating,
      error: error ?? this.error,
      migrationProgress: migrationProgress ?? this.migrationProgress,
      migrationCurrent: migrationCurrent ?? this.migrationCurrent,
      migrationTotal: migrationTotal ?? this.migrationTotal,
      version: version ?? this.version + 1,
    );
  }

  String get libraryPath => settings?.libraryPath ?? '';
  bool get metadataWriteBack => settings?.metadataWriteBack ?? false;
  bool get autoDiscoverAudioFiles => settings?.autoDiscoverAudioFiles ?? false;
  bool get useThumbnailBackgroundInLibrary => settings?.useThumbnailBackgroundInLibrary ?? false;
  bool get useThumbnailBackgroundInQueue => settings?.useThumbnailBackgroundInQueue ?? false;
  String get themeMode => settings?.themeMode ?? 'system';
  String? get languageCode => settings?.languageCode;
  String get username => settings?.username ?? 'User';
  int? get primaryColorSeed => settings?.primaryColorSeed;
  ConfigurationMode get configMode => settings?.configMode ?? ConfigurationMode.centralized;
  bool get isConfigured => settings?.isConfigured ?? false;
}

class SettingsNotifier extends Notifier<SettingsState> {

  SettingsNotifier()
      : _migrationService = null,
        _onlineProviderRegistry = null;
  late final SettingsRepository _repo;
  late final RoomNotifier _roomNotifier;
  final ConfigurationMigrationService? _migrationService;
  final OnlineSourceProviderRegistry? _onlineProviderRegistry;
  StreamSubscription<SettingsEvent>? _eventSub;

  Future<void> Function()? _onAutoDiscoverEnabled;
  Future<void> Function()? _onAutoDiscoverDisabled;

  @override
  SettingsState build() {
    _repo = ref.watch(settingsRepositoryProvider);
    _roomNotifier = ref.watch(roomViewModelProvider.notifier);

    _eventSub = _repo.events.listen(_onSettingsEvent, onError: _onSettingsError);
    _roomNotifier.state;
    ref.onDispose(() => _eventSub?.cancel());

    _loadInitialSettings();
    return const SettingsState();
  }

  Future<void> _loadInitialSettings() async {
    try {
      final s = await _repo.loadSettings();
      state = state.copyWith(settings: s, isLoading: false);
    } catch (_) {
      state = state.copyWith(settings: AppSettings.defaults(), isLoading: false);
    }
  }

  void _onSettingsEvent(SettingsEvent event) {
    switch (event) {
      case SettingsUpdated(settings: final s):
        state = state.copyWith(settings: s);
      case LibraryPathChanged():
      case ConfigurationModeChanged():
        break;
    }
  }

  void _onSettingsError(Object error) {
    state = state.copyWith(error: error.toString());
  }

  // --- Callbacks ---
  void setAutoDiscoverCallback(Future<void> Function() cb) => _onAutoDiscoverEnabled = cb;
  void setAutoDiscoverDisabledCallback(Future<void> Function() cb) => _onAutoDiscoverDisabled = cb;

  // --- Getters ---
  AppSettings? get settings => state.settings;
  String get libraryPath => state.settings?.libraryPath ?? '';
  bool get metadataWriteBack => state.settings?.metadataWriteBack ?? false;
  bool get autoDiscoverAudioFiles => state.settings?.autoDiscoverAudioFiles ?? false;
  LyricsMode get lyricsMode => _roomNotifier.lyricsMode;
  DisplayMode get displayMode => _roomNotifier.displayMode;
  bool get ktvMode => _roomNotifier.ktvMode;
  bool get enableLyricsProgress => _roomNotifier.enableLyricsProgress;
  bool get useThumbnailBackgroundInLibrary => state.settings?.useThumbnailBackgroundInLibrary ?? false;
  bool get useThumbnailBackgroundInQueue => state.settings?.useThumbnailBackgroundInQueue ?? false;
  String get themeMode => state.settings?.themeMode ?? 'system';
  String? get languageCode => state.settings?.languageCode;
  String get username => state.settings?.username ?? 'User';
  int? get primaryColorSeed => state.settings?.primaryColorSeed;
  ConfigurationMode get configMode => state.settings?.configMode ?? ConfigurationMode.centralized;
  bool get isConfigured => state.settings?.isConfigured ?? false;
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
      await _repo.saveSettings(current.copyWith(autoDiscoverAudioFiles: enabled));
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
      if (_roomNotifier.ktvMode && (mode == LyricsMode.floating || mode == LyricsMode.rolling)) {
        state = state.copyWith(error: 'Only screen lyrics mode is allowed in KTV mode');
        return;
      }
      await _roomNotifier.setLyricsMode(mode);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setDisplayMode(DisplayMode mode) async {
    try {
      state = state.copyWith();
      await _roomNotifier.setDisplayMode(mode);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setKtvMode(bool enabled) async {
    try {
      state = state.copyWith();
      await _roomNotifier.setKtvMode(enabled);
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

  Future<void> setUseThumbnailBackgroundInLibrary(bool enabled) async {
    try {
      state = state.copyWith();
      final c = await _repo.loadSettings();
      await _repo.saveSettings(c.copyWith(useThumbnailBackgroundInLibrary: enabled));
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> setUseThumbnailBackgroundInQueue(bool enabled) async {
    try {
      state = state.copyWith();
      final c = await _repo.loadSettings();
      await _repo.saveSettings(c.copyWith(useThumbnailBackgroundInQueue: enabled));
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
        state = state.copyWith(settings: state.settings!.copyWith(languageCode: code));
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
      await _repo.saveSettings(c.copyWith(configMode: mode, isConfigured: true));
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

  Future<bool> changeConfigurationModeWithMigration(ConfigurationMode newMode) async {
    final ms = ref.read(configurationMigrationServiceProvider);
    try {
      state = state.copyWith(isMigrating: true, migrationProgress: 'Starting...', migrationCurrent: 0, migrationTotal: 0);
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
          state = state.copyWith(migrationCurrent: cur, migrationTotal: total, migrationProgress: msg);
        },
      );

      if (!success) {
        state = state.copyWith(error: 'Migration failed', isMigrating: false);
        return false;
      }

      final ns = c.copyWith(configMode: newMode);
      await _repo.saveSettings(ns);
      state = state.copyWith(settings: ns, isMigrating: false, migrationProgress: '');
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString(), isMigrating: false);
      return false;
    }
  }

  void clearError() => state = state.copyWith();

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
      _onlineProviderRegistry?.updateProvider(OnlineProviderConfig(providerId: providerId, displayName: '', baseUrl: '', enabled: false));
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
        orElse: () => OnlineProviderConfig(providerId: providerId, displayName: '', baseUrl: '', enabled: false),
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

  Future<void> resetToFactory() async {
    try {
      state = state.copyWith(isLoading: true);
      await _repo.resetToFactory();
      state = state.copyWith(settings: AppSettings.defaults(), isLoading: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }
}

final settingsViewModelProvider =
    NotifierProvider<SettingsNotifier, SettingsState>(SettingsNotifier.new);
