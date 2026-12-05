import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:uuid/uuid.dart';

import '../app/providers.dart';
import '../data/playback_state_storage.dart';
import '../library/library_repository.dart';
import '../models/song_unit.dart';
import '../models/tag_extensions.dart';
import '../player/playback_mode.dart';
import '../player/player_view_model.dart';
import '../settings/settings_repository.dart';
import '../sharing/sharing_layer.dart';
import 'item_crud_mixin.dart';
import 'navigation_mixin.dart';
import 'queue_playback_mixin.dart';
import 'selection_mixin.dart';
import 'tag_repository.dart'
    show
        TagRepository,
        TagEvent,
        TagCreated,
        TagUpdated,
        TagDeleted,
        AliasAdded,
        AliasRemoved;

part 'tag_view_model.freezed.dart';

// ---------------------------------------------------------------------------
// QueueDisplayItem
// ---------------------------------------------------------------------------

class QueueDisplayItem {
  const QueueDisplayItem.song({
    required this.songUnit,
    required this.flatIndex,
    this.playlistItemId,
    this.groupId,
    this.isRemote = false,
  }) : type = QueueDisplayItemType.song,
       groupName = null,
       songCount = 0,
       isLocked = false,
       groupSongs = null,
       subItems = null;

  const QueueDisplayItem.group({
    required this.groupName,
    required this.groupId,
    required this.songCount,
    required this.isLocked,
    this.groupSongs,
    this.subItems,
  }) : type = QueueDisplayItemType.group,
       songUnit = null,
       flatIndex = -1,
       playlistItemId = null,
       isRemote = false;

  final QueueDisplayItemType type;
  final SongUnit? songUnit;
  final int flatIndex;
  final String? groupName;
  final String? groupId;
  final int songCount;
  final bool isLocked;
  final bool isRemote;
  final String? playlistItemId;
  final List<SongUnit>? groupSongs;
  final List<QueueDisplayItem>? subItems;

  bool get isSong => type == QueueDisplayItemType.song;
  bool get isGroup => type == QueueDisplayItemType.group;
}

enum QueueDisplayItemType { song, group }

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

