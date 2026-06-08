import 'package:beadline/services/playback_sync_manager.dart';
import 'package:fast_check/fast_check.dart';
import 'package:flutter_test/flutter_test.dart';

/// Property 14: Playback drift detection.
///
/// For any pair of server position and local position (both non-negative
/// durations), the drift detection function should return `true` (needs
/// re-sync) if and only if the absolute difference between the two positions
/// exceeds 2 seconds.
///
/// Validates: Requirements 7.6
void main() {
  group('PlaybackSyncManager', () {
    Generator<int> arbPositionMs() =>
        Generator.integer(min: 0, max: 1000000); // 0 to ~16 minutes

    test('Feature: library-sharing, Property 14: Playback drift detection', () {
      check(
        Generator.combine2(
          arbPositionMs(),
          arbPositionMs(),
          (serverMs, localMs) => (serverMs: serverMs, localMs: localMs),
        ),
        (input) {
          final serverPos = Duration(milliseconds: input.serverMs);
          final localPos = Duration(milliseconds: input.localMs);

          final manager = PlaybackSyncManager();
          manager.setMode(SyncMode.listenTogether);

          final needsSync = manager.checkDrift(serverPos, localPos);
          final diff = (serverPos - localPos).abs();

          // Should need sync iff difference > 2 seconds
          expect(needsSync, diff > const Duration(seconds: 2),
              reason: 'diff=${diff.inMilliseconds}ms, server=${input.serverMs}, local=${input.localMs}');
        },
        iterations: 200,
      );
    });

    test('Feature: library-sharing, Property 14b: No drift within threshold', () {
      final manager = PlaybackSyncManager();
      manager.setMode(SyncMode.listenTogether);

      // Within 2 seconds → no re-sync needed
      expect(manager.checkDrift(const Duration(seconds: 5), const Duration(seconds: 6)), false);
      expect(manager.checkDrift(const Duration(seconds: 5), const Duration(seconds: 7)), false);
      expect(manager.checkDrift(const Duration(seconds: 5), const Duration(seconds: 3)), false);

      // Beyond 2 seconds → re-sync needed
      expect(manager.checkDrift(const Duration(seconds: 5), const Duration(seconds: 8)), true);
      expect(manager.checkDrift(const Duration(seconds: 5), const Duration(seconds: 2)), true);
    });
  });
}
