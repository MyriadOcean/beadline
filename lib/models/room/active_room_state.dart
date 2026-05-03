import 'package:beadline/services/room_service.dart' show RoomService;
import 'package:flutter/foundation.dart';

import 'participant_permissions.dart';
import 'room.dart';
import 'room_participant.dart';
import 'room_role.dart';

/// Simplified connection state enum.
enum RoomConnectionState {
  connecting,
  connected,
  reconnecting,
  disconnected,
}

/// Runtime state of the currently active room.
/// Not persisted — rebuilt from [RoomService] on every app start.
class ActiveRoomState extends ChangeNotifier {
  ActiveRoomState({
    required Room room,
    required RoomRole role,
    String? remoteHostName,
    String? remoteServerUrl,
    List<RoomParticipant> participants = const [],
    RoomConnectionState connectionState = RoomConnectionState.disconnected,
  })  : _room = room,
        _role = role,
        _remoteHostName = remoteHostName,
        _remoteServerUrl = remoteServerUrl,
        _participants = participants,
        _connectionState = connectionState;

  Room _room;
  Room get room => _room;

  RoomRole _role;
  RoomRole get role => _role;

  String? _remoteHostName;
  String? get remoteHostName => _remoteHostName;

  String? _remoteServerUrl;
  String? get remoteServerUrl => _remoteServerUrl;

  List<RoomParticipant> _participants;
  List<RoomParticipant> get participants => List.unmodifiable(_participants);

  RoomConnectionState _connectionState;
  RoomConnectionState get connectionState => _connectionState;

  // Computed

  bool get isLocalRoom => role == RoomRole.host && !room.isShared;

  bool get isHosting => role == RoomRole.host && room.isShared;

  bool get isGuest => role == RoomRole.participant;

  bool get isRemoteRoom => isGuest;

  /// My permissions in the active room.
  ParticipantPermissions get myPermissions {
    if (role == RoomRole.host) {
      // Host has full permissions.
      return const ParticipantPermissions();
    }
    final me = _participants.where((p) => p.role == RoomRole.participant);
    if (me.isNotEmpty) {
      return me.first.permissions;
    }
    return room.settings.defaultParticipantPermissions;
  }

  // Mutators (called by RoomService)

  void updateRoom(Room room) {
    _room = room;
    notifyListeners();
  }

  void updateRole(RoomRole role) {
    _role = role;
    notifyListeners();
  }

  void updateRemoteInfo({
    String? remoteHostName,
    String? remoteServerUrl,
  }) {
    _remoteHostName = remoteHostName;
    _remoteServerUrl = remoteServerUrl;
    notifyListeners();
  }

  void updateParticipants(List<RoomParticipant> participants) {
    _participants = participants;
    notifyListeners();
  }

  void updateConnectionState(RoomConnectionState state) {
    _connectionState = state;
    notifyListeners();
  }

  void clearRemoteState() {
    _role = RoomRole.host;
    _remoteHostName = null;
    _remoteServerUrl = null;
    _participants = [];
    _connectionState = RoomConnectionState.disconnected;
    notifyListeners();
  }
}

// Removed private _ConnectionState — use RoomConnectionState above.
