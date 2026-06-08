import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../models/remote_song_unit.dart';
import '../models/sharing_permissions.dart';
import '../models/sharing_session.dart';
import '../services/playback_sync_manager.dart';
import '../services/shared_queue_manager.dart';
import '../services/sharing_client.dart';
import '../services/sharing_discovery_service.dart';
import '../services/sharing_server.dart';
import '../services/sharing_settings_manager.dart';

class SharingState {
  const SharingState({this.version = 0});
  final int version;
  SharingState bump() => SharingState(version: version + 1);
}

class SharingNotifier extends Notifier<SharingState> {
  late final SharingServer _server;
  late final SharingClient _client;
  late final SharedQueueManager _sharedQueueManager;
  late final PlaybackSyncManager _syncManager;
  late final SharingSettingsManager _settingsManager;
  late final SharingDiscoveryService _discoveryService;

  @override
  SharingState build() {
    _server = ref.watch(sharingServerProvider);
    _client = ref.watch(sharingClientProvider);
    _sharedQueueManager = ref.watch(sharedQueueManagerProvider);
    _syncManager = ref.watch(playbackSyncManagerProvider);
    _settingsManager = ref.watch(sharingSettingsManagerProvider);
    _discoveryService = ref.watch(sharingDiscoveryServiceProvider);

    _client.connectionState.addListener(_onClientStateChanged);
    _client.remoteCatalog.addListener(_onClientStateChanged);
    ref.onDispose(() {
      _client.connectionState.removeListener(_onClientStateChanged);
      _client.remoteCatalog.removeListener(_onClientStateChanged);
    });
    return const SharingState();
  }

  void _onClientStateChanged() => state = state.bump();

  // ---- Server state ----
  bool get isServerRunning => _server.isRunning;
  String? get beadlineUrl => _server.beadlineUrl;
  List<SharingSession> get activeSessions => _server.activeSessions;

  Future<void> startSharing() async {
    final port = await _settingsManager.port;
    await _server.start(port: port);
    state = state.bump();
  }

  Future<void> stopSharing() async {
    await _server.stop();
    state = state.bump();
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
    state = state.bump();
  }

  Future<void> disconnect() async {
    await _client.disconnect();
    state = state.bump();
  }

  // ---- Shared queue state ----
  SharedQueueState get sharedQueueState => _sharedQueueManager.state.value;

  Future<void> addToSharedQueue(String songUnitId, String addedByUserId) async {
    await _sharedQueueManager.addToQueue(songUnitId, addedByUserId);
    state = state.bump();
  }

  Future<void> removeFromSharedQueue(String entryId) async {
    await _sharedQueueManager.removeFromQueue(entryId);
    state = state.bump();
  }

  Future<void> reorderSharedQueue(List<String> entryIds) async {
    await _sharedQueueManager.reorder(entryIds);
    state = state.bump();
  }

  // ---- Sync mode ----
  SyncMode get currentSyncMode => _syncManager.mode;
  bool get isListenTogether => _syncManager.mode == SyncMode.listenTogether;
  bool get isKtv => _syncManager.mode == SyncMode.ktv;

  Future<void> startListenTogether() async {
    _syncManager.setMode(SyncMode.listenTogether);
    await _server.startListenTogether();
    state = state.bump();
  }

  Future<void> startKtvSession() async {
    _syncManager.setMode(SyncMode.ktv);
    await _server.startKtvSession();
    state = state.bump();
  }

  Future<void> endSessionMode() async {
    _syncManager.setMode(SyncMode.none);
    await _server.endSessionMode();
    state = state.bump();
  }

  // ---- Permissions ----
  Future<SharingPermissions> get permissions => _settingsManager.permissions;

  Future<void> updateSharingPermissions(SharingPermissions permissions) async {
    await _settingsManager.setPermissions(permissions);
    state = state.bump();
  }

  // ---- Discovery ----
  List<DiscoveredServer> get nearbyServers => _discoveryService.nearbyServers.value;
  bool get isAdvertising => _discoveryService.isAdvertising;
  bool get isDiscovering => _discoveryService.isDiscovering;

  Future<void> connectToDiscoveredServer(DiscoveredServer server) async {
    await connectToServer(server.beadlineUrl);
  }
}

final sharingViewModelProvider =
    NotifierProvider<SharingNotifier, SharingState>(SharingNotifier.new);
