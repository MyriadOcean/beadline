import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/providers.dart';
import '../models/display_mode.dart';
import '../models/lyrics_mode.dart';
import '../models/room/active_room_state.dart';
import '../models/room/participant_permissions.dart';
import '../models/room/playback_device_routing.dart';
import '../models/room/room.dart';
import '../models/room/room_role.dart';
import '../models/room/room_settings.dart';
import '../services/room_service.dart';

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

class RoomState {
  const RoomState({this.version = 0});
  final int version;
  RoomState bump() => RoomState(version: version + 1);
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class RoomNotifier extends Notifier<RoomState> {
  late final RoomService _service;
  late final ActiveRoomState _activeRoom;

  @override
  RoomState build() {
    _service = ref.watch(roomServiceProvider);
    _activeRoom = _service.activeRoomState;
    _activeRoom.addListener(_onRoomChanged);
    ref.onDispose(() => _activeRoom.removeListener(_onRoomChanged));
    return const RoomState();
  }

  void _onRoomChanged() => state = state.bump();

  // --- Accessors ---

  Room get myRoom => _service.myRoom;
  ActiveRoomState get activeRoom => _activeRoom;
  Room get effectiveRoom => _activeRoom.room;
  RoomSettings get effectiveSettings => _activeRoom.room.settings;
  RoomRole get role => _activeRoom.role;
  bool get isHosting => _activeRoom.isHosting;
  bool get isGuest => _activeRoom.isGuest;
  bool get isLocalRoom => _activeRoom.isLocalRoom;
  bool get isRemoteRoom => _activeRoom.isRemoteRoom;
  ParticipantPermissions get myPermissions => _activeRoom.myPermissions;

  bool get canAddToQueue => myPermissions.canAddToQueue;
  bool get canViewLibrary => myPermissions.canViewLibrary;
  bool get canViewPlaylists => myPermissions.canViewPlaylists;
  bool get canControlPlayback => myPermissions.canControlPlayback;
  bool get canSkip => myPermissions.canSkip;
  bool get canSeek => myPermissions.canSeek;

  bool get shouldPlayAudio {
    if (role == RoomRole.host) return true;
    final routing = effectiveSettings.playbackDeviceRouting;
    return switch (routing.mode) {
      PlaybackRoutingMode.hostOnly => false,
      PlaybackRoutingMode.all => true,
      PlaybackRoutingMode.custom => routing.customDeviceIds.isEmpty,
    };
  }

  // --- Room lifecycle ---

  Future<void> initialize({
    List<Room>? rooms,
    String defaultName = 'My Room',
  }) async {
    _service.loadOrCreateRoom(rooms: rooms, defaultName: defaultName);
    state = state.bump();
  }

  Future<void> updateRoomSettings(RoomSettings settings) async {
    await _service.updateMyRoomSettings(settings);
    state = state.bump();
  }

  Future<void> updateRoomName(String name) async {
    await _service.updateMyRoomName(name);
    state = state.bump();
  }

  // --- Sharing ---

  Future<void> startSharing({int port = 18520}) async {
    await _service.startSharing(port: port);
    state = state.bump();
  }

  Future<void> stopSharing() async {
    await _service.stopSharing();
    state = state.bump();
  }

  // --- Join/Leave ---

  Future<void> joinRoom(String serverUrl) async {
    await _service.joinRoom(serverUrl);
    state = state.bump();
  }

  Future<void> leaveRoom() async {
    await _service.leaveRoom();
    state = state.bump();
  }

  // --- Discovery ---

  ValueNotifier<List<DiscoveredRoom>> get nearbyRooms => _service.nearbyRooms;

  Future<void> startDiscovering() => _service.startDiscovering();
  Future<void> stopDiscovering() => _service.stopDiscovering();

  // --- Participant management ---

  Future<void> updateParticipantPermissions(
    String deviceId,
    ParticipantPermissions permissions,
  ) async {
    await _service.updateParticipantPermissions(deviceId, permissions);
    state = state.bump();
  }

  Future<void> setPlaybackDeviceRouting(PlaybackDeviceRouting routing) async {
    _service.setPlaybackDeviceRouting(routing);
    state = state.bump();
  }

  // --- Effective settings helpers ---

  LyricsMode get lyricsMode => effectiveSettings.lyricsMode;
  DisplayMode get displayMode => effectiveSettings.displayMode;
  bool get ktvMode => effectiveSettings.ktvMode;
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

  Future<void> setEnableLyricsProgress(bool value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(enableLyricsProgress: value),
    );
  }
}

/// Provider (in providers.dart, re-exported for convenience)
final roomViewModelProvider =
    NotifierProvider<RoomNotifier, RoomState>(RoomNotifier.new);
