import '../models/room/room_settings.dart';
import '../models/song_unit.dart';

/// Unified room interface — the "trait" that both LocalRoom and RemoteRoom implement.
///
/// The rest of the app only interacts with [IRoom]. It doesn't know or care
/// whether the room is local (host or standalone) or remote (guest connected
/// via WebSocket). Permission checks live here, not scattered in widgets.
abstract class IRoom {
  // ---------------------------------------------------------------------------
  // Identity
  // ---------------------------------------------------------------------------

  String get id;
  String get name;
  bool get isShared;
  RoomSettings get settings;

  // ---------------------------------------------------------------------------
  // Permissions (derived from settings)
  // ---------------------------------------------------------------------------

  bool get canControlPlayback;
  bool get canSkip;
  bool get canSeek;
  bool get canRemoveFromQueue;
  bool get canRearrangeQueue;

  // ---------------------------------------------------------------------------
  // Queue operations
  // ---------------------------------------------------------------------------

  List<SongUnit> get currentQueueSongs;
  int get currentIndex;

  Future<void> addToQueue(String songUnitId);
  Future<bool> removeFromQueue(int flatIndex);
  Future<void> reorderQueue(List<String> orderedIds);
  Future<void> switchQueue(String queueId);
  Future<void> jumpTo(int index);

  // ---------------------------------------------------------------------------
  // Playback
  // ---------------------------------------------------------------------------

  Future<void> play(SongUnit songUnit);
  Future<void> stop();
  Future<void> togglePlayPause();
  Future<void> seek(Duration position);
  Future<void> skipNext();
  Future<void> skipPrevious();

  // ---------------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------------

  Future<void> updateSettings(RoomSettings settings);
  Future<void> updateSetting<T>(T Function(RoomSettings) updater);
}
