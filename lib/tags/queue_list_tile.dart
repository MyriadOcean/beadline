import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../library/library_view_model.dart';
import '../models/song_unit.dart';
import '../models/tag_extensions.dart';
import '../widgets/cached_thumbnail.dart';
import 'tag_view_model.dart';

// ---------------------------------------------------------------------------
// Drag-and-drop data types
// ---------------------------------------------------------------------------

/// Data carried during a drag operation
class DragPayload {
  const DragPayload({
    required this.itemId,
    required this.sourceCollectionId,
    required this.type,
    this.groupTagId,
  });

  final String itemId;
  final String sourceCollectionId;
  final QueueTileItemType type;
  final String? groupTagId;
}

enum QueueTileItemType { song, group }

/// Visual item in the queue list: either a standalone song or a group
class QueueTileItem {
  QueueTileItem.song({
    required this.playlistItem,
    required this.songTitle,
    required this.songArtist,
    required this.flatIndex,
  }) : type = QueueTileItemType.song,
       groupTag = null,
       groupSongs = const [];

  QueueTileItem.group({
    required this.playlistItem,
    required this.groupTag,
    required this.groupSongs,
  }) : type = QueueTileItemType.group,
       songTitle = '',
       songArtist = '',
       flatIndex = -1;

  final QueueTileItemType type;
  final TagItem playlistItem;
  final String songTitle;
  final String songArtist;
  final int flatIndex;
  final Tag? groupTag;
  final List<GroupSongData> groupSongs;
}

class GroupSongData {
  const GroupSongData({
    required this.title,
    required this.artist,
    required this.songUnitId,
    required this.flatIndex,
    required this.playlistItemId,
  });
  final String title;
  final String artist;
  final String songUnitId;
  final int flatIndex;
  final String playlistItemId;
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

/// Look up a SongUnit by ID and return a CachedThumbnail if it has one,
/// otherwise return the given fallback icon widget.
Widget buildSongThumbnailOrIcon(
  WidgetRef ref,
  String? songUnitId,
  double radius,
  ThemeData theme, {
  bool isCurrent = false,
}) {
  SongUnit? su;
  if (songUnitId != null) {
    final libraryVM = ref.read(libraryViewModelProvider);
    su = libraryVM.songUnits.where((s) => s.id == songUnitId).firstOrNull;
  }
  if (su != null && su.metadata.thumbnailSourceId != null) {
    return ClipOval(
      child: CachedThumbnail(
        metadata: su.metadata,
        width: radius * 2,
        height: radius * 2,
        placeholderIcon: isCurrent ? Icons.play_arrow : Icons.music_note,
        placeholderColor: isCurrent
            ? theme.colorScheme.onPrimary
            : theme.colorScheme.onSurfaceVariant,
        placeholderBackgroundColor: isCurrent
            ? theme.colorScheme.primary
            : theme.colorScheme.surfaceContainerHighest,
      ),
    );
  }
  return CircleAvatar(
    radius: radius,
    backgroundColor: isCurrent
        ? theme.colorScheme.primary
        : theme.colorScheme.surfaceContainerHighest,
    child: Icon(
      isCurrent ? Icons.play_arrow : Icons.music_note,
      size: radius,
      color: isCurrent
          ? theme.colorScheme.onPrimary
          : theme.colorScheme.onSurfaceVariant,
    ),
  );
}

// ---------------------------------------------------------------------------
// Drop target wrapper
// ---------------------------------------------------------------------------

/// Wraps a child widget in a DragTarget that shows an insertion line and
/// handles reorder / move-out-of-group on drop.
class QueueDropTargetWrapper extends ConsumerWidget {
  const QueueDropTargetWrapper({
    super.key,
    required this.index,
    required this.itemCount,
    required this.queueId,
    required this.items,
    required this.onChanged,
    required this.child,
  });

  final int index;
  final int itemCount;
  final String queueId;
  final List<QueueTileItem> items;
  final VoidCallback onChanged;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tagVM = ref.read(tagViewModelProvider.notifier);

