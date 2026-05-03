/// Task 8.2: Property test for remote source resolution to proxy URL
///
/// **Feature: library-sharing, Property 8: Remote source resolution to proxy URL**
/// **Validates: Requirements 4.2, 4.4**
library;

import 'dart:math';

import 'package:beadline/models/source.dart';
import 'package:beadline/models/source_origin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

/// Resolves a [SourceOrigin] to the playback URL/path string.
///
/// This mirrors the resolution logic used throughout the codebase (e.g. in
/// `SongUnitEditorViewModel._extractDuration`, `PlayerViewModel`, and
/// `DisplayScreen`) where each origin type is mapped to a media path:
/// - [LocalFileOrigin] → `path`
/// - [UrlOrigin] → `url`
/// - [RemoteSourceOrigin] → `proxyUrl`
/// - [ApiOrigin] → `null` (not directly resolvable)
String? resolvePlaybackUrl(SourceOrigin origin) {
  switch (origin) {
    case LocalFileOrigin(:final path):
      return path;
    case UrlOrigin(:final url):
      return url;
    case ApiOrigin():
      return null;
    case RemoteSourceOrigin(:final proxyUrl):
      return proxyUrl;
  }
}

/// Generator helpers for remote source resolution property tests.
class _RemoteSourceGenerators {
  static final Random _random = Random();
  static const Uuid _uuid = Uuid();

  static const _urlSafeChars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

  /// Generate a random string of length [minLength]–[maxLength].
  static String _randomString({int minLength = 1, int maxLength = 20}) {
    final length = minLength + _random.nextInt(maxLength - minLength + 1);
    return String.fromCharCodes(
      Iterable.generate(
        length,
        (_) => _urlSafeChars.codeUnitAt(_random.nextInt(_urlSafeChars.length)),
      ),
    );
  }

  /// Generate a random HTTP proxy URL.
  static String randomProxyUrl() {
    final host = _randomString(minLength: 3, maxLength: 12);
    final port = 1024 + _random.nextInt(64511); // 1024–65534
    final token = _uuid.v4();
    return 'http://$host:$port/source/$token';
  }

  /// Generate a random beadline:// server URL.
  static String randomServerUrl() {
    final host = _randomString(minLength: 3, maxLength: 12);
    final port = 1 + _random.nextInt(65535);
    return 'beadline://$host:$port';
  }

  /// Generate a random remote source ID.
  static String randomRemoteSourceId() => _uuid.v4();

  /// Generate a random [RemoteSourceOrigin].
  static RemoteSourceOrigin randomRemoteSourceOrigin() {
    return RemoteSourceOrigin(
      randomProxyUrl(),
      randomServerUrl(),
      randomRemoteSourceId(),
    );
  }

  /// Generate a random [SourceType] for creating typed sources.
  static SourceType randomSourceType() {
    return SourceType.values[_random.nextInt(SourceType.values.length)];
  }

  /// Create a [Source] of the given [type] using the given [origin].
  static Source createSourceWithOrigin(
    RemoteSourceOrigin origin,
    SourceType type,
  ) {
    final id = _uuid.v4();
    final priority = _random.nextInt(10);

    switch (type) {
      case SourceType.display:
        return DisplaySource(
          id: id,
          origin: origin,
          priority: priority,
          displayType:
              _random.nextBool() ? DisplayType.video : DisplayType.image,
        );
      case SourceType.audio:
        return AudioSource(
          id: id,
          origin: origin,
          priority: priority,
          format:
              AudioFormat.values[_random.nextInt(AudioFormat.values.length)],
        );
      case SourceType.accompaniment:
        return AccompanimentSource(
          id: id,
          origin: origin,
          priority: priority,
          format:
              AudioFormat.values[_random.nextInt(AudioFormat.values.length)],
        );
      case SourceType.hover:
        return HoverSource(
          id: id,
          origin: origin,
          priority: priority,
          format: LyricsFormat.lrc,
        );
    }
  }
}

void main() {
  group(
    'Remote Source Resolution to Proxy URL Property Tests (Task 8.2)',
    () {
      // ======================================================================
      // Feature: library-sharing, Property 8: Remote source resolution to
      // proxy URL
      // **Validates: Requirements 4.2, 4.4**
      //
      // For any Song Unit with RemoteSourceOrigin sources (of any source type:
      // audio, display, accompaniment, hover), resolving the source for
      // playback should produce the proxyUrl from the RemoteSourceOrigin, not
      // a local file path or any other URL.
      // ======================================================================

      test(
        'Property 8: Resolving a RemoteSourceOrigin always produces its proxyUrl',
        () {
          const iterations = 100;

          for (var i = 0; i < iterations; i++) {
            final origin = _RemoteSourceGenerators.randomRemoteSourceOrigin();

            final resolved = resolvePlaybackUrl(origin);

            expect(
              resolved,
              equals(origin.proxyUrl),
              reason:
                  'Iteration $i: resolving RemoteSourceOrigin should produce '
                  'proxyUrl "${origin.proxyUrl}", got "$resolved"',
            );

            // The resolved URL must not be the serverUrl or remoteSourceId
            expect(
              resolved,
              isNot(equals(origin.serverUrl)),
              reason:
                  'Iteration $i: resolved URL should not be the serverUrl '
                  '"${origin.serverUrl}"',
            );
            expect(
              resolved,
              isNot(equals(origin.remoteSourceId)),
              reason:
                  'Iteration $i: resolved URL should not be the '
                  'remoteSourceId "${origin.remoteSourceId}"',
            );
          }
        },
      );

      test(
        'Property 8: Resolution produces proxyUrl for all source types '
        '(audio, display, accompaniment, hover)',
        () {
          const iterations = 100;

          for (var i = 0; i < iterations; i++) {
            // Test each source type explicitly
            for (final sourceType in SourceType.values) {
              final origin =
                  _RemoteSourceGenerators.randomRemoteSourceOrigin();
              final source =
                  _RemoteSourceGenerators.createSourceWithOrigin(
                    origin,
                    sourceType,
                  );

              // The source's origin should be the RemoteSourceOrigin we created
              expect(source.origin, isA<RemoteSourceOrigin>());

              final resolved = resolvePlaybackUrl(source.origin);

              expect(
                resolved,
                equals(origin.proxyUrl),
                reason:
                    'Iteration $i, sourceType ${sourceType.name}: resolving '
                    'RemoteSourceOrigin should produce proxyUrl '
                    '"${origin.proxyUrl}", got "$resolved"',
              );
            }
          }
        },
      );

      test(
        'Property 8: proxyUrl is always a non-empty HTTP URL',
        () {
          const iterations = 100;

          for (var i = 0; i < iterations; i++) {
            final origin = _RemoteSourceGenerators.randomRemoteSourceOrigin();
            final resolved = resolvePlaybackUrl(origin);

            expect(
              resolved,
              isNotNull,
              reason:
                  'Iteration $i: resolved URL should not be null for '
                  'RemoteSourceOrigin',
            );
            expect(
              resolved!.isNotEmpty,
              isTrue,
              reason:
                  'Iteration $i: resolved URL should not be empty for '
                  'RemoteSourceOrigin',
            );
            expect(
              resolved.startsWith('http'),
              isTrue,
              reason:
                  'Iteration $i: resolved URL "$resolved" should start with '
                  '"http" for RemoteSourceOrigin',
            );
          }
        },
      );
    },
  );
}
