import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../player/thumbnail_cache.dart';

import '../room/room_state.dart';
import '../room/room_extensions.dart';
import '../src/rust/api/sharing_api.dart';
import 'sharing_layer.dart';

/// Service that manages the room lifecycle.
///
/// Room state is stored in Rust. This service orchestrates
/// room operations and reads/writes state via FRB functions.
class RoomService {
  RoomService({
    required SharingServer sharingServer,
    required SharingClient sharingClient,
    required SharingDiscoveryService discoveryService,
    this.onRoomChanged,
  }) : _server = sharingServer,
       _client = sharingClient,
       _discovery = discoveryService,
       _uuid = const Uuid();

  final SharingServer _server;
  final SharingClient _client;
  final SharingDiscoveryService _discovery;
  final Uuid _uuid;

  Future<void> Function(Room)? onRoomChanged;

  // ---------------------------------------------------------------------------
  // Room state — read from Rust
  // ---------------------------------------------------------------------------

  Room get myRoom => getRoomSync();

  // Uses the top-level activeRoomState getter from room_state.dart

  Room get effectiveRoom => activeRoomState.room;
  RoomSettings get effectiveSettings => effectiveRoom.settings;
  bool get isHosting => activeRoomState.isHosting;
  bool get isGuest => activeRoomState.isGuest;

  // ---------------------------------------------------------------------------
  // Discovery
  // ---------------------------------------------------------------------------

  static final ValueNotifier<List<DiscoveredRoom>> _nearbyRooms =
      ValueNotifier<List<DiscoveredRoom>>([]);

  ValueNotifier<List<DiscoveredRoom>> get nearbyRooms => _nearbyRooms;

  // ---------------------------------------------------------------------------
  // Own room management
  // ---------------------------------------------------------------------------

  String _defaultName = 'My Room';

  /// Load the user's own room from Rust.
  Future<Room> loadOrCreateRoom({String defaultName = 'My Room'}) async {
    _defaultName = defaultName;
    final rustRoom = await getRoom();
    if (rustRoom.id.isEmpty) {
      await _createDefaultRoomAsync();
    } else {
      // Re-activate the persisted room as the current one. Rust's room
      // registry preserves the room's stored name and settings, so renames
      // (and playback settings) survive app restarts.
      await initRoom(id: rustRoom.id, name: rustRoom.name);
    }
    await _syncActiveState();
    return getRoom();
  }

  Future<void> _createDefaultRoomAsync() async {
    final id = _uuid.v4();
    await initRoom(id: id, name: _defaultName);
  }

  Future<void> _syncActiveState() async {
    final room = await getRoom();
    await updateActiveRoom(room: room);
    await updateActiveRole(role: RoomRole.host);
    await clearActiveRemoteState();
    await refreshActiveRoomCache();
  }

  Future<void> refreshActiveRoomCache() async {
    final state = await getActiveRoom();
    updateCachedActiveRoomState(state);
  }

  /// Update the user's own room settings.
  Future<void> updateMyRoomSettings(RoomSettings settings) async {
    await updateRoomSettings(settings: settings);
    await refreshActiveRoomCache();
    await onRoomChanged?.call(await getRoom());
  }

  /// Update the user's own room name.
  Future<void> updateMyRoomName(String name) async {
    await updateRoomName(name: name);
    await refreshActiveRoomCache();
    await onRoomChanged?.call(await getRoom());
    // While sharing, re-advertise so nearby devices discover the new name.
    final port = (await getRoom()).port;
    if (port != null) {
      await _discovery.advertise(port: port, deviceName: name);
    }
  }

  // ---------------------------------------------------------------------------
  // Sharing (host side)
  // ---------------------------------------------------------------------------

  Future<void> startSharing({int port = 18520}) async {
    final thumbDir = await ThumbnailCache.instance.getCachePath();
    await _server.start(port: port, thumbnailDir: thumbDir);

    await setRoomShared(isShared: true);
    await setRoomPort(port: port);
    await refreshActiveRoomCache();
    final room = await getRoom();
    await updateActiveRole(role: RoomRole.host);

    await _discovery.advertise(port: port, deviceName: room.name);
  }

  Future<void> stopSharing() async {
    await _discovery.stopAdvertising();
    await _server.stop();

    await setRoomShared(isShared: false);
    await setRoomPort(port: null);
    await refreshActiveRoomCache();
    await updateActiveParticipants(participants: []);
  }

