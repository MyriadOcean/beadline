import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../models/configuration_mode.dart';
import '../models/library_item.dart';
import '../models/library_location.dart';
import '../models/song_unit.dart';
import '../models/source_collection.dart';
import '../models/source_origin.dart';
import '../tags/tag_repository.dart';
import 'audio_discovery_service.dart';
import 'configuration_migration_service.dart';
import 'discovery_service.dart';
import 'file_system_watcher.dart';
import 'import_export_service.dart';
import 'library_location_manager.dart';
import 'library_repository.dart';
import 'library_view_model.dart' show LibraryState, OperationProgress, PromoteResult;
import 'source_auto_matcher.dart';

mixin LibraryCrudMixin on Notifier<LibraryState> {
  LibraryRepository get libraryRepository;
  ImportExportService? get importExportService;
  ConfigurationMigrationService? get migrationService;
  DiscoveryService? get discoveryService;
  TagRepository? get tagRepository;
  LibraryLocationManager get locationManager;
  AudioDiscoveryService get audioDiscoveryService;

  // Abstract declarations for cross-mixin calls
  Future<void> handleFileCreatedOrModified(FileChangeEvent event);
  Future<void> handleFileDeleted(FileChangeEvent event);

  /// Build library items from song units list
  List<LibraryItem> buildLibraryItems(List<SongUnit> units) {
    final items = <LibraryItem>[
      ...units.map(LibraryItem.new),
    ]..sort((a, b) => b.sortDate.compareTo(a.sortDate));
    return items;
  }

  void updateProgress(int current, int total, String message) {
    state = state.copyWith(
      operationProgress: OperationProgress(
        current: current,
        total: total,
        message: message,
      ),
    );
  }

  /// Clear any error state
  void clearError() {
    state = state.copyWith(error: null);
  }

  /// Load all Song Units from the library
  Future<void> loadLibrary() async {
    try {
      state = state.copyWith(isLoading: true, error: null);
      final units = await libraryRepository.getAllSongUnits();
      state = state.copyWith(
        songUnits: units,
        libraryItems: buildLibraryItems(units),
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  /// Add a new Song Unit to the library
  Future<void> addSongUnit(SongUnit songUnit) async {
    try {
      state = state.copyWith(error: null);
      await libraryRepository.addSongUnit(songUnit);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Add a new Song Unit to the library and create its configuration file
  Future<bool> addSongUnitWithConfig({
    required SongUnit songUnit,
    required ConfigurationMode configMode,
    required List<LibraryLocation> libraryLocations,
  }) async {
    try {
      state = state.copyWith(error: null);
      await libraryRepository.addSongUnit(songUnit);
      await cleanupTemporaryEntriesForSongUnit(songUnit);
      if (migrationService != null) {
        await migrationService!.createEntryPointFile(
          songUnit: songUnit,
          mode: configMode,
          libraryLocations: libraryLocations,
        );
      }
      await refreshAudioEntries();
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Update an existing Song Unit
  Future<void> updateSongUnit(SongUnit songUnit) async {
    try {
      state = state.copyWith(error: null);
      await libraryRepository.updateSongUnit(songUnit);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Update an existing Song Unit and its configuration file
  Future<bool> updateSongUnitWithConfig({
    required SongUnit songUnit,
    required ConfigurationMode configMode,
    required List<LibraryLocation> libraryLocations,
  }) async {
    try {
      state = state.copyWith(error: null);
      final oldSongUnit = await libraryRepository.getSongUnit(songUnit.id);
      await libraryRepository.updateSongUnit(songUnit);
      if (oldSongUnit != null) {
        await handleRemovedSources(oldSongUnit, songUnit);
      }
      await cleanupTemporaryEntriesForSongUnit(songUnit);
      await refreshAudioEntries();
      if (migrationService != null) {
        final existingPath = await migrationService!.findEntryPointFile(
          songUnit: songUnit,
          currentMode: configMode,
          libraryLocations: libraryLocations,
        );
        if (existingPath != null) {
          final existingDir = p.dirname(existingPath);
          await migrationService!.deleteEntryPointFile(
            songUnit: songUnit,
            currentMode: configMode,
            libraryLocations: libraryLocations,
          );
          await migrationService!.createEntryPointFileAt(
            songUnit: songUnit,
            directory: existingDir,
            libraryLocations: libraryLocations,
          );
        } else {
          await migrationService!.createEntryPointFile(
            songUnit: songUnit,
            mode: configMode,
            libraryLocations: libraryLocations,
          );
        }
      }
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Handle sources that were removed from a song unit
  Future<void> handleRemovedSources(
    SongUnit oldSongUnit,
    SongUnit newSongUnit,
  ) async {
    final oldPaths = <String>{};
    for (final source in oldSongUnit.sources.getAllSources()) {
      if (source.origin is LocalFileOrigin) {
        oldPaths.add((source.origin as LocalFileOrigin).path);
      }
    }
    final newPaths = <String>{};
    for (final source in newSongUnit.sources.getAllSources()) {
      if (source.origin is LocalFileOrigin) {
        newPaths.add((source.origin as LocalFileOrigin).path);
      }
    }
    final removedPaths = oldPaths.difference(newPaths);
    if (removedPaths.isEmpty) return;
    debugPrint(
      'LibraryNotifier: ${removedPaths.length} sources removed from song unit',
    );
    for (final path in removedPaths) {
      final isStillUsed = await isPathUsedInOtherSongUnits(
        path,
        newSongUnit.id,
      );
      if (!isStillUsed) {
        debugPrint(
          'LibraryNotifier: File $path no longer used, attempting to re-discover',
        );
        await rediscoverFile(path, oldSongUnit.libraryLocationId);
      }
    }
  }

  /// Check if a file path is used in any song unit except the specified one
  Future<bool> isPathUsedInOtherSongUnits(
    String filePath,
    String excludeSongUnitId,
  ) async {
    final allSongUnits = await libraryRepository.getAllSongUnits();
    final absoluteFilePath = p.absolute(filePath);
    final normalizedFilePath = p.normalize(absoluteFilePath);
    final fileName = p.basename(filePath);
    final fileDir = p.dirname(absoluteFilePath);
    for (final unit in allSongUnits) {
      if (unit.id == excludeSongUnitId) continue;
      for (final source in unit.sources.getAllSources()) {
        if (source.origin is LocalFileOrigin) {
          final sourcePath = (source.origin as LocalFileOrigin).path;
          if (sourcePath == filePath) {
            debugPrint(
              'LibraryNotifier: File $fileName still used in song unit: ${unit.metadata.title} (direct match)',
            );
            return true;
          }
          final absoluteSourcePath = p.isAbsolute(sourcePath)
              ? sourcePath
              : p.join(fileDir, sourcePath);
          final normalizedSourcePath = p.normalize(absoluteSourcePath);
          if (normalizedSourcePath == normalizedFilePath) {
            debugPrint(
              'LibraryNotifier: File $fileName still used in song unit: ${unit.metadata.title} (absolute match)',
            );
            return true;
          }
          if (p.basename(sourcePath) == fileName &&
              p.dirname(normalizedSourcePath) == fileDir) {
            debugPrint(
              'LibraryNotifier: File $fileName still used in song unit: ${unit.metadata.title} (filename+dir match)',
            );
            return true;
          }
        }
      }
    }
    return false;
  }

  /// Remove temporary song units whose originalFilePath matches any local
  /// file source in the given song unit.
  Future<void> cleanupTemporaryEntriesForSongUnit(SongUnit songUnit) async {
    for (final source in songUnit.sources.getAllSources()) {
      if (source.origin is LocalFileOrigin) {
        final path = (source.origin as LocalFileOrigin).path;
        try {
          await libraryRepository.deleteTemporarySongUnitByPath(path);
        } catch (e) {
          debugPrint(
            'LibraryNotifier: Failed to remove temp entry for $path: $e',
          );
        }
      }
    }
  }

  /// After a sync operation, remove temporary song units whose
  /// originalFilePath is now referenced by a non-temporary song unit.
  Future<void> cleanupTemporaryEntriesAfterSync() async {
    await cleanupTemporaryEntries();
  }

  /// Remove temporary song units whose originalFilePath is referenced
  /// by a non-temporary song unit.
  Future<void> cleanupTemporaryEntries() async {
    try {
      final tempUnits = await libraryRepository.getTemporarySongUnits();
      if (tempUnits.isEmpty) return;
      final units = await libraryRepository.getAllSongUnits();
      final referencedPaths = <String>{};
      final referencedBasenameDir = <String>{};
      for (final unit in units) {
        if (unit.isTemporary) continue;
        for (final source in unit.sources.getAllSources()) {
          if (source.origin is LocalFileOrigin) {
            final sourcePath = (source.origin as LocalFileOrigin).path;
            referencedPaths.add(
              p.normalize(p.absolute(sourcePath)),
            );
            final absPath = p.absolute(sourcePath);
            final key =
                '${p.normalize(p.dirname(absPath))}/${p.basename(sourcePath)}';
            referencedBasenameDir.add(key);
          }
        }
      }
      var removed = 0;
      for (final temp in tempUnits) {
        final filePath = temp.originalFilePath;
        if (filePath == null) continue;
        final normalized = p.normalize(p.absolute(filePath));
        if (referencedPaths.contains(normalized)) {
          await libraryRepository.deleteTemporarySongUnitByPath(filePath);
          removed++;
          continue;
        }
        final key =
            '${p.normalize(p.dirname(p.absolute(filePath)))}/${p.basename(filePath)}';
        if (referencedBasenameDir.contains(key)) {
          await libraryRepository.deleteTemporarySongUnitByPath(filePath);
          removed++;
          continue;
        }
      }
      if (removed > 0) {
        debugPrint(
          'LibraryNotifier: Removed $removed temporary entries after sync',
        );
        final refreshedUnits = await libraryRepository.getAllSongUnits();
        state = state.copyWith(
          songUnits: refreshedUnits,
          libraryItems: buildLibraryItems(refreshedUnits),
        );
      }
    } catch (e) {
      debugPrint('LibraryNotifier: Error cleaning up after sync: $e');
    }
  }

  /// Re-discover a file as a temporary Song Unit after it was removed from a song unit
  Future<void> rediscoverFile(
    String filePath,
    String? libraryLocationId,
  ) async {
    try {
      final file = File(filePath);
      if (!file.existsSync()) {
        debugPrint('LibraryNotifier: File does not exist: $filePath');
        return;
      }
      if (await libraryRepository.hasTemporarySongUnitForPath(filePath)) {
        debugPrint(
          'LibraryNotifier: Temporary song unit already exists for: $filePath',
        );
        return;
      }
      if (libraryLocationId == null) {
        debugPrint('LibraryNotifier: No library location ID for: $filePath');
        return;
      }
      try {
        final success = await processAudioFile(
          filePath,
          libraryLocationId,
        );
        if (success) {
          debugPrint(
            'LibraryNotifier: Successfully re-discovered file: $filePath',
          );
        } else {
          debugPrint(
            'LibraryNotifier: Failed to re-discover file: $filePath',
          );
        }
      } catch (e) {
        debugPrint(
          'LibraryNotifier: Error calling audio discovery service: $e',
        );
      }
    } catch (e) {
      debugPrint(
        'LibraryNotifier: Error re-discovering file $filePath: $e',
      );
    }
  }

  /// Abstract: process an audio file for discovery
  Future<bool> processAudioFile(String filePath, String libraryLocationId);

  /// Delete a Song Unit from the library
  Future<void> deleteSongUnit(String id) async {
    try {
      state = state.copyWith(error: null);
      await libraryRepository.deleteSongUnit(id);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Delete a Song Unit from the library with option to delete configuration file
  Future<bool> deleteSongUnitWithConfig({
    required String id,
    required bool deleteConfigFile,
    ConfigurationMode? currentMode,
    List<LibraryLocation>? libraryLocations,
  }) async {
    try {
      state = state.copyWith(error: null);
      SongUnit? songUnit;
      if (deleteConfigFile && migrationService != null) {
        songUnit = await libraryRepository.getSongUnit(id);
      }
      await libraryRepository.deleteSongUnit(id);
      if (deleteConfigFile &&
          songUnit != null &&
          migrationService != null &&
          currentMode != null &&
          libraryLocations != null) {
        await migrationService!.deleteEntryPointFile(
          songUnit: songUnit,
          currentMode: currentMode,
          libraryLocations: libraryLocations,
        );
      }
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Get a Song Unit by ID
  Future<SongUnit?> getSongUnit(String id) async {
    try {
      state = state.copyWith(error: null);
      return await libraryRepository.getSongUnit(id);
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return null;
    }
  }

  /// Get all Song Units
  Future<List<SongUnit>> getAllSongUnits() async {
    return libraryRepository.getAllSongUnits();
  }

  /// Get all temporary Song Units
  Future<List<SongUnit>> getTemporarySongUnits() async {
    return libraryRepository.getTemporarySongUnits();
  }

  /// Delete all temporary Song Units
  Future<void> deleteAllTemporarySongUnits() async {
    try {
      await libraryRepository.deleteAllTemporarySongUnits();
    } catch (e) {
      debugPrint('LibraryNotifier: Error deleting temp entries: $e');
    }
  }

  /// Promote a temporary Song Unit to a full one with auto-discovery.
  Future<PromoteResult> promoteTemporary(
    SongUnit tempSongUnit, {
    required ConfigurationMode configMode,
    required List<LibraryLocation> libraryLocations,
  }) async {
    final filePath = tempSongUnit.originalFilePath;
    DiscoveredSources? discovered;
    if (filePath != null) {
      final autoMatcher = SourceAutoMatcher();
      discovered = await autoMatcher.discoverAndCreateSources(filePath);
    }
    final promoted = tempSongUnit.copyWith(
      isTemporary: false,
      sources: discovered != null && discovered.hasAnySources
          ? SourceCollection(
              displaySources: [
                ...tempSongUnit.sources.displaySources,
                ...discovered.videoSources,
                ...discovered.imageSources,
              ],
              audioSources: [
                ...tempSongUnit.sources.audioSources,
                ...discovered.audioSources,
              ],
              accompanimentSources: [
                ...tempSongUnit.sources.accompanimentSources,
                ...discovered.accompanimentSources,
              ],
              hoverSources: [
                ...tempSongUnit.sources.hoverSources,
                ...discovered.lyricsSources,
              ],
            )
          : tempSongUnit.sources,
    );
    final success = await updateSongUnitWithConfig(
      songUnit: promoted,
      configMode: configMode,
      libraryLocations: libraryLocations,
    );
    return PromoteResult(
      promoted: promoted,
      success: success,
      discovered: discovered,
    );
  }

  /// Refresh library items (lightweight, no sync)
  Future<void> refreshAudioEntries() async {
    try {
      final units = await libraryRepository.getAllSongUnits();
      state = state.copyWith(
        songUnits: units,
        libraryItems: buildLibraryItems(units),
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Remove all song units and temporary entries associated with a library location.
  Future<void> removeLocationEntries(String libraryLocationId) async {
    try {
      state = state.copyWith(error: null);
      final locationUnits = await libraryRepository.getByLibraryLocation(
        libraryLocationId,
      );
      debugPrint(
        'LibraryNotifier.removeLocationEntries: Found ${locationUnits.length} entries for location $libraryLocationId',
      );
      var deleted = 0;
      var errors = 0;
      for (final unit in locationUnits) {
        try {
          debugPrint(
            'LibraryNotifier.removeLocationEntries: Deleting ${unit.metadata.title} (${unit.id}) isTemporary=${unit.isTemporary}',
          );
          await libraryRepository.deleteSongUnit(unit.id);
          deleted++;
        } catch (e) {
          debugPrint(
            'LibraryNotifier.removeLocationEntries: Failed to delete ${unit.id}: $e',
          );
          errors++;
        }
      }
      final updatedPathMap = Map<String, String>.from(state.pathToSongUnitId);
      updatedPathMap.removeWhere(
        (_, songUnitId) => locationUnits.any((u) => u.id == songUnitId),
      );
      final refreshedUnits = await libraryRepository.getAllSongUnits();
      state = state.copyWith(
        songUnits: refreshedUnits,
        libraryItems: buildLibraryItems(refreshedUnits),
        pathToSongUnitId: updatedPathMap,
      );
      debugPrint(
        'LibraryNotifier.removeLocationEntries: Deleted $deleted, errors $errors, ${refreshedUnits.length} entries remaining',
      );
    } catch (e, stackTrace) {
      debugPrint('LibraryNotifier.removeLocationEntries error: $e');
      debugPrint('LibraryNotifier.removeLocationEntries stack: $stackTrace');
      state = state.copyWith(error: e.toString());
    }
  }

  /// Load library and sync from library locations
  Future<void> loadAndSync() async {
    try {
      state = state.copyWith(isLoading: true, error: null);
      final units = await libraryRepository.getAllSongUnits();
      state = state.copyWith(
        songUnits: units,
        libraryItems: buildLibraryItems(units),
        isLoading: false,
      );
      if (!state.hasInitialSync && discoveryService != null) {
        state = state.copyWith(hasInitialSync: true);
        await syncFromLocations();
      }
    } catch (e) {
      state = state.copyWith(
        error: e.toString(),
        isLoading: false,
        isOperationInProgress: false,
        operationProgress: null,
      );
    }
  }

  /// Internal method to sync from library locations
  Future<void> syncFromLocations() async {
    try {
      state = state.copyWith(isOperationInProgress: true);
      debugPrint('LibraryNotifier.syncFromLocations: Starting sync...');
      final syncResult = await discoveryService!.syncAll(
        onProgress: updateProgress,
      );
      debugPrint('LibraryNotifier.syncFromLocations: $syncResult');
      final updatedPathMap = Map<String, String>.from(state.pathToSongUnitId);
      updatedPathMap.addAll(syncResult.pathToSongUnitId);
      final refreshedUnits = await libraryRepository.getAllSongUnits();
      await cleanupTemporaryEntriesAfterSync();
      state = state.copyWith(
        songUnits: refreshedUnits,
        libraryItems: buildLibraryItems(refreshedUnits),
        pathToSongUnitId: updatedPathMap,
      );
    } catch (e, stackTrace) {
      debugPrint('LibraryNotifier.syncFromLocations error: $e');
      debugPrint('LibraryNotifier.syncFromLocations stack: $stackTrace');
    } finally {
      state = state.copyWith(
        isOperationInProgress: false,
        operationProgress: null,
      );
    }
  }

  /// Sync library with entry point files from all library locations
  Future<SyncResult?> syncFromLibraryLocations() async {
    if (discoveryService == null) {
      state = state.copyWith(error: 'Discovery service not available');
      return null;
    }
    try {
      state = state.copyWith(isOperationInProgress: true, error: null);
      final result = await discoveryService!.syncAll(
        onProgress: updateProgress,
      );
      final refreshedUnits = await libraryRepository.getAllSongUnits();
      state = state.copyWith(
        songUnits: refreshedUnits,
        libraryItems: buildLibraryItems(refreshedUnits),
        isOperationInProgress: false,
        operationProgress: null,
      );
      return result;
    } catch (e) {
      state = state.copyWith(
        error: e.toString(),
        isOperationInProgress: false,
        operationProgress: null,
      );
      return null;
    }
  }

  /// Manually trigger a library sync
  Future<SyncResult?> syncLibrary() async {
    if (discoveryService == null) {
      state = state.copyWith(error: 'Discovery service not available');
      return null;
    }
    try {
      state = state.copyWith(isOperationInProgress: true, error: null);
      debugPrint('LibraryNotifier.syncLibrary: Starting full sync...');
      final syncResult = await discoveryService!.syncAll(
        onProgress: updateProgress,
      );
      debugPrint('LibraryNotifier.syncLibrary: $syncResult');
      final updatedPathMap = Map<String, String>.from(state.pathToSongUnitId);
      updatedPathMap.addAll(syncResult.pathToSongUnitId);
      final refreshedUnits = await libraryRepository.getAllSongUnits();
      await cleanupTemporaryEntriesAfterSync();
      state = state.copyWith(
        songUnits: refreshedUnits,
        libraryItems: buildLibraryItems(refreshedUnits),
        isOperationInProgress: false,
        operationProgress: null,
        pathToSongUnitId: updatedPathMap,
      );
      return syncResult;
    } catch (e, stackTrace) {
      debugPrint('LibraryNotifier.syncLibrary error: $e');
      debugPrint('LibraryNotifier.syncLibrary stack: $stackTrace');
      state = state.copyWith(
        error: e.toString(),
        isOperationInProgress: false,
        operationProgress: null,
      );
      return null;
    }
  }

  /// Refresh the library from the database
  Future<void> refresh() async {
    await loadLibrary();
  }
}
