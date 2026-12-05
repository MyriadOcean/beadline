import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/snackbar_helper.dart';
import '../i18n/translations.g.dart';
import '../models/song_unit.dart';
import '../sharing/room_view_model.dart';
import '../src/rust/api/sharing_api.dart';
import '../tags/tag_view_model.dart';
import 'room_content.dart';
import 'room_content_cache.dart';

/// Read-only view of the current room's playlists.
///
/// Guests see the host's playlists plus any provider playlists; they can add a
/// playlist to the room queue but cannot edit it. The host keeps the existing
/// local playlist editor.
class RoomPlaylistsView extends ConsumerWidget {
  const RoomPlaylistsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Rebuild on room revisions and roster/permission changes.
    final content = ref.watch(roomContentProvider);
    ref.watch(roomViewModelProvider);
    final canAdd = ref.read(roomViewModelProvider.notifier).canAddToQueue;

    if (content.playlists.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.playlist_remove,
                size: 48,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                context.t.room.roomPlaylistsEmpty,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: content.playlists.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final playlist = content.playlists[index];
        final providedBy = playlist.providerName;
        return ListTile(
          leading: Icon(
            playlist.isLocked ? Icons.lock : Icons.playlist_play,
          ),
          title: Text(playlist.name),
          subtitle: Text(
            providedBy == null
                ? '${playlist.items.length} ${context.t.common.songs}'
                : context.t.room.providedBy.replaceAll('{name}', providedBy),
          ),
          trailing: IconButton(
            tooltip: context.t.room.addPlaylistToQueue,
            icon: const Icon(Icons.playlist_add),
            onPressed: canAdd
                ? () => _addToQueue(context, ref, playlist)
                : null,
          ),
          onTap: () => _showPlaylist(context, ref, playlist),
        );
      },
    );
  }

  Future<void> _addToQueue(
    BuildContext context,
    WidgetRef ref,
    RoomPlaylist playlist,
  ) async {
    final roomVM = ref.read(roomViewModelProvider.notifier);
    if (!roomVM.canAddToQueue) {
      safeSnackBar(
        context,
        SnackBar(content: Text(context.t.room.addDisabled)),
      );
      return;
    }
    final tagVM = ref.read(tagViewModelProvider.notifier);
    try {
      final added = await addRoomPlaylistToQueue(
        playlistId: playlist.id,
        activeQueueId: tagVM.activeQueueId,
        asGuest: roomVM.isViewingRemoteCatalog,
      );
      if (!context.mounted) return;
      safeSnackBar(
        context,
        SnackBar(
          content: Text(
            context.t.queue.songs.replaceAll('{count}', '$added'),
          ),
        ),
      );
    } catch (_) {
      if (!context.mounted) return;
      safeSnackBar(
        context,
        SnackBar(content: Text(context.t.common.error)),
      );
    }
  }

  void _showPlaylist(
    BuildContext context,
    WidgetRef ref,
    RoomPlaylist playlist,
  ) {
    final content = ref.read(roomContentProvider);
    final songs = playlist.items
        .map((item) => content.songById(item.songUnitId))
        .whereType<SongUnit>()
        .toList();
    final canAdd = ref.read(roomViewModelProvider.notifier).canAddToQueue;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return SizedBox(
          height: MediaQuery.of(sheetContext).size.height * 0.6,
          child: Column(
            children: [
              ListTile(
                title: Text(playlist.name),
                subtitle: playlist.providerName == null
                    ? Text(
                        '${playlist.items.length} ${context.t.common.songs}',
                      )
                    : Text(
                        context.t.room.providedBy.replaceAll(
                          '{name}',
                          playlist.providerName!,
                        ),
                      ),
                trailing: FilledButton.icon(
                  onPressed: canAdd
                      ? () {
                          Navigator.of(sheetContext).pop();
                          _addToQueue(context, ref, playlist);
                        }
                      : null,
                  icon: const Icon(Icons.playlist_add),
                  label: Text(context.t.common.add),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: songs.isEmpty
                    ? Center(
                        child: Text(context.t.room.roomPlaylistEmpty),
                      )
                    : ListView.builder(
                        itemCount: songs.length,
                        itemBuilder: (_, index) {
                          final song = songs[index];
                          return ListTile(
                            dense: true,
                            leading: const Icon(Icons.music_note),
                            title: Text(song.displayName),
                            subtitle: Text(song.metadata.artistDisplay),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
