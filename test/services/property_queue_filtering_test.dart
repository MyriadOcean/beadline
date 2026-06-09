/// Task 4.5: Property test for queue filtering by permissions
///
/// **Feature: library-sharing, Property 7: Queue filtering by permissions**
/// **Validates: Requirements 3.4**
library;

import 'dart:io';
import 'dart:math';

import 'package:beadline/data/settings_storage.dart';
import 'package:beadline/models/app_settings.dart';
import 'package:beadline/models/sharing_permissions.dart';
import 'package:beadline/models/tag.dart';
import 'package:beadline/services/sharing_settings_manager.dart';
import 'package:flutter_test/flutter_test.dart';

/// Stub [SettingsStorage] that uses a temporary directory for persistence.
class _TestSettingsStorage extends SettingsStorage {
  _TestSettingsStorage(this._directory);

  final Directory _directory;

  @override
  Future<AppSettings> loadSettings() async => AppSettings.defaults();

  @override
  Future<void> saveSettings(AppSettings settings) async {}

  @override
  Future<String> getSettingsDirectoryPath() async => _directory.path;
}

/// Generator helpers for queue filtering property tests.
class _QueueGenerators {
  static final Random _random = Random();

  static const _idChars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

  /// Generate a random string of length 1–12.
  static String _randomString({int maxLength = 12}) {
    final length = 1 + _random.nextInt(maxLength);
    return String.fromCharCodes(
      Iterable.generate(
        length,
        (_) => _idChars.codeUnitAt(_random.nextInt(_idChars.length)),
      ),
    );
  }

  /// Generate a list of unique random queue tag IDs.
  static List<String> randomQueueIds(int count) {
    final ids = <String>{};
    while (ids.length < count) {
      ids.add('queue_${_randomString(maxLength: 8)}');
    }
    return ids.toList();
  }

  /// Generate a random permission map for the given queue IDs.
  /// Each queue ID is randomly mapped to true or false.
  /// Some IDs may be omitted from the map to test the "not present" case.
  static Map<String, bool> randomPermissionMap(List<String> queueIds) {
    final map = <String, bool>{};
    for (final id in queueIds) {
      // 70% chance to include in map, 30% chance to omit
      if (_random.nextDouble() < 0.7) {
        map[id] = _random.nextBool();
      }
    }
    return map;
  }

  /// Create a minimal [Tag] with the given id.
  static Tag createQueueTag({required String id}) {
    return Tag(
      id: id,
      name: 'Queue $id',
      type: TagType.user,
    );
  }

  /// Generate a random list of queue [Tag] instances from the given IDs.
  static List<Tag> randomQueueTags({required List<String> queueIds}) {
    return queueIds.map((id) => createQueueTag(id: id)).toList();
  }
}

