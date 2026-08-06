import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../models/sharing_protocol.dart';
import '../models/song_unit.dart';
import '../tags/tag_view_model.dart';
import 'room_view_model.dart';

/// Mixin for remote queue and playback operations (guest side).
/// Extracted from RoomNotifier to reduce its size.
mixin RoomRemoteOpsMixin on Notifier<RoomState> {
  bool get isGuest;

  // --- Remote queue operations ---

  Future<void> addToRemoteQueue(String songUnitId) async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      await client.send(
        QueueChange(
          queueId: tagVM.activeQueueId,
          action: QueueChangeAction.add,
          entries: [
            {'songUnitId': songUnitId},
          ],
          timestamp: DateTime.now().toIso8601String(),
        ),
      );
    } catch (_) {}
  }

  Future<void> removeFromRemoteQueue(int flatIndex) async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final songs = tagVM.queueSongUnits;
      if (flatIndex < 0 || flatIndex >= songs.length) return;
      final songId = songs[flatIndex].id;
      await client.send(
        QueueChange(
          queueId: tagVM.activeQueueId,
          action: QueueChangeAction.remove,
          entries: [
            {'songUnitId': songId},
          ],
          timestamp: DateTime.now().toIso8601String(),
        ),
      );
    } catch (_) {}
  }

  Future<void> reorderRemoteQueue(List<String> orderedIds) async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      await client.send(
        QueueChange(
          queueId: tagVM.activeQueueId,
          action: QueueChangeAction.reorder,
          entries: orderedIds.map((id) => {'songUnitId': id}).toList(),
          timestamp: DateTime.now().toIso8601String(),
        ),
      );
    } catch (_) {}
  }

  Future<void> switchRemoteQueue(String queueId) async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      await client.send(
        QueueChange(
          queueId: queueId,
          action: QueueChangeAction.switchQueue,
          entries: [
            {'queueId': queueId},
          ],
          timestamp: DateTime.now().toIso8601String(),
        ),
      );
    } catch (_) {}
  }

  /// Ask the host to shuffle the room's active queue.
  Future<void> shuffleRemoteQueue() async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      await client.send(
        QueueChange(
          queueId: tagVM.activeQueueId,
          action: QueueChangeAction.shuffle,
          entries: const <Map<String, dynamic>>[],
          timestamp: DateTime.now().toIso8601String(),
        ),
      );
    } catch (_) {}
  }

  /// Ask the host to clear the room's active queue.
  Future<void> clearRemoteQueue() async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      await client.send(
        QueueChange(
          queueId: tagVM.activeQueueId,
          action: QueueChangeAction.clear,
          entries: const <Map<String, dynamic>>[],
          timestamp: DateTime.now().toIso8601String(),
        ),
      );
    } catch (_) {}
  }

  /// Ask the host to deduplicate the room's active queue.
  Future<void> deduplicateRemoteQueue() async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      await client.send(
        QueueChange(
          queueId: tagVM.activeQueueId,
          action: QueueChangeAction.deduplicate,
          entries: const <Map<String, dynamic>>[],
          timestamp: DateTime.now().toIso8601String(),
        ),
      );
    } catch (_) {}
  }

  /// Ask the host to toggle remove-after-play for the room's active queue.
  Future<void> toggleRemoveAfterPlayRemote() async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      await client.send(
        QueueChange(
          queueId: tagVM.activeQueueId,
          action: QueueChangeAction.toggleRemoveAfterPlay,
          entries: const <Map<String, dynamic>>[],
          timestamp: DateTime.now().toIso8601String(),
        ),
      );
    } catch (_) {}
  }

  Future<void> jumpToRemote(int index) async {
    if (!isGuest) return;
  }

  // --- Remote playback operations ---

  Future<void> playRemote(SongUnit songUnit) async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      await client.send(
        PlaybackAction(
          action: PlaybackActionType.play,
          songUnitId: songUnit.id,
        ),
      );
    } catch (_) {}
  }

  Future<void> stopRemote() async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      await client.send(PlaybackAction(action: PlaybackActionType.pause));
    } catch (_) {}
  }

  Future<void> togglePlayPauseRemote() async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      final action = state.remoteIsPlaying
          ? PlaybackActionType.pause
          : PlaybackActionType.play;
      await client.send(PlaybackAction(action: action));
    } catch (_) {}
  }

  Future<void> seekRemote(Duration position) async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      await client.send(
        PlaybackAction(
          action: PlaybackActionType.seek,
          positionMs: position.inMilliseconds,
        ),
      );
    } catch (_) {}
  }

  Future<void> skipNextRemote() async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      await client.send(PlaybackAction(action: PlaybackActionType.next));
    } catch (_) {}
  }

  Future<void> skipPreviousRemote() async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      await client.send(PlaybackAction(action: PlaybackActionType.previous));
    } catch (_) {}
  }
}
