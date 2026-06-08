import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/providers.dart';
import '../models/configuration_mode.dart';
import '../models/library_item.dart';
import '../models/library_location.dart';
import '../models/song_unit.dart';
import '../models/source_collection.dart';
import '../models/source_origin.dart';
import '../models/tag_extensions.dart';
import '../repositories/library_repository.dart';
import '../repositories/tag_repository.dart';
import '../services/audio_discovery_service.dart';
import '../services/configuration_migration_service.dart';
import '../services/discovery_service.dart';
import '../services/entry_point_file_service.dart';
import '../services/file_system_watcher.dart';
import '../services/import_export_service.dart';
import '../services/library_location_manager.dart';
import '../services/source_auto_matcher.dart';
import '../src/rust/api/evaluator_api.dart' as rust_evaluator;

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

class LibraryState {
  const LibraryState({
    this.songUnits = const [],
    this.libraryItems = const [],
    this.isLoading = false,
    this.error,
    this.operationProgress,
    this.isOperationInProgress = false,
    this.hasInitialSync = false,
    this.pathToSongUnitId = const {},
  });

  final List<SongUnit> songUnits;
  final List<LibraryItem> libraryItems;
  final bool isLoading;
  final String? error;
  final OperationProgress? operationProgress;
  final bool isOperationInProgress;
  final bool hasInitialSync;
  final Map<String, String> pathToSongUnitId;

  LibraryState copyWith({
    List<SongUnit>? songUnits,
    List<LibraryItem>? libraryItems,
    bool? isLoading,
    String? error,
    OperationProgress? operationProgress,
    bool? isOperationInProgress,
    bool? hasInitialSync,
    Map<String, String>? pathToSongUnitId,
    bool clearError = false,
    bool clearProgress = false,
  }) {
    return LibraryState(
      songUnits: songUnits ?? this.songUnits,
      libraryItems: libraryItems ?? this.libraryItems,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      operationProgress:
          clearProgress ? null : (operationProgress ?? this.operationProgress),
      isOperationInProgress:
          isOperationInProgress ?? this.isOperationInProgress,
      hasInitialSync: hasInitialSync ?? this.hasInitialSync,
      pathToSongUnitId: pathToSongUnitId ?? this.pathToSongUnitId,
    );
  }

  List<SongUnit> get songUnitsList => songUnits;
  List<LibraryItem> get libraryItemsList => libraryItems;

