import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../i18n/translations.g.dart';
import '../search/search_view_model.dart';
import '../views/widgets/suggestion_dropdown.dart';
import 'library_view_model.dart';

class LibrarySearchBar extends ConsumerStatefulWidget {
  const LibrarySearchBar({
    super.key,
    this.visible = true,
    required this.onSearchResult,
  });

  final bool visible;
  final void Function(String query, Set<String>? matchingIds) onSearchResult;

  @override
  ConsumerState<LibrarySearchBar> createState() => LibrarySearchBarState();
}

class LibrarySearchBarState extends ConsumerState<LibrarySearchBar> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  String _searchQuery = '';
  bool _showSuggestions = false;
  bool _suppressFocusShow = false;

  KeyEventResult _handleSearchKeyEvent(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.escape) {
      if (_showSuggestions) {
        setState(() => _showSuggestions = false);
        ref.read(searchViewModelProvider.notifier).clearSuggestions();
        return KeyEventResult.handled;
      }
      _focusNode.unfocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void dismissSuggestions() {
    if (_showSuggestions) {
      setState(() => _showSuggestions = false);
      ref.read(searchViewModelProvider.notifier).clearSuggestions();
    }
    _focusNode.unfocus();
  }

  @override
  void initState() {
    super.initState();

    _focusNode.addListener(() {
      if (_focusNode.hasFocus) {
        if (_suppressFocusShow) {
          _suppressFocusShow = false;
          return;
        }
        setState(() => _showSuggestions = true);
        ref.read(searchViewModelProvider.notifier).requestSuggestions();
      } else {
        Future.delayed(const Duration(milliseconds: 200), () {
          if (mounted && !_focusNode.hasFocus) {
            setState(() => _showSuggestions = false);
            ref.read(searchViewModelProvider.notifier).clearSuggestions();
          }
        });
      }
    });

    _controller.addListener(() {
      ref
          .read(searchViewModelProvider.notifier)
          .updateQueryText(_controller.text);
      setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _executeSearch() async {
    final searchVM = ref.read(searchViewModelProvider.notifier);
    final libraryVM = ref.read(libraryViewModelProvider.notifier);
    final text = _controller.text;
    if (text.isNotEmpty) {
      searchVM.addToHistory(text);
    }
    searchVM.clearSuggestions();
    _focusNode.unfocus();

    if (text.trim().isEmpty) {
      setState(() {
        _searchQuery = '';
        _showSuggestions = false;
      });
      widget.onSearchResult('', null);
      return;
    }

    final matchingIds = await libraryVM.searchSongUnits(text.trim());
    if (mounted) {
      setState(() {
        _searchQuery = text.toLowerCase();
        _showSuggestions = false;
      });
      widget.onSearchResult(text.toLowerCase(), matchingIds);
    }
  }

  Widget? _buildClearButton(SearchState searchVM) {
    final searchNotifier = ref.read(searchViewModelProvider.notifier);
    if (_controller.text.isNotEmpty || _searchQuery.isNotEmpty) {
      return IconButton(
        icon: const Icon(Icons.clear),
        onPressed: () {
          _controller.clear();
          searchNotifier.clearSearch();
          setState(() {
            _searchQuery = '';
            _showSuggestions = false;
          });
          widget.onSearchResult('', null);
        },
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final searchVM = ref.watch(searchViewModelProvider);
    final suggestions = searchVM.suggestions;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Focus(
                  onKeyEvent: _handleSearchKeyEvent,
                  child: TextField(
                    controller: _controller,
                    focusNode: _focusNode,
                    decoration: InputDecoration(
                      hintText: context.t.library.searchHint,
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _buildClearButton(searchVM),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      filled: true,
                      fillColor: theme.colorScheme.surfaceContainerHighest,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                    ),
                    onSubmitted: (_) => _executeSearch(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                icon: const Icon(Icons.search),
                onPressed: _executeSearch,
                tooltip: 'Search',
              ),
            ],
          ),
          if (_showSuggestions && suggestions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: SuggestionDropdown(
                suggestions: suggestions,
                onSuggestionSelected: (suggestion) {
                  final isKeySelection = suggestion.insertText.endsWith(':');
                  final newText = ref
                      .read(searchViewModelProvider.notifier)
                      .acceptSuggestion(suggestion);
                  _controller.text = newText;
                  _controller.selection = TextSelection.fromPosition(
                    TextPosition(offset: newText.length),
                  );
                  if (isKeySelection) {
                    setState(() {
                      _showSuggestions = true;
                    });
                  } else {
                    _suppressFocusShow = true;
                    setState(() {
                      _showSuggestions = false;
                    });
                    _focusNode.requestFocus();
                  }
                },
                onDismiss: () {
                  setState(() => _showSuggestions = false);
                  ref
                      .read(searchViewModelProvider.notifier)
                      .clearSuggestions();
                },
              ),
            ),
        ],
      ),
    );
  }
}