    return DragTarget<DragPayload>(
      onWillAcceptWithDetails: (details) {
        if (details.data.type != QueueTileItemType.group &&
            index < items.length &&
            items[index].type == QueueTileItemType.group) {
          return false;
        }
        return true;
      },
      onAcceptWithDetails: (details) async {
        final data = details.data;

        if (data.type == QueueTileItemType.group) {
          await tagVM.moveGroup(queueId, data.itemId, index);
        } else if (data.sourceCollectionId == queueId) {
          final oldIdx = _indexOfItem(data.itemId);
          if (oldIdx >= 0 && oldIdx != index) {
            await tagVM.reorderCollection(queueId, oldIdx, index);
          }
        } else {
          await tagVM.moveSongUnitOutOfGroup(
            data.sourceCollectionId,
            data.itemId,
            queueId,
            insertIndex: index,
          );
        }
        onChanged();
      },
      builder: (context, candidateData, rejectedData) {
        final showLine = candidateData.isNotEmpty;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showLine)
              Container(
                height: 3,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            child,
          ],
        );
      },
    );
  }

  int _indexOfItem(String itemId) {
    for (var i = 0; i < items.length; i++) {
      if (items[i].playlistItem.id == itemId) {
        return i;
      }
    }
    return -1;
  }
}

// ---------------------------------------------------------------------------
// Queue list tile — top-level song tile (draggable, with drag handle,
// delete button, and active indicator)
// ---------------------------------------------------------------------------

class QueueListTile extends ConsumerWidget {
  const QueueListTile({
    super.key,
    required this.item,
    required this.currentIndex,
    required this.queueId,
    required this.onReload,
  });

  final QueueTileItem item;
  final int currentIndex;
  final String queueId;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tagVM = ref.watch(tagViewModelProvider);
    final tagNotifier = ref.read(tagViewModelProvider.notifier);

    final isCurrent = item.flatIndex == currentIndex;
    final hasSelection = tagVM.selectionModeActive;
    final isSelected = tagVM.selectedItemIds.contains(item.playlistItem.id);

