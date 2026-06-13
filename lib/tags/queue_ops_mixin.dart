import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../library/library_repository.dart';
import '../models/song_unit.dart';
import '../models/tag_extensions.dart';
import '../sharing/sharing_client.dart';
import 'tag_repository.dart';
import 'tag_view_model.dart' show TagState, QueueDisplayItem;

mixin QueueOpsMixin on Notifier<TagState> {
  TagRepository get tagRepository;
  LibraryRepository get libraryRepository;
  SharingClient? get sharingClient;
  Uuid get uuid;

  // ---------------------------------------------------------------------------
  // Queue Display Building
  // ---------------------------------------------------------------------------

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
          displayItems.add(QueueDisplayItem.song(
            songUnit: songUnit,
            flatIndex: songUnits.length,
            playlistItemId: item.id,
            isRemote: songUnit.isRemote,
          ));
          songUnits.add(songUnit);
        }
      } else if (item.itemType == TagItemType.tagReference) {
        final groupDisplayItem =
            await buildGroupDisplayItem(item.targetId, songUnits);
        if (groupDisplayItem != null) {
          displayItems.add(groupDisplayItem);
          addFlatSongsFromGroup(
              groupDisplayItem, displayItems, item.targetId);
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
        final songUnit =
            await getSongUnitFromLocalOrRemote(item.targetId);
        if (songUnit != null) {
          subItems.add(QueueDisplayItem.song(
            songUnit: songUnit,
            flatIndex: flatSongList.length,
            playlistItemId: item.id,
            groupId: groupId,
            isRemote: songUnit.isRemote,
          ));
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
        displayItems.add(QueueDisplayItem.song(
          songUnit: sub.songUnit!,
          flatIndex: sub.flatIndex,
          playlistItemId: sub.playlistItemId,
          groupId: sub.groupId,
          isRemote: sub.isRemote,
        ));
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
        final songUnit =
            await getSongUnitFromLocalOrRemote(item.targetId);
        if (songUnit != null) {
          displayItems.add(QueueDisplayItem.song(
            songUnit: songUnit,
            flatIndex: songUnits.length,
            playlistItemId: item.id,
            isRemote: songUnit.isRemote,
          ));
          songUnits.add(songUnit);
        }
      } else if (item.itemType == TagItemType.tagReference) {
        final groupDisplayItem =
            await buildGroupDisplayItem(item.targetId, songUnits);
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

  // ---------------------------------------------------------------------------
  // Queue Reorder
  // ---------------------------------------------------------------------------

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (oldIndex < 0 ||
        oldIndex >= state.currentQueueSongs.length) {
      return;
    }
    if (newIndex < 0 ||
        newIndex >= state.currentQueueSongs.length) {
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
    final allItems = List<TagItem>.from(metadata.items)
      ..remove(movedItem);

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
    } else if (oldIndex < newCurrentIndex &&
        newIndex >= newCurrentIndex) {
      newCurrentIndex--;
    } else if (oldIndex > newCurrentIndex &&
        newIndex <= newCurrentIndex) {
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
          rebuilt.add(QueueDisplayItem.song(
            songUnit: topLevelDisplaySongs[songCursor].songUnit!,
            flatIndex: flatIdx,
            playlistItemId:
                topLevelDisplaySongs[songCursor].playlistItemId,
          ));
          songCursor++;
          flatIdx++;
        } else if (item.isSong) {
          rebuilt.add(QueueDisplayItem.song(
            songUnit: item.songUnit!,
            flatIndex: flatIdx,
            playlistItemId: item.playlistItemId,
            groupId: item.groupId,
          ));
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

  // ---------------------------------------------------------------------------
  // Queue Operations
  // ---------------------------------------------------------------------------

  Future<bool> removeFromQueue(int index) async {
    if (index < 0 || index >= state.currentQueueSongs.length) return false;

    final aq = await getActiveQueue();
    if (aq?.metadata == null) return false;

    final metadata = aq!.metadata!;
    final wasCurrentlyPlaying = index == metadata.currentIndex;

    final displayItem = state.queueDisplayItems
        .where((d) => d.isSong && d.flatIndex == index)
        .firstOrNull;

    // Best-effort removal from the Rust collection. The item may already be
    // gone (e.g. guest-initiated remote removal, stale metadata). Catch and
    // continue so the queue state is still updated.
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
          (i) =>
              i.itemType == TagItemType.songUnit && i.targetId == su.id,
          orElse: () => throw StateError('Song not found in queue metadata'),
        );
        await tagRepository.removeItemFromCollection(
          state.activeQueueId,
          topLevelItem.id,
        );
      }
    } catch (e) {
      debugPrint('removeFromQueue: collection removal failed (item may already be gone): $e');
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
  // Abstract declarations for methods from other mixins
  // ==========================================================================

  Future<Tag?> getActiveQueue();
  Future<void> updateActiveQueue(TagMetadata updatedMetadata);
  Future<SongUnit?> getSongUnitFromLocalOrRemote(String songUnitId);
  Future<void> updateCachedValues();
  Future<void> clearCollection(String collectionId);
  SongUnit? get currentSongUnit;
  bool get suppressEvents;
  set suppressEvents(bool value);
}
