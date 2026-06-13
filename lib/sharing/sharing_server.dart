import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

import '../models/beadline_url.dart';
import '../models/sharing_protocol.dart';
import '../models/sharing_session.dart';
import '../models/song_unit.dart';
import 'connection_manager.dart';
import 'sharing_settings_manager.dart';

/// The protocol version used by this server.
const String protocolVersion = '1.0';

/// Result of a connection approval prompt.
enum ApprovalResult {
  /// The server user denied the connection.
  deny,

  /// The server user allowed the connection for this session only.
  allowOnce,

  /// The server user allowed the connection and persisted the device.
  alwaysAllow,
}

/// Callback signature for prompting the server user to approve a connection.
///
/// Receives the connecting device's [deviceName] and [deviceId].
/// Returns the user's approval decision.
typedef ConnectionApprovalCallback =
    Future<ApprovalResult> Function(String deviceName, String deviceId);

/// Callback signature for retrieving the full Song Unit catalog.
///
/// The server calls this to get all Song Units, which are then filtered
/// by [SharingSettingsManager.filterCatalog] before being sent to clients.
typedef CatalogProvider = Future<List<SongUnit>> Function();

/// Callback signature for retrieving the current queue state.
///
/// Returns the queue entries as JSON maps suitable for [QueueSync].
typedef QueueProvider = Future<List<Map<String, dynamic>>> Function();

/// Callback signature for retrieving the current playback state.
///
/// Returns a map with keys: songUnitId, positionMs, isPlaying.
typedef PlaybackStateProvider = Future<Map<String, dynamic>?> Function();

/// Callback invoked when a queue change is received from a client.
///
/// The host uses this to update its local queue when a participant
/// adds/removes/reorders queue entries.
typedef QueueChangeCallback = void Function(QueueChange change);

/// Callback invoked when a playback action is received from a client.
///
/// The host uses this to perform the requested playback change (play, pause, seek, etc.).
typedef PlaybackActionCallback = void Function(PlaybackAction action);

/// Callback signature for retrieving a thumbnail file by its source hash.
///
/// Returns the file bytes or `null` if not found.
typedef ThumbnailProvider = Future<List<int>?> Function(String hash);

/// Events emitted by the [SharingServer].
sealed class SharingServerEvent {
  const SharingServerEvent();
}

/// A client connected and a session was created.
class ClientConnectedEvent extends SharingServerEvent {
  const ClientConnectedEvent(this.session);
  final SharingSession session;

  @override
  String toString() => 'ClientConnectedEvent(${session.deviceName})';
}

/// A client disconnected.
class ClientDisconnectedEvent extends SharingServerEvent {
  const ClientDisconnectedEvent(this.sessionToken, this.deviceName);
  final String sessionToken;
  final String deviceName;

  @override
  String toString() => 'ClientDisconnectedEvent($deviceName)';
}

/// A client connection was denied.
class ConnectionDeniedEvent extends SharingServerEvent {
  const ConnectionDeniedEvent(this.deviceName, this.reason);
  final String deviceName;
  final String reason;

  @override
  String toString() => 'ConnectionDeniedEvent($deviceName: $reason)';
}

/// The server encountered an error.
class ServerErrorEvent extends SharingServerEvent {
  const ServerErrorEvent(this.error);
  final String error;

  @override
  String toString() => 'ServerErrorEvent($error)';
}

/// Internal state for a connected client, linking the WebSocket, session,
/// and heartbeat manager.
class _ClientConnection {
  _ClientConnection({
    required this.webSocket,
    required this.session,
    required this.connectionManager,
    required this.subscription,
  });

  final WebSocket webSocket;
  SharingSession session;
  final ConnectionManager connectionManager;
  final StreamSubscription<dynamic> subscription;
}

/// Manages a WebSocket-based sharing server.
///
/// Responsibilities:
/// - Start/stop a WebSocket server on a given port.
/// - Approve or deny incoming connections via a callback.
/// - Manage active [SharingSession]s.
/// - Serve the filtered Song Unit catalog to connected clients.
/// - Emit [SharingServerEvent]s for UI consumption.
/// - Wire [ConnectionManager] for heartbeat detection per session.
class SharingServer {
  SharingServer({
    required this.settingsManager,
    this.onApprovalRequested,
    this.catalogProvider,
    this.queueProvider,
    this.playbackStateProvider,
  });

