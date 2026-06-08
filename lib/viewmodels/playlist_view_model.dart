import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/providers.dart';
import '../data/playback_state_storage.dart';
import '../models/song_unit.dart';
import '../models/tag_extensions.dart';
import '../repositories/library_repository.dart';
import '../repositories/settings_repository.dart';
import '../repositories/tag_repository.dart';
import '../services/platform_media_player.dart';
import '../views/player_control_panel.dart';
import 'player_view_model.dart';

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

class PlaylistState {
  const PlaylistState({
    this.activeQueueId = 'default',
    this.currentQueueSongs = const [],
    this.isLoading = false,
    this.error,
    this.playbackMode = PlaybackMode.sequential,
    this.cachedCurrentIndex = -1,
    this.cachedRemoveAfterPlay = false,
  });

  final String activeQueueId;
  final List<SongUnit> currentQueueSongs;
  final bool isLoading;
  final String? error;
  final PlaybackMode playbackMode;
  final int cachedCurrentIndex;
  final bool cachedRemoveAfterPlay;

  PlaylistState copyWith({
    String? activeQueueId,
    List<SongUnit>? currentQueueSongs,
    bool? isLoading,
    String? error,
    PlaybackMode? playbackMode,
    int? cachedCurrentIndex,
    bool? cachedRemoveAfterPlay,
    bool clearError = false,
  }) {
    return PlaylistState(
      activeQueueId: activeQueueId ?? this.activeQueueId,
      currentQueueSongs: currentQueueSongs ?? this.currentQueueSongs,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      playbackMode: playbackMode ?? this.playbackMode,
      cachedCurrentIndex: cachedCurrentIndex ?? this.cachedCurrentIndex,
      cachedRemoveAfterPlay:
          cachedRemoveAfterPlay ?? this.cachedRemoveAfterPlay,
    );
  }
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class PlaylistNotifier extends Notifier<PlaylistState> {
  late final LibraryRepository _libraryRepository;
  late final TagRepository _tagRepository;
  late final SettingsRepository _settingsRepository;
  late final PlaybackStateStorage _playbackStateStorage;
  late final PlayerNotifier _playerNotifier;
  final Random _random = Random();
  final Uuid _uuid = const Uuid();

  StreamSubscription<LibraryEvent>? _librarySubscription;
  Timer? _saveDebounceTimer;

  @override
  PlaylistState build() {
    _libraryRepository = ref.watch(libraryRepositoryProvider);
    _tagRepository = ref.watch(tagRepositoryProvider);
    _settingsRepository = ref.watch(settingsRepositoryProvider);
    _playbackStateStorage = ref.watch(playbackStateStorageProvider);
    _playerNotifier = ref.watch(playerViewModelProvider.notifier);

    _librarySubscription = _libraryRepository.events.listen(
      _onLibraryEvent,
      onError: _onLibraryError,
    );
    ref.onDispose(() {
      _librarySubscription?.cancel();
      _saveDebounceTimer?.cancel();
    });

    _loadActiveQueue();
    return const PlaylistState();
  }

  /// Load active queue from settings and load its songs
  Future<void> _loadActiveQueue() async {
    try {
      final queueId = await _settingsRepository.getActiveQueueId();

      final activeQueue = await _tagRepository.getTag(queueId);
      if (activeQueue == null) return;

      state = state.copyWith(activeQueueId: queueId);
      await _loadCurrentQueueSongs();
    } catch (e) {
      debugPrint('Failed to load active queue: $e');
    }
  }

  /// Load songs for the current active queue
  Future<void> _loadCurrentQueueSongs() async {
    final activeQueue = await _getActiveQueue();
    if (activeQueue == null || activeQueue.metadata == null) {
      state = state.copyWith(currentQueueSongs: []);
      return;
    }

    final metadata = activeQueue.metadata!;
    final songUnits = <SongUnit>[];

    for (final item in metadata.items) {
      if (item.itemType != TagItemType.songUnit) continue;

      final songUnit = await _libraryRepository.getSongUnit(item.targetId);
      if (songUnit != null) {
        songUnits.add(songUnit);
      }
    }
    state = state.copyWith(currentQueueSongs: songUnits);
  }

  /// Get the active queue tag
  Future<Tag?> _getActiveQueue() async {
    return _tagRepository.getCollectionTag(state.activeQueueId);
  }

  /// Update the active queue's metadata
  Future<void> _updateActiveQueue(TagMetadata updatedMetadata) async {
    final activeQueue = await _getActiveQueue();
    if (activeQueue == null) return;

    final updatedTag = activeQueue.copyWith(
      metadata: updatedMetadata.copyWith(updatedAt: DateTime.now()),
    );

    await _tagRepository.updateTag(updatedTag);
  }

  /// Get all available collections (queues)
  Future<List<Tag>> get allQueues async {
    final collections = await _tagRepository.getCollections();
    return collections;
  }

  /// Get the currently active queue tag
  Future<Tag?> get activeQueue async {
    return _getActiveQueue();
  }

  /// Get the active queue ID
  String get activeQueueId => state.activeQueueId;

  /// Current playback queue (songs in active queue)
  List<SongUnit> get queue => List.unmodifiable(state.currentQueueSongs);

  /// Current index in the queue (-1 if nothing playing)
  int get currentIndex => state.cachedCurrentIndex;

  /// Currently playing Song Unit
  SongUnit? get currentSongUnit =>
      state.cachedCurrentIndex >= 0 &&
              state.cachedCurrentIndex < state.currentQueueSongs.length
          ? state.currentQueueSongs[state.cachedCurrentIndex]
          : null;

  /// Whether there's a next song in the queue
  bool get hasNext =>
      state.cachedCurrentIndex < state.currentQueueSongs.length - 1;

  /// Whether there's a previous song in the queue
  bool get hasPrevious => state.cachedCurrentIndex > 0;

  /// Number of songs in the queue
  int get queueLength => state.currentQueueSongs.length;

  /// Whether the queue is empty
  bool get isEmpty => state.currentQueueSongs.isEmpty;

  /// Whether the playlist is loading
  bool get isLoading => state.isLoading;

  /// Error message if any
  String? get error => state.error;

  /// Current playback mode
  PlaybackMode get playbackMode => state.playbackMode;

  /// Whether to remove song from queue after playing (from active queue)
  bool get removeAfterPlay => state.cachedRemoveAfterPlay;

  /// Update cached values from active queue
  Future<void> _updateCachedValues() async {
    final activeQueue = await _getActiveQueue();
    if (activeQueue?.metadata != null) {
      state = state.copyWith(
        cachedCurrentIndex: activeQueue!.metadata!.currentIndex,
        cachedRemoveAfterPlay: activeQueue.metadata!.removeAfterPlay,
      );
    } else {
      state = state.copyWith(
        cachedCurrentIndex: -1,
        cachedRemoveAfterPlay: false,
      );
    }
  }

  void _onLibraryEvent(LibraryEvent event) async {
    switch (event) {
      case SongUnitUpdated(songUnit: final songUnit):
        final index =
            state.currentQueueSongs.indexWhere((s) => s.id == songUnit.id);
        if (index != -1) {
          state = state.copyWith(currentQueueSongs: [
            ...state.currentQueueSongs.sublist(0, index),
            songUnit,
            ...state.currentQueueSongs.sublist(index + 1),
          ]);
        }
      case SongUnitDeleted(songUnitId: final id):
        final index = state.currentQueueSongs.indexWhere((s) => s.id == id);
        if (index != -1) {
          final updatedSongs =
              state.currentQueueSongs.where((s) => s.id != id).toList();

          final activeQueue = await _getActiveQueue();
          if (activeQueue?.metadata != null) {
            final metadata = activeQueue!.metadata!;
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

            await _updateActiveQueue(
              metadata.copyWith(items: updatedItems, currentIndex: newIndex),
            );
          }
          state = state.copyWith(currentQueueSongs: updatedSongs);
        }
      case SongUnitAdded():
        break;
      case SongUnitMoved(songUnit: final songUnit):
        final index =
            state.currentQueueSongs.indexWhere((s) => s.id == songUnit.id);
        if (index != -1) {
          state = state.copyWith(currentQueueSongs: [
            ...state.currentQueueSongs.sublist(0, index),
            songUnit,
            ...state.currentQueueSongs.sublist(index + 1),
          ]);
        }
    }
  }

  void _onLibraryError(Object error) {
    state = state.copyWith(error: error.toString());
  }

  /// Update playback position for the active queue
  void updatePlaybackPosition(Duration position, bool isPlaying) async {
    final activeQueue = await _getActiveQueue();
    if (activeQueue?.metadata == null) return;

    final metadata = activeQueue!.metadata!;
    await _updateActiveQueue(
      metadata.copyWith(
        playbackPositionMs: position.inMilliseconds,
        wasPlaying: isPlaying,
      ),
    );

    await _updateCachedValues();
  }

  // ============================================================================
  // Queue Management Methods
  // ============================================================================

  /// Create a new queue (collection)
  Future<void> createQueue(String name) async {
    try {
      await _tagRepository.createCollection(name);
      state = state.copyWith();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Rename a queue
  Future<void> renameQueue(String queueId, String newName) async {
    try {
      final queue = await _tagRepository.getTag(queueId);
      if (queue == null) {
        state = state.copyWith(error: 'Queue not found');
        return;
      }

      final updatedTag = queue.copyWith(name: newName);
      await _tagRepository.updateTag(updatedTag);
      state = state.copyWith();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Delete a queue (cannot delete if it's the only queue or currently active)
  Future<bool> deleteQueue(String queueId) async {
    try {
      final allQueues = await this.allQueues;

      if (allQueues.length <= 1) {
        state = state.copyWith(error: 'Cannot delete the only queue');
        return false;
      }

      if (queueId == state.activeQueueId) {
        state = state.copyWith(
          error:
              'Cannot delete the active queue. Switch to another queue first.',
        );
        return false;
      }

      await _tagRepository.deleteTag(queueId);
      state = state.copyWith();
      return true;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Switch to a different queue
  Future<void> switchQueue(
    String queueId, {
    required PlayerNotifier playerVM,
  }) async {
    try {
      if (queueId == state.activeQueueId) {
        return;
      }

      final targetQueue = await _tagRepository.getTag(queueId);
      if (targetQueue == null || !targetQueue.isCollection) {
        state = state.copyWith(error: 'Queue not found');
        return;
      }

      final currentQueue = await _getActiveQueue();
      if (currentQueue?.metadata != null) {
        final currentPosition = playerVM.position.inMilliseconds;
        final isPlaying = playerVM.isPlaying;

        await _updateActiveQueue(
          currentQueue!.metadata!.copyWith(
            playbackPositionMs: currentPosition,
            wasPlaying: isPlaying,
          ),
        );
      }

      state = state.copyWith(activeQueueId: queueId);
      await _settingsRepository.setActiveQueueId(queueId);
      await _loadCurrentQueueSongs();
      await _updateCachedValues();

      final targetMetadata = targetQueue.metadata;
      if (targetMetadata != null &&
          targetMetadata.currentIndex >= 0 &&
          targetMetadata.currentIndex < state.currentQueueSongs.length) {
        final songToPlay =
            state.currentQueueSongs[targetMetadata.currentIndex];

        await playerVM.play(songToPlay);

        var attempts = 0;
        while (attempts < 20 &&
            playerVM.status != PlaybackStatus.playing &&
            playerVM.status != PlaybackStatus.paused) {
          await Future.delayed(const Duration(milliseconds: 50));
          attempts++;
        }

        if (targetMetadata.playbackPositionMs > 0) {
          await playerVM.seekTo(
            Duration(milliseconds: targetMetadata.playbackPositionMs),
          );
        }

        if (!targetMetadata.wasPlaying) {
          await playerVM.pause();
        }
      } else {
        await playerVM.stop();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Duplicate a queue
  Future<void> duplicateQueue(String queueId) async {
    try {
      final sourceQueue = await _tagRepository.getCollectionTag(queueId);
      if (sourceQueue == null || !sourceQueue.isCollection) {
        state = state.copyWith(error: 'Queue not found');
        return;
      }

      final metadata = sourceQueue.metadata!;

      final newTag = await _tagRepository.createCollection(
        '${sourceQueue.name} (Copy)',
      );

      final newMetadata = metadata.copyWith(
        currentIndex: -1,
        playbackPositionMs: 0,
        wasPlaying: false,
      );

      final updatedTag = newTag.copyWith(metadata: newMetadata);
      await _tagRepository.updateTag(updatedTag);

      state = state.copyWith();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  // ============================================================================
  // Playlist Methods (Tag-based playlists with new system)
  // ============================================================================

  /// Create a new playlist (creates a collection tag)
  Future<void> createPlaylist(String name) async {
    try {
      state = state.copyWith(clearError: true);
      await _tagRepository.createCollection(name);
      state = state.copyWith();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Add a Song Unit to a playlist
  Future<void> addToPlaylist(String playlistId, String songUnitId) async {
    try {
      state = state.copyWith(clearError: true);

      final playlistTag = await _tagRepository.getCollectionTag(playlistId);
      if (playlistTag == null || !playlistTag.isCollection) {
        state = state.copyWith(error: 'Playlist not found');
        return;
      }

      final songUnit = await _libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return;
      }

      final metadata = playlistTag.metadata ?? TagMetadataExtensions.empty();
      final nextOrder = metadata.items.isEmpty
          ? 0
          : metadata.items.map((i) => i.order).reduce((a, b) => a > b ? a : b) +
              1;

      final item = TagItem(
        id: _uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: songUnitId,
        order: nextOrder,
        inheritLock: true,
      );

      await _tagRepository.addItemToPlaylist(playlistId, item);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Remove a Song Unit from a playlist
  Future<void> removeFromPlaylist(String playlistId, String itemId) async {
    try {
      state = state.copyWith(clearError: true);
      await _tagRepository.removeItemFromPlaylist(playlistId, itemId);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Add a collection reference to another collection
  Future<void> addPlaylistReference(
    String parentPlaylistId,
    String targetPlaylistId,
  ) async {
    try {
      state = state.copyWith(clearError: true);

      if (await _wouldCreateCircularReference(
        parentPlaylistId,
        targetPlaylistId,
      )) {
        state = state.copyWith(
          error: 'Cannot add playlist: would create circular reference',
        );
        return;
      }

      final parentTag =
          await _tagRepository.getCollectionTag(parentPlaylistId);
      if (parentTag == null || !parentTag.isCollection) {
        state = state.copyWith(error: 'Parent playlist not found');
        return;
      }

      final metadata = parentTag.metadata ?? TagMetadataExtensions.empty();
      final nextOrder = metadata.items.isEmpty
          ? 0
          : metadata.items.map((i) => i.order).reduce((a, b) => a > b ? a : b) +
              1;

      final item = TagItem(
        id: _uuid.v4(),
        itemType: TagItemType.tagReference,
        targetId: targetPlaylistId,
        order: nextOrder,
        inheritLock: true,
      );

      await _tagRepository.addItemToPlaylist(parentPlaylistId, item);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Check if adding a playlist reference would create a circular reference
  Future<bool> _wouldCreateCircularReference(
    String parentId,
    String targetId,
  ) async {
    if (parentId == targetId) return true;

    final visited = <String>{};
    return _checkCircularReference(targetId, parentId, visited);
  }

  /// Recursively check for circular references
  Future<bool> _checkCircularReference(
    String currentId,
    String searchForId,
    Set<String> visited,
  ) async {
    if (visited.contains(currentId)) return false;
    visited.add(currentId);

    final tag = await _tagRepository.getCollectionTag(currentId);
    if (tag == null || !tag.isPlaylist) return false;

    final metadata = tag.metadata;
    if (metadata == null) return false;

    for (final item in metadata.items) {
      if (item.itemType == TagItemType.tagReference) {
        if (item.targetId == searchForId) return true;
        if (await _checkCircularReference(
          item.targetId,
          searchForId,
          visited,
        )) {
          return true;
        }
      }
    }

    return false;
  }

  /// Toggle playlist lock state
  Future<void> togglePlaylistLock(String playlistId) async {
    try {
      state = state.copyWith(clearError: true);
      final tag = await _tagRepository.getCollectionTag(playlistId);
      if (tag == null || !tag.isCollection) {
        state = state.copyWith(error: 'Playlist not found');
        return;
      }

      final metadata = tag.metadata ?? TagMetadataExtensions.empty();
      await _tagRepository.setPlaylistLock(playlistId, !metadata.isLocked);
      state = state.copyWith();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Resolve playlist content (expand references and nested playlists)
  Future<List<SongUnit>> resolvePlaylistContent(
    String playlistId, {
    int depth = 0,
  }) async {
    if (depth > 5) {
      debugPrint('Max playlist nesting depth reached');
      return [];
    }

    final tag = await _tagRepository.getCollectionTag(playlistId);
    if (tag == null || !tag.isCollection) return [];

    final metadata = tag.metadata;
    if (metadata == null) return [];

    final result = <SongUnit>[];

    for (final item in metadata.items) {
      switch (item.itemType) {
        case TagItemType.songUnit:
          final songUnit = await _libraryRepository.getSongUnit(item.targetId);
          if (songUnit != null) {
            result.add(songUnit);
          }
          break;

        case TagItemType.tagReference:
          final nestedSongs = await resolvePlaylistContent(
            item.targetId,
            depth: depth + 1,
          );
          result.addAll(nestedSongs);
          break;
      }
    }

    return result;
  }

  /// Load a playlist into the active queue with lock support
  Future<void> loadPlaylist(String playlistId) async {
    try {
      state = state.copyWith(isLoading: true, clearError: true);

      final playlistTag = await _tagRepository.getTag(playlistId);
      if (playlistTag == null || !playlistTag.isCollection) {
        state = state.copyWith(
          error: 'Playlist not found',
          isLoading: false,
        );
        return;
      }

      final activeQueue = await _getActiveQueue();
      if (activeQueue?.metadata == null) {
        state = state.copyWith(isLoading: false);
        return;
      }

      final songs = await resolvePlaylistContent(playlistId);

      final items = songs.asMap().entries.map((entry) {
        return TagItem(
          id: _uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: entry.value.id,
          order: entry.key,
          inheritLock: true,
        );
      }).toList();

      await _updateActiveQueue(
        activeQueue!.metadata!.copyWith(
          items: items,
          currentIndex: songs.isNotEmpty ? 0 : -1,
        ),
      );

      state = state.copyWith(currentQueueSongs: songs);
      await _updateCachedValues();
      state = state.copyWith(isLoading: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  /// Request a song (add to end of active queue)
  Future<bool> requestSong(String songUnitId) async {
    try {
      state = state.copyWith(clearError: true);
      final songUnit = await _libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return false;
      }

      return await requestSongWithUnit(songUnit);
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Request a song with a SongUnit object (for temporary song units not in library)
  Future<bool> requestSongWithUnit(SongUnit songUnit) async {
    try {
      state = state.copyWith(clearError: true);
      final activeQueue = await _getActiveQueue();
      if (activeQueue?.metadata == null) return false;

      final metadata = activeQueue!.metadata!;
      final wasEmpty = state.currentQueueSongs.isEmpty;
      final updatedSongs = [...state.currentQueueSongs, songUnit];

      final newItem = TagItem(
        id: _uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: songUnit.id,
        order: metadata.items.length,
        inheritLock: true,
      );

      final newIndex = metadata.currentIndex < 0 ? 0 : metadata.currentIndex;

      await _updateActiveQueue(
        metadata.copyWith(
          items: [...metadata.items, newItem],
          currentIndex: newIndex,
        ),
      );

      state = state.copyWith(currentQueueSongs: updatedSongs);
      await _updateCachedValues();
      return wasEmpty;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  /// Request a priority song (insert immediately after current song)
  Future<void> requestPrioritySong(String songUnitId) async {
    try {
      state = state.copyWith(clearError: true);
      final songUnit = await _libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return;
      }

      final activeQueue = await _getActiveQueue();
      if (activeQueue?.metadata == null) return;

      final metadata = activeQueue!.metadata!;

      if (state.currentQueueSongs.isEmpty || metadata.currentIndex < 0) {
        state = state.copyWith(currentQueueSongs: [songUnit]);

        final newItem = TagItem(
          id: _uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: songUnit.id,
          order: 0,
          inheritLock: true,
        );

        await _updateActiveQueue(
          metadata.copyWith(items: [newItem], currentIndex: 0),
        );
      } else {
        final insertIndex = metadata.currentIndex + 1;
        final updatedSongs = [
          ...state.currentQueueSongs.sublist(0, insertIndex),
          songUnit,
          ...state.currentQueueSongs.sublist(insertIndex),
        ];

        final newItem = TagItem(
          id: _uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: songUnit.id,
          order: insertIndex,
          inheritLock: true,
        );

        final updatedItems = [
          ...metadata.items.sublist(0, insertIndex),
          newItem,
          ...metadata.items
              .sublist(insertIndex)
              .map((item) => item.copyWith(order: item.order + 1)),
        ];

        await _updateActiveQueue(metadata.copyWith(items: updatedItems));
        state = state.copyWith(currentQueueSongs: updatedSongs);
      }

      await _updateCachedValues();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  /// Set playback mode
  void setPlaybackMode(PlaybackMode mode) async {
    final activeQueue = await _getActiveQueue();
    if (activeQueue?.metadata == null) return;

    final metadata = activeQueue!.metadata!;

    if (metadata.removeAfterPlay &&
        (mode == PlaybackMode.repeatAll || mode == PlaybackMode.repeatOne)) {
      return;
    }
    state = state.copyWith(playbackMode: mode);
    _savePlaybackMode();
  }

  /// Set the PlayerNotifier reference for playing songs
  /// Kept for backward compatibility
  void setPlayerViewModel(PlayerNotifier playerNotifier) {
    // Already set via build()
  }

  /// Save playback mode to storage
  void _savePlaybackMode() {
    final modeStr = state.playbackMode.toString().split('.').last;
    _playbackStateStorage.saveQueueState(
      currentQueueId: state.activeQueueId,
      repeatMode: modeStr,
      shuffleEnabled: false,
    );
  }

  /// Restore playback mode from storage
  Future<void> restorePlaybackMode() async {
    try {
      final storedState = await _playbackStateStorage.getQueueState();
      final modeStr = storedState['repeatMode'] as String? ?? 'sequential';

      PlaybackMode mode;
      switch (modeStr) {
        case 'sequential':
          mode = PlaybackMode.sequential;
          break;
        case 'repeatAll':
          mode = PlaybackMode.repeatAll;
          break;
        case 'repeatOne':
          mode = PlaybackMode.repeatOne;
          break;
        case 'random':
          mode = PlaybackMode.random;
          break;
        default:
          mode = PlaybackMode.sequential;
      }

      state = state.copyWith(playbackMode: mode);
    } catch (e) {
      debugPrint('Failed to restore playback mode: $e');
    }
  }

  /// Set whether to remove song from queue after playing
  void setRemoveAfterPlay(bool value) async {
    final activeQueue = await _getActiveQueue();
    if (activeQueue?.metadata == null) return;

    final metadata = activeQueue!.metadata!;

    PlaybackMode? newMode;
    if (value &&
        (state.playbackMode == PlaybackMode.repeatAll ||
            state.playbackMode == PlaybackMode.repeatOne)) {
      newMode = PlaybackMode.sequential;
    }

    await _updateActiveQueue(metadata.copyWith(removeAfterPlay: value));
    await _updateCachedValues();
    if (newMode != null) {
      state = state.copyWith(playbackMode: newMode);
    }
  }

  /// Shuffle the queue (randomize order) with lock support
  Future<void> shuffleQueue() async {
    if (state.currentQueueSongs.length <= 1) return;

    final activeQueue = await _getActiveQueue();
    if (activeQueue?.metadata == null) return;

    final metadata = activeQueue!.metadata!;

    final currentSong = currentSongUnit;

    final groups = await _groupSongsByPlaylist();

    final shuffledSongs = <SongUnit>[];
    final unlockedSongs = <SongUnit>[];
    final lockedGroups = <List<SongUnit>>[];

    for (final group in groups) {
      if (group.isLocked) {
        lockedGroups.add(group.songs);
      } else {
        unlockedSongs.addAll(group.songs);
      }
    }

    unlockedSongs.shuffle(_random);
    lockedGroups.shuffle(_random);

    var unlockedIndex = 0;
    var lockedGroupIndex = 0;

    while (unlockedIndex < unlockedSongs.length ||
        lockedGroupIndex < lockedGroups.length) {
      final unlockedBatch = _random.nextInt(3) + 1;
      for (var i = 0;
          i < unlockedBatch && unlockedIndex < unlockedSongs.length;
          i++) {
        shuffledSongs.add(unlockedSongs[unlockedIndex++]);
      }

      if (lockedGroupIndex < lockedGroups.length) {
        shuffledSongs.addAll(lockedGroups[lockedGroupIndex++]);
      }
    }

    var newIndex = metadata.currentIndex;
    if (currentSong != null) {
      newIndex = shuffledSongs.indexWhere((s) => s.id == currentSong.id);
    }

    final newItems = shuffledSongs.asMap().entries.map((entry) {
      return TagItem(
        id: _uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: entry.value.id,
        order: entry.key,
        inheritLock: true,
      );
    }).toList();

    await _updateActiveQueue(
      metadata.copyWith(items: newItems, currentIndex: newIndex),
    );

    state = state.copyWith(currentQueueSongs: shuffledSongs);
    await _updateCachedValues();
  }

  /// Group songs by their playlist source and lock state
  Future<List<_SongGroup>> _groupSongsByPlaylist() async {
    final groups = <_SongGroup>[];
    final processedSongs = <String>{};

    final collectionTags = await _tagRepository.getCollections();

    for (final collectionTag in collectionTags) {
      final metadata = collectionTag.metadata;
      if (metadata == null || !metadata.isLocked) continue;

      final playlistSongs = <SongUnit>[];
      for (final song in state.currentQueueSongs) {
        if (processedSongs.contains(song.id)) continue;

        if (await _songBelongsToPlaylist(song.id, collectionTag.id)) {
          playlistSongs.add(song);
          processedSongs.add(song.id);
        }
      }

      if (playlistSongs.isNotEmpty) {
        groups.add(
          _SongGroup(
            playlistId: collectionTag.id,
            isLocked: true,
            songs: playlistSongs,
          ),
        );
      }
    }

    for (final song in state.currentQueueSongs) {
      if (!processedSongs.contains(song.id)) {
        groups.add(
          _SongGroup(playlistId: null, isLocked: false, songs: [song]),
        );
      }
    }

    return groups;
  }

  /// Check if a song belongs to a playlist
  Future<bool> _songBelongsToPlaylist(
    String songUnitId,
    String playlistId,
  ) async {
    final tag = await _tagRepository.getCollectionTag(playlistId);
    if (tag == null || !tag.isCollection) return false;

    final metadata = tag.metadata;
    if (metadata == null) return false;

    for (final item in metadata.items) {
      if (item.itemType == TagItemType.songUnit &&
          item.targetId == songUnitId) {
        return true;
      }
    }

    return false;
  }

  /// Deduplicate the queue (remove duplicate songs, keep first occurrence)
  Future<int> deduplicateQueue() async {
    if (state.currentQueueSongs.length <= 1) return 0;

    final activeQueue = await _getActiveQueue();
    if (activeQueue?.metadata == null) return 0;

    final metadata = activeQueue!.metadata!;

    final currentSong = currentSongUnit;
    final originalLength = state.currentQueueSongs.length;

    final seenIds = <String>{};
    final deduplicated = <SongUnit>[];

    for (final song in state.currentQueueSongs) {
      if (!seenIds.contains(song.id)) {
        seenIds.add(song.id);
        deduplicated.add(song);
      }
    }

    var newIndex = metadata.currentIndex;
    if (currentSong != null) {
      newIndex = deduplicated.indexWhere((s) => s.id == currentSong.id);
      if (newIndex == -1 && deduplicated.isNotEmpty) {
        newIndex = 0;
      }
    } else if (newIndex >= deduplicated.length) {
      newIndex = deduplicated.length - 1;
    }

    final removedCount = originalLength - deduplicated.length;

    if (removedCount > 0) {
      final newItems = deduplicated.asMap().entries.map((entry) {
        return TagItem(
          id: _uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: entry.value.id,
          order: entry.key,
          inheritLock: true,
        );
      }).toList();

      await _updateActiveQueue(
        metadata.copyWith(items: newItems, currentIndex: newIndex),
      );

      state = state.copyWith(currentQueueSongs: deduplicated);
      await _updateCachedValues();
    }

    return removedCount;
  }

  /// Move to the next song in the queue based on playback mode
  void next() {
    advanceToNext();
  }

  /// Move to next song and start playing it
  Future<void> playAndMoveToNext() async {
    final nextSong = await advanceToNext();
    if (nextSong != null) {
      await _playerNotifier.play(nextSong);
    }
  }

  /// Advance to the next song based on playback mode
  Future<SongUnit?> advanceToNext() async {
    if (state.currentQueueSongs.isEmpty) {
      return null;
    }

    final activeQueue = await _getActiveQueue();
    if (activeQueue?.metadata == null) return null;

    final metadata = activeQueue!.metadata!;
    var newIndex = metadata.currentIndex;

    switch (state.playbackMode) {
      case PlaybackMode.sequential:
        if (hasNext) {
          newIndex++;
        } else {
          state = state.copyWith();
          return null;
        }
        break;
      case PlaybackMode.repeatAll:
        newIndex = (newIndex + 1) % state.currentQueueSongs.length;
        break;
      case PlaybackMode.repeatOne:
        break;
      case PlaybackMode.random:
        if (state.currentQueueSongs.length > 1) {
          do {
            newIndex = _random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
        break;
    }

    await _updateActiveQueue(metadata.copyWith(currentIndex: newIndex));
    await _updateCachedValues();
    return currentSongUnit;
  }

  /// Move to the previous song in the queue
  Future<void> previous() async {
    if (state.currentQueueSongs.isEmpty) return;

    final activeQueue = await _getActiveQueue();
    if (activeQueue?.metadata == null) return;

    final metadata = activeQueue!.metadata!;
    var newIndex = metadata.currentIndex;

    switch (state.playbackMode) {
      case PlaybackMode.sequential:
      case PlaybackMode.repeatOne:
        if (hasPrevious) {
          newIndex--;
        }
        break;
      case PlaybackMode.repeatAll:
        newIndex = (newIndex - 1 + state.currentQueueSongs.length) %
            state.currentQueueSongs.length;
        break;
      case PlaybackMode.random:
        if (state.currentQueueSongs.length > 1) {
          do {
            newIndex = _random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
        break;
    }

    await _updateActiveQueue(metadata.copyWith(currentIndex: newIndex));
    await _updateCachedValues();
  }

  /// Move to previous song and start playing it
  Future<void> playAndMoveToPrevious() async {
    if (state.currentQueueSongs.isEmpty) return;

    final activeQueue = await _getActiveQueue();
    if (activeQueue?.metadata == null) return;

    final metadata = activeQueue!.metadata!;
    var newIndex = metadata.currentIndex;

    switch (state.playbackMode) {
      case PlaybackMode.sequential:
      case PlaybackMode.repeatOne:
        if (hasPrevious) {
          newIndex--;
        } else {
          return;
        }
        break;
      case PlaybackMode.repeatAll:
        newIndex = (newIndex - 1 + state.currentQueueSongs.length) %
            state.currentQueueSongs.length;
        break;
      case PlaybackMode.random:
        if (state.currentQueueSongs.length > 1) {
          do {
            newIndex = _random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
        break;
    }

    await _updateActiveQueue(metadata.copyWith(currentIndex: newIndex));
    await _updateCachedValues();

    final previousSong = currentSongUnit;
    if (previousSong != null) {
      await _playerNotifier.play(previousSong);
    }
  }

  /// Jump to a specific index in the queue
  Future<void> jumpTo(int index) async {
    if (index < 0 || index >= state.currentQueueSongs.length) return;

    final activeQueue = await _getActiveQueue();
    if (activeQueue?.metadata == null) return;

    await _updateActiveQueue(
      activeQueue!.metadata!.copyWith(currentIndex: index),
    );
    await _updateCachedValues();
  }

  /// Remove a song from the queue by index
  Future<bool> removeFromQueue(int index) async {
    if (index < 0 || index >= state.currentQueueSongs.length) {
      return false;
    }

    final activeQueue = await _getActiveQueue();
    if (activeQueue?.metadata == null) return false;

    final metadata = activeQueue!.metadata!;
    final wasCurrentlyPlaying = index == metadata.currentIndex;

    final updatedSongs = [
      ...state.currentQueueSongs.sublist(0, index),
      ...state.currentQueueSongs.sublist(index + 1),
    ];

    var newIndex = metadata.currentIndex;
    if (index < newIndex) {
      newIndex--;
    } else if (index == newIndex) {
      if (newIndex >= updatedSongs.length) {
        newIndex = updatedSongs.length - 1;
      }
    }

    final newItems = updatedSongs.asMap().entries.map((entry) {
      return TagItem(
        id: _uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: entry.value.id,
        order: entry.key,
        inheritLock: true,
      );
    }).toList();

    await _updateActiveQueue(
      metadata.copyWith(items: newItems, currentIndex: newIndex),
    );

    state = state.copyWith(currentQueueSongs: updatedSongs);
    await _updateCachedValues();
    return wasCurrentlyPlaying;
  }

  /// Reorder a song in the queue
  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (oldIndex < 0 || oldIndex >= state.currentQueueSongs.length) return;
    if (newIndex < 0 || newIndex >= state.currentQueueSongs.length) return;
    if (oldIndex == newIndex) return;

    final activeQueue = await _getActiveQueue();
    if (activeQueue?.metadata == null) return;

    final metadata = activeQueue!.metadata!;

    final songUnit = state.currentQueueSongs[oldIndex];
    final newQueue = List<SongUnit>.from(state.currentQueueSongs);
    newQueue.removeAt(oldIndex);
    newQueue.insert(newIndex, songUnit);

    var newCurrentIndex = metadata.currentIndex;
    if (newCurrentIndex == oldIndex) {
      newCurrentIndex = newIndex;
    } else if (oldIndex < newCurrentIndex && newIndex >= newCurrentIndex) {
      newCurrentIndex--;
    } else if (oldIndex > newCurrentIndex && newIndex <= newCurrentIndex) {
      newCurrentIndex++;
    }

    final newItems = newQueue.asMap().entries.map((entry) {
      return TagItem(
        id: _uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: entry.value.id,
        order: entry.key,
        inheritLock: true,
      );
    }).toList();

    await _updateActiveQueue(
      metadata.copyWith(items: newItems, currentIndex: newCurrentIndex),
    );

    state = state.copyWith(currentQueueSongs: newQueue);
    await _updateCachedValues();
  }

  /// Clear the queue
  Future<void> clearQueue() async {
    final activeQueue = await _getActiveQueue();
    if (activeQueue?.metadata == null) return;

    state = state.copyWith(currentQueueSongs: []);
    await _updateActiveQueue(
      activeQueue!.metadata!.copyWith(items: [], currentIndex: -1),
    );

    await _updateCachedValues();
  }

  /// Clear any error state
  void clearError() {
    state = state.copyWith(clearError: true);
  }
}

/// Helper class for grouping songs by playlist
class _SongGroup {
  const _SongGroup({
    required this.playlistId,
    required this.isLocked,
    required this.songs,
  });

  final String? playlistId;
  final bool isLocked;
  final List<SongUnit> songs;
}

final playlistViewModelProvider =
    NotifierProvider<PlaylistNotifier, PlaylistState>(PlaylistNotifier.new);
