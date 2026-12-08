import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

import '../app/providers.dart';
import '../data/search_history_storage.dart';
import '../models/dart_suggestion.dart';
import '../models/online_provider_config.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../room/room_content_cache.dart';
import '../settings/settings_repository.dart';
import '../sharing/room_view_model.dart';
import '../src/rust/api/evaluator_api.dart' as rust_evaluator;
import '../src/rust/api/parser_api.dart' as rust_parser;
import '../src/rust/api/sharing_api.dart' show searchRoomContent;
import '../src/rust/api/suggestion_api.dart' as rust_suggestion;
import 'search_repository.dart';

part 'search_view_model.freezed.dart';

@freezed
abstract class SearchState with _$SearchState {
  const factory SearchState({
    @Default('') String queryText,
    rust_evaluator.QueryExpression? currentQuery,
    @Default([]) List<rust_parser.DartQueryChip> chips,
    String? parseError,
    @Default([]) List<DartSuggestion> suggestions,
    @Default([]) List<String> recentSearches,
    @Default([]) List<String> matchingIds,
    @Default([]) List<SongUnit> songUnitResults,
    @Default(false) bool isSearching,
    String? error,
    @Default(0) int totalSongUnitCount,
    @Default([]) List<OnlineSourceResult> sourceResults,
    @Default(0) int totalSourceCount,
    @Default(0) int currentPage,
  }) = _SearchState;
}

class SearchNotifier extends Notifier<SearchState> {
  // Not `late final`: Riverpod preserves the notifier instance across
  // rebuilds and re-runs `build()`, so a `late final` field assigned there
  // throws LateInitializationError on the second run (hot reload,
  // invalidate while listened).
  late SearchRepository _repo;
  late SettingsRepository _settingsRepo;
  late SearchHistoryStorage _history;

  Timer? _suggestionDebounce;
  static const _suggestionDebounceMs = 100;
  static const _maxSuggestions = 10;

  /// Public accessor for current state (for external widgets that hold a reference).
  SearchState get currentState => state;
  static const _maxHistoryItems = 20;
  static const _pageSize = 50;
  static const _builtInMetadataKeys = {'name', 'artist', 'album'};

  @override
  SearchState build() {
    _repo = ref.watch(searchRepositoryProvider);
    _settingsRepo = ref.watch(settingsRepositoryProvider);
    _history = SearchHistoryStorage();
    _loadHistory();
    ref.onDispose(() => _suggestionDebounce?.cancel());
    return const SearchState();
  }

  // --- Getters (on state) ---
  bool get hasMoreSongUnits =>
      (state.currentPage + 1) * _pageSize < state.totalSongUnitCount;
  bool get hasMoreSources =>
      (state.currentPage + 1) * _pageSize < state.totalSourceCount;

  // --- History ---
  Future<void> _loadHistory() async {
    final h = await _history.loadHistory();
    state = state.copyWith(recentSearches: h);
  }

  Future<void> addToHistory(String term) async {
    final trimmed = term.trim();
    if (trimmed.isEmpty) return;
    var h = List<String>.of(state.recentSearches);
    h.remove(trimmed);
    h.insert(0, trimmed);
    if (h.length > _maxHistoryItems) h = h.sublist(0, _maxHistoryItems);
    await _history.saveHistory(h);
    state = state.copyWith(recentSearches: h);
  }

  Future<void> clearHistory() async {
    await _history.saveHistory([]);
    state = state.copyWith(recentSearches: []);
  }

  // --- Query parsing ---
  void updateQueryText(String text) {
    state = state.copyWith(queryText: text);
    if (text.isEmpty) {
      state = state.copyWith(chips: []);
      _suggestionDebounce?.cancel();
      _fetchSuggestions(text);
      return;
    }
    _parseQueryAsync(text);
    _scheduleSuggestions(text);
  }

  void requestSuggestions() => _fetchSuggestions(state.queryText);

