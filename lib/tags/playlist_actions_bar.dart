import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import 'tag_view_model.dart';

class PlaylistActionsBar extends ConsumerWidget {
  const PlaylistActionsBar({
    required this.playlistCount,
    this.onSortChanged,
    this.onFilterTap,
    super.key,
  });

  final int playlistCount;
  final VoidCallback? onSortChanged;
  final VoidCallback? onFilterTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '$playlistCount ${context.t.common.songs}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add),
                onPressed: () => _showCreateDialog(context, ref),
                tooltip: context.t.playlists.createPlaylist,
              ),
              IconButton(
                icon: const Icon(Icons.sort),
                onPressed: onSortChanged,
                tooltip: 'Sort',
              ),
              IconButton(
                icon: const Icon(Icons.filter_list),
                onPressed: onFilterTap,
                tooltip: 'Filter',
              ),
            ],
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

void _showCreateDialog(BuildContext context, WidgetRef ref) {
  final nameController = TextEditingController();
  final tagViewModel = ref.read(tagViewModelProvider.notifier);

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
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
            }
          },
          child: Text(context.t.common.create),
        ),
      ],
    ),
  );
}
