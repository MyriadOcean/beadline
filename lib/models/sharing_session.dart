import 'package:json_annotation/json_annotation.dart';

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
@JsonSerializable()
class SharingSession {
  const SharingSession({
    required this.sessionToken,
    required this.deviceId,
    required this.deviceName,
    required this.connectedAt,
    required this.mode,
    required this.connectionState,
  });

  factory SharingSession.fromJson(Map<String, dynamic> json) =>
      _$SharingSessionFromJson(json);

  /// Unique token identifying this session.
  final String sessionToken;

  /// Unique identifier of the connected device.
  final String deviceId;

  /// Human-readable name of the connected device.
  final String deviceName;

  /// When this session was established.
  final DateTime connectedAt;

  /// The current session mode.
  final SessionMode mode;

  /// The current connection state.
  final ConnectionState connectionState;

  Map<String, dynamic> toJson() => _$SharingSessionToJson(this);

  SharingSession copyWith({
    String? sessionToken,
    String? deviceId,
    String? deviceName,
    DateTime? connectedAt,
    SessionMode? mode,
    ConnectionState? connectionState,
  }) {
    return SharingSession(
      sessionToken: sessionToken ?? this.sessionToken,
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      connectedAt: connectedAt ?? this.connectedAt,
      mode: mode ?? this.mode,
      connectionState: connectionState ?? this.connectionState,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SharingSession &&
          runtimeType == other.runtimeType &&
          sessionToken == other.sessionToken &&
          deviceId == other.deviceId &&
          deviceName == other.deviceName &&
          connectedAt == other.connectedAt &&
          mode == other.mode &&
          connectionState == other.connectionState;

  @override
  int get hashCode => Object.hash(
        sessionToken,
        deviceId,
        deviceName,
        connectedAt,
        mode,
        connectionState,
      );

  @override
  String toString() => 'SharingSession('
      'sessionToken: $sessionToken, '
      'deviceId: $deviceId, '
      'deviceName: $deviceName, '
      'connectedAt: $connectedAt, '
      'mode: $mode, '
      'connectionState: $connectionState)';
}
