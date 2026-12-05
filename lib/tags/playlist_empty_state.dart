import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import 'tag_view_model.dart';

class PlaylistEmptyState extends ConsumerWidget {
  const PlaylistEmptyState({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: (details) {
        _showCreateDialog(context, ref, details.globalPosition);
      },
      onLongPressStart: (details) {
        _showCreateDialog(context, ref, details.globalPosition);
      },
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.playlist_play,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 16),
            Text(
              context.t.playlists.noPlaylists,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              context.t.playlists.noPlaylistsHint,
              style: theme.textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

class SelectPlaylistPrompt extends ConsumerWidget {
  const SelectPlaylistPrompt({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.touch_app,
            size: 48,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 16),
          Text(
            context.t.playlists.selectPlaylist,
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ],
      ),
    );
  }
}

class EmptyPlaylistContent extends ConsumerWidget {
  const EmptyPlaylistContent({required this.onContextMenu, super.key});

  final void Function(Offset position) onContextMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: (details) {
        onContextMenu(details.globalPosition);
      },
      onLongPressStart: (details) {
        onContextMenu(details.globalPosition);
      },
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.music_off,
              size: 48,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              context.t.playlists.noPlaylists,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: 8),
            Text(
              context.t.playlists.noPlaylistsHint,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}

void _showCreateDialog(BuildContext context, WidgetRef ref, Offset position) {
  final nameController = TextEditingController();
  final tagViewModel = ref.read(tagViewModelProvider.notifier);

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
        value: 'create_playlist',
        child: ListTile(
          leading: const Icon(Icons.add),
          title: Text(context.t.playlists.createPlaylist),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    ],
  ).then((value) {
    if (value == null || !context.mounted) return;
    if (value == 'create_playlist') {
      showDialog<bool?>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(context.t.playlists.createPlaylist),
          content: TextField(
            controller: nameController,
            decoration: InputDecoration(
              labelText: context.t.playlists.title,
              hintText: context.t.playlists.createPlaylist,
            ),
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
                if (name.isNotEmpty) {
                  await tagViewModel.createCollection(name);
                  if (dialogContext.mounted) {
                    Navigator.of(dialogContext).pop();
                  }
                }
              },
              child: Text(context.t.common.create),
            ),
          ],
        ),
      );
    }
  });
}
