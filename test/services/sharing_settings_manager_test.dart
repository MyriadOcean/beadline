import 'dart:io';

import 'package:beadline/data/settings_storage.dart';
import 'package:beadline/models/allowed_device.dart';
import 'package:beadline/models/app_settings.dart';
import 'package:beadline/models/sharing_permissions.dart';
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

void main() {
  late Directory tempDir;
  late _TestSettingsStorage storage;
  late SharingSettingsManager manager;

  setUp(() async {
    tempDir = await Directory.systemTemp
        .createTemp('sharing_settings_manager_test_');
    storage = _TestSettingsStorage(tempDir);
    manager = SharingSettingsManager(storage);
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('SharingSettingsManager', () {
    // -----------------------------------------------------------------------
    // Default values
    // -----------------------------------------------------------------------
    group('defaults', () {
      test('permissions default to empty SharingPermissions', () async {
        final perms = await manager.permissions;
        expect(perms.libraryLocationPermissions, isEmpty);
        expect(perms.queuePermissions, isEmpty);
        expect(perms.allowOfflineSave, isFalse);
      });

      test('port defaults to 61173', () async {
        final port = await manager.port;
        expect(port, equals(defaultSharingPort));
      });

      test('allowed devices list is initially empty', () async {
        final devices = await manager.getAllowedDevices();
        expect(devices, isEmpty);
      });
    });

    // -----------------------------------------------------------------------
    // Permissions persistence
    // -----------------------------------------------------------------------
    group('permissions', () {
      test('setPermissions persists and can be read back', () async {
        const perms = SharingPermissions(
          libraryLocationPermissions: {'loc-1': true, 'loc-2': false},
          queuePermissions: {'q-1': true},
          allowOfflineSave: true,
        );

        await manager.setPermissions(perms);
        final loaded = await manager.permissions;

        expect(loaded.libraryLocationPermissions, perms.libraryLocationPermissions);
        expect(loaded.queuePermissions, perms.queuePermissions);
        expect(loaded.allowOfflineSave, perms.allowOfflineSave);
      });

      test('permissions survive cache clear (disk round-trip)', () async {
        const perms = SharingPermissions(
          libraryLocationPermissions: {'a': true},
          queuePermissions: {'b': false},
          allowOfflineSave: true,
        );

        await manager.setPermissions(perms);
        manager.clearCache();

        final loaded = await manager.permissions;
        expect(loaded.libraryLocationPermissions, perms.libraryLocationPermissions);
        expect(loaded.queuePermissions, perms.queuePermissions);
        expect(loaded.allowOfflineSave, perms.allowOfflineSave);
      });

      test('overwriting permissions replaces previous values', () async {
        await manager.setPermissions(const SharingPermissions(
          libraryLocationPermissions: {'old': true},
        ));

        await manager.setPermissions(const SharingPermissions(
          libraryLocationPermissions: {'new': false},
          allowOfflineSave: true,
        ));

        final loaded = await manager.permissions;
        expect(loaded.libraryLocationPermissions, {'new': false});
        expect(loaded.allowOfflineSave, isTrue);
      });
    });

    // -----------------------------------------------------------------------
    // Port configuration
    // -----------------------------------------------------------------------
    group('port', () {
      test('setPort persists and can be read back', () async {
        await manager.setPort(9999);
        expect(await manager.port, equals(9999));
      });

      test('port survives cache clear', () async {
        await manager.setPort(12345);
        manager.clearCache();
        expect(await manager.port, equals(12345));
      });
    });

    // -----------------------------------------------------------------------
    // Allowed devices
    // -----------------------------------------------------------------------
    group('allowed devices', () {
      test('addAllowedDevice adds a new device', () async {
        await manager.addAllowedDevice(
          deviceId: 'dev-1',
          deviceName: 'Phone',
        );

        final devices = await manager.getAllowedDevices();
        expect(devices, hasLength(1));
        expect(devices.first.deviceId, 'dev-1');
        expect(devices.first.deviceName, 'Phone');
      });

      test('addAllowedDevice updates existing device', () async {
        await manager.addAllowedDevice(
          deviceId: 'dev-1',
          deviceName: 'Old Name',
        );
        await manager.addAllowedDevice(
          deviceId: 'dev-1',
          deviceName: 'New Name',
        );

        final devices = await manager.getAllowedDevices();
        expect(devices, hasLength(1));
        expect(devices.first.deviceName, 'New Name');
      });

      test('isDeviceAllowed returns true for added device', () async {
        await manager.addAllowedDevice(
          deviceId: 'dev-1',
          deviceName: 'Phone',
        );
        expect(await manager.isDeviceAllowed('dev-1'), isTrue);
      });

      test('isDeviceAllowed returns false for unknown device', () async {
        expect(await manager.isDeviceAllowed('unknown'), isFalse);
      });

      test('revokeDevice removes the device', () async {
        await manager.addAllowedDevice(
          deviceId: 'dev-1',
          deviceName: 'Phone',
        );
        await manager.revokeDevice('dev-1');

        expect(await manager.isDeviceAllowed('dev-1'), isFalse);
        expect(await manager.getAllowedDevices(), isEmpty);
      });

      test('revokeDevice is a no-op for unknown device', () async {
        await manager.addAllowedDevice(
          deviceId: 'dev-1',
          deviceName: 'Phone',
        );
        await manager.revokeDevice('unknown');

        final devices = await manager.getAllowedDevices();
        expect(devices, hasLength(1));
      });

      test('multiple devices can be managed independently', () async {
        await manager.addAllowedDevice(
          deviceId: 'dev-1',
          deviceName: 'Phone',
        );
        await manager.addAllowedDevice(
          deviceId: 'dev-2',
          deviceName: 'Tablet',
        );
        await manager.addAllowedDevice(
          deviceId: 'dev-3',
          deviceName: 'Laptop',
        );

        expect(await manager.isDeviceAllowed('dev-1'), isTrue);
        expect(await manager.isDeviceAllowed('dev-2'), isTrue);
        expect(await manager.isDeviceAllowed('dev-3'), isTrue);

        await manager.revokeDevice('dev-2');

        expect(await manager.isDeviceAllowed('dev-1'), isTrue);
        expect(await manager.isDeviceAllowed('dev-2'), isFalse);
        expect(await manager.isDeviceAllowed('dev-3'), isTrue);

        final devices = await manager.getAllowedDevices();
        expect(devices, hasLength(2));
      });

      test('allowed devices survive cache clear', () async {
        await manager.addAllowedDevice(
          deviceId: 'dev-1',
          deviceName: 'Phone',
        );
        manager.clearCache();

        expect(await manager.isDeviceAllowed('dev-1'), isTrue);
        final devices = await manager.getAllowedDevices();
        expect(devices, hasLength(1));
        expect(devices.first.deviceId, 'dev-1');
      });

      test('getAllowedDevices returns unmodifiable list', () async {
        await manager.addAllowedDevice(
          deviceId: 'dev-1',
          deviceName: 'Phone',
        );

        final devices = await manager.getAllowedDevices();
        expect(
          () => devices.add(AllowedDevice(
            deviceId: 'hack',
            deviceName: 'hack',
            firstAllowedAt: DateTime.now(),
            lastConnectedAt: DateTime.now(),
          )),
          throwsA(isA<UnsupportedError>()),
        );
      });
    });

    // -----------------------------------------------------------------------
    // Cross-field persistence
    // -----------------------------------------------------------------------
    group('cross-field persistence', () {
      test('all fields persist together correctly', () async {
        const perms = SharingPermissions(
          libraryLocationPermissions: {'loc-1': true},
          queuePermissions: {'q-1': false},
          allowOfflineSave: true,
        );

        await manager.setPermissions(perms);
        await manager.setPort(8080);
        await manager.addAllowedDevice(
          deviceId: 'dev-1',
          deviceName: 'Phone',
        );

        // Clear cache and reload from disk.
        manager.clearCache();

        final loadedPerms = await manager.permissions;
        expect(loadedPerms.libraryLocationPermissions, {'loc-1': true});
        expect(loadedPerms.allowOfflineSave, isTrue);

        expect(await manager.port, equals(8080));
        expect(await manager.isDeviceAllowed('dev-1'), isTrue);
      });

      test('modifying one field does not affect others', () async {
        await manager.setPort(9999);
        await manager.addAllowedDevice(
          deviceId: 'dev-1',
          deviceName: 'Phone',
        );

        // Now change permissions only.
        await manager.setPermissions(const SharingPermissions(
          allowOfflineSave: true,
        ));

        // Port and devices should be unchanged.
        expect(await manager.port, equals(9999));
        expect(await manager.isDeviceAllowed('dev-1'), isTrue);
      });
    });

    // -----------------------------------------------------------------------
    // Error resilience
    // -----------------------------------------------------------------------
    group('error resilience', () {
      test('returns defaults when file contains invalid JSON', () async {
        final filePath = File(
          '${tempDir.path}/sharing_settings.json',
        );
        await filePath.writeAsString('not valid json {{{');

        manager.clearCache();

        // Should fall back to defaults without throwing.
        expect(await manager.port, equals(defaultSharingPort));
        expect(await manager.getAllowedDevices(), isEmpty);
      });

      test('returns defaults when file does not exist', () async {
        manager.clearCache();
        expect(await manager.port, equals(defaultSharingPort));
      });
    });
  });
}
