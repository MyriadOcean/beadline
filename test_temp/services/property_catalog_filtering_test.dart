/// Task 4.4: Property test for catalog filtering by location permissions
///
/// **Feature: library-sharing, Property 6: Catalog filtering by location permissions**
/// **Validates: Requirements 3.3**
library;

import 'dart:io';
import 'dart:math';

import 'package:beadline/data/settings_storage.dart';
import 'package:beadline/models/app_settings.dart';
import 'package:beadline/models/metadata.dart';
import 'package:beadline/models/playback_preferences.dart';
import 'package:beadline/models/sharing_permissions.dart';
import 'package:beadline/models/song_unit.dart';
import 'package:beadline/models/source_collection.dart';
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

/// Generator helpers for catalog filtering property tests.
class _CatalogGenerators {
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

  /// Generate a list of unique random location IDs.
  static List<String> randomLocationIds(int count) {
    final ids = <String>{};
    while (ids.length < count) {
      ids.add('loc_${_randomString(maxLength: 8)}');
    }
    return ids.toList();
  }

  /// Generate a random permission map for the given location IDs.
  /// Each location ID is randomly mapped to true or false.
  /// Some IDs may be omitted from the map to test the "not present" case.
  static Map<String, bool> randomPermissionMap(List<String> locationIds) {
    final map = <String, bool>{};
    for (final id in locationIds) {
      // 70% chance to include in map, 30% chance to omit
      if (_random.nextDouble() < 0.7) {
        map[id] = _random.nextBool();
      }
    }
    return map;
  }

  /// Create a minimal SongUnit with the given id and libraryLocationId.
  static SongUnit createSongUnit({
    required String id,
    String? libraryLocationId,
  }) {
    return SongUnit(
      id: id,
      metadata: Metadata(
        title: 'Song $id',
        artists: const [],
        album: '',
        duration: Duration.zero,
      ),
      sources: const SourceCollection(),
      preferences: const PlaybackPreferences(),
      libraryLocationId: libraryLocationId,
    );
  }

  /// Generate a random list of SongUnits with various libraryLocationIds.
  /// Some Song Units may have null libraryLocationId.
  static List<SongUnit> randomSongUnits({
    required List<String> locationIds,
    int count = 10,
  }) {
    final units = <SongUnit>[];
    for (var i = 0; i < count; i++) {
      final roll = _random.nextDouble();
      String? locationId;
      if (roll < 0.15) {
        // 15% chance of null libraryLocationId
        locationId = null;
      } else {
        // Pick a random location ID from the pool
        locationId = locationIds[_random.nextInt(locationIds.length)];
      }
      units.add(createSongUnit(
        id: 'su_${i}_${_randomString(maxLength: 6)}',
        libraryLocationId: locationId,
      ));
    }
    return units;
  }
}

