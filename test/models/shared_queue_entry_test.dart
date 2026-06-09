import 'package:beadline/models/shared_queue_entry.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2025, 1, 15, 10, 30);

  SharedQueueEntry createEntry({
    String id = 'entry-abc-123',
    String songUnitId = 'su-001',
    String addedByUserId = 'user-xyz',
    String addedByDeviceName = 'My Phone',
    DateTime? addedAt,
    int order = 0,
    String? originServerUrl,
  }) {
    return SharedQueueEntry(
      id: id,
      songUnitId: songUnitId,
      addedByUserId: addedByUserId,
      addedByDeviceName: addedByDeviceName,
      addedAt: addedAt ?? now,
      order: order,
      originServerUrl: originServerUrl,
    );
  }

  group('SharedQueueEntry', () {
    test('constructor sets all fields', () {
      final entry = createEntry(
        originServerUrl: 'beadline://192.168.1.10:61173',
      );
      expect(entry.id, 'entry-abc-123');
      expect(entry.songUnitId, 'su-001');
      expect(entry.addedByUserId, 'user-xyz');
      expect(entry.addedByDeviceName, 'My Phone');
      expect(entry.addedAt, now);
      expect(entry.order, 0);
      expect(entry.originServerUrl, 'beadline://192.168.1.10:61173');
    });

    test('originServerUrl defaults to null', () {
      final entry = createEntry();
      expect(entry.originServerUrl, isNull);
    });

    group('JSON serialization', () {
      test('toJson produces expected keys and values', () {
        final entry = createEntry(
          originServerUrl: 'beadline://192.168.1.10:61173',
        );
        final json = entry.toJson();

        expect(json['id'], 'entry-abc-123');
        expect(json['songUnitId'], 'su-001');
        expect(json['addedByUserId'], 'user-xyz');
        expect(json['addedByDeviceName'], 'My Phone');
        expect(json['addedAt'], now.toIso8601String());
        expect(json['order'], 0);
        expect(json['originServerUrl'], 'beadline://192.168.1.10:61173');
      });

      test('toJson includes null originServerUrl', () {
        final entry = createEntry();
        final json = entry.toJson();

        expect(json.containsKey('originServerUrl'), isTrue);
        expect(json['originServerUrl'], isNull);
      });

      test('fromJson restores equivalent object', () {
        final original = createEntry(
          originServerUrl: 'beadline://10.0.0.5:8080',
        );
        final restored = SharedQueueEntry.fromJson(original.toJson());

        expect(restored, original);
      });

      test('fromJson restores object with null originServerUrl', () {
        final original = createEntry();
        final restored = SharedQueueEntry.fromJson(original.toJson());

        expect(restored, original);
        expect(restored.originServerUrl, isNull);
      });

      test('round-trip preserves all fields', () {
        final entry = createEntry(
          id: 'entry-999',
          songUnitId: 'su-456',
          addedByUserId: 'user-abc',
          addedByDeviceName: 'Tablet',
          addedAt: DateTime.utc(2024, 12, 25, 18),
          order: 5,
          originServerUrl: 'beadline://192.168.1.100:61173',
        );
        final roundTripped = SharedQueueEntry.fromJson(entry.toJson());

        expect(roundTripped.id, entry.id);
        expect(roundTripped.songUnitId, entry.songUnitId);
        expect(roundTripped.addedByUserId, entry.addedByUserId);
        expect(roundTripped.addedByDeviceName, entry.addedByDeviceName);
        expect(roundTripped.addedAt, entry.addedAt);
        expect(roundTripped.order, entry.order);
        expect(roundTripped.originServerUrl, entry.originServerUrl);
      });
    });

    group('equality', () {
      test('equal objects are equal', () {
        final a = createEntry();
        final b = createEntry();
        expect(a, b);
        expect(a.hashCode, b.hashCode);
      });

      test('different id means not equal', () {
        final a = createEntry(id: 'a');
        final b = createEntry(id: 'b');
        expect(a, isNot(b));
      });

      test('different songUnitId means not equal', () {
        final a = createEntry(songUnitId: 'su-1');
        final b = createEntry(songUnitId: 'su-2');
        expect(a, isNot(b));
      });

      test('different addedByUserId means not equal', () {
        final a = createEntry(addedByUserId: 'user-a');
        final b = createEntry(addedByUserId: 'user-b');
        expect(a, isNot(b));
      });

      test('different addedByDeviceName means not equal', () {
        final a = createEntry(addedByDeviceName: 'Phone');
        final b = createEntry(addedByDeviceName: 'Tablet');
        expect(a, isNot(b));
      });

      test('different addedAt means not equal', () {
        final a = createEntry(addedAt: now);
        final b = createEntry(addedAt: DateTime.utc(2024));
        expect(a, isNot(b));
      });

      test('different order means not equal', () {
        final a = createEntry();
        final b = createEntry(order: 1);
        expect(a, isNot(b));
      });

      test('different originServerUrl means not equal', () {
        final a = createEntry(originServerUrl: 'beadline://host-a:8080');
        final b = createEntry(originServerUrl: 'beadline://host-b:8080');
        expect(a, isNot(b));
      });

      test('null vs non-null originServerUrl means not equal', () {
        final a = createEntry();
        final b = createEntry(originServerUrl: 'beadline://host:8080');
        expect(a, isNot(b));
      });
    });

    test('toString contains all fields', () {
      final entry = createEntry(
        originServerUrl: 'beadline://192.168.1.10:61173',
      );
      final str = entry.toString();
      expect(str, contains('SharedQueueEntry'));
      expect(str, contains('entry-abc-123'));
      expect(str, contains('su-001'));
      expect(str, contains('user-xyz'));
      expect(str, contains('My Phone'));
      expect(str, contains('beadline://192.168.1.10:61173'));
    });

    test('toString with null originServerUrl', () {
      final entry = createEntry();
      final str = entry.toString();
      expect(str, contains('originServerUrl: null'));
    });

    test('copyWith replaces specified fields', () {
      final entry = createEntry();
      final updated = entry.copyWith(
        songUnitId: 'su-new',
        order: 3,
        originServerUrl: () => 'beadline://new-host:8080',
      );

      expect(updated.id, entry.id);
      expect(updated.songUnitId, 'su-new');
      expect(updated.addedByUserId, entry.addedByUserId);
      expect(updated.addedByDeviceName, entry.addedByDeviceName);
      expect(updated.addedAt, entry.addedAt);
      expect(updated.order, 3);
      expect(updated.originServerUrl, 'beadline://new-host:8080');
    });

    test('copyWith with no arguments returns equal object', () {
      final entry = createEntry(
        originServerUrl: 'beadline://host:8080',
      );
      final copy = entry.copyWith();
      expect(copy, entry);
    });

    test('copyWith can set originServerUrl to null', () {
      final entry = createEntry(
        originServerUrl: 'beadline://host:8080',
      );
      final updated = entry.copyWith(originServerUrl: () => null);
      expect(updated.originServerUrl, isNull);
    });

    test('copyWith preserves originServerUrl when not specified', () {
      final entry = createEntry(
        originServerUrl: 'beadline://host:8080',
      );
      final updated = entry.copyWith(order: 5);
      expect(updated.originServerUrl, 'beadline://host:8080');
    });
  });
}