  // ---------------------------------------------------------------------------
  // Joining remote rooms (guest side)
  // ---------------------------------------------------------------------------

  Future<void> joinRoom(String serverUrl, {String? accessCode}) async {
    await updateActiveConnectionState(connectionState: 'connecting');
    await updateActiveRole(role: RoomRole.participant);

    try {
      final session = await _client.connect(serverUrl, accessCode: accessCode);
      await updateActiveRemoteInfo(
        remoteHostName: session.deviceName,
        remoteServerUrl: serverUrl,
      );
      await updateActiveConnectionState(connectionState: 'connected');
      await refreshActiveRoomCache();
    } catch (e) {
      await updateActiveRole(role: RoomRole.host);
      await updateActiveConnectionState(connectionState: 'disconnected');
      await clearActiveRemoteState();
      await refreshActiveRoomCache();
      rethrow;
    }
  }

  Future<void> leaveRoom() async {
    await _client.disconnect();
    await _syncActiveState();
  }

  // ---------------------------------------------------------------------------
  // Discovery
  // ---------------------------------------------------------------------------

  Future<void> startDiscovering() async {
    await _discovery.startDiscovery();
    _discovery.nearbyServers.addListener(_syncNearbyRooms);
  }

  Future<void> stopDiscovering() async {
    _discovery.nearbyServers.removeListener(_syncNearbyRooms);
    await _discovery.stopDiscovery();
  }

  void _syncNearbyRooms() {
    _nearbyRooms.value = _discovery.nearbyServers.value
        .map(
          (s) => DiscoveredRoom(
            id: '${s.host}:${s.port}',
            name: s.deviceName,
            serverUrl: s.beadlineUrl,
          ),
        )
        .toList();
  }

  Future<void> scanSubnetFallback({required int port}) async {
    await _discovery.scanSubnetFallback(port: port);
  }

  // ---------------------------------------------------------------------------
  // Host participant management
  // ---------------------------------------------------------------------------

  Future<void> updateParticipantPermissions(
    String deviceId,
    ParticipantPermissions permissions,
  ) async {
    final state = await getActiveRoom();
    final participants = state.participants;
    final updated = participants.map((p) {
      if (p.deviceId == deviceId) {
        return p.copyWith(permissions: permissions);
      }
      return p;
    }).toList();
    await updateActiveParticipants(participants: updated);
    await refreshActiveRoomCache();
  }

  /// Apply a `participant_joined` event to the host's participant list.
  Future<void> addParticipant({
    required String deviceId,
    required String deviceName,
  }) async {
    final state = await getActiveRoom();
    final participants = List<RoomParticipant>.from(state.participants);
    if (participants.any((p) => p.deviceId == deviceId)) return;
    participants.add(
      RoomParticipant(
        deviceId: deviceId,
        deviceName: deviceName,
        role: RoomRole.participant,
        permissions: state.room.settings.defaultParticipantPermissions,
      ),
    );
    await updateActiveParticipants(participants: participants);
    await refreshActiveRoomCache();
  }

  /// Apply a `participant_left` event to the host's participant list.
  Future<void> removeParticipant(String deviceId) async {
    final state = await getActiveRoom();
    final updated = state.participants
        .where((p) => p.deviceId != deviceId)
        .toList();
    await updateActiveParticipants(participants: updated);
    await refreshActiveRoomCache();
  }

  /// Replace the participant list (from a `participant_list` snapshot).
  Future<void> setParticipantList(List<RoomParticipant> participants) async {
    await updateActiveParticipants(participants: participants);
    await refreshActiveRoomCache();
  }

  Future<void> updatePlaybackDeviceRouting(
    PlaybackDeviceRouting routing,
  ) async {
    await setPlaybackDeviceRouting(
      mode: routing.mode,
      customDeviceIds: routing.customDeviceIds,
    );
  }

  // ---------------------------------------------------------------------------
  // Cleanup
  // ---------------------------------------------------------------------------

  Future<void> dispose() async {
    await _discovery.stopAdvertising();
    await _discovery.stopDiscovery();
    await _server.stop();
    _client.dispose();
  }
}

/// A discovered LAN room.
class DiscoveredRoom {
  const DiscoveredRoom({
    required this.id,
    required this.name,
    required this.serverUrl,
    this.participantCount = 0,
  });

  final String id;
  final String name;
  final String serverUrl;
  final int participantCount;
}
