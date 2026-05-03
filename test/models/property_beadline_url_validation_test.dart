/// Task 1.3: Property test for BeadlineUrl validation
///
/// **Feature: library-sharing, Property 2: BeadlineUrl validation**
/// **Validates: Requirements 10.5**
library;

import 'dart:math';

import 'package:beadline/models/beadline_url.dart';
import 'package:flutter_test/flutter_test.dart';

/// Generator helpers for BeadlineUrl validation property tests.
class _ValidationGenerators {
  static final Random _random = Random();

  /// Characters valid in a hostname segment (alphanumeric).
  static const _hostChars = 'abcdefghijklmnopqrstuvwxyz0123456789';

  /// Characters valid in a path segment.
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
  static int randomValidPort() => 1 + _random.nextInt(65535);

  /// Generate a random path segment (1–15 characters).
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
    if (_random.nextInt(3) == 0) return null;
    final segmentCount = 1 + _random.nextInt(3);
    final segments = <String>[];
    for (var i = 0; i < segmentCount; i++) {
      segments.add(_randomPathSegment());
    }
    return '/${segments.join('/')}';
  }

  /// Build a valid `beadline://` URL string from components.
  static String buildValidUrl() {
    final host = randomHost();
    final port = randomValidPort();
    final path = randomOptionalPath();
    final buffer = StringBuffer('beadline://$host:$port');
    if (path != null) {
      buffer.write(path);
    }
    return buffer.toString();
  }

  /// Generate a random string of printable ASCII characters (length 0–50).
  static String randomAsciiString({int maxLength = 50}) {
    final length = _random.nextInt(maxLength + 1);
    return String.fromCharCodes(
      Iterable.generate(length, (_) => 32 + _random.nextInt(95)),
    );
  }

  /// Generate a malformed URL string. Each call picks one of several
  /// categories of invalid input.
  static String buildInvalidUrl() {
    final category = _random.nextInt(8);
    switch (category) {
      case 0:
        // Wrong scheme (http://, ftp://, beadlin://, etc.)
        final schemes = [
          'http://',
          'https://',
          'ftp://',
          'beadlin://',
          'Beadline://',
          'BEADLINE://',
          'beadline:/',
          'beadline:',
          '',
        ];
        final scheme = schemes[_random.nextInt(schemes.length)];
        final host = randomHost();
        final port = randomValidPort();
        return '$scheme$host:$port';

      case 1:
        // Missing port entirely (beadline://host)
        return 'beadline://${randomHost()}';

      case 2:
        // Empty host (beadline://:port)
        return 'beadline://:${randomValidPort()}';

      case 3:
        // Port out of range — zero
        return 'beadline://${randomHost()}:0';

      case 4:
        // Port out of range — above 65535
        final bigPort = 65536 + _random.nextInt(100000);
        return 'beadline://${randomHost()}:$bigPort';

      case 5:
        // Non-numeric port
        final badPorts = ['abc', '-1', '12.5', '', ' ', '65536abc'];
        final badPort = badPorts[_random.nextInt(badPorts.length)];
        return 'beadline://${randomHost()}:$badPort';

      case 6:
        // Just the scheme with nothing after it
        return 'beadline://';

      case 7:
        // Completely random string (no beadline:// prefix)
        return randomAsciiString(maxLength: 30);

      default:
        return '';
    }
  }
}

void main() {
  group('BeadlineUrl Validation Property Tests (Task 1.3)', () {
    // ========================================================================
    // Feature: library-sharing, Property 2: BeadlineUrl validation
    // **Validates: Requirements 10.5**
    //
    // For any string, BeadlineUrl.isValid() should return true if and only if
    // the string matches the beadline://<host>:<port>[/<path>] format with a
    // valid port range (1–65535) and non-empty host. For any string that does
    // not start with beadline://, or has a missing/invalid port, or has an
    // empty host, isValid() should return false.
    // ========================================================================

    test(
      'Property 2: valid beadline:// URLs are accepted by isValid()',
      () {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final url = _ValidationGenerators.buildValidUrl();

          expect(
            BeadlineUrl.isValid(url),
            isTrue,
            reason:
                'Iteration $i: isValid() should return true for '
                'well-formed URL "$url"',
          );
        }
      },
    );

    test(
      'Property 2: malformed strings are rejected by isValid()',
      () {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final url = _ValidationGenerators.buildInvalidUrl();

          expect(
            BeadlineUrl.isValid(url),
            isFalse,
            reason:
                'Iteration $i: isValid() should return false for '
                'malformed input "$url"',
          );
        }
      },
    );

    test(
      'Property 2: isValid() agrees with parse() success/failure',
      () {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          // Mix valid and invalid URLs 50/50
          final url = i.isEven
              ? _ValidationGenerators.buildValidUrl()
              : _ValidationGenerators.buildInvalidUrl();

          final isValid = BeadlineUrl.isValid(url);
          bool parseSucceeded;
          try {
            BeadlineUrl.parse(url);
            parseSucceeded = true;
          } on FormatException {
            parseSucceeded = false;
          }

          expect(
            isValid,
            equals(parseSucceeded),
            reason:
                'Iteration $i: isValid() ($isValid) should agree with '
                'parse() success ($parseSucceeded) for "$url"',
          );
        }
      },
    );
  });
}
