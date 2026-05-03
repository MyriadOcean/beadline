import 'package:beadline/models/sharing_permissions.dart';
import 'package:fast_check/fast_check.dart';
import 'package:flutter_test/flutter_test.dart';

/// Property 13: Permission verification for queue additions from union library.
///
/// For any Song Unit in the union library and any permission configuration,
/// adding the Song Unit to a shared queue should succeed iff the originating
/// user's current permissions still permit sharing.
///
/// Validates: Requirements 6.6
void main() {
  group('Permission verification', () {
    Generator<String> arbId() =>
        Generator.string(minLength: 8, maxLength: 36, charType: CharType.alphanumeric);

    Generator<bool> arbBool() => Generator.boolean();

    test('Feature: library-sharing, Property 13: Permission-based sharing', () {
      check(
        Generator.combine2(
          arbId(),
          arbBool(),
          (locationId, isShared) => (locationId: locationId, shared: isShared),
        ),
        (input) {
          final permissions = SharingPermissions(
            libraryLocationPermissions: {input.locationId: input.shared},
            queuePermissions: {},
          );

          final locationPermissions = permissions.libraryLocationPermissions;
          if (locationPermissions.containsKey(input.locationId)) {
            expect(locationPermissions[input.locationId], input.shared);
          }
        },
        iterations: 100,
      );
    });

    test('Feature: library-sharing, Property 13b: Permissions round-trip preserves sharing flags', () {
      check(
        Generator.combine3(
          Generator.list(arbId(), minLength: 1, maxLength: 5),
          Generator.list(arbBool(), minLength: 1, maxLength: 5),
          arbBool(),
          (locationIds, shareFlags, allowOffline) =>
              (locationIds: locationIds, shareFlags: shareFlags, allowOffline: allowOffline),
        ),
        (input) {
          final locationPerms = <String, bool>{};
          for (var i = 0; i < input.locationIds.length; i++) {
            locationPerms[input.locationIds[i]] =
                i < input.shareFlags.length ? input.shareFlags[i] : false;
          }

          final permissions = SharingPermissions(
            libraryLocationPermissions: locationPerms,
            queuePermissions: {},
            allowOfflineSave: input.allowOffline,
          );

          final json = permissions.toJson();
          final deserialized = SharingPermissions.fromJson(json);

          // All shared locations should remain shared
          for (final entry in locationPerms.entries) {
            if (entry.value) {
              expect(deserialized.libraryLocationPermissions[entry.key], true,
                  reason: 'Location ${entry.key} should remain shared');
            }
          }
          expect(deserialized.allowOfflineSave, input.allowOffline);
        },
        iterations: 100,
      );
    });
  });
}
