import 'dart:async';

import '../models/sharing_session.dart' show ConnectionState;

/// Callback signature for sending a heartbeat message over the connection.
typedef SendHeartbeatCallback = Future<void> Function();

/// Callback signature for attempting to re-establish the WebSocket connection.
///
/// Returns `true` if the connection was successfully re-established.
typedef ReconnectCallback = Future<bool> Function();

/// Callback signature for notifying listeners of connection state changes.
typedef ConnectionStateCallback = void Function(ConnectionState state);

/// Callback signature for handling a stale connection (heartbeat timeout).
typedef StaleConnectionCallback = void Function();

/// Manages connection resilience for a sharing session.
///
/// Responsibilities:
/// - Exponential backoff for reconnection attempts (1 s → 30 s cap).
/// - Automatic reconnection with a 5-minute overall timeout.
/// - Periodic heartbeat sending (every 10 seconds).
/// - Stale connection detection (no heartbeat response for 30 seconds).
///
/// The manager does **not** own the WebSocket itself. Instead it delegates
/// actual I/O through callbacks so that it remains a pure coordination
/// service that is easy to test.
class ConnectionManager {
  ConnectionManager({
    this.onSendHeartbeat,
    this.onReconnect,
    this.onStateChanged,
    this.onStaleConnection,
  });

  // ---------------------------------------------------------------------------
  // Callbacks (injected by the owner, e.g. SharingServer / SharingClient)
  // ---------------------------------------------------------------------------

  /// Called when a heartbeat message should be sent.
  SendHeartbeatCallback? onSendHeartbeat;

  /// Called when a reconnection attempt should be made.
  ReconnectCallback? onReconnect;

  /// Called when the connection state changes.
  ConnectionStateCallback? onStateChanged;

  /// Called when a stale connection is detected (no heartbeat ack for 30 s).
  StaleConnectionCallback? onStaleConnection;

  // ---------------------------------------------------------------------------
  // Constants
  // ---------------------------------------------------------------------------

  /// Base delay for the first reconnection attempt (1 second).
  static const int baseDelayMs = 1000;

  /// Maximum delay between reconnection attempts (30 seconds).
  static const int maxDelayMs = 30000;

  /// Maximum total time allowed for reconnection attempts (5 minutes).
  static const Duration maxReconnectDuration = Duration(minutes: 5);

  /// Interval between heartbeat messages.
  static const Duration heartbeatInterval = Duration(seconds: 10);

  /// Duration after which a connection is considered stale if no heartbeat
  /// acknowledgement has been received.
  static const Duration staleThreshold = Duration(seconds: 30);

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------

  int _reconnectAttempts = 0;

  /// The number of reconnection attempts made during the current reconnection
  /// cycle.
  int get reconnectAttempts => _reconnectAttempts;

  Timer? _heartbeatTimer;
  Timer? _staleTimer;
  bool _disposed = false;

  // ---------------------------------------------------------------------------
  // Exponential backoff
  // ---------------------------------------------------------------------------

  /// Compute the backoff delay in milliseconds for the given [attempt] number
  /// (0-indexed).
  ///
  /// Formula: `min(2^attempt * 1000, 30000)`.
  ///
  /// Examples:
  /// - attempt 0 → 1 000 ms
  /// - attempt 1 → 2 000 ms
  /// - attempt 2 → 4 000 ms
  /// - attempt 3 → 8 000 ms
  /// - attempt 4 → 16 000 ms
  /// - attempt 5+ → 30 000 ms (capped)
  static int computeBackoff(int attempt) {
    if (attempt < 0) return baseDelayMs;
    // Use bit-shift for 2^attempt, but clamp to avoid overflow for large
    // attempt values. For attempt >= 15, 2^15 * 1000 = 32 768 000 which
    // already exceeds maxDelayMs, so we can short-circuit.
    if (attempt >= 15) return maxDelayMs;
    final delay = (1 << attempt) * baseDelayMs;
    return delay < maxDelayMs ? delay : maxDelayMs;
  }

  // ---------------------------------------------------------------------------
  // Reconnection
  // ---------------------------------------------------------------------------

  /// Attempt to reconnect using exponential backoff.
  ///
  /// Returns `true` if reconnection succeeded within the 5-minute window,
  /// `false` if the timeout was exceeded or the manager was disposed.
  ///
  /// Each attempt calls [onReconnect]; if it returns `true` the session is
  /// restored and the method returns immediately. Otherwise the manager waits
  /// for the computed backoff delay before trying again.
  Future<bool> reconnect() async {
    _reconnectAttempts = 0;
    onStateChanged?.call(ConnectionState.reconnecting);

    final deadline = DateTime.now().add(maxReconnectDuration);

    while (DateTime.now().isBefore(deadline) && !_disposed) {
      final delayMs = computeBackoff(_reconnectAttempts);
      await Future<void>.delayed(Duration(milliseconds: delayMs));

      if (_disposed) return false;
      if (DateTime.now().isAfter(deadline)) break;

      _reconnectAttempts++;

      final success = await (onReconnect?.call() ?? Future.value(false));
      if (success) {
        onStateChanged?.call(ConnectionState.connected);
        return true;
      }
    }

    // Timed out — mark as disconnected.
    onStateChanged?.call(ConnectionState.disconnected);
    return false;
  }

  // ---------------------------------------------------------------------------
  // Heartbeat
  // ---------------------------------------------------------------------------

  /// Start sending heartbeat messages at [heartbeatInterval].
  ///
  /// Also starts the stale-connection timer. Call [onHeartbeatReceived] each
  /// time a heartbeat acknowledgement arrives to reset the stale timer.
  void startHeartbeat() {
    stopHeartbeat();
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) {
      onSendHeartbeat?.call();
    });
    _resetStaleTimer();
  }

  /// Stop the heartbeat and stale-connection timers.
  void stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _staleTimer?.cancel();
    _staleTimer = null;
  }

  /// Notify the manager that a heartbeat acknowledgement was received.
  ///
  /// This resets the stale-connection timer.
  void onHeartbeatReceived() {
    _resetStaleTimer();
  }

  /// Called when the stale-connection timer fires (no heartbeat ack for
  /// [staleThreshold]).
  void onHeartbeatTimeout() {
    stopHeartbeat();
    onStaleConnection?.call();
  }

  // ---------------------------------------------------------------------------
  // Disposal
  // ---------------------------------------------------------------------------

  /// Release all timers and mark the manager as disposed.
  void dispose() {
    _disposed = true;
    stopHeartbeat();
  }

  // ---------------------------------------------------------------------------
  // Internal
  // ---------------------------------------------------------------------------

  void _resetStaleTimer() {
    _staleTimer?.cancel();
    _staleTimer = Timer(staleThreshold, onHeartbeatTimeout);
  }
}
