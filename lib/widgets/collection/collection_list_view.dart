import 'dart:async';

import 'package:flutter/material.dart';

import '../../i18n/translations.g.dart';
import '../../models/song_unit.dart';
import '../../models/tag_extensions.dart';
import '../../tags/tag_view_model.dart';
import '../../views/widgets/song_unit_list_tile.dart';
import 'collection_drag_data.dart';
import 'collection_group_card.dart';

/// Configuration for how a collection list view behaves.
class CollectionListConfig {
  const CollectionListConfig({
    this.showIndex = false,
    this.showRemoveButton = true,
    this.showCheckbox = false,
    this.draggableSongs = true,
    this.currentPlayingIndex = -1,
    this.onSongTap,
    this.onSongRemove,
    this.onSongContextMenu,
    this.isSelected,
    this.onToggleSelect,
    this.extraGroupMenuItems,
    this.onReorder,
  });

  final bool showIndex;
  final bool showRemoveButton;
  final bool showCheckbox;
  final bool draggableSongs;
  final int currentPlayingIndex;
  final void Function(SongUnit songUnit, int flatIndex)? onSongTap;
  final void Function(String songUnitId, String? groupId, int flatIndex)?
  onSongRemove;
  final void Function(SongUnit songUnit, Offset position, String? groupId)?
  onSongContextMenu;
  final bool Function(String playlistItemId)? isSelected;
  final void Function(String playlistItemId)? onToggleSelect;
  final List<PopupMenuEntry<String>>? extraGroupMenuItems;
  final void Function(int oldIndex, int newIndex)? onReorder;
}

/// Shared collection list view used by both queue view and playlists page.
///
/// The root collection is conceptually a group. Right-clicking empty space
/// at any level (root or inside a nested group) shows a "Create Group"
/// context menu scoped to that level. Both songs and groups are draggable
/// and can be rearranged by drag-and-drop at any nesting level.
class CollectionListView extends StatefulWidget {
  const CollectionListView({
    required this.collectionId,
    required this.displayItems,
    required this.tagViewModel,
    required this.config,
    required this.resolveSongUnit,
    this.scrollController,
    super.key,
  });

  final String collectionId;
  final List<QueueDisplayItem> displayItems;
  final TagNotifier tagViewModel;
  final CollectionListConfig config;
  final SongUnit? Function(String songUnitId) resolveSongUnit;

  /// Optional external scroll controller. If null, an internal one is created.
  final ScrollController? scrollController;

  @override
  State<CollectionListView> createState() => CollectionListViewState();
}

class CollectionListViewState extends State<CollectionListView> {
  final Set<String> _collapsedGroups = {};

  /// Per-row keys used by [scrollToFlatIndex] to exactly reveal a target
  /// row via [Scrollable.ensureVisible] — immune to variable row heights.
  final List<GlobalKey> _rowKeys = <GlobalKey>[];

  late ScrollController _scrollController;
  bool _ownsScrollController = false;

  int? _hoverIndex;
  bool _hoverAbove = true;

  @override
  void initState() {
    super.initState();
    if (widget.scrollController != null) {
      _scrollController = widget.scrollController!;
    } else {
      _scrollController = ScrollController();
      _ownsScrollController = true;
    }
  }

  @override
  void dispose() {
    if (_ownsScrollController) _scrollController.dispose();
    super.dispose();
  }