  Future<void> _parseQueryAsync(String text) async {
    final nameAutoSearch = await _getNameAutoSearch();
    try {
      final q = await rust_parser.parseQuery(
        input: text,
        nameAutoSearch: nameAutoSearch,
      );
      state = state.copyWith(currentQuery: q);
    } catch (e) {
      state = state.copyWith(parseError: e.toString());
    }
    try {
      final chips = await rust_parser.parseToDartChips(
        input: text,
        nameAutoSearch: nameAutoSearch,
      );
      state = state.copyWith(chips: chips);
    } catch (_) {
      state = state.copyWith(chips: []);
    }
  }

  Future<String?> getSerializedQuery() async {
    if (state.currentQuery == null) return null;
    try {
      return await rust_parser.serializeQuery(expr: state.currentQuery!);
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return null;
    }
  }

  Future<void> buildQueryFromExpression(
    rust_evaluator.QueryExpression expr,
  ) async {
    try {
      final text = await rust_parser.serializeQuery(expr: expr);
      state = state.copyWith(currentQuery: expr, queryText: text);
    } catch (e) {
      state = state.copyWith(parseError: e.toString());
    }
  }

  // --- Suggestions ---
  void _scheduleSuggestions(String text) {
    _suggestionDebounce?.cancel();
    _suggestionDebounce = Timer(
      const Duration(milliseconds: _suggestionDebounceMs),
      () => _fetchSuggestions(text),
    );
  }

  void clearSuggestions() {
    _suggestionDebounce?.cancel();
    state = state.copyWith(suggestions: []);
  }

  Future<void> _fetchSuggestions(String text) async {
    try {
      final fragment = _extractCurrentFragment(text);
      final rustSugs = await rust_suggestion.getDartSuggestions(
        fragment: fragment,
        maxResults: _maxSuggestions,
      );
      final sugs = <DartSuggestion>[];
      if (text.isEmpty || fragment.isEmpty) {
        for (final r in state.recentSearches) {
          if (sugs.length >= _maxSuggestions) break;
          sugs.add(
            DartSuggestion(
              displayText: r,
              insertText: r,
              suggestionType: 'history',
            ),
          );
        }
      }
      for (final s in rustSugs) {
        if (sugs.length >= _maxSuggestions) break;
        sugs.add(
          DartSuggestion(
            displayText: s.displayText,
            insertText: s.insertText,
            suggestionType: s.suggestionType,
          ),
        );
      }
      if (fragment.contains(':')) {
        final colon = fragment.indexOf(':');
        final key = fragment.substring(0, colon).toLowerCase();
        final partial = fragment.substring(colon + 1);
        if (_builtInMetadataKeys.contains(key) && partial.isNotEmpty) {
          await _addMetadataSuggestions(key, partial, sugs);
        }
      }
      state = state.copyWith(suggestions: sugs);
    } catch (e) {
      debugPrint('Suggestion error: $e');
      final fallback = state.recentSearches
          .take(_maxSuggestions)
          .map(
            (r) => DartSuggestion(
              displayText: r,
              insertText: r,
              suggestionType: 'history',
            ),
          )
          .toList();
      state = state.copyWith(suggestions: fallback);
    }
  }

  Future<void> _addMetadataSuggestions(
    String key,
    String partial,
    List<DartSuggestion> sugs,
  ) async {
    try {
      final units = await _repo.getAllSongUnitsForSuggestions();
      final seen = sugs.map((s) => s.displayText.toLowerCase()).toSet();
      for (final su in units) {
        if (sugs.length >= _maxSuggestions) break;
        final String val;
        switch (key) {
          case 'name':
            val = su.metadata.title;
            break;
          case 'artist':
            val = su.metadata.artistDisplay;
            break;
          case 'album':
            val = su.metadata.album;
            break;
          default:
            continue;
        }
        if (val.isEmpty) continue;
        final vl = val.toLowerCase();
        if (seen.contains(vl) || !vl.contains(partial.toLowerCase())) continue;
        seen.add(vl);
        sugs.add(
          DartSuggestion(
            displayText: val,
            insertText: val.contains(' ') ? '$key:"$val"' : '$key:$val',
            suggestionType: 'named_tag_value',
          ),
        );
      }
    } catch (e) {
      debugPrint('Metadata suggestion error: $e');
    }
  }

