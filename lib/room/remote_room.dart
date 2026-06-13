import '../models/room/room.dart';
import '../models/room/room_settings.dart';
import '../models/song_unit.dart';
import '../sharing/room_view_model.dart';
import 'i_room.dart';

/// Remote room implementation — a guest connected to a host's shared room.
///
/// Queue and playback operations are sent to the host via the room protocol.
/// Settings are received from the host via broadcasts.
class RemoteRoom implements IRoom {
  final RoomNotifier _roomVM;
  final Room _room;

  RemoteRoom({
    required RoomNotifier roomVM,
    required Room room,
  })  : _roomVM = roomVM,
        _room = room;

  // ---------------------------------------------------------------------------
  // Identity
  // ---------------------------------------------------------------------------

  @override
  String get id => _room.id;

  @override
  String get name => _room.name;

  @override
  bool get isShared => true;

  @override
  RoomSettings get settings => _room.settings;

  // ---------------------------------------------------------------------------
  // Permissions (from host settings)
  // ---------------------------------------------------------------------------

  @override
  bool get canControlPlayback => _room.settings.defaultParticipantPermissions.canControlPlayback;
  @override
  bool get canSkip => _room.settings.defaultParticipantPermissions.canSkip;
  @override
  bool get canSeek => _room.settings.defaultParticipantPermissions.canSeek;
  @override
  bool get canRemoveFromQueue => _room.settings.defaultParticipantPermissions.canRemoveFromQueue;
  @override
  bool get canRearrangeQueue => _room.settings.defaultParticipantPermissions.canRearrangeQueue;

  // ---------------------------------------------------------------------------
  // Queue operations
  // ---------------------------------------------------------------------------

  @override
  List<SongUnit> get currentQueueSongs => _roomVM.guestQueueSongs;

  @override
  int get currentIndex => _roomVM.guestQueueIndex;

  @override
  Future<void> addToQueue(String songUnitId) async {
    await _roomVM.addToRemoteQueue(songUnitId);
  }

  @override
  Future<bool> removeFromQueue(int flatIndex) async {
    await _roomVM.removeFromRemoteQueue(flatIndex);
    return false;
  }

  @override
  Future<void> reorderQueue(List<String> orderedIds) async {
    await _roomVM.reorderRemoteQueue(orderedIds);
  }

  @override
  Future<void> switchQueue(String queueId) async {
    await _roomVM.switchRemoteQueue(queueId);
  }

  @override
  Future<void> jumpTo(int index) async {
    await _roomVM.jumpToRemote(index);
  }

  // ---------------------------------------------------------------------------
  // Playback
  // ---------------------------------------------------------------------------

  @override
  Future<void> play(SongUnit songUnit) async {
    await _roomVM.playRemote(songUnit);
  }

  @override
  Future<void> stop() async {
    await _roomVM.stopRemote();
  }

  @override
  Future<void> togglePlayPause() async {
    await _roomVM.togglePlayPauseRemote();
  }

  @override
  Future<void> seek(Duration position) async {
    await _roomVM.seekRemote(position);
  }

  @override
  Future<void> skipNext() async {
    await _roomVM.skipNextRemote();
  }

  @override
  Future<void> skipPrevious() async {
    await _roomVM.skipPreviousRemote();
  }

  // ---------------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------------

  @override
  Future<void> updateSettings(RoomSettings settings) async {
    // Guest cannot change room settings
  }

  @override
  Future<void> updateSetting<T>(T Function(RoomSettings) updater) async {
    // Guest cannot change room settings
  }
}
