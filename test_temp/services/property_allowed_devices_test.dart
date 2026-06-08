/// Task 4.2: Property test for allowed devices add and revoke
///
/// **Feature: library-sharing, Property 3: Allowed devices add and revoke**
/// **Validates: Requirements 1.10, 1.11**
library;

import 'dart:io';
import 'dart:math';

import 'package:beadline/data/settings_storage.dart';
import 'package:beadline/models/app_settings.dart';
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

/// Generator helpers for allowed-device property tests.
class _DeviceGenerators {
  static final Random _random = Random();

  /// Characters valid in a device ID (alphanumeric + hyphen + underscore).
  static const _idChars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_';

  /// Generate a random device ID string of length 1–20.
  static String randomDeviceId() {
    final length = 1 + _random.nextInt(20);
    return String.fromCharCodes(
      Iterable.generate(
        length,
        (_) => _idChars.codeUnitAt(_random.nextInt(_idChars.length)),
      ),
    );
  }

  /// Generate a random device name string of length 1–15.
  static String randomDeviceName() {
    final length = 1 + _random.nextInt(15);
    return String.fromCharCodes(
      Iterable.generate(
        length,
        (_) => _idChars.codeUnitAt(_random.nextInt(_idChars.length)),
      ),
    );
  }

  /// Generate a list of N unique random device IDs.
  static List<String> randomUniqueDeviceIds(int count) {
    final ids = <String>{};
    while (ids.length < count) {
      ids.add(randomDeviceId());
    }
    return ids.toList();
  }
}

void main() {
  group('Allowed Devices Add/Revoke Property Tests (Task 4.2)', () {
    // ========================================================================
    // Feature: library-sharing, Property 3: Allowed devices add and revoke
    // **Validates: Requirements 1.10, 1.11**
    //
    // For any device ID string, adding it to the always-allowed list and then
    // revoking it should result in the device not being in the allowed list.
    // Conversely, adding a device without revoking should result in the device
    // being in the allowed list.
    // ========================================================================

    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp
          .createTemp('property_allowed_devices_test_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    /// Helper to create a fresh manager with its own temp subdirectory for
    /// each iteration, ensuring no state leaks between iterations.
    Future<(SharingSettingsManager, Directory)> createManager() async {
      final subDir = await tempDir.createTemp('iter_');
      final storage = _TestSettingsStorage(subDir);
      return (SharingSettingsManager(storage), subDir);
    }

    test(
      'Property 3a: Adding a device then revoking it results in device not in list',
      () async {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final (manager, _) = await createManager();
          final deviceId = _DeviceGenerators.randomDeviceId();
          final deviceName = _DeviceGenerators.randomDeviceName();

          // Add the device
          await manager.addAllowedDevice(
            deviceId: deviceId,
            deviceName: deviceName,
          );

          // Verify it was added
          expect(
            await manager.isDeviceAllowed(deviceId),
            isTrue,
            reason:
                'Iteration $i: device "$deviceId" should be allowed after adding',
          );

          // Revoke the device
          await manager.revokeDevice(deviceId);

          // Verify it was removed
          expect(
            await manager.isDeviceAllowed(deviceId),
            isFalse,
            reason:
                'Iteration $i: device "$deviceId" should not be allowed after revoking',
          );

          // Also verify it's not in the full list
          final devices = await manager.getAllowedDevices();
          expect(
            devices.any((d) => d.deviceId == deviceId),
            isFalse,
            reason:
                'Iteration $i: device "$deviceId" should not appear in getAllowedDevices() after revoking',
          );
        }
      },
    );

    test(
      'Property 3b: Adding a device without revoking results in device in list',
      () async {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final (manager, _) = await createManager();
          final deviceId = _DeviceGenerators.randomDeviceId();
          final deviceName = _DeviceGenerators.randomDeviceName();

          // Add the device (no revoke)
          await manager.addAllowedDevice(
            deviceId: deviceId,
            deviceName: deviceName,
          );

          // Verify it is in the list
          expect(
            await manager.isDeviceAllowed(deviceId),
            isTrue,
            reason:
                'Iteration $i: device "$deviceId" should be allowed after adding without revoking',
          );

          // Verify it appears in the full list with correct fields
          final devices = await manager.getAllowedDevices();
          final device = devices.firstWhere(
            (d) => d.deviceId == deviceId,
            orElse: () => throw StateError(
              'Iteration $i: device "$deviceId" not found in getAllowedDevices()',
            ),
          );
          expect(
            device.deviceName,
            equals(deviceName),
            reason:
                'Iteration $i: device name should match what was provided',
          );
        }
      },
    );

    test(
      'Property 3c: Random add/revoke sequences on multiple devices produce correct final state',
      () async {
        const iterations = 50;

        for (var i = 0; i < iterations; i++) {
          final (manager, _) = await createManager();

          // Generate 2–6 unique device IDs
          final deviceCount = 2 + Random().nextInt(5);
          final deviceIds =
              _DeviceGenerators.randomUniqueDeviceIds(deviceCount);

          // Track which devices should be in the allowed list
          final expectedAllowed = <String>{};

          // Perform 5–15 random add/revoke operations
          final opCount = 5 + Random().nextInt(11);
          for (var op = 0; op < opCount; op++) {
            final targetId = deviceIds[Random().nextInt(deviceIds.length)];
            final shouldAdd = Random().nextBool();

            if (shouldAdd) {
              final name = _DeviceGenerators.randomDeviceName();
              await manager.addAllowedDevice(
                deviceId: targetId,
                deviceName: name,
              );
              expectedAllowed.add(targetId);
            } else {
              await manager.revokeDevice(targetId);
              expectedAllowed.remove(targetId);
            }
          }

          // Verify final state matches expectations
          for (final deviceId in deviceIds) {
            final isAllowed = await manager.isDeviceAllowed(deviceId);
            final shouldBeAllowed = expectedAllowed.contains(deviceId);

            expect(
              isAllowed,
              equals(shouldBeAllowed),
              reason:
                  'Iteration $i: device "$deviceId" — '
                  'expected allowed=$shouldBeAllowed but got allowed=$isAllowed '
                  'after random add/revoke sequence',
            );
          }

          // Verify the full list has exactly the expected devices
          final devices = await manager.getAllowedDevices();
          final actualIds = devices.map((d) => d.deviceId).toSet();
          expect(
            actualIds,
            equals(expectedAllowed),
            reason:
                'Iteration $i: getAllowedDevices() should contain exactly '
                'the expected set of allowed devices',
          );
        }
      },
    );
  });
}
