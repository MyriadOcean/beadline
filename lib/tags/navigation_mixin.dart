import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/tag_extensions.dart';
import 'tag_repository.dart';
import 'tag_view_model.dart' show TagState;

mixin NavigationMixin on Notifier<TagState> {
  TagRepository get tagRepository;
  Uuid get uuid;
  bool get suppressEvents;
  set suppressEvents(bool value);

  // ==========================================================================
  // Abstract declarations for methods from other mixins
  // ==========================================================================

  Future<void> loadCurrentQueueSongs();
  Future<void> updateCachedValues();
  Future<Tag?> getActiveQueue();
  Future<void> recomputeDisplayOrders(String collectionId);
  Future<void> loadTagsSilent();
  Future<bool> isReferencedByOtherCollections(
    String groupId, {
    required String excludeCollectionId,
  });

  // ---------------------------------------------------------------------------
  // Add Collection to Queue
  // ---------------------------------------------------------------------------

  Future<Tag?> addCollectionToQueue(
    String collectionId, {
    bool? overrideLock,
  }) async {
    try {
      state = state.copyWith(error: null);
      final sourceCollection = await tagRepository.getCollectionTag(
        collectionId,
      );
      if (sourceCollection == null || !sourceCollection.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        return null;
      }

      final sourceItems = await tagRepository.getCollectionItems(collectionId);
      if (sourceItems.isEmpty) {
        state = state.copyWith(error: 'Collection is empty');
        return null;
      }

      final lockState = overrideLock ?? sourceCollection.isLocked;

      final group = await tagRepository.createCollection(
        sourceCollection.name,
        parentId: state.activeQueueId,
        isGroup: true,
      );

      if (lockState) {
        await tagRepository.setCollectionLock(group.id, true);
      }

      final copiedCount = await tagRepository.deepCopyCollection(
        collectionId,
        group.id,
      );

      if (copiedCount == 0) {
        await tagRepository.deleteTag(group.id);
        state = state.copyWith(error: 'Collection is empty');
        return null;
      }

      final aq = await getActiveQueue();
      if (aq?.metadata == null) return null;

      final metadata = aq!.metadata!;
      final nextOrder = metadata.items.isEmpty
          ? 0
          : metadata.items.map((i) => i.order).reduce((a, b) => a > b ? a : b) +
                1;

      final groupRef = TagItem(
        id: uuid.v4(),
        itemType: TagItemType.tagReference,
        targetId: group.id,
        order: nextOrder,
        inheritLock: true,
      );

      await tagRepository.addItemToCollection(state.activeQueueId, groupRef);

      await loadCurrentQueueSongs();
      await updateCachedValues();

      return await tagRepository.getCollectionTag(group.id);
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return null;
    }
  }

  Future<int> addCollectionItemsToQueue(String collectionId) async {
    try {
      state = state.copyWith(error: null);
      final addedCount = await tagRepository.deepCopyCollection(
        collectionId,
        state.activeQueueId,
      );

      if (addedCount == 0) {
        state = state.copyWith(error: 'Collection is empty');
        return 0;
      }

      await loadCurrentQueueSongs();
      await updateCachedValues();
      return addedCount;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return 0;
    }
  }

  // ---------------------------------------------------------------------------
  // Remove Group from Queue
  // ---------------------------------------------------------------------------

  Future<void> removeGroupFromQueue(
    String parentCollectionId,
    String groupId,
  ) async {
    try {
      state = state.copyWith(error: null);
      suppressEvents = true;

      final actualParentId = await resolveParentForGroup(
        parentCollectionId,
        groupId,
      );
      if (actualParentId == null) {
        state = state.copyWith(
          error: 'Group reference not found in any parent',
        );
        suppressEvents = false;
        return;
      }

      final parent = await tagRepository.getCollectionTag(actualParentId);
      if (parent == null || !parent.isCollection) {
        suppressEvents = false;
        return;
      }

      final parentMeta = parent.metadata!;
      final refItem = parentMeta.items.firstWhere(
        (i) => i.itemType == TagItemType.tagReference && i.targetId == groupId,
        orElse: () => throw StateError('Group reference not found'),
      );

      await tagRepository.removeItemFromCollection(actualParentId, refItem.id);

      if (!await isReferencedByOtherCollections(
        groupId,
        excludeCollectionId: actualParentId,
      )) {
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

  Future<String?> resolveParentForGroup(
    String parentCollectionId,
    String groupId,
  ) async {
    final parent = await tagRepository.getCollectionTag(parentCollectionId);
    if (parent != null && parent.metadata != null) {
      final hasRef = parent.metadata!.items.any(
        (i) => i.itemType == TagItemType.tagReference && i.targetId == groupId,
      );
      if (hasRef) return parentCollectionId;
    }

    final groupTag = await tagRepository.getCollectionTag(groupId);
    if (groupTag?.parentId != null) {
      final realParent = await tagRepository.getCollectionTag(
        groupTag!.parentId!,
      );
      if (realParent != null && realParent.metadata != null) {
        final hasRef = realParent.metadata!.items.any(
          (i) =>
              i.itemType == TagItemType.tagReference && i.targetId == groupId,
        );
        if (hasRef) return groupTag.parentId;
      }
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // Find Helpers
  // ---------------------------------------------------------------------------

  Future<TagItem?> findTagItem(String collectionId, String itemId) async {
    final tag = await tagRepository.getCollectionTag(collectionId);
    if (tag == null || !tag.isCollection) return null;
    final items = tag.metadata?.items ?? [];
    try {
      return items.firstWhere((i) => i.id == itemId);
    } catch (_) {
      return null;
    }
  }

  Future<String?> findContainingCollection(
    String parentCollectionId,
    String itemId, {
    int depth = 0,
  }) async {
    if (depth > 10) return null;
    final parentItem = await findTagItem(parentCollectionId, itemId);
    if (parentItem != null) return parentCollectionId;

    final parentTag = await tagRepository.getCollectionTag(parentCollectionId);
    if (parentTag == null || !parentTag.isCollection) return null;
    final items = parentTag.metadata?.items ?? [];
    for (final item in items) {
      if (item.itemType == TagItemType.tagReference) {
        final refTag = await tagRepository.getCollectionTag(item.targetId);
        if (refTag != null && refTag.isGroup) {
          final found = await findContainingCollection(
            item.targetId,
            itemId,
            depth: depth + 1,
          );
          if (found != null) return found;
        }
      }
    }
    return null;
  }

  /// Recursively locates a song [TagItem] under [parentCollectionId].
  ///
  /// The two drag-and-drop UIs disagree on which identifier they carry:
  /// `queue_list_tile` sends the [TagItem] id (`DragPayload.itemId`, set from
  /// `item.playlistItem.id`) while `collection_list_view` sends the SongUnit
  /// id (`CollectionDragData.songUnitId`, set from `song.id`). Matching only
  /// `targetId` meant every drag out of the queue view failed with
  /// "Item not found in collection", so either identifier is accepted here.
  Future<(String, TagItem)?> findTagItemAnywhere(
    String parentCollectionId,
    String itemIdOrTargetId, {
    int depth = 0,
  }) async {
    if (depth > 10) return null;
    final parentTag = await tagRepository.getCollectionTag(parentCollectionId);
    if (parentTag == null || !parentTag.isCollection) return null;
    final parentItems = parentTag.metadata?.items ?? [];

    for (final pi in parentItems) {
      if (pi.itemType == TagItemType.songUnit &&
          (pi.id == itemIdOrTargetId || pi.targetId == itemIdOrTargetId)) {
        return (parentCollectionId, pi);
      }
    }

    for (final pi in parentItems) {
      if (pi.itemType == TagItemType.tagReference) {
        final groupTag = await tagRepository.getCollectionTag(pi.targetId);
        if (groupTag != null && groupTag.isGroup) {
          final result = await findTagItemAnywhere(
            pi.targetId,
            itemIdOrTargetId,
            depth: depth + 1,
          );
          if (result != null) return result;
        }
      }
    }

    return null;
  }

  // ---------------------------------------------------------------------------
  // Move Song Unit
  // ---------------------------------------------------------------------------

  Future<void> moveSongUnitToGroup(
    String collectionId,
    String songUnitItemId,
    String targetGroupId, {
    int? insertIndex,
  }) async {
    try {
      state = state.copyWith(error: null);
      suppressEvents = true;

      final result = await findTagItemAnywhere(collectionId, songUnitItemId);

      if (result == null) {
        debugPrint(
          'moveSongUnitToGroup: song "$songUnitItemId" not found in "$collectionId"',
        );
        state = state.copyWith(error: 'Item not found in collection');
        suppressEvents = false;
        return;
      }

      final sourceCollectionId = result.$1;
      final item = result.$2;
      final targetId = item.targetId;
      final actualItemId = item.id;

      await tagRepository.removeItemFromCollection(
        sourceCollectionId,
        actualItemId,
      );

      final groupTag = await tagRepository.getCollectionTag(targetGroupId);
      final groupItems = groupTag?.metadata?.items ?? [];
      int order;
      if (insertIndex != null &&
          insertIndex >= 0 &&
          insertIndex <= groupItems.length) {
        order = insertIndex;
      } else {
        order = groupItems.length;
      }

      await tagRepository.addItemToCollection(
        targetGroupId,
        TagItem(
          id: uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: targetId,
          order: 0,
          inheritLock: true,
        ),
      );

      final freshGroup = await tagRepository.getCollectionTag(targetGroupId);
      if (freshGroup?.metadata != null &&
          order < (freshGroup!.metadata!.items.length - 1)) {
        final freshItems = List<TagItem>.from(freshGroup.metadata!.items);
        if (freshItems.isNotEmpty) {
          final newItem = freshItems.removeLast();
          final clampedIdx = order.clamp(0, freshItems.length);
          freshItems.insert(clampedIdx, newItem);
          await tagRepository.reorderCollectionItems(
            targetGroupId,
            freshItems.map((i) => i.id).toList(),
          );
        }
      }

      // The insert dance above is skipped for a plain append (`order <
      // items.length - 1` is `N < N`), so the moved-in item keeps whatever
      // order the repository assigned it. Renumber the target explicitly so
      // display orders are always sequential 0..n-1 after a move, rather than
      // relying on `add_item_to_collection` happening to append correctly.
      await recomputeDisplayOrders(targetGroupId);
      await recomputeDisplayOrders(sourceCollectionId);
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

  Future<void> moveSongUnitOutOfGroup(
    String groupId,
    String songUnitItemId,
    String parentCollectionId, {
    required int insertIndex,
  }) async {
    try {
      state = state.copyWith(error: null);
      suppressEvents = true;

      final result = await findTagItemAnywhere(groupId, songUnitItemId);
      final resolved =
          result ??
          await findTagItemAnywhere(parentCollectionId, songUnitItemId);

      if (resolved == null) {
        state = state.copyWith(
          error: 'Item not found in group or not a song unit',
        );
        suppressEvents = false;
        return;
      }

      final actualGroupId = resolved.$1;
      final item = resolved.$2;
      final targetId = item.targetId;
      final actualItemId = item.id;

      await tagRepository.removeItemFromCollection(actualGroupId, actualItemId);

      await tagRepository.addItemToCollection(
        parentCollectionId,
        TagItem(
          id: uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: targetId,
          order: 0,
          inheritLock: true,
        ),
      );

      final freshParent = await tagRepository.getCollectionTag(
        parentCollectionId,
      );
      if (freshParent?.metadata != null) {
        final freshItems = List<TagItem>.from(freshParent!.metadata!.items);
        if (freshItems.isNotEmpty) {
          final newItem = freshItems.removeLast();
          final clampedIdx = insertIndex.clamp(0, freshItems.length);
          freshItems.insert(clampedIdx, newItem);
          await tagRepository.reorderCollectionItems(
            parentCollectionId,
            freshItems.map((i) => i.id).toList(),
          );
        }
      }

      await recomputeDisplayOrders(actualGroupId);
      await loadTagsSilent();

      if (parentCollectionId == state.activeQueueId) {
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

  // ---------------------------------------------------------------------------
  // Move Group
  // ---------------------------------------------------------------------------

  Future<void> moveGroup(
    String parentCollectionId,
    String groupItemId,
    int newIndex,
  ) async {
    try {
      state = state.copyWith(error: null);
      suppressEvents = true;

      final actualParentId = await findContainingCollection(
        parentCollectionId,
        groupItemId,
      );
      if (actualParentId == null) {
        state = state.copyWith(error: 'Group item not found in collection');
        suppressEvents = false;
        return;
      }

      final collection = await tagRepository.getCollectionTag(actualParentId);

      if (collection == null || !collection.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        suppressEvents = false;
        return;
      }

      final metadata = collection.metadata!;
      final items = List<TagItem>.from(metadata.items);

      final currentIndex = items.indexWhere((i) => i.id == groupItemId);
      if (currentIndex == -1) {
        state = state.copyWith(error: 'Group item not found in collection');
        suppressEvents = false;
        return;
      }

      final clampedIndex = newIndex.clamp(0, items.length - 1);
      if (currentIndex == clampedIndex) {
        suppressEvents = false;
        return;
      }

      final item = items.removeAt(currentIndex);
      items.insert(clampedIndex, item);

      final reorderedIds = items.map((i) => i.id).toList();
      await tagRepository.reorderCollectionItems(actualParentId, reorderedIds);

      await loadTagsSilent();

      if (parentCollectionId == state.activeQueueId ||
          actualParentId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await updateCachedValues();
      }

      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> moveGroupIntoGroup(
    String rootCollectionId,
    String groupItemId,
    String targetGroupId,
  ) async {
    try {
      state = state.copyWith(error: null);
      suppressEvents = true;

      final sourceParentId = await findContainingCollection(
        rootCollectionId,
        groupItemId,
      );
      if (sourceParentId == null) {
        state = state.copyWith(error: 'Group item not found');
        suppressEvents = false;
        return;
      }

      final item = await findTagItem(sourceParentId, groupItemId);
      if (item == null || item.itemType != TagItemType.tagReference) {
        state = state.copyWith(error: 'Group reference not found');
        suppressEvents = false;
        return;
      }

      final groupId = item.targetId;
      if (groupId == targetGroupId) return;

      await tagRepository.removeItemFromCollection(sourceParentId, item.id);

      final targetTag = await tagRepository.getCollectionTag(targetGroupId);
      final targetItems = targetTag?.metadata?.items ?? [];
      await tagRepository.addItemToCollection(
        targetGroupId,
        TagItem(
          id: uuid.v4(),
          itemType: TagItemType.tagReference,
          targetId: groupId,
          order: targetItems.length,
          inheritLock: true,
        ),
      );

      await recomputeDisplayOrders(sourceParentId);
      await recomputeDisplayOrders(targetGroupId);
      await loadTagsSilent();

      if (rootCollectionId == state.activeQueueId) {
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

  Future<void> moveGroupOutToCollection(
    String rootCollectionId,
    String groupItemId,
    String targetCollectionId,
    int insertIndex,
  ) async {
    try {
      state = state.copyWith(error: null);
      suppressEvents = true;

      final sourceParentId = await findContainingCollection(
        rootCollectionId,
        groupItemId,
      );
      if (sourceParentId == null) {
        state = state.copyWith(error: 'Group item not found');
        suppressEvents = false;
        return;
      }

      if (sourceParentId == targetCollectionId) {
        suppressEvents = false;
        await moveGroup(rootCollectionId, groupItemId, insertIndex);
        return;
      }

      final item = await findTagItem(sourceParentId, groupItemId);
      if (item == null || item.itemType != TagItemType.tagReference) {
        state = state.copyWith(error: 'Group reference not found');
        suppressEvents = false;
        return;
      }

      final groupId = item.targetId;

      await tagRepository.removeItemFromCollection(sourceParentId, item.id);

      await tagRepository.addItemToCollection(
        targetCollectionId,
        TagItem(
          id: uuid.v4(),
          itemType: TagItemType.tagReference,
          targetId: groupId,
          order: insertIndex,
          inheritLock: true,
        ),
      );

      await recomputeDisplayOrders(sourceParentId);
      await recomputeDisplayOrders(targetCollectionId);
      await loadTagsSilent();

      if (rootCollectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await updateCachedValues();
      }

      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }
}
