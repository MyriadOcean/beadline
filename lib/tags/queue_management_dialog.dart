import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../library/library_view_model.dart';
import '../models/tag_extensions.dart';
import '../player/player_view_model.dart';
import '../sharing/room_view_model.dart';
import '../views/widgets/bulk_action_toolbar.dart';
import '../views/widgets/group_picker_dialog.dart';
import 'queue_actions_bar.dart';
import 'queue_list_tile.dart';
import 'tag_view_model.dart';

/// Dialog for managing multiple queues and viewing queue contents
class QueueManagementDialog extends ConsumerStatefulWidget {
  const QueueManagementDialog({super.key});

  @override
  ConsumerState<QueueManagementDialog> createState() =>
      _QueueManagementDialogState();
}

class _QueueManagementDialogState extends ConsumerState<QueueManagementDialog> {
  bool _showQueueContent = false;
  String? _selectedQueueId;
  List<Tag>? _queues;
  bool _isLoadingQueues = true;
  bool _isGuest = false;

  /// Host's queue list (`{id, name, itemCount, isActive}` maps) when the
  /// dialog runs on a guest: the guest's local DB has none of the host's
  /// queues, so the mirror from QueueSync snapshots is the source of truth.
  List<Map<String, dynamic>> _remoteQueues = [];

  @override
  void initState() {
    super.initState();
    _loadQueues();
  }

