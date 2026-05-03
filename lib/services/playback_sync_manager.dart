import '../models/sharing_protocol.dart';

/// Sync mode for sharing sessions.
enum SyncMode { none, listenTogether, ktv }

/// Manages playback synchronization between the shared server and local client.
///
/// In Listen Together and KTV modes, the server broadcasts playback state,
/// and the client applies it to stay in sync. Drift beyond 2 seconds triggers
/// automatic re-synchronization.
class PlaybackSyncManager {
  SyncMode _mode = SyncMode.none;
  Duration _lastSyncPosition = Duration.zero;

  /// Current sync mode.
  SyncMode get mode => _mode;

  /// Apply a playback sync message from the server.
  /// Returns `true` if a re-sync seek is needed.
  bool applySyncState(PlaybackSync sync, Duration localPosition) {
    if (_mode == SyncMode.none) return false;

    final serverPosition = Duration(milliseconds: sync.positionMs);
    _lastSyncPosition = serverPosition;
    return checkDrift(serverPosition, localPosition);
  }

  /// Check drift and return `true` if the client position differs from the
  /// server position by more than 2 seconds.
  bool checkDrift(Duration serverPosition, Duration localPosition) {
    final diff = (serverPosition - localPosition).abs();
    return diff > const Duration(seconds: 2);
  }

  /// Enter a sync mode.
  void setMode(SyncMode newMode) {
    _mode = newMode;
  }

  /// The last known server position from sync messages.
  Duration get lastSyncPosition => _lastSyncPosition;
}