    return LongPressDraggable<DragPayload>(
      key: ValueKey('song_${item.playlistItem.id}'),
      data: DragPayload(
        itemId: item.playlistItem.id,
        sourceCollectionId: queueId,
        type: QueueTileItemType.song,
      ),
      maxSimultaneousDrags: hasSelection ? 0 : 1,
      feedback: Material(
        elevation: 8,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 280,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                Icons.music_note,
                size: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.songTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ),
      childWhenDragging: Opacity(
        opacity: 0.3,
        child: Card(
          margin: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.drag_handle,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              Expanded(
                child: ListTile(
                  dense: true,
                  title: Text(
                    item.songTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    item.songArtist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: 2),
        color: isSelected
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.5)
            : isCurrent
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.3)
            : null,
        child: Row(
          children: [
            if (hasSelection)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Checkbox(
                  value: isSelected,
                  onChanged: (_) =>
                      tagNotifier.toggleSelection(item.playlistItem.id),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.drag_handle,
                  color: theme.colorScheme.onSurfaceVariant,
                  semanticLabel: 'Drag to reorder or move into group',
                ),
              ),
            Expanded(
              child: ListTile(
                dense: true,
                leading: buildSongThumbnailOrIcon(
                  ref,
                  item.playlistItem.targetId,
                  16,
                  theme,
                  isCurrent: isCurrent,
                ),
                title: Text(
                  item.songTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: isCurrent
                      ? TextStyle(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.primary,
                        )
                      : null,
                ),
                subtitle: Text(
                  item.songArtist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: hasSelection
                    ? null
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isCurrent)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.primary,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                context.t.player.noSongPlaying,
                                style: TextStyle(
                                  color: theme.colorScheme.onPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          IconButton(
                            icon: const Icon(Icons.remove_circle_outline),
                            onPressed: () {
                              tagNotifier.removeFromCollection(
                                queueId,
                                item.playlistItem.id,
                              );
                              onReload();
                            },
                            tooltip: context.t.common.remove,
                          ),
                        ],
                      ),
                onTap: hasSelection
                    ? () => tagNotifier.toggleSelection(item.playlistItem.id)
                    : () async => tagNotifier.jumpTo(item.flatIndex),
                onLongPress: hasSelection
                    ? null
                    : () => tagNotifier.toggleSelection(item.playlistItem.id),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Group song tile — song tile inside a group (draggable)
// ---------------------------------------------------------------------------

class QueueGroupSongTile extends ConsumerWidget {
  const QueueGroupSongTile({
    super.key,
    required this.song,
    required this.groupTag,
    required this.isCurrent,
    required this.queueId,
    required this.onReload,
  });

  final GroupSongData song;
  final Tag groupTag;
  final bool isCurrent;
  final String queueId;
  final VoidCallback onReload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tagVM = ref.watch(tagViewModelProvider);
    final tagNotifier = ref.read(tagViewModelProvider.notifier);

    final hasSelection = tagVM.selectionModeActive;
    final isSelected = tagVM.selectedItemIds.contains(song.playlistItemId);

    return LongPressDraggable<DragPayload>(
      data: DragPayload(
        itemId: song.playlistItemId,
        sourceCollectionId: groupTag.id,
        type: QueueTileItemType.song,
      ),
      maxSimultaneousDrags: hasSelection ? 0 : 1,
      feedback: Material(
        elevation: 8,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          width: 260,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Row(
            children: [
              Icon(
                Icons.music_note,
                size: 16,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ],
          ),
        ),
      ),
      childWhenDragging: Opacity(
        opacity: 0.3,
        child: ListTile(
          dense: true,
          leading: buildSongThumbnailOrIcon(ref, song.songUnitId, 14, theme),
          title: Text(song.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            song.artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      child: ListTile(
        dense: true,
        selected: isSelected,
        selectedTileColor: theme.colorScheme.primaryContainer.withValues(
          alpha: 0.5,
        ),
        leading: hasSelection
            ? Checkbox(
                value: isSelected,
                onChanged: (_) =>
                    tagNotifier.toggleSelection(song.playlistItemId),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.drag_handle,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                    semanticLabel: 'Drag to move song',
                  ),
                  const SizedBox(width: 4),
                  buildSongThumbnailOrIcon(
                    ref,
                    song.songUnitId,
                    14,
                    theme,
                    isCurrent: isCurrent,
                  ),
                ],
              ),
        title: Text(
          song.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: isCurrent
              ? TextStyle(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.bold,
                )
              : null,
        ),
        subtitle: Text(
          song.artist,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: hasSelection
            ? () => tagNotifier.toggleSelection(song.playlistItemId)
            : () async => tagNotifier.jumpTo(song.flatIndex),
        onLongPress: hasSelection
            ? null
            : () => tagNotifier.toggleSelection(song.playlistItemId),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Group card — expandable draggable group with drop target
// ---------------------------------------------------------------------------

class QueueGroupCard extends ConsumerStatefulWidget {
  const QueueGroupCard({
    super.key,
    required this.item,
    required this.index,
    required this.currentIndex,
    required this.queueId,
    required this.onReload,
  });

  final QueueTileItem item;
  final int index;
  final int currentIndex;
  final String queueId;
  final VoidCallback onReload;

  @override
  ConsumerState<QueueGroupCard> createState() => _QueueGroupCardState();
}

class _QueueGroupCardState extends ConsumerState<QueueGroupCard> {
  bool _isExpanded = false;
  bool _isDropTarget = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tagNotifier = ref.read(tagViewModelProvider.notifier);

    final item = widget.item;
    final groupTag = item.groupTag!;
    final isLocked = groupTag.isLocked;
    final songCount = item.groupSongs.length;
    final hasCurrentSong = item.groupSongs.any(
      (s) => s.flatIndex == widget.currentIndex,
    );

    return LongPressDraggable<DragPayload>(
      key: ValueKey('group_${groupTag.id}'),
      data: DragPayload(
        itemId: item.playlistItem.id,
        sourceCollectionId: widget.queueId,
        type: QueueTileItemType.group,
        groupTagId: groupTag.id,
      ),
      feedback: Material(
        elevation: 8,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 280,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Icon(Icons.folder, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${groupTag.name} ($songCount)',
                  style: theme.textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
      childWhenDragging: Opacity(
        opacity: 0.3,
        child: _groupCardBody(
          context,
          theme,
          groupTag: groupTag,
          isLocked: isLocked,
          isExpanded: false,
          songCount: songCount,
          hasCurrentSong: hasCurrentSong,
          isDropTarget: false,
          tagNotifier: tagNotifier,
        ),
      ),
      child: DragTarget<DragPayload>(
        onWillAcceptWithDetails: (details) {
          if (details.data.type == QueueTileItemType.group) {
            return false;
          }
          if (isLocked) {
            return false;
          }
          setState(() => _isDropTarget = true);
          return true;
        },
        onLeave: (_) {
          if (mounted && _isDropTarget) {
            setState(() => _isDropTarget = false);
          }
        },
        onAcceptWithDetails: (details) async {
          setState(() => _isDropTarget = false);
          await tagNotifier.moveSongUnitToGroup(
            widget.queueId,
            details.data.itemId,
            groupTag.id,
          );
          widget.onReload();
        },
        builder: (context, candidateData, rejectedData) {
          final isTarget = _isDropTarget && candidateData.isNotEmpty;
          return _groupCardBody(
            context,
            theme,
            groupTag: groupTag,
            isLocked: isLocked,
            isExpanded: _isExpanded,
            songCount: songCount,
            hasCurrentSong: hasCurrentSong,
            isDropTarget: isTarget,
            tagNotifier: tagNotifier,
          );
        },
      ),
    );
  }

  Widget _groupCardBody(
    BuildContext context,
    ThemeData theme, {
    required Tag groupTag,
    required bool isLocked,
    required bool isExpanded,
    required int songCount,
    required bool hasCurrentSong,
    required bool isDropTarget,
    required TagNotifier tagNotifier,
  }) {
    final item = widget.item;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      elevation: isDropTarget ? 4 : 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: isDropTarget
            ? BorderSide(color: theme.colorScheme.primary, width: 2)
            : hasCurrentSong
            ? BorderSide(color: theme.colorScheme.primary, width: 2)
            : BorderSide.none,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header
          Container(
            decoration: BoxDecoration(
              color: isDropTarget
                  ? theme.colorScheme.primaryContainer
                  : theme.colorScheme.surfaceContainerHighest,
              borderRadius: isExpanded
                  ? const BorderRadius.vertical(top: Radius.circular(12))
                  : BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Icon(
                    Icons.drag_handle,
                    color: theme.colorScheme.onSurfaceVariant,
                    semanticLabel: 'Drag to reorder group',
                  ),
                ),
                Icon(Icons.folder, size: 20, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          groupTag.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          context.t.queue.songs.replaceAll(
                                '{count}',
                                '$songCount',
                              ) +
                              (isDropTarget
                                  ? ' - ${context.t.common.add}'
                                  : ''),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: isDropTarget
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  icon: Icon(
                    isLocked ? Icons.lock : Icons.lock_open,
                    size: 20,
                    color: isLocked
                        ? theme.colorScheme.primary
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  onPressed: () {
                    tagNotifier.toggleLock(groupTag.id);
                    widget.onReload();
                  },
                  tooltip: isLocked ? 'Unlock group' : 'Lock group',
                ),
                IconButton(
                  icon: Icon(
                    isExpanded ? Icons.expand_less : Icons.expand_more,
                    size: 20,
                  ),
                  onPressed: () {
                    setState(() => _isExpanded = !_isExpanded);
                  },
                  tooltip: isExpanded ? 'Collapse' : 'Expand',
                ),
              ],
            ),
          ),
          // Expanded songs
          if (isExpanded)
            ...item.groupSongs.map(
              (song) => QueueGroupSongTile(
                song: song,
                groupTag: groupTag,
                isCurrent: song.flatIndex == widget.currentIndex,
                queueId: widget.queueId,
                onReload: widget.onReload,
              ),
            ),
        ],
      ),
    );
  }
}
