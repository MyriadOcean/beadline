import 'package:get_it/get_it.dart';

import '../../data/file_system_service.dart';
import '../../data/playback_state_storage.dart';
import '../../data/settings_storage.dart';
import '../../i18n/translations.g.dart';
import '../../repositories/library_repository.dart';
import '../../repositories/search_repository.dart';
import '../../repositories/settings_repository.dart';
import '../../repositories/tag_repository.dart';
import '../../services/audio_discovery_service.dart';
import '../../services/configuration_migration_service.dart';
import '../../services/connection_manager.dart';
import '../../services/discovery_service.dart';
import '../../services/entry_point_file_service.dart';
import '../../services/file_system_watcher.dart';
import '../../services/import_export_service.dart';
import '../../services/library_location_manager.dart';
import '../../services/notification_service.dart';
import '../../services/online_source_provider.dart';
import '../../services/path_resolver.dart';
import '../../services/permission_service.dart';
import '../../services/platform_media_player.dart';
import '../../services/playback_sync_manager.dart';
import '../../services/player_engine.dart';
import '../../services/remote_song_download_service.dart';
import '../../services/room_service.dart';
import '../../services/shared_queue_manager.dart';
import '../../services/sharing_client.dart';
import '../../services/sharing_discovery_service.dart';
import '../../models/room/room.dart';
import '../../services/sharing_server.dart';
import '../../services/sharing_settings_manager.dart';
import '../../services/union_library_aggregator.dart';
import '../../services/video_audio_extraction_service.dart';
import '../../viewmodels/library_view_model.dart';
import '../../viewmodels/player_view_model.dart';
import '../../viewmodels/room_view_model.dart';
import '../../viewmodels/search_view_model.dart';
import '../../viewmodels/settings_view_model.dart';
import '../../viewmodels/sharing_view_model.dart';
import '../../viewmodels/tag_view_model.dart';

/// Global service locator instance for dependency injection
final GetIt getIt = GetIt.instance;