  /// Scroll the list so the song with [flatIndex] is centered in the viewport.
  ///
  /// Rows have variable heights (song tiles, group cards, nested drag-target
  /// wrappers), so a constant "estimated item height" drifts with the index.
  /// Two-step approach:
  /// 1. Coarse jump using the measured average row height — enough to bring
  ///    the (possibly virtualized, not-yet-built) target row into the cache
  ///    extent.
  /// 2. Exact [Scrollable.ensureVisible] centering on the built row.
  Future<void> scrollToFlatIndex(
    int flatIndex, {
    Duration duration = const Duration(milliseconds: 300),
  }) async {
    if (flatIndex < 0 || !_scrollController.hasClients) return;

    final position = _scrollController.position;
    final topLevel = widget.displayItems
        .where((item) => !item.isSong || item.groupId == null)
        .toList();
    final target = _rowIndexForFlat(topLevel, flatIndex);
    if (target == null || target >= _rowKeys.length) return;

    // Step 1: coarse jump from the average measured row height.
    final count = topLevel.length;
    final rowsHeight = count > 0
        ? position.maxScrollExtent + position.viewportDimension - 80
        : 0.0; // subtract the list's bottom padding
    final averageRowHeight = count > 0
        ? (rowsHeight / count).clamp(40.0, 120.0)
        : 68.0;
    final coarse =
        (target * averageRowHeight -
                position.viewportDimension / 2 +
                averageRowHeight / 2)
            .clamp(0.0, position.maxScrollExtent);
    if ((coarse - position.pixels).abs() > 1) {
      await _scrollController.animateTo(
        coarse,
        duration: duration,
        curve: Curves.easeInOut,
      );
      // Let the scroll settle and the newly built rows lay out before
      // querying their render objects.
      await WidgetsBinding.instance.endOfFrame;
    }

    // Step 2: exact centering on the now-built target row.
    final ctx = _rowKeys[target].currentContext;
    if (ctx != null) {
      await Scrollable.ensureVisible(
        ctx,
        duration: duration,
        curve: Curves.easeInOut,
        alignment: 0.5,
      );
    }
  }

  /// Index into [topLevel] of the row containing [flatIndex] (a top-level
  /// song itself, or a group whose tree contains it), or null if absent.
  int? _rowIndexForFlat(List<QueueDisplayItem> topLevel, int flatIndex) {
    for (var i = 0; i < topLevel.length; i++) {
      if (_containsFlat(topLevel[i], flatIndex)) return i;
    }
    return null;
  }

  bool _containsFlat(QueueDisplayItem item, int flatIndex) {
    if (item.isSong) return item.flatIndex == flatIndex;
    final subs = item.subItems;
    if (subs == null) return false;
    return subs.any((s) => _containsFlat(s, flatIndex));
  }

  /// Estimate the insert index from a global tap Y position.
  /// Uses the scroll offset and rendered item positions to find the closest gap.
  int _estimateInsertIndex(Offset globalPosition, int itemCount) {
    final listBox = context.findRenderObject() as RenderBox?;
    if (listBox == null || itemCount == 0) return itemCount;
    final localY = listBox.globalToLocal(globalPosition).dy;
    final scrollOffset = _scrollController.hasClients
        ? _scrollController.offset
        : 0.0;
    final absoluteY = localY + scrollOffset;
    // Estimate item height from total content vs item count.
    // If the scroll extent is known, use it; otherwise fall back to a guess.
    final maxExtent = _scrollController.hasClients
        ? _scrollController.position.maxScrollExtent +
              _scrollController.position.viewportDimension
        : itemCount * 60.0; // rough fallback
    final estimatedItemHeight = itemCount > 0
        ? (maxExtent - 80) / itemCount
        : 60.0; // subtract bottom padding
    final idx = (absoluteY / estimatedItemHeight).round();
    return idx.clamp(0, itemCount);
  }

