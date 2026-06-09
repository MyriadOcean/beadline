import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library/audio_entries_debug_view.dart';
import '../library/library_locations_settings_page.dart';
import '../library/library_view.dart';
import '../library/library_view_model.dart';
import '../library/song_unit_editor.dart';
import '../models/configuration_mode.dart';
import '../search/search_view.dart';
import '../settings/online_providers_settings_page.dart';
import '../settings/settings_view.dart';
import '../sharing/participant_list_view.dart';
import '../sharing/room_join_view.dart';
import '../sharing/room_settings_view.dart';
import '../tags/tag_management_view.dart';
import '../views/home_page.dart';
import 'providers.dart';

/// Application route names
class AppRoutes {
  AppRoutes._();

  static const String home = '/';
  static const String library = '/library';
  static const String search = '/search';
  static const String tags = '/tags';
  static const String settings = '/settings';
  static const String songUnitEditor = '/song-unit-editor';
  static const String libraryLocations = '/library-locations';
  static const String onlineProviders = '/online-providers';
  static const String audioEntriesDebug = '/audio-entries-debug';
  static const String roomSettings = '/room-settings';
  static const String roomJoin = '/room-join';
  static const String roomParticipants = '/room-participants';
}

/// Application route generator
class AppRouter {
  AppRouter._();

  static Route<dynamic> generateRoute(RouteSettings settings) {
    switch (settings.name) {
      case AppRoutes.home:
        return MaterialPageRoute(
          builder: (_) => const HomePage(),
          settings: settings,
        );
      case AppRoutes.library:
        return MaterialPageRoute(
          builder: (_) => const LibraryView(),
          settings: settings,
        );
      case AppRoutes.search:
        return MaterialPageRoute(
          builder: (_) => const SearchView(),
          settings: settings,
        );
      case AppRoutes.tags:
        return MaterialPageRoute(
          builder: (_) => const TagManagementView(),
          settings: settings,
        );
      case AppRoutes.settings:
        return MaterialPageRoute(
          builder: (_) => const SettingsView(),
          settings: settings,
        );
      case AppRoutes.songUnitEditor:
        final songUnitId = settings.arguments as String?;
        return MaterialPageRoute(
          builder: (_) => SongUnitEditor(songUnitId: songUnitId),
          settings: settings,
        );
      case AppRoutes.libraryLocations:
        return MaterialPageRoute(
          builder: (context) {
            final container = ProviderScope.containerOf(context);
            final settingsRepo = container.read(settingsRepositoryProvider);
            return FutureBuilder(
              future: settingsRepo.loadSettings(),
              builder: (context, snapshot) {
                final configMode = snapshot.data?.configMode;
                return LibraryLocationsSettingsPage(
                  libraryLocationManager: container.read(libraryLocationManagerProvider),
                  discoveryService: container.read(discoveryServiceProvider),
                  migrationService: container.read(configurationMigrationServiceProvider),
                  globalConfigMode: configMode ?? ConfigurationMode.centralized,
                  onLocationAdded: (location) async {
              // Refresh file watcher to include the new location
              try {
                final fileSystemWatcher = container.read(fileSystemWatcherProvider);
                await fileSystemWatcher.refreshWatchers();
              } catch (e) {
                // ignore
              }

              // Run audio discovery on the new location if auto-discover is enabled
              try {
                final sr = container.read(settingsRepositoryProvider);
                final settings = await sr.loadSettings();
                if (settings.autoDiscoverAudioFiles) {
                  final audioDiscovery = container.read(audioDiscoveryServiceProvider);
                  await audioDiscovery.discoverAudioFiles([location]);
                  // Refresh library view
                  final libraryVM = container.read(libraryViewModelProvider.notifier);
                  await libraryVM.refreshAudioEntries();
                }
              } catch (e) {
                // ignore
              }

              // Sync library to pick up any new song units
              try {
                final libraryVM = container.read(libraryViewModelProvider.notifier);
                await libraryVM.syncLibrary();
                await libraryVM.loadAndSync();
              } catch (e) {
                // ignore
              }
            },
                );
              },
            );
          },
          settings: settings,
        );
      case AppRoutes.onlineProviders:
        return MaterialPageRoute(
          builder: (_) => const OnlineProvidersSettingsPage(),
          settings: settings,
        );
      case AppRoutes.audioEntriesDebug:
        return MaterialPageRoute(
          builder: (_) => const AudioEntriesDebugView(),
          settings: settings,
        );
      case AppRoutes.roomSettings:
        return MaterialPageRoute(
          builder: (_) => const RoomSettingsView(),
          settings: settings,
        );
      case AppRoutes.roomJoin:
        return MaterialPageRoute(
          builder: (_) => const RoomJoinView(),
          settings: settings,
        );
      case AppRoutes.roomParticipants:
        return MaterialPageRoute(
          builder: (_) => const ParticipantListView(),
          settings: settings,
        );
      default:
        return MaterialPageRoute(
          builder: (_) => Scaffold(
            body: Center(child: Text('Route not found: ${settings.name}')),
          ),
          settings: settings,
        );
    }
  }
}
