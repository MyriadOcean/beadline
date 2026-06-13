import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../data/playback_state_storage.dart';
import '../library/library_repository.dart';
import '../models/remote_song_unit.dart';
import '../models/song_unit.dart';
import '../models/tag_extensions.dart';
import '../player/platform_media_player.dart' show PlaybackStatus;
import '../player/playback_mode.dart';
import '../player/player_view_model.dart';
import '../settings/settings_repository.dart';
import '../sharing/sharing_client.dart';
import 'tag_repository.dart';
import 'tag_view_model.dart' show TagState;

mixin PlaybackControlMixin on Notifier<TagState> {
  TagRepository get tagRepository;
  LibraryRepository get libraryRepository;
  SettingsRepository get settingsRepository;
  PlaybackStateStorage get playbackStateStorage;
  SharingClient? get sharingClient;
  Uuid get uuid;
  Random get random;
  PlayerNotifier get playerNotifier;
  bool get suppressEvents;
  set suppressEvents(bool value);

  // ==========================================================================
  // Abstract declarations for members from other mixins / the notifier
  // ==========================================================================

  SongUnit? get currentSongUnit;
  bool get hasNext;
  bool get hasPrevious;
  Future<void> loadCurrentQueueSongs();

  // ---------------------------------------------------------------------------
  // Active Queue
  // ---------------------------------------------------------------------------

  Future<Tag?> getActiveQueue() async {
    return tagRepository.getCollectionTag(state.activeQueueId);
  }

  Future<void> updateActiveQueue(TagMetadata updatedMetadata) async {
    final updated = updatedMetadata.copyWith(updatedAt: DateTime.now());
    await tagRepository.updateCollectionMetadata(state.activeQueueId, updated);
  }

  Future<void> updateCachedValues() async {
    final aq = await getActiveQueue();
    if (aq?.metadata != null) {
      state = state.copyWith(
        cachedCurrentIndex: aq!.metadata!.currentIndex,
        cachedRemoveAfterPlay: aq.metadata!.removeAfterPlay,
      );
    } else {
      state = state.copyWith(
        cachedCurrentIndex: -1,
        cachedRemoveAfterPlay: false,
      );
    }
  }

  void clearError() {
    state = state.copyWith(error: null);
  }

  // ---------------------------------------------------------------------------
  // Song Unit Resolution
  // ---------------------------------------------------------------------------

  Future<SongUnit?> getSongUnitFromLocalOrRemote(String songUnitId) async {
    final localUnit = await libraryRepository.getSongUnit(songUnitId);
    if (localUnit != null) return localUnit;

    if (sharingClient != null) {
      final remoteCatalog = sharingClient!.remoteCatalog.value;
      for (final remote in remoteCatalog) {
        if (remote.id == songUnitId) {
          return _remoteSongUnitToSongUnit(remote);
        }
      }
    }

    return null;
  }

  SongUnit _remoteSongUnitToSongUnit(RemoteSongUnit remote) {
    return SongUnit(
      id: remote.id,
      metadata: remote.metadata,
      sources: remote.sources,
      preferences: remote.preferences,
      tagIds: remote.tagIds,
      libraryLocationId: 'remote:${remote.originServerUrl}',
    );
  }

  // ---------------------------------------------------------------------------
  // Initialization
  // ---------------------------------------------------------------------------

  Future<void> loadActiveQueue() async {
    await reloadActiveQueue();
  }

  Future<void> reloadActiveQueue() async {
    try {
      final queueId = await settingsRepository.getActiveQueueId();
      state = state.copyWith(activeQueueId: queueId);
      final aq = await tagRepository.getTag(queueId);
      if (aq == null) return;
      await loadCurrentQueueSongs();
      await updateCachedValues();
    } catch (e) {
      debugPrint('Failed to load active queue: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Queue Requests
  // ---------------------------------------------------------------------------

  Future<bool> requestSong(String songUnitId) async {
    try {
      state = state.copyWith(error: null);
      final songUnit =
          await getSongUnitFromLocalOrRemote(songUnitId);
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

  Future<bool> requestSongWithUnit(SongUnit songUnit) async {
    try {
      state = state.copyWith(error: null);
      final aq = await getActiveQueue();
      if (aq?.metadata == null) return false;
      final metadata = aq!.metadata!;
      final wasEmpty = state.currentQueueSongs.isEmpty;

      final newItem = TagItem(
        id: uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: songUnit.id,
        order: metadata.items.length,
        inheritLock: true,
      );

      final newIndex =
          metadata.currentIndex < 0 ? 0 : metadata.currentIndex;

      await updateActiveQueue(
        metadata.copyWith(
          items: [...metadata.items, newItem],
          currentIndex: newIndex,
        ),
      );

      await loadCurrentQueueSongs();
      await updateCachedValues();
      return wasEmpty;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> requestSongsBatch(List<SongUnit> songUnits) async {
    if (songUnits.isEmpty) return false;
    try {
      state = state.copyWith(error: null);
      final aq = await getActiveQueue();
      if (aq?.metadata == null) return false;
      final metadata = aq!.metadata!;
      final wasEmpty = state.currentQueueSongs.isEmpty;

      final newItems = <TagItem>[];
      for (var i = 0; i < songUnits.length; i++) {
        final songUnit = songUnits[i];
        newItems.add(TagItem(
          id: uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: songUnit.id,
          order: metadata.items.length + i,
          inheritLock: true,
        ));
      }

      final newIndex =
          metadata.currentIndex < 0 ? 0 : metadata.currentIndex;

      await updateActiveQueue(
        metadata.copyWith(
          items: [...metadata.items, ...newItems],
          currentIndex: newIndex,
        ),
      );

      await loadCurrentQueueSongs();
      await updateCachedValues();
      return wasEmpty;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<void> requestPrioritySong(String songUnitId) async {
    try {
      state = state.copyWith(error: null);
      final songUnit =
          await libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return;
      }

      final aq = await getActiveQueue();
      if (aq?.metadata == null) return;
      final metadata = aq!.metadata!;

      if (state.currentQueueSongs.isEmpty ||
          metadata.currentIndex < 0) {
        final newItem = TagItem(
          id: uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: songUnit.id,
          order: 0,
          inheritLock: true,
        );
        await updateActiveQueue(
          metadata.copyWith(items: [newItem], currentIndex: 0),
        );
      } else {
        final insertIndex = metadata.currentIndex + 1;
        final newItem = TagItem(
          id: uuid.v4(),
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
        await updateActiveQueue(
            metadata.copyWith(items: updatedItems));
      }

      await loadCurrentQueueSongs();
      await updateCachedValues();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> ensureQueuePopulated() async {
    if (state.currentQueueSongs.isNotEmpty) return;
    await loadCurrentQueueSongs();
    await updateCachedValues();
    if (state.currentQueueSongs.isNotEmpty) return;

    final currentSong = playerNotifier.currentSongUnit;
    if (currentSong == null) return;

    final allSongs = await libraryRepository.getAllSongUnits();
    if (allSongs.isEmpty) {
      await requestSongWithUnit(currentSong);
      return;
    }

    await requestSongsBatch(allSongs);

    final idx = state.currentQueueSongs.indexWhere(
      (s) => s.id == currentSong.id,
    );
    if (idx >= 0) {
      final aq = await getActiveQueue();
      if (aq?.metadata != null) {
        await updateActiveQueue(
          aq!.metadata!.copyWith(currentIndex: idx),
        );
        await updateCachedValues();
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Playback Mode
  // ---------------------------------------------------------------------------

  void savePlaybackMode() {
    final modeStr = state.playbackMode.toString().split('.').last;
    playbackStateStorage.saveQueueState(
      currentQueueId: state.activeQueueId,
      repeatMode: modeStr,
      shuffleEnabled: false,
    );
  }

  Future<void> restorePlaybackMode() async {
    try {
      final storedState = await playbackStateStorage.getQueueState();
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

  void setPlaybackMode(PlaybackMode mode) async {
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    if (metadata.removeAfterPlay &&
        (mode == PlaybackMode.repeatAll ||
            mode == PlaybackMode.repeatOne)) {
      return;
    }
    state = state.copyWith(playbackMode: mode);
    savePlaybackMode();
  }

  void setRemoveAfterPlay(bool value) async {
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    PlaybackMode? newMode;
    if (value &&
        (state.playbackMode == PlaybackMode.repeatAll ||
            state.playbackMode == PlaybackMode.repeatOne)) {
      newMode = PlaybackMode.sequential;
    }
    await updateActiveQueue(
        metadata.copyWith(removeAfterPlay: value));
    await updateCachedValues();
    if (newMode != null) {
      state = state.copyWith(playbackMode: newMode);
    }
  }

  // ---------------------------------------------------------------------------
  // Queue Switch & Duplicate
  // ---------------------------------------------------------------------------

  Future<void> switchQueue(
    String queueId, {
    required PlayerNotifier playerVM,
    String? roomId,
  }) async {
    try {
      if (queueId == state.activeQueueId) return;

      final targetQueue =
          await tagRepository.getCollectionTag(queueId);
      if (targetQueue == null || !targetQueue.isCollection) {
        state = state.copyWith(error: 'Queue not found');
        return;
      }

      final currentQueue = await getActiveQueue();
      if (currentQueue?.metadata != null) {
        final currentPosition = playerVM.position.inMilliseconds;
        final isPlaying = playerVM.isPlaying;
        await updateActiveQueue(
          currentQueue!.metadata!.copyWith(
            playbackPositionMs: currentPosition,
            wasPlaying: isPlaying,
          ),
        );
      }

      state = state.copyWith(activeQueueId: queueId);
      await settingsRepository.setActiveQueueId(queueId, roomId: roomId);
      await loadCurrentQueueSongs();
      await updateCachedValues();

      final targetMetadata = targetQueue.metadata;
      if (targetMetadata != null &&
          targetMetadata.currentIndex >= 0 &&
          targetMetadata.currentIndex <
              state.currentQueueSongs.length) {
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

  Future<void> duplicateQueue(String queueId) async {
    try {
      final sourceQueue =
          await tagRepository.getCollectionTag(queueId);
      if (sourceQueue == null || !sourceQueue.isCollection) {
        state = state.copyWith(error: 'Queue not found');
        return;
      }
      final metadata = sourceQueue.metadata!;
      final newTag = await tagRepository.createCollection(
        '${sourceQueue.name} (Copy)',
      );
      final newMetadata = metadata.copyWith(
        currentIndex: -1,
        playbackPositionMs: 0,
        wasPlaying: false,
      );
      final updatedTag = newTag.copyWith(metadata: newMetadata);
      await tagRepository.updateTag(updatedTag);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  // ---------------------------------------------------------------------------
  // Navigation
  // ---------------------------------------------------------------------------

  Future<SongUnit?> advanceToNext() async {
    if (state.currentQueueSongs.isEmpty) return null;
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return null;
    final metadata = aq!.metadata!;
    var newIndex = metadata.currentIndex;

    switch (state.playbackMode) {
      case PlaybackMode.sequential:
        if (hasNext) {
          newIndex++;
        } else {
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
            newIndex =
                random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
        break;
    }

    await updateActiveQueue(
        metadata.copyWith(currentIndex: newIndex));
    await updateCachedValues();
    return currentSongUnit;
  }

  Future<void> previous() async {
    if (state.currentQueueSongs.isEmpty) return;
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    var newIndex = metadata.currentIndex;

    switch (state.playbackMode) {
      case PlaybackMode.sequential:
      case PlaybackMode.repeatOne:
        if (hasPrevious) newIndex--;
        break;
      case PlaybackMode.repeatAll:
        newIndex = (newIndex - 1 + state.currentQueueSongs.length) %
            state.currentQueueSongs.length;
        break;
      case PlaybackMode.random:
        if (state.currentQueueSongs.length > 1) {
          do {
            newIndex =
                random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
        break;
    }

    await updateActiveQueue(
        metadata.copyWith(currentIndex: newIndex));
    await updateCachedValues();
  }

  Future<void> jumpTo(int index) async {
    if (index < 0 || index >= state.currentQueueSongs.length) return;
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    await updateActiveQueue(
      aq!.metadata!.copyWith(currentIndex: index),
    );
    await updateCachedValues();
  }

  Future<void> next() async {
    await advanceToNext();
  }

  void updatePlaybackPosition(
      Duration position, bool isPlaying) async {
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    await updateActiveQueue(
      metadata.copyWith(
        playbackPositionMs: position.inMilliseconds,
        wasPlaying: isPlaying,
      ),
    );
    await updateCachedValues();
  }

  Future<void> playAndMoveToNext() async {
    await ensureQueuePopulated();
    final nextSong = await advanceToNext();
    if (nextSong != null) {
      await playerNotifier.play(nextSong);
    }
  }

  Future<void> playAndMoveToPrevious() async {
    await ensureQueuePopulated();
    if (state.currentQueueSongs.isEmpty) return;

    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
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
            newIndex =
                random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
        break;
    }

    await updateActiveQueue(
        metadata.copyWith(currentIndex: newIndex));
    await updateCachedValues();

    final previousSong = currentSongUnit;
    if (previousSong != null) {
      await playerNotifier.play(previousSong);
    }
  }

  // ---------------------------------------------------------------------------
  // PlayerViewModel
  // ---------------------------------------------------------------------------

  void setPlayerViewModel(PlayerNotifier pvm) {
    // Already set via build()
  }
}
