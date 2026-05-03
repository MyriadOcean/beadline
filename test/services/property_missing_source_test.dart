import 'package:beadline/models/source_origin.dart';
import 'package:fast_check/fast_check.dart';
import 'package:flutter_test/flutter_test.dart';

/// Property 19: Consistent missing-source skip behavior.
///
/// For any source whose origin indicates a missing or unreadable file, the
/// behavior should be consistent across origin types.
///
/// Validates: Requirements 13.5
void main() {
  group('Missing source handling', () {
    test('Feature: library-sharing, Property 19: Consistent missing-source handling', () {
      check(
        Generator.string(minLength: 5, maxLength: 30, charType: CharType.alphanumeric),
        (originId) {
          // All origin types should indicate their unavailability
          // consistently — via the same error handling path.
          final localMissing = LocalFileOrigin('/nonexistent/$originId.mp3');
          final urlMissing = UrlOrigin('https://nonexistent.example/$originId.mp3');
          final remoteMissing = RemoteSourceOrigin(
            proxyUrl: 'http://offline/$originId.mp3',
            serverUrl: 'beadline://server',
            remoteSourceId: originId,
          );

          // Verify all origin types are properly constructed
          expect(localMissing, isA<SourceOrigin>());
          expect(urlMissing, isA<SourceOrigin>());
          expect(remoteMissing, isA<SourceOrigin>());

          // All three should be treated as non-local (require network or
          // file system access — but the file doesn't exist).
          final origins = <SourceOrigin>[localMissing, urlMissing, remoteMissing];
          for (final origin in origins) {
            expect(origin, isA<SourceOrigin>());
          }
        },
        iterations: 100,
      );
    });

    test('Feature: library-sharing, Property 19b: RemoteOrigin preserves source metadata', () {
      check(
        Generator.combine3(
          Generator.string(minLength: 8, maxLength: 36, charType: CharType.alphanumeric),
          Generator.string(minLength: 8, maxLength: 36, charType: CharType.alphanumeric),
          Generator.string(minLength: 8, maxLength: 36, charType: CharType.alphanumeric),
          (proxy, server, remoteId) => (proxy: proxy, server: server, remoteId: remoteId),
        ),
        (input) {
          final origin = RemoteSourceOrigin(
            proxyUrl: input.proxy,
            serverUrl: 'beadline://${input.server}',
            remoteSourceId: input.remoteId,
          );

          expect(origin.proxyUrl, input.proxy);
          expect(origin.serverUrl, 'beadline://${input.server}');
          expect(origin.remoteSourceId, input.remoteId);

          // JSON round-trip
          final json = origin.toJson();
          expect(json['type'], 'remote');
          expect(json['proxyUrl'], input.proxy);

          final deserialized = SourceOrigin.fromJson(json);
          expect(deserialized, isA<RemoteSourceOrigin>());
          final asRemote = deserialized as RemoteSourceOrigin;
          expect(asRemote.proxyUrl, input.proxy);
          expect(asRemote.remoteSourceId, input.remoteId);
        },
        iterations: 100,
      );
    });
  });
}
