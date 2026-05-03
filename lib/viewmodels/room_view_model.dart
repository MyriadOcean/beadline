import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/display_mode.dart';
import '../models/lyrics_mode.dart';
import '../models/room/active_room_state.dart';
import '../models/room/participant_permissions.dart';
import '../models/room/playback_device_routing.dart';
import '../models/room/room.dart';
import '../models/room/room_role.dart';
import '../models/room/room_settings.dart';
import '../services/room_service.dart';

/// ViewModel for room management, exposed to the UI via Provider.
class RoomViewModel extends ChangeNotifier {
  RoomViewModel({
    required RoomService roomService,
  }) : _roomService = roomService {
    _activeRoomState = _roomService.activeRoomState;
    _activeRoomState.addListener(_onRoomStateChanged);
  }

  final RoomService _roomService;
  late final ActiveRoomState _activeRoomState;

  // ---------------------------------------------------------------------------
  // Observables
  // ---------------------------------------------------------------------------

  Room get myRoom => _roomService.myRoom;
  ActiveRoomState get activeRoom => _activeRoomState;

  /// The effective room in context (own room or remote host's room).
  Room get effectiveRoom => _activeRoomState.room;

  /// Effective settings: remote room's settings when guest, own when host.
  RoomSettings get effectiveSettings => _activeRoomState.room.settings;

  RoomRole get role => _activeRoomState.role;
  bool get isHosting => _activeRoomState.isHosting;
  bool get isGuest => _activeRoomState.isGuest;
  bool get isLocalRoom => _activeRoomState.isLocalRoom;
  bool get isRemoteRoom => _activeRoomState.isRemoteRoom;

  /// My effective permissions in the current room context.
  ParticipantPermissions get myPermissions => _activeRoomState.myPermissions;

  // Convenience permission checks
  bool get canAddToQueue => myPermissions.canAddToQueue;
  bool get canViewLibrary => myPermissions.canViewLibrary;
  bool get canViewPlaylists => myPermissions.canViewPlaylists;
  bool get canControlPlayback => myPermissions.canControlPlayback;
  bool get canSkip => myPermissions.canSkip;
  bool get canSeek => myPermissions.canSeek;

  // Whether this device should play audio based on playback device routing.
  // Hosts always play. Participants respect the routing mode.
  bool get shouldPlayAudio {
    if (role == RoomRole.host) return true;
    final routing = effectiveSettings.playbackDeviceRouting;
    return switch (routing.mode) {
      PlaybackRoutingMode.hostOnly => false,
      PlaybackRoutingMode.all => true,
      PlaybackRoutingMode.custom => routing.customDeviceIds.isEmpty,
    };
  }

  StreamSubscription<dynamic>? _subscription;

  void _onRoomStateChanged() => notifyListeners();

  // ---------------------------------------------------------------------------
  // Room lifecycle
  // ---------------------------------------------------------------------------

  /// Load the user's own room from persisted settings, or create default.
  Future<void> initialize({Room? persistedOwnRoom}) async {
    _roomService.loadOrCreateRoom(persistedRoom: persistedOwnRoom);
    notifyListeners();
  }

  /// Update the user's own room settings.
  Future<void> updateRoomSettings(RoomSettings settings) async {
    _roomService.updateMyRoomSettings(settings);
    notifyListeners();
  }

  /// Update the user's own room name.
  Future<void> updateRoomName(String name) async {
    _roomService.updateMyRoomName(name);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Sharing (host)
  // ---------------------------------------------------------------------------

  /// Start sharing the user's room on the LAN.
  Future<void> startSharing({int port = 18520}) async {
    await _roomService.startSharing(port: port);
    notifyListeners();
  }

  /// Stop sharing the user's room.
  Future<void> stopSharing() async {
    await _roomService.stopSharing();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Joining/Leaving remote rooms
  // ---------------------------------------------------------------------------

  /// Connect to a remote room.
  Future<void> joinRoom(String serverUrl) async {
    await _roomService.joinRoom(serverUrl);
    notifyListeners();
  }

  /// Leave a remote room and return to own room.
  Future<void> leaveRoom() async {
    await _roomService.leaveRoom();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Discovery
  // ---------------------------------------------------------------------------

  ValueNotifier<List<DiscoveredRoom>> get nearbyRooms =>
      _roomService.nearbyRooms;

  Future<void> startDiscovering() => _roomService.startDiscovering();

  Future<void> stopDiscovering() => _roomService.stopDiscovering();

  // ---------------------------------------------------------------------------
  // Host participant management
  // ---------------------------------------------------------------------------

  /// Update a participant's permissions.
  Future<void> updateParticipantPermissions(
    String deviceId,
    ParticipantPermissions permissions,
  ) async {
    await _roomService.updateParticipantPermissions(deviceId, permissions);
    notifyListeners();
  }

  /// Set playback device routing for this room.
  Future<void> setPlaybackDeviceRouting(
    PlaybackDeviceRouting routing,
  ) async {
    _roomService.setPlaybackDeviceRouting(routing);
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Effective settings helpers (used by SettingsViewModel / UI)
  // ---------------------------------------------------------------------------

  LyricsMode get lyricsMode => effectiveSettings.lyricsMode;
  DisplayMode get displayMode => effectiveSettings.displayMode;
  bool get ktvMode => effectiveSettings.ktvMode;
  bool get hideDisplayPanel => effectiveSettings.hideDisplayPanel;
  bool get enableLyricsProgress => effectiveSettings.enableLyricsProgress;

  Future<void> setLyricsMode(LyricsMode mode) async {
    await updateRoomSettings(effectiveSettings.copyWith(lyricsMode: mode));
  }

  Future<void> setDisplayMode(DisplayMode mode) async {
    await updateRoomSettings(effectiveSettings.copyWith(displayMode: mode));
  }

  Future<void> setKtvMode(bool value) async {
    await updateRoomSettings(effectiveSettings.copyWith(ktvMode: value));
  }

  Future<void> setHideDisplayPanel(bool value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(hideDisplayPanel: value),
    );
  }

  Future<void> setEnableLyricsProgress(bool value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(enableLyricsProgress: value),
    );
  }

  // ---------------------------------------------------------------------------
  // Cleanup
  // ---------------------------------------------------------------------------

  @override
  void dispose() {
    _activeRoomState.removeListener(_onRoomStateChanged);
    _subscription?.cancel();
    super.dispose();
  }
}
