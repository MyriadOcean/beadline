import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../models/library_location.dart';
import 'library_view_model.dart';

class LibraryToolbar extends ConsumerWidget implements PreferredSizeWidget {
  const LibraryToolbar({
    super.key,
    required this.isSelectionMode,
    required this.selectedIds,
    required this.isGridView,
    required this.libraryLocations,
    required this.libraryLocationFilter,
    required this.onClearSelection,
    required this.onSelectAll,
    required this.onAddToQueue,
    required this.onAddToPlaylist,
    required this.onAddTagsToSelected,
    required this.onPromoteToSongUnits,
    required this.onMergeSelected,
    required this.onExportSelected,
    required this.onDeleteSelected,
    required this.onToggleGridView,
    required this.onImport,
    required this.onRefresh,
    required this.onFilterChanged,
  });
  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  final bool isSelectionMode;
  final Set<String> selectedIds;
  final bool isGridView;
  final Map<String, LibraryLocation> libraryLocations;
  final String? libraryLocationFilter;

  final VoidCallback onClearSelection;
  final VoidCallback onSelectAll;
  final VoidCallback onAddToQueue;
  final VoidCallback onAddToPlaylist;
  final VoidCallback onAddTagsToSelected;
  final VoidCallback onPromoteToSongUnits;
  final VoidCallback onMergeSelected;
  final VoidCallback onExportSelected;
  final VoidCallback onDeleteSelected;
  final VoidCallback onToggleGridView;
  final VoidCallback onImport;
  final VoidCallback onRefresh;
  final void Function(String?) onFilterChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (isSelectionMode) {
      return _buildSelectionAppBar(context, ref);
    }
    return _buildNormalAppBar(context);
  }

  AppBar _buildSelectionAppBar(BuildContext context, WidgetRef ref) {
    final viewModel = ref.watch(libraryViewModelProvider);

    final selectedFull = viewModel.songUnits
        .where((s) => selectedIds.contains(s.id) && !s.isTemporary)
        .toList();
    final selectedTemporary = viewModel.songUnits
        .where((s) => selectedIds.contains(s.id) && s.isTemporary)
        .toList();

    final hasFull = selectedFull.isNotEmpty;
    final hasTemporary = selectedTemporary.isNotEmpty;
    final onlyFull = hasFull && !hasTemporary;
    final onlyTemporary = hasTemporary && !hasFull;

    return AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close),
        onPressed: onClearSelection,
      ),
      title: Text('${selectedIds.length} ${context.t.common.selected}'),
      actions: [
        IconButton(
          icon: const Icon(Icons.select_all),
          onPressed: onSelectAll,
          tooltip: context.t.library.actions.selectAll,
        ),
        IconButton(
          icon: const Icon(Icons.queue),
          onPressed: selectedIds.isNotEmpty ? onAddToQueue : null,
          tooltip: context.t.library.actions.addToQueue,
        ),
        if (onlyFull)
          IconButton(
            icon: const Icon(Icons.playlist_add),
            onPressed: onAddToPlaylist,
            tooltip: context.t.library.actions.addToPlaylist,
          ),
        if (onlyFull)
          IconButton(
            icon: const Icon(Icons.label),
            onPressed: onAddTagsToSelected,
            tooltip: context.t.library.actions.addTagsToSelected,
          ),
        if (onlyTemporary)
          IconButton(
            icon: const Icon(Icons.upgrade),
            onPressed: onPromoteToSongUnits,
            tooltip: context.t.library.actions.promoteToSongUnits,
          ),
        if (onlyFull && selectedFull.length >= 2)
          IconButton(
            icon: const Icon(Icons.merge),
            onPressed: onMergeSelected,
            tooltip: context.t.library.actions.mergeSelected,
          ),
        if (onlyFull)
          IconButton(
            icon: const Icon(Icons.file_download),
            onPressed: onExportSelected,
            tooltip: context.t.library.actions.exportSelected,
          ),
        IconButton(
          icon: const Icon(Icons.delete),
          onPressed: selectedIds.isNotEmpty ? onDeleteSelected : null,
          tooltip: context.t.library.actions.deleteSelected,
        ),
      ],
    );
  }

  AppBar _buildNormalAppBar(BuildContext context) {
    return AppBar(
      title: libraryLocationFilter == null
          ? Text(context.t.library.title)
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(context.t.library.title),
                const SizedBox(width: 8),
                _buildFilterChip(context),
              ],
            ),
      actions: [
        if (libraryLocations.isNotEmpty)
          IconButton(
            icon: Icon(
              libraryLocationFilter != null
                  ? Icons.filter_alt
                  : Icons.filter_alt_outlined,
            ),
            onPressed: () => _showLibraryLocationFilterDialog(context),
            tooltip: context.t.library.filterByLocation,
          ),
        IconButton(
          icon: Icon(isGridView ? Icons.list : Icons.grid_view),
          onPressed: onToggleGridView,
          tooltip: isGridView
              ? context.t.library.listView
              : context.t.library.gridView,
        ),
        IconButton(
          icon: const Icon(Icons.file_upload),
          onPressed: onImport,
          tooltip: context.t.common.import,
        ),
        PopupMenuButton<String>(
          onSelected: (value) {
            if (value == 'refresh') {
              onRefresh();
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'refresh',
              child: ListTile(
                leading: const Icon(Icons.refresh),
                title: Text(context.t.common.refresh),
                dense: true,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildFilterChip(BuildContext context) {
    final theme = Theme.of(context);
    final locationName =
        libraryLocations[libraryLocationFilter]?.name ?? 'Unknown';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.folder,
            size: 14,
            color: theme.colorScheme.onPrimaryContainer,
          ),
          const SizedBox(width: 4),
          Text(
            locationName,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(width: 4),
          InkWell(
            onTap: () => onFilterChanged(null),
            child: Icon(
              Icons.close,
              size: 14,
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }

  void _showLibraryLocationFilterDialog(BuildContext context) {
    showDialog<bool?>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.t.library.filterByLocation),
        content: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.folder_open),
                title: Text(context.t.library.allLocations),
                selected: libraryLocationFilter == null,
                trailing: libraryLocationFilter == null
                    ? const Icon(Icons.check)
                    : null,
                onTap: () {
                  onFilterChanged(null);
                  Navigator.of(dialogContext).pop();
                },
              ),
              const Divider(),
              ...libraryLocations.values.map((location) {
                final isSelected = libraryLocationFilter == location.id;
                return ListTile(
                  leading: Icon(
                    location.isAccessible ? Icons.folder : Icons.folder_off,
                    color: location.isAccessible ? null : Colors.red,
                  ),
                  title: Text(location.name),
                  subtitle: Text(
                    location.rootPath,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  selected: isSelected,
                  trailing: isSelected ? const Icon(Icons.check) : null,
                  onTap: () {
                    onFilterChanged(location.id);
                    Navigator.of(dialogContext).pop();
                  },
                );
              }),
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
}
