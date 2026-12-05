import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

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

  Future<void> addToRemoteQueue(String songUnitId) =>
      addSongsToRemoteQueue([songUnitId]);

  /// Ask the host to append [songUnitIds] to the room queue.
  ///
  /// One `QueueChange` carries the whole batch: the host applies every entry
  /// in a single handler pass, so a bulk add does not fan out one message per
  /// song.
  Future<void> addSongsToRemoteQueue(List<String> songUnitIds) async {
    if (!isGuest || songUnitIds.isEmpty) return;
    try {
      final client = ref.read(sharingClientProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      await client.send(
        QueueChange(
          queueId: tagVM.activeQueueId,
          action: QueueChangeAction.add,
          entries: [
            for (final songUnitId in songUnitIds)
              {
                // The host generates its own entry ids when it publishes the
                // resulting QueueSync; this one keeps the server's canonical
                // queue and other guests' mirrors from gaining a blank-id
                // entry in the meantime.
                'id': const Uuid().v7(),
                'songUnitId': songUnitId,
              },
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
      // Index the shared entry mirror, not the resolved song list: an entry
      // whose song has not reached the catalog yet has no SongUnit, but it
      // still occupies a queue slot (and the UI's flatIndex refers to it).
      final entries = ref.read(sharedQueueManagerProvider).state.value.entries;
      if (flatIndex < 0 || flatIndex >= entries.length) return;
      final entry = entries[flatIndex];
      await client.send(
        QueueChange(
          queueId: tagVM.activeQueueId,
          action: QueueChangeAction.remove,
          // `id` is what the server's canonical queue matches on; the host
          // applies removals by `songUnitId`. Send both so neither layer
          // diverges — and a duplicate song removes the intended occurrence.
          entries: [
            {'id': entry.id, 'songUnitId': entry.songUnitId},
          ],
          timestamp: DateTime.now().toIso8601String(),
        ),
      );
    } catch (_) {}
  }

  Future<void> reorderRemoteQueue(int oldIndex, int newIndex) async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final entries = List.of(
        ref.read(sharedQueueManagerProvider).state.value.entries,
      );
      if (oldIndex < 0 || oldIndex >= entries.length) return;
      final item = entries.removeAt(oldIndex);
      entries.insert(newIndex, item);
      await client.send(
        QueueChange(
          queueId: tagVM.activeQueueId,
          action: QueueChangeAction.reorder,
          // Entry ids keep the Rust canonical mirror in the same order; the
          // host applies the order from `songUnitId` (`reorderQueueByIds`).
          entries: entries
              .map((e) => {'id': e.id, 'songUnitId': e.songUnitId})
              .toList(),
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
