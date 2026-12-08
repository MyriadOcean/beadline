import 'dart:io';

import 'package:beadline/models/shared_queue_entry.dart';
import 'package:beadline/models/sharing_protocol.dart';
import 'package:beadline/sharing/shared_queue_manager.dart';
import 'package:beadline/src/rust/api/database_api.dart' as rust_db;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../test_helpers/generator.dart';
import '../test_helpers/rust_bridge_init.dart';

/// Property 10: Last-write-wins conflict resolution.
///
/// For any two queue modification messages with different server-assigned
/// timestamps, applying them in any order should produce the same final queue
/// state corresponding to the later timestamp.
///
/// Validates: Requirements 5.4
void main() {
  late Directory rustStateDir;
  late int dbCounter;

  setUpAll(() async {
    await initRustBridgeForTests();
    rustStateDir =
        await Directory.systemTemp.createTemp('shared_queue_prop_rust_');
    dbCounter = 0;
  });

  tearDownAll(() async {
    await rustStateDir.delete(recursive: true);
  });

  group('SharedQueueManager', () {
    setUp(() async {
      // addToQueue is FFI-backed; a fresh Rust database keeps the queue empty
      // at the start of every iteration/test.
      dbCounter++;
      await rust_db.initDatabase(
        dbPath: p.join(rustStateDir.path, 'test_$dbCounter.sqlite'),
      );
    });

    // ---- Generators ----

    Generator<String> arbEntryId() =>
        Generator.string(minLength: 8, maxLength: 36);

    Generator<String> arbSongUnitId() =>
        Generator.string(minLength: 8, maxLength: 36);

    Generator<String> arbUserId() =>
        Generator.string(minLength: 3);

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
            queueId: 'q1',
            entries: input.entries.map((e) => e.toJson()).toList(),
            timestamp: input.earlierTs,
          );

          final laterChange = QueueChange(
            action: QueueChangeAction.add,
            queueId: 'q1',
            entries: input.entries.map((e) => e.toJson()).toList(),
            timestamp: input.laterTs,
          );

          // Apply earlier then later
          final manager1 = SharedQueueManager();
          manager1.applyRemoteChange(earlierChange);
          manager1.applyRemoteChange(laterChange);

          // Apply later only (earlier should be ignored if applied second due to timestamp)
          final manager2 = SharedQueueManager();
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

    test('Feature: library-sharing, Property 11: Queue entry attribution', () async {
      await checkAsync(
        Generator.combine3(
          arbUserId(),
          arbSongUnitId(),
          Generator.string(minLength: 3),
          (userId, songId, deviceName) => (userId: userId, songId: songId, deviceName: deviceName),
        ),
        (input) async {
          final manager = SharedQueueManager();

          await manager.addToQueue(input.songId, input.userId);

          final entries = manager.state.value.entries;
          expect(entries.length, 1);
          expect(entries[0].songUnitId, input.songId);
          expect(entries[0].addedByUserId, input.userId);
          // Device attribution is no longer a constructor parameter; local
          // adds are recorded without a device name (see SharedQueueManager).
          expect(entries[0].addedByDeviceName, '');
        },
        iterations: 100,
      );
    });

    // ---- Property 10b: Remove then apply remote change ----

    test('Feature: library-sharing, Property 10b: Remove respects last-write-wins', () async {
      await checkAsync(
        Generator.combine2(
          arbTimestamp(0),
          arbTimestamp(1),
          (earlierTs, laterTs) => (earlierTs: earlierTs, laterTs: laterTs),
        ),
        (input) async {
          final manager = SharedQueueManager();
          await manager.addToQueue('song-1', 'user-1');
          final entryId = manager.state.value.entries[0].id;

          final removeChange = QueueChange(
            action: QueueChangeAction.remove,
            queueId: 'q1',
            entries: [{'id': entryId}],
            timestamp: input.earlierTs,
          );

          final addChange = QueueChange(
            action: QueueChangeAction.add,
            queueId: 'q1',
            entries: [SharedQueueEntry(
              id: entryId, songUnitId: 'song-1', addedByUserId: 'user-1',
              addedByDeviceName: 'test', addedAt: DateTime.now().toUtc(), order: 0,
            ).toJson()],
            timestamp: input.laterTs,
          );

          // Apply remove (older) then add (newer) entry should remain
          manager.applyRemoteChange(removeChange);
          manager.applyRemoteChange(addChange);
          expect(manager.state.value.entries.length, 1);

          // Fresh manager: apply add (newer) then remove (older) entry should
          // remain. Each manager generates its own entry IDs, so this phase
          // uses changes built from manager2's ID (a change carrying another
          // manager's ID is a distinct queue entry, not a duplicate).
          final manager2 = SharedQueueManager();
          await manager2.addToQueue('song-1', 'user-1');
          final entryId2 = manager2.state.value.entries[0].id;
          final addChange2 = QueueChange(
            action: QueueChangeAction.add,
            queueId: 'q1',
            entries: [SharedQueueEntry(
              id: entryId2, songUnitId: 'song-1', addedByUserId: 'user-1',
              addedByDeviceName: 'test', addedAt: DateTime.now().toUtc(), order: 0,
            ).toJson()],
            timestamp: input.laterTs,
          );
          final removeChange2 = QueueChange(
            action: QueueChangeAction.remove,
            queueId: 'q1',
            entries: [{'id': entryId2}],
            timestamp: input.earlierTs,
          );
          manager2.applyRemoteChange(addChange2);
          manager2.applyRemoteChange(removeChange2); // older, should be ignored
          expect(manager2.state.value.entries.length, 1);
        },
        iterations: 50,
      );
    });
  });
}
