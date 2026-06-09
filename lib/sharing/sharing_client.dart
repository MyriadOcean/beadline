import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/beadline_url.dart';
import '../models/metadata.dart';
import '../models/playback_preferences.dart';
import '../models/remote_song_unit.dart';
import '../models/sharing_protocol.dart';
import '../models/sharing_session.dart';
import '../models/source_collection.dart';
import 'connection_manager.dart';

/// The protocol version used by this client.
const String clientProtocolVersion = '1.0';

/// Manages a WebSocket-based sharing client connection.
///
/// Responsibilities:
/// - Connect to a sharing server via `beadline://` URL.
/// - Perform the handshake flow (send [HandshakeRequest], receive
///   [HandshakeAck] or [ConnectionDenied]).
/// - Dispatch incoming [SharingMessage]s via the [messages] stream.
/// - Maintain [connectionState] and [remoteCatalog] as [ValueNotifier]s.
/// - Wire [ConnectionManager] for heartbeat and reconnection.
class SharingClient {
  SharingClient({
    required ConnectionManager connectionManager,
    String deviceName = 'Beadline Client',
    String deviceId = 'default-device-id',
  })  : _connectionManager = connectionManager,
        _deviceName = deviceName,
        _deviceId = deviceId;

  // ---------------------------------------------------------------------------
  // Dependencies
  // ---------------------------------------------------------------------------

  final ConnectionManager _connectionManager;
  final String _deviceName;
  final String _deviceId;

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------

  WebSocket? _webSocket;
  StreamSubscription<dynamic>? _wsSubscription;
  BeadlineUrl? _serverUrl;
  SharingSession? _session;

  final ValueNotifier<ConnectionState> _connectionState =
      ValueNotifier<ConnectionState>(ConnectionState.disconnected);

  final ValueNotifier<List<RemoteSongUnit>> _remoteCatalog =
      ValueNotifier<List<RemoteSongUnit>>([]);

  final StreamController<SharingMessage> _messageController =
      StreamController<SharingMessage>.broadcast();

  // ---------------------------------------------------------------------------
  // Public API — Observables
  // ---------------------------------------------------------------------------

  /// Current connection state.
  ValueNotifier<ConnectionState> get connectionState => _connectionState;

  /// Stream of incoming protocol messages from the server.
  Stream<SharingMessage> get messages => _messageController.stream;

  /// The remote catalog of Song Units received from the server.
  ValueNotifier<List<RemoteSongUnit>> get remoteCatalog => _remoteCatalog;

  /// The current session, or `null` if not connected.
  SharingSession? get session => _session;

  /// The beadline:// URL of the currently connected server, or null.
  String? get connectedServerUrl => _serverUrl?.toUrlString();

  // ---------------------------------------------------------------------------
  // Public API — Connection
  // ---------------------------------------------------------------------------

  /// Connect to a sharing server via a `beadline://` URL.
  ///
  /// Parses the URL, establishes a WebSocket connection, and performs the
  /// handshake. Returns the [SharingSession] on success.
  ///
  /// Throws [FormatException] if the URL is invalid.
  /// Throws [StateError] if the connection is denied by the server.
  /// Throws [WebSocketException] or [SocketException] on network errors.
  Future<SharingSession> connect(String beadlineUrl) async {
    // Parse the beadline:// URL.
    final parsedUrl = BeadlineUrl.parse(beadlineUrl);
    _serverUrl = parsedUrl;

    _connectionState.value = ConnectionState.connecting;

    try {
      final wsUrl = 'ws://${parsedUrl.host}:${parsedUrl.port}';
      _webSocket = await WebSocket.connect(wsUrl);
      _setupWebSocketListener();

      // Perform handshake.
      final session = await _performHandshake();
      _session = session;

      _connectionState.value = ConnectionState.connected;

      // Wire ConnectionManager for heartbeat and reconnection.
      _wireConnectionManager();
      _connectionManager.startHeartbeat();

      // Request the remote catalog
      await send(const CatalogRequest());

      return session;
    } catch (e) {
      _connectionState.value = ConnectionState.disconnected;
      await _cleanupWebSocket();
      rethrow;
    }
  }