/// Initialize all dependencies
/// This should be called once at app startup
Future<void> setupServiceLocator() async {
  // Data layer dependencies
  getIt
    ..registerLazySingleton<FileSystemService>(FileSystemService.new)
    ..registerLazySingleton<SettingsStorage>(SettingsStorage.new)
    ..registerLazySingleton<PlaybackStateStorage>(PlaybackStateStorage.new)
    // Repository layer dependencies
    ..registerLazySingleton<TagRepository>(TagRepository.new)
    ..registerLazySingleton<LibraryRepository>(
      LibraryRepository.new,
    )
    // Online source provider registry - needs to be initialized before SearchRepository
    ..registerLazySingleton<OnlineSourceProviderRegistry>(
      OnlineSourceProviderRegistry.new,
    )
    ..registerLazySingleton<SearchRepository>(
      () => SearchRepository(
        getIt<LibraryRepository>(),
        getIt<TagRepository>(),
        getIt<FileSystemService>(),
        onlineProviders: getIt<OnlineSourceProviderRegistry>(),
      ),
    )
    ..registerLazySingleton<SettingsRepository>(
      () => SettingsRepository(
        getIt<SettingsStorage>(),
        getIt<FileSystemService>(),
      ),
    )
    // Service layer dependencies
    ..registerLazySingleton<PlatformMediaPlayer>(MediaKitPlayer.new)
    ..registerLazySingleton<NotificationService>(NotificationService.new)
    ..registerLazySingleton<PlayerEngine>(
      () => PlayerEngine.withRealPlayers(
        notificationService: getIt<NotificationService>(),
      ),
      dispose: (engine) => engine.dispose(),
    )
    ..registerLazySingleton<ImportExportService>(
      () => ImportExportService(
        getIt<LibraryRepository>(),
        getIt<FileSystemService>(),
      ),
    )
    ..registerLazySingleton<LibraryLocationManager>(
      () => LibraryLocationManager(getIt<SettingsStorage>()),
    )
    // PathResolver needs to be created with library locations from the manager
    // Registered as a factory so each caller gets a fresh instance with current locations
    ..registerFactory<PathResolver>(
      () {
        // Synchronously return empty resolver - callers that need locations
        // should use the async PathResolver from DiscoveryService
        return PathResolver([]);
      },
    )
    ..registerLazySingleton<EntryPointFileService>(
      () => EntryPointFileService(getIt<PathResolver>()),
    )
    ..registerLazySingleton<DiscoveryService>(
      () => DiscoveryService(
        getIt<LibraryLocationManager>(),
        getIt<EntryPointFileService>(),
        getIt<LibraryRepository>(),
        tagRepository: getIt<TagRepository>(),
      ),
    )
    ..registerLazySingleton<ConfigurationMigrationService>(
      () => ConfigurationMigrationService(
        getIt<LibraryRepository>(),
        getIt<EntryPointFileService>(),
        tagRepository: getIt<TagRepository>(),
      ),
    )
    ..registerLazySingleton<FileSystemWatcher>(
      () => FileSystemWatcher(getIt<LibraryLocationManager>()),
    )
    ..registerLazySingleton<PermissionService>(PermissionService.new)
    ..registerLazySingleton<AudioDiscoveryService>(
      () => AudioDiscoveryService(
        libraryRepository: getIt<LibraryRepository>(),
      ),
    )
    ..registerLazySingleton<VideoAudioExtractionService>(
      VideoAudioExtractionService.new,
    )
    ..registerLazySingleton<RemoteSongDownloadService>(
      () => RemoteSongDownloadService(
        libraryRepository: getIt<LibraryRepository>(),
      ),
    )
    // Sharing services
    ..registerLazySingleton<SharingSettingsManager>(
      () => SharingSettingsManager(getIt<SettingsStorage>()),
    )
    ..registerLazySingleton<ConnectionManager>(ConnectionManager.new)
    ..registerLazySingleton<SharingDiscoveryService>(
      SharingDiscoveryService.new,
    )
    ..registerLazySingleton<SharingServer>(
      () => SharingServer(
        settingsManager: getIt<SharingSettingsManager>(),
        catalogProvider: () async {
          final repo = getIt<LibraryRepository>();
          try {
            return await repo.getAllSongUnits();
          } catch (_) {
            return [];
          }
        },
      ),
    )
    ..registerLazySingleton<SharingClient>(
      () => SharingClient(
        connectionManager: getIt<ConnectionManager>(),
      ),
    )
    ..registerLazySingleton<SharedQueueManager>(SharedQueueManager.new)
    ..registerLazySingleton<PlaybackSyncManager>(PlaybackSyncManager.new)
    ..registerLazySingleton<UnionLibraryAggregator>(
      UnionLibraryAggregator.new,
    )
    // Room service
    ..registerLazySingleton<RoomService>(
      () {
        final service = RoomService(
          sharingServer: getIt<SharingServer>(),
          sharingClient: getIt<SharingClient>(),
          discoveryService: getIt<SharingDiscoveryService>(),
        );
        service.onRoomChanged = (room) async {
          final repo = getIt<SettingsRepository>();
          final settings = await repo.loadSettings();
          var rooms = List<Room>.of(settings.rooms);
          final idx = rooms.indexWhere((r) => r.id == room.id);
          if (idx >= 0) {
            rooms[idx] = room;
          } else {
            rooms.add(room);
          }
          await repo.saveSettings(settings.copyWith(rooms: rooms));
        };
        return service;
      },
      dispose: (service) => service.dispose(),
    )
    // ViewModel dependencies
    // Note: LibraryViewModel, PlayerViewModel, RoomViewModel, and TagViewModel
    // are singletons because they manage shared state that must persist across
    // navigation and be accessible from notification callbacks (same instance
    // everywhere). SearchViewModel and SettingsViewModel are factories.
    ..registerLazySingleton<RoomViewModel>(
      () => RoomViewModel(
        roomService: getIt<RoomService>(),
      ),
    )
    ..registerLazySingleton<LibraryViewModel>(
      () => LibraryViewModel(
        libraryRepository: getIt<LibraryRepository>(),
        importExportService: getIt<ImportExportService>(),
        migrationService: getIt<ConfigurationMigrationService>(),
        discoveryService: getIt<DiscoveryService>(),
        fileSystemWatcher: getIt<FileSystemWatcher>(),
        entryPointFileService: getIt<EntryPointFileService>(),
        tagRepository: getIt<TagRepository>(),
      ),
    )
    ..registerLazySingleton<PlayerViewModel>(
      () => PlayerViewModel(
        playerEngine: getIt<PlayerEngine>(),
        libraryRepository: getIt<LibraryRepository>(),
        playbackStateStorage: getIt<PlaybackStateStorage>(),
      ),
    )
    ..registerFactory<SearchViewModel>(
      () => SearchViewModel(
        searchRepository: getIt<SearchRepository>(),
        settingsRepository: getIt<SettingsRepository>(),
      ),
    )
    ..registerLazySingleton<TagViewModel>(
      () => TagViewModel(
        tagRepository: getIt<TagRepository>(),
        libraryRepository: getIt<LibraryRepository>(),
        settingsRepository: getIt<SettingsRepository>(),
        playbackStateStorage: getIt<PlaybackStateStorage>(),
        sharingClient: getIt<SharingClient>(),
      ),
    )
    ..registerLazySingleton<SettingsViewModel>(
      () => SettingsViewModel(
        settingsRepository: getIt<SettingsRepository>(),
        roomViewModel: getIt<RoomViewModel>(),
        migrationService: getIt<ConfigurationMigrationService>(),
        onlineProviderRegistry: getIt<OnlineSourceProviderRegistry>(),
      ),
    )
    ..registerLazySingleton<SharingViewModel>(
      () => SharingViewModel(
        server: getIt<SharingServer>(),
        client: getIt<SharingClient>(),
        sharedQueueManager: getIt<SharedQueueManager>(),
        syncManager: getIt<PlaybackSyncManager>(),
        settingsManager: getIt<SharingSettingsManager>(),
        discoveryService: getIt<SharingDiscoveryService>(),
      ),
    );

  // Initialize built-in tags (name, artist, album, time, duration, user)
  await getIt<TagRepository>().initializeBuiltInTags();
}