  @override
  Widget build(BuildContext context) {
    final topLevel = widget.displayItems
        .where((item) => !item.isSong || item.groupId == null)
        .toList();
    final tagVM = widget.tagViewModel;
    final theme = Theme.of(context);

    // Keep the row-key registry in sync with the current row count so
    // [scrollToFlatIndex] can target a stable key per row position.
    if (_rowKeys.length < topLevel.length) {
      _rowKeys.addAll(
        List.generate(topLevel.length - _rowKeys.length, (_) => GlobalKey()),
      );
    } else if (_rowKeys.length > topLevel.length) {
      _rowKeys.removeRange(topLevel.length, _rowKeys.length);
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (details) {
        final idx = _estimateInsertIndex(
          details.globalPosition,
          topLevel.length,
        );
        _showCreateGroupMenu(
          context,
          details.globalPosition,
          widget.collectionId,
          idx,
        );
      },
      onLongPressStart: (details) {
        final idx = _estimateInsertIndex(
          details.globalPosition,
          topLevel.length,
        );
        _showCreateGroupMenu(
          context,
          details.globalPosition,
          widget.collectionId,
          idx,
        );
      },
      child: ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.only(bottom: 80),
        itemCount: topLevel.length,
        itemBuilder: (context, index) {
          final item = topLevel[index];
          final child = item.isGroup
              ? _buildGroupCard(context, item)
              : _buildSongTile(context, item);

          return KeyedSubtree(
            key: _rowKeys[index],
            child: _DragTargetItem(
              key: ValueKey(
                'cl_${item.isGroup ? item.groupId : item.songUnit?.id}',
              ),
              index: index,
              hoverIndex: _hoverIndex,
              hoverAbove: _hoverAbove,
              indicatorColor: theme.colorScheme.primary,
              onWillAccept: (data, {required bool above}) {
                setState(() {
                  _hoverIndex = index;
                  _hoverAbove = above;
                });
                return true;
              },
              onLeave: () {
                if (_hoverIndex == index) setState(() => _hoverIndex = null);
              },
              onAccept: (data) {
                final insertIdx = _hoverAbove ? index : index + 1;
                setState(() => _hoverIndex = null);
                _handleRootDrop(data, insertIdx, topLevel, tagVM);
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: child,
              ),
            ),
          );
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Drop handling
  // ---------------------------------------------------------------------------

  /// Handle a drop at root level.
  void _handleRootDrop(
    CollectionDragData data,
    int insertIdx,
    List<QueueDisplayItem> topLevel,
    TagNotifier tagVM,
  ) {
    if (widget.config.onReorder != null) {
      final oldIdx = topLevel.indexWhere((e) {
        if (data.isSong) return e.isSong && e.songUnit?.id == data.songUnitId;
        if (data.isGroup) return e.isGroup && e.groupId == data.groupId;
        return false;
      });
      if (oldIdx >= 0 && oldIdx != insertIdx) {
        widget.config.onReorder!(
          oldIdx,
          insertIdx > oldIdx ? insertIdx - 1 : insertIdx,
        );
      }
      return;
    }

    if (data.isSong && data.songUnitId != null) {
      if (data.sourceGroupId != null) {
        unawaited(
          tagVM.moveSongUnitOutOfGroup(
            data.sourceGroupId!,
            data.songUnitId!,
            widget.collectionId,
            insertIndex: insertIdx,
          ),
        );
      } else {
        unawaited(
          tagVM.reorderWithinCollection(
            widget.collectionId,
            data.songUnitId!,
            insertIdx,
          ),
        );
      }
    } else if (data.isGroup && data.groupId != null) {
      // Group reorder at root level
      final oldIdx = topLevel.indexWhere(
        (e) => e.isGroup && e.groupId == data.groupId,
      );
      if (oldIdx >= 0 && oldIdx != insertIdx) {
        unawaited(
          tagVM.reorderCollection(widget.collectionId, oldIdx, insertIdx),
        );
      }
    }
  }

  /// Handle a drop inside a group card (songs or groups moving in/reordering).
  void _handleGroupDrop(
    CollectionDragData data,
    int insertIndex,
    String groupId,
  ) {
    final tagVM = widget.tagViewModel;
    if (data.isSong && data.songUnitId != null) {
      if (data.sourceGroupId == groupId) {
        // Reorder within the same group
        unawaited(
          tagVM.reorderWithinCollection(groupId, data.songUnitId!, insertIndex),
        );
      } else {
        // Move song into this group from outside
        unawaited(
          tagVM.moveSongUnitToGroup(
            widget.collectionId,
            data.songUnitId!,
            groupId,
            insertIndex: insertIndex,
          ),
        );
      }
    } else if (data.isGroup && data.groupId != null) {
      if (data.groupId == groupId) return; // Can't drop group into itself
      // Move a group into this group
      unawaited(
        tagVM.moveGroupIntoGroup(widget.collectionId, data.groupId!, groupId),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Song tile
  // ---------------------------------------------------------------------------

  Widget _buildSongTile(
    BuildContext context,
    QueueDisplayItem item, {
    String? groupId,
  }) {
    final config = widget.config;
    final song = item.songUnit!;
    final isPlaying = item.flatIndex == config.currentPlayingIndex;
    final isSelected =
        config.isSelected?.call(item.playlistItemId ?? '') ?? false;

    return SongUnitListTile(
      songUnit: song,
      index: config.showIndex && item.flatIndex >= 0
          ? item.flatIndex + 1
          : null,
      isPlaying: isPlaying,
      isSelected: isSelected,
      showCheckbox: config.showCheckbox,
      showRemoveButton: config.showRemoveButton,
      draggable: config.draggableSongs,
      dragData: CollectionDragData.song(
        songUnitId: song.id,
        sourceCollectionId: widget.collectionId,
        sourceGroupId: groupId,
      ),
      onTap: config.onSongTap != null
          ? () => config.onSongTap!(song, item.flatIndex)
          : null,
      onRemove: config.onSongRemove != null
          ? () => config.onSongRemove!(song.id, groupId, item.flatIndex)
          : null,
      onSecondaryTap: config.onSongContextMenu != null
          ? (pos) => config.onSongContextMenu!(song, pos, groupId)
          : null,
      onToggleSelect:
          config.onToggleSelect != null && item.playlistItemId != null
          ? () => config.onToggleSelect!(item.playlistItemId!)
          : null,
    );
  }

  // ---------------------------------------------------------------------------
  // Group card
  // ---------------------------------------------------------------------------

  Widget _buildGroupCard(BuildContext context, QueueDisplayItem groupItem) {
    final tagVM = widget.tagViewModel;
    final config = widget.config;
    final groupTag = tagVM.getTagById(groupItem.groupId!);
    if (groupTag == null) return const SizedBox.shrink();
    final subItems = groupItem.subItems ?? [];

    return CollectionGroupCard(
      groupTag: groupTag,
      collectionId: widget.collectionId,
      childCount: _collapsedGroups.contains(groupItem.groupId)
          ? 0
          : subItems.length,
      isCollapsed: _collapsedGroups.contains(groupItem.groupId),
      onToggleCollapse: () {
        setState(() {
          if (_collapsedGroups.contains(groupItem.groupId)) {
            _collapsedGroups.remove(groupItem.groupId);
          } else {
            _collapsedGroups.add(groupItem.groupId!);
          }
        });
      },
      childBuilder: (context, i) {
        final sub = subItems[i];
        if (sub.isSong) {
          return _buildSongTile(context, sub, groupId: groupItem.groupId);
        }
        if (sub.isGroup) return _buildGroupCard(context, sub);
        return const SizedBox.shrink();
      },
      onReorder: (songUnitId, newIndex) {
        unawaited(
          tagVM.reorderWithinCollection(
            groupItem.groupId!,
            songUnitId,
            newIndex,
          ),
        );
      },
      onMoveIn: (data, insertIndex) {
        _handleGroupDrop(data, insertIndex, groupItem.groupId!);
      },
      onRename: () => _showRenameDialog(context, groupTag),
      onToggleLock: () => unawaited(tagVM.toggleLock(groupTag.id)),
      onCreateNestedGroup: (parentId) =>
          _showCreateGroupDialog(context, parentId, null),
      onRemoveGroup: () => _showRemoveGroupDialog(context, groupTag, groupItem),
      onEmptySpaceRightClick: (position, groupId, insertIndex) =>
          _showCreateGroupMenu(context, position, groupId, insertIndex),
      extraMenuItems: config.extraGroupMenuItems,
    );
  }

  // ---------------------------------------------------------------------------
  // Context menu & dialogs (unified for all levels)
  // ---------------------------------------------------------------------------

  void _showCreateGroupMenu(
    BuildContext context,
    Offset position,
    String parentId,
    int? insertIndex,
  ) {
    showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx,
        position.dy,
      ),
      items: [
        PopupMenuItem(
          value: 'create_group',
          child: ListTile(
            leading: const Icon(Icons.create_new_folder_outlined),
            title: Text(context.t.playlists.createGroup),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    ).then((value) {
      if (value == 'create_group' && context.mounted) {
        _showCreateGroupDialog(context, parentId, insertIndex);
      }
    });
  }

  void _showCreateGroupDialog(
    BuildContext context,
    String parentId,
    int? insertIndex,
  ) {
    final ctrl = TextEditingController();
    showDialog<bool?>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(context.t.playlists.createGroupTitle),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(
            labelText: context.t.playlists.groupName,
            hintText: context.t.playlists.enterGroupName,
          ),
          onSubmitted: (_) async {
            final n = ctrl.text.trim();
            if (n.isNotEmpty) {
              await widget.tagViewModel.createNestedGroup(
                parentId,
                n,
                insertIndex: insertIndex,
              );
              if (dc.mounted) Navigator.of(dc).pop();
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dc).pop(),
            child: Text(context.t.common.cancel),
          ),
          FilledButton(
            onPressed: () async {
              final n = ctrl.text.trim();
              if (n.isNotEmpty) {
                await widget.tagViewModel.createNestedGroup(
                  parentId,
                  n,
                  insertIndex: insertIndex,
                );
                if (dc.mounted) Navigator.of(dc).pop();
              }
            },
            child: Text(context.t.common.create),
          ),
        ],
      ),
    );
  }

  void _showRenameDialog(BuildContext context, Tag groupTag) {
    final ctrl = TextEditingController(text: groupTag.name);
    showDialog<bool?>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(context.t.common.rename),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(labelText: context.t.playlists.groupName),
          onSubmitted: (_) async {
            final n = ctrl.text.trim();
            if (n.isNotEmpty) {
              await widget.tagViewModel.renameTag(groupTag.id, n);
              if (dc.mounted) Navigator.of(dc).pop();
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dc).pop(),
            child: Text(context.t.common.cancel),
          ),
          FilledButton(
            onPressed: () async {
              final n = ctrl.text.trim();
              if (n.isNotEmpty) {
                await widget.tagViewModel.renameTag(groupTag.id, n);
                if (dc.mounted) Navigator.of(dc).pop();
              }
            },
            child: Text(context.t.common.rename),
          ),
        ],
      ),
    );
  }

  void _showRemoveGroupDialog(
    BuildContext context,
    Tag groupTag,
    QueueDisplayItem groupItem,
  ) {
    showDialog<bool?>(
      context: context,
      builder: (dc) => AlertDialog(
        title: Text(context.t.common.remove),
        content: Text(
          context.t.dialogs.home.removeGroupQuestion.replaceAll(
            '{groupName}',
            groupTag.name,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dc).pop(),
            child: Text(context.t.common.cancel),
          ),
          TextButton(
            onPressed: () async {
              await widget.tagViewModel.removeGroupFromQueue(
                widget.collectionId,
                groupTag.id,
              );
              if (dc.mounted) Navigator.of(dc).pop();
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(context.t.common.remove),
          ),
        ],
      ),
    );
  }
}

/// Wraps a list item in a [DragTarget] that detects top/bottom half hover.
class _DragTargetItem extends StatelessWidget {
  const _DragTargetItem({
    required this.index,
    required this.child,
    required this.onWillAccept,
    required this.onLeave,
    required this.onAccept,
    required this.indicatorColor,
    this.hoverIndex,
    this.hoverAbove = true,
    super.key,
  });