@freezed
abstract class TagState with _$TagState {
  const factory TagState({
    @Default([]) List<Tag> allTags,
    @Default([]) List<Tag> builtInTags,
    @Default([]) List<Tag> userTags,
    @Default([]) List<Tag> automaticTags,
    @Default('default') String activeQueueId,
    @Default([]) List<SongUnit> currentQueueSongs,
    @Default([]) List<QueueDisplayItem> queueDisplayItems,
    @Default(-1) int cachedCurrentIndex,
    @Default(false) bool cachedRemoveAfterPlay,
    @Default(PlaybackMode.sequential) PlaybackMode playbackMode,
    @Default(false) bool isLoading,
    String? error,
    @Default({}) Set<String> selectedItemIds,
    @Default(false) bool selectionModeActive,
  }) = _TagState;
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class TagNotifier extends Notifier<TagState>
    with ItemCrudMixin, QueuePlaybackMixin, NavigationMixin, SelectionMixin {
  // Not `late final`: Riverpod preserves the notifier instance across
  // rebuilds and re-runs `build()`, so `late final` fields assigned there
  // throw LateInitializationError on the second run (hot reload,
  // invalidate while listened) — same bug class as SettingsNotifier.
  @override
  late TagRepository tagRepository;
  @override
  late LibraryRepository libraryRepository;
  @override
  late SettingsRepository settingsRepository;
  @override
  late PlaybackStateStorage playbackStateStorage;
  @override
  late SharingClient? sharingClient;

  /// Resolve the player lazily instead of watching it in [build]. The
  /// player reads this notifier during its own build (queue length, playback
  /// mode), so watching it here makes the two providers depend on each
  /// other — Riverpod reports `TagNotifier depends on itself` as soon as a
  /// queue action rebuilds them. Both are long-lived notifiers, so a read at
  /// the call site is stable and breaks the cycle.
  @override
  PlayerNotifier get playerNotifier =>
      ref.read(playerViewModelProvider.notifier);
  @override
  late Random random;
  @override
  late Uuid uuid;

  StreamSubscription<TagEvent>? _eventSubscription;
  StreamSubscription<LibraryEvent>? _librarySubscription;
  Timer? _saveDebounceTimer;

  @override
  @protected
  bool suppressEvents = false;

  @override
  TagState build() {
    tagRepository = ref.watch(tagRepositoryProvider);
    libraryRepository = ref.watch(libraryRepositoryProvider);
    settingsRepository = ref.watch(settingsRepositoryProvider);
    playbackStateStorage = ref.watch(playbackStateStorageProvider);
    sharingClient = ref.watch(sharingClientProvider);
    random = Random();
    uuid = const Uuid();

    _eventSubscription = tagRepository.events.listen(
      _onTagEvent,
      onError: _onTagError,
    );
    _librarySubscription = libraryRepository.events.listen(
      _onLibraryEvent,
      onError: _onLibraryError,
    );
    ref.onDispose(() {
      _eventSubscription?.cancel();
      _librarySubscription?.cancel();
      _saveDebounceTimer?.cancel();
    });

    loadActiveQueue();
    return const TagState();
  }

  // ---------------------------------------------------------------------------
  // Public getters
  // ---------------------------------------------------------------------------

  List<Tag> get allTags => List.unmodifiable(state.allTags);
  List<Tag> get builtInTags => List.unmodifiable(state.builtInTags);
  List<Tag> get userTags => List.unmodifiable(state.userTags);
  List<Tag> get automaticTags => List.unmodifiable(state.automaticTags);
  bool get isLoading => state.isLoading;
  String? get error => state.error;
  String get activeQueueId => state.activeQueueId;
  List<SongUnit> get queueSongUnits =>
      List.unmodifiable(state.currentQueueSongs);
  List<QueueDisplayItem> get queueDisplayItems =>
      List.unmodifiable(state.queueDisplayItems);
  int get currentIndex => state.cachedCurrentIndex;
  @override
  SongUnit? get currentSongUnit =>
      state.cachedCurrentIndex >= 0 &&
          state.cachedCurrentIndex < state.currentQueueSongs.length
      ? state.currentQueueSongs[state.cachedCurrentIndex]
      : null;
  @override
  bool get hasNext =>
      state.cachedCurrentIndex < state.currentQueueSongs.length - 1;
  @override
  bool get hasPrevious => state.cachedCurrentIndex > 0;
  int get queueLength => state.currentQueueSongs.length;
  bool get isEmpty => state.currentQueueSongs.isEmpty;
  PlaybackMode get playbackMode => state.playbackMode;
  bool get removeAfterPlay => state.cachedRemoveAfterPlay;
  Future<Tag?> get activeQueue async => getActiveQueue();

  List<SongUnit> get queue => queueSongUnits;

  Set<String> get selectedItemIds => Set.unmodifiable(state.selectedItemIds);
  bool get hasSelection => state.selectionModeActive;
  int get selectionCount => state.selectedItemIds.length;

  // Remote playback state (guest mode)
  String? _remoteCurrentSongId;
  int _remotePositionMs = 0;
  bool _remoteIsPlaying = false;

  String? get remoteCurrentSongId => _remoteCurrentSongId;
  int get remotePositionMs => _remotePositionMs;
  bool get remoteIsPlaying => _remoteIsPlaying;

  /// Resolve a song unit from the remote catalog (for guest display).
  SongUnit? getRemoteSongUnit(String songUnitId) {
    if (sharingClient == null) return null;
    final remoteCatalog = sharingClient!.remoteCatalog.value;
    for (final remote in remoteCatalog) {
      if (remote.id == songUnitId) {
        return SongUnit(
          id: remote.id,
          metadata: remote.metadata,
          sources: remote.sources,
          preferences: remote.preferences,
          tagIds: remote.tagIds,
          libraryLocationId: 'remote:${remote.originServerUrl}',
        );
      }
    }
    return null;
  }

  /// Set the remote playback state (called when receiving PlaybackSync from host).
  void setRemotePlaybackState({
    required String songUnitId,
    required int positionMs,
    required bool isPlaying,
  }) {
    _remoteCurrentSongId = songUnitId.isNotEmpty ? songUnitId : null;
    _remotePositionMs = positionMs;
    _remoteIsPlaying = isPlaying;
  }

  /// Populate the in-memory queue from shared queue data (guest mode).
  /// Does not persist to database.
  void setGuestQueue({
    required List<SongUnit> queueSongs,
    required List<QueueDisplayItem> displayItems,
    int? currentIndex,
  }) {
    state = state.copyWith(
      currentQueueSongs: queueSongs,
      queueDisplayItems: displayItems,
      cachedCurrentIndex: currentIndex ?? state.cachedCurrentIndex,
    );
  }

  /// Update only the current playing index (guest mode).
  void updateGuestIndex(int index) {
    if (index < 0) return;
    if (index == state.cachedCurrentIndex) return;
    final songs = state.currentQueueSongs;
    final items = <QueueDisplayItem>[];
    for (var i = 0; i < songs.length; i++) {
      items.add(
        QueueDisplayItem.song(
          songUnit: songs[i],
          flatIndex: i,
          playlistItemId: i < state.queueDisplayItems.length
              ? state.queueDisplayItems[i].playlistItemId
              : null,
        ),
      );
    }
    state = state.copyWith(cachedCurrentIndex: index, queueDisplayItems: items);
  }

  /// Mirror the host's remove-after-play setting (guest mode).
  /// In-memory only — does not touch the local database queue metadata.
  void setMirroredRemoveAfterPlay(bool value) {
    if (state.cachedRemoveAfterPlay == value) return;
    state = state.copyWith(cachedRemoveAfterPlay: value);
  }

  /// Reorder the queue to match the given song unit IDs (host receives from guest).
  void reorderQueueByIds(List<String> orderedIds) {
    try {
      final queue = List<SongUnit>.from(state.currentQueueSongs);
      final currentSongId = currentSongUnit?.id;
      final indexMap = <String, int>{};
      for (var i = 0; i < queue.length; i++) {
        indexMap[queue[i].id] = i;
      }
      final reordered = <SongUnit>[];
      for (final id in orderedIds) {
        final idx = indexMap[id];
        if (idx != null) reordered.add(queue[idx]);
      }
      if (reordered.isEmpty) return;

      // Recompute current playing index based on song ID
      var newIndex = -1;
      if (currentSongId != null) {
        newIndex = reordered.indexWhere((s) => s.id == currentSongId);
      }

      final items = <QueueDisplayItem>[];
      for (var i = 0; i < reordered.length; i++) {
        items.add(QueueDisplayItem.song(songUnit: reordered[i], flatIndex: i));
      }

      state = state.copyWith(
        currentQueueSongs: reordered,
        queueDisplayItems: items,
        cachedCurrentIndex: newIndex,
      );
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Event Handlers
  // ---------------------------------------------------------------------------

  void _onTagEvent(TagEvent event) {
    if (suppressEvents) return;
    switch (event) {
      case TagCreated(tag: final tag):
        state = state.copyWith(allTags: [...state.allTags, tag]);
        categorizeTag(tag);
      case TagUpdated(tag: final tag):
        final index = state.allTags.indexWhere((t) => t.id == tag.id);
        if (index != -1) {
          final updatedAll = [...state.allTags];
          updatedAll[index] = tag;
          state = state.copyWith(allTags: updatedAll);
          recategorizeTags();
        }
      case TagDeleted(tagId: final id):
        state = state.copyWith(
          allTags: state.allTags.where((t) => t.id != id).toList(),
        );
        recategorizeTags();
      case AliasAdded():
        loadAllTags();
      case AliasRemoved():
        loadAllTags();
    }
  }

  void _onLibraryError(Object error) {
    state = state.copyWith(error: error.toString());
  }

  void _onTagError(Object error) {
    state = state.copyWith(error: error.toString());
  }

  void _onLibraryEvent(LibraryEvent event) async {
    switch (event) {
      case SongUnitUpdated(songUnit: final songUnit):
        final index = state.currentQueueSongs.indexWhere(
          (s) => s.id == songUnit.id,
        );
        if (index != -1) {
          state = state.copyWith(
            currentQueueSongs: [
              ...state.currentQueueSongs.sublist(0, index),
              songUnit,
              ...state.currentQueueSongs.sublist(index + 1),
            ],
          );
          updateDisplayItemsForSongUnit(songUnit);
        }
      case SongUnitDeleted(songUnitId: final id):
        final index = state.currentQueueSongs.indexWhere((s) => s.id == id);
        if (index != -1) {
          final updatedSongs = state.currentQueueSongs
              .where((s) => s.id != id)
              .toList();

          final aq = await getActiveQueue();
          if (aq?.metadata != null) {
            final metadata = aq!.metadata!;
            var newIndex = metadata.currentIndex;
            if (index < newIndex) {
              newIndex--;
            } else if (index == newIndex) {
              if (newIndex >= updatedSongs.length) {
                newIndex = updatedSongs.length - 1;
              }
            }

            final updatedItems = metadata.items
                .where((item) => item.targetId != id)
                .toList();

            await updateActiveQueue(
              metadata.copyWith(items: updatedItems, currentIndex: newIndex),
            );
          }
          state = state.copyWith(currentQueueSongs: updatedSongs);
        }
      case SongUnitAdded():
        break;
      case SongUnitMoved(songUnit: final songUnit):
        final index = state.currentQueueSongs.indexWhere(
          (s) => s.id == songUnit.id,
        );
        if (index != -1) {
          state = state.copyWith(
            currentQueueSongs: [
              ...state.currentQueueSongs.sublist(0, index),
              songUnit,
              ...state.currentQueueSongs.sublist(index + 1),
            ],
          );
          updateDisplayItemsForSongUnit(songUnit);
        }
    }
  }
}

final tagViewModelProvider = NotifierProvider<TagNotifier, TagState>(
  TagNotifier.new,
);