  /// Disconnect from the current session.
  Future<void> disconnect() async {
    _connectionManager.stopHeartbeat();
    await _cleanupWebSocket();
    _session = null;
    _serverUrl = null;
    _remoteCatalog.value = [];
    _connectionState.value = ConnectionState.disconnected;
  }

  /// Send a protocol message to the server.
  Future<void> send(SharingMessage message) async {
    if (_webSocket == null) return;
    try {
      _webSocket!.add(jsonEncode(message.toJson()));
    } catch (e) {
      debugPrint('SharingClient: Failed to send message: $e');
    }
  }

  /// Dispose the client and release all resources.
  void dispose() {
    _connectionManager.dispose();
    _wsSubscription?.cancel();
    _webSocket?.close();
    _messageController.close();
    _connectionState.dispose();
    _remoteCatalog.dispose();
  }

  // ---------------------------------------------------------------------------
  // Handshake
  // ---------------------------------------------------------------------------

  /// Perform the handshake with the server.
  ///
  /// Sends a [HandshakeRequest] and waits for either a [HandshakeAck]
  /// (success) or [ConnectionDenied] (failure).
  Future<SharingSession> _performHandshake() async {
    // Send handshake request.
    await send(HandshakeRequest(
      version: clientProtocolVersion,
      deviceName: _deviceName,
      deviceId: _deviceId,
    ));

    // Wait for the handshake response.
    final completer = Completer<SharingSession>();

    late StreamSubscription<SharingMessage> sub;
    sub = messages.listen((message) {
      if (completer.isCompleted) return;

      switch (message) {
        case HandshakeAck():
          sub.cancel();
          completer.complete(SharingSession(
            sessionToken: message.sessionToken,
            deviceId: _deviceId,
            deviceName: _deviceName,
            connectedAt: DateTime.now().toUtc(),
            mode: SessionMode.normal,
            connectionState: ConnectionState.connected,
          ));
        case ConnectionDenied():
          sub.cancel();
          completer.completeError(
            StateError('Connection denied: ${message.reason}'),
          );
        default:
          break; // Ignore other messages during handshake.
      }
    });

    // Timeout after 10 seconds.
    final timer = Timer(const Duration(seconds: 10), () {
      if (!completer.isCompleted) {
        sub.cancel();
        completer.completeError(
          TimeoutException('Handshake timed out after 10 seconds'),
        );
      }
    });

    try {
      return await completer.future;
    } finally {
      timer.cancel();
    }
  }

  // ---------------------------------------------------------------------------
  // WebSocket listener
  // ---------------------------------------------------------------------------

  void _setupWebSocketListener() {
    _wsSubscription = _webSocket!.listen(
      _onWebSocketData,
      onDone: _onWebSocketDone,
      onError: _onWebSocketError,
    );
  }

  void _onWebSocketData(dynamic data) {
    Map<String, dynamic> json;
    try {
      json = jsonDecode(data as String) as Map<String, dynamic>;
    } catch (e) {
      debugPrint('SharingClient: Failed to parse message: $e');
      return;
    }

    final message = SharingMessage.fromJson(json);
    if (message == null) {
      // Unrecognized message type — ignore and log warning (Req 12.4).
      final type = json['type'];
      debugPrint('SharingClient: Ignoring unrecognized message type: $type');
      return;
    }

    // Handle specific message types internally before dispatching.
    _handleInternalMessage(message);

    // Dispatch to the public messages stream.
    _messageController.add(message);
  }

  void _onWebSocketDone() {
    if (_connectionState.value == ConnectionState.connected) {
      // Unexpected disconnect — attempt reconnection.
      _attemptReconnection();
    }
  }

  void _onWebSocketError(dynamic error) {
    debugPrint('SharingClient: WebSocket error: $error');
    if (_connectionState.value == ConnectionState.connected) {
      _attemptReconnection();
    }
  }

  // ---------------------------------------------------------------------------
  // Internal message handling
  // ---------------------------------------------------------------------------

