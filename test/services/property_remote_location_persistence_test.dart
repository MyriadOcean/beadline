/// Task 6.3: Property test for remote library location persistence round-trip
///
/// **Feature: library-sharing, Property 4: Remote library location persistence round-trip**
/// **Validates: Requirements 2.6**
library;

import 'dart:io';
import 'dart:math';

import 'package:beadline/data/file_system_service.dart';
import 'package:beadline/data/settings_storage.dart';
import 'package:beadline/models/app_settings.dart';
import 'package:beadline/models/beadline_url.dart';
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

/// Generator helpers for remote library location property tests.
class _RemoteLocationGenerators {
  static final Random _random = Random();

  /// Characters valid in a hostname (alphanumeric + dots + hyphens).
  static const _hostChars =
      'abcdefghijklmnopqrstuvwxyz0123456789';

  /// Characters valid in a name string.
  static const _nameChars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 -_';

  /// Characters valid in a path segment.
  static const _pathChars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_';

  /// Generate a random valid hostname (1—5 chars, alphanumeric with dots).
  static String randomHost() {
    final segmentCount = 1 + _random.nextInt(3);
    final segments = <String>[];
    for (var i = 0; i < segmentCount; i++) {
      final length = 1 + _random.nextInt(8);
      segments.add(
        String.fromCharCodes(
          Iterable.generate(
            length,
            (_) => _hostChars.codeUnitAt(_random.nextInt(_hostChars.length)),
          ),
        ),
      );
    }
    return segments.join('.');
  }

  /// Generate a random valid port (1—5535).
  static int randomPort() => 1 + _random.nextInt(65535);

  /// Generate a random optional path segment.
  static String? randomPath() {
    if (_random.nextBool()) return null;
    final segmentCount = 1 + _random.nextInt(3);
    final segments = <String>[];
    for (var i = 0; i < segmentCount; i++) {
      final length = 1 + _random.nextInt(10);
      segments.add(
        String.fromCharCodes(
          Iterable.generate(
            length,
            (_) => _pathChars.codeUnitAt(_random.nextInt(_pathChars.length)),
          ),
        ),
      );
    }
    return '/${segments.join('/')}';
  }

  /// Generate a random [BeadlineUrl].
  static BeadlineUrl randomBeadlineUrl() {
    return BeadlineUrl(
      host: randomHost(),
      port: randomPort(),
      path: randomPath(),
    );
  }

  /// Generate a random name string of length 1—0.
  static String randomName() {
    final length = 1 + _random.nextInt(20);
    return String.fromCharCodes(
      Iterable.generate(
        length,
        (_) => _nameChars.codeUnitAt(_random.nextInt(_nameChars.length)),
      ),
    );
  }
}

void main() {
  group('Remote Library Location Persistence Round-Trip Property Tests (Task 6.3)', () {
    // ========================================================================
    // Feature: library-sharing, Property 4: Remote library location persistence
    // round-trip
    // **Validates: Requirements 2.6**
    //
    // For any valid RemoteLibraryLocation (with a valid BeadlineUrl, name, and
    // ID), persisting it to settings storage and then loading it back should
    // produce a RemoteLibraryLocation with the same URL, name, and ID.
    // ========================================================================

    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp
          .createTemp('property_remote_location_persistence_test_');
    });

    tearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    /// Helper to create a fresh manager with its own temp subdirectory for
    /// each iteration, ensuring no state leaks between iterations.
    Future<(LibraryLocationManager, Directory)> createManager() async {
      final subDir = await tempDir.createTemp('iter_');
      final storage = _TestSettingsStorage(subDir);
      return (
        LibraryLocationManager(
          SettingsRepository(storage, FileSystemService()),
          storage,
        ),
        subDir,
      );
    }

    test(
      'Property 4: Persisting a remote location and loading back produces equivalent object',
      () async {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final (manager, _) = await createManager();
          final url = _RemoteLocationGenerators.randomBeadlineUrl();
          final name = _RemoteLocationGenerators.randomName();

          // Add the remote location
          final added = await manager.addRemoteLocation(url, name);

          // Verify the returned location has correct fields
          expect(
            added.beadlineUrl,
            equals(url),
            reason:
                'Iteration $i: returned location URL should match input URL',
          );
          expect(
            added.name,
            equals(name),
            reason:
                'Iteration $i: returned location name should match input name',
          );
          expect(
            added.id,
            isNotEmpty,
            reason: 'Iteration $i: returned location should have a non-empty ID',
          );

          // Clear cache to force disk reload
          manager.clearCache();

          // Load remote locations from disk
          final loaded = await manager.getRemoteLocations();

          expect(
            loaded,
            hasLength(1),
            reason:
                'Iteration $i: should have exactly 1 remote location after reload',
          );

          final loadedLocation = loaded.first;

          // Assert round-trip equivalence
          expect(
            loadedLocation.id,
            equals(added.id),
            reason:
                'Iteration $i: loaded ID should match persisted ID',
          );
          expect(
            loadedLocation.name,
            equals(added.name),
            reason:
                'Iteration $i: loaded name should match persisted name',
          );
          expect(
            loadedLocation.beadlineUrl.host,
            equals(added.beadlineUrl.host),
            reason:
                'Iteration $i: loaded host should match persisted host',
          );
          expect(
            loadedLocation.beadlineUrl.port,
            equals(added.beadlineUrl.port),
            reason:
                'Iteration $i: loaded port should match persisted port',
          );
          expect(
            loadedLocation.beadlineUrl.path,
            equals(added.beadlineUrl.path),
            reason:
                'Iteration $i: loaded path should match persisted path',
          );
          expect(
            loadedLocation,
            equals(added),
            reason:
                'Iteration $i: loaded RemoteLibraryLocation should equal persisted one',
          );
        }
      },
    );

    test(
      'Property 4b: Multiple remote locations persist and reload correctly',
      () async {
        const iterations = 50;

        for (var i = 0; i < iterations; i++) {
          final (manager, _) = await createManager();

          // Add 2— remote locations with unique URLs
          final count = 2 + Random().nextInt(4);
          final addedLocations = <({String name, BeadlineUrl url})>[];
          final usedUrls = <String>{};

          for (var j = 0; j < count; j++) {
            BeadlineUrl url;
            do {
              url = _RemoteLocationGenerators.randomBeadlineUrl();
            } while (usedUrls.contains(url.toUrlString()));
            usedUrls.add(url.toUrlString());

            final name = _RemoteLocationGenerators.randomName();
            await manager.addRemoteLocation(url, name);
            addedLocations.add((name: name, url: url));
          }

          // Clear cache to force disk reload
          manager.clearCache();

          // Load all remote locations from disk
          final loaded = await manager.getRemoteLocations();

          expect(
            loaded,
            hasLength(count),
            reason:
                'Iteration $i: should have exactly $count remote locations after reload',
          );

          // Verify each added location is present in the loaded list
          for (final added in addedLocations) {
            final match = loaded.where(
              (l) =>
                  l.name == added.name &&
                  l.beadlineUrl == added.url,
            );
            expect(
              match,
              hasLength(1),
              reason:
                  'Iteration $i: location "${added.name}" with URL '
                  '"${added.url.toUrlString()}" should be found after reload',
            );
          }
        }
      },
    );
  });
}
