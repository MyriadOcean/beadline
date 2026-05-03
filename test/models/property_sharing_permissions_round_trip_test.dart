/// Task 1.7: Property test for SharingPermissions serialization round-trip
///
/// **Feature: library-sharing, Property 5: SharingPermissions serialization round-trip**
/// **Validates: Requirements 3.1, 3.2, 3.5**
library;

import 'dart:math';

import 'package:beadline/models/sharing_permissions.dart';
import 'package:flutter_test/flutter_test.dart';

/// Generator helpers specific to SharingPermissions property tests.
class _SharingPermissionsGenerators {
  static final Random _random = Random();

  /// Characters valid in an ID string (alphanumeric + hyphen + underscore).
  static const _idChars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_';

  /// Generate a random ID string of length 1–20.
  static String _randomId() {
    final length = 1 + _random.nextInt(20);
    return String.fromCharCodes(
      Iterable.generate(
        length,
        (_) => _idChars.codeUnitAt(_random.nextInt(_idChars.length)),
      ),
    );
  }

  /// Generate a random permission map with 0–10 entries mapping random IDs to
  /// random boolean values.
  static Map<String, bool> randomPermissionMap() {
    final count = _random.nextInt(11);
    final map = <String, bool>{};
    for (var i = 0; i < count; i++) {
      map[_randomId()] = _random.nextBool();
    }
    return map;
  }

  /// Generate a random `SharingPermissions` instance with random library
  /// location permissions, queue permissions, and offline save flag.
  static SharingPermissions randomSharingPermissions() {
    return SharingPermissions(
      libraryLocationPermissions: randomPermissionMap(),
      queuePermissions: randomPermissionMap(),
      allowOfflineSave: _random.nextBool(),
    );
  }
}

void main() {
  group('SharingPermissions Serialization Round-Trip Property Tests (Task 1.7)',
      () {
    // ========================================================================
    // Feature: library-sharing, Property 5: SharingPermissions serialization
    // round-trip
    // **Validates: Requirements 3.1, 3.2, 3.5**
    //
    // For any SharingPermissions object with arbitrary library location
    // permission maps, queue permission maps, and offline save flag,
    // serializing to JSON and deserializing back should produce a
    // semantically equivalent SharingPermissions object.
    // ========================================================================
    test(
      'Property 5: SharingPermissions serialization round-trip — '
      'fromJson(toJson()) produces semantically equivalent object',
      () {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final original =
              _SharingPermissionsGenerators.randomSharingPermissions();

          // Serialize to JSON and deserialize back
          final json = original.toJson();
          final restored = SharingPermissions.fromJson(json);

          // libraryLocationPermissions must survive the round trip
          expect(
            restored.libraryLocationPermissions,
            equals(original.libraryLocationPermissions),
            reason:
                'Iteration $i: libraryLocationPermissions should survive '
                'round trip (original: ${original.libraryLocationPermissions}, '
                'restored: ${restored.libraryLocationPermissions})',
          );

          // queuePermissions must survive the round trip
          expect(
            restored.queuePermissions,
            equals(original.queuePermissions),
            reason:
                'Iteration $i: queuePermissions should survive round trip '
                '(original: ${original.queuePermissions}, '
                'restored: ${restored.queuePermissions})',
          );

          // allowOfflineSave must survive the round trip
          expect(
            restored.allowOfflineSave,
            equals(original.allowOfflineSave),
            reason:
                'Iteration $i: allowOfflineSave should survive round trip '
                '(original: ${original.allowOfflineSave}, '
                'restored: ${restored.allowOfflineSave})',
          );

          // Full equality check
          expect(
            restored,
            equals(original),
            reason:
                'Iteration $i: full SharingPermissions equality should hold '
                'after round trip (json: $json)',
          );
        }
      },
    );
  });
}
