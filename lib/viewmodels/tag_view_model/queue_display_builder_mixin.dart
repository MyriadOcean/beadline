import 'package:flutter/foundation.dart';

import '../../models/song_unit.dart';
import '../../models/tag_extensions.dart';
import 'queue_display_item.dart';
import 'tag_view_model_base.dart';

/// Mixin handling queue song loading and display item building/updating.
mixin QueueDisplayBuilderMixin on TagViewModelBase {
  // ==========================================================================
  // Queue Song Loading
  // ==========================================================================

  /// Load songs for the current active queue (implements base abstract method)
  Future<void> loadCurrentQueueSongsImpl() async {
    final aq = await getActiveQueue();
    if (aq == null || aq.metadata == null) {
      currentQueueSongsList = [];
      queueDisplayItemsList = [];
      return;
    }

    final metadata = aq.metadata!;
    final songUnits = <SongUnit>[];
    final displayItems = <QueueDisplayItem>[];

    for (final item in metadata.items) {
      if (item.itemType == TagItemType.songUnit) {
        final songUnitId = item.targetId;
        // Use helper to check both local and remote sources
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
    currentQueueSongsList = songUnits;
    queueDisplayItemsList = displayItems;
  }

  // ==========================================================================
  // Display Item Building
  // ==========================================================================

  /// Recursively build a QueueDisplayItem.group with nested subItems.
  @protected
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
        // Use helper to check both local and remote sources
        final songUnit = await getSongUnitFromLocalOrRemote(item.targetId);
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

  /// Add flat song display items from a group's subItems into the top-level list.
  @protected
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

  /// Build display items for any collection (public, for playlists page).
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
        // Use helper to check both local and remote sources
        final songUnit = await getSongUnitFromLocalOrRemote(item.targetId);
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

  // ==========================================================================
  // Display Item Updating
  // ==========================================================================

  /// Update all display items that reference the given song unit.
  void updateDisplayItemsForSongUnit(SongUnit songUnit) {
    queueDisplayItemsList = queueDisplayItemsList.map((item) {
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
    }).toList();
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
}
