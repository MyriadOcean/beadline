import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/tag_extensions.dart';
import 'tag_repository.dart';
import 'tag_view_model.dart' show TagState;

mixin SelectionMixin on Notifier<TagState> {
  TagRepository get tagRepository;
  Uuid get uuid;

  // ==========================================================================
  // Abstract declarations for methods from other mixins
  // ==========================================================================

  Future<void> recomputeDisplayOrders(String collectionId);
  Future<void> loadCurrentQueueSongs();
  Future<void> updateCachedValues();

  // ---------------------------------------------------------------------------
  // Selection Mode
  // ---------------------------------------------------------------------------

  void enterSelectionMode() {
    state = state.copyWith(selectionModeActive: true);
  }

  void toggleSelection(String itemId) {
    final updated = Set<String>.from(state.selectedItemIds);
    if (updated.contains(itemId)) {
      updated.remove(itemId);
    } else {
      updated.add(itemId);
    }
    state = state.copyWith(
      selectedItemIds: updated,
      selectionModeActive: true,
    );
  }

  void clearSelection() {
    state = state.copyWith(
      selectedItemIds: const {},
      selectionModeActive: false,
    );
  }

  bool isSelected(String itemId) =>
      state.selectedItemIds.contains(itemId);

  // ---------------------------------------------------------------------------
  // Internal Helpers
  // ---------------------------------------------------------------------------

  Future<List<TagItem>> _collectSelectedItemsFromGroups(
    String collectionId,
  ) async {
    final result = <TagItem>[];
    final parentTag =
        await tagRepository.getCollectionTag(collectionId);
    if (parentTag == null || !parentTag.isCollection) return result;

    final items = parentTag.metadata?.items ?? [];
    for (final item in items) {
      if (item.itemType == TagItemType.tagReference) {
        final refTag =
            await tagRepository.getCollectionTag(item.targetId);
        if (refTag != null && refTag.isGroup) {
          final groupItems =
              await tagRepository.getCollectionItems(item.targetId);
          for (final gi in groupItems) {
            if (state.selectedItemIds.contains(gi.id)) {
              result.add(gi);
            }
          }
        }
      }
    }
    return result;
  }

  Future<void> _removeItemFromCurrentLocation(
    String collectionId,
    String itemId,
  ) async {
    final containingId =
        await _findContainingCollectionForBulk(collectionId, itemId);
    if (containingId != null) {
      await tagRepository.removeItemFromCollection(
          containingId, itemId);
    }
  }

  Future<String?> _findContainingCollectionForBulk(
    String parentCollectionId,
    String itemId, {
    int depth = 0,
  }) async {
    if (depth > 10) return null;
    final parentTag =
        await tagRepository.getCollectionTag(parentCollectionId);
    if (parentTag == null || !parentTag.isCollection) return null;
    final items = parentTag.metadata?.items ?? [];

    for (final item in items) {
      if (item.id == itemId) return parentCollectionId;
    }

    for (final item in items) {
      if (item.itemType == TagItemType.tagReference) {
        final refTag =
            await tagRepository.getCollectionTag(item.targetId);
        if (refTag != null && refTag.isGroup) {
          final found = await _findContainingCollectionForBulk(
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

  // ---------------------------------------------------------------------------
  // Bulk Operations
  // ---------------------------------------------------------------------------

  Future<void> bulkMoveToGroup(
    String collectionId,
    String targetGroupId,
  ) async {
    if (state.selectedItemIds.isEmpty) return;

    try {
      state = state.copyWith(error: null);

      final allItems =
          await tagRepository.getCollectionItems(collectionId);
      final selectedItems = allItems
          .where((item) => state.selectedItemIds.contains(item.id))
          .toList();

      final groupItems =
          await _collectSelectedItemsFromGroups(collectionId);
      selectedItems.addAll(groupItems);

      if (selectedItems.isEmpty) {
        state = state.copyWith(
          selectedItemIds: const {},
          selectionModeActive: false,
        );
        return;
      }

      selectedItems.sort((a, b) => a.order.compareTo(b.order));

      for (final item in selectedItems) {
        await _removeItemFromCurrentLocation(collectionId, item.id);
      }

      final existingGroupItems =
          await tagRepository.getCollectionItems(targetGroupId);
      var insertOrder = existingGroupItems.isEmpty
          ? 0
          : existingGroupItems.map((i) => i.order).reduce(max) + 1;

      for (final item in selectedItems) {
        await tagRepository.addItemToCollection(
          targetGroupId,
          TagItem(
            id: uuid.v4(),
            itemType: TagItemType.songUnit,
            targetId: item.targetId,
            order: insertOrder++,
            inheritLock: true,
          ),
        );
      }

      state = state.copyWith(
        selectedItemIds: const {},
        selectionModeActive: false,
      );

      await recomputeDisplayOrders(collectionId);
      await recomputeDisplayOrders(targetGroupId);

      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await updateCachedValues();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> bulkRemoveFromGroup(String collectionId) async {
    if (state.selectedItemIds.isEmpty) return;

    try {
      state = state.copyWith(error: null);

      final selectedItems =
          await _collectSelectedItemsFromGroups(collectionId);
      selectedItems.sort((a, b) => a.order.compareTo(b.order));

      if (selectedItems.isEmpty) {
        state = state.copyWith(
          selectedItemIds: const {},
          selectionModeActive: false,
        );
        return;
      }

      for (final item in selectedItems) {
        await _removeItemFromCurrentLocation(collectionId, item.id);
      }

      final topLevelItems =
          await tagRepository.getCollectionItems(collectionId);
      var insertOrder = topLevelItems.isEmpty
          ? 0
          : topLevelItems.map((i) => i.order).reduce(max) + 1;

      for (final item in selectedItems) {
        await tagRepository.addItemToCollection(
          collectionId,
          TagItem(
            id: uuid.v4(),
            itemType: TagItemType.songUnit,
            targetId: item.targetId,
            order: insertOrder++,
            inheritLock: true,
          ),
        );
      }

      state = state.copyWith(
        selectedItemIds: const {},
        selectionModeActive: false,
      );

      await recomputeDisplayOrders(collectionId);

      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await updateCachedValues();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }
}