  int get count => songUnits.length;
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class LibraryNotifier extends Notifier<LibraryState> {
  late final LibraryRepository _libraryRepository;
  late final ImportExportService? _importExportService;
  late final ConfigurationMigrationService? _migrationService;
  late final DiscoveryService? _discoveryService;
  late final FileSystemWatcher? _fileSystemWatcher;
  late final EntryPointFileService? _entryPointFileService;
  late final TagRepository? _tagRepository;
  late final LibraryLocationManager _locationManager;
  late final AudioDiscoveryService _audioDiscoveryService;

  StreamSubscription<LibraryEvent>? _eventSubscription;
  StreamSubscription<FileChangeEvent>? _fileWatcherSubscription;

  @override
  LibraryState build() {
    _libraryRepository = ref.watch(libraryRepositoryProvider);
    _importExportService = ref.watch(importExportServiceProvider);
    _migrationService = ref.watch(configurationMigrationServiceProvider);
    _discoveryService = ref.watch(discoveryServiceProvider);
    _fileSystemWatcher = ref.watch(fileSystemWatcherProvider);
    _entryPointFileService = ref.watch(entryPointFileServiceProvider);
    _tagRepository = ref.watch(tagRepositoryProvider);
    _locationManager = ref.watch(libraryLocationManagerProvider);
    _audioDiscoveryService = ref.watch(audioDiscoveryServiceProvider);

    _eventSubscription = _libraryRepository.events.listen(
      _onLibraryEvent,
      onError: _onLibraryError,
    );

    if (_fileSystemWatcher != null) {
      _fileWatcherSubscription = _fileSystemWatcher.events.listen(
        _onFileChange,
        onError: (error) => debugPrint('File watcher error: $error'),
      );
    }

    ref.onDispose(() {
      _eventSubscription?.cancel();
      _fileWatcherSubscription?.cancel();
      _fileSystemWatcher?.stopWatching();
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

  /// Handle file system change events
  Future<void> _onFileChange(FileChangeEvent event) async {
    debugPrint('LibraryNotifier.FileChange: ${event.type} - ${event.path}');

    final extension = p.extension(event.path).toLowerCase();
    final fileName = p.basename(event.path);
    final isEntryPointFile = extension == '.json' &&
        (fileName.startsWith('beadline-') ||
            fileName.startsWith('.beadline-'));

    if (!isEntryPointFile) {
      return;
    }

    try {
      switch (event.type) {
        case FileChangeType.created:
        case FileChangeType.modified:
          await _handleFileCreatedOrModified(event);
        case FileChangeType.deleted:
          await _handleFileDeleted(event);
      }
    } catch (e) {
      debugPrint('Error handling file change: $e');
    }
  }

  /// Create a tag name resolver for importing tags from entry point files.
  TagNameToIdResolver? _createTagNameResolver() {
    final repo = _tagRepository;
    if (repo == null) return null;
    return (String tagName) async {
      if (BuiltInTags.all.contains(tagName)) return null;
      final existing = await repo.getTagByName(tagName);
      if (existing != null) {
        if (existing.isCollection) return null;
        return existing.id;
      }
      try {
        final created = await repo.createTag(tagName);
        return created.id;
      } catch (_) {
        return null;
      }
    };
  }

  /// Handle file created or modified events
  Future<void> _handleFileCreatedOrModified(FileChangeEvent event) async {
    if (_entryPointFileService == null || _discoveryService == null) return;

    try {
      try {
        final locations = await _locationManager.getLocations();
        _entryPointFileService.updateLocations(locations);
      } catch (e) {
        debugPrint('LibraryNotifier: Failed to update PathResolver locations: $e');
      }

      final entryPoint = await _entryPointFileService.readEntryPoint(
        event.path,
      );

      final existing = await _libraryRepository.getSongUnit(
        entryPoint.songUnitId,
      );

      final updatedPathMap = Map<String, String>.from(state.pathToSongUnitId);
      updatedPathMap[event.path] = entryPoint.songUnitId;

      final tagResolver = _createTagNameResolver();

      if (existing == null) {
        var songUnit = await _entryPointFileService.toSongUnit(
          entryPoint,
          event.path,
          tagNameResolver: tagResolver,
        );
        if (event.libraryLocationId != null) {
          songUnit = songUnit.copyWith(
            libraryLocationId: event.libraryLocationId,
          );
        }
        await _libraryRepository.addSongUnit(songUnit);
        debugPrint('Imported new song unit: ${songUnit.metadata.title}');
      } else {
        var updated = await _entryPointFileService.toSongUnit(
          entryPoint,
          event.path,
          tagNameResolver: tagResolver,
        );
        if (event.libraryLocationId != null) {
          updated = updated.copyWith(
            libraryLocationId: event.libraryLocationId,
          );
        }

        if (_songUnitContentChanged(existing, updated)) {
          await _libraryRepository.updateSongUnit(updated);
          debugPrint('Updated song unit: ${updated.metadata.title}');
        }
      }

      state = state.copyWith(pathToSongUnitId: updatedPathMap);
    } catch (e) {
      debugPrint('Error processing entry point file ${event.path}: $e');
    }
  }

  /// Handle file deleted events
  Future<void> _handleFileDeleted(FileChangeEvent event) async {
    debugPrint('Entry point file deleted: ${event.path}');

    final pathMap = Map<String, String>.from(state.pathToSongUnitId);
    final songUnitId = pathMap.remove(event.path);

    if (songUnitId != null) {
      try {
        await _libraryRepository.deleteSongUnit(songUnitId);
        debugPrint('Deleted song unit: $songUnitId');
      } catch (e) {
        debugPrint('Error deleting song unit $songUnitId: $e');
      }
    } else {
      debugPrint('No song unit ID found for deleted file: ${event.path}');
    }

    state = state.copyWith(pathToSongUnitId: pathMap);
  }

  /// Check if song unit content has changed (excluding timestamps)
  bool _songUnitContentChanged(SongUnit existing, SongUnit updated) {
    return existing.metadata != updated.metadata ||
        existing.sources != updated.sources ||
        existing.preferences != updated.preferences ||
        !_listEquals(existing.tagIds, updated.tagIds);
  }

  /// Compare two lists for equality
  bool _listEquals<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void _onLibraryEvent(LibraryEvent event) {
    switch (event) {
      case SongUnitAdded(songUnit: final songUnit):
        final updatedUnits = [...state.songUnits, songUnit];
        state = state.copyWith(
          songUnits: updatedUnits,
          libraryItems: _buildLibraryItems(updatedUnits),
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
            libraryItems: _buildLibraryItems(updatedUnits),
          );
        }
      case SongUnitDeleted(songUnitId: final id):
        final updatedUnits = state.songUnits.where((s) => s.id != id).toList();
        state = state.copyWith(
          songUnits: updatedUnits,
          libraryItems: _buildLibraryItems(updatedUnits),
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
            libraryItems: _buildLibraryItems(updatedUnits),
          );
        }
    }
  }

  void _onLibraryError(Object error) {
    state = state.copyWith(error: error.toString());
  }

  /// Build library items from song units list
  List<LibraryItem> _buildLibraryItems(List<SongUnit> units) {
    final items = <LibraryItem>[
      ...units.map(LibraryItem.new),
    ]..sort((a, b) => b.sortDate.compareTo(a.sortDate));
    return items;
  }

  /// Load all Song Units from the library
  Future<void> loadLibrary() async {
    try {
      state = state.copyWith(isLoading: true, clearError: true);

      final units = await _libraryRepository.getAllSongUnits();

      state = state.copyWith(
        songUnits: units,
        libraryItems: _buildLibraryItems(units),
        isLoading: false,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  /// Add a new Song Unit to the library
  Future<void> addSongUnit(SongUnit songUnit) async {
    try {
      state = state.copyWith(clearError: true);
      await _libraryRepository.addSongUnit(songUnit);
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
      state = state.copyWith(clearError: true);

      await _libraryRepository.addSongUnit(songUnit);

      await _cleanupTemporaryEntriesForSongUnit(songUnit);

      if (_migrationService != null) {
        await _migrationService.createEntryPointFile(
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
      state = state.copyWith(clearError: true);
      await _libraryRepository.updateSongUnit(songUnit);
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
      state = state.copyWith(clearError: true);

      final oldSongUnit = await _libraryRepository.getSongUnit(songUnit.id);

      await _libraryRepository.updateSongUnit(songUnit);

      if (oldSongUnit != null) {
        await _handleRemovedSources(oldSongUnit, songUnit);
      }

      await _cleanupTemporaryEntriesForSongUnit(songUnit);

      await refreshAudioEntries();

      if (_migrationService != null) {
        final existingPath = await _migrationService.findEntryPointFile(
          songUnit: songUnit,
          currentMode: configMode,
          libraryLocations: libraryLocations,
        );

        if (existingPath != null) {
          final existingDir = p.dirname(existingPath);
          await _migrationService.deleteEntryPointFile(
            songUnit: songUnit,
            currentMode: configMode,
            libraryLocations: libraryLocations,
          );
          await _migrationService.createEntryPointFileAt(
            songUnit: songUnit,
            directory: existingDir,
            libraryLocations: libraryLocations,
          );
        } else {
          await _migrationService.createEntryPointFile(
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

  /// Remove temporary song units whose originalFilePath matches any local
  /// file source in the given song unit.
  Future<void> _cleanupTemporaryEntriesForSongUnit(SongUnit songUnit) async {
    for (final source in songUnit.sources.getAllSources()) {
      if (source.origin is LocalFileOrigin) {
        final path = (source.origin as LocalFileOrigin).path;
        try {
          await _libraryRepository.deleteTemporarySongUnitByPath(path);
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
  Future<void> _cleanupTemporaryEntriesAfterSync() async {
    await cleanupTemporaryEntries();
  }

  /// Remove temporary song units whose originalFilePath is referenced
  /// by a non-temporary song unit.
  Future<void> cleanupTemporaryEntries() async {
    try {
      final tempUnits = await _libraryRepository.getTemporarySongUnits();
      if (tempUnits.isEmpty) return;

      final units = await _libraryRepository.getAllSongUnits();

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
          await _libraryRepository.deleteTemporarySongUnitByPath(filePath);
          removed++;
          continue;
        }

        final key =
            '${p.normalize(p.dirname(p.absolute(filePath)))}/${p.basename(filePath)}';
        if (referencedBasenameDir.contains(key)) {
          await _libraryRepository.deleteTemporarySongUnitByPath(filePath);
          removed++;
          continue;
        }
      }

      if (removed > 0) {
        debugPrint(
          'LibraryNotifier: Removed $removed temporary entries after sync',
        );
        final refreshedUnits = await _libraryRepository.getAllSongUnits();
        state = state.copyWith(
          songUnits: refreshedUnits,
          libraryItems: _buildLibraryItems(refreshedUnits),
        );
      }
    } catch (e) {
      debugPrint('LibraryNotifier: Error cleaning up after sync: $e');
    }
  }

  /// Handle sources that were removed from a song unit
  Future<void> _handleRemovedSources(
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
      final isStillUsed = await _isPathUsedInOtherSongUnits(
        path,
        newSongUnit.id,
      );

      if (!isStillUsed) {
        debugPrint(
          'LibraryNotifier: File $path no longer used, attempting to re-discover',
        );
        await _rediscoverFile(path, oldSongUnit.libraryLocationId);
      }
    }
  }

  /// Check if a file path is used in any song unit except the specified one
  Future<bool> _isPathUsedInOtherSongUnits(
    String filePath,
    String excludeSongUnitId,
  ) async {
    final allSongUnits = await _libraryRepository.getAllSongUnits();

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

  /// Re-discover a file as a temporary Song Unit after it was removed from a song unit
  Future<void> _rediscoverFile(
    String filePath,
    String? libraryLocationId,
  ) async {
    try {
      final file = File(filePath);
      if (!file.existsSync()) {
        debugPrint('LibraryNotifier: File does not exist: $filePath');
        return;
      }

      if (await _libraryRepository.hasTemporarySongUnitForPath(filePath)) {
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
        final success = await _audioDiscoveryService.processAudioFile(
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

  /// Remove all song units and temporary entries associated with a library location.
  Future<void> removeLocationEntries(String libraryLocationId) async {
    try {
      state = state.copyWith(clearError: true);

      final locationUnits = await _libraryRepository.getByLibraryLocation(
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
          await _libraryRepository.deleteSongUnit(unit.id);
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

      final refreshedUnits = await _libraryRepository.getAllSongUnits();
      state = state.copyWith(
        songUnits: refreshedUnits,
        libraryItems: _buildLibraryItems(refreshedUnits),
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

  /// Delete a Song Unit from the library
  Future<void> deleteSongUnit(String id) async {
    try {
      state = state.copyWith(clearError: true);
      await _libraryRepository.deleteSongUnit(id);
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
      state = state.copyWith(clearError: true);

      SongUnit? songUnit;
      if (deleteConfigFile && _migrationService != null) {
        songUnit = await _libraryRepository.getSongUnit(id);
      }

      await _libraryRepository.deleteSongUnit(id);

      if (deleteConfigFile &&
          songUnit != null &&
          _migrationService != null &&
          currentMode != null &&
          libraryLocations != null) {
        await _migrationService.deleteEntryPointFile(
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
      state = state.copyWith(clearError: true);
      return await _libraryRepository.getSongUnit(id);
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return null;
    }
  }

  /// Import Song Units from a ZIP file
  Future<ImportResult?> importFromZip(File zipFile) async {
    if (_importExportService == null) {
      state = state.copyWith(error: 'Import/Export service not available');
      return null;
    }

    try {
      state = state.copyWith(isOperationInProgress: true, clearError: true);

      final result = await _importExportService.importFromZip(
        zipFile,
        onProgress: _updateProgress,
      );

      state = state.copyWith(
        isOperationInProgress: false,
        clearProgress: true,
      );

      return result;
    } catch (e) {
      state = state.copyWith(
        error: e.toString(),
        isOperationInProgress: false,
        clearProgress: true,
      );
      return null;
    }
  }

  /// Export a single Song Unit to a ZIP file
  Future<File?> exportSongUnit(String songUnitId, {String? outputPath}) async {
    if (_importExportService == null) {
      state = state.copyWith(error: 'Import/Export service not available');
      return null;
    }

    try {
      state = state.copyWith(isOperationInProgress: true, clearError: true);

      final songUnit = await _libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(
          error: 'Song Unit not found',
          isOperationInProgress: false,
        );
        return null;
      }

      final file = await _importExportService.exportSongUnit(
        songUnit,
        onProgress: _updateProgress,
        outputPath: outputPath,
      );

      state = state.copyWith(
        isOperationInProgress: false,
        clearProgress: true,
      );

      return file;
    } catch (e) {
      state = state.copyWith(
        error: e.toString(),
        isOperationInProgress: false,
        clearProgress: true,
      );
      return null;
    }
  }

  /// Export multiple Song Units to a batch ZIP file
  Future<File?> exportSongUnits(
    List<String> songUnitIds, {
    String? outputPath,
  }) async {
    if (_importExportService == null) {
      state = state.copyWith(error: 'Import/Export service not available');
      return null;
    }

    try {
      state = state.copyWith(isOperationInProgress: true, clearError: true);

      final songUnits = <SongUnit>[];
      for (final id in songUnitIds) {
        final songUnit = await _libraryRepository.getSongUnit(id);
        if (songUnit != null) {
          songUnits.add(songUnit);
        }
      }

      if (songUnits.isEmpty) {
        state = state.copyWith(
          error: 'No Song Units found to export',
          isOperationInProgress: false,
        );
        return null;
      }

      final file = await _importExportService.exportSongUnits(
        songUnits,
        onProgress: _updateProgress,
        outputPath: outputPath,
      );

      state = state.copyWith(
        isOperationInProgress: false,
        clearProgress: true,
      );

      return file;
    } catch (e) {
      state = state.copyWith(
        error: e.toString(),
        isOperationInProgress: false,
        clearProgress: true,
      );
      return null;
    }
  }

  void _updateProgress(int current, int total, String message) {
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
    state = state.copyWith(clearError: true);
  }

  /// Refresh the library from the database
  Future<void> refresh() async {
    await loadLibrary();
  }

  /// Sync library with entry point files from all library locations
  Future<SyncResult?> syncFromLibraryLocations() async {
    if (_discoveryService == null) {
      state = state.copyWith(error: 'Discovery service not available');
      return null;
    }

    try {
      state = state.copyWith(isOperationInProgress: true, clearError: true);

      final result = await _discoveryService.syncAll(
        onProgress: _updateProgress,
      );

      final refreshedUnits = await _libraryRepository.getAllSongUnits();

      state = state.copyWith(
        songUnits: refreshedUnits,
        libraryItems: _buildLibraryItems(refreshedUnits),
        isOperationInProgress: false,
        clearProgress: true,
      );

      return result;
    } catch (e) {
      state = state.copyWith(
        error: e.toString(),
        isOperationInProgress: false,
        clearProgress: true,
      );
      return null;
    }
  }

  /// Manually trigger a library sync
  Future<SyncResult?> syncLibrary() async {
    if (_discoveryService == null) {
      state = state.copyWith(error: 'Discovery service not available');
      return null;
    }

    try {
      state = state.copyWith(isOperationInProgress: true, clearError: true);

      debugPrint('LibraryNotifier.syncLibrary: Starting full sync...');

      final syncResult = await _discoveryService.syncAll(
        onProgress: _updateProgress,
      );

      debugPrint('LibraryNotifier.syncLibrary: $syncResult');

      final updatedPathMap = Map<String, String>.from(state.pathToSongUnitId);
      updatedPathMap.addAll(syncResult.pathToSongUnitId);

      final refreshedUnits = await _libraryRepository.getAllSongUnits();

      await _cleanupTemporaryEntriesAfterSync();

      state = state.copyWith(
        songUnits: refreshedUnits,
        libraryItems: _buildLibraryItems(refreshedUnits),
        isOperationInProgress: false,
        clearProgress: true,
        pathToSongUnitId: updatedPathMap,
      );

      return syncResult;
    } catch (e, stackTrace) {
      debugPrint('LibraryNotifier.syncLibrary error: $e');
      debugPrint('LibraryNotifier.syncLibrary stack: $stackTrace');
      state = state.copyWith(
        error: e.toString(),
        isOperationInProgress: false,
        clearProgress: true,
      );
      return null;
    }
  }

  /// Load library and sync from library locations
  Future<void> loadAndSync() async {
    try {
      state = state.copyWith(isLoading: true, clearError: true);

      final units = await _libraryRepository.getAllSongUnits();

      state = state.copyWith(
        songUnits: units,
        libraryItems: _buildLibraryItems(units),
        isLoading: false,
      );

      if (!state.hasInitialSync && _discoveryService != null) {
        state = state.copyWith(hasInitialSync: true);
        await _syncFromLocations();
      }
    } catch (e) {
      state = state.copyWith(
        error: e.toString(),
        isLoading: false,
        isOperationInProgress: false,
        clearProgress: true,
      );
    }
  }

  /// Refresh library items (lightweight, no sync)
  Future<void> refreshAudioEntries() async {
    try {
      final units = await _libraryRepository.getAllSongUnits();

      state = state.copyWith(
        songUnits: units,
        libraryItems: _buildLibraryItems(units),
      );
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Internal method to sync from library locations
  Future<void> _syncFromLocations() async {
    try {
      state = state.copyWith(isOperationInProgress: true);

      debugPrint('LibraryNotifier._syncFromLocations: Starting sync...');

      final syncResult = await _discoveryService!.syncAll(
        onProgress: _updateProgress,
      );

      debugPrint('LibraryNotifier._syncFromLocations: $syncResult');

      final updatedPathMap = Map<String, String>.from(state.pathToSongUnitId);
      updatedPathMap.addAll(syncResult.pathToSongUnitId);

      final refreshedUnits = await _libraryRepository.getAllSongUnits();

      await _cleanupTemporaryEntriesAfterSync();

      state = state.copyWith(
        songUnits: refreshedUnits,
        libraryItems: _buildLibraryItems(refreshedUnits),
        pathToSongUnitId: updatedPathMap,
      );
    } catch (e, stackTrace) {
      debugPrint('LibraryNotifier._syncFromLocations error: $e');
      debugPrint('LibraryNotifier._syncFromLocations stack: $stackTrace');
    } finally {
      state = state.copyWith(
        isOperationInProgress: false,
        clearProgress: true,
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Promote temporary Song Unit
  // ---------------------------------------------------------------------------

  /// Promote a temporary Song Unit to a full one with auto-discovery.
  Future<PromoteResult> promoteSongUnit(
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
      final locations = await _locationManager.getLocations();
      final remoteLocations = await _locationManager.getRemoteLocations();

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
