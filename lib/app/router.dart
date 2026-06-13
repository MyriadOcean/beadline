import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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

/// Create the app router with all route definitions.
GoRouter createAppRouter(ProviderContainer container) {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const HomePage(),
      ),
      GoRoute(
        path: '/library',
        builder: (_, _) => const LibraryView(),
      ),
      GoRoute(
        path: '/search',
        builder: (_, _) => const SearchView(),
      ),
      GoRoute(
        path: '/tags',
        builder: (_, _) => const TagManagementView(),
      ),
      GoRoute(
        path: '/settings',
        builder: (_, _) => const SettingsView(),
      ),
      GoRoute(
        path: '/song-unit-editor',
        builder: (_, state) => SongUnitEditor(
          songUnitId: state.extra as String?,
        ),
      ),
      GoRoute(
        path: '/library-locations',
        builder: (_, _) {
          final settingsRepo = container.read(settingsRepositoryProvider);
          return FutureBuilder(
            future: settingsRepo.loadSettings(),
            builder: (context, snapshot) {
              final configMode = snapshot.data?.configMode;
              return LibraryLocationsSettingsPage(
                libraryLocationManager:
                    container.read(libraryLocationManagerProvider),
                discoveryService: container.read(discoveryServiceProvider),
                migrationService:
                    container.read(configurationMigrationServiceProvider),
                globalConfigMode:
                    configMode ?? ConfigurationMode.centralized,
                onLocationAdded: (location) async {
                  try {
                    final fsw = container.read(fileSystemWatcherProvider);
                    await fsw.refreshWatchers();
                  } catch (_) {}

                  try {
                    final sr = container.read(settingsRepositoryProvider);
                    final settings = await sr.loadSettings();
                    if (settings.autoDiscoverAudioFiles) {
                      final ads =
                          container.read(audioDiscoveryServiceProvider);
                      await ads.discoverAudioFiles([location]);
                      final libraryVM =
                          container.read(libraryViewModelProvider.notifier);
                      await libraryVM.refreshAudioEntries();
                    }
                  } catch (_) {}

                  try {
                    final libraryVM =
                        container.read(libraryViewModelProvider.notifier);
                    await libraryVM.syncLibrary();
                    await libraryVM.loadAndSync();
                  } catch (_) {}
                },
              );
            },
          );
        },
      ),
      GoRoute(
        path: '/online-providers',
        builder: (_, _) => const OnlineProvidersSettingsPage(),
      ),
      GoRoute(
        path: '/audio-entries-debug',
        builder: (_, _) => const AudioEntriesDebugView(),
      ),
      GoRoute(
        path: '/room-settings',
        builder: (_, _) => const RoomSettingsView(),
      ),
      GoRoute(
        path: '/room-join',
        builder: (_, _) => const RoomJoinView(),
      ),
      GoRoute(
        path: '/room-participants',
        builder: (_, _) => const ParticipantListView(),
      ),
    ],
  );
}
