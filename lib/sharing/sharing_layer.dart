/// Rust-backed sharing layer.
///
/// Replaces: sharing_server.dart, sharing_client.dart,
/// sharing_discovery_service.dart, source_proxy_server.dart,
/// connection_manager.dart.
library;

export '../models/sharing_protocol.dart'
    show
        SharingMessage,
        QueueChange,
        PlaybackAction,
        QueueChangeAction,
        PlaybackActionType,
        CatalogRequest,
        CatalogResponse,
        CatalogUpdate,
        QueueRequest,
        QueueSync,
        PlaybackSync,
        CastStatusSync,
        Heartbeat,
        HeartbeatAck,
        SessionModeChange,
        RoomSettingsBroadcast,
        SettingsChange,
        PermissionsUpdate,
        ParticipantJoined,
        ParticipantLeft,
        ParticipantList,
        HandshakeRequest,
        HandshakeAck,
        ConnectionDenied,
        PlaybackRoutingUpdate;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../models/remote_song_unit.dart';
import '../models/sharing_protocol.dart' as proto;
import '../models/sharing_session.dart';
import '../models/song_unit.dart';
import '../player/thumbnail_cache.dart';
import '../src/rust/api/sharing_api.dart' as rust;
import 'sharing_settings_manager.dart';

// ============================================================================
// SharingServer
// ============================================================================

class SharingServer {
  final SharingSettingsManager? settingsManager;
  bool _isRunning = false;
  String? _beadlineUrl;
  final List<SharingSession> _activeSessions = [];
  StreamSubscription<String>? _messageSubscription;
  HttpServer? _thumbServer;

  Future<List<SongUnit>> Function()? catalogProvider;
  Future<List<Map<String, dynamic>>> Function()? queueProvider;
  Future<Map<String, dynamic>?> Function()? playbackStateProvider;
  void Function(proto.QueueChange change)? onQueueChange;
  void Function(proto.PlaybackAction action)? onPlaybackAction;

  /// Fired when a new participant connects. The server snapshots catalog +
  /// queue on join but NOT room settings; the host broadcasts them here so
  /// the new guest's mirror starts with the current settings instead of
  /// defaults. The host also updates its participant roster on this event.
  void Function(proto.ParticipantJoined joined)? onParticipantJoined;

  /// Fired when a participant disconnects (host side): the server broadcasts
  /// `participant_left` to the host's message stream; the host removes the
  /// device from its roster.
  void Function(proto.ParticipantLeft left)? onParticipantLeft;

  /// Fired when a participant's `settings_change` arrives at this server.
  /// Rust already applied the payload to the room store; the host uses this
  /// to mirror playback preferences into the engine and react to the
  /// participant's source selection.
  void Function(proto.SettingsChange change)? onSettingsChange;
  Future<List<int>?> Function(String hash)? thumbnailProvider;
  ConnectionApprovalCallback? onApprovalRequested;

  SharingServer({
    this.settingsManager,
    this.catalogProvider,
    this.queueProvider,
    this.playbackStateProvider,
    this.onQueueChange,
    this.onPlaybackAction,
    this.thumbnailProvider,
    this.onApprovalRequested,
  });

  bool get isRunning => _isRunning;
  String? get beadlineUrl => _beadlineUrl;
  List<SharingSession> get activeSessions => List.unmodifiable(_activeSessions);

  Future<void> start({required int port, String? thumbnailDir}) async {
    _beadlineUrl = await rust.startSharingServer(
      port: port,
      deviceName: 'beadline',
      thumbnailDir: thumbnailDir,
    );
    _isRunning = true;
    _messageSubscription?.cancel();
    _messageSubscription = rust.watchServerMessages().listen(
      _handleServerMessage,
    );
    _startThumbServer(port + 1);
  }

  void _handleServerMessage(String json) {
    try {
      final msg = proto.SharingMessage.fromJson(
        jsonDecode(json) as Map<String, dynamic>,
      );
      if (msg == null) return;
      switch (msg) {
        case final proto.PlaybackAction action:
          onPlaybackAction?.call(action);
        case final proto.QueueChange change:
          onQueueChange?.call(change);
        case final proto.ParticipantJoined joined:
          onParticipantJoined?.call(joined);
        case final proto.ParticipantLeft left:
          onParticipantLeft?.call(left);
        case final proto.SettingsChange change:
          onSettingsChange?.call(change);
        default:
          break;
      }
    } catch (e) {
      debugPrint('[SharingServer] message handler error: $e');
    }
  }