  void _handleInternalMessage(SharingMessage message) {
    switch (message) {
      case CatalogResponse():
        _updateCatalog(message.songUnits);
      case CatalogUpdate():
        _updateCatalog(message.songUnits);
      case Heartbeat():
        // Respond to heartbeat with ack.
        send(HeartbeatAck(timestamp: message.timestamp));
        _connectionManager.onHeartbeatReceived();
      case HeartbeatAck():
        _connectionManager.onHeartbeatReceived();
      case SessionModeChange():
        _updateSessionMode(message.mode);
      default:
        break;
    }
  }

  void _updateCatalog(List<Map<String, dynamic>> songUnitJsonList) {
    try {
      final units = <RemoteSongUnit>[];
      for (final json in songUnitJsonList) {
        try {
          units.add(RemoteSongUnit.fromJson(json));
        } catch (_) {
          // The server may send raw SongUnit JSON without remote-specific
          // fields. Wrap it as a RemoteSongUnit with defaults.
          try {
            units.add(RemoteSongUnit(
              id: json['id'] as String? ?? '',
              metadata: Metadata.fromJson(
                json['metadata'] as Map<String, dynamic>? ?? const {},
              ),
              sources: json['sources'] != null
                  ? SourceCollection.fromJson(
                      json['sources'] as Map<String, dynamic>,
                    )
                  : const SourceCollection(),
              originUserId: json['originUserId'] as String? ?? '',
              originServerUrl: json['originServerUrl'] as String? ?? '',
              offlineSavePermitted:
                  json['offlineSavePermitted'] as bool? ?? false,
              tagIds: (json['tagIds'] as List<dynamic>?)
                      ?.map((e) => e as String)
                      .toList() ??
                  const [],
              preferences: json['preferences'] != null
                  ? PlaybackPreferences.fromJson(
                      json['preferences'] as Map<String, dynamic>,
                    )
                  : const PlaybackPreferences(),
            ));
          } catch (e) {
            debugPrint(
              'SharingClient: Skipping unparseable catalog entry: $e',
            );
          }
        }
      }
      _remoteCatalog.value = units;
    } catch (e) {
      debugPrint('SharingClient: Failed to parse catalog: $e');
    }
  }

  void _updateSessionMode(SessionMode mode) {
    if (_session != null) {
      _session = _session!.copyWith(mode: mode);
    }
  }

  // ---------------------------------------------------------------------------
  // ConnectionManager wiring
  // ---------------------------------------------------------------------------

  void _wireConnectionManager() {
    _connectionManager
      ..onSendHeartbeat = () async {
        await send(
          Heartbeat(timestamp: DateTime.now().toUtc().toIso8601String()),
        );
      }
      ..onReconnect = _tryReconnect
      ..onStateChanged = (state) {
        _connectionState.value = state;
      }
      ..onStaleConnection = () {
        debugPrint('SharingClient: Stale connection detected');
        _attemptReconnection();
      };
  }

  Future<void> _attemptReconnection() async {
    if (_connectionState.value == ConnectionState.reconnecting) return;
    if (_serverUrl == null) return;

    _connectionState.value = ConnectionState.reconnecting;
    _connectionManager.stopHeartbeat();

    final success = await _connectionManager.reconnect();
    if (!success) {
      _connectionState.value = ConnectionState.disconnected;
      _remoteCatalog.value = [];
    }
  }

  Future<bool> _tryReconnect() async {
    if (_serverUrl == null) return false;

    try {
      await _cleanupWebSocket();

      final wsUrl = 'ws://${_serverUrl!.host}:${_serverUrl!.port}';
      _webSocket = await WebSocket.connect(wsUrl);
      _setupWebSocketListener();

      // Re-perform handshake.
      final session = await _performHandshake();
      _session = session;

      _connectionManager.startHeartbeat();
      return true;
    } catch (e) {
      debugPrint('SharingClient: Reconnection attempt failed: $e');
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Cleanup
  // ---------------------------------------------------------------------------

  Future<void> _cleanupWebSocket() async {
    await _wsSubscription?.cancel();
    _wsSubscription = null;

    try {
      await _webSocket?.close();
    } catch (_) {
      // WebSocket may already be closed.
    }
    _webSocket = null;
  }
}