/// Create the default queue if it doesn't exist yet.
/// Must be called after the locale is set to the user's chosen language
/// AND after RoomViewModel is initialized from persisted settings.
Future<void> ensureDefaultQueue() async {
  final tagRepo = getIt<TagRepository>();
  final roomViewModel = getIt<RoomViewModel>();
  final settingsRepo = getIt<SettingsRepository>();
  final activeQueueId = roomViewModel.effectiveSettings.activeQueueId;

  if (activeQueueId == null) {
    // No active queue set in room settings — create default.
    final defaultQueue = await tagRepo.createCollection(
      t.queue.title,
      isQueue: true,
    );
    await roomViewModel.updateRoomSettings(
      roomViewModel.effectiveSettings.copyWith(
        activeQueueId: defaultQueue.id,
      ),
    );
    // Persist to settings.json so it survives app restart.
    await settingsRepo.setActiveQueueId(defaultQueue.id);
  } else {
    // Verify the queue still exists in the database.
    final activeQueue = await tagRepo.getTag(activeQueueId);
    if (activeQueue == null) {
      final defaultQueue = await tagRepo.createCollection(
        t.queue.title,
        isQueue: true,
      );
      await roomViewModel.updateRoomSettings(
        roomViewModel.effectiveSettings.copyWith(
          activeQueueId: defaultQueue.id,
        ),
      );
      await settingsRepo.setActiveQueueId(defaultQueue.id);
    }
  }
}

/// Reset all dependencies (useful for testing)
Future<void> resetServiceLocator() async {
  await getIt.reset();
}
