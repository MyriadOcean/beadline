import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../core/snackbar_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../i18n/translations.g.dart';
import 'import_export_service.dart';
import '../models/configuration_mode.dart';
import '../models/library_item.dart';
import '../models/library_location.dart';
import '../models/song_unit.dart';
import '../models/tag_extensions.dart';
import '../player/export_video_page.dart';
import '../player/player_view_model.dart';
import '../settings/settings_view_model.dart';
import '../sharing/room_view_model.dart';
import '../tags/tag_view_model.dart';
import '../views/widgets/loading_indicator.dart';
import '../widgets/library_action_dialogs.dart';
import '../widgets/merge_song_units_dialog.dart';
import 'library_content.dart';
import 'library_search_bar.dart';
import 'library_toolbar.dart';
import 'library_view_model.dart';
import 'song_unit_editor_view_model.dart';

class LibraryView extends ConsumerStatefulWidget {
  const LibraryView({super.key});

  @override
  ConsumerState<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends ConsumerState<LibraryView> {
  bool _isGridView = false;
  final Set<String> _selectedIds = {};
  bool _isSelectionMode = false;
  Map<String, LibraryLocation> _libraryLocations = {};
  String? _libraryLocationFilter;
  String _searchQuery = '';
  Set<String>? _matchingSearchIds;
  final _searchBarKey = GlobalKey<LibrarySearchBarState>();

  void _onSearchResult(String query, Set<String>? matchingIds) {
    setState(() {
      _searchQuery = query;
      _matchingSearchIds = matchingIds;
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(libraryViewModelProvider.notifier).loadAndSync();
      _loadLibraryLocations();
    });
  }

  Future<void> _loadLibraryLocations() async {
    final locations = await ref
        .read(libraryViewModelProvider.notifier)
        .loadLibraryLocations();
    if (mounted) {
      setState(() => _libraryLocations = locations);
    }
  }

  String? _getLibraryLocationName(SongUnit songUnit) {
    if (songUnit.libraryLocationId == null) return null;
    return _libraryLocations[songUnit.libraryLocationId]?.name;
  }

  @override
  Widget build(BuildContext context) {
    final viewModel = ref.watch(libraryViewModelProvider);
    final roomVM = ref.read(roomViewModelProvider.notifier);

    if (!roomVM.canViewLibrary) {
      return Scaffold(
        appBar: AppBar(title: Text(context.t.nav.library)),
        body: Container(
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
                  'Library access is restricted by the room host.',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: LibraryToolbar(
        isSelectionMode: _isSelectionMode,
        selectedIds: _selectedIds,
        isGridView: _isGridView,
        libraryLocations: _libraryLocations,
        libraryLocationFilter: _libraryLocationFilter,
        onClearSelection: _clearSelection,
        onSelectAll: () => _selectAll(viewModel.libraryItems),
        onAddToQueue: _addSelectedToQueue,
        onAddToPlaylist: _addSelectedToPlaylist,
        onAddTagsToSelected: _addTagsToSelected,
        onPromoteToSongUnits: _convertSelectedToSongUnits,
        onMergeSelected: _mergeSelected,
        onExportSelected: _exportSelected,
        onDeleteSelected: _deleteSelected,
        onToggleGridView: () => setState(() => _isGridView = !_isGridView),
        onImport: () => _importSongUnits(context),
        onRefresh: () {
          ref.read(libraryViewModelProvider.notifier).refresh();
          _loadLibraryLocations();
        },
        onFilterChanged: (filter) =>
            setState(() => _libraryLocationFilter = filter),
      ),
      body: Stack(
        children: [
          LoadingOverlay(
            isLoading: viewModel.isLoading,
            message: context.t.library.loading,
            child: GestureDetector(
              onTap: () => _searchBarKey.currentState?.dismissSuggestions(),
              behavior: HitTestBehavior.translucent,
              child: Column(
                children: [
                  if (!_isSelectionMode)
                    LibrarySearchBar(
                      key: _searchBarKey,
                      visible: !_isSelectionMode,
                      onSearchResult: _onSearchResult,
                    ),
                  Expanded(
                    child: LibraryContent(
                      isGridView: _isGridView,
                      isSelectionMode: _isSelectionMode,
                      selectedIds: _selectedIds,
                      searchQuery: _searchQuery,
                      matchingSearchIds: _matchingSearchIds,
                      libraryLocationFilter: _libraryLocationFilter,
                      libraryLocations: _libraryLocations,
                      getLibraryLocationName: _getLibraryLocationName,
                      onItemTap: (songUnit) {
                        if (_isSelectionMode) {
                          _toggleSelection(songUnit.id);
                        } else {
                          _handleItemAction(context, songUnit, 'add_to_queue');
                        }
                      },
                      onItemLongPress: (songUnit) {
                        if (!_isSelectionMode) {
                          setState(() {
                            _isSelectionMode = true;
                            _selectedIds.add(songUnit.id);
                          });
                        }
                      },
                      onMenuAction: (songUnit, action) =>
                          _handleItemAction(context, songUnit, action),
                      onImport: () => _importSongUnits(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (viewModel.isOperationInProgress)
            LibraryProgressOverlay(viewModel: viewModel),
        ],
      ),
      floatingActionButton: _isSelectionMode
          ? const SizedBox.shrink()
          : _LibraryFab(onCreateSongUnit: () => _createSongUnit(context)),
    );
  }

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedIds.contains(id)) {
        _selectedIds.remove(id);
        if (_selectedIds.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedIds.add(id);
      }
    });
  }

  void _selectAll(List<LibraryItem> items) {
    setState(() {
      _selectedIds.addAll(
        items.map((item) => item.id).where((id) => id.isNotEmpty),
      );
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedIds.clear();
      _isSelectionMode = false;
    });
  }

  void _handleItemAction(
    BuildContext context,
    SongUnit songUnit,
    String action,
  ) {
    final tagViewModel = ref.read(tagViewModelProvider.notifier);
    final playerViewModel = ref.read(playerViewModelProvider.notifier);
    final libraryViewModel = ref.read(libraryViewModelProvider.notifier);
    final roomVM = ref.read(roomViewModelProvider.notifier);

    if ((action == 'add_to_queue' || action == 'play') &&
        !roomVM.canAddToQueue) {
      safeSnackBar(
        context,
        SnackBar(content: Text(context.t.room.addDisabled)),
      );
      return;
    }

    // Export reads local files, so it is handled before the remote-device
    // branch — a controller device has nothing to export.
    if (action == 'export_video') {
      if (songUnit.isRemote) return;
      context.push(ExportVideoPage.route, extra: songUnit);
      return;
    }

    // Remote device: queue it on the host instead of playing locally.
    // Only the queue/play actions map to a remote add — other actions
    // (edit/delete/…) must not silently become queue additions.
    if (!roomVM.canPlayLocally &&
        (action == 'play' || action == 'add_to_queue')) {
      unawaited(roomVM.addToRemoteQueue(songUnit.id));
      safeSnackBar(
        context,
        SnackBar(
          content: Text(
            context.t.search.addedToQueue.replaceAll(
              '{title}',
              songUnit.metadata.title,
            ),
          ),
        ),
      );
      return;
    }

    switch (action) {
      case 'play':
        if (songUnit.isRemote) {
          tagViewModel.requestSongWithUnit(songUnit).then((wasFirstSong) {
            if (wasFirstSong) {
              playerViewModel.play(songUnit);
            }
          });
          break;
        }
        tagViewModel.requestSong(songUnit.id);
        playerViewModel.play(songUnit);
        break;
      case 'add_to_queue':
        if (songUnit.isRemote) {
          tagViewModel.requestSongWithUnit(songUnit).then((wasFirstSong) {
            if (wasFirstSong) {
              playerViewModel.play(songUnit);
            }
          });
        } else {
          tagViewModel.requestSong(songUnit.id).then((wasFirstSong) {
            if (wasFirstSong) {
              playerViewModel.play(songUnit);
            }
          });
        }
        safeSnackBar(
          context,
          SnackBar(
            content: Text(
              context.t.search.addedToQueue.replaceAll(
                '{title}',
                songUnit.metadata.title,
              ),
            ),
          ),
        );
        break;
      case 'edit':
        if (songUnit.isRemote) {
          playerViewModel.play(songUnit);
          break;
        }
        context.push('/song-unit-editor', extra: songUnit.id);
        break;
      case 'add_to_playlist':
        _showAddToPlaylistDialog(context, songUnit);
        break;
      case 'export':
        _exportSongUnit(context, songUnit.id);
        break;
      case 'promote':
        _promoteSongUnit(context, songUnit);
        break;
      case 'delete':
        _showDeleteDialog(context, songUnit, libraryViewModel);
        break;
    }
  }

  void _showAddToPlaylistDialog(BuildContext context, SongUnit songUnit) async {
    final playlistName = await showDialog<String?>(
      context: context,
      builder: (_) => AddToPlaylistDialog(
        songUnit: songUnit,
        onCreatePlaylist: () => _showCreatePlaylistDialog(context, songUnit),
      ),
    );
    if (!mounted || playlistName == null) return;
    safeSuccessSnackBar(
      context,
      context.t.playlists.addedToPlaylist.replaceAll('{name}', playlistName),
    );
  }

  void _showCreatePlaylistDialog(
    BuildContext context,
    SongUnit songUnit,
  ) async {
    final name = await showDialog<String?>(
      context: context,
      builder: (_) => CreatePlaylistDialog(songUnit: songUnit),
    );
    if (!mounted || name == null) return;
    safeSuccessSnackBar(
      context,
      context.t.playlists.createdPlaylistAndAdded.replaceAll('{name}', name),
    );
  }

  void _showDeleteDialog(
    BuildContext context,
    SongUnit songUnit,
    LibraryNotifier viewModel,
  ) async {
    final result = await showDialog<DeleteSongUnitResult>(
      context: context,
      builder: (_) => DeleteSongUnitDialog(songUnit: songUnit),
    );
    if (!mounted || result == null) return;
    if (result.success) {
      final msg = result.deletedConfigFile
          ? 'Deleted "${result.title}" and its configuration file.'
          : 'Deleted "${result.title}".';
      safeSuccessSnackBar(context, msg);
    } else {
      safeSnackBar(
        context,
        SnackBar(
          content: Text('Failed to delete: ${result.error ?? "Unknown error"}'),
        ),
      );
    }
  }

  void _deleteSelected() {
    final libraryViewModel = ref.read(libraryViewModelProvider.notifier);

    final selectedItems = libraryViewModel.songUnits
        .where((s) => _selectedIds.contains(s.id))
        .toList();

    showDialog<bool?>(
      context: context,
      builder: (dialogContext) => BulkDeleteDialog(
        selectedItems: selectedItems,
        onConfirm: () async {
          for (final songUnit in selectedItems) {
            await libraryViewModel.deleteSongUnit(songUnit.id);
          }

          _clearSelection();

          if (mounted) {
            libraryViewModel.refresh();
            final snackBar = SnackBar(
              content: Text(
                context.t.library.deletedItems.replaceAll(
                  '{count}',
                  selectedItems.length.toString(),
                ),
              ),
            );
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) safeSnackBar(context, snackBar);
            });
          }
        },
      ),
    );
  }

  void _addSelectedToQueue() async {
    final tagViewModel = ref.read(tagViewModelProvider.notifier);
    final libraryViewModel = ref.read(libraryViewModelProvider.notifier);
    final playerViewModel = ref.read(playerViewModelProvider.notifier);
    final roomVM = ref.read(roomViewModelProvider.notifier);

    // Resolve selection from the *displayed* list, which is local items plus
    // the host catalog for a guest. `libraryViewModel.songUnits` only holds
    // the local library, so selected remote items used to resolve to nothing.
    final allSongUnits = mergeRemoteItems(ref, libraryViewModel.libraryItems)
        .map((item) => item.songUnit)
        .where((s) => _selectedIds.contains(s.id))
        .toList();

    final totalCount = allSongUnits.length;
    _clearSelection();

    if (allSongUnits.isEmpty) return;

    if (!roomVM.canAddToQueue) {
      if (mounted) {
        safeSnackBar(
          context,
          SnackBar(content: Text(context.t.room.addDisabled)),
        );
      }
      return;
    }

    if (!roomVM.canPlayLocally) {
      unawaited(
        roomVM.addSongsToRemoteQueue(
          allSongUnits.map((song) => song.id).toList(),
        ),
      );
      if (mounted) {
        safeSnackBar(
          context,
          SnackBar(
            content: Text(
              context.t.library.addedItemsToQueue.replaceAll(
                '{count}',
                totalCount.toString(),
              ),
            ),
          ),
        );
      }
      return;
    }

    final wasFirst = await tagViewModel.requestSongsBatch(allSongUnits);
    if (wasFirst) {
      playerViewModel.play(allSongUnits.first);
    }

    if (mounted) {
      safeSnackBar(
        context,
        SnackBar(
          content: Text(
            context.t.library.addedItemsToQueue.replaceAll(
              '{count}',
              totalCount.toString(),
            ),
          ),
        ),
      );
    }
  }

  void _convertSelectedToSongUnits() async {
    final libraryViewModel = ref.read(libraryViewModelProvider.notifier);
    final settingsViewModel = ref.read(settingsViewModelProvider.notifier);

    final selectedTemporary = libraryViewModel.songUnits
        .where((s) => _selectedIds.contains(s.id) && s.isTemporary)
        .toList();

    if (selectedTemporary.isEmpty) {
      safeSnackBar(
        context,
        SnackBar(content: Text(context.t.library.noTemporaryEntriesSelected)),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.t.library.actions.promoteToSongUnits),
        content: Text(
          'Promote ${selectedTemporary.length} ${selectedTemporary.length == 1 ? "entry" : "entries"} to full Song Units?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(context.t.common.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(context.t.library.actions.promoteToSongUnits),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    var successCount = 0;
    for (final tempUnit in selectedTemporary) {
      try {
        final promoted = tempUnit.promote();
        await libraryViewModel.updateSongUnitWithConfig(
          songUnit: promoted,
          configMode: settingsViewModel.configMode,
          libraryLocations: settingsViewModel.settings?.libraryLocations ?? [],
        );
        successCount++;
      } catch (e) {
        debugPrint('Error promoting song unit ${tempUnit.id}: $e');
      }
    }

    if (mounted) {
      safeSnackBar(
        context,
        SnackBar(
          content: Text(
            'Promoted $successCount of ${selectedTemporary.length} ${selectedTemporary.length == 1 ? "entry" : "entries"}',
          ),
        ),
      );
      _clearSelection();
      libraryViewModel.refresh();
    }
  }

  void _addSelectedToPlaylist() {
    final tagViewModel = ref.read(tagViewModelProvider.notifier);

    final playlistTags = tagViewModel.allTags
        .where((t) => t.isPlaylist)
        .toList();

    showDialog<bool?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          context.t.library.addSongsToPlaylistTitle.replaceAll(
            '{count}',
            _selectedIds.length.toString(),
          ),
        ),
        content: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (playlistTags.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(context.t.library.noPlaylistsCreateFirst),
                )
              else
                ...playlistTags.map((tag) {
                  return ListTile(
                    leading: const Icon(Icons.playlist_add),
                    title: Text(tag.name),
                    onTap: () async {
                      for (final id in _selectedIds) {
                        await tagViewModel.addToPlaylist(tag.id, id);
                      }
                      if (dialogContext.mounted) {
                        Navigator.of(dialogContext).pop();
                      }
                      if (mounted) {
                        safeSnackBar(
                          context,
                          SnackBar(
                            content: Text(
                              'Added ${_selectedIds.length} song(s) to "${tag.name}"',
                            ),
                          ),
                        );
                        _clearSelection();
                      }
                    },
                  );
                }),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.add),
                title: Text(context.t.playlists.createPlaylist),
                onTap: () {
                  Navigator.of(dialogContext).pop();
                  _showCreatePlaylistForSelectedDialog();
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(context.t.common.cancel),
          ),
        ],
      ),
    );
  }

  void _addTagsToSelected() {
    final tagViewModel = ref.read(tagViewModelProvider.notifier);
    final libraryViewModel = ref.read(libraryViewModelProvider.notifier);

    final userTags = tagViewModel.getTagPanelTags();

    final selectedTagIds = <String>{};

    showDialog<bool?>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(
            context.t.library.addSongsToPlaylistTitle.replaceAll(
              '{count}',
              _selectedIds.length.toString(),
            ),
          ),
          content: SizedBox(
            width: 300,
            height: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (userTags.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'No user tags yet. Create tags in the Tags section.',
                    ),
                  )
                else
                  Expanded(
                    child: ListView(
                      children: userTags.map((tag) {
                        var displayName = tag.name;
                        if (tag.parentId != null) {
                          final pathParts = <String>[tag.name];
                          Tag? current = tag;
                          while (current?.parentId != null) {
                            try {
                              current = tagViewModel.allTags.firstWhere(
                                (t) => t.id == current!.parentId,
                              );
                              pathParts.insert(0, current.name);
                            } catch (e) {
                              break;
                            }
                          }
                          displayName = pathParts.join('/');
                        }

                        final isSelected = selectedTagIds.contains(tag.id);
                        return CheckboxListTile(
                          title: Text(displayName),
                          value: isSelected,
                          onChanged: (selected) {
                            setState(() {
                              if (selected == true) {
                                selectedTagIds.add(tag.id);
                              } else {
                                selectedTagIds.remove(tag.id);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
              },
              child: Text(context.t.common.cancel),
            ),
            FilledButton(
              onPressed: selectedTagIds.isEmpty
                  ? null
                  : () async {
                      for (final songUnitId in _selectedIds) {
                        final songUnit = await libraryViewModel.getSongUnit(
                          songUnitId,
                        );
                        if (songUnit != null) {
                          final updatedTagIds = {
                            ...songUnit.tagIds,
                            ...selectedTagIds,
                          }.toList();
                          final updatedSongUnit = songUnit.copyWith(
                            tagIds: updatedTagIds,
                          );
                          await libraryViewModel.updateSongUnit(
                            updatedSongUnit,
                          );
                        }
                      }

                      if (dialogContext.mounted) {
                        Navigator.of(dialogContext).pop();
                      }

                      if (mounted) {
                        safeSnackBar(
                          context,
                          SnackBar(
                            content: Text(
                              'Added ${selectedTagIds.length} tag(s) to ${_selectedIds.length} song(s)',
                            ),
                          ),
                        );
                        _clearSelection();
                      }
                    },
              child: Text(context.t.library.actions.addTagsToSelected),
            ),
          ],
        ),
      ),
    );
  }

  void _showCreatePlaylistForSelectedDialog() {
    final nameController = TextEditingController();
    final tagViewModel = ref.read(tagViewModelProvider.notifier);

    showDialog<bool?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.t.playlists.createPlaylist),
        content: TextField(
          controller: nameController,
          decoration: const InputDecoration(
            labelText: 'Playlist Name',
            hintText: 'Enter playlist name',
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
                await tagViewModel.createPlaylist(name);
                for (final id in _selectedIds) {
                  await tagViewModel.addToPlaylist(name, id);
                }
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
                if (mounted) {
                  safeSnackBar(
                    context,
                    SnackBar(
                      content: Text(
                        'Created "$name" and added ${_selectedIds.length} song(s)',
                      ),
                    ),
                  );
                  _clearSelection();
                }
              }
            },
            child: Text(context.t.playlists.createAndAdd),
          ),
        ],
      ),
    );
  }

  void _mergeSelected() {
    final libraryViewModel = ref.read(libraryViewModelProvider.notifier);
    final selectedSongs = libraryViewModel.songUnits
        .where((s) => _selectedIds.contains(s.id))
        .toList();

    if (selectedSongs.length < 2) return;

    showDialog<bool?>(
      context: context,
      builder: (dialogContext) => MergeSongUnitsDialog(
        songUnits: selectedSongs,
        onMerge: (mergedSongUnit, deleteOriginals) async {
          await libraryViewModel.addSongUnit(mergedSongUnit);

          if (deleteOriginals) {
            for (final song in selectedSongs) {
              await libraryViewModel.deleteSongUnit(song.id);
            }
          }

          if (mounted) {
            final snackBar = SnackBar(
              content: Text(
                'Merged ${selectedSongs.length} song units into "${mergedSongUnit.metadata.title}"',
              ),
            );
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) safeSnackBar(context, snackBar);
            });
            _clearSelection();
          }
        },
      ),
    );
  }

  Future<void> _exportSongUnit(BuildContext context, String id) async {
    final libraryViewModel = ref.read(libraryViewModelProvider.notifier);
    final songUnit = await libraryViewModel.getSongUnit(id);
    if (songUnit == null) return;

    final sanitizedTitle = _sanitizeFileName(songUnit.metadata.title);
    final hash = songUnit.id.length >= 8
        ? songUnit.id.substring(0, 8)
        : songUnit.id;
    final defaultFileName = '${sanitizedTitle}_$hash.zip';

    final bytes = await libraryViewModel.exportSongUnitToBytes(id);
    if (bytes == null) return;

    final uri = await FilePicker.saveFile(
      dialogTitle: 'Export Song Unit',
      fileName: defaultFileName,
      bytes: bytes,
    );

    if (uri != null && context.mounted) {
      safeSnackBar(
        context,
        SnackBar(
          content: Text(
            context.t.library.exportedTo.replaceAll('{path}', uri.path),
          ),
        ),
      );
    }
  }

  Future<void> _exportSelected() async {
    final libraryViewModel = ref.read(libraryViewModelProvider.notifier);

    String defaultFileName;
    if (_selectedIds.length == 1) {
      final songUnit = await libraryViewModel.getSongUnit(_selectedIds.first);
      if (songUnit != null) {
        final sanitizedTitle = _sanitizeFileName(songUnit.metadata.title);
        final hash = songUnit.id.length >= 8
            ? songUnit.id.substring(0, 8)
            : songUnit.id;
        defaultFileName = '${sanitizedTitle}_$hash.zip';
      } else {
        defaultFileName = 'export.zip';
      }
    } else {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      defaultFileName =
          'batch_export_${_selectedIds.length}_songs_$timestamp.zip';
    }

    final bytes = await libraryViewModel.exportSongUnitsToBytes(
      _selectedIds.toList(),
    );
    if (bytes == null) return;

    final uri = await FilePicker.saveFile(
      dialogTitle: 'Export Selected Song Units',
      fileName: defaultFileName,
      bytes: bytes,
    );

    if (uri != null && mounted) {
      safeSnackBar(
        context,
        SnackBar(
          content: Text(
            'Exported ${_selectedIds.length} song(s) to ${uri.path}',
          ),
        ),
      );
      _clearSelection();
    }
  }

  String _sanitizeFileName(String name) {
    if (name.isEmpty) return 'untitled';
    return name
        .replaceAll(RegExp(r'[<>:"/\\|?*]'), '_')
        .replaceAll(RegExp(r'\s+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .trim();
  }

  Future<void> _importSongUnits(BuildContext context) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
      dialogTitle: 'Select ZIP file to import',
    );

    if (files.isEmpty) return;

    final filePath = files.single.path;
    if (filePath == null) return;

    final viewModel = ref.read(libraryViewModelProvider.notifier);
    final importResult = await viewModel.importSongUnits(File(filePath));

    if (importResult != null && mounted) {
      _showImportResultDialog(context, importResult);
    }
  }

  void _showImportResultDialog(
    BuildContext context,
    ImportResult importResult,
  ) {
    showDialog<bool?>(
      context: context,
      builder: (context) => ImportResultDialog(importResult: importResult),
    );
  }

  void _createSongUnit(BuildContext context) {
    ref.invalidate(songUnitEditorViewModelProvider);
    context.push('/song-unit-editor');
  }

  Future<void> _promoteSongUnit(
    BuildContext context,
    SongUnit tempSongUnit,
  ) async {
    final libraryViewModel = ref.read(libraryViewModelProvider.notifier);
    final settingsViewModel = ref.read(settingsViewModelProvider.notifier);

    final result = await libraryViewModel.promoteTemporary(
      tempSongUnit,
      configMode: settingsViewModel.configMode,
      libraryLocations: settingsViewModel.settings?.libraryLocations ?? [],
    );

    if (!result.success) {
      if (context.mounted) {
        safeSnackBar(
          context,
          SnackBar(
            content: Text('Failed to promote: ${libraryViewModel.error}'),
          ),
        );
      }
      return;
    }

    final discovered = result.discovered;
    if (discovered != null && discovered.hasAnySources && context.mounted) {
      safeSnackBar(
        context,
        SnackBar(
          content: Text(
            'Auto-discovered ${discovered.totalCount} related source(s)',
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    }

    if (context.mounted) {
      await context.push('/song-unit-editor', extra: result.promoted.id);

      await libraryViewModel.refresh();

      if (context.mounted) {
        safeSnackBar(
          context,
          SnackBar(
            content: Text(
              context.t.library.promoted.replaceAll(
                '{displayName}',
                result.promoted.displayName,
              ),
            ),
          ),
        );
      }
    }
  }
}

class _LibraryFab extends ConsumerWidget {
  const _LibraryFab({required this.onCreateSongUnit});

  final VoidCallback onCreateSongUnit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsViewModel = ref.watch(settingsViewModelProvider);
    final isInPlaceMode =
        settingsViewModel.configMode == ConfigurationMode.inPlace;
    final hasLibraryLocations =
        settingsViewModel.settings?.libraryLocations.isNotEmpty ?? false;

    final isDisabled = isInPlaceMode && !hasLibraryLocations;

    return FloatingActionButton(
      heroTag: null,
      onPressed: isDisabled ? null : onCreateSongUnit,
      tooltip: isDisabled
          ? 'Configure library locations in Settings to add Song Units'
          : 'Add Song Unit',
      backgroundColor: isDisabled ? Colors.grey : null,
      child: const Icon(Icons.add),
    );
  }
}