  final int index;
  final Widget child;
  final bool Function(CollectionDragData data, {required bool above})
  onWillAccept;
  final VoidCallback onLeave;
  final void Function(CollectionDragData data) onAccept;
  final Color indicatorColor;
  final int? hoverIndex;
  final bool hoverAbove;

  @override
  Widget build(BuildContext context) {
    final showAbove = hoverIndex == index && hoverAbove;
    final showBelow = hoverIndex == index && !hoverAbove;

    return DragTarget<CollectionDragData>(
      onWillAcceptWithDetails: (details) => true,
      onMove: (details) {
        final renderBox = context.findRenderObject() as RenderBox?;
        if (renderBox == null) return;
        final localY = renderBox.globalToLocal(details.offset).dy;
        final above = localY < renderBox.size.height / 2;
        onWillAccept(details.data, above: above);
      },
      onLeave: (_) => onLeave(),
      onAcceptWithDetails: (details) => onAccept(details.data),
      builder: (context, candidateData, rejectedData) {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [_indicator(showAbove), child, _indicator(showBelow)],
        );
      },
    );
  }

  Widget _indicator(bool visible) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 100),
      height: visible ? 3 : 0,
      margin: visible
          ? const EdgeInsets.symmetric(horizontal: 8)
          : EdgeInsets.zero,
      decoration: visible
          ? BoxDecoration(
              color: indicatorColor,
              borderRadius: BorderRadius.circular(2),
            )
          : null,
    );
  }
}
