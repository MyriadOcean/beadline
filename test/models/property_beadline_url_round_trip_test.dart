/// Task 1.2: Property test for BeadlineUrl round-trip
///
/// **Feature: library-sharing, Property 1: BeadlineUrl round-trip**
/// **Validates: Requirements 1.3, 10.1, 10.3**
library;

import 'dart:math';

import 'package:beadline/models/beadline_url.dart';
import 'package:flutter_test/flutter_test.dart';

/// Generator helpers specific to BeadlineUrl property tests.
class _BeadlineUrlGenerators {
  static final Random _random = Random();

  /// Characters valid in a hostname segment (alphanumeric).
  static const _hostChars = 'abcdefghijklmnopqrstuvwxyz0123456789';

  /// Characters valid in a path segment (alphanumeric + hyphen + underscore).
  static const _pathChars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_';

  /// Generate a random valid host string (alphanumeric segments separated by
  /// dots). Each segment is 1–10 characters, with 1–4 segments total.
  static String randomHost() {
    final segmentCount = 1 + _random.nextInt(4);
    final segments = <String>[];
    for (var i = 0; i < segmentCount; i++) {
      final length = 1 + _random.nextInt(10);
      final segment = String.fromCharCodes(
        Iterable.generate(
          length,
          (_) => _hostChars.codeUnitAt(_random.nextInt(_hostChars.length)),
        ),
      );
      segments.add(segment);
    }
    return segments.join('.');
  }

  /// Generate a random valid port in the range 1–65535.
  static int randomPort() => 1 + _random.nextInt(65535);

  /// Generate a random path segment (1–15 characters, alphanumeric + hyphen +
  /// underscore).
  static String _randomPathSegment() {
    final length = 1 + _random.nextInt(15);
    return String.fromCharCodes(
      Iterable.generate(
        length,
        (_) => _pathChars.codeUnitAt(_random.nextInt(_pathChars.length)),
      ),
    );
  }

  /// Generate an optional path string. Returns `null` ~33% of the time,
  /// otherwise returns a path like `/seg1/seg2` with 1–3 segments.
  static String? randomOptionalPath() {
    // ~33% chance of no path
    if (_random.nextInt(3) == 0) return null;

    final segmentCount = 1 + _random.nextInt(3);
    final segments = <String>[];
    for (var i = 0; i < segmentCount; i++) {
      segments.add(_randomPathSegment());
    }
    return '/${segments.join('/')}';
  }
}

void main() {
  group('BeadlineUrl Round-Trip Property Tests (Task 1.2)', () {
    // ========================================================================
    // Feature: library-sharing, Property 1: BeadlineUrl round-trip
    // **Validates: Requirements 1.3, 10.1, 10.3**
    //
    // For any valid host string, port number (1–65535), and optional path
    // string, formatting a BeadlineUrl into a string and then parsing it back
    // should produce a BeadlineUrl with the same host, port, and path.
    // ========================================================================
    test(
      'Property 1: BeadlineUrl round-trip — parse(toUrlString()) produces equivalent object',
      () {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final host = _BeadlineUrlGenerators.randomHost();
          final port = _BeadlineUrlGenerators.randomPort();
          final path = _BeadlineUrlGenerators.randomOptionalPath();

          final original = BeadlineUrl(host: host, port: port, path: path);

          // Format to string and parse back
          final urlString = original.toUrlString();
          final parsed = BeadlineUrl.parse(urlString);

          // Host must survive the round trip
          expect(
            parsed.host,
            equals(original.host),
            reason:
                'Iteration $i: host should survive round trip '
                '(original: "${original.host}", '
                'urlString: "$urlString", '
                'parsed: "${parsed.host}")',
          );

          // Port must survive the round trip
          expect(
            parsed.port,
            equals(original.port),
            reason:
                'Iteration $i: port should survive round trip '
                '(original: ${original.port}, '
                'parsed: ${parsed.port})',
          );

          // Path must survive the round trip
          expect(
            parsed.path,
            equals(original.path),
            reason:
                'Iteration $i: path should survive round trip '
                '(original: ${original.path}, '
                'parsed: ${parsed.path})',
          );

          // Full equality check
          expect(
            parsed,
            equals(original),
            reason:
                'Iteration $i: full BeadlineUrl equality should hold '
                'after round trip (urlString: "$urlString")',
          );
        }
      },
    );
  });
}
