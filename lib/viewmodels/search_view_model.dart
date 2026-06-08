import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../data/search_history_storage.dart';
import '../models/dart_suggestion.dart';
import '../models/online_provider_config.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../repositories/search_repository.dart';
import '../repositories/settings_repository.dart';
import '../src/rust/api/evaluator_api.dart' as rust_evaluator;
import '../src/rust/api/parser_api.dart' as rust_parser;
import '../src/rust/api/suggestion_api.dart' as rust_suggestion;

class SearchState {
  const SearchState({
    this.queryText = '',
    this.currentQuery,
    this.chips = const [],
    this.parseError,
    this.suggestions = const [],
    this.recentSearches = const [],
    this.matchingIds = const [],
    this.songUnitResults = const [],
    this.isSearching = false,
    this.error,
    this.totalSongUnitCount = 0,
    this.sourceResults = const [],
    this.totalSourceCount = 0,
    this.currentPage = 0,
  });

  final String queryText;
  final rust_evaluator.QueryExpression? currentQuery;
  final List<rust_parser.DartQueryChip> chips;
  final String? parseError;
  final List<DartSuggestion> suggestions;
  final List<String> recentSearches;
  final List<String> matchingIds;
  final List<SongUnit> songUnitResults;
  final bool isSearching;
  final String? error;
  final int totalSongUnitCount;
  final List<OnlineSourceResult> sourceResults;
  final int totalSourceCount;
  final int currentPage;

  SearchState copyWith({
    String? queryText,
    rust_evaluator.QueryExpression? currentQuery,
    List<rust_parser.DartQueryChip>? chips,
    String? parseError,
    List<DartSuggestion>? suggestions,
    List<String>? recentSearches,
    List<String>? matchingIds,
    List<SongUnit>? songUnitResults,
    bool? isSearching,
    String? error,
    int? totalSongUnitCount,
    List<OnlineSourceResult>? sourceResults,
    int? totalSourceCount,
    int? currentPage,
  }) {
    return SearchState(
      queryText: queryText ?? this.queryText,
      currentQuery: currentQuery ?? this.currentQuery,
      chips: chips ?? this.chips,
      parseError: parseError ?? this.parseError,
      suggestions: suggestions ?? this.suggestions,
      recentSearches: recentSearches ?? this.recentSearches,
      matchingIds: matchingIds ?? this.matchingIds,
      songUnitResults: songUnitResults ?? this.songUnitResults,
      isSearching: isSearching ?? this.isSearching,
      error: error ?? this.error,
      totalSongUnitCount: totalSongUnitCount ?? this.totalSongUnitCount,
      sourceResults: sourceResults ?? this.sourceResults,
      totalSourceCount: totalSourceCount ?? this.totalSourceCount,
      currentPage: currentPage ?? this.currentPage,
    );
  }
}

class SearchNotifier extends Notifier<SearchState> {
  late final SearchRepository _repo;
  late final SettingsRepository _settingsRepo;
  late final SearchHistoryStorage _history;

