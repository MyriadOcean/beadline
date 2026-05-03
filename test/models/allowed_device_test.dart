import 'package:beadline/models/allowed_device.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2025, 1, 15, 10, 30);
  final earlier = DateTime.utc(2024, 6, 1, 8);

  AllowedDevice createDevice({
    String deviceId = 'device-abc',
    String deviceName = 'My Phone',
    DateTime? firstAllowedAt,
    DateTime? lastConnectedAt,
  }) {
    return AllowedDevice(
      deviceId: deviceId,
      deviceName: deviceName,
      firstAllowedAt: firstAllowedAt ?? earlier,
      lastConnectedAt: lastConnectedAt ?? now,
    );
  }

  group('AllowedDevice', () {
    test('constructor sets all fields', () {
      final device = createDevice();
      expect(device.deviceId, 'device-abc');
      expect(device.deviceName, 'My Phone');
      expect(device.firstAllowedAt, earlier);
      expect(device.lastConnectedAt, now);
    });

    group('JSON serialization', () {
      test('toJson produces expected keys and values', () {
        final device = createDevice();
        final json = device.toJson();

        expect(json['deviceId'], 'device-abc');
        expect(json['deviceName'], 'My Phone');
        expect(json['firstAllowedAt'], earlier.toIso8601String());
        expect(json['lastConnectedAt'], now.toIso8601String());
      });

      test('fromJson restores equivalent object', () {
        final original = createDevice();
        final restored = AllowedDevice.fromJson(original.toJson());

        expect(restored, original);
      });

      test('round-trip preserves all fields', () {
        final device = createDevice(
          deviceId: 'xyz-123',
          deviceName: 'Tablet',
          firstAllowedAt: DateTime.utc(2023, 3, 14),
          lastConnectedAt: DateTime.utc(2025, 7, 4, 12),
        );
        final roundTripped = AllowedDevice.fromJson(device.toJson());

        expect(roundTripped.deviceId, device.deviceId);
        expect(roundTripped.deviceName, device.deviceName);
        expect(roundTripped.firstAllowedAt, device.firstAllowedAt);
        expect(roundTripped.lastConnectedAt, device.lastConnectedAt);
      });
    });

    group('equality', () {
      test('equal objects are equal', () {
        final a = createDevice();
        final b = createDevice();
        expect(a, b);
        expect(a.hashCode, b.hashCode);
      });

      test('different deviceId means not equal', () {
        final a = createDevice(deviceId: 'a');
        final b = createDevice(deviceId: 'b');
        expect(a, isNot(b));
      });

      test('different deviceName means not equal', () {
        final a = createDevice(deviceName: 'Phone');
        final b = createDevice(deviceName: 'Tablet');
        expect(a, isNot(b));
      });

      test('different timestamps mean not equal', () {
        final a = createDevice(firstAllowedAt: earlier);
        final b = createDevice(firstAllowedAt: now);
        expect(a, isNot(b));
      });
    });

    test('toString contains all fields', () {
      final device = createDevice();
      final str = device.toString();
      expect(str, contains('device-abc'));
      expect(str, contains('My Phone'));
      expect(str, contains('AllowedDevice'));
    });

    test('copyWith replaces specified fields', () {
      final device = createDevice();
      final updated = device.copyWith(
        deviceName: 'New Name',
        lastConnectedAt: now,
      );

      expect(updated.deviceId, device.deviceId);
      expect(updated.deviceName, 'New Name');
      expect(updated.firstAllowedAt, device.firstAllowedAt);
      expect(updated.lastConnectedAt, now);
    });

    test('copyWith with no arguments returns equal object', () {
      final device = createDevice();
      final copy = device.copyWith();
      expect(copy, device);
    });
  });
}