  String _extractCurrentFragment(String text) {
    if (text.isEmpty) return '';
    final t = text.trimRight();
    if (t.isEmpty) return '';
    var i = t.length - 1;
    var inQ = false;
    while (i >= 0) {
      final ch = t[i];
      if (ch == '"') {
        inQ = !inQ;
      } else if (ch == ' ' && !inQ) {
        break;
      }
      i--;
    }
    return t.substring(i + 1);
  }

  String acceptSuggestion(DartSuggestion s) {
    final isKey = s.insertText.endsWith(':');
    final frag = _extractCurrentFragment(state.queryText);
    var q = state.queryText;
    if (frag.isEmpty) {
      q = s.insertText + (isKey ? '' : ' ');
    } else {
      final idx = q.lastIndexOf(frag);
      q = idx >= 0
          ? '${q.substring(0, idx)}${s.insertText}${isKey ? '' : ' '}'
          : s.insertText + (isKey ? '' : ' ');
    }
    _suggestionDebounce?.cancel();
    if (isKey) {
      _fetchSuggestions(q);
    } else {
      _parseQueryAsync(q.trimRight());
    }
    state = state.copyWith(
      queryText: q,
      suggestions: isKey ? state.suggestions : [],
    );
    return q;
  }

  // --- Search execution ---
  Future<void> executeSearch() async {
    final q = state.queryText.trim();
    if (q.isEmpty) {
      state = state.copyWith(
        songUnitResults: [],
        matchingIds: [],
        totalSongUnitCount: 0,
        currentPage: 0,
      );
      return;
    }
    await addToHistory(state.queryText);
    try {
      state = state.copyWith(isSearching: true, currentPage: 0);
      final r = await _searchSongUnits(q);
      state = state.copyWith(
        songUnitResults: r.items,
        totalSongUnitCount: r.totalCount,
        isSearching: false,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString(), isSearching: false);
    }
  }

  Future<void> loadMoreSongUnits() async {
    if (!hasMoreSongUnits || state.isSearching) return;
    try {
      state = state.copyWith(isSearching: true);
      final np = state.currentPage + 1;
      final r = await _searchSongUnits(state.queryText, page: np);
      state = state.copyWith(
        songUnitResults: [...state.songUnitResults, ...r.items],
        currentPage: np,
        isSearching: false,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString(), isSearching: false);
    }
  }

  /// Room content is the search source whenever this device is a guest or a
  /// host with enabled providers. Rust evaluates the query; Dart only maps the
  /// returned ids back to the content snapshot.
  Future<SearchResult<SongUnit>> _searchSongUnits(
    String query, {
    int page = 0,
  }) async {
    final roomVM = ref.read(roomViewModelProvider.notifier);
    final content = ref.read(roomContentProvider);
    final useRoomContent =
        roomVM.isViewingRemoteCatalog || content.providers.isNotEmpty;
    if (!useRoomContent) {
      return _repo.searchSongUnitsByText(query, page: page);
    }
    if (content.songs.isEmpty) {
      // The join snapshot has not arrived yet (or the room is empty). Never
      // fall back to the guest's local DB: those songs are not room content.
      return SearchResult(
        items: const [],
        totalCount: 0,
        page: page,
        pageSize: _pageSize,
      );
    }

    final ids = await searchRoomContent(
      queryText: query,
      nameAutoSearch: true,
      preferClient: roomVM.isViewingRemoteCatalog,
    );
    final songs = ids.map(content.songById).whereType<SongUnit>().toList();
    final start = page * _pageSize;
    final end = (start + _pageSize).clamp(0, songs.length);
    final items = start < songs.length
        ? songs.sublist(start, end)
        : <SongUnit>[];
    return SearchResult(
      items: items,
      totalCount: songs.length,
      page: page,
      pageSize: _pageSize,
    );
  }

  // --- Source search ---
  Future<void> searchSources(
    String query, {
    SourceType? type,
    String? directoryPath,
  }) async {
    if (query.isEmpty) {
      state = state.copyWith(sourceResults: [], totalSourceCount: 0);
      return;
    }
    try {
      state = state.copyWith(isSearching: true);
      final r = await _repo.searchSources(
        query,
        type: type,
        directoryPath: directoryPath,
      );
      state = state.copyWith(
        sourceResults: r.items,
        totalSourceCount: r.totalCount,
        isSearching: false,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString(), isSearching: false);
    }
  }

