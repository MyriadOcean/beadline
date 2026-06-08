import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/file_system_service.dart';
import '../data/playback_state_storage.dart';
import '../data/settings_storage.dart';
import '../models/room/room.dart';
import '../repositories/library_repository.dart';
import '../repositories/search_repository.dart';
import '../repositories/settings_repository.dart';
import '../repositories/tag_repository.dart';
import '../services/audio_discovery_service.dart';
import '../services/configuration_migration_service.dart';
import '../services/connection_manager.dart';
import '../services/discovery_service.dart';
import '../services/entry_point_file_service.dart';
import '../services/file_system_watcher.dart';
import '../services/import_export_service.dart';
import '../services/library_location_manager.dart';
import '../services/notification_service.dart';
import '../services/online_source_provider.dart';
import '../services/path_resolver.dart';
import '../services/permission_service.dart';
import '../services/platform_media_player.dart';
import '../services/playback_sync_manager.dart';
import '../services/player_engine.dart';
import '../services/remote_song_download_service.dart';
import '../services/room_service.dart';
import '../services/shared_queue_manager.dart';
import '../services/sharing_client.dart';
import '../services/sharing_discovery_service.dart';
import '../services/sharing_server.dart';
import '../services/sharing_settings_manager.dart';
import '../services/union_library_aggregator.dart';
import '../services/video_audio_extraction_service.dart';

// =============================================================================
// Data Layer
// =============================================================================

final fileSystemServiceProvider = Provider<FileSystemService>(
  (ref) => FileSystemService(),
);
final settingsStorageProvider = Provider<SettingsStorage>(
  (ref) => SettingsStorage(),
);
final playbackStateStorageProvider = Provider<PlaybackStateStorage>(
  (ref) => PlaybackStateStorage(),
);

// =============================================================================
// Repositories
// =============================================================================

final tagRepositoryProvider = Provider<TagRepository>(
  (ref) => TagRepository(),
);
final libraryRepositoryProvider = Provider<LibraryRepository>(
  (ref) => LibraryRepository(),
);
final onlineSourceProviderRegistryProvider =
    Provider<OnlineSourceProviderRegistry>(
  (ref) => OnlineSourceProviderRegistry(),
);
final searchRepositoryProvider = Provider<SearchRepository>((ref) {
  return SearchRepository(
    ref.watch(libraryRepositoryProvider),
    ref.watch(tagRepositoryProvider),
    ref.watch(fileSystemServiceProvider),
    onlineProviders: ref.watch(onlineSourceProviderRegistryProvider),
  );
});
final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository(
    ref.watch(settingsStorageProvider),
    ref.watch(fileSystemServiceProvider),
  );
});

// =============================================================================
// Services
// =============================================================================

final platformMediaPlayerProvider = Provider<PlatformMediaPlayer>(
  (ref) => MediaKitPlayer(),
);
final notificationServiceProvider = Provider<NotificationService>(
  (ref) => NotificationService(),
);
final playerEngineProvider = Provider<PlayerEngine>((ref) {
  final e = PlayerEngine.withRealPlayers(
    notificationService: ref.watch(notificationServiceProvider),
  );
  ref.onDispose(e.dispose);
  return e;
});
final importExportServiceProvider = Provider<ImportExportService>((ref) {
  return ImportExportService(
    ref.watch(libraryRepositoryProvider),
    ref.watch(fileSystemServiceProvider),
  );
});
final libraryLocationManagerProvider = Provider<LibraryLocationManager>((ref) {
  return LibraryLocationManager(ref.watch(settingsStorageProvider));
});
final pathResolverProvider = Provider<PathResolver>(
  (ref) => PathResolver([]),
);
final entryPointFileServiceProvider = Provider<EntryPointFileService>((ref) {
  return EntryPointFileService(ref.watch(pathResolverProvider));
});
final discoveryServiceProvider = Provider<DiscoveryService>((ref) {
  return DiscoveryService(
    ref.watch(libraryLocationManagerProvider),
    ref.watch(entryPointFileServiceProvider),
    ref.watch(libraryRepositoryProvider),
    tagRepository: ref.watch(tagRepositoryProvider),
  );
});
final configurationMigrationServiceProvider =
    Provider<ConfigurationMigrationService>((ref) {
  return ConfigurationMigrationService(
    ref.watch(libraryRepositoryProvider),
    ref.watch(entryPointFileServiceProvider),
    tagRepository: ref.watch(tagRepositoryProvider),
  );
});
final fileSystemWatcherProvider = Provider<FileSystemWatcher>((ref) {
  return FileSystemWatcher(ref.watch(libraryLocationManagerProvider));
});
final permissionServiceProvider = Provider<PermissionService>(
  (ref) => PermissionService(),
);
final audioDiscoveryServiceProvider = Provider<AudioDiscoveryService>((ref) {
  return AudioDiscoveryService(
    libraryRepository: ref.watch(libraryRepositoryProvider),
  );
});
final videoAudioExtractionServiceProvider =
    Provider<VideoAudioExtractionService>(
  (ref) => VideoAudioExtractionService(),
);
final remoteSongDownloadServiceProvider =
    Provider<RemoteSongDownloadService>((ref) {
  return RemoteSongDownloadService(
    libraryRepository: ref.watch(libraryRepositoryProvider),
  );
});

// =============================================================================
// Sharing
// =============================================================================

final sharingSettingsManagerProvider = Provider<SharingSettingsManager>((ref) {
  return SharingSettingsManager(ref.watch(settingsStorageProvider));
});
final connectionManagerProvider = Provider<ConnectionManager>(
  (ref) => ConnectionManager(),
);
final sharingDiscoveryServiceProvider = Provider<SharingDiscoveryService>(
  (ref) => SharingDiscoveryService(),
);
final sharingServerProvider = Provider<SharingServer>((ref) {
  return SharingServer(
    settingsManager: ref.watch(sharingSettingsManagerProvider),
    catalogProvider: () async {
      final repo = ref.watch(libraryRepositoryProvider);
      try {
        return await repo.getAllSongUnits();
      } catch (_) {
        return [];
      }
    },
  );
});
final sharingClientProvider = Provider<SharingClient>((ref) {
  return SharingClient(
    connectionManager: ref.watch(connectionManagerProvider),
  );
});
final sharedQueueManagerProvider = Provider<SharedQueueManager>(
  (ref) => SharedQueueManager(),
);
final playbackSyncManagerProvider = Provider<PlaybackSyncManager>(
  (ref) => PlaybackSyncManager(),
);
final unionLibraryAggregatorProvider = Provider<UnionLibraryAggregator>(
  (ref) => UnionLibraryAggregator(),
);

// =============================================================================
// Room
// =============================================================================

final roomServiceProvider = Provider<RoomService>((ref) {
  final service = RoomService(
    sharingServer: ref.watch(sharingServerProvider),
    sharingClient: ref.watch(sharingClientProvider),
    discoveryService: ref.watch(sharingDiscoveryServiceProvider),
  );
  service.onRoomChanged = (room) async {
    final repo = ref.watch(settingsRepositoryProvider);
    final settings = await repo.loadSettings();
    final rooms = List<Room>.of(settings.rooms);
    final idx = rooms.indexWhere((r) => r.id == room.id);
    if (idx >= 0) {
      rooms[idx] = room;
    } else {
      rooms.add(room);
    }
    await repo.saveSettings(settings.copyWith(rooms: rooms));
  };
  ref.onDispose(service.dispose);
  return service;
});
