import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import '../app/providers.dart';
import '../models/library_item.dart';
import '../models/library_location.dart';
import '../models/song_unit.dart';
import '../src/rust/api/evaluator_api.dart' as rust_evaluator;
import '../tags/tag_repository.dart';
import 'audio_discovery_service.dart';
import 'configuration_migration_service.dart';
import 'discovery_service.dart';
import 'entry_point_file_service.dart';
import 'file_system_watcher.dart';
import 'import_export_service.dart';
import 'library_crud_mixin.dart';
import 'library_discovery_mixin.dart';
import 'library_import_mixin.dart';
import 'library_location_manager.dart';
import 'library_repository.dart';
import 'source_auto_matcher.dart';

part 'library_view_model.freezed.dart';

/// Progress state for import/export operations
class OperationProgress {
  const OperationProgress({
    required this.current,
    required this.total,
    required this.message,
  });
  final int current;
  final int total;
  final String message;

  double get progress => total > 0 ? current / total : 0;
}

/// Result of promoting a temporary Song Unit
class PromoteResult {
  const PromoteResult({
    required this.promoted,
    required this.success,
    this.discovered,
  });
  final SongUnit promoted;
  final bool success;
  final DiscoveredSources? discovered;
}

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

@freezed
abstract class LibraryState with _$LibraryState {
  const factory LibraryState({
    @Default([]) List<SongUnit> songUnits,
    @Default([]) List<LibraryItem> libraryItems,
    @Default(false) bool isLoading,
    String? error,
    OperationProgress? operationProgress,
    @Default(false) bool isOperationInProgress,
    @Default(false) bool hasInitialSync,
    @Default({}) Map<String, String> pathToSongUnitId,
  }) = _LibraryState;

  const LibraryState._();

  List<SongUnit> get songUnitsList => songUnits;
  List<LibraryItem> get libraryItemsList => libraryItems;

  int get count => songUnits.length;
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class LibraryNotifier extends Notifier<LibraryState>
    with LibraryCrudMixin, LibraryImportMixin, LibraryDiscoveryMixin {
  // Not `late final`: Riverpod preserves the notifier instance across
  // rebuilds and re-runs `build()`, so `late final` fields assigned there
  // throw LateInitializationError on the second run (hot reload,
  // invalidate while listened) — same bug class as SettingsNotifier.
  @override
  late LibraryRepository libraryRepository;
  @override
  late ImportExportService? importExportService;
  @override
  late ConfigurationMigrationService? migrationService;
  @override
  late DiscoveryService? discoveryService;
  @override
  late FileSystemWatcher? fileSystemWatcher;
  @override
  late EntryPointFileService? entryPointFileService;
  @override
  late TagRepository? tagRepository;
  @override
  late LibraryLocationManager locationManager;
  @override
  late AudioDiscoveryService audioDiscoveryService;

  StreamSubscription<LibraryEvent>? eventSubscription;
  StreamSubscription<FileChangeEvent>? fileWatcherSubscription;

  @override
  LibraryState build() {
    libraryRepository = ref.watch(libraryRepositoryProvider);
    importExportService = ref.watch(importExportServiceProvider);
    migrationService = ref.watch(configurationMigrationServiceProvider);
    discoveryService = ref.watch(discoveryServiceProvider);
    fileSystemWatcher = ref.watch(fileSystemWatcherProvider);
    entryPointFileService = ref.watch(entryPointFileServiceProvider);
    tagRepository = ref.watch(tagRepositoryProvider);
    locationManager = ref.watch(libraryLocationManagerProvider);
    audioDiscoveryService = ref.watch(audioDiscoveryServiceProvider);

    eventSubscription = libraryRepository.events.listen(
      onLibraryEvent,
      onError: onLibraryError,
    );

    if (fileSystemWatcher != null) {
      fileWatcherSubscription = fileSystemWatcher!.events.listen(
        onFileChange,
        onError: (Object error) => debugPrint('File watcher error: $error'),
      );
    }

    ref.onDispose(() {
      eventSubscription?.cancel();
      fileWatcherSubscription?.cancel();
      fileSystemWatcher?.stopWatching();
    });

    return const LibraryState();
  }

  /// All Song Units in the library
  List<SongUnit> get songUnits => List.unmodifiable(state.songUnits);

  /// All library items (wrapping Song Units)
  List<LibraryItem> get libraryItems => List.unmodifiable(state.libraryItems);

  /// Whether the library is loading
  bool get isLoading => state.isLoading;

  /// Error message if any
  String? get error => state.error;

  /// Number of Song Units in the library
  int get count => state.songUnits.length;

  /// Current operation progress (for import/export)
  OperationProgress? get operationProgress => state.operationProgress;

  /// Whether an import/export operation is in progress
  bool get isOperationInProgress => state.isOperationInProgress;

  void onLibraryEvent(LibraryEvent event) {
    switch (event) {
      case SongUnitAdded(songUnit: final songUnit):
        final updatedUnits = [...state.songUnits, songUnit];
        state = state.copyWith(
          songUnits: updatedUnits,
          libraryItems: buildLibraryItems(updatedUnits),
        );
      case SongUnitUpdated(songUnit: final songUnit):
        final index = state.songUnits.indexWhere((s) => s.id == songUnit.id);
        if (index != -1) {
          final updatedUnits = [
            ...state.songUnits.sublist(0, index),
            songUnit,
            ...state.songUnits.sublist(index + 1),
          ];
          state = state.copyWith(
            songUnits: updatedUnits,
            libraryItems: buildLibraryItems(updatedUnits),
          );
        }
      case SongUnitDeleted(songUnitId: final id):
        final updatedUnits = state.songUnits.where((s) => s.id != id).toList();
        state = state.copyWith(
          songUnits: updatedUnits,
          libraryItems: buildLibraryItems(updatedUnits),
        );
      case SongUnitMoved(songUnit: final songUnit):
        final index = state.songUnits.indexWhere((s) => s.id == songUnit.id);
        if (index != -1) {
          final updatedUnits = [
            ...state.songUnits.sublist(0, index),
            songUnit,
            ...state.songUnits.sublist(index + 1),
          ];
          state = state.copyWith(
            songUnits: updatedUnits,
            libraryItems: buildLibraryItems(updatedUnits),
          );
        }
    }
  }

  void onLibraryError(Object error) {
    state = state.copyWith(error: error.toString());
  }

  // ---------------------------------------------------------------------------
  // Search (Rust FFI)
  // ---------------------------------------------------------------------------

  /// Search song units using the Rust query evaluator.
  Future<Set<String>?> searchSongUnits(String queryText) async {
    try {
      final matchingIds = await rust_evaluator.searchSongUnits(
        queryText: queryText,
        nameAutoSearch: true,
      );
      return matchingIds.toSet();
    } catch (_) {
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Library locations
  // ---------------------------------------------------------------------------

  /// Load library locations from the location manager.
  Future<Map<String, LibraryLocation>> loadLibraryLocations() async {
    try {
      final locations = await locationManager.getLocations();
      final remoteLocations = await locationManager.getRemoteLocations();

      final result = <String, LibraryLocation>{};
      for (final loc in locations) {
        result[loc.id] = loc;
      }
      for (final remote in remoteLocations) {
        result['remote:${remote.id}'] = LibraryLocation(
          id: 'remote:${remote.id}',
          name: remote.name,
          rootPath: remote.beadlineUrl.toUrlString(),
          addedAt: DateTime.now(),
        );
      }
      return result;
    } catch (e) {
      return {};
    }
  }
}

final libraryViewModelProvider =
    NotifierProvider<LibraryNotifier, LibraryState>(LibraryNotifier.new);
