import 'package:beadline/models/shared_queue_entry.dart';
import 'package:beadline/models/sharing_protocol.dart';
import 'package:beadline/services/shared_queue_manager.dart';
import 'package:fast_check/fast_check.dart';
import 'package:flutter_test/flutter_test.dart';

/// Property 10: Last-write-wins conflict resolution.
///
/// For any two queue modification messages with different server-assigned
/// timestamps, applying them in any order should produce the same final queue
/// state corresponding to the later timestamp.
///
/// Validates: Requirements 5.4
void main() {
  group('SharedQueueManager', () {
    // ---- Generators ----

    Generator<String> arbEntryId() =>
        Generator.string(minLength: 8, maxLength: 36, charType: CharType.alphanumeric);

    Generator<String> arbSongUnitId() =>
        Generator.string(minLength: 8, maxLength: 36, charType: CharType.alphanumeric);

    Generator<String> arbUserId() =>
        Generator.string(minLength: 3, maxLength: 20, charType: CharType.alphanumeric);

    Generator<String> arbDeviceName() =>
        Generator.string(minLength: 3, maxLength: 20, charType: CharType.alphanumeric);

    // Generate an ISO 8601 timestamp with sequential ordering
    Generator<String> arbTimestamp(int ordinal) {
      final base = 1600000000000000 + ordinal * 1000000; // microseconds
      return Generator.value(DateTime.fromMicrosecondsSinceEpoch(base).toUtc().toIso8601String());
    }

    Generator<SharedQueueEntry> arbQueueEntry() => Generator.combine3(
          arbEntryId(),
          arbSongUnitId(),
          arbUserId(),
          (id, songId, userId) => SharedQueueEntry(
            id: id,
            songUnitId: songId,
            addedByUserId: userId,
            addedByDeviceName: 'test-device',
            addedAt: DateTime.now().toUtc(),
            order: 0,
          ),
        );

    // ---- Property 10: Last-write-wins ----

    test('Feature: library-sharing, Property 10: Last-write-wins conflict resolution', () {
      check(
        Generator.combine3(
          arbTimestamp(0),
          arbTimestamp(1),
          Generator.list(arbQueueEntry(), minLength: 1, maxLength: 5),
          (earlierTs, laterTs, entries) => (earlierTs: earlierTs, laterTs: laterTs, entries: entries),
        ),
        (input) {
          final earlierChange = QueueChange(
            action: QueueChangeAction.add,
            entries: input.entries.map((e) => e.toJson()).toList(),
            timestamp: input.earlierTs,
          );

          final laterChange = QueueChange(
            action: QueueChangeAction.add,
            entries: input.entries.map((e) => e.toJson()).toList(),
            timestamp: input.laterTs,
          );

          // Apply earlier then later
          final manager1 = SharedQueueManager(deviceName: 'test');
          manager1.applyRemoteChange(earlierChange);
          manager1.applyRemoteChange(laterChange);

          // Apply later only (earlier should be ignored if applied second due to timestamp)
          final manager2 = SharedQueueManager(deviceName: 'test');
          manager2.applyRemoteChange(laterChange);
          manager2.applyRemoteChange(earlierChange); // should be ignored (older timestamp)

          // Both managers should end up with entries from the later timestamp
          expect(
            manager1.state.value.entries.length,
            manager2.state.value.entries.length,
          );
          expect(manager1.state.value.lastTimestamp, input.laterTs);
          expect(manager2.state.value.lastTimestamp, input.laterTs);
        },
        iterations: 100,
      );
    });

    // ---- Property 11: Queue entry attribution ----

    test('Feature: library-sharing, Property 11: Queue entry attribution', () {
      check(
        Generator.combine3(
          arbUserId(),
          arbSongUnitId(),
          Generator.string(minLength: 3, maxLength: 20, charType: CharType.alphanumeric),
          (userId, songId, deviceName) => (userId: userId, songId: songId, deviceName: deviceName),
        ),
        (input) async {
          final manager = SharedQueueManager(
            deviceName: input.deviceName,
          );

          await manager.addToQueue(input.songId, input.userId);

          final entries = manager.state.value.entries;
          expect(entries.length, 1);
          expect(entries[0].songUnitId, input.songId);
          expect(entries[0].addedByUserId, input.userId);
          expect(entries[0].addedByDeviceName, input.deviceName);
        },
        iterations: 100,
      );
    });

    // ---- Property 10b: Remove then apply remote change ----

    test('Feature: library-sharing, Property 10b: Remove respects last-write-wins', () {
      check(
        Generator.combine2(
          arbTimestamp(0),
          arbTimestamp(1),
          (earlierTs, laterTs) => (earlierTs: earlierTs, laterTs: laterTs),
        ),
        (input) async {
          final manager = SharedQueueManager(deviceName: 'test');
          await manager.addToQueue('song-1', 'user-1');
          final entryId = manager.state.value.entries[0].id;

          final removeChange = QueueChange(
            action: QueueChangeAction.remove,
            entries: [{'id': entryId}],
            timestamp: input.earlierTs,
          );

          final addChange = QueueChange(
            action: QueueChangeAction.add,
            entries: [SharedQueueEntry(
              id: entryId, songUnitId: 'song-1', addedByUserId: 'user-1',
              addedByDeviceName: 'test', addedAt: DateTime.now().toUtc(), order: 0,
            ).toJson()],
            timestamp: input.laterTs,
          );

          // Apply remove (older) then add (newer) — entry should remain
          manager.applyRemoteChange(removeChange);
          manager.applyRemoteChange(addChange);
          expect(manager.state.value.entries.length, 1);

          // Fresh manager: apply add (newer) then remove (older) — entry should remain
          final manager2 = SharedQueueManager(deviceName: 'test');
          await manager2.addToQueue('song-1', 'user-1');
          manager2.applyRemoteChange(addChange);
          manager2.applyRemoteChange(removeChange); // older, should be ignored
          expect(manager2.state.value.entries.length, 1);
        },
        iterations: 50,
      );
    });
  });
}
