import '../models/room/room_settings.dart';
import '../models/song_unit.dart';
import '../player/player_view_model.dart';
import '../settings/settings_view_model.dart';
import '../tags/tag_view_model.dart';
import 'i_room.dart';

/// Local room implementation — wraps the existing TagViewModel, PlayerViewModel,
/// and SettingsViewModel to implement the [IRoom] interface.
///
/// Used when the user is either:
/// - Not in any room (standalone / local playback)
/// - Hosting a shared room (local state is authoritative)
class LocalRoom implements IRoom {
  final TagNotifier _tagVM;
  final PlayerNotifier _playerVM;
  final SettingsNotifier _settingsVM;

  LocalRoom({
    required TagNotifier tagVM,
    required PlayerNotifier playerVM,
    required SettingsNotifier settingsVM,
  })  : _tagVM = tagVM,
        _playerVM = playerVM,
        _settingsVM = settingsVM;

  // ---------------------------------------------------------------------------
  // Identity
  // ---------------------------------------------------------------------------

  @override
  String get id => 'local';

  @override
  String get name => _settingsVM.username;

  @override
  bool get isShared => false;

  @override
  RoomSettings get settings => const RoomSettings();

  // ---------------------------------------------------------------------------
  // Permissions (host always has full access)
  // ---------------------------------------------------------------------------

  @override
  bool get canControlPlayback => true;
  @override
  bool get canSkip => true;
  @override
  bool get canSeek => true;
  @override
  bool get canRemoveFromQueue => true;
  @override
  bool get canRearrangeQueue => true;

  // ---------------------------------------------------------------------------
  // Queue operations
  // ---------------------------------------------------------------------------

  @override
  List<SongUnit> get currentQueueSongs => _tagVM.queueSongUnits;

  @override
  int get currentIndex => _tagVM.currentIndex;

  @override
  Future<void> addToQueue(String songUnitId) async {
    await _tagVM.requestSong(songUnitId);
  }

  @override
  Future<bool> removeFromQueue(int flatIndex) async {
    return await _tagVM.removeFromQueue(flatIndex);
  }

  @override
  Future<void> reorderQueue(List<String> orderedIds) async {
    _tagVM.reorderQueueByIds(orderedIds);
  }

  @override
  Future<void> switchQueue(String queueId) async {
    await _tagVM.switchQueue(queueId, playerVM: _playerVM);
  }

  @override
  Future<void> jumpTo(int index) async {
    await _tagVM.jumpTo(index);
  }

  // ---------------------------------------------------------------------------
  // Playback
  // ---------------------------------------------------------------------------

  @override
  Future<void> play(SongUnit songUnit) async {
    await _playerVM.play(songUnit);
  }

  @override
  Future<void> stop() async {
    await _playerVM.stop();
  }

  @override
  Future<void> togglePlayPause() async {
    if (_playerVM.isPlaying) {
      await _playerVM.pause();
    } else {
      final song = _tagVM.currentSongUnit;
      if (song != null) await _playerVM.play(song);
    }
  }

  @override
  Future<void> seek(Duration position) async {
    await _playerVM.seekTo(position);
  }

  @override
  Future<void> skipNext() async {
    final next = _tagVM.currentSongUnit;
    if (next != null) await _playerVM.play(next);
  }

  @override
  Future<void> skipPrevious() async {
    await _tagVM.previous();
    final prev = _tagVM.currentSongUnit;
    if (prev != null) await _playerVM.play(prev);
  }

  // ---------------------------------------------------------------------------
  // Settings
  // ---------------------------------------------------------------------------

  @override
  Future<void> updateSettings(RoomSettings settings) async {
    // Local room doesn't persist to RoomSettings — settings are personal preferences
  }

  @override
  Future<void> updateSetting<T>(T Function(RoomSettings) updater) async {
    // Local room doesn't have room settings
  }
}
