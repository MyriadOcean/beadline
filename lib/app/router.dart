import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import '../settings/video_cache_management_page.dart';
import '../sharing/participant_list_view.dart';
import '../sharing/room_join_view.dart';
import '../sharing/room_settings_view.dart';
import '../tags/tag_management_view.dart';
import '../views/home_page.dart';
import 'providers.dart';
import '../models/song_unit.dart';
import '../player/export_video_page.dart';

/// Create the app router with all route definitions.
GoRouter createAppRouter(ProviderContainer container) {
  final coordinator = container.read(appBackCoordinatorProvider);

  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => const HomePage(),
        // Intercepts system back when the Navigator can't pop (root level).
        // GoRouterDelegate.popRoute() calls maybePop() first; only when that
        // returns false (nothing to pop) does it fall through to onExit.
        // Nested routes are popped by maybePop() before onExit is ever checked.
        //
        // Return false → popRoute() returns true → back consumed, app stays.
        // Return true  → popRoute() returns false → system closes the app.
        onExit: (context, state) async {
          // 1. Let the root page handle internal navigation (fullscreen, tab
          //    history).  Returns true when the back press was consumed.
          if (await coordinator.handleRootBack()) return false;

          // 2. Nowhere left to go back to.  Background on mobile (audio
          //    service keeps playing); on desktop just consume (never close).
          if (Platform.isAndroid || Platform.isIOS) {
            unawaited(SystemNavigator.pop());
          }
          return false;
        },
      ),
      GoRoute(path: '/library', builder: (_, _) => const LibraryView()),
      GoRoute(path: '/search', builder: (_, _) => const SearchView()),
      GoRoute(path: '/tags', builder: (_, _) => const TagManagementView()),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsView()),
      GoRoute(
        path: VideoCacheManagementPage.route,
        builder: (_, _) => const VideoCacheManagementPage(),
      ),
      GoRoute(
        path: ExportVideoPage.route,
        builder: (_, state) => ExportVideoPage(unit: state.extra as SongUnit?),
      ),
      GoRoute(
        path: '/song-unit-editor',
        builder: (_, state) =>
            SongUnitEditor(songUnitId: state.extra as String?),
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
                libraryLocationManager: container.read(
                  libraryLocationManagerProvider,
                ),
                discoveryService: container.read(discoveryServiceProvider),
                migrationService: container.read(
                  configurationMigrationServiceProvider,
                ),
                globalConfigMode: configMode ?? ConfigurationMode.centralized,
                onLocationAdded: (location) async {
                  try {
                    final fsw = container.read(fileSystemWatcherProvider);
                    await fsw.refreshWatchers();
                  } catch (_) {}

                  try {
                    final sr = container.read(settingsRepositoryProvider);
                    final settings = await sr.loadSettings();
                    if (settings.autoDiscoverAudioFiles) {
                      final ads = container.read(audioDiscoveryServiceProvider);
                      await ads.discoverAudioFiles([location]);
                      final libraryVM = container.read(
                        libraryViewModelProvider.notifier,
                      );
                      await libraryVM.refreshAudioEntries();
                    }
                  } catch (_) {}

                  try {
                    final libraryVM = container.read(
                      libraryViewModelProvider.notifier,
                    );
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
      GoRoute(path: '/room-join', builder: (_, _) => const RoomJoinView()),
      GoRoute(
        path: '/room-participants',
        builder: (_, _) => const ParticipantListView(),
      ),
    ],
  );
}
