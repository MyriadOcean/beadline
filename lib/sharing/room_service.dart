import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../models/room/active_room_state.dart';
import '../models/room/participant_permissions.dart';
import '../models/room/playback_device_routing.dart';
import '../models/room/room.dart';
import '../models/room/room_role.dart';
import '../models/room/room_settings.dart';
import 'sharing_client.dart';
import 'sharing_discovery_service.dart';
import 'sharing_server.dart';

/// Service that manages the room lifecycle.
///
/// Every user always has their own room (persisted in settings).
/// Sharing the room starts a LAN server + mDNS advertising.
/// Joining another room connects as a client; the user's own room is dormant.
/// Leaving a remote room restores the user's own room.
class RoomService {
  RoomService({
    required SharingServer sharingServer,
    required SharingClient sharingClient,
    required SharingDiscoveryService discoveryService,
    this.onRoomChanged,
  })  : _server = sharingServer,
        _client = sharingClient,
        _discovery = discoveryService,
        _uuid = const Uuid();

  final SharingServer _server;
  final SharingClient _client;
  final SharingDiscoveryService _discovery;
  final Uuid _uuid;

  /// Called whenever the user's own room changes and should be persisted.
  Future<void> Function(Room)? onRoomChanged;

  // ---------------------------------------------------------------------------
  // Room state
  // ---------------------------------------------------------------------------

  Room? _myRoom;
  Room get myRoom {
    _myRoom ??= _createDefaultRoom();
    return _myRoom!;
  }

  final ActiveRoomState _activeRoomState = ActiveRoomState(
    room: const Room(
      id: 'local',
      name: 'My Room',
    ),
    role: RoomRole.host,
  );

  ActiveRoomState get activeRoomState => _activeRoomState;

  /// The room the user is currently "in":
  /// - If not connected to a remote room: the user's own room.
  /// - If connected to a remote room: the host's room (read-only view).
  Room get effectiveRoom => _activeRoomState.room;

  /// Effective settings for the current context.
  RoomSettings get effectiveSettings => effectiveRoom.settings;

  /// Whether the user is currently hosting (own room, shared).
  bool get isHosting => _activeRoomState.isHosting;

  /// Whether the user is a guest in someone else's room.
  bool get isGuest => _activeRoomState.isGuest;

  // ---------------------------------------------------------------------------
  // Discovery
  // ---------------------------------------------------------------------------

  static final ValueNotifier<List<DiscoveredRoom>> _nearbyRooms =
      ValueNotifier<List<DiscoveredRoom>>([]);

  ValueNotifier<List<DiscoveredRoom>> get nearbyRooms => _nearbyRooms;

  // ---------------------------------------------------------------------------
  // Own room management
  // ---------------------------------------------------------------------------

  Room _createDefaultRoom() {
    return Room(
      id: _uuid.v4(),
      name: _defaultName,
    );
  }

  String _defaultName = 'My Room';

  /// Load the user's own room from persisted settings.
  /// Falls back to creating a default room from [rooms] list or fresh.
  /// Always resets sharing flags since the server is not running on app start.
  Room loadOrCreateRoom({List<Room>? rooms, String defaultName = 'My Room'}) {
    _defaultName = defaultName;
    if (rooms != null && rooms.isNotEmpty) {
      _myRoom = rooms.first.copyWith(isShared: false, port: null);
    } else {
      _myRoom ??= _createDefaultRoom();
    }
    _updateActiveStateToMyRoom();
    return _myRoom!;
  }

  void _updateActiveStateToMyRoom() {
    _activeRoomState.updateRoom(_myRoom!);
    _activeRoomState.updateRole(RoomRole.host);
    _activeRoomState.clearRemoteState();
  }

  /// Update the user's own room settings.
  Future<void> updateMyRoomSettings(RoomSettings settings) async {
    _myRoom = myRoom.copyWith(settings: settings);
    _activeRoomState.updateRoom(_myRoom!);
    await onRoomChanged?.call(_myRoom!);
  }