  Timer? _suggestionDebounce;
  static const _suggestionDebounceMs = 100;
  static const _maxSuggestions = 10;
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
  bool get hasMoreSongUnits => (state.currentPage + 1) * _pageSize < state.totalSongUnitCount;
  bool get hasMoreSources => (state.currentPage + 1) * _pageSize < state.totalSourceCount;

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
      final q = await rust_parser.parseQuery(input: text, nameAutoSearch: nameAutoSearch);
      state = state.copyWith(currentQuery: q);
    } catch (e) {
      state = state.copyWith(parseError: e.toString());
    }
    try {
      final chips = await rust_parser.parseToDartChips(input: text, nameAutoSearch: nameAutoSearch);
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

  Future<void> buildQueryFromExpression(rust_evaluator.QueryExpression expr) async {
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
    _suggestionDebounce = Timer(const Duration(milliseconds: _suggestionDebounceMs), () => _fetchSuggestions(text));
  }

  void clearSuggestions() {
    _suggestionDebounce?.cancel();
    state = state.copyWith(suggestions: []);
  }

  Future<void> _fetchSuggestions(String text) async {
    try {
      final fragment = _extractCurrentFragment(text);
      final rustSugs = await rust_suggestion.getDartSuggestions(fragment: fragment, maxResults: _maxSuggestions);
      final sugs = <DartSuggestion>[];
      if (text.isEmpty || fragment.isEmpty) {
        for (final r in state.recentSearches) {
          if (sugs.length >= _maxSuggestions) break;
          sugs.add(DartSuggestion(displayText: r, insertText: r, suggestionType: 'history'));
        }
      }
      for (final s in rustSugs) {
        if (sugs.length >= _maxSuggestions) break;
        sugs.add(DartSuggestion(displayText: s.displayText, insertText: s.insertText, suggestionType: s.suggestionType));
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
      final fallback = state.recentSearches.take(_maxSuggestions)
          .map((r) => DartSuggestion(displayText: r, insertText: r, suggestionType: 'history')).toList();
      state = state.copyWith(suggestions: fallback);
    }
  }

  Future<void> _addMetadataSuggestions(String key, String partial, List<DartSuggestion> sugs) async {
    try {
      final units = await _repo.getAllSongUnitsForSuggestions();
      final seen = sugs.map((s) => s.displayText.toLowerCase()).toSet();
      for (final su in units) {
        if (sugs.length >= _maxSuggestions) break;
        final String val;
        switch (key) {
          case 'name': val = su.metadata.title; break;
          case 'artist': val = su.metadata.artistDisplay; break;
          case 'album': val = su.metadata.album; break;
          default: continue;
        }
        if (val.isEmpty) continue;
        final vl = val.toLowerCase();
        if (seen.contains(vl) || !vl.contains(partial.toLowerCase())) continue;
        seen.add(vl);
        sugs.add(DartSuggestion(
          displayText: val,
          insertText: val.contains(' ') ? '$key:"$val"' : '$key:$val',
          suggestionType: 'named_tag_value',
        ));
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
      if (ch == '"') { inQ = !inQ; } else if (ch == ' ' && !inQ) { break; }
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
      q = idx >= 0 ? '${q.substring(0, idx)}${s.insertText}${isKey ? '' : ' '}' : s.insertText + (isKey ? '' : ' ');
    }
    _suggestionDebounce?.cancel();
    if (isKey) {
      _fetchSuggestions(q);
    } else {
      _parseQueryAsync(q.trimRight());
    }
    state = state.copyWith(queryText: q, suggestions: isKey ? state.suggestions : []);
    return q;
  }

  // --- Search execution ---
  Future<void> executeSearch() async {
    final q = state.queryText.trim();
    if (q.isEmpty) {
      state = state.copyWith(songUnitResults: [], matchingIds: [], totalSongUnitCount: 0, currentPage: 0);
      return;
    }
    await addToHistory(state.queryText);
    try {
      state = state.copyWith(isSearching: true, currentPage: 0);
      final r = await _repo.searchSongUnitsByText(q);
      state = state.copyWith(songUnitResults: r.items, totalSongUnitCount: r.totalCount, isSearching: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isSearching: false);
    }
  }

  Future<void> loadMoreSongUnits() async {
    if (!hasMoreSongUnits || state.isSearching) return;
    try {
      state = state.copyWith(isSearching: true);
      final np = state.currentPage + 1;
      final r = await _repo.searchSongUnitsByText(state.queryText, page: np);
      state = state.copyWith(
        songUnitResults: [...state.songUnitResults, ...r.items],
        currentPage: np,
        isSearching: false,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString(), isSearching: false);
    }
  }

  // --- Source search ---
  Future<void> searchSources(String query, {SourceType? type, String? directoryPath}) async {
    if (query.isEmpty) { state = state.copyWith(sourceResults: [], totalSourceCount: 0); return; }
    try {
      state = state.copyWith(isSearching: true);
      final r = await _repo.searchSources(query, type: type, directoryPath: directoryPath);
      state = state.copyWith(sourceResults: r.items, totalSourceCount: r.totalCount, isSearching: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isSearching: false);
    }
  }

  Future<void> loadMoreSources(String query, {SourceType? type, String? directoryPath}) async {
    if (!hasMoreSources || state.isSearching) return;
    try {
      state = state.copyWith(isSearching: true);
      final np = state.currentPage + 1;
      final r = await _repo.searchSources(query, type: type, directoryPath: directoryPath, page: np);
      state = state.copyWith(
        sourceResults: [...state.sourceResults, ...r.items],
        currentPage: np,
        isSearching: false,
      );
    } catch (e) {
      state = state.copyWith(error: e.toString(), isSearching: false);
    }
  }

  Future<void> searchOnlineSources(String query, {SourceType? type, String? providerName}) async {
    if (query.isEmpty) { state = state.copyWith(sourceResults: [], totalSourceCount: 0); return; }
    try {
      state = state.copyWith(isSearching: true);
      final r = await _repo.searchOnlineSources(query, type: type, providerName: providerName, pageSize: _pageSize);
      state = state.copyWith(sourceResults: r.items, totalSourceCount: r.totalCount, isSearching: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isSearching: false);
    }
  }

  Future<void> searchAllSources(String query, {SourceType? type, String? directoryPath, bool includeLocal = true, bool includeOnline = true}) async {
    if (query.isEmpty) { state = state.copyWith(sourceResults: [], totalSourceCount: 0); return; }
    try {
      state = state.copyWith(isSearching: true);
      final r = await _repo.searchAllSources(query, type: type, directoryPath: directoryPath, includeLocal: includeLocal, includeOnline: includeOnline);
      state = state.copyWith(sourceResults: r.items, totalSourceCount: r.totalCount, isSearching: false);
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
    final t = state.queryText.substring(0, s) + newChipText + state.queryText.substring(e);
    state = state.copyWith(queryText: t);
    await _parseQueryAsync(t);
  }

  void clearSearch() {
    _suggestionDebounce?.cancel();
    state = const SearchState();
  }

  void clearError() => state = state.copyWith();

  Future<bool> _getNameAutoSearch() async {
    try {
      final s = await _settingsRepo.loadSettings();
      return s.nameAutoSearch;
    } catch (_) {
      return true;
    }
  }
}

final searchViewModelProvider =
    NotifierProvider<SearchNotifier, SearchState>(SearchNotifier.new);
