/// Task 7.2: Property test for exponential backoff calculation
///
/// **Feature: library-sharing, Property 17: Exponential backoff calculation**
/// **Validates: Requirements 11.1**
library;

import 'dart:math';

import 'package:beadline/services/connection_manager.dart';
import 'package:flutter_test/flutter_test.dart';

/// Generator helpers for exponential backoff property tests.
class _BackoffGenerators {
  static final Random _random = Random();

  /// Generate a random non-negative attempt number in the range [0, max].
  static int randomAttempt({int max = 100}) => _random.nextInt(max + 1);
}

/// Reference implementation of the expected backoff formula.
///
/// Uses `BigInt` to avoid integer overflow for large attempt values.
/// Formula: `min(2^n * 1000, 30000)`.
int _expectedBackoff(int attempt) {
  const baseDelayMs = 1000;
  const maxDelayMs = 30000;

  if (attempt < 0) return baseDelayMs;

  // Use BigInt to compute 2^attempt safely for large values.
  final power = BigInt.two.pow(attempt);
  final delay = power * BigInt.from(baseDelayMs);

  if (delay >= BigInt.from(maxDelayMs)) return maxDelayMs;
  return delay.toInt();
}

void main() {
  group('Exponential Backoff Calculation Property Tests (Task 7.2)', () {
    // ========================================================================
    // Feature: library-sharing, Property 17: Exponential backoff calculation
    // **Validates: Requirements 11.1**
    //
    // For any reconnection attempt number n (0-indexed, non-negative integer),
    // the computed backoff delay should equal min(2^n * 1000, 30000)
    // milliseconds. Attempt 0 = 1000ms, attempt 1 = 2000ms, ...,
    // attempt 5+ = 30000ms.
    // ========================================================================

    test(
      'Property 17: computeBackoff(n) equals min(2^n * 1000, 30000) for random non-negative n',
      () {
        const iterations = 200;

        for (var i = 0; i < iterations; i++) {
          final attempt = _BackoffGenerators.randomAttempt();
          final actual = ConnectionManager.computeBackoff(attempt);
          final expected = _expectedBackoff(attempt);

          expect(
            actual,
            equals(expected),
            reason:
                'Iteration $i: computeBackoff($attempt) should be '
                '$expected ms but got $actual ms',
          );
        }
      },
    );

    test(
      'Property 17: backoff is always between baseDelayMs and maxDelayMs for non-negative attempts',
      () {
        const iterations = 200;

        for (var i = 0; i < iterations; i++) {
          final attempt = _BackoffGenerators.randomAttempt();
          final actual = ConnectionManager.computeBackoff(attempt);

          expect(
            actual,
            greaterThanOrEqualTo(ConnectionManager.baseDelayMs),
            reason:
                'Iteration $i: computeBackoff($attempt) = $actual ms '
                'should be >= ${ConnectionManager.baseDelayMs} ms',
          );

          expect(
            actual,
            lessThanOrEqualTo(ConnectionManager.maxDelayMs),
            reason:
                'Iteration $i: computeBackoff($attempt) = $actual ms '
                'should be <= ${ConnectionManager.maxDelayMs} ms',
          );
        }
      },
    );

    test(
      'Property 17: backoff is monotonically non-decreasing with attempt number',
      () {
        const iterations = 200;

        for (var i = 0; i < iterations; i++) {
          final attempt = _BackoffGenerators.randomAttempt(max: 99);
          final current = ConnectionManager.computeBackoff(attempt);
          final next = ConnectionManager.computeBackoff(attempt + 1);

          expect(
            next,
            greaterThanOrEqualTo(current),
            reason:
                'Iteration $i: computeBackoff(${attempt + 1}) = $next ms '
                'should be >= computeBackoff($attempt) = $current ms '
                '(monotonically non-decreasing)',
          );
        }
      },
    );

    test(
      'Property 17: large attempt values (overflow territory) are capped at maxDelayMs',
      () {
        // Specifically test values where 2^n would overflow a 64-bit integer.
        const largeAttempts = [15, 20, 30, 50, 63, 64, 100];

        for (final attempt in largeAttempts) {
          final actual = ConnectionManager.computeBackoff(attempt);

          expect(
            actual,
            equals(ConnectionManager.maxDelayMs),
            reason:
                'computeBackoff($attempt) should be capped at '
                '${ConnectionManager.maxDelayMs} ms (2^$attempt overflows or '
                'exceeds cap)',
          );
        }
      },
    );
  });
}
