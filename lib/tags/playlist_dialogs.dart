import 'package:flutter/material.dart';
import '../core/snackbar_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../models/tag_extensions.dart';
import 'song_picker_dialog.dart';
import 'tag_view_model.dart';

// ---------------------------------------------------------------------------
// Context menus
// ---------------------------------------------------------------------------

Future<void> showPlaylistContentContextMenu(
  BuildContext context,
  WidgetRef ref,
  Offset position,
  String playlistId, {
  required void Function(BuildContext, String) onAddSongs,
  required void Function(BuildContext, String) onCreateGroup,
  required void Function(BuildContext, String) onAddReference,
}) {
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
        value: 'add_songs',
        child: ListTile(
          leading: const Icon(Icons.music_note),
          title: Text(context.t.playlists.addSongs),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'create_group',
        child: ListTile(
          leading: const Icon(Icons.folder),
          title: Text(context.t.playlists.createGroup),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
      PopupMenuItem(
        value: 'add_reference',
        child: ListTile(
          leading: const Icon(Icons.link),
          title: Text(context.t.playlists.addCollectionRef),
          dense: true,
          contentPadding: EdgeInsets.zero,
        ),
      ),
    ],
  ).then((value) {
    if (value == null || !context.mounted) return;
    switch (value) {
      case 'add_songs':
        onAddSongs(context, playlistId);
      case 'create_group':
        onCreateGroup(context, playlistId);
      case 'add_reference':
        onAddReference(context, playlistId);
    }
  });
}

// ---------------------------------------------------------------------------
// Dialogs
// ---------------------------------------------------------------------------

Future<void> showAddSongsDialog(
  BuildContext context,
  WidgetRef ref,
  String playlistId,
) async {
  final tagViewModel = ref.read(tagViewModelProvider.notifier);

  final currentPlaylist = tagViewModel.allTags
      .where((t) => t.id == playlistId && t.isCollection)
      .firstOrNull;

  final currentItems = currentPlaylist?.metadata?.items ?? [];
  final excludeSongIds = currentItems
      .where((item) => item.itemType == TagItemType.songUnit)
      .map((item) => item.targetId)
      .toList();

  final selectedSongIds = await showDialog<List<String>>(
    context: context,
    builder: (dialogContext) =>
        SongPickerDialog(excludeSongIds: excludeSongIds),
  );

  if (selectedSongIds != null &&
      selectedSongIds.isNotEmpty &&
      context.mounted) {
    for (final songId in selectedSongIds) {
      await tagViewModel.addSongUnitToCollection(playlistId, songId);
    }

    if (context.mounted) {
      safeSnackBar(
        context,
        SnackBar(
          content: Text(
            '${context.t.queue.songs.replaceAll('{count}', '${selectedSongIds.length}')} →${context.t.playlists.title}',
          ),
        ),
      );
    }
  }
}

Future<void> showCreateGroupDialog(
  BuildContext context,
  WidgetRef ref,
  String playlistId,
) async {
  final nameController = TextEditingController();
  final tagViewModel = ref.read(tagViewModelProvider.notifier);

  await showDialog<bool?>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(context.t.playlists.createGroupTitle),
      content: TextField(
        controller: nameController,
        decoration: InputDecoration(
          labelText: context.t.playlists.groupName,
          hintText: context.t.playlists.enterGroupName,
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
              final group = await tagViewModel.createCollection(
                name,
                parentId: playlistId,
                isGroup: true,
              );
              await tagViewModel.addCollectionReference(playlistId, group.id);
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
            }
          },
          child: Text(context.t.common.create),
        ),
      ],
    ),
  );
}

Future<void> showAddCollectionReferenceDialog(
  BuildContext context,
  WidgetRef ref,
  String playlistId,
) async {
  final tagViewModel = ref.read(tagViewModelProvider.notifier);

  final availableCollections = tagViewModel.allTags
      .where(
        (t) =>
            t.isCollection &&
            !t.isGroup &&
            !t.isQueueCollection &&
            t.id != playlistId,
      )
      .toList();

  if (availableCollections.isEmpty) {
    if (context.mounted) {
      safeSnackBar(
        context,
        SnackBar(content: Text(context.t.playlists.noOtherCollections)),
      );
    }
    return;
  }

  await showDialog<bool?>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(context.t.playlists.addCollectionRefTitle),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: availableCollections.length,
          itemBuilder: (context, index) {
            final collection = availableCollections[index];
            return ListTile(
              leading: const Icon(Icons.playlist_play),
              title: Text(collection.name),
              subtitle: Text(
                '${collection.metadata?.items.length ?? 0} ${context.t.common.items}',
              ),
              onTap: () async {
                await tagViewModel.addCollectionReference(
                  playlistId,
                  collection.id,
                );
                if (dialogContext.mounted) Navigator.of(dialogContext).pop();
                if (context.mounted) {
                  safeSnackBar(
                    context,
                    SnackBar(
                      content: Text(
                        '${context.t.playlists.addReferenceTo} ${collection.name}',
                      ),
                    ),
                  );
                }
              },
            );
          },
        ),
      ),
    ),
  );
}

Future<bool?> showAddToQueueDialog(BuildContext context) {
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(context.t.library.actions.addToQueue),
      content: const Text('As queue group?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(context.t.common.no),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(context.t.common.yes),
        ),
      ],
    ),
  );
}
