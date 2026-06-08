import 'package:beadline/models/metadata.dart';
import 'package:beadline/models/playback_preferences.dart';
import 'package:beadline/models/remote_song_unit.dart';
import 'package:beadline/models/source_collection.dart';
import 'package:beadline/services/union_library_aggregator.dart';
import 'package:fast_check/fast_check.dart';
import 'package:flutter_test/flutter_test.dart';

/// Property 12: Union library aggregation.
///
/// For any set of peer catalogs (each being a list of Song Unit IDs), the
/// union library should contain exactly the set-union of all Song Unit IDs
/// with no duplicates. When a peer disconnects, its Song Units should be
/// removed from the union.
///
/// Validates: Requirements 6.1, 6.4
void main() {
  group('UnionLibraryAggregator', () {
    Generator<String> arbId() =>
        Generator.string(minLength: 8, maxLength: 36, charType: CharType.alphanumeric);

    Generator<String> arbPeerId() =>
        Generator.string(minLength: 3, maxLength: 10, charType: CharType.alphanumeric);

    Generator<RemoteSongUnit> arbSongUnit(String id, String peerId) {
      return Generator.value(RemoteSongUnit(
        id: id,
        metadata: const Metadata(title: 'Test'),
        sources: const SourceCollection(),
        originUserId: peerId,
        originServerUrl: 'beadline://$peerId',
        offlineSavePermitted: true,
        preferences: const PlaybackPreferences(),
      ));
    }

    Generator<List<RemoteSongUnit>> arbCatalog(String peerId) =>
        Generator.list(
          arbId().map((id) => RemoteSongUnit(
                id: id,
                metadata: const Metadata(title: 'Test'),
                sources: const SourceCollection(),
                originUserId: peerId,
                originServerUrl: 'beadline://$peerId',
                offlineSavePermitted: true,
                preferences: const PlaybackPreferences(),
              )),
          minLength: 1,
          maxLength: 10,
        );

    test('Feature: library-sharing, Property 12: Union library aggregation', () {
      check(
        Generator.combine3(
          arbPeerId(),
          arbPeerId(),
          arbCatalog('peer1'),
          (peerA, peerB, catalog) =>
              (peerA: peerA, peerB: peerB, catalog: catalog),
        ),
        (input) {
          final aggregator = UnionLibraryAggregator();

          // Create a second catalog with different IDs
          final catalogB = List.generate(5, (i) => RemoteSongUnit(
                id: 'peerB-$i',
                metadata: const Metadata(title: 'Test'),
                sources: const SourceCollection(),
                originUserId: input.peerB,
                originServerUrl: 'beadline://${input.peerB}',
                offlineSavePermitted: true,
                preferences: const PlaybackPreferences(),
              ));

          aggregator.addPeerCatalog(input.peerA, input.catalog);
          aggregator.addPeerCatalog(input.peerB, catalogB);

          final union = aggregator.unionLibrary;

          // Should contain all unique IDs
          final allIds = {
            ...input.catalog.map((u) => u.id),
            ...catalogB.map((u) => u.id),
          };
          expect(union.length, allIds.length,
              reason: 'union should have no duplicates');

          // Remove peerA — their Song Units should be removed
          aggregator.removePeer(input.peerA);
          final afterRemove = aggregator.unionLibrary;
          expect(afterRemove.length, catalogB.length,
              reason: 'after removing peerA, only peerB units remain');
          expect(afterRemove.every((u) => u.originUserId == input.peerB), true);
        },
        iterations: 50,
      );
    });
  });
}
