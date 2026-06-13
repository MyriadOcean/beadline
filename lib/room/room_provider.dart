import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../player/player_view_model.dart';
import '../settings/settings_view_model.dart';
import '../sharing/room_view_model.dart';
import '../tags/tag_view_model.dart';
import 'i_room.dart';
import 'local_room.dart';
import 'remote_room.dart';

/// Provides the current [IRoom] instance based on the user's room state.
///
/// When the user is not in a room (or hosting), this returns a [LocalRoom]
/// that wraps the local TagViewModel + PlayerViewModel.
///
/// When the user is a guest in a remote room, this returns a [RemoteRoom]
/// that sends operations to the host.
///
/// Usage:
/// ```dart
/// final room = ref.watch(roomProvider);
/// await room.addToQueue(songUnitId);
/// // No need to check isGuest, isHosting, etc.
/// ```
final roomProvider = Provider<IRoom>((ref) {
  final roomVM = ref.watch(roomViewModelProvider.notifier);
  final tagVM = ref.watch(tagViewModelProvider.notifier);
  final playerVM = ref.watch(playerViewModelProvider.notifier);
  final settingsVM = ref.watch(settingsViewModelProvider.notifier);

  if (roomVM.isGuest) {
    return RemoteRoom(
      roomVM: roomVM,
      room: roomVM.effectiveRoom,
    );
  }

  return LocalRoom(
    tagVM: tagVM,
    playerVM: playerVM,
    settingsVM: settingsVM,
  );
});
