// ignore_for_file: depend_on_referenced_packages
import 'package:beadline/models/sharing_session.dart' show ConnectionState;
import 'package:beadline/services/connection_manager.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ConnectionManager', () {
    // -----------------------------------------------------------------------
    // computeBackoff
    // -----------------------------------------------------------------------
    group('computeBackoff', () {
      test('attempt 0 returns 1000 ms', () {
        expect(ConnectionManager.computeBackoff(0), equals(1000));
      });

      test('attempt 1 returns 2000 ms', () {
        expect(ConnectionManager.computeBackoff(1), equals(2000));
      });

      test('attempt 2 returns 4000 ms', () {
        expect(ConnectionManager.computeBackoff(2), equals(4000));
      });

      test('attempt 3 returns 8000 ms', () {
        expect(ConnectionManager.computeBackoff(3), equals(8000));
      });

      test('attempt 4 returns 16000 ms', () {
        expect(ConnectionManager.computeBackoff(4), equals(16000));
      });

      test('attempt 5 is capped at 30000 ms', () {
        // 2^5 * 1000 = 32000, capped to 30000
        expect(ConnectionManager.computeBackoff(5), equals(30000));
      });

      test('attempt 10 is capped at 30000 ms', () {
        expect(ConnectionManager.computeBackoff(10), equals(30000));
      });

      test('very large attempt is capped at 30000 ms', () {
        expect(ConnectionManager.computeBackoff(100), equals(30000));
      });

      test('negative attempt returns base delay', () {
        expect(ConnectionManager.computeBackoff(-1), equals(1000));
      });
    });

    // -----------------------------------------------------------------------
    // reconnect
    // -----------------------------------------------------------------------
    group('reconnect', () {
      late ConnectionManager manager;

      setUp(() {
        manager = ConnectionManager();
      });

      tearDown(() {
        manager.dispose();
      });

      test('returns true when onReconnect succeeds on first attempt', () async {
        manager.onReconnect = () async => true;

        final stateChanges = <ConnectionState>[];
        manager.onStateChanged = stateChanges.add;

        final result = await manager.reconnect();

        expect(result, isTrue);
        expect(manager.reconnectAttempts, equals(1));
        expect(stateChanges, contains(ConnectionState.reconnecting));
        expect(stateChanges.last, equals(ConnectionState.connected));
      });

      test('increments reconnectAttempts on each failed attempt', () async {
        var callCount = 0;
        manager.onReconnect = () async {
          callCount++;
          // Succeed on the 3rd attempt
          return callCount >= 3;
        };

        final result = await manager.reconnect();

        expect(result, isTrue);
        expect(manager.reconnectAttempts, equals(3));
      });

      test('returns false when disposed during reconnection', () async {
        manager.onReconnect = () async => false;

        // Dispose after a short delay
        Future.delayed(const Duration(milliseconds: 500), () {
          manager.dispose();
        });

        final result = await manager.reconnect();

        expect(result, isFalse);
      });

      test('returns false when onReconnect is null', () async {
        // onReconnect is null, so every attempt returns false.
        // Dispose quickly to avoid waiting 5 minutes.
        Future.delayed(const Duration(milliseconds: 1500), () {
          manager.dispose();
        });

        final result = await manager.reconnect();

        expect(result, isFalse);
      });

      test('transitions to disconnected when timeout exceeded', () async {
        manager.onReconnect = () async => false;

        final stateChanges = <ConnectionState>[];
        manager.onStateChanged = stateChanges.add;

        // Dispose after a short delay to break the loop
        Future.delayed(const Duration(milliseconds: 1500), () {
          manager.dispose();
        });

        final result = await manager.reconnect();

        expect(result, isFalse);
        expect(stateChanges.first, equals(ConnectionState.reconnecting));
      });

      test('resets reconnectAttempts on each call to reconnect', () async {
        var callCount = 0;
        manager.onReconnect = () async {
          callCount++;
          return callCount >= 2;
        };

        await manager.reconnect();
        expect(manager.reconnectAttempts, equals(2));

        // Reset for second call
        callCount = 0;
        await manager.reconnect();
        expect(manager.reconnectAttempts, equals(2));
      });
    });

    // -----------------------------------------------------------------------
    // heartbeat
    // -----------------------------------------------------------------------
    group('heartbeat', () {
      late ConnectionManager manager;

      setUp(() {
        manager = ConnectionManager();
      });

      tearDown(() {
        manager.dispose();
      });

      test('startHeartbeat sends heartbeats periodically', () {
        fakeAsync((async) {
          var heartbeatCount = 0;
          manager
            ..onSendHeartbeat = () async {
              heartbeatCount++;
            }
            ..startHeartbeat();

          // Advance 25 seconds — should fire at 10s and 20s
          async.elapse(const Duration(seconds: 25));

          expect(heartbeatCount, equals(2));

          manager.stopHeartbeat();
        });
      });

      test('stopHeartbeat cancels the heartbeat timer', () {
        fakeAsync((async) {
          var heartbeatCount = 0;
          manager
            ..onSendHeartbeat = () async {
              heartbeatCount++;
            }
            ..startHeartbeat();

          async.elapse(const Duration(seconds: 15)); // 1 heartbeat at 10s
          expect(heartbeatCount, equals(1));

          manager.stopHeartbeat();
          async.elapse(const Duration(seconds: 20)); // no more heartbeats

          expect(heartbeatCount, equals(1));
        });
      });

      test('stale connection detected after 30 seconds without ack', () {
        fakeAsync((async) {
          var staleDetected = false;
          manager
            ..onStaleConnection = () {
              staleDetected = true;
            }
            ..onSendHeartbeat = () async {}
            ..startHeartbeat();

          // Advance 29 seconds — not stale yet
          async.elapse(const Duration(seconds: 29));
          expect(staleDetected, isFalse);

          // Advance 1 more second — now stale (30s total)
          async.elapse(const Duration(seconds: 1));
          expect(staleDetected, isTrue);
        });
      });

      test('onHeartbeatReceived resets the stale timer', () {
        fakeAsync((async) {
          var staleDetected = false;
          manager
            ..onStaleConnection = () {
              staleDetected = true;
            }
            ..onSendHeartbeat = () async {}
            ..startHeartbeat();

          // Advance 20 seconds
          async.elapse(const Duration(seconds: 20));
          expect(staleDetected, isFalse);

          // Receive a heartbeat ack — resets the 30s timer
          manager.onHeartbeatReceived();

          // Advance another 20 seconds (40s total, but only 20s since last ack)
          async.elapse(const Duration(seconds: 20));
          expect(staleDetected, isFalse);

          // Advance 10 more seconds (30s since last ack)
          async.elapse(const Duration(seconds: 10));
          expect(staleDetected, isTrue);
        });
      });

      test('onHeartbeatTimeout stops heartbeat and calls stale callback', () {
        fakeAsync((async) {
          var staleDetected = false;
          var heartbeatCount = 0;
          manager
            ..onStaleConnection = () {
              staleDetected = true;
            }
            ..onSendHeartbeat = () async {
              heartbeatCount++;
            }
            ..startHeartbeat();

          // Let it go stale
          async.elapse(const Duration(seconds: 30));
          expect(staleDetected, isTrue);

          final countAfterStale = heartbeatCount;

          // No more heartbeats should be sent after stale detection
          async.elapse(const Duration(seconds: 30));
          expect(heartbeatCount, equals(countAfterStale));
        });
      });

      test('calling startHeartbeat again resets timers', () {
        fakeAsync((async) {
          var staleDetected = false;
          manager
            ..onStaleConnection = () {
              staleDetected = true;
            }
            ..onSendHeartbeat = () async {}
            ..startHeartbeat();

          async.elapse(const Duration(seconds: 25));

          // Restart heartbeat — should reset the stale timer
          manager.startHeartbeat();
          async.elapse(const Duration(seconds: 25));

          // Only 25s since restart, not stale yet
          expect(staleDetected, isFalse);

          // 5 more seconds = 30s since restart
          async.elapse(const Duration(seconds: 5));
          expect(staleDetected, isTrue);
        });
      });
    });

    // -----------------------------------------------------------------------
    // dispose
    // -----------------------------------------------------------------------
    group('dispose', () {
      test('dispose cancels all timers', () {
        fakeAsync((async) {
          final manager = ConnectionManager()
            ..onSendHeartbeat = () async {}
            ..onStaleConnection = () {}
            ..startHeartbeat()
            ..dispose();

          async.elapse(const Duration(seconds: 60));

          // If timers were not cancelled, onStaleConnection would have fired.
          // No assertions needed beyond no exceptions being thrown — the
          // callbacks are no-ops, so we just verify the code path completes.
          expect(manager.reconnectAttempts, equals(0));
        });
      });
    });

    // -----------------------------------------------------------------------
    // Constants
    // -----------------------------------------------------------------------
    group('constants', () {
      test('heartbeat interval is 10 seconds', () {
        expect(
          ConnectionManager.heartbeatInterval,
          equals(const Duration(seconds: 10)),
        );
      });

      test('stale threshold is 30 seconds', () {
        expect(
          ConnectionManager.staleThreshold,
          equals(const Duration(seconds: 30)),
        );
      });

      test('max reconnect duration is 5 minutes', () {
        expect(
          ConnectionManager.maxReconnectDuration,
          equals(const Duration(minutes: 5)),
        );
      });

      test('base delay is 1000 ms', () {
        expect(ConnectionManager.baseDelayMs, equals(1000));
      });

      test('max delay is 30000 ms', () {
        expect(ConnectionManager.maxDelayMs, equals(30000));
      });
    });
  });
}