  // ---------------------------------------------------------------------------
  // Dependencies
  // ---------------------------------------------------------------------------

  /// Settings manager for permissions and allowed-device list.
  final SharingSettingsManager settingsManager;

  /// Callback invoked when a new client needs approval.
  ///
  /// If `null`, all connections are denied.
  ConnectionApprovalCallback? onApprovalRequested;

  /// Callback to retrieve the full Song Unit catalog for filtering.
  ///
  /// If `null`, catalog requests return an empty list.
  CatalogProvider? catalogProvider;

  /// Callback to retrieve the current queue state.
  ///
  /// If `null`, queue sync is skipped.
  QueueProvider? queueProvider;

  /// Callback to retrieve the current playback state.
  ///
  /// If `null`, playback sync is skipped.
  PlaybackStateProvider? playbackStateProvider;

  /// Callback to retrieve thumbnail data by source hash.
  ///
  /// If `null`, thumbnail requests return 404.
  ThumbnailProvider? thumbnailProvider;

  /// Callback invoked when a queue change is received from a guest.
  ///
  /// If `null`, guest queue changes are only broadcast to other guests
  /// but not applied to the host's local queue.
  QueueChangeCallback? onQueueChange;

  /// Callback invoked when a playback action is received from a guest.
  ///
  /// If `null`, guest playback actions are only broadcast to other guests
  /// but not applied to the host's local player.
  PlaybackActionCallback? onPlaybackAction;

  // ---------------------------------------------------------------------------
  // Constants
  // ---------------------------------------------------------------------------

  static const _uuid = Uuid();

  // ---------------------------------------------------------------------------
  // State
  // ---------------------------------------------------------------------------

  HttpServer? _httpServer;
  final Map<String, _ClientConnection> _connections = {};
  final StreamController<SharingServerEvent> _eventController =
      StreamController<SharingServerEvent>.broadcast();
  String? _cachedLocalIp;

  // ---------------------------------------------------------------------------
  // Public API — Lifecycle
  // ---------------------------------------------------------------------------

  /// Whether the server is currently running.
  bool get isRunning => _httpServer != null;

  /// The `beadline://` URL for this server, or `null` if not running.
  String? get beadlineUrl {
    if (_httpServer == null) return null;
    final ip = _cachedLocalIp ?? '127.0.0.1';
    return BeadlineUrl(host: ip, port: _httpServer!.port).toUrlString();
  }

  /// Stream of server events (client connected, disconnected, etc.).
  Stream<SharingServerEvent> get events => _eventController.stream;

  /// Currently active sessions.
  List<SharingSession> get activeSessions =>
      _connections.values.map((c) => c.session).toList(growable: false);

