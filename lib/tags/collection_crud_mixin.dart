import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../library/library_repository.dart';
import '../models/song_unit.dart';
import '../models/tag_extensions.dart';
import '../settings/settings_repository.dart';
import 'tag_repository.dart';
import 'tag_view_model.dart' show TagState;

mixin CollectionCrudMixin on Notifier<TagState> {
  TagRepository get tagRepository;
  LibraryRepository get libraryRepository;
  SettingsRepository get settingsRepository;
  Uuid get uuid;

  // ---------------------------------------------------------------------------
  // Collection CRUD
  // ---------------------------------------------------------------------------

  Future<Tag> createCollection(
    String name, {
    String? parentId,
    bool isGroup = false,
    bool isQueue = false,
  }) async {
    try {
      state = state.copyWith(error: null);
      final tag = await tagRepository.createCollection(
        name,
        parentId: parentId,
        isGroup: isGroup,
        isQueue: isQueue,
      );
      return tag;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      rethrow;
    }
  }

  Future<Tag?> createNestedGroup(String parentCollectionId, String name,
      {int? insertIndex}) async {
    try {
      state = state.copyWith(error: null);
      final parentTag =
          await tagRepository.getCollectionTag(parentCollectionId);
      if (parentTag == null || !parentTag.isCollection) {
        state = state.copyWith(error: 'Parent collection not found');
        return null;
      }

      final group = await tagRepository.createCollection(
        name,
        parentId: parentCollectionId,
        isGroup: true,
      );

      final metadata = parentTag.metadata!;
      final nextOrder = metadata.items.isEmpty
          ? 0
          : metadata.items.map((i) => i.order).reduce((a, b) => a > b ? a : b) +
              1;

      final newItem = TagItem(
        id: uuid.v4(),
        itemType: TagItemType.tagReference,
        targetId: group.id,
        order: nextOrder,
        inheritLock: true,
      );

      await tagRepository.addItemToCollection(parentCollectionId, newItem);

      if (insertIndex != null) {
        final freshParent =
            await tagRepository.getCollectionTag(parentCollectionId);
        if (freshParent?.metadata != null) {
          final items = List<TagItem>.from(freshParent!.metadata!.items)
            ..sort((a, b) => a.order.compareTo(b.order));
          final addedIndex = items.lastIndexWhere(
            (i) =>
                i.targetId == group.id &&
                i.itemType == TagItemType.tagReference,
          );
          if (addedIndex >= 0) {
            final addedItem = items.removeAt(addedIndex);
            final clampedIdx = insertIndex.clamp(0, items.length);
            items.insert(clampedIdx, addedItem);
            await tagRepository.reorderCollectionItems(
              parentCollectionId,
              items.map((i) => i.id).toList(),
            );
          }
        }
      }

      await loadAllTags();
      await loadCurrentQueueSongs();
      await updateCachedValues();
      return group;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return null;
    }
  }

  Future<void> reorderPlaylists(List<String> playlistIds) async {
    try {
      state = state.copyWith(error: null);
      for (var i = 0; i < playlistIds.length; i++) {
        final tag = await tagRepository.getCollectionTag(playlistIds[i]);
        if (tag != null && tag.isCollection) {
          final updated = tag.copyWith(
            metadata: tag.metadata?.copyWith(displayOrder: i),
          );
          await tagRepository.updateTag(updated);
        }
      }
      await loadAllTags();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<List<Tag>> getCollections({
    bool includeGroups = true,
    bool includeQueues = true,
  }) async {
    try {
      final collections = await tagRepository.getCollections(
        includeGroups: includeGroups,
      );
      if (!includeQueues) {
        return collections.where((c) => !c.isActiveQueue).toList();
      }
      return collections;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return [];
    }
  }

  Future<void> createPlaylist(String name) async {
    try {
      state = state.copyWith(error: null);
      await tagRepository.createCollection(name);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> addToPlaylist(String playlistId, String songUnitId) async {
    await addSongUnitToCollection(playlistId, songUnitId);
  }

  Future<void> addSongUnitToCollection(
    String collectionId,
    String songUnitId,
  ) async {
    try {
      state = state.copyWith(error: null);
      final collectionTag =
          await tagRepository.getCollectionTag(collectionId);
      if (collectionTag == null || !collectionTag.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        return;
      }
      final songUnit = await libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return;
      }

      final metadata =
          collectionTag.metadata ?? TagMetadataExtensions.empty();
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

      await tagRepository.addItemToPlaylist(collectionId, item);

      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await updateCachedValues();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> addCollectionReference(
      String parentId, String targetId) async {
    try {
      state = state.copyWith(error: null);
      if (await _wouldCreateCircularReference(parentId, targetId)) {
        state = state.copyWith(
          error: 'Cannot add collection: would create circular reference',
        );
        return;
      }

      final parentTag = await tagRepository.getCollectionTag(parentId);
      if (parentTag == null || !parentTag.isCollection) {
        state = state.copyWith(error: 'Parent collection not found');
        return;
      }

      final metadata =
          parentTag.metadata ?? TagMetadataExtensions.empty();
      final nextOrder = metadata.items.isEmpty
          ? 0
          : metadata.items.map((i) => i.order).reduce((a, b) => a > b ? a : b) +
              1;

      final item = TagItem(
        id: uuid.v4(),
        itemType: TagItemType.tagReference,
        targetId: targetId,
        order: nextOrder,
        inheritLock: true,
      );

      await tagRepository.addItemToPlaylist(parentId, item);

      if (parentId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await updateCachedValues();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> removeFromCollection(
      String collectionId, String itemId) async {
    try {
      state = state.copyWith(error: null);
      await tagRepository.removeItemFromPlaylist(collectionId, itemId);
      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await updateCachedValues();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<bool> _wouldCreateCircularReference(
    String parentId,
    String targetId,
  ) async {
    if (parentId == targetId) return true;
    final visited = <String>{};
    return _checkCircularReference(targetId, parentId, visited);
  }

  Future<bool> _checkCircularReference(
    String currentId,
    String searchForId,
    Set<String> visited,
  ) async {
    if (visited.contains(currentId)) return false;
    visited.add(currentId);

    final tag = await tagRepository.getCollectionTag(currentId);
    if (tag == null || !tag.isCollection) return false;

    final metadata = tag.metadata;
    if (metadata == null) return false;

    for (final item in metadata.items) {
      if (item.itemType == TagItemType.tagReference) {
        if (item.targetId == searchForId) return true;
        if (await _checkCircularReference(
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

  Future<void> toggleLock(String collectionId) async {
    try {
      state = state.copyWith(error: null);
      final tag = await tagRepository.getCollectionTag(collectionId);
      if (tag == null || !tag.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        return;
      }
      final metadata = tag.metadata ?? TagMetadataExtensions.empty();
      await tagRepository.setPlaylistLock(collectionId, !metadata.isLocked);
      await loadCurrentQueueSongs();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  // ---------------------------------------------------------------------------
  // Collection Reorder
  // ---------------------------------------------------------------------------

  Future<void> reorderCollection(
    String collectionId,
    int oldIndex,
    int newIndex,
  ) async {
    if (oldIndex == newIndex) return;
    try {
      state = state.copyWith(error: null);
      suppressEvents = true;

      final collection =
          await tagRepository.getCollectionTag(collectionId);
      if (collection == null || !collection.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        suppressEvents = false;
        return;
      }

      final metadata = collection.metadata!;
      final items = List<TagItem>.from(metadata.items);
      final removedItem = items.removeAt(oldIndex);
      items.insert(newIndex, removedItem);
      for (var i = 0; i < items.length; i++) {
        items[i] = items[i].copyWith(order: i);
      }

      final updatedTag = collection.copyWith(
        metadata: metadata.copyWith(items: items),
      );
      await tagRepository.updateTag(updatedTag);
      await loadTagsSilent();

      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await updateCachedValues();
      }

      await Future<void>.delayed(Duration.zero);
      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> reorderWithinCollection(
    String collectionId,
    String songUnitId,
    int newIndex,
  ) async {
    try {
      state = state.copyWith(error: null);
      suppressEvents = true;

      final collection =
          await tagRepository.getCollectionTag(collectionId);
      if (collection == null || !collection.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        suppressEvents = false;
        return;
      }

      final metadata = collection.metadata!;
      final items = List<TagItem>.from(metadata.items);

      final oldIndex = items.indexWhere(
        (item) =>
            item.itemType == TagItemType.songUnit &&
            item.targetId == songUnitId,
      );
      if (oldIndex < 0) {
        debugPrint(
            'reorderWithinCollection: song "$songUnitId" not found in "$collectionId"');
        suppressEvents = false;
        return;
      }
      if (oldIndex == newIndex) {
        suppressEvents = false;
        return;
      }

      final item = items.removeAt(oldIndex);
      final adjustedIndex = newIndex > oldIndex ? newIndex - 1 : newIndex;
      items.insert(adjustedIndex.clamp(0, items.length), item);

      final orderedIds = items.map((i) => i.id).toList();
      await tagRepository.reorderCollectionItems(collectionId, orderedIds);
      await loadTagsSilent();

      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await updateCachedValues();
      }

      await Future<void>.delayed(Duration.zero);
      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> reorderCollectionByIds(
    String collectionId,
    List<String> orderedItemIds,
  ) async {
    try {
      state = state.copyWith(error: null);
      suppressEvents = true;
      await tagRepository.reorderCollectionItems(
          collectionId, orderedItemIds);
      final freshTag =
          await tagRepository.getCollectionTag(collectionId);
      if (freshTag != null) {
        final idx = state.allTags.indexWhere((t) => t.id == collectionId);
        if (idx != -1) {
          final updatedAll = [...state.allTags];
          updatedAll[idx] = freshTag;
          state = state.copyWith(allTags: updatedAll);
          recategorizeTags();
        }
      }
      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await updateCachedValues();
      }
      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> reorderGroupItems(
    String groupId,
    List<String> orderedItemIds,
  ) async {
    try {
      state = state.copyWith(error: null);
      suppressEvents = true;
      await tagRepository.reorderCollectionItems(groupId, orderedItemIds);
      final freshTag = await tagRepository.getCollectionTag(groupId);
      if (freshTag != null) {
        final idx = state.allTags.indexWhere((t) => t.id == groupId);
        if (idx != -1) {
          final updatedAll = [...state.allTags];
          updatedAll[idx] = freshTag;
          state = state.copyWith(allTags: updatedAll);
          recategorizeTags();
        }
      }
      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> recomputeDisplayOrders(String collectionId) async {
    final tag = await tagRepository.getCollectionTag(collectionId);
    if (tag == null || !tag.isCollection) return;
    final metadata = tag.metadata;
    if (metadata == null || metadata.items.isEmpty) return;

    final sortedItems = List<TagItem>.from(metadata.items)
      ..sort((a, b) => a.order.compareTo(b.order));

    final reorderedIds = sortedItems.map((i) => i.id).toList();
    await tagRepository.reorderCollectionItems(
        collectionId, reorderedIds);
  }

  // ---------------------------------------------------------------------------
  // Shuffle / Deduplicate / Clear
  // ---------------------------------------------------------------------------

  Future<void> shuffle(String collectionId) async {
    try {
      state = state.copyWith(error: null);
      final currentSong = currentSongUnit;
      await tagRepository.shuffleCollection(
        collectionId,
        currentSongId: currentSong?.id,
      );

      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await updateCachedValues();
      }
    } catch (e, stackTrace) {
      debugPrint('TagNotifier: shuffle() - caught exception: $e');
      debugPrint('TagNotifier: shuffle() - stack trace: $stackTrace');
      state = state.copyWith(error: e.toString());
    }
  }

  Future<int> deduplicate(String collectionId) async {
    try {
      state = state.copyWith(error: null);
      final removedCount =
          await tagRepository.deduplicateCollection(collectionId);

      if (removedCount > 0) {
        if (collectionId == state.activeQueueId) {
          await loadCurrentQueueSongs();
          await updateCachedValues();
        }
      }

      return removedCount;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return 0;
    }
  }

  Future<void> clearCollection(String collectionId) async {
    try {
      state = state.copyWith(error: null);
      final collection =
          await tagRepository.getCollectionTag(collectionId);
      if (collection == null || !collection.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        return;
      }

      final metadata = collection.metadata!;

      if (metadata.isQueue) {
        await _recursivelyDeleteQueueOnlyGroups(
            collectionId, metadata.items);
        await loadAllTags();
      }

      final clearedMetadata =
          metadata.copyWith(items: [], currentIndex: -1);
      await tagRepository.updateCollectionMetadata(
          collectionId, clearedMetadata);

      if (collectionId == state.activeQueueId) {
        state = state.copyWith(
          currentQueueSongs: [],
          queueDisplayItems: [],
        );
        await updateCachedValues();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> _recursivelyDeleteQueueOnlyGroups(
    String queueId,
    List<TagItem> items,
  ) async {
    for (final item in items) {
      if (item.itemType == TagItemType.tagReference) {
        final groupId = item.targetId;
        final groupTag = await tagRepository.getCollectionTag(groupId);
        if (groupTag != null && groupTag.isGroup) {
          final groupMetadata = groupTag.metadata;
          if (groupMetadata != null &&
              groupMetadata.items.isNotEmpty) {
            await _recursivelyDeleteQueueOnlyGroups(
                groupId, groupMetadata.items);
          }
          final isOnlyReferencedHere =
              await _isGroupOnlyReferencedInCollection(
                  groupId, queueId);
          if (isOnlyReferencedHere) {
            debugPrint(
                'Deleting queue-only group: ${groupTag.name} ($groupId)');
            await tagRepository.deleteTag(groupId);
          }
        }
      }
    }
  }

  Future<bool> _isGroupOnlyReferencedInCollection(
    String groupId,
    String collectionId,
  ) async {
    final allCollections =
        state.allTags.where((t) => t.isCollection).toList();
    var referenceCount = 0;
    for (final collection in allCollections) {
      if (collection.metadata == null) continue;
      final hasReference = await _collectionReferencesGroup(
        collection.id,
        groupId,
        collection.metadata!.items,
      );
      if (hasReference) {
        referenceCount++;
        if (referenceCount > 1) return false;
      }
    }
    return referenceCount == 1;
  }

  Future<bool> _collectionReferencesGroup(
    String collectionId,
    String groupId,
    List<TagItem> items,
  ) async {
    for (final item in items) {
      if (item.itemType == TagItemType.tagReference) {
        if (item.targetId == groupId) return true;
        final nestedGroup =
            await tagRepository.getCollectionTag(item.targetId);
        if (nestedGroup?.metadata != null) {
          final hasReference = await _collectionReferencesGroup(
            item.targetId,
            groupId,
            nestedGroup!.metadata!.items,
          );
          if (hasReference) return true;
        }
      }
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // Resolve / Dissolve
  // ---------------------------------------------------------------------------

  Future<List<SongUnit>> resolveContent(
    String collectionId, {
    int depth = 0,
  }) async {
    if (depth > 10) {
      debugPrint('Max collection nesting depth reached');
      return [];
    }

    final tag = await tagRepository.getCollectionTag(collectionId);
    if (tag == null || !tag.isCollection) return [];

    final metadata = tag.metadata;
    if (metadata == null) return [];

    final result = <SongUnit>[];

    for (final item in metadata.items) {
      switch (item.itemType) {
        case TagItemType.songUnit:
          final songUnit =
              await libraryRepository.getSongUnit(item.targetId);
          if (songUnit != null) result.add(songUnit);
          break;
        case TagItemType.tagReference:
          final nestedSongs = await resolveContent(
            item.targetId,
            depth: depth + 1,
          );
          result.addAll(nestedSongs);
          break;
      }
    }

    return result;
  }

  // ==========================================================================
  // These methods are used by NavigationMixin but defined here since they
  // deal with collection-level operations.
  // ==========================================================================

  Future<void> dissolveGroup(
      String parentCollectionId, String groupId) async {
    try {
      state = state.copyWith(error: null);
      suppressEvents = true;

      final actualParentId =
          await resolveParentForGroup(parentCollectionId, groupId);
      if (actualParentId == null) {
        suppressEvents = false;
        return;
      }

      final parent =
          await tagRepository.getCollectionTag(actualParentId);
      if (parent == null || !parent.isCollection) {
        suppressEvents = false;
        return;
      }

      final parentMeta = parent.metadata!;
      final items = List<TagItem>.from(parentMeta.items);

      final groupRefIndex = items.indexWhere(
        (i) =>
            i.itemType == TagItemType.tagReference &&
            i.targetId == groupId,
      );
      if (groupRefIndex == -1) {
        suppressEvents = false;
        return;
      }

      final groupTag = await tagRepository.getCollectionTag(groupId);
      if (groupTag == null || groupTag.metadata == null) {
        suppressEvents = false;
        return;
      }

      final groupItems = groupTag.metadata!.items;
      items.removeAt(groupRefIndex);

      for (var i = 0; i < groupItems.length; i++) {
        items.insert(
          groupRefIndex + i,
          TagItem(
            id: uuid.v4(),
            itemType: groupItems[i].itemType,
            targetId: groupItems[i].targetId,
            order: groupRefIndex + i,
            inheritLock: groupItems[i].inheritLock,
          ),
        );
      }

      for (var i = 0; i < items.length; i++) {
        items[i] = items[i].copyWith(order: i);
      }

      final updatedMetadata = parentMeta.copyWith(
        items: items,
        updatedAt: DateTime.now(),
      );
      await tagRepository.updateCollectionMetadata(
          actualParentId, updatedMetadata);

      if (!await isReferencedByOtherCollections(groupId,
          excludeCollectionId: actualParentId)) {
        await tagRepository.deleteTag(groupId);
      }

      await loadTagsSilent();
      await loadCurrentQueueSongs();
      await updateCachedValues();

      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<bool> isReferencedByOtherCollections(
    String groupId, {
    required String excludeCollectionId,
  }) async {
    final allTags = await tagRepository.getAllTags();
    for (final tag in allTags) {
      if (tag.id == excludeCollectionId) continue;
      if (!tag.isCollection) continue;
      final items = tag.metadata?.items ?? [];
      for (final item in items) {
        if (item.itemType == TagItemType.tagReference &&
            item.targetId == groupId) {
          return true;
        }
      }
    }
    return false;
  }

  // ==========================================================================
  // Abstract declarations for methods from other mixins
  // ==========================================================================

  Future<void> loadAllTags();
  Future<void> loadTagsSilent();
  Future<void> loadCurrentQueueSongs();
  Future<void> updateCachedValues();
  void recategorizeTags();
  SongUnit? get currentSongUnit;
  bool get suppressEvents;
  set suppressEvents(bool value);
  Future<String?> resolveParentForGroup(String parentCollectionId, String groupId);
}
