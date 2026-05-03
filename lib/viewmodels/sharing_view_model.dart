import 'package:flutter/foundation.dart';

import '../models/remote_song_unit.dart';
import '../models/sharing_permissions.dart';
import '../models/sharing_session.dart';
import '../services/playback_sync_manager.dart';
import '../services/shared_queue_manager.dart';
import '../services/sharing_client.dart';
import '../services/sharing_discovery_service.dart';
import '../services/sharing_server.dart';
import '../services/sharing_settings_manager.dart';

/// ViewModel for the sharing feature.
///
/// Exposes server state, client state, shared queue state, and sync mode
/// to the UI layer.
class SharingViewModel extends ChangeNotifier {
  SharingViewModel({
    required SharingServer server,
    required SharingClient client,
    required SharedQueueManager sharedQueueManager,
    required PlaybackSyncManager syncManager,
    required SharingSettingsManager settingsManager,
    required SharingDiscoveryService discoveryService,
  })  : _server = server,
        _client = client,
        _sharedQueueManager = sharedQueueManager,
        _syncManager = syncManager,
        _settingsManager = settingsManager,
        _discoveryService = discoveryService {
    _client.connectionState.addListener(_onClientStateChanged);
    _client.remoteCatalog.addListener(_onClientStateChanged);
  }

  void _onClientStateChanged() => notifyListeners();

  final SharingServer _server;
  final SharingClient _client;
  final SharedQueueManager _sharedQueueManager;
  final PlaybackSyncManager _syncManager;
  final SharingSettingsManager _settingsManager;
  final SharingDiscoveryService _discoveryService;

  // ---- Server state ----

  bool get isServerRunning => _server.isRunning;
  String? get beadlineUrl => _server.beadlineUrl;
  List<SharingSession> get activeSessions => _server.activeSessions;

  Future<void> startSharing() async {
    final port = await _settingsManager.port;
    await _server.start(port: port);
    notifyListeners();
  }

  Future<void> stopSharing() async {
    await _server.stop();
    notifyListeners();
  }

  // ---- Client state ----

  ConnectionState? get connectionState => _client.connectionState.value;
  List<RemoteSongUnit> get remoteCatalog => _client.remoteCatalog.value;
  String? get connectedServerUrl => _client.connectedServerUrl;

  Future<void> connectToServer(String beadlineUrl) async {
    if (_client.connectionState.value == ConnectionState.connected) {
      await _client.disconnect();
    }
    await _client.connect(beadlineUrl);
    notifyListeners();
  }

  Future<void> disconnect() async {
    await _client.disconnect();
    notifyListeners();
  }

  // ---- Shared queue state ----

  SharedQueueState get sharedQueueState => _sharedQueueManager.state.value;

  Future<void> addToSharedQueue(String songUnitId, String addedByUserId) async {
    await _sharedQueueManager.addToQueue(songUnitId, addedByUserId);
    notifyListeners();
  }

  Future<void> removeFromSharedQueue(String entryId) async {
    await _sharedQueueManager.removeFromQueue(entryId);
    notifyListeners();
  }

  Future<void> reorderSharedQueue(List<String> entryIds) async {
    await _sharedQueueManager.reorder(entryIds);
    notifyListeners();
  }

  // ---- Sync mode ----

  SyncMode get currentSyncMode => _syncManager.mode;
  bool get isListenTogether => _syncManager.mode == SyncMode.listenTogether;
  bool get isKtv => _syncManager.mode == SyncMode.ktv;

  Future<void> startListenTogether() async {
    _syncManager.setMode(SyncMode.listenTogether);
    await _server.startListenTogether();
    notifyListeners();
  }

  Future<void> startKtvSession() async {
    _syncManager.setMode(SyncMode.ktv);
    await _server.startKtvSession();
    notifyListeners();
  }

  Future<void> endSessionMode() async {
    _syncManager.setMode(SyncMode.none);
    await _server.endSessionMode();
    notifyListeners();
  }

  // ---- Permissions ----

  Future<SharingPermissions> get permissions => _settingsManager.permissions;

  Future<void> updateSharingPermissions(SharingPermissions permissions) async {
    await _settingsManager.setPermissions(permissions);
    notifyListeners();
  }

  // ---- Discovery ----

  List<DiscoveredServer> get nearbyServers => _discoveryService.nearbyServers.value;
  bool get isAdvertising => _discoveryService.isAdvertising;
  bool get isDiscovering => _discoveryService.isDiscovering;

  Future<void> connectToDiscoveredServer(DiscoveredServer server) async {
    await connectToServer(server.beadlineUrl);
  }

  // ---- Cleanup ----

}
