import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../models/song_unit.dart';
import '../models/tag_extensions.dart';
import '../tags/tag_repository.dart';
import 'audio_discovery_service.dart';
import 'discovery_service.dart' hide DiscoveryResult;
import 'entry_point_file_service.dart';
import 'file_system_watcher.dart';
import 'library_location_manager.dart';
import 'library_repository.dart';
import 'library_view_model.dart' show LibraryState;

mixin LibraryDiscoveryMixin on Notifier<LibraryState> {
  EntryPointFileService? get entryPointFileService;
  DiscoveryService? get discoveryService;
  LibraryRepository get libraryRepository;
  TagRepository? get tagRepository;
  LibraryLocationManager get locationManager;
  AudioDiscoveryService get audioDiscoveryService;
  FileSystemWatcher? get fileSystemWatcher;

  /// Compare two lists for equality
  bool listEquals<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Check if song unit content has changed (excluding timestamps)
  bool songUnitContentChanged(SongUnit existing, SongUnit updated) {
    return existing.metadata != updated.metadata ||
        existing.sources != updated.sources ||
        existing.preferences != updated.preferences ||
        !listEquals(existing.tagIds, updated.tagIds);
  }

  /// Create a tag name resolver for importing tags from entry point files.
  TagNameToIdResolver? createTagNameResolver() {
    final repo = tagRepository;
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

  /// Handle file system change events
  Future<void> onFileChange(FileChangeEvent event) async {
    debugPrint('LibraryNotifier.FileChange: ${event.type} - ${event.path}');
    final extension = p.extension(event.path).toLowerCase();
    final fileName = p.basename(event.path);
    final isEntryPointFile =
        extension == '.json' &&
        (fileName.startsWith('beadline-') || fileName.startsWith('.beadline-'));
    if (!isEntryPointFile) {
      return;
    }
    try {
      switch (event.type) {
        case FileChangeType.created:
        case FileChangeType.modified:
          await handleFileCreatedOrModified(event);
        case FileChangeType.deleted:
          await handleFileDeleted(event);
      }
    } catch (e) {
      debugPrint('Error handling file change: $e');
    }
  }

  /// Handle file created or modified events
  Future<void> handleFileCreatedOrModified(FileChangeEvent event) async {
    if (entryPointFileService == null || discoveryService == null) return;
    try {
      try {
        final locations = await locationManager.getLocations();
        entryPointFileService!.updateLocations(locations);
      } catch (e) {
        debugPrint(
          'LibraryNotifier: Failed to update PathResolver locations: $e',
        );
      }
      final entryPoint = await entryPointFileService!.readEntryPoint(
        event.path,
      );
      final existing = await libraryRepository.getSongUnit(
        entryPoint.songUnitId,
      );
      final updatedPathMap = Map<String, String>.from(state.pathToSongUnitId);
      updatedPathMap[event.path] = entryPoint.songUnitId;
      final tagResolver = createTagNameResolver();
      if (existing == null) {
        var songUnit = await entryPointFileService!.toSongUnit(
          entryPoint,
          event.path,
          tagNameResolver: tagResolver,
        );
        if (event.libraryLocationId != null) {
          songUnit = songUnit.copyWith(
            libraryLocationId: event.libraryLocationId,
          );
        }
        await libraryRepository.addSongUnit(songUnit);
        debugPrint('Imported new song unit: ${songUnit.metadata.title}');
      } else {
        var updated = await entryPointFileService!.toSongUnit(
          entryPoint,
          event.path,
          tagNameResolver: tagResolver,
        );
        if (event.libraryLocationId != null) {
          updated = updated.copyWith(
            libraryLocationId: event.libraryLocationId,
          );
        }
        if (songUnitContentChanged(existing, updated)) {
          await libraryRepository.updateSongUnit(updated);
          debugPrint('Updated song unit: ${updated.metadata.title}');
        }
      }
      state = state.copyWith(pathToSongUnitId: updatedPathMap);
    } catch (e) {
      debugPrint('Error processing entry point file ${event.path}: $e');
    }
  }

  /// Handle file deleted events
  Future<void> handleFileDeleted(FileChangeEvent event) async {
    debugPrint('Entry point file deleted: ${event.path}');
    final pathMap = Map<String, String>.from(state.pathToSongUnitId);
    final songUnitId = pathMap.remove(event.path);
    if (songUnitId != null) {
      try {
        await libraryRepository.deleteSongUnit(songUnitId);
        debugPrint('Deleted song unit: $songUnitId');
      } catch (e) {
        debugPrint('Error deleting song unit $songUnitId: $e');
      }
    } else {
      debugPrint('No song unit ID found for deleted file: ${event.path}');
    }
    state = state.copyWith(pathToSongUnitId: pathMap);
  }

  /// Discover audio files in a given path
  Future<DiscoveryResult> discoverAudioFiles(
    List<dynamic> locations, {
    void Function(int current, int total, String message)? onProgress,
  }) async {
    return audioDiscoveryService.discoverAudioFiles(
      locations,
      onProgress: onProgress,
    );
  }

  /// Process an audio file for discovery
  Future<bool> processAudioFile(
    String filePath,
    String libraryLocationId,
  ) async {
    return audioDiscoveryService.processAudioFile(filePath, libraryLocationId);
  }
}
