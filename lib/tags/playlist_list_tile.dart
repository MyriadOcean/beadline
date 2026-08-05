import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../models/tag_extensions.dart';
import 'tag_view_model.dart';

class PlaylistListTile extends ConsumerWidget {
  const PlaylistListTile({
    required this.tag,
    required this.isSelected,
    required this.index,
    required this.onTap,
    this.onDeleted,
    super.key,
  });

  final Tag tag;
  final bool isSelected;
  final int index;
  final VoidCallback onTap;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final metadata = tag.metadata;
    final isLocked = metadata?.isLocked ?? false;
    final tagNotifier = ref.read(tagViewModelProvider.notifier);
    final count = countSongUnits(tagNotifier, metadata);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onSecondaryTapUp: (details) {
        _showItemContextMenu(
          context,
          ref,
          details.globalPosition,
          tag,
          onDeleted: onDeleted,
        );
      },
      onLongPressStart: (details) {
        _showItemContextMenu(
          context,
          ref,
          details.globalPosition,
          tag,
          onDeleted: onDeleted,
        );
      },
      child: ReorderableDragStartListener(
        index: index,
        child: ListTile(
          leading: Icon(
            isLocked ? Icons.lock : Icons.playlist_play,
            color: isLocked ? theme.colorScheme.secondary : null,
          ),
          title: Text(tag.name),
          subtitle: Text('$count ${context.t.common.songs}'),
          selected: isSelected,
          selectedTileColor: theme.colorScheme.primaryContainer.withValues(
            alpha: 0.3,
          ),
          trailing: PopupMenuButton<String>(
            onSelected: (action) =>
                _handleAction(context, ref, tag, action, onDeleted: onDeleted),
            itemBuilder: (ctx) => [
              PopupMenuItem(
                value: 'lock',
                child: ListTile(
                  leading: Icon(isLocked ? Icons.lock_open : Icons.lock),
                  title: Text(
                    isLocked
                        ? context.t.playlists.unlock
                        : context.t.playlists.lock,
                  ),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'rename',
                child: ListTile(
                  leading: const Icon(Icons.edit),
                  title: Text(context.t.common.rename),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'delete',
                child: ListTile(
                  leading: const Icon(Icons.delete, color: Colors.red),
                  title: Text(
                    context.t.common.delete,
                    style: const TextStyle(color: Colors.red),
                  ),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

int countSongUnits(TagNotifier tagNotifier, TagMetadata? metadata) {
  if (metadata == null) return 0;
  return countSongUnitsRecursive(tagNotifier, metadata.items, <String>{});
}

int countSongUnitsRecursive(
  TagNotifier tagNotifier,
  List<TagItem> items,
  Set<String> visited,
) {
  var count = 0;
  for (final item in items) {
    if (item.itemType == TagItemType.songUnit) {
      count++;
    } else if (item.itemType == TagItemType.tagReference) {
      if (visited.contains(item.targetId)) continue;
      visited.add(item.targetId);
      final refTag = tagNotifier.getTagById(item.targetId);
      if (refTag != null && refTag.metadata != null) {
        count += countSongUnitsRecursive(
          tagNotifier,
          refTag.metadata!.items,
          visited,
        );
      }
    }
  }
  return count;
}

// ---------------------------------------------------------------------------
// Context menu & actions
// ---------------------------------------------------------------------------

Future<void> _showItemContextMenu(
  BuildContext context,
  WidgetRef ref,
  Offset position,
  Tag tag, {
  VoidCallback? onDeleted,
}) {
  final metadata = tag.metadata;
  final isLocked = metadata?.isLocked ?? false;

  return showMenu<String>(
    context: context,
    position: RelativeRect.fromLTRB(
      position.dx,
      position.dy,
      position.dx,
      position.dy,
    ),
    items: [
      PopupMenuItem(
        value: 'lock',
        child: ListTile(
          leading: Icon(isLocked ? Icons.lock_open : Icons.lock),
          title: Text(
            isLocked ? context.t.playlists.unlock : context.t.playlists.lock,
          ),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'rename',
        child: ListTile(
          leading: const Icon(Icons.edit),
          title: Text(context.t.common.rename),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'delete',
        child: ListTile(
          leading: const Icon(Icons.delete, color: Colors.red),
          title: Text(
            context.t.common.delete,
            style: const TextStyle(color: Colors.red),
          ),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    ],
  ).then((value) {
    if (value == null || !context.mounted) return;
    _handleAction(context, ref, tag, value, onDeleted: onDeleted);
  });
}

void _handleAction(
  BuildContext context,
  WidgetRef ref,
  Tag tag,
  String action, {
  VoidCallback? onDeleted,
}) {
  switch (action) {
    case 'lock':
      _toggleLock(ref, tag.id);
    case 'rename':
      _showRenameDialog(context, ref, tag);
    case 'delete':
      _showDeleteDialog(context, ref, tag, onDeleted: onDeleted);
  }
}

void _toggleLock(WidgetRef ref, String collectionId) {
  ref.read(tagViewModelProvider.notifier).toggleLock(collectionId);
}

void _showRenameDialog(BuildContext context, WidgetRef ref, Tag tag) {
  final nameController = TextEditingController(text: tag.name);
  final tagViewModel = ref.read(tagViewModelProvider.notifier);

  showDialog<bool?>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(context.t.playlists.renamePlaylist),
      content: TextField(
        controller: nameController,
        decoration: InputDecoration(labelText: context.t.common.rename),
        autofocus: true,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(context.t.common.cancel),
        ),
        FilledButton(
          onPressed: () async {
            final name = nameController.text.trim();
            if (name.isNotEmpty && name != tag.name) {
              await tagViewModel.renameTag(tag.id, name);
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
            }
          },
          child: Text(context.t.common.rename),
        ),
      ],
    ),
  );
}

void _showDeleteDialog(
  BuildContext context,
  WidgetRef ref,
  Tag tag, {
  VoidCallback? onDeleted,
}) {
  final tagViewModel = ref.read(tagViewModelProvider.notifier);

  showDialog<bool?>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(context.t.playlists.deletePlaylist),
      content: Text(
        '${context.t.playlists.deletePlaylistConfirm} "${tag.name}"?\n\n'
        '${context.t.playlists.deletePlaylistNote}.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(context.t.common.cancel),
        ),
        TextButton(
          onPressed: () async {
            await tagViewModel.deleteTag(tag.id);
            onDeleted?.call();
            if (dialogContext.mounted) Navigator.of(dialogContext).pop();
          },
          style: TextButton.styleFrom(foregroundColor: Colors.red),
          child: Text(context.t.common.delete),
        ),
      ],
    ),
  );
}
