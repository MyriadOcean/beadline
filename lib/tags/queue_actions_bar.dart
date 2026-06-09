import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import 'song_picker_dialog.dart';
import 'tag_view_model.dart';

/// Bottom action bar for queue operations: add songs, clear, delete.
class QueueActionsBar extends ConsumerWidget {
  const QueueActionsBar({
    super.key,
    required this.queueId,
    required this.isActiveQueue,
    required this.onChanged,
  });

  final String queueId;
  final bool isActiveQueue;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tagNotifier = ref.read(tagViewModelProvider.notifier);
    final theme = Theme.of(context);

    Future<void> addSongs() async {
      final selectedSongIds = await showDialog<List<String>>(
        context: context,
        builder: (dialogContext) => const SongPickerDialog(),
      );

      if (selectedSongIds != null &&
          selectedSongIds.isNotEmpty &&
          context.mounted) {
        for (final songId in selectedSongIds) {
          await tagNotifier.addSongUnitToCollection(queueId, songId);
        }
        onChanged();
      }
    }

    Future<void> clearQueue() async {
      await tagNotifier.clearCollection(queueId);
      onChanged();
    }

    Future<void> deleteQueue() async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(context.t.queue.deleteQueue),
          content: Text(context.t.queue.deleteQueueConfirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(context.t.common.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              child: Text(context.t.common.delete),
            ),
          ],
        ),
      );
      if (confirmed == true && context.mounted) {
        await tagNotifier.deleteTag(queueId);
        if (context.mounted) {
          Navigator.of(context).pop();
        }
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: addSongs,
                  icon: const Icon(Icons.add, size: 18),
                  label: Text(context.t.songPicker.addSongs),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: clearQueue,
                  icon: const Icon(Icons.clear_all, size: 18),
                  label: Text(context.t.queue.clearQueue),
                ),
              ),
              const SizedBox(width: 8),
              if (!isActiveQueue)
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: deleteQueue,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: Text(context.t.common.delete),
                    style: FilledButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                  ),
                )
              else
                const Expanded(child: SizedBox.shrink()),
            ],
          ),
        ),
      ],
    );
  }
}