void main() {
  group('Catalog Filtering by Location Permissions Property Tests (Task 4.4)',
      () {
    // ========================================================================
    // Feature: library-sharing, Property 6: Catalog filtering by location
    // permissions
    // **Validates: Requirements 3.3**
    //
    // For any set of Song Units with various libraryLocationId values and any
    // SharingPermissions configuration, the filtered catalog should contain
    // exactly those Song Units whose libraryLocationId maps to true in the
    // permissions. Song Units from locations mapped to false or not present
    // in the permissions should be excluded.
    // ========================================================================

    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp
          .createTemp('property_catalog_filtering_test_');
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
      'Property 6a: Filtered catalog contains exactly Song Units whose '
      'libraryLocationId maps to true in permissions',
      () async {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final manager = await createManager();

          // Generate 3–8 random location IDs
          final locationCount = 3 + Random().nextInt(6);
          final locationIds =
              _CatalogGenerators.randomLocationIds(locationCount);

          // Generate random permission map
          final permissionMap =
              _CatalogGenerators.randomPermissionMap(locationIds);

          // Set permissions
          await manager.setPermissions(SharingPermissions(
            libraryLocationPermissions: permissionMap,
          ));

          // Generate 5–20 random Song Units
          final unitCount = 5 + Random().nextInt(16);
          final songUnits = _CatalogGenerators.randomSongUnits(
            locationIds: locationIds,
            count: unitCount,
          );

          // Filter the catalog
          final filtered = await manager.filterCatalog(songUnits);

          // Compute expected result: Song Units whose libraryLocationId
          // is non-null and maps to true in the permission map
          final expected = songUnits.where((unit) {
            final locId = unit.libraryLocationId;
            if (locId == null) return false;
            return permissionMap[locId] == true;
          }).toList();

          // Assert filtered catalog matches expected
          expect(
            filtered.map((u) => u.id).toList(),
            equals(expected.map((u) => u.id).toList()),
            reason:
                'Iteration $i: filtered catalog should contain exactly '
                'Song Units whose libraryLocationId maps to true. '
                'Permissions: $permissionMap',
          );
        }
      },
    );

    test(
      'Property 6b: Song Units with null libraryLocationId are always excluded',
      () async {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final manager = await createManager();

          // Create a permissive permission map (all true)
          final locationIds = _CatalogGenerators.randomLocationIds(3);
          final allTrueMap = {for (final id in locationIds) id: true};

          await manager.setPermissions(SharingPermissions(
            libraryLocationPermissions: allTrueMap,
          ));

          // Create Song Units: some with null locationId, some with valid ones
          final songUnits = <SongUnit>[];
          final nullCount = 1 + Random().nextInt(5);
          for (var j = 0; j < nullCount; j++) {
            songUnits.add(_CatalogGenerators.createSongUnit(
              id: 'null_$j',
            ));
          }
          final validCount = 1 + Random().nextInt(5);
          for (var j = 0; j < validCount; j++) {
            songUnits.add(_CatalogGenerators.createSongUnit(
              id: 'valid_$j',
              libraryLocationId:
                  locationIds[Random().nextInt(locationIds.length)],
            ));
          }

          final filtered = await manager.filterCatalog(songUnits);

          // No Song Unit with null libraryLocationId should be in the result
          for (final unit in filtered) {
            expect(
              unit.libraryLocationId,
              isNotNull,
              reason:
                  'Iteration $i: Song Unit "${unit.id}" with null '
                  'libraryLocationId should not appear in filtered catalog',
            );
          }
        }
      },
    );

    test(
      'Property 6c: Song Units with locationId not in permissions map are excluded',
      () async {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final manager = await createManager();

          // Create permissions for a known set of locations
          final knownIds = _CatalogGenerators.randomLocationIds(3);
          final permMap = {for (final id in knownIds) id: true};

          await manager.setPermissions(SharingPermissions(
            libraryLocationPermissions: permMap,
          ));

          // Create Song Units with unknown location IDs (not in the map)
          final unknownIds = _CatalogGenerators.randomLocationIds(3);
          final songUnits = <SongUnit>[];
          for (var j = 0; j < unknownIds.length; j++) {
            songUnits.add(_CatalogGenerators.createSongUnit(
              id: 'unknown_$j',
              libraryLocationId: unknownIds[j],
            ));
          }
          // Also add some with known IDs
          for (var j = 0; j < knownIds.length; j++) {
            songUnits.add(_CatalogGenerators.createSongUnit(
              id: 'known_$j',
              libraryLocationId: knownIds[j],
            ));
          }

          final filtered = await manager.filterCatalog(songUnits);

          // Only Song Units with known (and true) location IDs should pass
          for (final unit in filtered) {
            expect(
              permMap.containsKey(unit.libraryLocationId),
              isTrue,
              reason:
                  'Iteration $i: Song Unit "${unit.id}" with locationId '
                  '"${unit.libraryLocationId}" not in permissions map '
                  'should not appear in filtered catalog',
            );
            expect(
              permMap[unit.libraryLocationId],
              isTrue,
              reason:
                  'Iteration $i: Song Unit "${unit.id}" with locationId '
                  '"${unit.libraryLocationId}" mapped to false should '
                  'not appear in filtered catalog',
            );
          }

          // All known-ID Song Units should be in the result
          for (final knownId in knownIds) {
            final knownUnit = songUnits.firstWhere(
              (u) => u.libraryLocationId == knownId,
            );
            expect(
              filtered.any((u) => u.id == knownUnit.id),
              isTrue,
              reason:
                  'Iteration $i: Song Unit with locationId "$knownId" '
                  'mapped to true should appear in filtered catalog',
            );
          }
        }
      },
    );
  });
}
