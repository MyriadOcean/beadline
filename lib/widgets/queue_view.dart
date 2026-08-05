import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../i18n/translations.g.dart';
import '../room/room_state.dart';
import '../room/room_extensions.dart';
import '../src/rust/api/sharing_api.dart';
import '../sharing/sharing_layer.dart';
import '../sharing/room_view_model.dart';
import '../tags/queue_management_dialog.dart';
import '../tags/tag_view_model.dart';
import '../player/player_view_model.dart';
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
    final isGuest = activeRoomState.isGuest;
    final canControl = activeRoomState.myPermissions.canControlPlayback;
    final canRemove = activeRoomState.myPermissions.canRemoveFromQueue;
    final canRearrange = activeRoomState.myPermissions.canRearrangeQueue;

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
                              final roomVM = ref.read(
                                roomViewModelProvider.notifier,
                              );
                              if (roomVM.isGuest) {
                                // Guest: send PlaybackAction directly to host
                                final client = ref.read(sharingClientProvider);
                                await client.send(
                                  PlaybackAction(
                                    action: PlaybackActionType.play,
                                    songUnitId: song.id,
                                    queueIndex: flatIndex,
                                  ),
                                );
                              } else {
                                // Host: change local state
                                await tagVM.jumpTo(flatIndex);
                                final playerVM = ref.read(
                                  playerViewModelProvider.notifier,
                                );
                                await playerVM.play(song);
                              }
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
                              final wasPlaying = await tagVM.removeFromQueue(
                                flatIdx,
                              );
                              if (wasPlaying && !isGuest) {
                                final playerVM = ref.read(
                                  playerViewModelProvider.notifier,
                                );
                                await playerVM.stop();
                                final next = tagVM.currentSongUnit;
                                if (next != null) await playerVM.play(next);
                              }
                            }
                          : null,
                      onReorder: canRearrange
                          ? (oldIndex, newIndex) async {
                              final orderedIds = tagVM.queueSongUnits
                                  .map((s) => s.id)
                                  .toList();
                              final item = orderedIds.removeAt(oldIndex);
                              orderedIds.insert(newIndex, item);
                              tagVM.reorderQueueByIds(orderedIds);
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
          if (queue.isNotEmpty) _buildQueueActions(context, tagVM),
          IconButton(
            icon: const Icon(Icons.playlist_play, size: 20),
            tooltip: context.t.queue.manageQueues,
            onPressed: () => _showQueueManagement(context),
          ),
        ],
      ),
    );
  }

  Widget _buildQueueActions(BuildContext context, TagNotifier tagVM) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.more_vert, size: 20),
      tooltip: context.t.queue.manage,
      onSelected: (value) async {
        switch (value) {
          case 'toggle_remove_after_play':
            tagVM.setRemoveAfterPlay(!tagVM.removeAfterPlay);
          case 'shuffle':
            unawaited(tagVM.shuffle(tagVM.activeQueueId));
          case 'deduplicate':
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
          case 'clear':
            final playerVM = ref.read(playerViewModelProvider.notifier);
            unawaited(playerVM.stop());
            unawaited(tagVM.clearQueue());
        }
      },
      itemBuilder: (context) => [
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
        PopupMenuItem(
          value: 'shuffle',
          child: ListTile(
            leading: const Icon(Icons.shuffle),
            title: Text(context.t.queue.shuffle),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: 'deduplicate',
          child: ListTile(
            leading: const Icon(Icons.filter_list),
            title: Text(context.t.queue.removeDuplicates),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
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
