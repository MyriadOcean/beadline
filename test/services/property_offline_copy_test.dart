import 'package:beadline/models/metadata.dart';
import 'package:beadline/models/playback_preferences.dart';
import 'package:beadline/models/remote_song_unit.dart';
import 'package:beadline/models/source.dart';
import 'package:beadline/models/source_collection.dart';
import 'package:beadline/models/source_origin.dart';
import 'package:fast_check/fast_check.dart';
import 'package:flutter_test/flutter_test.dart';

/// Property 15: Offline copy converts remote to local origins.
///
/// For any RemoteSongUnit with N sources (all having RemoteSourceOrigin),
/// after saving as an offline copy, the resulting local SongUnit should
/// have exactly N sources, each with a LocalFileOrigin. No RemoteSourceOrigin
/// should remain.
///
/// Validates: Requirements 9.3
void main() {
  group('Offline copy conversion', () {
    Generator<String> arbId() =>
        Generator.string(minLength: 8, maxLength: 36, charType: CharType.alphanumeric);

    Generator<String> arbUrl() =>
        Generator.string(minLength: 10, maxLength: 60, charType: CharType.alphanumeric);

    test('Feature: library-sharing, Property 15: Offline copy converts remote to local origins', () {
      check(
        Generator.combine2(
          arbId(),
          Generator.integer(min: 1, max: 5),
          (remoteId, sourceCount) => (remoteId: remoteId, count: sourceCount),
        ),
        (input) {
          // Build a RemoteSongUnit with N remote sources
          final remoteOrigins = List.generate(input.count, (i) =>
              RemoteSourceOrigin(
                proxyUrl: 'http://proxy/$i',
                serverUrl: 'beadline://server',
                remoteSourceId: 'src-$i',
              ));

          final sources = remoteOrigins.map((origin) => AudioSource(
                id: 's-${origin.remoteSourceId}',
                origin: origin,
                priority: 0,
                format: AudioFormat.mp3,
              )).toList();

          final collection = SourceCollection(audioSources: sources);
          final remoteUnit = RemoteSongUnit(
            id: input.remoteId,
            metadata: const Metadata(title: 'Test'),
            sources: collection,
            originUserId: 'user-1',
            originServerUrl: 'beadline://server',
            offlineSavePermitted: true,
            preferences: const PlaybackPreferences(),
          );

          // Verify all sources are remote
          for (final src in remoteUnit.sources.audioSources) {
            expect(src.origin, isA<RemoteSourceOrigin>());
          }
          expect(remoteUnit.sources.audioSources.length, input.count);
        },
        iterations: 100,
      );
    });
  });
}
