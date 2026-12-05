import 'dart:io';

import 'package:beadline/data/file_system_service.dart';
import 'package:beadline/data/settings_storage.dart';
import 'package:beadline/models/app_settings.dart';
import 'package:beadline/models/beadline_url.dart';
import 'package:beadline/models/remote_library_location.dart';
import 'package:beadline/library/library_location_manager.dart';
import 'package:beadline/settings/settings_repository.dart';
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
  late LibraryLocationManager manager;

  setUp(() async {
    tempDir = await Directory.systemTemp
        .createTemp('library_location_manager_remote_test_');
    storage = _TestSettingsStorage(tempDir);
    manager = LibraryLocationManager(
      SettingsRepository(storage, FileSystemService()),
      storage,
    );
  });

  tearDown(() async {
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('LibraryLocationManager —Remote Locations', () {
    // -----------------------------------------------------------------------
    // addRemoteLocation
    // -----------------------------------------------------------------------
    group('addRemoteLocation', () {
      test('creates a remote location with generated UUID', () async {
        const url = BeadlineUrl(host: '192.168.1.10', port: 61173);
        final location = await manager.addRemoteLocation(url, 'Home Server');

        expect(location.id, isNotEmpty);
        expect(location.name, equals('Home Server'));
        expect(location.beadlineUrl, equals(url));
      });

      test('persists the remote location', () async {
        const url = BeadlineUrl(host: '10.0.0.1', port: 8080);
        await manager.addRemoteLocation(url, 'Office');

        final locations = await manager.getRemoteLocations();
        expect(locations, hasLength(1));
        expect(locations.first.name, equals('Office'));
        expect(locations.first.beadlineUrl, equals(url));
      });

      test('throws for duplicate URL', () async {
        const url = BeadlineUrl(host: '192.168.1.10', port: 61173);
        await manager.addRemoteLocation(url, 'First');

        expect(
          () => manager.addRemoteLocation(url, 'Duplicate'),
          throwsA(
            isA<LibraryLocationException>().having(
              (e) => e.code,
              'code',
              'DUPLICATE_URL',
            ),
          ),
        );
      });

      test('allows different URLs', () async {
        const url1 = BeadlineUrl(host: '192.168.1.10', port: 61173);
        const url2 = BeadlineUrl(host: '192.168.1.20', port: 61173);
        const url3 = BeadlineUrl(host: '192.168.1.10', port: 9999);

        await manager.addRemoteLocation(url1, 'Server A');
        await manager.addRemoteLocation(url2, 'Server B');
        await manager.addRemoteLocation(url3, 'Server C');

        final locations = await manager.getRemoteLocations();
        expect(locations, hasLength(3));
      });
    });

    // -----------------------------------------------------------------------
    // getRemoteLocations
    // -----------------------------------------------------------------------
    group('getRemoteLocations', () {
      test('returns empty list when no remote locations exist', () async {
        final locations = await manager.getRemoteLocations();
        expect(locations, isEmpty);
      });

      test('returns unmodifiable list', () async {
        const url = BeadlineUrl(host: '192.168.1.10', port: 61173);
        await manager.addRemoteLocation(url, 'Server');

        final locations = await manager.getRemoteLocations();
        expect(
          () => locations.add(
            const RemoteLibraryLocation(
              id: 'hack',
              name: 'hack',
              beadlineUrl: BeadlineUrl(host: 'x', port: 1),
            ),
          ),
          throwsA(isA<UnsupportedError>()),
        );
      });

      test('returns all added remote locations', () async {
        const url1 = BeadlineUrl(host: 'host1', port: 1111);
        const url2 = BeadlineUrl(host: 'host2', port: 2222);

        await manager.addRemoteLocation(url1, 'One');
        await manager.addRemoteLocation(url2, 'Two');

        final locations = await manager.getRemoteLocations();
        expect(locations, hasLength(2));
        expect(locations.map((l) => l.name), containsAll(['One', 'Two']));
      });
    });

    // -----------------------------------------------------------------------
    // removeRemoteLocation
    // -----------------------------------------------------------------------
    group('removeRemoteLocation', () {
      test('removes a remote location by ID', () async {
        const url = BeadlineUrl(host: '192.168.1.10', port: 61173);
        final location = await manager.addRemoteLocation(url, 'Server');

        await manager.removeRemoteLocation(location.id);

        final locations = await manager.getRemoteLocations();
        expect(locations, isEmpty);
      });

      test('throws for non-existent ID', () async {
        expect(
          () => manager.removeRemoteLocation('non-existent-id'),
          throwsA(
            isA<LibraryLocationException>().having(
              (e) => e.code,
              'code',
              'NOT_FOUND',
            ),
          ),
        );
      });

      test('removes only the specified location', () async {
        const url1 = BeadlineUrl(host: 'host1', port: 1111);
        const url2 = BeadlineUrl(host: 'host2', port: 2222);
        const url3 = BeadlineUrl(host: 'host3', port: 3333);

        final loc1 = await manager.addRemoteLocation(url1, 'One');
        await manager.addRemoteLocation(url2, 'Two');
        await manager.addRemoteLocation(url3, 'Three');

        await manager.removeRemoteLocation(loc1.id);

        final locations = await manager.getRemoteLocations();
        expect(locations, hasLength(2));
        expect(locations.map((l) => l.name), containsAll(['Two', 'Three']));
      });
    });

    // -----------------------------------------------------------------------
    // Persistence across cache clears (disk round-trip)
    // -----------------------------------------------------------------------
    group('persistence', () {
      test('remote locations survive cache clear', () async {
        const url = BeadlineUrl(host: '192.168.1.10', port: 61173);
        await manager.addRemoteLocation(url, 'Persistent Server');

        manager.clearCache();

        final locations = await manager.getRemoteLocations();
        expect(locations, hasLength(1));
        expect(locations.first.name, equals('Persistent Server'));
        expect(locations.first.beadlineUrl, equals(url));
      });

      test('removal persists across cache clear', () async {
        const url = BeadlineUrl(host: '192.168.1.10', port: 61173);
        final location = await manager.addRemoteLocation(url, 'Server');

        await manager.removeRemoteLocation(location.id);
        manager.clearCache();

        final locations = await manager.getRemoteLocations();
        expect(locations, isEmpty);
      });

      test('multiple operations persist correctly', () async {
        const url1 = BeadlineUrl(host: 'host1', port: 1111);
        const url2 = BeadlineUrl(host: 'host2', port: 2222);
        const url3 = BeadlineUrl(host: 'host3', port: 3333);

        final loc1 = await manager.addRemoteLocation(url1, 'One');
        await manager.addRemoteLocation(url2, 'Two');
        await manager.addRemoteLocation(url3, 'Three');

        await manager.removeRemoteLocation(loc1.id);

        manager.clearCache();

        final locations = await manager.getRemoteLocations();
        expect(locations, hasLength(2));
        expect(locations.map((l) => l.name), containsAll(['Two', 'Three']));
      });
    });

    // -----------------------------------------------------------------------
    // Error resilience
    // -----------------------------------------------------------------------
    group('error resilience', () {
      test('returns empty list when file contains invalid JSON', () async {
        final filePath = File('${tempDir.path}/remote_locations.json');
        await filePath.writeAsString('not valid json {{{');

        manager.clearCache();

        final locations = await manager.getRemoteLocations();
        expect(locations, isEmpty);
      });

      test('returns empty list when file does not exist', () async {
        manager.clearCache();
        final locations = await manager.getRemoteLocations();
        expect(locations, isEmpty);
      });
    });

    // -----------------------------------------------------------------------
    // Remote locations are independent of local locations
    // -----------------------------------------------------------------------
    group('independence from local locations', () {
      test('clearCache clears both local and remote caches', () async {
        const url = BeadlineUrl(host: '192.168.1.10', port: 61173);
        await manager.addRemoteLocation(url, 'Remote');

        // Verify remote location exists
        var remoteLocations = await manager.getRemoteLocations();
        expect(remoteLocations, hasLength(1));

        // Clear cache and verify it reloads from disk
        manager.clearCache();

        remoteLocations = await manager.getRemoteLocations();
        expect(remoteLocations, hasLength(1));
        expect(remoteLocations.first.name, equals('Remote'));
      });
    });

    // -----------------------------------------------------------------------
    // URL with path segments
    // -----------------------------------------------------------------------
    group('URL with path segments', () {
      test('persists remote location with path in URL', () async {
        const url = BeadlineUrl(
          host: '192.168.1.10',
          port: 61173,
          path: '/queue/abc123',
        );
        await manager.addRemoteLocation(url, 'Queue Server');

        manager.clearCache();

        final locations = await manager.getRemoteLocations();
        expect(locations, hasLength(1));
        expect(locations.first.beadlineUrl.path, equals('/queue/abc123'));
        expect(locations.first.beadlineUrl.host, equals('192.168.1.10'));
        expect(locations.first.beadlineUrl.port, equals(61173));
      });
    });
  });
}
