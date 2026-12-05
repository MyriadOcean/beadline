import 'package:flutter/material.dart';
import '../core/snackbar_helper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../i18n/translations.g.dart';
import '../models/online_provider_config.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../sharing/room_view_model.dart';
import '../tags/tag_view_model.dart';
import '../views/widgets/loading_indicator.dart';
import '../views/widgets/search_chip.dart';
import '../views/widgets/suggestion_dropdown.dart';
import '../widgets/cached_thumbnail.dart';
import '../widgets/error_display.dart';
import 'search_view_model.dart';

/// Search view widget for searching Song Units and Sources
/// Requirements: 6.1, 6.2, 6.3, 6.4, 6.5, 6.6, 6.7, 7.1, 7.2, 7.3, 7.4
class SearchView extends ConsumerStatefulWidget {
  const SearchView({super.key});

  @override
  ConsumerState<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends ConsumerState<SearchView>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final TextEditingController _searchController = TextEditingController();
  bool _showQueryBuilder = false;
  String _sourceSearchMode = 'all'; // 'all', 'local', 'online'

  /// Index of the chip currently being edited, or -1 if none.
  int _editingChipIndex = -1;
  final TextEditingController _chipEditController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    _chipEditController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t.search.title),
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: context.t.search.songUnits),
            Tab(text: context.t.search.sources),
          ],
        ),
      ),
      body: Column(
        children: [
          _buildSearchBar(context),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildSongUnitResults(context),
                _buildSourceResults(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    final viewModel = ref.watch(searchViewModelProvider);
    final searchNotifier = ref.read(searchViewModelProvider.notifier);
    final chips = viewModel.chips;
    final suggestions = viewModel.suggestions;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Chip row: rendered when we have parsed chips
          if (chips.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: _buildChipWidgets(context, viewModel, chips),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: context.t.search.hint,
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_searchController.text.isNotEmpty)
                          IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _searchController.clear();
                              searchNotifier.clearSearch();
                              setState(() {
                                _editingChipIndex = -1;
                              });
                            },
                          ),
                        IconButton(
                          icon: Icon(
                            _showQueryBuilder ? Icons.text_fields : Icons.tune,
                          ),
                          onPressed: () {
                            setState(() {
                              _showQueryBuilder = !_showQueryBuilder;
                            });
                          },
                          tooltip: _showQueryBuilder
                              ? context.t.search.textMode
                              : context.t.search.queryBuilder,
                        ),
                      ],
                    ),
                    errorText: viewModel.parseError,
                  ),
                  onChanged: (text) {
                    searchNotifier.updateQueryText(text);
                    setState(() {
                      _editingChipIndex = -1;
                    });
                  },
                  onTap: searchNotifier.requestSuggestions,
                  onSubmitted: (_) {
                    searchNotifier.clearSuggestions();
                    if (_tabController.index == 0) {
                      searchNotifier.executeSearch();
                    } else {
                      _executeSourceSearch(context);
                    }
                  },
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () {
                  searchNotifier.clearSuggestions();
                  if (_tabController.index == 0) {
                    searchNotifier.executeSearch();
                  } else {
                    _executeSourceSearch(context);
                  }
                },
                child: Text(context.t.common.search),
              ),
            ],
          ),
          // Suggestion dropdown: appears below the search field
          if (suggestions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: SuggestionDropdown(
                suggestions: suggestions,
                onSuggestionSelected: (suggestion) {
                  final newText = searchNotifier.acceptSuggestion(suggestion);
                  _searchController.text = newText;
                  _searchController.selection = TextSelection.fromPosition(
                    TextPosition(offset: newText.length),
                  );
                },
                onDismiss: searchNotifier.clearSuggestions,
              ),
            ),
          if (_showQueryBuilder) ...[
            const SizedBox(height: 16),
            _buildQueryBuilder(context),
          ],
        ],
      ),
    );
  }

  /// Build the list of chip widgets from parsed DartQueryChip data.
  /// Uses a color index counter that skips OR operators so condition chips
  /// cycle through the palette and adjacent conditions always differ.
  /// Requirements: 10.1, 10.2, 10.4, 10.5
  List<Widget> _buildChipWidgets(
    BuildContext context,
    SearchState viewModel,
    List<dynamic> chips,
  ) {
    final searchNotifier = ref.read(searchViewModelProvider.notifier);
    final widgets = <Widget>[];
    var conditionColorIndex = 0;

    for (var i = 0; i < chips.length; i++) {
      final chip = chips[i];
      final chipType = chip.chipType as String;
      final chipText = chip.text as String;

      if (chipType == 'or_operator') {
        widgets.add(
          SearchChip(
            chipType: chipType,
            text: chipText,
            colorIndex: 0, // not used for OR
          ),
        );
        continue;
      }

      // Check if this chip is being edited
      if (_editingChipIndex == i) {
        widgets.add(
          SizedBox(
            width: 160,
            child: TextField(
              controller: _chipEditController,
              autofocus: true,
              style: const TextStyle(fontSize: 13),
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 6,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onSubmitted: (newText) {
                searchNotifier.editChip(i, newText);
                _searchController.text = viewModel.queryText;
                _searchController.selection = TextSelection.fromPosition(
                  TextPosition(offset: viewModel.queryText.length),
                );
                setState(() {
                  _editingChipIndex = -1;
                });
              },
              onTapOutside: (_) {
                setState(() {
                  _editingChipIndex = -1;
                });
              },
            ),
          ),
        );
      } else {
        widgets.add(
          SearchChip(
            chipType: chipType,
            text: chipText,
            colorIndex: conditionColorIndex,
            onDeleted: () {
              searchNotifier.deleteChip(i);
              // Sync the text controller with the updated query
              _searchController.text = viewModel.queryText;
              _searchController.selection = TextSelection.fromPosition(
                TextPosition(offset: viewModel.queryText.length),
              );
            },
            onTap: () {
              setState(() {
                _editingChipIndex = i;
                _chipEditController.text = chipText;
              });
            },
          ),
        );
      }

      conditionColorIndex++;
    }

    return widgets;
  }

  Widget _buildQueryBuilder(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t.search.queryBuilder,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 16),
            _buildQueryBuilderRow(
              context,
              label: context.t.search.tag,
              hint: context.t.search.tagExample,
              onAdd: _appendToQuery,
            ),
            const SizedBox(height: 8),
            _buildQueryBuilderRow(
              context,
              label: context.t.search.range,
              hint: context.t.search.rangeExample,
              onAdd: _appendToQuery,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                TextButton.icon(
                  onPressed: () => _appendToQuery('OR'),
                  icon: const Icon(Icons.add),
                  label: Text(context.t.search.or),
                ),
                TextButton.icon(
                  onPressed: () => _appendToQuery('-'),
                  icon: const Icon(Icons.remove),
                  label: Text(context.t.search.not),
                ),
                TextButton.icon(
                  onPressed: () => _appendToQuery('('),
                  icon: const Icon(Icons.code),
                  label: Text(context.t.common.openParen),
                ),
                TextButton.icon(
                  onPressed: () => _appendToQuery(')'),
                  icon: const Icon(Icons.code),
                  label: Text(context.t.common.closeParen),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQueryBuilderRow(
    BuildContext context, {
    required String label,
    required String hint,
    required void Function(String) onAdd,
  }) {
    final controller = TextEditingController();

    return Row(
      children: [
        SizedBox(width: 60, child: Text(label)),
        Expanded(
          child: TextField(
            controller: controller,
            decoration: InputDecoration(hintText: hint, isDense: true),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.add),
          onPressed: () {
            if (controller.text.isNotEmpty) {
              onAdd(controller.text);
              controller.clear();
            }
          },
        ),
      ],
    );
  }

  void _appendToQuery(String text) {
    final currentText = _searchController.text;
    final newText = currentText.isEmpty ? text : '$currentText $text';
    _searchController.text = newText;
    _searchController.selection = TextSelection.fromPosition(
      TextPosition(offset: newText.length),
    );
    ref.read(searchViewModelProvider.notifier).updateQueryText(newText);
  }

  Widget _buildSongUnitResults(BuildContext context) {
    final viewModel = ref.watch(searchViewModelProvider);
    final searchNotifier = ref.read(searchViewModelProvider.notifier);

    if (viewModel.isSearching && viewModel.songUnitResults.isEmpty) {
      return CenteredLoading(message: context.t.search.searching);
    }

    if (viewModel.error != null && viewModel.songUnitResults.isEmpty) {
      return ErrorDisplay(
        title: context.t.search.searchError,
        message: viewModel.error,
        onRetry: searchNotifier.executeSearch,
      );
    }

    if (viewModel.songUnitResults.isEmpty) {
      return _buildEmptyResults(context, context.t.search.noSongUnitsFound);
    }

    return Column(
      children: [
        // Show error banner if there's an error but we have results
        if (viewModel.error != null)
          ErrorBanner(
            message: viewModel.error!,
            onDismiss: searchNotifier.clearError,
          ),
        Expanded(
          child: ListView.builder(
            itemCount:
                viewModel.songUnitResults.length +
                (searchNotifier.hasMoreSongUnits ? 1 : 0),
            itemBuilder: (context, index) {
              if (index == viewModel.songUnitResults.length) {
                return viewModel.isSearching
                    ? const Padding(
                        padding: EdgeInsets.all(16),
                        child: CenteredLoading(),
                      )
                    : _buildLoadMoreButton(
                        context,
                        onPressed: searchNotifier.loadMoreSongUnits,
                      );
              }
              return _buildSongUnitItem(
                context,
                viewModel.songUnitResults[index],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildSongUnitItem(BuildContext context, SongUnit songUnit) {
    final canPlayLocally =
        ref.read(roomViewModelProvider.notifier).canPlayLocally;
    return ListTile(
      leading: songUnit.metadata.thumbnailSourceId != null
          ? ClipOval(
              child: CachedThumbnail(
                metadata: songUnit.metadata,
                width: 40,
                height: 40,
              ),
            )
          : CircleAvatar(
              child: Text(
                songUnit.metadata.title.isNotEmpty
                    ? songUnit.metadata.title[0].toUpperCase()
                    : '?',
              ),
            ),
      title: Text(songUnit.metadata.title),
      subtitle: Text(songUnit.metadata.artistDisplay),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.play_arrow),
            onPressed: () => _requestSong(context, songUnit),
            tooltip: 'Play',
          ),
          IconButton(
            icon: const Icon(Icons.queue),
            onPressed: () => _requestSong(context, songUnit, announce: true),
            tooltip: 'Add to queue',
          ),
          if (canPlayLocally && !songUnit.isRemote)
            IconButton(
              icon: const Icon(Icons.edit),
              onPressed: () {
                context.push('/song-unit-editor', extra: songUnit.id);
              },
              tooltip: 'Edit',
            ),
        ],
      ),
      onTap: () => _requestSong(context, songUnit),
    );
  }

  /// Play/add a result. A guest cannot drive local playback, so both actions
  /// become a room-queue add on the host (mirroring the library view).
  Future<void> _requestSong(
    BuildContext context,
    SongUnit songUnit, {
    bool announce = false,
  }) async {
    final roomVM = ref.read(roomViewModelProvider.notifier);

    if (!roomVM.canAddToQueue) {
      safeSnackBar(
        context,
        SnackBar(content: Text(context.t.room.addDisabled)),
      );
      return;
    }

    final guest = !roomVM.canPlayLocally;
    if (guest) {
      // Guest search runs over the room content, so every result is a song the
      // host can queue.
      await roomVM.addToRemoteQueue(songUnit.id);
    } else {
      await ref.read(tagViewModelProvider.notifier).requestSong(songUnit.id);
    }

    // On a guest every tap is a queue add, so confirm it even for the play
    // button / row tap (the host may or may not start playing).
    if ((!announce && !guest) || !context.mounted) return;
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
  }

  Widget _buildSourceResults(BuildContext context) {
    final viewModel = ref.watch(searchViewModelProvider);
    final searchNotifier = ref.read(searchViewModelProvider.notifier);

    return Column(
      children: [
        // Source search mode selector (local/online/all)
        _buildSourceModeSelector(context),
        if (viewModel.error != null)
          ErrorBanner(
            message: viewModel.error!,
            onDismiss: searchNotifier.clearError,
          ),
        Expanded(child: _buildSourceResultsList(context, viewModel)),
      ],
    );
  }

  Widget _buildSourceModeSelector(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: SegmentedButton<String>(
        segments: [
          ButtonSegment(
            value: 'all',
            label: Text(context.t.search.all),
            icon: const Icon(Icons.public),
          ),
          ButtonSegment(
            value: 'local',
            label: Text(context.t.search.local),
            icon: const Icon(Icons.folder),
          ),
          ButtonSegment(
            value: 'online',
            label: Text(context.t.search.online),
            icon: const Icon(Icons.cloud),
          ),
        ],
        selected: {_sourceSearchMode},
        onSelectionChanged: (selection) {
          setState(() {
            _sourceSearchMode = selection.first;
          });
          // Re-run search with new mode
          if (_searchController.text.isNotEmpty) {
            _executeSourceSearch(context);
          }
        },
      ),
    );
  }

  void _executeSourceSearch(BuildContext context) {
    final viewModel = ref.read(searchViewModelProvider.notifier);
    final query = _searchController.text;

    switch (_sourceSearchMode) {
      case 'local':
        viewModel.searchSources(query);
        break;
      case 'online':
        viewModel.searchOnlineSources(query);
        break;
      case 'all':
      default:
        viewModel.searchAllSources(query);
        break;
    }
  }

  Widget _buildSourceResultsList(BuildContext context, SearchState viewModel) {
    final searchNotifier = ref.read(searchViewModelProvider.notifier);

    if (viewModel.isSearching && viewModel.sourceResults.isEmpty) {
      return CenteredLoading(message: context.t.search.searchingSources);
    }

    if (viewModel.error != null && viewModel.sourceResults.isEmpty) {
      return ErrorDisplay(
        title: context.t.search.searchError,
        message: viewModel.error,
        onRetry: () => _executeSourceSearch(context),
      );
    }

    if (viewModel.sourceResults.isEmpty) {
      return _buildEmptyResults(
        context,
        _sourceSearchMode == 'online'
            ? context.t.search.noOnlineSources
            : _sourceSearchMode == 'local'
            ? context.t.search.noLocalSources
            : context.t.search.noSources,
      );
    }

    return ListView.builder(
      itemCount:
          viewModel.sourceResults.length +
          (searchNotifier.hasMoreSources ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == viewModel.sourceResults.length) {
          return viewModel.isSearching
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: CenteredLoading(),
                )
              : _buildLoadMoreButton(
                  context,
                  onPressed: () =>
                      searchNotifier.loadMoreSources(_searchController.text),
                );
        }
        return _buildSourceItem(context, viewModel.sourceResults[index]);
      },
    );
  }

  Widget _buildSourceItem(BuildContext context, OnlineSourceResult source) {
    final isOnline = source.platform != 'Local';

    // Determine source type from URL/path
    final sourceType = _getSourceTypeFromPath(source.url);

    return ListTile(
      leading: Stack(
        children: [
          Icon(_getSourceTypeIcon(sourceType)),
          if (isOnline)
            Positioned(
              right: -4,
              bottom: -4,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.cloud,
                  size: 10,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
            ),
        ],
      ),
      title: Text(source.title),
      subtitle: Text(
        '${source.platform} - ${sourceType.name}',
        style: TextStyle(
          color: isOnline
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
      trailing: IconButton(
        icon: const Icon(Icons.add),
        onPressed: () {
          // TODO: Add source to current Song Unit
          safeSnackBar(
            context,
            SnackBar(
              content: Text(
                context.t.search.addSource.replaceAll('{title}', source.title),
              ),
            ),
          );
        },
        tooltip: 'Add to Song Unit',
      ),
    );
  }

  IconData _getSourceTypeIcon(SourceType type) {
    switch (type) {
      case SourceType.display:
        return Icons.videocam;
      case SourceType.audio:
        return Icons.audiotrack;
      case SourceType.accompaniment:
        return Icons.mic;
      case SourceType.hover:
        return Icons.lyrics;
    }
  }

  /// Determine source type from file path or URL
  SourceType _getSourceTypeFromPath(String path) {
    final extension = path.split('.').last.toLowerCase();

    // Video extensions
    if ([
      'mp4',
      'mkv',
      'avi',
      'mov',
      'wmv',
      'flv',
      'webm',
    ].contains(extension)) {
      return SourceType.display;
    }

    // Audio extensions
    if ([
      'mp3',
      'flac',
      'wav',
      'aac',
      'ogg',
      'm4a',
      'wma',
    ].contains(extension)) {
      return SourceType.audio;
    }

    // Image extensions
    if (['jpg', 'jpeg', 'png', 'gif', 'bmp', 'webp'].contains(extension)) {
      return SourceType.display;
    }

    // Lyrics extensions
    if (['lrc'].contains(extension)) {
      return SourceType.hover;
    }

    // Default to audio for unknown types
    return SourceType.audio;
  }

  Widget _buildEmptyResults(BuildContext context, String message) {
    final theme = Theme.of(context);

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.search_off,
            size: 64,
            color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
          ),
          const SizedBox(height: 16),
          Text(
            message,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            context.t.library.tryDifferentSearch,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadMoreButton(
    BuildContext context, {
    required VoidCallback onPressed,
  }) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: OutlinedButton(
          onPressed: onPressed,
          child: Text(context.t.search.loadMore),
        ),
      ),
    );
  }
}
