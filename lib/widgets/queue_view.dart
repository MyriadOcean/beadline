import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../player/player_view_model.dart';
import '../sharing/room_view_model.dart';
import '../tags/queue_management_dialog.dart';
import '../tags/tag_view_model.dart';
import 'collection/collection_list_view.dart';

/// Queue view widget — reads room state directly from Rust.
class QueueView extends ConsumerStatefulWidget {
  const QueueView({super.key});

  @override
  ConsumerState<QueueView> createState() => QueueViewState();
}

class QueueViewState extends ConsumerState<QueueView> {
  final ScrollController _queueScrollController = ScrollController();

  /// Scroll the queue list to make the currently playing song visible.
  void scrollToCurrentSong() {
    final tagVM = ref.read(tagViewModelProvider.notifier);
    final currentIndex = tagVM.currentIndex;
    if (currentIndex < 0 || !_queueScrollController.hasClients) return;

    const estimatedItemHeight = 60.0;
    final targetOffset = currentIndex * estimatedItemHeight;
    final viewportHeight = _queueScrollController.position.viewportDimension;
    final centeredOffset =
        (targetOffset - viewportHeight / 2 + estimatedItemHeight / 2).clamp(
          0.0,
          _queueScrollController.position.maxScrollExtent,
        );

    _queueScrollController.animateTo(
      centeredOffset,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  void dispose() {
    _queueScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tagVM = ref.read(tagViewModelProvider.notifier);
    final displayItems = tagVM.queueDisplayItems;
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final canControl = roomVM.canControlPlayback;
    final canRemove = roomVM.canRemoveFromQueue;
    final canRearrange = roomVM.canRearrangeQueue;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
      child: Column(
        children: [
          _buildHeader(context, tagVM),
          const Divider(height: 1),
          Expanded(
            child: displayItems.isEmpty
                ? _buildEmptyState(context)
                : CollectionListView(
                    collectionId: tagVM.activeQueueId,
                    displayItems: displayItems,
                    tagViewModel: tagVM,
                    scrollController: _queueScrollController,
                    resolveSongUnit: (id) => tagVM.queueSongUnits
                        .where((s) => s.id == id)
                        .firstOrNull,
                    config: CollectionListConfig(
                      showIndex: true,
                      currentPlayingIndex: tagVM.currentIndex,
                      onSongTap: canControl
                          ? (song, flatIndex) async {
                              await roomVM.playQueueEntry(flatIndex, song);
                            }
                          : null,
                      onSongRemove: canRemove
                          ? (songUnitId, groupId) async {
                              final matches = displayItems
                                  .where(
                                    (d) =>
                                        d.isSong &&
                                        d.songUnit?.id == songUnitId,
                                  )
                                  .toList();
                              final match = matches.length <= 1
                                  ? matches.firstOrNull
                                  : matches.firstWhere(
                                      (d) => d.groupId == groupId,
                                      orElse: () => matches.first,
                                    );
                              final flatIdx = match?.flatIndex ?? -1;
                              if (flatIdx < 0) return;
                              await roomVM.removeQueueEntry(flatIdx);
                            }
                          : null,
                      onReorder: canRearrange
                          ? (oldIndex, newIndex) async {
                              await roomVM.reorderQueue(oldIndex, newIndex);
                            }
                          : null,
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // Header
  // ===========================================================================

  Widget _buildHeader(BuildContext context, TagNotifier tagVM) {
    final theme = Theme.of(context);
    final queue = tagVM.queue;
    // Guests in a room must not manage/switch queues locally: the room
    // queue is owned by the host, and switching would start playback on
    // the guest's device (desync). Local-only queue ops are reverted by
    // the next QueueSync anyway.
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final isGuest = roomVM.isGuest;
    // Guests see the queue-management entry only when the host granted
    // queue-management rights (remove/reorder).
    final canManageQueues =
        !isGuest ||
        roomVM.canRemoveFromQueue ||
        roomVM.canRearrangeQueue;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Icon(Icons.queue_music, color: theme.colorScheme.primary, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t.queue.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  '${queue.length} ${context.t.common.songs}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (canManageQueues)
            IconButton(
              icon: const Icon(Icons.playlist_play, size: 20),
              tooltip: context.t.queue.manageQueues,
              onPressed: () => _showQueueManagement(context),
            ),
          if (canManageQueues && queue.isNotEmpty)
            _buildQueueActions(context, tagVM),
        ],
      ),
    );
  }

  Widget _buildQueueActions(BuildContext context, TagNotifier tagVM) {
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final isGuest = roomVM.isGuest;
    // Guests only see items the host granted them and that have a remote
    // route; deduplicate goes through the host and is gated by the
    // remove-from-queue permission.
    final canToggleRemoveAfterPlay =
        !isGuest || roomVM.canUseRemoveAfterPlay;
    final canShuffle = !isGuest || roomVM.canShuffleQueue;
    final canClear = !isGuest || roomVM.canRemoveFromQueue;
    final canDeduplicate = !isGuest || roomVM.canRemoveFromQueue;
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert, size: 20),
      tooltip: context.t.queue.actions,
      onSelected: (value) async {
        switch (value) {
          case 'toggle_remove_after_play':
            if (isGuest) {
              // Optimistically flip the local mirror; the host applies the
              // toggle and the next queue sync confirms it.
              tagVM.setMirroredRemoveAfterPlay(!tagVM.removeAfterPlay);
              await roomVM.toggleRemoveAfterPlayRemote();
            } else {
              tagVM.setRemoveAfterPlay(!tagVM.removeAfterPlay);
            }
          case 'shuffle':
            if (isGuest) {
              await roomVM.shuffleRemoteQueue();
            } else {
              unawaited(tagVM.shuffle(tagVM.activeQueueId));
            }
          case 'deduplicate':
            if (isGuest) {
              await roomVM.deduplicateRemoteQueue();
            } else {
              final removed = await tagVM.deduplicateQueue();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      removed > 0
                          ? context.t.queue.removedDuplicates.replaceFirst(
                              '{count}',
                              removed.toString(),
                            )
                          : context.t.queue.noDuplicates,
                    ),
                  ),
                );
              }
            }
          case 'clear':
            if (isGuest) {
              await roomVM.clearRemoteQueue();
            } else {
              final playerVM = ref.read(playerViewModelProvider.notifier);
              unawaited(playerVM.stop());
              unawaited(tagVM.clearQueue());
            }
        }
      },
      itemBuilder: (context) => [
        if (canToggleRemoveAfterPlay)
          PopupMenuItem(
            value: 'toggle_remove_after_play',
            child: ListTile(
              leading: Icon(
                tagVM.removeAfterPlay
                    ? Icons.playlist_remove
                    : Icons.playlist_add_check,
              ),
              title: Text(
                tagVM.removeAfterPlay
                    ? context.t.queue.removeAfterPlayOn
                    : context.t.queue.removeAfterPlayOff,
              ),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (canShuffle)
          PopupMenuItem(
            value: 'shuffle',
            child: ListTile(
              leading: const Icon(Icons.shuffle),
              title: Text(context.t.queue.shuffle),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (canDeduplicate)
          PopupMenuItem(
            value: 'deduplicate',
            child: ListTile(
              leading: const Icon(Icons.filter_list),
              title: Text(context.t.queue.removeDuplicates),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (canClear)
          PopupMenuItem(
            value: 'clear',
            child: ListTile(
              leading: Icon(
                Icons.delete_sweep,
                color: Theme.of(context).colorScheme.error,
              ),
              title: Text(
                context.t.queue.clearQueue,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              dense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
      ],
    );
  }

  // ===========================================================================
  // Empty state
  // ===========================================================================

  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.queue_music,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
            ),
            const SizedBox(height: 12),
            Text(
              context.t.queue.empty,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===========================================================================
  // Queue management dialog
  // ===========================================================================

  void _showQueueManagement(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (_) => const QueueManagementDialog(),
    );
  }
}