  void _startThumbServer(int port) async {
    try {
      final server = await HttpServer.bind(InternetAddress.anyIPv4, port);
      _thumbServer = server;
      server.listen((request) async {
        if (request.method != 'GET') {
          request.response.statusCode = 405;
          await request.response.close();
          return;
        }
        final segments = request.uri.pathSegments;
        if (segments.length == 2 && segments[0] == 'thumbnail') {
          final hash = segments[1];
          final path = await ThumbnailCache.instance.getThumbnail(hash);
          if (path != null) {
            final file = File(path);
            if (await file.exists()) {
              final bytes = await file.readAsBytes();
              request.response
                ..headers.contentType = ContentType('image', 'jpeg')
                ..headers.contentLength = bytes.length
                ..add(bytes);
              await request.response.close();
              return;
            }
          }
        }
        request.response.statusCode = 404;
        await request.response.close();
      });
    } catch (_) {}
  }

  Future<void> stop() async {
    _messageSubscription?.cancel();
    _messageSubscription = null;
    // Await the close so the thumbnail port is free before a rapid restart.
    final thumb = _thumbServer;
    _thumbServer = null;
    if (thumb != null) {
      await thumb.close(force: true);
    }
    await rust.stopSharingServer();
    _isRunning = false;
    _beadlineUrl = null;
    _activeSessions.clear();
  }

  void broadcast(proto.SharingMessage message) {
    final json = jsonEncode(message.toJson());
    rust.broadcastToClients(messageJson: json);
  }

  void broadcastExcept(String sessionToken, proto.SharingMessage message) {
    final json = jsonEncode(message.toJson());
    rust.broadcastExceptClient(excludeToken: sessionToken, messageJson: json);
  }

  Future<void> startListenTogether() async {
    broadcast(const proto.SessionModeChange(mode: SessionMode.listenTogether));
  }

  Future<void> endSessionMode() async {
    broadcast(const proto.SessionModeChange(mode: SessionMode.normal));
  }

  void notifyPermissionsChanged() {}

  Future<void> updateQueueJson(String json) async {
    await rust.updateServerQueueJson(queueJson: json);
  }

  Future<void> updatePlaybackJson(String json) async {
    await rust.updateServerPlaybackJson(playbackJson: json);
  }

  Future<void> updateCatalogJson(String json) async {
    await rust.updateServerCatalogJson(catalogJson: json);
  }
}

// ============================================================================
// SharingClient
// ============================================================================

class SharingClient {
  final dynamic connectionManager;
  final ValueNotifier<ConnectionState> connectionState = ValueNotifier(
    ConnectionState.disconnected,
  );
  final ValueNotifier<List<RemoteSongUnit>> remoteCatalog = ValueNotifier([]);
  String? connectedServerUrl;

  final StreamController<proto.SharingMessage> _messageController =
      StreamController<proto.SharingMessage>.broadcast();
  StreamSubscription<String>? _messageSubscription;

  Stream<proto.SharingMessage> get messages => _messageController.stream;

  SharingClient({this.connectionManager});

  Future<SharingSession> connect(String beadlineUrl, {String? accessCode}) async {
    connectedServerUrl = beadlineUrl;
    connectionState.value = ConnectionState.connecting;
    try {
      await rust.connectToSharingServer(
        url: beadlineUrl,
        deviceName: 'beadline',
        deviceId: 'guest',
        accessCode: accessCode,
      );
    } catch (e) {
      connectionState.value = ConnectionState.disconnected;
      connectedServerUrl = null;
      rethrow;
    }
    connectionState.value = ConnectionState.connected;
    final hostName = await rust.getClientHostName();
    _messageSubscription?.cancel();
    _messageSubscription = rust.watchClientMessages().listen(
      _handleClientMessage,
    );
    return SharingSession(
      sessionToken: '',
      deviceId: '',
      deviceName: hostName.isNotEmpty ? hostName : Uri.parse(beadlineUrl).host,
      connectedAt: DateTime.now(),
      mode: SessionMode.normal,
      connectionState: ConnectionState.connected,
    );
  }

