import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../models/tag_extensions.dart';
import 'playlist_list_tile.dart';
import 'tag_view_model.dart';

class PlaylistContentHeader extends ConsumerWidget {
  const PlaylistContentHeader({
    required this.tag,
    required this.items,
    required this.onAddToQueue,
    super.key,
  });

  final Tag tag;
  final List<TagItem> items;
  final VoidCallback onAddToQueue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final metadata = tag.metadata;
    final isLocked = metadata?.isLocked ?? false;
    final tagViewModel = ref.read(tagViewModelProvider.notifier);
    final count = countSongUnits(tagViewModel, metadata);

    return Container(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                isLocked ? Icons.lock : Icons.playlist_play,
                size: 48,
                color: isLocked
                    ? theme.colorScheme.secondary
                    : theme.colorScheme.primary,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            tag.name,
                            style: theme.textTheme.headlineSmall,
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.checklist),
                          onPressed: () {
                            if (tagViewModel.hasSelection) {
                              tagViewModel.clearSelection();
                            } else {
                              tagViewModel.enterSelectionMode();
                            }
                          },
                          tooltip: context.t.playlists.toggleSelectionMode,
                          color: tagViewModel.hasSelection
                              ? theme.colorScheme.primary
                              : null,
                        ),
                        IconButton(
                          icon: Icon(isLocked ? Icons.lock : Icons.lock_open),
                          onPressed: () => tagViewModel.toggleLock(tag.id),
                          tooltip: isLocked
                              ? context.t.playlists.unlock
                              : context.t.playlists.lock,
                          color: isLocked ? theme.colorScheme.secondary : null,
                        ),
                      ],
                    ),
                    Text(
                      '$count ${context.t.common.songs}',
                      style: theme.textTheme.bodyMedium,
                    ),
                    if (isLocked)
                      Text(
                        context.t.playlists.lock,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.secondary,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: items.isNotEmpty ? onAddToQueue : null,
            icon: const Icon(Icons.queue),
            label: Text(context.t.library.actions.addToQueue),
          ),
        ],
      ),
    );
  }
}
