import 'dart:io';

import 'package:beadline/models/sharing_protocol.dart';
import 'package:beadline/room/room_extensions.dart';
import 'package:beadline/sharing/shared_queue_manager.dart';
import 'package:beadline/src/rust/api/database_api.dart' as rust_db;
import 'package:beadline/src/rust/api/sharing_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../test_helpers/rust_bridge_init.dart';

void main() {
  late Directory rustStateDir;
  late int dbCounter;

  setUpAll(() async {
    await initRustBridgeForTests();
    // Fresh Rust-side SQLite state for this test file; the queue manager reads
    // the Rust queue on construction via _syncState.
    rustStateDir = await Directory.systemTemp.createTemp(
      'shared_queue_mgr_rust_',
    );
    dbCounter = 0;
  });

  tearDownAll(() async {
    await rustStateDir.delete(recursive: true);
  });

  group('SharedQueueState', () {
    test('default state has empty entries and empty timestamp', () {
      const state = SharedQueueState(entries: [], lastTimestamp: '');
      expect(state.entries, isEmpty);
      expect(state.lastTimestamp, isEmpty);
    });

    test('copyWith replaces fields', () {
      const state = SharedQueueState(entries: [], lastTimestamp: '');
      final entry = SharedQueueEntry(
        id: 'e1',
        songUnitId: 'su-1',
        addedByUserId: 'user-1',
        addedByDeviceName: 'Phone',
        addedAt: '2024-01-01T00:00:00.000Z',
        order: 0,
      );
      final updated = state.copyWith(
        entries: [entry],
        lastTimestamp: '2024-01-01T00:00:00Z',
      );
      expect(updated.entries, hasLength(1));
      expect(updated.lastTimestamp, '2024-01-01T00:00:00Z');
    });

    test('content equality compares entries and timestamp', () {
      final entry = SharedQueueEntry(
        id: 'e1',
        songUnitId: 'su-1',
        addedByUserId: 'user-1',
        addedByDeviceName: 'Phone',
        addedAt: '2024-01-01T00:00:00.000Z',
        order: 0,
      );
      final a = SharedQueueState(entries: [entry], lastTimestamp: 'ts1');
      final b = SharedQueueState(entries: [entry], lastTimestamp: 'ts1');
      // The FRB-generated operator==/hashCode of SharedQueueState compare the
      // backing list by identity (generated file — not editable), so content
      // equality is asserted per field: `equals` deep-compares iterables and
      // SharedQueueEntry has generated value equality over its primitives.
      expect(a.entries, equals(b.entries));
      expect(a.entries.single, equals(b.entries.single));
      expect(a.lastTimestamp, equals(b.lastTimestamp));
      expect(
        SharedQueueState(entries: const [], lastTimestamp: 'x'),
        isNot(equals(SharedQueueState(entries: const [], lastTimestamp: 'y'))),
      );
    });
  });

  group('SharedQueueManager', () {
    late SharedQueueManager manager;

    setUp(() async {
      // Fresh Rust database per test: addToQueue/remove/reorder are FFI-backed
      // and would otherwise leak queue state across tests.
      dbCounter++;
      await rust_db.initDatabase(
        dbPath: p.join(rustStateDir.path, 'test_$dbCounter.sqlite'),
      );
      manager = SharedQueueManager();
    });

    tearDown(() {
      manager.dispose();
    });

    // -----------------------------------------------------------------------
    // addToQueue
    // -----------------------------------------------------------------------
    group('addToQueue', () {
      test('adds entry with correct attribution', () async {
        await manager.addToQueue('su-1', 'user-1');

        final entries = manager.state.value.entries;
        expect(entries, hasLength(1));
        expect(entries.first.songUnitId, 'su-1');
        expect(entries.first.addedByUserId, 'user-1');
        // Local adds no longer carry a device name at the Dart API level.
        expect(entries.first.addedByDeviceName, '');
        expect(entries.first.order, 0);
        expect(entries.first.id, isNotEmpty);
      });

      test('assigns incrementing order numbers', () async {
        await manager.addToQueue('su-1', 'user-1');
        await manager.addToQueue('su-2', 'user-2');
        await manager.addToQueue('su-3', 'user-1');

        final entries = manager.state.value.entries;
        expect(entries, hasLength(3));
        expect(entries[0].order, 0);
        expect(entries[1].order, 1);
        expect(entries[2].order, 2);
      });

      test('generates unique IDs for each entry', () async {
        await manager.addToQueue('su-1', 'user-1');
        await manager.addToQueue('su-1', 'user-1');

        final entries = manager.state.value.entries;
        expect(entries, hasLength(2));
        expect(entries[0].id, isNot(equals(entries[1].id)));
      });

      test('sets addedAt to a recent UTC time', () async {
        final before = DateTime.now().toUtc();
        await manager.addToQueue('su-1', 'user-1');
        final after = DateTime.now().toUtc();

        final addedAt = DateTime.parse(
          manager.state.value.entries.first.addedAt,
        );
        expect(addedAt.isUtc, isTrue);
        expect(
          addedAt.isAfter(before.subtract(const Duration(seconds: 1))),
          isTrue,
        );
        expect(addedAt.isBefore(after.add(const Duration(seconds: 1))), isTrue);
      });
    });

    // -----------------------------------------------------------------------
    // removeFromQueue
    // -----------------------------------------------------------------------
    group('removeFromQueue', () {
      test('removes entry by ID', () async {
        await manager.addToQueue('su-1', 'user-1');
        await manager.addToQueue('su-2', 'user-2');

        final entryId = manager.state.value.entries.first.id;
        await manager.removeFromQueue(entryId);

        final entries = manager.state.value.entries;
        expect(entries, hasLength(1));
        expect(entries.first.songUnitId, 'su-2');
      });

      test('no-op when entry ID not found', () async {
        await manager.addToQueue('su-1', 'user-1');
        await manager.removeFromQueue('nonexistent-id');

        expect(manager.state.value.entries, hasLength(1));
      });

      test('removes from empty queue without error', () async {
        await manager.removeFromQueue('any-id');
        expect(manager.state.value.entries, isEmpty);
      });
    });

    // -----------------------------------------------------------------------
    // reorder
    // -----------------------------------------------------------------------
    group('reorder', () {
      test('reorders entries to match given ID order', () async {
        await manager.addToQueue('su-1', 'user-1');
        await manager.addToQueue('su-2', 'user-2');
        await manager.addToQueue('su-3', 'user-3');

        final entries = manager.state.value.entries;
        final reversedIds = entries.reversed.map((e) => e.id).toList();

        await manager.reorder(reversedIds);

        final reordered = manager.state.value.entries;
        expect(reordered, hasLength(3));
        expect(reordered[0].songUnitId, 'su-3');
        expect(reordered[1].songUnitId, 'su-2');
        expect(reordered[2].songUnitId, 'su-1');
      });

      test('reassigns order numbers sequentially from 0', () async {
        await manager.addToQueue('su-1', 'user-1');
        await manager.addToQueue('su-2', 'user-2');

        final entries = manager.state.value.entries;
        await manager.reorder([entries[1].id, entries[0].id]);

        final reordered = manager.state.value.entries;
        expect(reordered[0].order, 0);
        expect(reordered[1].order, 1);
      });

      test('drops entries not in the ID list', () async {
        await manager.addToQueue('su-1', 'user-1');
        await manager.addToQueue('su-2', 'user-2');
        await manager.addToQueue('su-3', 'user-3');

        final entries = manager.state.value.entries;
        await manager.reorder([entries[0].id, entries[2].id]);

        final reordered = manager.state.value.entries;
        expect(reordered, hasLength(2));
        expect(reordered[0].songUnitId, 'su-1');
        expect(reordered[1].songUnitId, 'su-3');
      });

      test('ignores unknown IDs in the list', () async {
        await manager.addToQueue('su-1', 'user-1');

        final entries = manager.state.value.entries;
        await manager.reorder(['unknown-id', entries[0].id]);

        final reordered = manager.state.value.entries;
        expect(reordered, hasLength(1));
        expect(reordered[0].songUnitId, 'su-1');
      });

      test('empty ID list clears the queue', () async {
        await manager.addToQueue('su-1', 'user-1');
        await manager.reorder([]);

        expect(manager.state.value.entries, isEmpty);
      });
    });

    // -----------------------------------------------------------------------
    // applyRemoteChange —add
    // -----------------------------------------------------------------------
    group('applyRemoteChange - add', () {
      test('adds entries from remote change', () {
        const change = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.add,
          entries: [
            {
              'id': 'remote-e1',
              'songUnitId': 'su-remote-1',
              'addedByUserId': 'remote-user',
              'addedByDeviceName': 'RemoteDevice',
              'addedAt': '2024-06-01T12:00:00.000Z',
              'order': 0,
            },
          ],
          timestamp: '2024-06-01T12:00:00Z',
        );

        manager.applyRemoteChange(change);

        final entries = manager.state.value.entries;
        expect(entries, hasLength(1));
        expect(entries.first.id, 'remote-e1');
        expect(entries.first.songUnitId, 'su-remote-1');
        expect(entries.first.addedByUserId, 'remote-user');
        expect(manager.state.value.lastTimestamp, '2024-06-01T12:00:00Z');
      });

      test('appends to existing entries', () async {
        await manager.addToQueue('su-1', 'user-1');

        const change = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.add,
          entries: [
            {
              'id': 'remote-e1',
              'songUnitId': 'su-remote-1',
              'addedByUserId': 'remote-user',
              'addedByDeviceName': 'RemoteDevice',
              'addedAt': '2024-06-01T12:00:00.000Z',
              'order': 1,
            },
          ],
          timestamp: '2024-06-01T12:00:00Z',
        );

        manager.applyRemoteChange(change);

        expect(manager.state.value.entries, hasLength(2));
      });

      test('re-applying the same add payload is idempotent', () {
        const change = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.add,
          entries: [
            {
              'id': 'remote-e1',
              'songUnitId': 'su-remote-1',
              'addedByUserId': 'remote-user',
              'addedByDeviceName': 'RemoteDevice',
              'addedAt': '2024-06-01T12:00:00.000Z',
              'order': 0,
            },
            {
              'id': 'remote-e2',
              'songUnitId': 'su-remote-2',
              'addedByUserId': 'remote-user',
              'addedByDeviceName': 'RemoteDevice',
              'addedAt': '2024-06-01T12:00:00.000Z',
              'order': 1,
            },
          ],
          timestamp: '2024-06-01T12:00:00Z',
        );

        manager.applyRemoteChange(change);
        manager.applyRemoteChange(change);

        final entries = manager.state.value.entries;
        expect(entries, hasLength(2));
        expect(entries.map((e) => e.id), ['remote-e1', 'remote-e2']);
        expect(manager.state.value.lastTimestamp, '2024-06-01T12:00:00Z');
      });

      test('duplicate IDs inside one add payload are collapsed', () {
        const change = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.add,
          entries: [
            {
              'id': 'remote-e1',
              'songUnitId': 'old',
              'addedByUserId': 'remote-user',
              'addedByDeviceName': 'RemoteDevice',
              'addedAt': '2024-06-01T12:00:00.000Z',
              'order': 0,
            },
            {
              'id': 'remote-e1',
              'songUnitId': 'new',
              'addedByUserId': 'remote-user',
              'addedByDeviceName': 'RemoteDevice',
              'addedAt': '2024-06-01T12:00:00.000Z',
              'order': 1,
            },
          ],
          timestamp: '2024-06-01T12:00:00Z',
        );

        manager.applyRemoteChange(change);

        final entries = manager.state.value.entries;
        expect(entries, hasLength(1));
        expect(entries.single.id, 'remote-e1');
        // Last write wins per entry.
        expect(entries.single.songUnitId, 'new');
      });
    });

    // -----------------------------------------------------------------------
    // applyRemoteChange —remove
    // -----------------------------------------------------------------------
    group('applyRemoteChange - remove', () {
      test('removes entries by ID from remote change', () async {
        await manager.addToQueue('su-1', 'user-1');
        await manager.addToQueue('su-2', 'user-2');

        final entryId = manager.state.value.entries.first.id;

        final change = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.remove,
          entries: [
            {'id': entryId},
          ],
          timestamp: '2024-06-01T12:00:00Z',
        );

        manager.applyRemoteChange(change);

        final entries = manager.state.value.entries;
        expect(entries, hasLength(1));
        expect(entries.first.songUnitId, 'su-2');
      });

      test('no-op for unknown entry IDs', () async {
        await manager.addToQueue('su-1', 'user-1');

        const change = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.remove,
          entries: [
            {'id': 'nonexistent'},
          ],
          timestamp: '2024-06-01T12:00:00Z',
        );

        manager.applyRemoteChange(change);

        expect(manager.state.value.entries, hasLength(1));
      });
    });

    // -----------------------------------------------------------------------
    // applyRemoteChange —reorder
    // -----------------------------------------------------------------------
    group('applyRemoteChange - reorder', () {
      test('reorders entries based on remote change', () async {
        await manager.addToQueue('su-1', 'user-1');
        await manager.addToQueue('su-2', 'user-2');

        final entries = manager.state.value.entries;
        final change = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.reorder,
          entries: [
            {'id': entries[1].id},
            {'id': entries[0].id},
          ],
          timestamp: '2024-06-01T12:00:00Z',
        );

        manager.applyRemoteChange(change);

        final reordered = manager.state.value.entries;
        expect(reordered, hasLength(2));
        expect(reordered[0].songUnitId, 'su-2');
        expect(reordered[1].songUnitId, 'su-1');
        expect(reordered[0].order, 0);
        expect(reordered[1].order, 1);
      });
    });

    // -----------------------------------------------------------------------
    // Last-write-wins conflict resolution
    // -----------------------------------------------------------------------
    group('last-write-wins conflict resolution', () {
      test('applies change with newer timestamp', () {
        const older = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.add,
          entries: [
            {
              'id': 'e1',
              'songUnitId': 'su-1',
              'addedByUserId': 'user-1',
              'addedByDeviceName': 'Device1',
              'addedAt': '2024-06-01T12:00:00.000Z',
              'order': 0,
            },
          ],
          timestamp: '2024-06-01T12:00:00Z',
        );

        const newer = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.add,
          entries: [
            {
              'id': 'e2',
              'songUnitId': 'su-2',
              'addedByUserId': 'user-2',
              'addedByDeviceName': 'Device2',
              'addedAt': '2024-06-01T13:00:00.000Z',
              'order': 1,
            },
          ],
          timestamp: '2024-06-01T13:00:00Z',
        );

        manager.applyRemoteChange(older);
        manager.applyRemoteChange(newer);

        expect(manager.state.value.entries, hasLength(2));
        expect(manager.state.value.lastTimestamp, '2024-06-01T13:00:00Z');
      });

      test('ignores change with older timestamp', () {
        const newer = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.add,
          entries: [
            {
              'id': 'e1',
              'songUnitId': 'su-1',
              'addedByUserId': 'user-1',
              'addedByDeviceName': 'Device1',
              'addedAt': '2024-06-01T13:00:00.000Z',
              'order': 0,
            },
          ],
          timestamp: '2024-06-01T13:00:00Z',
        );

        const older = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.add,
          entries: [
            {
              'id': 'e2',
              'songUnitId': 'su-2',
              'addedByUserId': 'user-2',
              'addedByDeviceName': 'Device2',
              'addedAt': '2024-06-01T12:00:00.000Z',
              'order': 1,
            },
          ],
          timestamp: '2024-06-01T12:00:00Z',
        );

        manager.applyRemoteChange(newer);
        manager.applyRemoteChange(older);

        // The older change should be ignored
        expect(manager.state.value.entries, hasLength(1));
        expect(manager.state.value.entries.first.songUnitId, 'su-1');
        expect(manager.state.value.lastTimestamp, '2024-06-01T13:00:00Z');
      });

      test('applies change with equal timestamp', () {
        const first = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.add,
          entries: [
            {
              'id': 'e1',
              'songUnitId': 'su-1',
              'addedByUserId': 'user-1',
              'addedByDeviceName': 'Device1',
              'addedAt': '2024-06-01T12:00:00.000Z',
              'order': 0,
            },
          ],
          timestamp: '2024-06-01T12:00:00Z',
        );

        const second = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.add,
          entries: [
            {
              'id': 'e2',
              'songUnitId': 'su-2',
              'addedByUserId': 'user-2',
              'addedByDeviceName': 'Device2',
              'addedAt': '2024-06-01T12:00:00.000Z',
              'order': 1,
            },
          ],
          timestamp: '2024-06-01T12:00:00Z',
        );

        manager.applyRemoteChange(first);
        manager.applyRemoteChange(second);

        // Equal timestamps should both be applied
        expect(manager.state.value.entries, hasLength(2));
      });

      test('first change always applies when lastTimestamp is empty', () {
        const change = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.add,
          entries: [
            {
              'id': 'e1',
              'songUnitId': 'su-1',
              'addedByUserId': 'user-1',
              'addedByDeviceName': 'Device1',
              'addedAt': '2024-06-01T12:00:00.000Z',
              'order': 0,
            },
          ],
          timestamp: '2024-06-01T12:00:00Z',
        );

        manager.applyRemoteChange(change);

        expect(manager.state.value.entries, hasLength(1));
        expect(manager.state.value.lastTimestamp, '2024-06-01T12:00:00Z');
      });
    });

    // -----------------------------------------------------------------------
    // ValueNotifier reactivity
    // -----------------------------------------------------------------------
    group('state notifications', () {
      test('notifies listeners on addToQueue', () async {
        var notified = false;
        manager.state.addListener(() => notified = true);

        await manager.addToQueue('su-1', 'user-1');

        expect(notified, isTrue);
      });

      test('notifies listeners on removeFromQueue', () async {
        await manager.addToQueue('su-1', 'user-1');
        final entryId = manager.state.value.entries.first.id;

        var notified = false;
        manager.state.addListener(() => notified = true);

        await manager.removeFromQueue(entryId);

        expect(notified, isTrue);
      });

      test('notifies listeners on applyRemoteChange', () {
        var notified = false;
        manager.state.addListener(() => notified = true);

        const change = QueueChange(
          queueId: 'q1',
          action: QueueChangeAction.add,
          entries: [
            {
              'id': 'e1',
              'songUnitId': 'su-1',
              'addedByUserId': 'user-1',
              'addedByDeviceName': 'Device1',
              'addedAt': '2024-06-01T12:00:00.000Z',
              'order': 0,
            },
          ],
          timestamp: '2024-06-01T12:00:00Z',
        );

        manager.applyRemoteChange(change);

        expect(notified, isTrue);
      });
    });
  });
}
