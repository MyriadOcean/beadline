import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../models/library_item.dart';
import '../models/library_location.dart';
import '../models/song_unit.dart';
import '../room/room_content_cache.dart';
import '../room/room_state.dart';
import '../sharing/room_view_model.dart';
import '../widgets/error_display.dart';
import '../widgets/library_item_widgets.dart';
import 'library_view_model.dart';

/// Room-scoped library view.
///
/// A guest sees the current room's content (host catalog + enabled provider
/// songs) and nothing else: the guest's own library is device-local and only
/// used by the provider subsystem. A host/local device sees its library.
List<LibraryItem> mergeRemoteItems(
  WidgetRef ref,
  List<LibraryItem> localItems,
) {
  try {
    final roomVM = ref.read(roomViewModelProvider.notifier);
    if (!roomVM.isViewingRemoteCatalog) return localItems;

    final content = ref.read(roomContentProvider);
    final hostUrl = activeRoomState.remoteServerUrl ?? '';
    // Host songs arrive with the host's own libraryLocationId; from a guest
    // they are remote, so stamp the presentation marker (provider songs keep
    // their `provider:` marker).
    return content.songs.map((song) {
      if (song.isRemote) return LibraryItem(song);
      return LibraryItem(song.copyWith(libraryLocationId: 'remote:$hostUrl'));
    }).toList();
  } catch (_) {
    return localItems;
  }
}

List<LibraryItem> _filterItems(
  List<LibraryItem> items, {
  String? libraryLocationFilter,
  String searchQuery = '',
  Set<String>? matchingSearchIds,
}) {
  var filtered = items;

  if (libraryLocationFilter != null) {
    filtered = filtered.where((item) {
      return item.songUnit.libraryLocationId == libraryLocationFilter;
    }).toList();
  }

  if (searchQuery.isNotEmpty) {
    filtered = filtered.where((item) {
      final songUnit = item.songUnit;

      if (!item.isTemporary && !item.isRemote && matchingSearchIds != null) {
        return matchingSearchIds.contains(songUnit.id);
      }

      final query = searchQuery;
      final title = songUnit.displayName.toLowerCase();
      final artist = songUnit.metadata.artistDisplay.toLowerCase();
      final album = songUnit.metadata.album.toLowerCase();
      return title.contains(query) ||
          artist.contains(query) ||
          album.contains(query);
    }).toList();
  }

  return filtered;
}

class LibraryContent extends ConsumerWidget {
  const LibraryContent({
    super.key,
    required this.isGridView,
    required this.isSelectionMode,
    required this.selectedIds,
    required this.searchQuery,
    required this.matchingSearchIds,
    required this.libraryLocationFilter,
    required this.libraryLocations,
    required this.getLibraryLocationName,
    required this.onItemTap,
    required this.onItemLongPress,
    required this.onMenuAction,
    required this.onImport,
  });

  final bool isGridView;
  final bool isSelectionMode;
  final Set<String> selectedIds;
  final String searchQuery;
  final Set<String>? matchingSearchIds;
  final String? libraryLocationFilter;
  final Map<String, LibraryLocation> libraryLocations;
  final String? Function(SongUnit) getLibraryLocationName;
  final void Function(SongUnit) onItemTap;
  final void Function(SongUnit) onItemLongPress;
  final void Function(SongUnit, String) onMenuAction;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewModel = ref.watch(libraryViewModelProvider);
    // Room content is the only source for a guest library; rebuild when Rust
    // publishes a new content revision (join snapshot or provider changes).
    ref.watch(roomContentProvider);
    final allItems = mergeRemoteItems(ref, viewModel.libraryItems);

    if (viewModel.error != null && allItems.isEmpty) {
      return _LibraryErrorState(
        error: viewModel.error!,
        onRetry: () {
          ref.read(libraryViewModelProvider.notifier)
            ..clearError()
            ..loadAndSync();
        },
      );
    }

    if (allItems.isEmpty && !viewModel.isLoading) {
      return _LibraryEmptyState(onImport: onImport);
    }

    final filteredItems = _filterItems(
      allItems,
      libraryLocationFilter: libraryLocationFilter,
      searchQuery: searchQuery,
      matchingSearchIds: matchingSearchIds,
    );

