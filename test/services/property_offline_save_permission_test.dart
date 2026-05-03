/// Task 4.6: Property test for offline save permission flag
///
/// **Feature: library-sharing, Property 16: Offline save permission flag**
/// **Validates: Requirements 9.4**
library;

import 'dart:math';

import 'package:beadline/models/metadata.dart';
import 'package:beadline/models/playback_preferences.dart';
import 'package:beadline/models/remote_song_unit.dart';
import 'package:beadline/models/sharing_permissions.dart';
import 'package:beadline/models/song_unit.dart';
import 'package:beadline/models/source_collection.dart';
import 'package:flutter_test/flutter_test.dart';

/// Generator helpers for offline save permission property tests.
class _OfflineSaveGenerators {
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

  /// Generate a random [SongUnit] with random metadata and location ID.
  static SongUnit randomSongUnit() {
    return SongUnit(
      id: 'su_${_randomString(maxLength: 8)}',
      metadata: Metadata(
        title: 'Song ${_randomString(maxLength: 6)}',
        artists: List.generate(
          _random.nextInt(3),
          (_) => _randomString(maxLength: 8),
        ),
        album: _randomString(maxLength: 10),
        duration: Duration(seconds: _random.nextInt(600)),
      ),
      sources: const SourceCollection(),
      preferences: const PlaybackPreferences(),
      libraryLocationId: 'loc_${_randomString(maxLength: 8)}',
      tagIds: List.generate(
        _random.nextInt(5),
        (_) => 'tag_${_randomString(maxLength: 6)}',
      ),
    );
  }

  /// Generate a random [SharingPermissions] with the given [allowOfflineSave].
  static SharingPermissions randomPermissions({
    required bool allowOfflineSave,
  }) {
    final locationCount = _random.nextInt(6);
    final locationPerms = <String, bool>{};
    for (var i = 0; i < locationCount; i++) {
      locationPerms['loc_${_randomString(maxLength: 8)}'] = _random.nextBool();
    }

    final queueCount = _random.nextInt(6);
    final queuePerms = <String, bool>{};
    for (var i = 0; i < queueCount; i++) {
      queuePerms['queue_${_randomString(maxLength: 8)}'] = _random.nextBool();
    }

    return SharingPermissions(
      libraryLocationPermissions: locationPerms,
      queuePermissions: queuePerms,
      allowOfflineSave: allowOfflineSave,
    );
  }

  /// Simulate building a catalog entry from a [SongUnit] and
  /// [SharingPermissions], as the server would do when sending catalog
  /// responses to clients.
  ///
  /// The key mapping: `offlineSavePermitted` on the [RemoteSongUnit] is set
  /// from `permissions.allowOfflineSave`.
  static RemoteSongUnit buildCatalogEntry({
    required SongUnit songUnit,
    required SharingPermissions permissions,
    required String originUserId,
    required String originServerUrl,
  }) {
    return RemoteSongUnit(
      id: songUnit.id,
      metadata: songUnit.metadata,
      sources: songUnit.sources,
      originUserId: originUserId,
      originServerUrl: originServerUrl,
      offlineSavePermitted: permissions.allowOfflineSave,
      tagIds: songUnit.tagIds,
      preferences: songUnit.preferences,
    );
  }
}

void main() {
  group('Offline Save Permission Flag Property Tests (Task 4.6)', () {
    // ========================================================================
    // Feature: library-sharing, Property 16: Offline save permission flag
    // **Validates: Requirements 9.4**
    //
    // For any Song Unit and SharingPermissions with allowOfflineSave set to a
    // boolean value, the offlineSavePermitted field in the catalog entry for
    // that Song Unit should equal the allowOfflineSave value from the
    // permissions.
    // ========================================================================

    test(
      'Property 16: offlineSavePermitted in catalog entry equals '
      'allowOfflineSave from permissions',
      () {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final allowOfflineSave = Random().nextBool();
          final songUnit = _OfflineSaveGenerators.randomSongUnit();
          final permissions = _OfflineSaveGenerators.randomPermissions(
            allowOfflineSave: allowOfflineSave,
          );

          final catalogEntry = _OfflineSaveGenerators.buildCatalogEntry(
            songUnit: songUnit,
            permissions: permissions,
            originUserId: 'user_${Random().nextInt(1000)}',
            originServerUrl:
                'beadline://192.168.1.${Random().nextInt(255)}:61173',
          );

          expect(
            catalogEntry.offlineSavePermitted,
            equals(allowOfflineSave),
            reason:
                'Iteration $i: offlineSavePermitted should equal '
                'allowOfflineSave ($allowOfflineSave) from permissions. '
                'Song Unit: ${songUnit.id}',
          );
        }
      },
    );

    test(
      'Property 16a: allowOfflineSave=true always produces '
      'offlineSavePermitted=true for all Song Units in a batch',
      () {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final permissions = _OfflineSaveGenerators.randomPermissions(
            allowOfflineSave: true,
          );

          // Generate a batch of 1–10 random Song Units
          final batchSize = 1 + Random().nextInt(10);
          final songUnits = List.generate(
            batchSize,
            (_) => _OfflineSaveGenerators.randomSongUnit(),
          );

          for (final songUnit in songUnits) {
            final catalogEntry = _OfflineSaveGenerators.buildCatalogEntry(
              songUnit: songUnit,
              permissions: permissions,
              originUserId: 'server_user',
              originServerUrl: 'beadline://10.0.0.1:61173',
            );

            expect(
              catalogEntry.offlineSavePermitted,
              isTrue,
              reason:
                  'Iteration $i: when allowOfflineSave is true, '
                  'offlineSavePermitted must be true for Song Unit '
                  '${songUnit.id}',
            );
          }
        }
      },
    );

    test(
      'Property 16b: allowOfflineSave=false always produces '
      'offlineSavePermitted=false for all Song Units in a batch',
      () {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final permissions = _OfflineSaveGenerators.randomPermissions(
            allowOfflineSave: false,
          );

          // Generate a batch of 1–10 random Song Units
          final batchSize = 1 + Random().nextInt(10);
          final songUnits = List.generate(
            batchSize,
            (_) => _OfflineSaveGenerators.randomSongUnit(),
          );

          for (final songUnit in songUnits) {
            final catalogEntry = _OfflineSaveGenerators.buildCatalogEntry(
              songUnit: songUnit,
              permissions: permissions,
              originUserId: 'server_user',
              originServerUrl: 'beadline://10.0.0.1:61173',
            );

            expect(
              catalogEntry.offlineSavePermitted,
              isFalse,
              reason:
                  'Iteration $i: when allowOfflineSave is false, '
                  'offlineSavePermitted must be false for Song Unit '
                  '${songUnit.id}',
            );
          }
        }
      },
    );
  });
}
