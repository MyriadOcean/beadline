import 'package:freezed_annotation/freezed_annotation.dart';

part 'sharing_session.freezed.dart';
part 'sharing_session.g.dart';

/// The mode of a sharing session.
enum SessionMode {
  /// Standard sharing — browse and stream remote library.
  normal,

  /// Synchronized playback across all participants.
  listenTogether,

  /// One device renders playback on a shared screen while others manage the queue.
  ktv,
}

/// The connection state of a sharing session.
enum ConnectionState {
  /// Initial connection attempt in progress.
  connecting,

  /// Successfully connected and active.
  connected,

  /// Connection lost, attempting automatic reconnection.
  reconnecting,

  /// Fully disconnected (manual or after reconnection timeout).
  disconnected,
}

/// An active sharing session between a client and a server.
///
/// Tracks the session token, the connected device identity, when the
/// connection was established, the current session mode, and the
/// connection state.
@freezed
abstract class SharingSession with _$SharingSession {
  const factory SharingSession({
    required String sessionToken,
    required String deviceId,
    required String deviceName,
    required DateTime connectedAt,
    required SessionMode mode,
    required ConnectionState connectionState,
  }) = _SharingSession;

  factory SharingSession.fromJson(Map<String, dynamic> json) =>
      _$SharingSessionFromJson(json);
}
