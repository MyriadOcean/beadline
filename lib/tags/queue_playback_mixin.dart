import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../data/playback_state_storage.dart';
import '../library/library_repository.dart';
import '../models/remote_song_unit.dart';
import '../models/song_unit.dart';
import '../models/tag_extensions.dart';
import '../player/platform_media_player.dart' show PlaybackStatus;
import '../player/playback_mode.dart';
import '../player/playback_policy.dart';
import '../player/player_view_model.dart';
import '../settings/settings_repository.dart';
import '../sharing/sharing_layer.dart';
import 'tag_repository.dart';
import 'tag_view_model.dart' show TagState, QueueDisplayItem;

/// Merged mixin combining queue operations and playback control.
/// Replaces QueueOpsMixin + PlaybackControlMixin.
mixin QueuePlaybackMixin on Notifier<TagState> {
  TagRepository get tagRepository;
  LibraryRepository get libraryRepository;
  SettingsRepository get settingsRepository;
  PlaybackStateStorage get playbackStateStorage;
  SharingClient? get sharingClient;
  Uuid get uuid;
  Random get random;
  PlayerNotifier get playerNotifier;
  bool get suppressEvents;
  set suppressEvents(bool value);

  // Abstract declarations resolved by TagNotifier

  SongUnit? get currentSongUnit;
  bool get hasNext;
  bool get hasPrevious;

  // ==========================================================================
  // Active Queue (from PlaybackControlMixin)
  // ==========================================================================

  Future<Tag?> getActiveQueue() async {
    return tagRepository.getCollectionTag(state.activeQueueId);
  }

  Future<void> updateActiveQueue(TagMetadata updatedMetadata) async {
    final updated = updatedMetadata.copyWith(updatedAt: DateTime.now());
    await tagRepository.updateCollectionMetadata(state.activeQueueId, updated);
  }

  Future<void> updateCachedValues() async {
    final aq = await getActiveQueue();
    if (aq?.metadata != null) {
      state = state.copyWith(
        cachedCurrentIndex: aq!.metadata!.currentIndex,
        cachedRemoveAfterPlay: aq.metadata!.removeAfterPlay,
      );
    } else {
      state = state.copyWith(
        cachedCurrentIndex: -1,
        cachedRemoveAfterPlay: false,
      );
    }
  }

  void clearError() {
    state = state.copyWith(error: null);
  }

  // ==========================================================================
  // Song Unit Resolution (from PlaybackControlMixin)
  // ==========================================================================

  Future<SongUnit?> getSongUnitFromLocalOrRemote(String songUnitId) async {
    final localUnit = await libraryRepository.getSongUnit(songUnitId);
    if (localUnit != null) return localUnit;

    if (sharingClient != null) {
      final remoteCatalog = sharingClient!.remoteCatalog.value;
      for (final remote in remoteCatalog) {
        if (remote.id == songUnitId) {
          return _remoteSongUnitToSongUnit(remote);
        }
      }
    }

    return null;
  }

  SongUnit _remoteSongUnitToSongUnit(RemoteSongUnit remote) {
    return SongUnit(
      id: remote.id,
      metadata: remote.metadata,
      sources: remote.sources,
      preferences: remote.preferences,
      tagIds: remote.tagIds,
      libraryLocationId: 'remote:${remote.originServerUrl}',
    );
  }

  // ==========================================================================
  // Initialization (from PlaybackControlMixin)
  // ==========================================================================

  Future<void> loadActiveQueue() async {
    await reloadActiveQueue();
  }

  Future<void> reloadActiveQueue() async {
    try {
      final queueId = await settingsRepository.getActiveQueueId();
      state = state.copyWith(activeQueueId: queueId);
      final aq = await tagRepository.getTag(queueId);
      if (aq == null) return;
      await loadCurrentQueueSongs();
      await updateCachedValues();
    } catch (e) {
      debugPrint('Failed to load active queue: $e');
    }
  }

  // ==========================================================================
  // Queue Display Building (from QueueOpsMixin)
  // ==========================================================================

  Future<void> loadCurrentQueueSongs() async {
    final aq = await getActiveQueue();
    if (aq == null || aq.metadata == null) {
      state = state.copyWith(currentQueueSongs: [], queueDisplayItems: []);
      return;
    }

    final metadata = aq.metadata!;
    final songUnits = <SongUnit>[];
    final displayItems = <QueueDisplayItem>[];

    for (final item in metadata.items) {
      if (item.itemType == TagItemType.songUnit) {
        final songUnitId = item.targetId;
        final songUnit = await getSongUnitFromLocalOrRemote(songUnitId);
        if (songUnit != null) {
          displayItems.add(
            QueueDisplayItem.song(
              songUnit: songUnit,
              flatIndex: songUnits.length,
              playlistItemId: item.id,
              isRemote: songUnit.isRemote,
            ),
          );
          songUnits.add(songUnit);
        }
      } else if (item.itemType == TagItemType.tagReference) {
        final groupDisplayItem = await buildGroupDisplayItem(
          item.targetId,
          songUnits,
        );
        if (groupDisplayItem != null) {
          displayItems.add(groupDisplayItem);
          addFlatSongsFromGroup(groupDisplayItem, displayItems, item.targetId);
        }
      }
    }
    state = state.copyWith(
      currentQueueSongs: songUnits,
      queueDisplayItems: displayItems,
    );
  }

  Future<QueueDisplayItem?> buildGroupDisplayItem(
    String groupId,
    List<SongUnit> flatSongList, {
    int depth = 0,
  }) async {
    if (depth > 10) {
      debugPrint('Max depth exceeded for group $groupId');
      return null;
    }

    final groupTag = await tagRepository.getCollectionTag(groupId);
    if (groupTag == null) return null;
    final groupMetadata = groupTag.metadata;
    if (groupMetadata == null) return null;

    final subItems = <QueueDisplayItem>[];
    final allSongs = <SongUnit>[];

    for (final item in groupMetadata.items) {
      if (item.itemType == TagItemType.songUnit) {
        final songUnit = await getSongUnitFromLocalOrRemote(item.targetId);
        if (songUnit != null) {
          subItems.add(
            QueueDisplayItem.song(
              songUnit: songUnit,
              flatIndex: flatSongList.length,
              playlistItemId: item.id,
              groupId: groupId,
              isRemote: songUnit.isRemote,
            ),
          );
          flatSongList.add(songUnit);
          allSongs.add(songUnit);
        }
      } else if (item.itemType == TagItemType.tagReference) {
        final subGroup = await buildGroupDisplayItem(
          item.targetId,
          flatSongList,
          depth: depth + 1,
        );
        if (subGroup != null) {
          subItems.add(subGroup);
          if (subGroup.groupSongs != null) {
            allSongs.addAll(subGroup.groupSongs!);
          }
        }
      }
    }

    return QueueDisplayItem.group(
      groupName: groupTag.name,
      groupId: groupId,
      songCount: allSongs.length,
      isLocked: groupTag.isLocked,
      groupSongs: allSongs,
      subItems: subItems,
    );
  }

  void addFlatSongsFromGroup(
    QueueDisplayItem group,
    List<QueueDisplayItem> displayItems,
    String topGroupId,
  ) {
    final subs = group.subItems ?? [];
    for (final sub in subs) {
      if (sub.isSong) {
        displayItems.add(
          QueueDisplayItem.song(
            songUnit: sub.songUnit!,
            flatIndex: sub.flatIndex,
            playlistItemId: sub.playlistItemId,
            groupId: sub.groupId,
            isRemote: sub.isRemote,
          ),
        );
      } else if (sub.isGroup) {
        addFlatSongsFromGroup(sub, displayItems, topGroupId);
      }
    }
  }

  Future<List<QueueDisplayItem>> buildDisplayItemsForCollection(
    String collectionId,
  ) async {
    final collection = await tagRepository.getCollectionTag(collectionId);
    if (collection == null || collection.metadata == null) return [];

    final metadata = collection.metadata!;
    final songUnits = <SongUnit>[];
    final displayItems = <QueueDisplayItem>[];

    for (final item in metadata.items) {
      if (item.itemType == TagItemType.songUnit) {
        final songUnit = await getSongUnitFromLocalOrRemote(item.targetId);
        if (songUnit != null) {
          displayItems.add(
            QueueDisplayItem.song(
              songUnit: songUnit,
              flatIndex: songUnits.length,
              playlistItemId: item.id,
              isRemote: songUnit.isRemote,
            ),
          );
          songUnits.add(songUnit);
        }
      } else if (item.itemType == TagItemType.tagReference) {
        final groupDisplayItem = await buildGroupDisplayItem(
          item.targetId,
          songUnits,
        );
        if (groupDisplayItem != null) {
          displayItems.add(groupDisplayItem);
        }
      }
    }
    return displayItems;
  }

  void updateDisplayItemsForSongUnit(SongUnit songUnit) {
    state = state.copyWith(
      queueDisplayItems: state.queueDisplayItems.map((item) {
        if (item.isSong && item.songUnit?.id == songUnit.id) {
          return QueueDisplayItem.song(
            songUnit: songUnit,
            flatIndex: item.flatIndex,
            playlistItemId: item.playlistItemId,
            groupId: item.groupId,
            isRemote: item.isRemote,
          );
        }
        if (item.isGroup) {
          return _updateGroupDisplayItem(item, songUnit);
        }
        return item;
      }).toList(),
    );
  }

  QueueDisplayItem _updateGroupDisplayItem(
    QueueDisplayItem group,
    SongUnit songUnit,
  ) {
    final updatedSubItems = group.subItems?.map((sub) {
      if (sub.isSong && sub.songUnit?.id == songUnit.id) {
        return QueueDisplayItem.song(
          songUnit: songUnit,
          flatIndex: sub.flatIndex,
          playlistItemId: sub.playlistItemId,
          groupId: sub.groupId,
          isRemote: sub.isRemote,
        );
      }
      if (sub.isGroup) return _updateGroupDisplayItem(sub, songUnit);
      return sub;
    }).toList();

    final updatedGroupSongs = group.groupSongs
        ?.map((s) => s.id == songUnit.id ? songUnit : s)
        .toList();

    return QueueDisplayItem.group(
      groupName: group.groupName,
      groupId: group.groupId,
      songCount: group.songCount,
      isLocked: group.isLocked,
      groupSongs: updatedGroupSongs,
      subItems: updatedSubItems,
    );
  }

  // ==========================================================================
  // Queue Requests (from PlaybackControlMixin)
  // ==========================================================================

  Future<bool> requestSong(String songUnitId, {String? itemId}) async {
    try {
      state = state.copyWith(error: null);
      final songUnit = await getSongUnitFromLocalOrRemote(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return false;
      }
      return await requestSongWithUnit(songUnit, itemId: itemId);
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> requestSongWithUnit(SongUnit songUnit, {String? itemId}) async {
    try {
      state = state.copyWith(error: null);
      final aq = await getActiveQueue();
      if (aq?.metadata == null) return false;
      final metadata = aq!.metadata!;
      final wasEmpty = state.currentQueueSongs.isEmpty;

      final newItem = TagItem(
        // Guest adds arrive with the server's canonical entry id; keeping it
        // makes the host DB, the server queue, and every guest mirror agree,
        // so a later removal addresses exactly this occurrence.
        id: (itemId != null && itemId.isNotEmpty) ? itemId : uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: songUnit.id,
        order: metadata.items.length,
        inheritLock: true,
      );

      // A replayed add is a no-op rather than a duplicate queue entry.
      if (metadata.items.any((item) => item.id == newItem.id)) {
        return false;
      }

      final newIndex = metadata.currentIndex < 0 ? 0 : metadata.currentIndex;

      await updateActiveQueue(
        metadata.copyWith(
          items: [...metadata.items, newItem],
          currentIndex: newIndex,
        ),
      );

      await loadCurrentQueueSongs();
      await updateCachedValues();
      return wasEmpty;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> requestSongsBatch(List<SongUnit> songUnits) async {
    if (songUnits.isEmpty) return false;
    try {
      state = state.copyWith(error: null);
      final aq = await getActiveQueue();
      if (aq?.metadata == null) return false;
      final metadata = aq!.metadata!;
      final wasEmpty = state.currentQueueSongs.isEmpty;

      final newItems = <TagItem>[];
      for (var i = 0; i < songUnits.length; i++) {
        final songUnit = songUnits[i];
        newItems.add(
          TagItem(
            id: uuid.v4(),
            itemType: TagItemType.songUnit,
            targetId: songUnit.id,
            order: metadata.items.length + i,
            inheritLock: true,
          ),
        );
      }

      final newIndex = metadata.currentIndex < 0 ? 0 : metadata.currentIndex;

      await updateActiveQueue(
        metadata.copyWith(
          items: [...metadata.items, ...newItems],
          currentIndex: newIndex,
        ),
      );

      await loadCurrentQueueSongs();
      await updateCachedValues();
      return wasEmpty;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<void> requestPrioritySong(String songUnitId) async {
    try {
      state = state.copyWith(error: null);
      final songUnit = await libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return;
      }

      final aq = await getActiveQueue();
      if (aq?.metadata == null) return;
      final metadata = aq!.metadata!;

      if (state.currentQueueSongs.isEmpty || metadata.currentIndex < 0) {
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
      }

      await loadCurrentQueueSongs();
      await updateCachedValues();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> ensureQueuePopulated() async {
    if (state.currentQueueSongs.isNotEmpty) return;
    await loadCurrentQueueSongs();
    await updateCachedValues();
    if (state.currentQueueSongs.isNotEmpty) return;

    final currentSong = playerNotifier.currentSongUnit;
    if (currentSong == null) return;

    final allSongs = await libraryRepository.getAllSongUnits();
    if (allSongs.isEmpty) {
      await requestSongWithUnit(currentSong);
      return;
    }

    await requestSongsBatch(allSongs);

    final idx = state.currentQueueSongs.indexWhere(
      (s) => s.id == currentSong.id,
    );
    if (idx >= 0) {
      final aq = await getActiveQueue();
      if (aq?.metadata != null) {
        await updateActiveQueue(aq!.metadata!.copyWith(currentIndex: idx));
        await updateCachedValues();
      }
    }
  }

  // ==========================================================================
  // Queue Reorder (from QueueOpsMixin)
  // ==========================================================================

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= state.currentQueueSongs.length) {
      return;
    }
    if (newIndex < 0 || newIndex >= state.currentQueueSongs.length) {
      return;
    }
    if (oldIndex == newIndex) return;

    suppressEvents = true;

    final aq = await getActiveQueue();
    if (aq?.metadata == null) {
      suppressEvents = false;
      return;
    }

    final metadata = aq!.metadata!;

    final topLevelSongItems = <TagItem>[];
    for (final item in metadata.items) {
      if (item.itemType == TagItemType.songUnit) {
        topLevelSongItems.add(item);
      }
    }

    if (oldIndex >= topLevelSongItems.length ||
        newIndex >= topLevelSongItems.length) {
      await loadCurrentQueueSongs();
      await updateCachedValues();
      suppressEvents = false;
      return;
    }

    final movedItem = topLevelSongItems[oldIndex];
    final allItems = List<TagItem>.from(metadata.items)..remove(movedItem);

    final remainingSongItems = allItems
        .where((i) => i.itemType == TagItemType.songUnit)
        .toList();

    int insertPos;
    if (newIndex >= remainingSongItems.length) {
      insertPos = allItems.length;
    } else {
      final adjustedIndex = oldIndex < newIndex ? newIndex - 1 : newIndex;
      final targetItem = remainingSongItems[adjustedIndex];
      insertPos = allItems.indexOf(targetItem);
      if (oldIndex < newIndex) {
        insertPos++;
      }
    }

    allItems.insert(insertPos, movedItem);

    for (var i = 0; i < allItems.length; i++) {
      allItems[i] = allItems[i].copyWith(order: i);
    }

    final newQueue = List<SongUnit>.from(state.currentQueueSongs);
    final songUnit = newQueue.removeAt(oldIndex);
    newQueue.insert(newIndex, songUnit);

    var newCurrentIndex = metadata.currentIndex;
    if (newCurrentIndex == oldIndex) {
      newCurrentIndex = newIndex;
    } else if (oldIndex < newCurrentIndex && newIndex >= newCurrentIndex) {
      newCurrentIndex--;
    } else if (oldIndex > newCurrentIndex && newIndex <= newCurrentIndex) {
      newCurrentIndex++;
    }

    await updateActiveQueue(
      metadata.copyWith(items: allItems, currentIndex: newCurrentIndex),
    );

    final topLevelDisplaySongs = state.queueDisplayItems
        .where((e) => e.isSong && e.groupId == null)
        .toList();
    if (oldIndex < topLevelDisplaySongs.length &&
        newIndex < topLevelDisplaySongs.length) {
      final movedDisplay = topLevelDisplaySongs.removeAt(oldIndex);
      topLevelDisplaySongs.insert(newIndex, movedDisplay);

      final rebuilt = <QueueDisplayItem>[];
      var songCursor = 0;
      var flatIdx = 0;
      for (final item in state.queueDisplayItems) {
        if (item.isSong && item.groupId == null) {
          rebuilt.add(
            QueueDisplayItem.song(
              songUnit: topLevelDisplaySongs[songCursor].songUnit!,
              flatIndex: flatIdx,
              playlistItemId: topLevelDisplaySongs[songCursor].playlistItemId,
            ),
          );
          songCursor++;
          flatIdx++;
        } else if (item.isSong) {
          rebuilt.add(
            QueueDisplayItem.song(
              songUnit: item.songUnit!,
              flatIndex: flatIdx,
              playlistItemId: item.playlistItemId,
              groupId: item.groupId,
            ),
          );
          flatIdx++;
        } else {
          rebuilt.add(item);
        }
      }
      state = state.copyWith(queueDisplayItems: rebuilt);
    }

    state = state.copyWith(
      currentQueueSongs: newQueue,
      cachedCurrentIndex: newCurrentIndex,
    );
    await Future<void>.delayed(Duration.zero);
    suppressEvents = false;
  }

  // ==========================================================================
  // Queue Operations (from QueueOpsMixin)
  // ==========================================================================

  Future<bool> removeFromQueue(int index) async {
    if (index < 0 || index >= state.currentQueueSongs.length) return false;

    final aq = await getActiveQueue();
    if (aq?.metadata == null) return false;

    final metadata = aq!.metadata!;
    final wasCurrentlyPlaying = index == metadata.currentIndex;

    final displayItem = state.queueDisplayItems
        .where((d) => d.isSong && d.flatIndex == index)
        .firstOrNull;

    try {
      if (displayItem != null && displayItem.playlistItemId != null) {
        if (displayItem.groupId != null) {
          await tagRepository.removeItemFromCollection(
            displayItem.groupId!,
            displayItem.playlistItemId!,
          );
        } else {
          await tagRepository.removeItemFromCollection(
            state.activeQueueId,
            displayItem.playlistItemId!,
          );
        }
      } else {
        final su = state.currentQueueSongs[index];
        final topLevelItem = metadata.items.firstWhere(
          (i) => i.itemType == TagItemType.songUnit && i.targetId == su.id,
          orElse: () => throw StateError('Song not found in queue metadata'),
        );
        await tagRepository.removeItemFromCollection(
          state.activeQueueId,
          topLevelItem.id,
        );
      }
    } catch (e) {
      debugPrint('removeFromQueue: collection removal failed: $e');
    }

    var newIndex = metadata.currentIndex;
    if (index < newIndex) {
      newIndex--;
    } else if (index == newIndex) {
      if (newIndex >= state.currentQueueSongs.length - 1) {
        newIndex = state.currentQueueSongs.length - 2;
      }
    }
    if (newIndex < -1) newIndex = -1;

    final refreshedQueue = await getActiveQueue();
    if (refreshedQueue?.metadata != null) {
      await updateActiveQueue(
        refreshedQueue!.metadata!.copyWith(currentIndex: newIndex),
      );
    }

    await loadCurrentQueueSongs();
    await updateCachedValues();
    return wasCurrentlyPlaying;
  }

  Future<void> clearQueue() async {
    await clearCollection(state.activeQueueId);
  }

  /// Clears [collectionId].
  ///
  /// Declared (abstract) here because [clearQueue] calls it, but the
  /// implementation lives in `ItemCrudMixin`. Both mixins are applied to
  /// `TagNotifier`, and an abstract mixin declaration takes no part in member
  /// resolution, so the concrete `ItemCrudMixin.clearCollection` is what runs.
  ///
  /// It must not be reimplemented here: the previous copy silently returned
  /// when the collection did not exist (instead of surfacing
  /// "Collection not found"), left orphaned queue-only groups behind, and
  /// shadowed the canonical version outright.
  Future<void> clearCollection(String collectionId);

  Future<int> deduplicateQueue() async {
    if (state.currentQueueSongs.length <= 1) return 0;

    final aq = await getActiveQueue();
    if (aq?.metadata == null) return 0;

    final metadata = aq!.metadata!;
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

    var newIdx = metadata.currentIndex;
    if (currentSong != null) {
      newIdx = deduplicated.indexWhere((s) => s.id == currentSong.id);
      if (newIdx == -1 && deduplicated.isNotEmpty) newIdx = 0;
    } else if (newIdx >= deduplicated.length) {
      newIdx = deduplicated.length - 1;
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
        metadata.copyWith(items: newItems, currentIndex: newIdx),
      );
      await loadCurrentQueueSongs();
      await updateCachedValues();
    }

    return removedCount;
  }

  Future<List<Tag>> get allQueues async {
    final collections = await tagRepository.getCollections(
      includeGroups: false,
    );
    return collections.where((c) => c.isQueueCollection).toList();
  }

  // ==========================================================================
  // Playback Mode (from PlaybackControlMixin)
  // ==========================================================================

  void savePlaybackMode() {
    final modeStr = state.playbackMode.toString().split('.').last;
    playbackStateStorage.saveQueueState(
      currentQueueId: state.activeQueueId,
      repeatMode: modeStr,
      shuffleEnabled: false,
    );
  }

  Future<void> restorePlaybackMode() async {
    try {
      final storedState = await playbackStateStorage.getQueueState();
      final modeStr = storedState['repeatMode'] as String? ?? 'sequential';
      PlaybackMode mode;
      switch (modeStr) {
        case 'sequential':
          mode = PlaybackMode.sequential;
          break;
        case 'repeatAll':
          mode = PlaybackMode.repeatAll;
          break;
        case 'repeatOne':
          mode = PlaybackMode.repeatOne;
          break;
        case 'random':
          mode = PlaybackMode.random;
          break;
        default:
          mode = PlaybackMode.sequential;
      }
      state = state.copyWith(playbackMode: mode);
    } catch (e) {
      debugPrint('Failed to restore playback mode: $e');
    }
  }

  void setPlaybackMode(PlaybackMode mode) async {
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    if (metadata.removeAfterPlay &&
        (mode == PlaybackMode.repeatAll || mode == PlaybackMode.repeatOne)) {
      return;
    }
    state = state.copyWith(playbackMode: mode);
    savePlaybackMode();
  }

  void setRemoveAfterPlay(bool value) async {
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    PlaybackMode? newMode;
    if (value &&
        (state.playbackMode == PlaybackMode.repeatAll ||
            state.playbackMode == PlaybackMode.repeatOne)) {
      newMode = PlaybackMode.sequential;
    }
    await updateActiveQueue(metadata.copyWith(removeAfterPlay: value));
    await updateCachedValues();
    if (newMode != null) {
      state = state.copyWith(playbackMode: newMode);
    }
  }

  // ==========================================================================
  // Queue Switch & Duplicate (from PlaybackControlMixin)
  // ==========================================================================

  Future<void> switchQueue(
    String queueId, {
    required PlayerNotifier playerVM,
    String? roomId,
  }) async {
    try {
      if (queueId == state.activeQueueId) return;

      final targetQueue = await tagRepository.getCollectionTag(queueId);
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
        final songToPlay = state.currentQueueSongs[targetMetadata.currentIndex];
        await playerVM.play(songToPlay);

        var attempts = 0;
        while (attempts < 20 &&
            playerVM.status != PlaybackStatus.playing &&
            playerVM.status != PlaybackStatus.paused) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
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
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  // ==========================================================================
  // Navigation (from PlaybackControlMixin)
  // ==========================================================================

  Future<SongUnit?> advanceToNext() async {
    if (state.currentQueueSongs.isEmpty) return null;
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return null;
    final metadata = aq!.metadata!;
    final queueLength = state.currentQueueSongs.length;

    // The Rust policy owns the advance rules: sequential stops at the end,
    // repeat-all wraps, repeat-one holds, random excludes the current item.
    final nextIndex = defaultPlaybackPolicy.nextQueueIndex(
      mode: switch (state.playbackMode) {
        PlaybackMode.sequential => PlaybackQueueMode.sequential,
        PlaybackMode.repeatAll => PlaybackQueueMode.repeatAll,
        PlaybackMode.repeatOne => PlaybackQueueMode.repeatOne,
        PlaybackMode.random => PlaybackQueueMode.random,
      },
      currentIndex: metadata.currentIndex,
      queueLength: queueLength,
      // Random mode only needs a roll when there is something to choose from;
      // the policy maps [0, len-2] onto every index except the current one.
      randomRoll: state.playbackMode == PlaybackMode.random && queueLength > 1
          ? random.nextInt(queueLength - 1)
          : null,
    );
    if (nextIndex == null) return null;

    await updateActiveQueue(metadata.copyWith(currentIndex: nextIndex));
    await updateCachedValues();
    return currentSongUnit;
  }

  Future<void> previous() async {
    if (state.currentQueueSongs.isEmpty) return;
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    var newIndex = metadata.currentIndex;

    switch (state.playbackMode) {
      case PlaybackMode.sequential:
      case PlaybackMode.repeatOne:
        if (hasPrevious) newIndex--;
        break;
      case PlaybackMode.repeatAll:
        newIndex =
            (newIndex - 1 + state.currentQueueSongs.length) %
            state.currentQueueSongs.length;
        break;
      case PlaybackMode.random:
        if (state.currentQueueSongs.length > 1) {
          do {
            newIndex = random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
        break;
    }

    await updateActiveQueue(metadata.copyWith(currentIndex: newIndex));
    await updateCachedValues();
  }

  Future<void> jumpTo(int index) async {
    if (index < 0 || index >= state.currentQueueSongs.length) return;
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    await updateActiveQueue(aq!.metadata!.copyWith(currentIndex: index));
    await updateCachedValues();
  }

  Future<void> next() async {
    await advanceToNext();
  }

  void updatePlaybackPosition(Duration position, bool isPlaying) async {
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    await updateActiveQueue(
      metadata.copyWith(
        playbackPositionMs: position.inMilliseconds,
        wasPlaying: isPlaying,
      ),
    );
    await updateCachedValues();
  }

  Future<void> playAndMoveToNext() async {
    await ensureQueuePopulated();
    final nextSong = await advanceToNext();
    if (nextSong != null) {
      await playerNotifier.play(nextSong);
    }
  }

  Future<void> playAndMoveToPrevious() async {
    await ensureQueuePopulated();
    if (state.currentQueueSongs.isEmpty) return;

    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    var newIndex = metadata.currentIndex;

    switch (state.playbackMode) {
      case PlaybackMode.sequential:
      case PlaybackMode.repeatOne:
        if (hasPrevious) {
          newIndex--;
        } else {
          return;
        }
        break;
      case PlaybackMode.repeatAll:
        newIndex =
            (newIndex - 1 + state.currentQueueSongs.length) %
            state.currentQueueSongs.length;
        break;
      case PlaybackMode.random:
        if (state.currentQueueSongs.length > 1) {
          do {
            newIndex = random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
        break;
    }

    await updateActiveQueue(metadata.copyWith(currentIndex: newIndex));
    await updateCachedValues();

    final previousSong = currentSongUnit;
    if (previousSong != null) {
      await playerNotifier.play(previousSong);
    }
  }

  void setPlayerViewModel(PlayerNotifier pvm) {
    // Already set via build()
  }
}
