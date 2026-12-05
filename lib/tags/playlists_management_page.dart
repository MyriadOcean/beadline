import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../core/snackbar_helper.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../library/library_view_model.dart';
import '../models/tag_extensions.dart';
import '../room/room_playlists_view.dart';
import '../sharing/room_view_model.dart';
import '../views/widgets/bulk_action_toolbar.dart';
import '../views/widgets/group_picker_dialog.dart';
import '../widgets/collection/collection_list_view.dart';
import 'playlist_actions_bar.dart';
import 'playlist_content_header.dart';
import 'playlist_empty_state.dart';
import 'playlist_list_tile.dart';
import 'tag_view_model.dart';

class PlaylistsManagementPage extends ConsumerStatefulWidget {
  const PlaylistsManagementPage({super.key});

  @override
  ConsumerState<PlaylistsManagementPage> createState() =>
      PlaylistsManagementPageState();
}

class PlaylistsManagementPageState
    extends ConsumerState<PlaylistsManagementPage> {
  String? _selectedPlaylistId;
  bool _menuOpen = false;

  Timer? _longPressTimer;
  Offset? _longPressPos;

  @override
  void dispose() {
    _longPressTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;
    final showBackButton = isMobile && _selectedPlaylistId != null;

    return Scaffold(
      appBar: AppBar(
        leading: showBackButton
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => setState(() => _selectedPlaylistId = null),
              )
            : null,
        title: Text(context.t.playlists.title),
      ),
      body: _buildBody(context),
    );
  }

  // Body

  Widget _buildBody(BuildContext context) {
    final roomVM = ref.read(roomViewModelProvider.notifier);
    if (!roomVM.canViewPlaylists) {
      return Container(
        color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.5),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.lock,
                size: 48,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                context.t.room.playlistsRestricted,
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

    // A guest browses the current room's playlists, not its own library.
    if (roomVM.isViewingRemoteCatalog) {
      return const RoomPlaylistsView();
    }

    final tagViewModel = ref.watch(tagViewModelProvider);
    if (tagViewModel.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    final playlistTags = tagViewModel.allTags
        .where((t) => t.isCollection && !t.isGroup && !t.isQueueCollection)
        .toList();

    if (playlistTags.isEmpty && _selectedPlaylistId == null) {
      return const PlaylistEmptyState();
    }

    final screenWidth = MediaQuery.of(context).size.width;
    final isMobile = screenWidth < 600;

    if (isMobile) {
      return _selectedPlaylistId != null
          ? _buildPlaylistContent(context, _selectedPlaylistId!)
          : _buildPlaylistList(context, playlistTags);
    }

    return Row(
      children: [
        SizedBox(width: 280, child: _buildPlaylistList(context, playlistTags)),
        const VerticalDivider(width: 1),
        Expanded(
          child: _selectedPlaylistId != null
              ? _buildPlaylistContent(context, _selectedPlaylistId!)
              : const SelectPlaylistPrompt(),
        ),
      ],
    );
  }

  // Playlist list panel

  Widget _buildPlaylistList(BuildContext context, List<Tag> playlistTags) {
    final sorted = List<Tag>.from(playlistTags)
      ..sort(
        (a, b) => (a.metadata?.displayOrder ?? 0).compareTo(
          b.metadata?.displayOrder ?? 0,
        ),
      );

    return Column(
      children: [
        PlaylistActionsBar(playlistCount: sorted.length),
        Expanded(
          child: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (e) {
              if (e.buttons == kSecondaryMouseButton && !_menuOpen) {
                _menuOpen = true;
                _showPlaylistListContextMenu(context, e.position).whenComplete(
                  () {
                    _menuOpen = false;
                  },
                );
              } else if (e.buttons == kPrimaryMouseButton || e.buttons == 0) {
                _longPressPos = e.position;
                _longPressTimer?.cancel();
                _longPressTimer = Timer(const Duration(milliseconds: 500), () {
                  if (!_menuOpen && _longPressPos != null) {
                    _menuOpen = true;
                    _showPlaylistListContextMenu(
                      context,
                      _longPressPos!,
                    ).whenComplete(() {
                      _menuOpen = false;
                    });
                  }
                });
              }
            },
            onPointerUp: (_) {
              _longPressTimer?.cancel();
              _longPressTimer = null;
              _longPressPos = null;
            },
            onPointerCancel: (_) {
              _longPressTimer?.cancel();
              _longPressTimer = null;
              _longPressPos = null;
            },
            onPointerMove: (e) {
              if (_longPressPos != null &&
                  (e.position - _longPressPos!).distance > 10) {
                _longPressTimer?.cancel();
                _longPressTimer = null;
                _longPressPos = null;
              }
            },
            child: ReorderableListView.builder(
              buildDefaultDragHandles: false,
              itemCount: sorted.length,
              onReorder: (oldIndex, newIndex) async {
                if (newIndex > oldIndex) newIndex--;
                if (oldIndex == newIndex) return;
                final reordered = List<Tag>.from(sorted);
                final moved = reordered.removeAt(oldIndex);
                reordered.insert(newIndex, moved);
                final tagVM = ref.read(tagViewModelProvider.notifier);
                await tagVM.reorderPlaylists(
                  reordered.map((t) => t.id).toList(),
                );
              },
              itemBuilder: (context, index) {
                final tag = sorted[index];
                return PlaylistListTile(
                  key: ValueKey('playlist_${tag.id}'),
                  tag: tag,
                  isSelected: tag.id == _selectedPlaylistId,
                  index: index,
                  onTap: () => setState(() => _selectedPlaylistId = tag.id),
                  onDeleted: () {
                    if (_selectedPlaylistId == tag.id) {
                      setState(() => _selectedPlaylistId = null);
                    }
                  },
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  // Playlist content (right panel / mobile detail)

  Widget _buildPlaylistContent(BuildContext context, String playlistTagId) {
    final tagNotifier = ref.read(tagViewModelProvider.notifier);
    final tag = tagNotifier.getTagById(playlistTagId);
    if (tag == null || !tag.isCollection) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(context.t.common.error),
            const SizedBox(height: 8),
            Text('id: $playlistTagId'),
          ],
        ),
      );
    }

    final metadata = tag.metadata;
    final items = metadata?.items ?? [];
    final hasSelection = tagNotifier.hasSelection;

    return Column(
      children: [
        if (hasSelection)
          BulkActionToolbar(
            selectionCount: tagNotifier.selectionCount,
            onMoveToGroup: () =>
                _showBulkMoveGroupPicker(context, playlistTagId),
            onRemoveFromGroup: () =>
                _bulkRemoveFromGroup(context, playlistTagId),
            onClearSelection: tagNotifier.clearSelection,
          )
        else
          PlaylistContentHeader(
            tag: tag,
            items: items,
            onAddToQueue: () => _addPlaylistToQueue(context, tag.id),
          ),
        const Divider(height: 1),
        Expanded(
          child: items.isEmpty
              ? EmptyPlaylistContent(onContextMenu: (_) {})
              : FutureBuilder<List<QueueDisplayItem>>(
                  future: tagNotifier.buildDisplayItemsForCollection(
                    playlistTagId,
                  ),
                  builder: (context, snapshot) {
                    if (!snapshot.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final displayItems = snapshot.data!;
                    if (displayItems.isEmpty) {
                      return EmptyPlaylistContent(onContextMenu: (_) {});
                    }
                    final libraryVM = ref.read(
                      libraryViewModelProvider.notifier,
                    );
                    return CollectionListView(
                      collectionId: playlistTagId,
                      displayItems: displayItems,
                      tagViewModel: tagNotifier,
                      resolveSongUnit: (id) => libraryVM.songUnits
                          .where((s) => s.id == id)
                          .firstOrNull,
                      config: CollectionListConfig(
                        showIndex: true,
                        showCheckbox: hasSelection,
                        showRemoveButton: !hasSelection,
                        draggableSongs: !hasSelection,
                        isSelected: tagNotifier.isSelected,
                        onToggleSelect: tagNotifier.toggleSelection,
                        onSongTap: (song, _) => _playSong(context, song.id),
                        onSongRemove: (songUnitId, groupId, _) {
                          if (groupId != null) {
                            final groupTag = tagNotifier.getTagById(groupId);
                            final groupItems = groupTag?.metadata?.items ?? [];
                            final item = groupItems
                                .where(
                                  (i) =>
                                      i.itemType == TagItemType.songUnit &&
                                      i.targetId == songUnitId,
                                )
                                .firstOrNull;
                            if (item != null) {
                              tagNotifier.removeFromCollection(
                                groupId,
                                item.id,
                              );
                            }
                          } else {
                            final item = items
                                .where(
                                  (i) =>
                                      i.itemType == TagItemType.songUnit &&
                                      i.targetId == songUnitId,
                                )
                                .firstOrNull;
                            if (item != null) {
                              _removeItem(context, playlistTagId, item.id);
                            }
                          }
                        },
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // Bulk operations

  Future<void> _showBulkMoveGroupPicker(
    BuildContext context,
    String playlistTagId,
  ) async {
    final tagNotifier = ref.read(tagViewModelProvider.notifier);
    final tag = tagNotifier.getTagById(playlistTagId);
    if (tag == null) return;

    final groups = <Tag>[];
    for (final item in tag.metadata?.items ?? <TagItem>[]) {
      if (item.itemType == TagItemType.tagReference) {
        final refTag = tagNotifier.getTagById(item.targetId);
        if (refTag != null && refTag.isGroup) {
          groups.add(refTag);
        }
      }
    }

    final selectedGroupId = await showDialog<String>(
      context: context,
      builder: (_) => GroupPickerDialog(groups: groups),
    );

    if (selectedGroupId != null && context.mounted) {
      await tagNotifier.bulkMoveToGroup(playlistTagId, selectedGroupId);
    }
  }

  Future<void> _bulkRemoveFromGroup(
    BuildContext context,
    String playlistTagId,
  ) async {
    final tagNotifier = ref.read(tagViewModelProvider.notifier);
    await tagNotifier.bulkRemoveFromGroup(playlistTagId);
  }

  // Context menu (list level)

  Future<void> _showPlaylistListContextMenu(
    BuildContext context,
    Offset position,
  ) {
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
        _showCreatePlaylistDialog(context);
      }
    });
  }

  // Create playlist dialog

  void _showCreatePlaylistDialog(BuildContext context) {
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

  // Actions

  void _removeItem(BuildContext context, String playlistId, String itemId) {
    ref
        .read(tagViewModelProvider.notifier)
        .removeFromCollection(playlistId, itemId);
  }

  void _playSong(BuildContext context, String songUnitId) {
    final roomVM = ref.read(roomViewModelProvider.notifier);
    if (!roomVM.canPlayLocally) {
      if (!roomVM.canAddToQueue) {
        safeSnackBar(
          context,
          SnackBar(content: Text(context.t.room.addDisabled)),
        );
        return;
      }
      unawaited(roomVM.addToRemoteQueue(songUnitId));
      return;
    }
    ref.read(tagViewModelProvider.notifier).requestSong(songUnitId);
  }

  void _addPlaylistToQueue(BuildContext context, String playlistId) async {
    final tagViewModel = ref.read(tagViewModelProvider.notifier);
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final tag = tagViewModel.getTagById(playlistId);
    final playlistName = tag?.name ?? 'Playlist';

    if (!roomVM.canAddToQueue) {
      safeSnackBar(
        context,
        SnackBar(content: Text(context.t.room.addDisabled)),
      );
      return;
    }

    // A guest cannot create host-side queue groups: flatten the playlist and
    // ask the host to append the songs it owns.
    if (!roomVM.canPlayLocally) {
      final items = await tagViewModel.buildDisplayItemsForCollection(
        playlistId,
      );
      final songIds = items
          .where((item) => item.isSong && item.songUnit != null)
          .map((item) => item.songUnit!.id)
          .toList();
      if (songIds.isEmpty) {
        if (context.mounted) {
          safeSnackBar(
            context,
            SnackBar(content: Text(context.t.common.error)),
          );
        }
        return;
      }
      await roomVM.addSongsToRemoteQueue(songIds);
      if (context.mounted) {
        safeSnackBar(
          context,
          SnackBar(
            content: Text(
              context.t.queue.songs.replaceAll('{count}', '${songIds.length}'),
            ),
          ),
        );
      }
      return;
    }

    final asGroup = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.t.library.actions.addToQueue),
        content: Text('${context.t.playlists.addReferenceTo} "$playlistName"?'),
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

    if (asGroup == null || !context.mounted) return;

    if (asGroup) {
      final group = await tagViewModel.addCollectionToQueue(playlistId);
      if (context.mounted) {
        if (group != null) {
          safeSnackBar(
            context,
            SnackBar(content: Text('${context.t.common.add} "${group.name}"')),
          );
        } else {
          safeSnackBar(
            context,
            SnackBar(content: Text(context.t.common.error)),
          );
        }
      }
    } else {
      final count = await tagViewModel.addCollectionItemsToQueue(playlistId);
      if (context.mounted) {
        if (count > 0) {
          safeSnackBar(
            context,
            SnackBar(
              content: Text(
                context.t.queue.songs.replaceAll('{count}', '$count'),
              ),
            ),
          );
        } else {
          safeSnackBar(
            context,
            SnackBar(content: Text(context.t.common.error)),
          );
        }
      }
    }
  }
}
