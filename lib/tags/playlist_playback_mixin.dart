import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../data/playback_state_storage.dart';
import '../models/song_unit.dart';
import '../models/tag_extensions.dart';
import '../player/playback_mode.dart';
import '../player/player_view_model.dart';
import 'playlist_view_model.dart' show PlaylistState, SongGroup;

mixin PlaylistPlaybackMixin on Notifier<PlaylistState> {
  PlaybackStateStorage get playbackStateStorage;
  PlayerNotifier get playerNotifier;
  Random get random;
  Uuid get uuid;

  // Abstract declarations for cross-mixin calls
  Future<Tag?> getActiveQueue();
  Future<void> updateActiveQueue(TagMetadata updatedMetadata);
  Future<void> updateCachedValues();
  SongUnit? get currentSongUnit;
  bool get hasNext;
  bool get hasPrevious;

  /// Update playback position for the active queue
  void updatePlaybackPosition(Duration position, bool isPlaying) async {
    final activeQueue = await getActiveQueue();
    if (activeQueue?.metadata == null) return;
    final metadata = activeQueue!.metadata!;
    await updateActiveQueue(
      metadata.copyWith(
        playbackPositionMs: position.inMilliseconds,
        wasPlaying: isPlaying,
      ),
    );
    await updateCachedValues();
  }

  /// Set playback mode
  void setPlaybackMode(PlaybackMode mode) async {
    final activeQueue = await getActiveQueue();
    if (activeQueue?.metadata == null) return;
    final metadata = activeQueue!.metadata!;
    if (metadata.removeAfterPlay &&
        (mode == PlaybackMode.repeatAll || mode == PlaybackMode.repeatOne)) {
      return;
    }
    state = state.copyWith(playbackMode: mode);
    savePlaybackMode();
  }

  /// Set the PlayerNotifier reference
  void setPlayerViewModel(PlayerNotifier playerNotifier) {
    // Already set via build()
  }

  /// Save playback mode to storage
  void savePlaybackMode() {
    final modeStr = state.playbackMode.toString().split('.').last;
    playbackStateStorage.saveQueueState(
      currentQueueId: state.activeQueueId,
      repeatMode: modeStr,
      shuffleEnabled: false,
    );
  }

  /// Restore playback mode from storage
  Future<void> restorePlaybackMode() async {
    try {
      final storedState = await playbackStateStorage.getQueueState();
      final modeStr = storedState['repeatMode'] as String? ?? 'sequential';
      PlaybackMode mode;
      switch (modeStr) {
        case 'sequential':
          mode = PlaybackMode.sequential;
        case 'repeatAll':
          mode = PlaybackMode.repeatAll;
        case 'repeatOne':
          mode = PlaybackMode.repeatOne;
        case 'random':
          mode = PlaybackMode.random;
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
    final activeQueue = await getActiveQueue();
    if (activeQueue?.metadata == null) return;
    final metadata = activeQueue!.metadata!;
    PlaybackMode? newMode;
    if (value &&
        (state.playbackMode == PlaybackMode.repeatAll ||
            state.playbackMode == PlaybackMode.repeatOne)) {
      newMode = PlaybackMode.sequential;
    }
    await updateActiveQueue(metadata.copyWith(removeAfterPlay: value));
    await updateCachedValues();
    if (newMode != null) {
      state = state.copyWith(playbackMode: newMode);
    }
  }

  /// Shuffle the queue (randomize order) with lock support
  Future<void> shuffleQueue() async {
    if (state.currentQueueSongs.length <= 1) return;
    final activeQueue = await getActiveQueue();
    if (activeQueue?.metadata == null) return;
    final metadata = activeQueue!.metadata!;
    final currentSong = currentSongUnit;
    final groups = await groupSongsByPlaylist();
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
    unlockedSongs.shuffle(random);
    lockedGroups.shuffle(random);
    var unlockedIndex = 0;
    var lockedGroupIndex = 0;
    while (unlockedIndex < unlockedSongs.length ||
        lockedGroupIndex < lockedGroups.length) {
      final unlockedBatch = random.nextInt(3) + 1;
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
        id: uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: entry.value.id,
        order: entry.key,
        inheritLock: true,
      );
    }).toList();
    await updateActiveQueue(
      metadata.copyWith(items: newItems, currentIndex: newIndex),
    );
    state = state.copyWith(currentQueueSongs: shuffledSongs);
    await updateCachedValues();
  }

  /// Move to the next song in the queue based on playback mode
  void next() {
    advanceToNext();
  }

  /// Move to next song and start playing it
  Future<void> playAndMoveToNext() async {
    final nextSong = await advanceToNext();
    if (nextSong != null) {
      await playerNotifier.play(nextSong);
    }
  }

  /// Advance to the next song based on playback mode
  Future<SongUnit?> advanceToNext() async {
    if (state.currentQueueSongs.isEmpty) return null;
    final activeQueue = await getActiveQueue();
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
      case PlaybackMode.repeatAll:
        newIndex = (newIndex + 1) % state.currentQueueSongs.length;
      case PlaybackMode.repeatOne:
      case PlaybackMode.random:
        if (state.currentQueueSongs.length > 1) {
          do {
            newIndex = random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
    }
    await updateActiveQueue(metadata.copyWith(currentIndex: newIndex));
    await updateCachedValues();
    return currentSongUnit;
  }

  /// Move to the previous song in the queue
  Future<void> previous() async {
    if (state.currentQueueSongs.isEmpty) return;
    final activeQueue = await getActiveQueue();
    if (activeQueue?.metadata == null) return;
    final metadata = activeQueue!.metadata!;
    var newIndex = metadata.currentIndex;
    switch (state.playbackMode) {
      case PlaybackMode.sequential:
      case PlaybackMode.repeatOne:
        if (hasPrevious) newIndex--;
      case PlaybackMode.repeatAll:
        newIndex = (newIndex - 1 + state.currentQueueSongs.length) %
            state.currentQueueSongs.length;
      case PlaybackMode.random:
        if (state.currentQueueSongs.length > 1) {
          do {
            newIndex = random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
    }
    await updateActiveQueue(metadata.copyWith(currentIndex: newIndex));
    await updateCachedValues();
  }

  /// Move to previous song and start playing it
  Future<void> playAndMoveToPrevious() async {
    if (state.currentQueueSongs.isEmpty) return;
    final activeQueue = await getActiveQueue();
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
      case PlaybackMode.repeatAll:
        newIndex = (newIndex - 1 + state.currentQueueSongs.length) %
            state.currentQueueSongs.length;
      case PlaybackMode.random:
        if (state.currentQueueSongs.length > 1) {
          do {
            newIndex = random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
    }
    await updateActiveQueue(metadata.copyWith(currentIndex: newIndex));
    await updateCachedValues();
    final previousSong = currentSongUnit;
    if (previousSong != null) {
      await playerNotifier.play(previousSong);
    }
  }

  /// Jump to a specific index in the queue
  Future<void> jumpTo(int index) async {
    if (index < 0 || index >= state.currentQueueSongs.length) return;
    final activeQueue = await getActiveQueue();
    if (activeQueue?.metadata == null) return;
    await updateActiveQueue(
      activeQueue!.metadata!.copyWith(currentIndex: index),
    );
    await updateCachedValues();
  }

  // Abstract: group songs by playlist source and lock state (defined in queue mixin)
  Future<List<SongGroup>> groupSongsByPlaylist();
}