  /// Update the user's own room name.
  Future<void> updateMyRoomName(String name) async {
    _myRoom = myRoom.copyWith(name: name);
    _activeRoomState.updateRoom(_myRoom!);
    await onRoomChanged?.call(_myRoom!);
  }

  // ---------------------------------------------------------------------------
  // Sharing (host side)
  // ---------------------------------------------------------------------------

  /// Start sharing the user's own room on the LAN.
  Future<void> startSharing({int port = 18520}) async {
    await _server.start(port: port);

    _myRoom = myRoom.copyWith(isShared: true, port: port);
    _activeRoomState.updateRoom(_myRoom!);
    _activeRoomState.updateRole(RoomRole.host);

    await _discovery.advertise(
      port: port,
      deviceName: myRoom.name,
    );
  }

  /// Stop sharing the user's own room.
  Future<void> stopSharing() async {
    await _discovery.stopAdvertising();
    await _server.stop();

    _myRoom = myRoom.copyWith(isShared: false, port: null);
    _activeRoomState.updateRoom(_myRoom!);
    _activeRoomState.updateParticipants([]);
  }

  // ---------------------------------------------------------------------------
  // Joining remote rooms (guest side)
  // ---------------------------------------------------------------------------

  /// Connect to a remote room.
  Future<void> joinRoom(String serverUrl) async {
    _activeRoomState.updateConnectionState(RoomConnectionState.connecting);

    try {
      final session = await _client.connect(serverUrl);

      _activeRoomState.updateRole(RoomRole.participant);
      _activeRoomState.updateRemoteInfo(
        remoteHostName: session.deviceName,
        remoteServerUrl: serverUrl,
      );
      _activeRoomState.updateConnectionState(RoomConnectionState.connected);

      _listenForRemoteRoomUpdates();
    } catch (e) {
      _activeRoomState.updateConnectionState(RoomConnectionState.disconnected);
      _activeRoomState.clearRemoteState();
      rethrow;
    }
  }

  /// Leave a remote room and return to the user's own room.
  Future<void> leaveRoom() async {
    await _client.disconnect();
    _updateActiveStateToMyRoom();
  }

  void _listenForRemoteRoomUpdates() {
    _client.messages.listen((message) {
      // Remote room will send catalog, settings, participant updates.
      // These are handled by SharingClient's internal dispatch
      // and reflected in the remoteCatalog ValueNotifier.
    });
  }

  // ---------------------------------------------------------------------------
  // Discovery
  // ---------------------------------------------------------------------------

  /// Start discovering nearby LAN rooms.
  Future<void> startDiscovering() async {
    await _discovery.startDiscovery();
  }

  /// Stop discovering nearby LAN rooms.
  Future<void> stopDiscovering() async {
    await _discovery.stopDiscovery();
  }

  // ---------------------------------------------------------------------------
  // Host participant management
  // ---------------------------------------------------------------------------

  /// Update permissions for a specific participant.
  Future<void> updateParticipantPermissions(
    String deviceId,
    ParticipantPermissions permissions,
  ) async {
    final participants = _activeRoomState.participants;
    final updated = participants.map((p) {
      if (p.deviceId == deviceId) {
        return p.copyWith(permissions: permissions);
      }
      return p;
    }).toList();
    _activeRoomState.updateParticipants(updated);

    // Broadcast permissions change via server
    // (Protocol message will be added in Phase 10)
  }

  /// Set playback device routing.
  void setPlaybackDeviceRouting(PlaybackDeviceRouting routing) {
    updateMyRoomSettings(effectiveSettings.copyWith(
      playbackDeviceRouting: routing,
    ));
    // Broadcast to participants
  }

  // ---------------------------------------------------------------------------
  // Cleanup
  // ---------------------------------------------------------------------------

  Future<void> dispose() async {
    await _discovery.stopAdvertising();
    await _discovery.stopDiscovery();
    await _server.stop();
    _client.dispose();
    _activeRoomState.dispose();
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
