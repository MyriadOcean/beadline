import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library/library_view_model.dart';
import '../models/tag_extensions.dart';
import '../widgets/cached_thumbnail.dart';

class ReferenceSongList extends ConsumerWidget {
  const ReferenceSongList({
    required this.refTag,
    required this.refItems,
    required this.onPlaySong,
    super.key,
  });

  final Tag refTag;
  final List<TagItem> refItems;
  final ValueChanged<String> onPlaySong;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final libraryVM = ref.watch(libraryViewModelProvider);

    final songItems = refItems
        .where((i) => i.itemType == TagItemType.songUnit)
        .toList();

    if (songItems.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          'Referenced collection is empty',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: songItems.map((refItem) {
        final song = libraryVM.songUnits
            .where((s) => s.id == refItem.targetId)
            .firstOrNull;
        return ListTile(
          dense: true,
          leading: song != null && song.metadata.thumbnailSourceId != null
              ? CachedThumbnail(
                  metadata: song.metadata,
                  width: 28,
                  height: 28,
                  borderRadius: BorderRadius.circular(4),
                  placeholderColor: theme.colorScheme.tertiary,
                  placeholderBackgroundColor:
                      theme.colorScheme.tertiaryContainer.withValues(
                        alpha: 0.5,
                      ),
                )
              : CircleAvatar(
                  radius: 14,
                  backgroundColor:
                      theme.colorScheme.tertiaryContainer.withValues(
                        alpha: 0.5,
                      ),
                  child: Icon(
                    Icons.music_note,
                    size: 14,
                    color: theme.colorScheme.tertiary,
                  ),
                ),
          title: Text(
            song?.metadata.title ?? 'Unknown',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            song?.metadata.artistDisplay ?? '',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: IconButton(
            icon: const Icon(Icons.play_arrow, size: 18),
            onPressed: () => onPlaySong(refItem.targetId),
            tooltip: 'Play',
          ),
          onTap: () => onPlaySong(refItem.targetId),
        );
      }).toList(),
    );
  }
}