  Future<void> _loadQueues() async {
    setState(() => _isLoadingQueues = true);
    final roomVM = ref.read(roomViewModelProvider.notifier);
    _isGuest = roomVM.isGuest;
    if (_isGuest) {
      _remoteQueues = roomVM.remoteQueueList;
    } else {
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final queues = await tagVM.allQueues;
      _queues = queues;
    }
    if (mounted) {
      setState(() {
        _isLoadingQueues = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tagVM = ref.watch(tagViewModelProvider);
    final playerVM = ref.watch(playerViewModelProvider);
    final tagNotifier = ref.read(tagViewModelProvider.notifier);
    final libraryNotifier = ref.read(libraryViewModelProvider.notifier);
    final activeQueueId = tagVM.activeQueueId;

    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 800, maxHeight: 700),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  if (_showQueueContent) ...[
                    IconButton(
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () {
                        setState(() {
                          _showQueueContent = false;
                          _selectedQueueId = null;
                        });
                      },
                      tooltip: context.t.queue.backToQueues,
                    ),
                    const SizedBox(width: 8),
                  ],
                  Icon(Icons.queue_music, color: theme.colorScheme.primary),
                  const SizedBox(width: 12),
                  Text(
                    _showQueueContent
                        ? context.t.queue.queueContent
                        : context.t.queue.queues,
                    style: theme.textTheme.titleLarge,
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Close',
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            // Content
            Expanded(
              child: _showQueueContent && _selectedQueueId != null
                  ? _QueueContentView(
                      queueId: _selectedQueueId!,
                      tagVM: tagNotifier,
                      libraryVM: libraryNotifier,
                    )
                  : _isGuest
                      ? _buildGuestQueueList(context, activeQueueId)
                      : _buildQueueList(context, tagVM, playerVM, activeQueueId),
            ),
            if (!_showQueueContent && !_isGuest) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => _showCreateDialog(context),
                    icon: const Icon(Icons.add),
                    label: Text(context.t.queue.createQueue),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildQueueList(
    BuildContext context,
    TagState tagVM,
    PlayerState playerVM,
    String activeQueueId,
  ) {
    final theme = Theme.of(context);

    if (_isLoadingQueues) {
      return const Center(child: CircularProgressIndicator());
    }
    final queues = _queues ?? [];

    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: queues.length,
      itemBuilder: (context, index) {
        final queue = queues[index];
        final isActive = queue.id == activeQueueId;

        return Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          color: isActive ? theme.colorScheme.primaryContainer : null,
          child: ListTile(
            leading: Icon(
              isActive ? Icons.play_circle : Icons.queue_music,
              color: isActive ? theme.colorScheme.onPrimaryContainer : null,
            ),
            title: Text(
              queue.name,
              style: isActive
                  ? TextStyle(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onPrimaryContainer,
                    )
                  : null,
            ),
            subtitle: Text(
              context.t.queue.songs.replaceAll(
                    '{count}',
                    '${queue.itemCount}',
                  ) +
                  (isActive ? ' · ${context.t.common.on}' : ''),
              style: isActive
                  ? TextStyle(color: theme.colorScheme.onPrimaryContainer)
                  : null,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.visibility),
                  onPressed: () {
                    setState(() {
                      _showQueueContent = true;
                      _selectedQueueId = queue.id;
                    });
                  },
                  tooltip: context.t.playlists.viewContent,
                ),
                PopupMenuButton<String>(
                  onSelected: (value) async {
                    final tagNotifier = ref.read(tagViewModelProvider.notifier);
                    final playerVM = ref.read(playerViewModelProvider.notifier);
                    switch (value) {
                      case 'switch':
                        await tagNotifier.switchQueue(
                          queue.id,
                          playerVM: playerVM,
                        );
                        if (context.mounted) {
                          Navigator.of(context).pop();
                        }
                        break;
                      case 'rename':
                        _showRenameDialog(context, queue);
                        break;
                      case 'duplicate':
                        await tagNotifier.duplicateQueue(queue.id);
                        await _loadQueues();
                        break;
                      case 'delete':
                        _showDeleteDialog(context, queue);
                        break;
                    }
                  },
                  itemBuilder: (context) => [
                    if (!isActive)
                      _popupItem(
                        'switch',
                        Icons.swap_horiz,
                        context.t.queue.switchToQueue,
                      ),
                    _popupItem('rename', Icons.edit, context.t.common.rename),
                    _popupItem(
                      'duplicate',
                      Icons.content_copy,
                      context.t.common.duplicate,
                    ),
                    if (!isActive && queues.length > 1)
                      _popupItem(
                        'delete',
                        Icons.delete,
                        context.t.common.delete,
                        isDestructive: true,
                      ),
                  ],
                ),
              ],
            ),
            onTap: isActive
                ? null
                : () async {
                    final tagNotifier = ref.read(tagViewModelProvider.notifier);
                    final playerVM = ref.read(playerViewModelProvider.notifier);
                    await tagNotifier.switchQueue(queue.id, playerVM: playerVM);
                    if (context.mounted) {
                      Navigator.of(context).pop();
                    }
                  },
          ),
        );
      },
    );
  }

  /// Guest view: the host's queues from the shared snapshot, with a
  /// permission-free "switch" entry (the host decides whether the request
  /// is allowed; switching is a rearrange-class privilege enforced on the
  /// server). Rename/duplicate/delete/create are host-only.
  Widget _buildGuestQueueList(BuildContext context, String activeQueueId) {
    final theme = Theme.of(context);
    final roomVM = ref.read(roomViewModelProvider.notifier);
    // Refresh from the latest snapshot on every rebuild (a QueueSync may
    // have arrived while the dialog is open).
    _remoteQueues = roomVM.remoteQueueList;
    final queues = _remoteQueues;

    if (_isLoadingQueues) {
      return const Center(child: CircularProgressIndicator());
    }
    if (queues.isEmpty) {
      return Center(
        child: Text(
          context.t.queue.empty,
          style: theme.textTheme.titleMedium?.copyWith(
            color: theme.colorScheme.outline,
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: queues.length,
      itemBuilder: (context, index) {
        final queue = queues[index];
        final id = queue['id'] as String? ?? '';
        final name = queue['name'] as String? ?? '?';
        final count = queue['itemCount'] as int? ?? 0;
        final isActive = queue['isActive'] as bool? ?? false;

        return Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          color: isActive ? theme.colorScheme.primaryContainer : null,
          child: ListTile(
            leading: Icon(
              isActive ? Icons.play_circle : Icons.queue_music,
              color: isActive ? theme.colorScheme.onPrimaryContainer : null,
            ),
            title: Text(
              name,
              style: isActive
                  ? TextStyle(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onPrimaryContainer,
                    )
                  : null,
            ),
            subtitle: Text(
              context.t.queue.songs.replaceAll('{count}', '$count') +
                  (isActive ? ' · ${context.t.common.on}' : ''),
              style: isActive
                  ? TextStyle(color: theme.colorScheme.onPrimaryContainer)
                  : null,
            ),
            trailing: isActive
                ? null
                : IconButton(
                    icon: const Icon(Icons.swap_horiz),
                    tooltip: context.t.queue.switchToQueue,
                    onPressed: () async {
                      await roomVM.switchRemoteQueue(id);
                      if (context.mounted) {
                        Navigator.of(context).pop();
                      }
                    },
                  ),
            onTap: isActive
                ? null
                : () async {
                    await roomVM.switchRemoteQueue(id);
                    if (context.mounted) {
                      Navigator.of(context).pop();
                    }
                  },
          ),
        );
      },
    );
  }

  PopupMenuItem<String> _popupItem(
    String value,
    IconData icon,
    String title, {
    bool isDestructive = false,
  }) {
    return PopupMenuItem(
      value: value,
      child: ListTile(
        leading: Icon(icon, color: isDestructive ? Colors.red : null),
        title: Text(
          title,
          style: isDestructive ? const TextStyle(color: Colors.red) : null,
        ),
        dense: true,
        contentPadding: EdgeInsets.zero,
      ),
    );
  }

  void _showCreateDialog(BuildContext context) {
    final nameController = TextEditingController();
    final tagVM = ref.read(tagViewModelProvider.notifier);

    showDialog<bool?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.t.queue.createQueue),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(
            labelText: context.t.queue.queueName,
            hintText: context.t.queue.enterQueueName,
          ),
          autofocus: true,
          onSubmitted: (_) =>
              _submitCreate(dialogContext, tagVM, nameController),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(context.t.common.cancel),
          ),
          FilledButton(
            onPressed: () =>
                _submitCreate(dialogContext, tagVM, nameController),
            child: Text(context.t.common.create),
          ),
        ],
      ),
    );
  }

  Future<void> _submitCreate(
    BuildContext dialogContext,
    TagNotifier tagVM,
    TextEditingController c,
  ) async {
    final name = c.text.trim();
    if (name.isNotEmpty) {
      await tagVM.createCollection(name, isQueue: true);
      if (dialogContext.mounted) Navigator.of(dialogContext).pop();
      await _loadQueues();
    }
  }

  void _showRenameDialog(BuildContext context, Tag queue) {
    final nameController = TextEditingController(text: queue.name);
    final tagVM = ref.read(tagViewModelProvider.notifier);

    showDialog<bool?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.t.queue.renameQueue),
        content: TextField(
          controller: nameController,
          decoration: InputDecoration(
            labelText: context.t.queue.queueName,
            hintText: context.t.queue.enterNewName,
          ),
          autofocus: true,
          onSubmitted: (_) =>
              _submitRename(dialogContext, tagVM, queue, nameController),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(context.t.common.cancel),
          ),
          FilledButton(
            onPressed: () =>
                _submitRename(dialogContext, tagVM, queue, nameController),
            child: Text(context.t.common.rename),
          ),
        ],
      ),
    );
  }

  Future<void> _submitRename(
    BuildContext dialogContext,
    TagNotifier tagVM,
    Tag queue,
    TextEditingController c,
  ) async {
    final name = c.text.trim();
    if (name.isNotEmpty && name != queue.name) {
      await tagVM.renameTag(queue.id, name);
      if (dialogContext.mounted) Navigator.of(dialogContext).pop();
      await _loadQueues();
    }
  }

  void _showDeleteDialog(BuildContext context, Tag queue) {
    final tagVM = ref.read(tagViewModelProvider.notifier);

    showDialog<bool?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.t.queue.deleteQueue),
        content: Text(
          '${context.t.queue.deleteQueueConfirm} "${queue.name}"?\n\n'
          '${context.t.queue.deleteQueueWillRemove} ${queue.itemCount} ${context.t.queue.deleteQueueFromQueue}.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(context.t.common.cancel),
          ),
          TextButton(
            onPressed: () async {
              await tagVM.deleteTag(queue.id);
              if (dialogContext.mounted) {
                Navigator.of(dialogContext).pop();
              }
              await _loadQueues();
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(context.t.common.delete),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Queue content view with drag-and-drop grouping
// ---------------------------------------------------------------------------

class _QueueContentView extends StatefulWidget {
  const _QueueContentView({
    required this.queueId,
    required this.tagVM,
    required this.libraryVM,
  });

  final String queueId;
  final TagNotifier tagVM;
  final LibraryNotifier libraryVM;

  @override
  State<_QueueContentView> createState() => _QueueContentViewState();
}

class _QueueContentViewState extends State<_QueueContentView> {
  List<QueueTileItem>? _displayItems;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadDisplayItems();
  }

  @override
  void didUpdateWidget(covariant _QueueContentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.queueId != widget.queueId) {
      _loadDisplayItems();
    }
  }

  Future<void> _loadDisplayItems() async {
    setState(() => _isLoading = true);
    try {
      final tag = await widget.tagVM.activeQueue;
      if (tag == null || tag.metadata == null) {
        setState(() {
          _displayItems = [];
          _isLoading = false;
        });
        return;
      }

      final metadata = tag.metadata!;
      final items = <QueueTileItem>[];
      var flatIndex = 0;

      for (final item in metadata.items) {
        if (item.itemType == TagItemType.tagReference) {
          final groupTag = await widget.tagVM.getTagAsync(item.targetId);
          if (groupTag != null && groupTag.isCollection) {
            final groupMeta = groupTag.metadata!;
            final groupSongs = <GroupSongData>[];
            for (final groupItem in groupMeta.items) {
              if (groupItem.itemType == TagItemType.songUnit) {
                final su = await widget.libraryVM.getSongUnit(
                  groupItem.targetId,
                );
                groupSongs.add(
                  GroupSongData(
                    title: su?.metadata.title ?? 'Unknown',
                    artist: su?.metadata.artistDisplay ?? '',
                    songUnitId: groupItem.targetId,
                    flatIndex: flatIndex,
                    playlistItemId: groupItem.id,
                  ),
                );
                flatIndex++;
              }
            }
            items.add(
              QueueTileItem.group(
                playlistItem: item,
                groupTag: groupTag,
                groupSongs: groupSongs,
              ),
            );
          }
        } else {
          final queueSongs = widget.tagVM.queueSongUnits;
          var title = 'Unknown';
          var artist = '';
          if (flatIndex < queueSongs.length) {
            title = queueSongs[flatIndex].metadata.title;
            artist = queueSongs[flatIndex].metadata.artistDisplay;
          }
          items.add(
            QueueTileItem.song(
              playlistItem: item,
              songTitle: title,
              songArtist: artist,
              flatIndex: flatIndex,
            ),
          );
          flatIndex++;
        }
      }

      setState(() {
        _displayItems = items;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _displayItems = [];
        _isLoading = false;
      });
    }
  }

  // ---------- build ----------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final items = _displayItems ?? [];
    if (items.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.queue_music, size: 64, color: theme.colorScheme.outline),
            const SizedBox(height: 16),
            Text(
              context.t.queue.empty,
              style: theme.textTheme.titleMedium?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
          ],
        ),
      );
    }

    final currentIndex = widget.tagVM.currentIndex;
    final hasSelection = widget.tagVM.hasSelection;

    return Column(
      children: [
        if (hasSelection)
          BulkActionToolbar(
            selectionCount: widget.tagVM.selectionCount,
            onMoveToGroup: () => _showGroupPicker(context),
            onRemoveFromGroup: () => _bulkRemoveFromGroup(context),
            onClearSelection: () => widget.tagVM.clearSelection(),
          ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.all(8),
            itemCount: items.length,
            itemBuilder: (context, index) {
              final item = items[index];
              return QueueDropTargetWrapper(
                key: ValueKey('drop_${item.playlistItem.id}'),
                index: index,
                itemCount: items.length,
                queueId: widget.queueId,
                items: items,
                onChanged: _loadDisplayItems,
                child: item.type == QueueTileItemType.group
                    ? QueueGroupCard(
                        key: ValueKey('group_${item.groupTag?.id ?? index}'),
                        item: item,
                        index: index,
                        currentIndex: currentIndex,
                        queueId: widget.queueId,
                        onReload: _loadDisplayItems,
                      )
                    : QueueListTile(
                        key: ValueKey('song_${item.playlistItem.id}'),
                        item: item,
                        currentIndex: currentIndex,
                        queueId: widget.queueId,
                        onReload: _loadDisplayItems,
                      ),
              );
            },
          ),
        ),
        // Bottom action bar
        QueueActionsBar(
          queueId: widget.queueId,
          isActiveQueue: widget.queueId == widget.tagVM.activeQueueId,
          onChanged: _loadDisplayItems,
        ),
      ],
    );
  }

  /// Show group picker dialog for bulk move
  Future<void> _showGroupPicker(BuildContext context) async {
    final groups = <Tag>[];
    for (final item in _displayItems ?? <QueueTileItem>[]) {
      if (item.type == QueueTileItemType.group && item.groupTag != null) {
        groups.add(item.groupTag!);
      }
    }

    final selectedGroupId = await showDialog<String>(
      context: context,
      builder: (_) => GroupPickerDialog(groups: groups),
    );

    if (selectedGroupId != null && context.mounted) {
      await widget.tagVM.bulkMoveToGroup(widget.queueId, selectedGroupId);
      await _loadDisplayItems();
    }
  }

  /// Bulk remove selected items from their groups
  Future<void> _bulkRemoveFromGroup(BuildContext context) async {
    await widget.tagVM.bulkRemoveFromGroup(widget.queueId);
    await _loadDisplayItems();
  }
}