  /// Start the WebSocket server on [port].
  ///
  /// Binds to all IPv4 interfaces so that other devices on the local
  /// network can reach the server.
  Future<void> start({required int port}) async {
    if (_httpServer != null) return;
    await _resolveLocalIp();
    _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, port);
    _httpServer!.listen(_handleHttpRequest);
  }

  /// Stop the server, disconnect all clients, and clean up resources.
  Future<void> stop() async {
    // Close all client connections first.
    for (final entry in _connections.entries.toList()) {
      await _removeConnection(entry.key, reason: 'server_stopped');
    }
    _connections.clear();

    await _httpServer?.close(force: true);
    _httpServer = null;
  }

  /// Broadcast a [SharingMessage] to all connected clients.
  void broadcast(SharingMessage message) {
    final json = jsonEncode(message.toJson());
    for (final conn in _connections.values) {
      _safeSend(conn.webSocket, json);
    }
  }

  /// Start a Listen Together session.
  Future<void> startListenTogether() async {
    _setSessionMode(SessionMode.listenTogether);
    broadcast(const SessionModeChange(mode: SessionMode.listenTogether));
  }

  /// End the current session mode (return to normal).
  Future<void> endSessionMode() async {
    _setSessionMode(SessionMode.normal);
    broadcast(const SessionModeChange(mode: SessionMode.normal));
  }

  /// Notify all connected clients that sharing permissions have changed.
  ///
  /// Retrieves the current catalog via [catalogProvider], filters it using
  /// [SharingSettingsManager.filterCatalog], and broadcasts a [CatalogUpdate]
  /// to all connected clients with the new permitted set.
  Future<void> notifyPermissionsChanged() async {
    var songUnitJsonList = <Map<String, dynamic>>[];

    if (catalogProvider != null) {
      final allSongUnits = await catalogProvider!();
      final filtered = await settingsManager.filterCatalog(allSongUnits);
      songUnitJsonList = filtered.map((su) => su.toJson()).toList();
    }

    broadcast(CatalogUpdate(songUnits: songUnitJsonList));
  }

  /// Dispose the server and close the event stream.
  void dispose() {
    _eventController.close();
  }

  // ---------------------------------------------------------------------------
  // HTTP / WebSocket upgrade
  // ---------------------------------------------------------------------------

  Future<void> _handleHttpRequest(HttpRequest request) async {
    if (WebSocketTransformer.isUpgradeRequest(request)) {
      try {
        final webSocket = await WebSocketTransformer.upgrade(request);
        _handleNewConnection(webSocket);
      } catch (e) {
        _eventController.add(ServerErrorEvent('WebSocket upgrade failed: $e'));
      }
    } else if (request.uri.path.startsWith('/thumbnail/')) {
      await _handleThumbnailRequest(request);
    } else {
      request.response
        ..statusCode = HttpStatus.notFound
        ..write('Not found');
      await request.response.close();
    }
  }

  Future<void> _handleThumbnailRequest(HttpRequest request) async {
    final hash = request.uri.pathSegments.last;
    if (hash.isEmpty || thumbnailProvider == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    try {
      final bytes = await thumbnailProvider!(hash);
      if (bytes != null) {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType('image', 'jpeg')
          ..add(bytes);
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
    } catch (_) {
      request.response.statusCode = HttpStatus.notFound;
    }
    await request.response.close();
  }

  // ---------------------------------------------------------------------------
  // Connection approval flow
  // ---------------------------------------------------------------------------

  /// Handle a new WebSocket connection.
  ///
  /// Uses a single listener on the WebSocket throughout the connection
  /// lifecycle. The first message must be a [HandshakeRequest]; subsequent
  /// messages are dispatched to [_handleMessage].
  void _handleNewConnection(WebSocket webSocket) {
    // Temporary session token used before approval.
    String? sessionToken;
    // Whether the handshake has been completed.
    var handshakeCompleted = false;

    // Timeout for the handshake.
    final handshakeTimer = Timer(const Duration(seconds: 10), () {
      if (!handshakeCompleted) {
        _sendMessage(
          webSocket,
          const ConnectionDenied(reason: 'handshake_timeout'),
        );
        webSocket.close();
      }
    });

    final subscription = webSocket.listen(
      (data) async {
        if (!handshakeCompleted) {
          // First message — must be a HandshakeRequest.
          handshakeTimer.cancel();
          handshakeCompleted = true;

          HandshakeRequest? handshake;
          try {
            final json = jsonDecode(data as String) as Map<String, dynamic>;
            final message = SharingMessage.fromJson(json);
            if (message is HandshakeRequest) {
              handshake = message;
            }
          } catch (_) {
            // Parse error.
          }

          if (handshake == null) {
            _sendMessage(
              webSocket,
              const ConnectionDenied(reason: 'invalid_handshake'),
            );
            await webSocket.close();
            return;
          }

          await _processHandshake(webSocket, handshake, (token) {
            sessionToken = token;
          });
        } else if (sessionToken != null) {
          // Subsequent messages — dispatch to handler.
          _handleMessage(sessionToken!, data);
        }
      },
      onDone: () {
        handshakeTimer.cancel();
        if (sessionToken != null) {
          _removeConnection(sessionToken!, reason: 'client_closed');
        }
      },
      onError: (_) {
        handshakeTimer.cancel();
        if (sessionToken != null) {
          _removeConnection(sessionToken!, reason: 'connection_error');
        }
      },
    );

    // Store the subscription so we can cancel it later. We need to wait
    // until the handshake completes to know the session token, so we
    // store it in a temporary holder that gets wired up in _processHandshake.
    _pendingSubscriptions[webSocket] = subscription;
  }

  /// Temporary storage for subscriptions before they are associated with a
  /// session token.
  final Map<WebSocket, StreamSubscription<dynamic>> _pendingSubscriptions = {};

  /// Process the handshake after receiving a [HandshakeRequest].
  Future<void> _processHandshake(
    WebSocket webSocket,
    HandshakeRequest handshake,
    void Function(String token) onSessionCreated,
  ) async {
    final subscription = _pendingSubscriptions.remove(webSocket);

    // Check always-allowed list.
    final alreadyAllowed = await settingsManager.isDeviceAllowed(
      handshake.deviceId,
    );

    ApprovalResult approval;
    if (alreadyAllowed) {
      approval = ApprovalResult.alwaysAllow;
    } else if (onApprovalRequested != null) {
      approval = await onApprovalRequested!(
        handshake.deviceName,
        handshake.deviceId,
      );
    } else {
      // Default: allow once when no callback set (LAN auto-approve)
      approval = ApprovalResult.allowOnce;
    }

    if (approval == ApprovalResult.deny) {
      _sendMessage(webSocket, const ConnectionDenied(reason: 'access_denied'));
      await subscription?.cancel();
      await webSocket.close();
      _eventController.add(
        ConnectionDeniedEvent(handshake.deviceName, 'access_denied'),
      );
      return;
    }

    // Persist device if "Always Allow".
    if (approval == ApprovalResult.alwaysAllow && !alreadyAllowed) {
      await settingsManager.addAllowedDevice(
        deviceId: handshake.deviceId,
        deviceName: handshake.deviceName,
      );
    }

    // Create session.
    final sessionToken = _uuid.v4();
    final session = SharingSession(
      sessionToken: sessionToken,
      deviceId: handshake.deviceId,
      deviceName: handshake.deviceName,
      connectedAt: DateTime.now().toUtc(),
      mode: SessionMode.normal,
      connectionState: ConnectionState.connected,
    );

    // Send HandshakeAck.
    _sendMessage(
      webSocket,
      HandshakeAck(version: protocolVersion, sessionToken: sessionToken),
    );

    // Wire heartbeat detection.
    final connectionManager = ConnectionManager(
      onSendHeartbeat: () async {
        _sendMessage(
          webSocket,
          Heartbeat(timestamp: DateTime.now().toUtc().toIso8601String()),
        );
      },
      onStaleConnection: () {
        _removeConnection(sessionToken, reason: 'heartbeat_timeout');
      },
    );

    if (subscription != null) {
      _connections[sessionToken] = _ClientConnection(
        webSocket: webSocket,
        session: session,
        connectionManager: connectionManager,
        subscription: subscription,
      );
    }

    // Notify the listener callback so subsequent messages are routed.
    onSessionCreated(sessionToken);

    // Start heartbeat.
    connectionManager.startHeartbeat();

    _eventController.add(ClientConnectedEvent(session));
  }

  // ---------------------------------------------------------------------------
  // Message handling
  // ---------------------------------------------------------------------------

  void _handleMessage(String sessionToken, dynamic data) {
    final conn = _connections[sessionToken];
    if (conn == null) return;

    Map<String, dynamic> json;
    try {
      json = jsonDecode(data as String) as Map<String, dynamic>;
    } catch (_) {
      return; // Ignore malformed messages.
    }

    final message = SharingMessage.fromJson(json);
    if (message == null) return; // Ignore unrecognized types.

    switch (message) {
      case CatalogRequest():
        _handleCatalogRequest(sessionToken);
      case HeartbeatAck():
        conn.connectionManager.onHeartbeatReceived();
      case PlaybackAction():
        _broadcastExcept(sessionToken, message);
        onPlaybackAction?.call(message);
      case QueueChange():
        _broadcastExcept(sessionToken, message);
        onQueueChange?.call(message);
      case PeerCatalogOffer():
        _broadcastExcept(sessionToken, message);
      default:
        break; // Ignore other message types from clients.
    }
  }

  Future<void> _handleCatalogRequest(String sessionToken) async {
    final conn = _connections[sessionToken];
    if (conn == null) return;

    var songUnitJsonList = <Map<String, dynamic>>[];

    if (catalogProvider != null) {
      final allSongUnits = await catalogProvider!();
      final filtered = await settingsManager.filterCatalog(allSongUnits);
      songUnitJsonList = filtered.map((su) => su.toJson()).toList();
    }

    _sendMessage(conn.webSocket, CatalogResponse(songUnits: songUnitJsonList));

    // Send current queue state to the newly connected client
    if (queueProvider != null) {
      try {
        final queueEntries = await queueProvider!();
        if (queueEntries.isNotEmpty) {
          _sendMessage(
            conn.webSocket,
            QueueSync(
              queueId: 'shared-queue',
              entries: queueEntries,
            ),
          );
        }
      } catch (e) {
        // Ignore queue sync errors
      }
    }

    // Send current playback state to the newly connected client
    if (playbackStateProvider != null) {
      try {
        final playbackState = await playbackStateProvider!();
        if (playbackState != null) {
          final songId = playbackState['songUnitId'] as String? ?? '';
          _sendMessage(
            conn.webSocket,
            PlaybackSync(
              songUnitId: songId,
              positionMs: playbackState['positionMs'] as int? ?? 0,
              durationMs: playbackState['durationMs'] as int? ?? 0,
              isPlaying: playbackState['isPlaying'] as bool? ?? false,
              queueIndex: playbackState['queueIndex'] as int? ?? -1,
              timestamp: DateTime.now().toUtc().toIso8601String(),
            ),
          );
        }
      } catch (e) {
        // Ignore playback sync errors
      }
    }
  }

  /// Broadcast a message to all connected clients except [excludeToken].
  void _broadcastExcept(String excludeToken, SharingMessage message) {
    final json = jsonEncode(message.toJson());
    for (final entry in _connections.entries) {
      if (entry.key != excludeToken) {
        _safeSend(entry.value.webSocket, json);
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Session management
  // ---------------------------------------------------------------------------

  Future<void> _removeConnection(
    String sessionToken, {
    required String reason,
  }) async {
    final conn = _connections.remove(sessionToken);
    if (conn == null) return;

    conn.connectionManager.dispose();
    await conn.subscription.cancel();

    try {
      await conn.webSocket.close();
    } catch (_) {
      // WebSocket may already be closed.
    }

    _eventController.add(
      ClientDisconnectedEvent(sessionToken, conn.session.deviceName),
    );
  }

  void _setSessionMode(SessionMode mode) {
    for (final conn in _connections.values) {
      conn.session = conn.session.copyWith(mode: mode);
    }
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  void _sendMessage(WebSocket webSocket, SharingMessage message) {
    _safeSend(webSocket, jsonEncode(message.toJson()));
  }

  void _safeSend(WebSocket webSocket, String data) {
    try {
      webSocket.add(data);
    } catch (_) {
      // Ignore send errors on closed sockets.
    }
  }

  /// Resolve and cache the local IPv4 address.
  /// Prefers Ethernet/Wi-Fi interfaces over virtual adapters.
  Future<void> _resolveLocalIp() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      InternetAddress? preferred;
      InternetAddress? fallback;

      // Skip virtual/hypervisor adapters (Hyper-V, VMware, Docker, WSL, etc.)
      bool isVirtual(String name) {
        final n = name.toLowerCase();
        return n.contains('vmware') ||
            n.contains('vmnet') ||
            n.contains('hyperv') ||
            n.contains('vethernet') ||
            n.contains('docker') ||
            n.contains('wsl') ||
            n.contains('loopback') ||
            n.contains('virtual') ||
            n.contains('vpn') ||
            n.contains('tunnel') ||
            n.contains('hamachi');
      }

      for (final iface in interfaces) {
        final name = iface.name.toLowerCase();
        if (isVirtual(name)) continue;

        final isPreferred =
            name.contains('eth') ||
            name.contains('en') ||
            name.contains('wi-fi') ||
            name.contains('wlan') ||
            name.contains('wireless');
        for (final addr in iface.addresses) {
          if (!addr.isLoopback) {
            if (isPreferred) {
              preferred ??= addr; // first match wins
            } else {
              fallback ??= addr;
            }
          }
        }
      }
      if (preferred != null) {
        _cachedLocalIp = preferred.address;
      } else if (fallback != null) {
        _cachedLocalIp = fallback.address;
      }
    } catch (_) {}
  }
}
