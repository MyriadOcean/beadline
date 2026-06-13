import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../library/library_repository.dart';
import '../models/song_unit.dart';
import '../models/tag_extensions.dart';
import '../player/platform_media_player.dart';
import '../player/player_view_model.dart';
import '../settings/settings_repository.dart';
import 'playlist_view_model.dart' show PlaylistState, SongGroup;
import 'tag_repository.dart';

mixin PlaylistQueueMixin on Notifier<PlaylistState> {
  TagRepository get tagRepository;
  LibraryRepository get libraryRepository;
  SettingsRepository get settingsRepository;
  Uuid get uuid;
  Random get random;

  /// Load active queue from settings and load its songs
  Future<void> loadActiveQueue() async {
    try {
      final queueId = await settingsRepository.getActiveQueueId();
      final activeQueue = await tagRepository.getTag(queueId);
      if (activeQueue == null) return;
      state = state.copyWith(activeQueueId: queueId);
      await loadCurrentQueueSongs();
    } catch (e) {
      debugPrint('Failed to load active queue: $e');
    }
  }

  /// Load songs for the current active queue
  Future<void> loadCurrentQueueSongs() async {
    final activeQueue = await getActiveQueue();
    if (activeQueue == null || activeQueue.metadata == null) {
      state = state.copyWith(currentQueueSongs: []);
      return;
    }
    final metadata = activeQueue.metadata!;
    final songUnits = <SongUnit>[];
    for (final item in metadata.items) {
      if (item.itemType != TagItemType.songUnit) continue;
      final songUnit = await libraryRepository.getSongUnit(item.targetId);
      if (songUnit != null) {
        songUnits.add(songUnit);
      }
    }
    state = state.copyWith(currentQueueSongs: songUnits);
  }

  /// Get the active queue tag
  Future<Tag?> getActiveQueue() async {
    return tagRepository.getCollectionTag(state.activeQueueId);
  }

  /// Update the active queue's metadata
  Future<void> updateActiveQueue(TagMetadata updatedMetadata) async {
    final activeQueue = await getActiveQueue();
    if (activeQueue == null) return;
    final updatedTag = activeQueue.copyWith(
      metadata: updatedMetadata.copyWith(updatedAt: DateTime.now()),
    );
    await tagRepository.updateTag(updatedTag);
  }

  /// Update cached values from active queue
  Future<void> updateCachedValues() async {
    final activeQueue = await getActiveQueue();
    if (activeQueue?.metadata != null) {
      state = state.copyWith(
        cachedCurrentIndex: activeQueue!.metadata!.currentIndex,
        cachedRemoveAfterPlay: activeQueue.metadata!.removeAfterPlay,
      );
    } else {
      state = state.copyWith(
        cachedCurrentIndex: -1,
        cachedRemoveAfterPlay: false,
      );
    }
  }

  void onLibraryEvent(LibraryEvent event) async {
    switch (event) {
      case SongUnitUpdated(songUnit: final songUnit):
        final index =
            state.currentQueueSongs.indexWhere((s) => s.id == songUnit.id);
        if (index != -1) {
          state = state.copyWith(currentQueueSongs: [
            ...state.currentQueueSongs.sublist(0, index),
            songUnit,
            ...state.currentQueueSongs.sublist(index + 1),
          ]);
        }
      case SongUnitDeleted(songUnitId: final id):
        final index = state.currentQueueSongs.indexWhere((s) => s.id == id);
        if (index != -1) {
          final updatedSongs =
              state.currentQueueSongs.where((s) => s.id != id).toList();
          final activeQueue = await getActiveQueue();
          if (activeQueue?.metadata != null) {
            final metadata = activeQueue!.metadata!;
            var newIndex = metadata.currentIndex;
            if (index < newIndex) {
              newIndex--;
            } else if (index == newIndex) {
              if (newIndex >= updatedSongs.length) {
                newIndex = updatedSongs.length - 1;
              }
            }
            final updatedItems = metadata.items
                .where((item) => item.targetId != id)
                .toList();
            await updateActiveQueue(
              metadata.copyWith(items: updatedItems, currentIndex: newIndex),
            );
          }
          state = state.copyWith(currentQueueSongs: updatedSongs);
        }
      case SongUnitAdded():
        break;
      case SongUnitMoved(songUnit: final songUnit):
        final index =
            state.currentQueueSongs.indexWhere((s) => s.id == songUnit.id);
        if (index != -1) {
          state = state.copyWith(currentQueueSongs: [
            ...state.currentQueueSongs.sublist(0, index),
            songUnit,
            ...state.currentQueueSongs.sublist(index + 1),
          ]);
        }
    }
  }

  void onLibraryError(Object error) {
    state = state.copyWith(error: error.toString());
  }

  /// Get all available collections (queues)
  Future<List<Tag>> get allQueues async {
    final collections = await tagRepository.getCollections();
    return collections;
  }

  Future<Tag?> get activeQueue async {
    return getActiveQueue();
  }

  /// Create a new queue (collection)
  Future<void> createQueue(String name) async {
    try {
      await tagRepository.createCollection(name);
      state = state.copyWith();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Rename a queue
  Future<void> renameQueue(String queueId, String newName) async {
    try {
      final queue = await tagRepository.getTag(queueId);
      if (queue == null) {
        state = state.copyWith(error: 'Queue not found');
        return;
      }
      final updatedTag = queue.copyWith(name: newName);
      await tagRepository.updateTag(updatedTag);
      state = state.copyWith();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Delete a queue (cannot delete if it's the only queue or currently active)
  Future<bool> deleteQueue(String queueId) async {
    try {
      final allQueues = await this.allQueues;
      if (allQueues.length <= 1) {
        state = state.copyWith(error: 'Cannot delete the only queue');
        return false;
      }
      if (queueId == state.activeQueueId) {
        state = state.copyWith(
          error:
              'Cannot delete the active queue. Switch to another queue first.',
        );
        return false;
      }
      await tagRepository.deleteTag(queueId);
      state = state.copyWith();
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Switch to a different queue
  Future<void> switchQueue(
    String queueId, {
    required PlayerNotifier playerVM,
    String? roomId,
  }) async {
    try {
      if (queueId == state.activeQueueId) return;
      final targetQueue = await tagRepository.getTag(queueId);
      if (targetQueue == null || !targetQueue.isCollection) {
        state = state.copyWith(error: 'Queue not found');
        return;
      }
      final currentQueue = await getActiveQueue();
      if (currentQueue?.metadata != null) {
        final currentPosition = playerVM.position.inMilliseconds;
        final isPlaying = playerVM.isPlaying;
        await updateActiveQueue(
          currentQueue!.metadata!.copyWith(
            playbackPositionMs: currentPosition,
            wasPlaying: isPlaying,
          ),
        );
      }
      state = state.copyWith(activeQueueId: queueId);
      await settingsRepository.setActiveQueueId(queueId, roomId: roomId);
      await loadCurrentQueueSongs();
      await updateCachedValues();
      final targetMetadata = targetQueue.metadata;
      if (targetMetadata != null &&
          targetMetadata.currentIndex >= 0 &&
          targetMetadata.currentIndex < state.currentQueueSongs.length) {
        final songToPlay =
            state.currentQueueSongs[targetMetadata.currentIndex];
        await playerVM.play(songToPlay);
        var attempts = 0;
        while (attempts < 20 &&
            playerVM.status != PlaybackStatus.playing &&
            playerVM.status != PlaybackStatus.paused) {
          await Future.delayed(const Duration(milliseconds: 50));
          attempts++;
        }
        if (targetMetadata.playbackPositionMs > 0) {
          await playerVM.seekTo(
            Duration(milliseconds: targetMetadata.playbackPositionMs),
          );
        }
        if (!targetMetadata.wasPlaying) {
          await playerVM.pause();
        }
      } else {
        await playerVM.stop();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Duplicate a queue
  Future<void> duplicateQueue(String queueId) async {
    try {
      final sourceQueue = await tagRepository.getCollectionTag(queueId);
      if (sourceQueue == null || !sourceQueue.isCollection) {
        state = state.copyWith(error: 'Queue not found');
        return;
      }
      final metadata = sourceQueue.metadata!;
      final newTag = await tagRepository.createCollection(
        '${sourceQueue.name} (Copy)',
      );
      final newMetadata = metadata.copyWith(
        currentIndex: -1,
        playbackPositionMs: 0,
        wasPlaying: false,
      );
      final updatedTag = newTag.copyWith(metadata: newMetadata);
      await tagRepository.updateTag(updatedTag);
      state = state.copyWith();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Create a new playlist (creates a collection tag)
  Future<void> createPlaylist(String name) async {
    try {
      state = state.copyWith(error: null);
      await tagRepository.createCollection(name);
      state = state.copyWith();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Add a Song Unit to a playlist
  Future<void> addToPlaylist(String playlistId, String songUnitId) async {
    try {
      state = state.copyWith(error: null);
      final playlistTag = await tagRepository.getCollectionTag(playlistId);
      if (playlistTag == null || !playlistTag.isCollection) {
        state = state.copyWith(error: 'Playlist not found');
        return;
      }
      final songUnit = await libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return;
      }
      final metadata = playlistTag.metadata ?? TagMetadataExtensions.empty();
      final nextOrder = metadata.items.isEmpty
          ? 0
          : metadata.items.map((i) => i.order).reduce((a, b) => a > b ? a : b) +
              1;
      final item = TagItem(
        id: uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: songUnitId,
        order: nextOrder,
        inheritLock: true,
      );
      await tagRepository.addItemToPlaylist(playlistId, item);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Remove a Song Unit from a playlist
  Future<void> removeFromPlaylist(String playlistId, String itemId) async {
    try {
      state = state.copyWith(error: null);
      await tagRepository.removeItemFromPlaylist(playlistId, itemId);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Add a collection reference to another collection
  Future<void> addPlaylistReference(
    String parentPlaylistId,
    String targetPlaylistId,
  ) async {
    try {
      state = state.copyWith(error: null);
      if (await wouldCreateCircularReference(
        parentPlaylistId,
        targetPlaylistId,
      )) {
        state = state.copyWith(
          error: 'Cannot add playlist: would create circular reference',
        );
        return;
      }
      final parentTag =
          await tagRepository.getCollectionTag(parentPlaylistId);
      if (parentTag == null || !parentTag.isCollection) {
        state = state.copyWith(error: 'Parent playlist not found');
        return;
      }
      final metadata = parentTag.metadata ?? TagMetadataExtensions.empty();
      final nextOrder = metadata.items.isEmpty
          ? 0
          : metadata.items.map((i) => i.order).reduce((a, b) => a > b ? a : b) +
              1;
      final item = TagItem(
        id: uuid.v4(),
        itemType: TagItemType.tagReference,
        targetId: targetPlaylistId,
        order: nextOrder,
        inheritLock: true,
      );
      await tagRepository.addItemToPlaylist(parentPlaylistId, item);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Check if adding a playlist reference would create a circular reference
  Future<bool> wouldCreateCircularReference(
    String parentId,
    String targetId,
  ) async {
    if (parentId == targetId) return true;
    final visited = <String>{};
    return checkCircularReference(targetId, parentId, visited);
  }

  /// Recursively check for circular references
  Future<bool> checkCircularReference(
    String currentId,
    String searchForId,
    Set<String> visited,
  ) async {
    if (visited.contains(currentId)) return false;
    visited.add(currentId);
    final tag = await tagRepository.getCollectionTag(currentId);
    if (tag == null || !tag.isPlaylist) return false;
    final metadata = tag.metadata;
    if (metadata == null) return false;
    for (final item in metadata.items) {
      if (item.itemType == TagItemType.tagReference) {
        if (item.targetId == searchForId) return true;
        if (await checkCircularReference(
          item.targetId,
          searchForId,
          visited,
        )) {
          return true;
        }
      }
    }
    return false;
  }

  /// Toggle playlist lock state
  Future<void> togglePlaylistLock(String playlistId) async {
    try {
      state = state.copyWith(error: null);
      final tag = await tagRepository.getCollectionTag(playlistId);
      if (tag == null || !tag.isCollection) {
        state = state.copyWith(error: 'Playlist not found');
        return;
      }
      final metadata = tag.metadata ?? TagMetadataExtensions.empty();
      await tagRepository.setPlaylistLock(playlistId, !metadata.isLocked);
      state = state.copyWith();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Resolve playlist content (expand references and nested playlists)
  Future<List<SongUnit>> resolvePlaylistContent(
    String playlistId, {
    int depth = 0,
  }) async {
    if (depth > 5) {
      debugPrint('Max playlist nesting depth reached');
      return [];
    }
    final tag = await tagRepository.getCollectionTag(playlistId);
    if (tag == null || !tag.isCollection) return [];
    final metadata = tag.metadata;
    if (metadata == null) return [];
    final result = <SongUnit>[];
    for (final item in metadata.items) {
      switch (item.itemType) {
        case TagItemType.songUnit:
          final songUnit = await libraryRepository.getSongUnit(item.targetId);
          if (songUnit != null) result.add(songUnit);
          break;
        case TagItemType.tagReference:
          final nestedSongs = await resolvePlaylistContent(
            item.targetId,
            depth: depth + 1,
          );
          result.addAll(nestedSongs);
          break;
      }
    }
    return result;
  }

  /// Load a playlist into the active queue with lock support
  Future<void> loadPlaylist(String playlistId) async {
    try {
      state = state.copyWith(isLoading: true, error: null);
      final playlistTag = await tagRepository.getTag(playlistId);
      if (playlistTag == null || !playlistTag.isCollection) {
        state = state.copyWith(
          error: 'Playlist not found',
          isLoading: false,
        );
        return;
      }
      final activeQueue = await getActiveQueue();
      if (activeQueue?.metadata == null) {
        state = state.copyWith(isLoading: false);
        return;
      }
      final songs = await resolvePlaylistContent(playlistId);
      final items = songs.asMap().entries.map((entry) {
        return TagItem(
          id: uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: entry.value.id,
          order: entry.key,
          inheritLock: true,
        );
      }).toList();
      await updateActiveQueue(
        activeQueue!.metadata!.copyWith(
          items: items,
          currentIndex: songs.isNotEmpty ? 0 : -1,
        ),
      );
      state = state.copyWith(currentQueueSongs: songs);
      await updateCachedValues();
      state = state.copyWith(isLoading: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  /// Request a song (add to end of active queue)
  Future<bool> requestSong(String songUnitId) async {
    try {
      state = state.copyWith(error: null);
      final songUnit = await libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return false;
      }
      return await requestSongWithUnit(songUnit);
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Request a song with a SongUnit object
  Future<bool> requestSongWithUnit(SongUnit songUnit) async {
    try {
      state = state.copyWith(error: null);
      final activeQueue = await getActiveQueue();
      if (activeQueue?.metadata == null) return false;
      final metadata = activeQueue!.metadata!;
      final wasEmpty = state.currentQueueSongs.isEmpty;
      final updatedSongs = [...state.currentQueueSongs, songUnit];
      final newItem = TagItem(
        id: uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: songUnit.id,
        order: metadata.items.length,
        inheritLock: true,
      );
      final newIndex = metadata.currentIndex < 0 ? 0 : metadata.currentIndex;
      await updateActiveQueue(
        metadata.copyWith(
          items: [...metadata.items, newItem],
          currentIndex: newIndex,
        ),
      );
      state = state.copyWith(currentQueueSongs: updatedSongs);
      await updateCachedValues();
      return wasEmpty;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Request a priority song (insert immediately after current song)
  Future<void> requestPrioritySong(String songUnitId) async {
    try {
      state = state.copyWith(error: null);
      final songUnit = await libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return;
      }
      final activeQueue = await getActiveQueue();
      if (activeQueue?.metadata == null) return;
      final metadata = activeQueue!.metadata!;
      if (state.currentQueueSongs.isEmpty || metadata.currentIndex < 0) {
        state = state.copyWith(currentQueueSongs: [songUnit]);
        final newItem = TagItem(
          id: uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: songUnit.id,
          order: 0,
          inheritLock: true,
        );
        await updateActiveQueue(
          metadata.copyWith(items: [newItem], currentIndex: 0),
        );
      } else {
        final insertIndex = metadata.currentIndex + 1;
        final updatedSongs = [
          ...state.currentQueueSongs.sublist(0, insertIndex),
          songUnit,
          ...state.currentQueueSongs.sublist(insertIndex),
        ];
        final newItem = TagItem(
          id: uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: songUnit.id,
          order: insertIndex,
          inheritLock: true,
        );
        final updatedItems = [
          ...metadata.items.sublist(0, insertIndex),
          newItem,
          ...metadata.items
              .sublist(insertIndex)
              .map((item) => item.copyWith(order: item.order + 1)),
        ];
        await updateActiveQueue(metadata.copyWith(items: updatedItems));
        state = state.copyWith(currentQueueSongs: updatedSongs);
      }
      await updateCachedValues();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Deduplicate the queue (remove duplicate songs, keep first occurrence)
  Future<int> deduplicateQueue() async {
    if (state.currentQueueSongs.length <= 1) return 0;
    final activeQueue = await getActiveQueue();
    if (activeQueue?.metadata == null) return 0;
    final metadata = activeQueue!.metadata!;
    final currentSong = currentSongUnit;
    final originalLength = state.currentQueueSongs.length;
    final seenIds = <String>{};
    final deduplicated = <SongUnit>[];
    for (final song in state.currentQueueSongs) {
      if (!seenIds.contains(song.id)) {
        seenIds.add(song.id);
        deduplicated.add(song);
      }
    }
    var newIndex = metadata.currentIndex;
    if (currentSong != null) {
      newIndex = deduplicated.indexWhere((s) => s.id == currentSong.id);
      if (newIndex == -1 && deduplicated.isNotEmpty) newIndex = 0;
    } else if (newIndex >= deduplicated.length) {
      newIndex = deduplicated.length - 1;
    }
    final removedCount = originalLength - deduplicated.length;
    if (removedCount > 0) {
      final newItems = deduplicated.asMap().entries.map((entry) {
        return TagItem(
          id: uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: entry.value.id,
          order: entry.key,
          inheritLock: true,
        );
      }).toList();
      await updateActiveQueue(
        metadata.copyWith(items: newItems, currentIndex: newIndex),
      );
      state = state.copyWith(currentQueueSongs: deduplicated);
      await updateCachedValues();
    }
    return removedCount;
  }

  /// Remove a song from the queue by index
  Future<bool> removeFromQueue(int index) async {
    if (index < 0 || index >= state.currentQueueSongs.length) return false;
    final activeQueue = await getActiveQueue();
    if (activeQueue?.metadata == null) return false;
    final metadata = activeQueue!.metadata!;
    final wasCurrentlyPlaying = index == metadata.currentIndex;
    final updatedSongs = [
      ...state.currentQueueSongs.sublist(0, index),
      ...state.currentQueueSongs.sublist(index + 1),
    ];
    var newIndex = metadata.currentIndex;
    if (index < newIndex) {
      newIndex--;
    } else if (index == newIndex) {
      if (newIndex >= updatedSongs.length) newIndex = updatedSongs.length - 1;
    }
    final newItems = updatedSongs.asMap().entries.map((entry) {
      return TagItem(
        id: uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: entry.value.id,
        order: entry.key,
        inheritLock: true,
      );
    }).toList();
    await updateActiveQueue(
      metadata.copyWith(items: newItems, currentIndex: newIndex),
    );
    state = state.copyWith(currentQueueSongs: updatedSongs);
    await updateCachedValues();
    return wasCurrentlyPlaying;
  }

  /// Reorder a song in the queue
  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= state.currentQueueSongs.length) return;
    if (newIndex < 0 || newIndex >= state.currentQueueSongs.length) return;
    if (oldIndex == newIndex) return;
    final activeQueue = await getActiveQueue();
    if (activeQueue?.metadata == null) return;
    final metadata = activeQueue!.metadata!;
    final songUnit = state.currentQueueSongs[oldIndex];
    final newQueue = List<SongUnit>.from(state.currentQueueSongs);
    newQueue.removeAt(oldIndex);
    newQueue.insert(newIndex, songUnit);
    var newCurrentIndex = metadata.currentIndex;
    if (newCurrentIndex == oldIndex) {
      newCurrentIndex = newIndex;
    } else if (oldIndex < newCurrentIndex && newIndex >= newCurrentIndex) {
      newCurrentIndex--;
    } else if (oldIndex > newCurrentIndex && newIndex <= newCurrentIndex) {
      newCurrentIndex++;
    }
    final newItems = newQueue.asMap().entries.map((entry) {
      return TagItem(
        id: uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: entry.value.id,
        order: entry.key,
        inheritLock: true,
      );
    }).toList();
    await updateActiveQueue(
      metadata.copyWith(items: newItems, currentIndex: newCurrentIndex),
    );
    state = state.copyWith(currentQueueSongs: newQueue);
    await updateCachedValues();
  }

  /// Clear the queue
  Future<void> clearQueue() async {
    final activeQueue = await getActiveQueue();
    if (activeQueue?.metadata == null) return;
    state = state.copyWith(currentQueueSongs: []);
    await updateActiveQueue(
      activeQueue!.metadata!.copyWith(items: [], currentIndex: -1),
    );
    await updateCachedValues();
  }

  /// Clear any error state
  void clearError() {
    state = state.copyWith(error: null);
  }

  /// Get currently playing SongUnit
  SongUnit? get currentSongUnit =>
      state.cachedCurrentIndex >= 0 &&
              state.cachedCurrentIndex < state.currentQueueSongs.length
          ? state.currentQueueSongs[state.cachedCurrentIndex]
          : null;

  /// Whether there's a next song
  bool get hasNext =>
      state.cachedCurrentIndex < state.currentQueueSongs.length - 1;

  /// Whether there's a previous song
  bool get hasPrevious => state.cachedCurrentIndex > 0;

  /// Group songs by their playlist source and lock state
  Future<List<SongGroup>> groupSongsByPlaylist() async {
    final groups = <SongGroup>[];
    final processedSongs = <String>{};
    final collectionTags = await tagRepository.getCollections();
    for (final collectionTag in collectionTags) {
      final metadata = collectionTag.metadata;
      if (metadata == null || !metadata.isLocked) continue;
      final playlistSongs = <SongUnit>[];
      for (final song in state.currentQueueSongs) {
        if (processedSongs.contains(song.id)) continue;
        if (await songBelongsToPlaylist(song.id, collectionTag.id)) {
          playlistSongs.add(song);
          processedSongs.add(song.id);
        }
      }
      if (playlistSongs.isNotEmpty) {
        groups.add(
          SongGroup(
            playlistId: collectionTag.id,
            isLocked: true,
            songs: playlistSongs,
          ),
        );
      }
    }
    for (final song in state.currentQueueSongs) {
      if (!processedSongs.contains(song.id)) {
        groups.add(
          SongGroup(playlistId: null, isLocked: false, songs: [song]),
        );
      }
    }
    return groups;
  }

  /// Check if a song belongs to a playlist
  Future<bool> songBelongsToPlaylist(
    String songUnitId,
    String playlistId,
  ) async {
    final tag = await tagRepository.getCollectionTag(playlistId);
    if (tag == null || !tag.isCollection) return false;
    final metadata = tag.metadata;
    if (metadata == null) return false;
    for (final item in metadata.items) {
      if (item.itemType == TagItemType.songUnit &&
          item.targetId == songUnitId) {
        return true;
      }
    }
    return false;
  }
}