void main() {
  group('Queue Filtering by Permissions Property Tests (Task 4.5)', () {
    // ========================================================================
    // Feature: library-sharing, Property 7: Queue filtering by permissions
    // **Validates: Requirements 3.4**
    //
    // For any set of queue tags and any SharingPermissions configuration, the
    // list of shared queues should contain exactly those queues whose ID maps
    // to true in the queue permissions. Queues mapped to false or not present
    // should be excluded.
    // ========================================================================

    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp
          .createTemp('property_queue_filtering_test_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    Future<SharingSettingsManager> createManager() async {
      final subDir = await tempDir.createTemp('iter_');
      final storage = _TestSettingsStorage(subDir);
      return SharingSettingsManager(storage);
    }

    test(
      'Property 7a: Filtered queues contain exactly those whose ID maps to '
      'true in permissions',
      () async {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final manager = await createManager();

          // Generate 3–8 random queue IDs
          final queueCount = 3 + Random().nextInt(6);
          final queueIds = _QueueGenerators.randomQueueIds(queueCount);

          // Generate random permission map
          final permissionMap =
              _QueueGenerators.randomPermissionMap(queueIds);

          // Set permissions
          await manager.setPermissions(SharingPermissions(
            queuePermissions: permissionMap,
          ));

          // Create queue tags
          final queueTags = _QueueGenerators.randomQueueTags(
            queueIds: queueIds,
          );

          // Filter the queues
          final filtered = await manager.filterQueues(queueTags);

          // Compute expected result: queues whose ID maps to true
          final expected = queueTags.where((tag) {
            return permissionMap[tag.id] == true;
          }).toList();

          // Assert filtered queues match expected
          expect(
            filtered.map((t) => t.id).toList(),
            equals(expected.map((t) => t.id).toList()),
            reason:
                'Iteration $i: filtered queues should contain exactly '
                'those whose ID maps to true. '
                'Permissions: $permissionMap',
          );
        }
      },
    );

    test(
      'Property 7b: Queues with IDs not in permissions map are excluded',
      () async {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final manager = await createManager();

          // Create permissions for a known set of queue IDs
          final knownIds = _QueueGenerators.randomQueueIds(3);
          final permMap = {for (final id in knownIds) id: true};

          await manager.setPermissions(SharingPermissions(
            queuePermissions: permMap,
          ));

          // Create queue tags with unknown IDs (not in the map)
          final unknownIds = _QueueGenerators.randomQueueIds(3);
          final allTags = <Tag>[
            ...unknownIds.map(
              (id) => _QueueGenerators.createQueueTag(id: id),
            ),
            ...knownIds.map(
              (id) => _QueueGenerators.createQueueTag(id: id),
            ),
          ];

          final filtered = await manager.filterQueues(allTags);

          // Only queues with known (and true) IDs should pass
          for (final tag in filtered) {
            expect(
              permMap.containsKey(tag.id),
              isTrue,
              reason:
                  'Iteration $i: Queue "${tag.id}" not in permissions map '
                  'should not appear in filtered queues',
            );
            expect(
              permMap[tag.id],
              isTrue,
              reason:
                  'Iteration $i: Queue "${tag.id}" mapped to false should '
                  'not appear in filtered queues',
            );
          }

          // All known-ID queues should be in the result
          for (final knownId in knownIds) {
            expect(
              filtered.any((t) => t.id == knownId),
              isTrue,
              reason:
                  'Iteration $i: Queue with ID "$knownId" mapped to true '
                  'should appear in filtered queues',
            );
          }
        }
      },
    );

    test(
      'Property 7c: Queues mapped to false are excluded even when present '
      'in permissions',
      () async {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final manager = await createManager();

          // Create a mix of true and false permissions
          final queueCount = 4 + Random().nextInt(6);
          final queueIds = _QueueGenerators.randomQueueIds(queueCount);

          // Explicitly set some to true and some to false
          final permMap = <String, bool>{};
          for (var j = 0; j < queueIds.length; j++) {
            permMap[queueIds[j]] = j.isEven; // even index = true
          }

          await manager.setPermissions(SharingPermissions(
            queuePermissions: permMap,
          ));

          final queueTags = _QueueGenerators.randomQueueTags(
            queueIds: queueIds,
          );

          final filtered = await manager.filterQueues(queueTags);

          // Verify no false-mapped queue appears in the result
          for (final tag in filtered) {
            expect(
              permMap[tag.id],
              isTrue,
              reason:
                  'Iteration $i: Queue "${tag.id}" mapped to false '
                  'should not appear in filtered queues',
            );
          }

          // Verify all true-mapped queues appear in the result
          final expectedTrueIds =
              permMap.entries.where((e) => e.value).map((e) => e.key).toSet();
          final filteredIds = filtered.map((t) => t.id).toSet();
          expect(
            filteredIds,
            equals(expectedTrueIds),
            reason:
                'Iteration $i: filtered queues should contain exactly '
                'the queues mapped to true',
          );
        }
      },
    );
  });
}