  void _handleClientMessage(String json) {
    try {
      final msg = proto.SharingMessage.fromJson(
        jsonDecode(json) as Map<String, dynamic>,
      );
      if (msg != null) {
        _messageController.add(msg);
      }
    } catch (_) {}
  }

  Future<void> disconnect() async {
    _messageSubscription?.cancel();
    _messageSubscription = null;
    await rust.disconnectFromServer();
    connectionState.value = ConnectionState.disconnected;
    connectedServerUrl = null;
    remoteCatalog.value = [];
  }

  Future<void> send(proto.SharingMessage message) async {
    final json = jsonEncode(message.toJson());
    debugPrint('[SharingClient] Sending: $json');
    try {
      await rust.sendClientMessage(messageJson: json);
      debugPrint('[SharingClient] Sent OK');
    } catch (e) {
      debugPrint('[SharingClient] Send FAILED: $e');
    }
  }

  void dispose() {
    _messageSubscription?.cancel();
    _messageController.close();
  }
}

// ============================================================================
// SharingDiscoveryService
// ============================================================================

class SharingDiscoveryService {
  bool _isAdvertising = false;
  bool _isDiscovering = false;
  Timer? _pollTimer;
  final ValueNotifier<List<DiscoveredServerInfo>> nearbyServers = ValueNotifier(
    [],
  );

  bool get isAdvertising => _isAdvertising;
  bool get isDiscovering => _isDiscovering;

  Future<void> advertise({
    required int port,
    required String deviceName,
  }) async {
    await rust.startUdpAdvertising(port: port, deviceName: deviceName);
    _isAdvertising = true;
  }

  Future<void> stopAdvertising() async {
    rust.stopUdpAdvertising();
    _isAdvertising = false;
  }

  Future<void> startDiscovery() async {
    if (_isDiscovering) return;
    await rust.startDiscovering();
    _isDiscovering = true;
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
  }

  Future<void> stopDiscovery() async {
    _pollTimer?.cancel();
    _pollTimer = null;
    rust.stopDiscovering();
    _isDiscovering = false;
    nearbyServers.value = [];
  }

  Future<void> scanSubnetFallback({required int port}) async {}

  Future<void> _poll() async {
    if (!_isDiscovering) return;
    try {
      final json = await rust.getDiscoveredServersJson();
      if (json.isEmpty) return;
      final list = (jsonDecode(json) as List)
          .map(
            (e) => DiscoveredServerInfo(
              deviceName: e['device_name'] as String,
              host: e['host'] as String,
              port: e['port'] as int,
            ),
          )
          .toList();
      nearbyServers.value = list;
    } catch (_) {}
  }

  void dispose() {
    _pollTimer?.cancel();
    nearbyServers.dispose();
  }
}

// ============================================================================
// SourceProxyServer
// ============================================================================

class SourceProxyServer {
  bool _isRunning = false;
  int? get port => null;
  bool get isRunning => _isRunning;

  Future<void> start({required int port}) async => _isRunning = true;
  Future<void> stop() async => _isRunning = false;

  String generateProxyUrl(String sourceFilePath, String sessionToken) =>
      'http://127.0.0.1:$port/source/$sourceFilePath';

  bool validateAccess(String sessionToken, String sourceToken) => true;

  void revokeSession(String sessionToken) {
    rust.revokeSessionTokens(sessionToken: sessionToken);
  }
}

// ============================================================================
// ConnectionManager
// ============================================================================

class ConnectionManager {
  ConnectionManager();
}

// ============================================================================
// Support types
// ============================================================================

typedef ConnectionApprovalCallback =
    Future<ApprovalResult> Function(String deviceName, String deviceId);

enum ApprovalResult { deny, allowOnce, alwaysAllow }

class DiscoveredServerInfo {
  final String deviceName;
  final String host;
  final int port;
  const DiscoveredServerInfo({
    required this.deviceName,
    required this.host,
    required this.port,
  });
  String get beadlineUrl => 'beadline://$host:$port';
}