  Future<void> loadMoreSources(
    String query, {
    SourceType? type,
    String? directoryPath,
  }) async {
    if (!hasMoreSources || state.isSearching) return;
    try {
      state = state.copyWith(isSearching: true);
      final np = state.currentPage + 1;
      final r = await _repo.searchSources(
        query,
        type: type,
        directoryPath: directoryPath,
        page: np,
      );
      state = state.copyWith(
        sourceResults: [...state.sourceResults, ...r.items],
        currentPage: np,
        isSearching: false,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString(), isSearching: false);
    }
  }

  Future<void> searchOnlineSources(
    String query, {
    SourceType? type,
    String? providerName,
  }) async {
    if (query.isEmpty) {
      state = state.copyWith(sourceResults: [], totalSourceCount: 0);
      return;
    }
    try {
      state = state.copyWith(isSearching: true);
      final r = await _repo.searchOnlineSources(
        query,
        type: type,
        providerName: providerName,
        pageSize: _pageSize,
      );
      state = state.copyWith(
        sourceResults: r.items,
        totalSourceCount: r.totalCount,
        isSearching: false,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString(), isSearching: false);
    }
  }

  Future<void> searchAllSources(
    String query, {
    SourceType? type,
    String? directoryPath,
    bool includeLocal = true,
    bool includeOnline = true,
  }) async {
    if (query.isEmpty) {
      state = state.copyWith(sourceResults: [], totalSourceCount: 0);
      return;
    }
    try {
      state = state.copyWith(isSearching: true);
      final r = await _repo.searchAllSources(
        query,
        type: type,
        directoryPath: directoryPath,
        includeLocal: includeLocal,
        includeOnline: includeOnline,
      );
      state = state.copyWith(
        sourceResults: r.items,
        totalSourceCount: r.totalCount,
        isSearching: false,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString(), isSearching: false);
    }
  }

  // --- Chip ops ---
  Future<void> deleteChip(int chipIndex) async {
    final chips = state.chips;
    if (chipIndex < 0 || chipIndex >= chips.length) return;
    final chip = chips[chipIndex];
    final s = chip.start.toInt();
    final e = chip.end.toInt();
    var t = state.queryText.substring(0, s) + state.queryText.substring(e);
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    t = t.replaceAll(RegExp(r'^\s*OR\s+'), '');
    t = t.replaceAll(RegExp(r'\s+OR\s*$'), '');
    t = t.replaceAll(RegExp(r'\s+OR\s+OR\s+'), ' OR ');
    if (t.isEmpty) {
      state = state.copyWith(queryText: '', chips: []);
    } else {
      state = state.copyWith(queryText: t);
      await _parseQueryAsync(t);
    }
  }

  Future<void> editChip(int chipIndex, String newChipText) async {
    final chips = state.chips;
    if (chipIndex < 0 || chipIndex >= chips.length) return;
    final chip = chips[chipIndex];
    final s = chip.start.toInt();
    final e = chip.end.toInt();
    final t =
        state.queryText.substring(0, s) +
        newChipText +
        state.queryText.substring(e);
    state = state.copyWith(queryText: t);
    await _parseQueryAsync(t);
  }

  void clearSearch() {
    _suggestionDebounce?.cancel();
    state = const SearchState();
  }

  // `copyWith()` with no arguments keeps every field as-is, so it does NOT
  // clear a nullable field. The banner's `onDismiss` calls this, so without
  // `error: null` a search error could never be dismissed.
  void clearError() => state = state.copyWith(error: null);

  Future<bool> _getNameAutoSearch() async {
    try {
      final s = await _settingsRepo.loadSettings();
      return s.nameAutoSearch;
    } catch (_) {
      return true;
    }
  }
}

final searchViewModelProvider = NotifierProvider<SearchNotifier, SearchState>(
  SearchNotifier.new,
);