    return Column(
      children: [
        if (viewModel.error != null)
          ErrorBanner(
            message: viewModel.error!,
            onDismiss: ref.read(libraryViewModelProvider.notifier).clearError,
            onRetry: ref.read(libraryViewModelProvider.notifier).refresh,
          ),
        Expanded(
          child: isGridView
              ? _LibraryGridView(
                  items: filteredItems,
                  isSelectionMode: isSelectionMode,
                  selectedIds: selectedIds,
                  getLibraryLocationName: getLibraryLocationName,
                  onItemTap: onItemTap,
                  onItemLongPress: onItemLongPress,
                )
              : _LibraryListView(
                  items: filteredItems,
                  isSelectionMode: isSelectionMode,
                  selectedIds: selectedIds,
                  onItemTap: onItemTap,
                  onItemLongPress: onItemLongPress,
                  onMenuAction: onMenuAction,
                ),
        ),
      ],
    );
  }
}

class _LibraryListView extends StatelessWidget {
  const _LibraryListView({
    required this.items,
    required this.isSelectionMode,
    required this.selectedIds,
    required this.onItemTap,
    required this.onItemLongPress,
    required this.onMenuAction,
  });

  final List<LibraryItem> items;
  final bool isSelectionMode;
  final Set<String> selectedIds;
  final void Function(SongUnit) onItemTap;
  final void Function(SongUnit) onItemLongPress;
  final void Function(SongUnit, String) onMenuAction;

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 88),
      itemCount: items.length,
      itemExtent: 80,
      cacheExtent: 500,
      addAutomaticKeepAlives: false,
      itemBuilder: (context, index) {
        final item = items[index];
        final songUnit = item.songUnit;
        final isSelected = selectedIds.contains(songUnit.id);

        return LibraryListItem(
          songUnit: songUnit,
          index: index,
          isSelected: isSelected,
          isSelectionMode: isSelectionMode,
          onTap: () => onItemTap(songUnit),
          onLongPress: () => onItemLongPress(songUnit),
          onMenuAction: (value) => onMenuAction(songUnit, value),
        );
      },
    );
  }
}

class _LibraryGridView extends StatelessWidget {
  const _LibraryGridView({
    required this.items,
    required this.isSelectionMode,
    required this.selectedIds,
    required this.getLibraryLocationName,
    required this.onItemTap,
    required this.onItemLongPress,
  });

  final List<LibraryItem> items;
  final bool isSelectionMode;
  final Set<String> selectedIds;
  final String? Function(SongUnit) getLibraryLocationName;
  final void Function(SongUnit) onItemTap;
  final void Function(SongUnit) onItemLongPress;

  @override
  Widget build(BuildContext context) {
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        childAspectRatio: 0.8,
        crossAxisSpacing: 8,
        mainAxisSpacing: 8,
      ),
      itemCount: items.length,
      cacheExtent: 500,
      addAutomaticKeepAlives: false,
      itemBuilder: (context, index) {
        final item = items[index];
        final songUnit = item.songUnit;
        final isSelected = selectedIds.contains(songUnit.id);
        final libraryLocationName = getLibraryLocationName(songUnit);

        return LibraryGridItem(
          songUnit: songUnit,
          isSelected: isSelected,
          isSelectionMode: isSelectionMode,
          libraryLocationName: libraryLocationName,
          onTap: () => onItemTap(songUnit),
          onLongPress: () => onItemLongPress(songUnit),
        );
      },
    );
  }
}

class _LibraryEmptyState extends StatelessWidget {
  const _LibraryEmptyState({required this.onImport});

  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.library_music,
            size: 64,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 16),
          Text(
            context.t.library.noItems,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            context.t.common.import,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: onImport,
            icon: const Icon(Icons.file_upload),
            label: Text(context.t.common.import),
          ),
        ],
      ),
    );
  }
}

class _LibraryErrorState extends StatelessWidget {
  const _LibraryErrorState({required this.error, required this.onRetry});

  final String error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, size: 64, color: theme.colorScheme.error),
          const SizedBox(height: 16),
          Text(
            context.t.library.errorLoadingLibrary,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            error,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: Text(context.t.common.retry),
          ),
        ],
      ),
    );
  }
}

class LibraryProgressOverlay extends StatelessWidget {
  const LibraryProgressOverlay({super.key, required this.viewModel});

  final LibraryState viewModel;

  @override
  Widget build(BuildContext context) {
    final progress = viewModel.operationProgress;
    return Container(
      color: Colors.black54,
      child: Center(
        child: Card(
          margin: const EdgeInsets.all(32),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                if (progress != null) ...[
                  Text(
                    progress.message,
                    style: Theme.of(context).textTheme.bodyMedium,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(value: progress.progress),
                  const SizedBox(height: 8),
                  Text(
                    '${progress.current} / ${progress.total}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ] else
                  Text(context.t.library.processing),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
