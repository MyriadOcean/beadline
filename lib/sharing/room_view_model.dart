import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../app/providers.dart';
import '../models/beadline_url.dart';
import '../models/display_mode.dart';
import '../models/library_item.dart';
import '../models/lyrics_mode.dart';
import '../models/remote_song_unit.dart';
import '../models/room/active_room_state.dart';
import '../models/room/participant_permissions.dart';
import '../models/room/playback_device_routing.dart';
import '../models/room/room.dart';
import '../models/room/room_role.dart';
import '../models/room/room_settings.dart';
import '../models/sharing_protocol.dart';
import '../models/song_unit.dart';
import '../player/player_view_model.dart';
import '../player/thumbnail_cache.dart';
import '../tags/tag_view_model.dart';
import 'room_service.dart';

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

class RoomState {
  const RoomState({
    this.version = 0,
    this.remoteCurrentSongId,
    this.remotePositionMs = 0,
    this.remoteDurationMs = 0,
    this.remoteIsPlaying = false,
    this.remoteQueueIndex = -1,
  });
  final int version;
  final String? remoteCurrentSongId;
  final int remotePositionMs;
  final int remoteDurationMs;
  final bool remoteIsPlaying;
  final int remoteQueueIndex;

  RoomState bump() => RoomState(
    version: version + 1,
    remoteCurrentSongId: remoteCurrentSongId,
    remotePositionMs: remotePositionMs,
    remoteDurationMs: remoteDurationMs,
    remoteIsPlaying: remoteIsPlaying,
    remoteQueueIndex: remoteQueueIndex,
  );

  RoomState withRemotePlayback({
    String? songUnitId,
    int? positionMs,
    int? durationMs,
    bool? isPlaying,
    int? queueIndex,
  }) {
    return RoomState(
      version: version + 1,
      remoteCurrentSongId: songUnitId ?? remoteCurrentSongId,
      remotePositionMs: positionMs ?? remotePositionMs,
      remoteDurationMs: durationMs ?? remoteDurationMs,
      remoteIsPlaying: isPlaying ?? remoteIsPlaying,
      remoteQueueIndex: queueIndex ?? remoteQueueIndex,
    );
  }
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class RoomNotifier extends Notifier<RoomState> {
  late final RoomService _service;
  late final ActiveRoomState _activeRoom;
  StreamSubscription<SharingMessage>? _remoteMessageSub;
  VoidCallback? _remoteCatalogSub;

  @override
  RoomState build() {
    _service = ref.watch(roomServiceProvider);
    _activeRoom = _service.activeRoomState;
    _activeRoom.addListener(_onRoomChanged);
    ref.onDispose(() {
      _activeRoom.removeListener(_onRoomChanged);
      _remoteMessageSub?.cancel();
      if (_remoteCatalogSub != null) {
        ref.read(sharingClientProvider).remoteCatalog.removeListener(_remoteCatalogSub!);
      }
    });

    // Wire up server callbacks for queue/playback sync
    final server = ref.watch(sharingServerProvider);
    server.queueProvider = () async {
      try {
        final tagVM = ref.read(tagViewModelProvider.notifier);
        final queue = tagVM.queue;
        final entries = <Map<String, dynamic>>[];
        final now = DateTime.now().toUtc().toIso8601String();
        for (var i = 0; i < queue.length; i++) {
          final song = queue[i];
          entries.add({
            'id': const Uuid().v7(),
            'songUnitId': song.id,
            'order': i,
            'addedByUserId': 'host',
            'addedByDeviceName': 'Host',
            'addedAt': now,
          });
        }
        return entries;
      } catch (_) {
        return [];
      }
    };
    server.playbackStateProvider = () async {
      try {
        final playerVM = ref.read(playerViewModelProvider.notifier);
        final tagVM = ref.read(tagViewModelProvider.notifier);
        final currentSong = tagVM.currentSongUnit;
        if (currentSong != null) {
          return {
            'songUnitId': currentSong.id,
            'positionMs': playerVM.position.inMilliseconds,
            'durationMs': playerVM.duration.inMilliseconds,
            'isPlaying': playerVM.isPlaying,
            'queueIndex': tagVM.currentIndex,
          };
        }
        return null;
      } catch (_) {
        return null;
      }
    };
    server.onQueueChange = (QueueChange change) {
      try {
        final tagVM = ref.read(tagViewModelProvider.notifier);
        if (change.action == QueueChangeAction.add) {
          for (final entry in change.entries) {
            final songId = entry['songUnitId'] as String?;
            if (songId != null) tagVM.requestSong(songId);
          }
        } else if (change.action == QueueChangeAction.remove) {
          for (final entry in change.entries) {
            final songId = entry['songUnitId'] as String?;
            if (songId != null) {
              final queue = tagVM.queue;
              final idx = queue.indexWhere((s) => s.id == songId);
              if (idx >= 0) tagVM.removeFromQueue(idx);
            }
          }
        } else if (change.action == QueueChangeAction.reorder) {
          // Rebuild queue order from the change entries
          final orderedIds = change.entries
              .map((e) => e['songUnitId'] as String?)
              .whereType<String>()
              .toList();
          if (orderedIds.isNotEmpty && tagVM.queue.isNotEmpty) {
            tagVM.reorderQueueByIds(orderedIds);
          }
        }
      } catch (_) {}
    };
    server.onPlaybackAction = (PlaybackAction action) {
      try {
        final playerVM = ref.read(playerViewModelProvider.notifier);
        final tagVM = ref.read(tagViewModelProvider.notifier);
        switch (action) {
          case PlaybackAction(action: PlaybackActionType.play):
            // If a specific songUnitId was requested, jump to it first
            if (action.songUnitId != null && action.songUnitId!.isNotEmpty) {
              final idx = tagVM.queueSongUnits.indexWhere(
                (s) => s.id == action.songUnitId,
              );
              if (idx >= 0) {
                tagVM.jumpTo(idx);
                final song = tagVM.currentSongUnit;
                if (song != null) playerVM.play(song);
              }
            } else {
              final song = tagVM.currentSongUnit;
              if (song != null) playerVM.play(song);
            }
          case PlaybackAction(action: PlaybackActionType.pause):
            playerVM.pause();
          case PlaybackAction(action: PlaybackActionType.seek):
            if (action.positionMs != null) {
              playerVM.seekTo(Duration(milliseconds: action.positionMs!));
            }
          case PlaybackAction(action: PlaybackActionType.next):
            tagVM.next();
            final next = tagVM.currentSongUnit;
            if (next != null) playerVM.play(next);
          case PlaybackAction(action: PlaybackActionType.previous):
            tagVM.previous();
            final prev = tagVM.currentSongUnit;
            if (prev != null) playerVM.play(prev);
        }
      } catch (_) {}
    };
    server.thumbnailProvider = (String hash) async {
      try {
        final path = await ThumbnailCache.instance.getThumbnail(hash);
        if (path != null) {
          return File(path).readAsBytes();
        }
        return null;
      } catch (_) {
        return null;
      }
    };

    // Listen for remote room updates (queue sync, playback sync)
    final client = ref.watch(sharingClientProvider);
    _remoteMessageSub = client.messages.listen(_handleRemoteMessage);
    _remoteCatalogSub = () {
      _onRoomChanged();
      _fetchLibraryThumbnails();
    };
    client.remoteCatalog.addListener(_remoteCatalogSub!);

    // Broadcast queue/playback changes to guests when hosting

    return const RoomState();
  }

  void _onRoomChanged() => state = state.bump();

  void _handleRemoteMessage(SharingMessage message) {
    switch (message) {
      case final QueueSync sync:
        _handleQueueSync(sync);
      case final QueueChange change:
        _handleQueueChange(change);
      case final PlaybackSync sync:
        _handlePlaybackSync(sync);
      case final RoomSettingsBroadcast broadcast:
        _handleRoomSettingsBroadcast(broadcast);
      default:
        break;
    }
  }

  void _handleRoomSettingsBroadcast(RoomSettingsBroadcast broadcast) {
    try {
      final settings = RoomSettings.fromJson(broadcast.settingsJson);
      _activeRoom.updateRoom(
        _activeRoom.room.copyWith(settings: settings),
      );
    } catch (_) {}
  }

  void _handleQueueSync(QueueSync sync) {
    final sharedQM = ref.read(sharedQueueManagerProvider);
    // Skip if entries are identical to what we already have.
    final currentIds = sharedQM.state.value.entries.map((e) => e.id).join(',');
    final syncIds = sync.entries.map((e) => e['id'] as String? ?? '').join(',');
    if (currentIds.isNotEmpty && currentIds == syncIds) return;

    sharedQM.clear();
    for (final entryJson in sync.entries) {
      sharedQM.addEntryFromJson(entryJson);
    }
    _syncGuestQueueFromShared();
    state = state.bump();
  }

  void _handleQueueChange(QueueChange change) {
    final sharedQM = ref.read(sharedQueueManagerProvider);
    sharedQM.applyRemoteChange(change);
    _syncGuestQueueFromShared();
    state = state.bump();
  }

  void _syncGuestQueueFromShared() {
    if (!isGuest) return;
    try {
      final sharedQM = ref.read(sharedQueueManagerProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final client = ref.read(sharingClientProvider);
      final catalog = client.remoteCatalog.value;
      final entries = sharedQM.state.value.entries;
      final songs = <SongUnit>[];
      final items = <QueueDisplayItem>[];

      for (var i = 0; i < entries.length; i++) {
        // Look up song in remote catalog without marking as "remote"
        // to avoid the RemoteBadge in the queue UI.
        RemoteSongUnit? remoteSong;
        for (final r in catalog) {
          if (r.id == entries[i].songUnitId) {
            remoteSong = r;
            break;
          }
        }
        if (remoteSong != null) {
          final song = SongUnit(
            id: remoteSong.id,
            metadata: remoteSong.metadata,
            sources: remoteSong.sources,
            preferences: remoteSong.preferences,
            tagIds: remoteSong.tagIds,
          );
          songs.add(song);
          items.add(QueueDisplayItem.song(
            songUnit: song,
            flatIndex: i,
            playlistItemId: entries[i].id,
          ));
        }
      }

      tagVM.setGuestQueue(
        queueSongs: songs,
        displayItems: items,
        // Preserve existing index — PlaybackSync is the source of truth
        currentIndex: tagVM.currentIndex,
      );

      // Download missing thumbnails from host
      _fetchMissingThumbnails(songs);
    } catch (_) {}
  }

  void _fetchMissingThumbnails(List<SongUnit> songs) {
    _fetchThumbnails(songs);
  }

  void _fetchLibraryThumbnails() {
    if (!isGuest) return;
    final items = roomLibraryItems;
    final songs = items.map((i) => i.songUnit).toList();
    _fetchThumbnails(songs);
  }

  void _fetchThumbnails(List<SongUnit> songs) {
    if (!isGuest) return;
    final serverUrl = _activeRoom.remoteServerUrl;
    if (serverUrl == null) return;
    final beadlineUrl = BeadlineUrl.parse(serverUrl);
    Future.microtask(() async {
      var downloaded = false;
      for (final song in songs) {
        final hash = song.metadata.thumbnailSourceId;
        if (hash == null || hash.length != 64) continue;
        final cached = await ThumbnailCache.instance.getThumbnail(hash);
        if (cached != null) continue;
        try {
          final client = HttpClient();
          final request = await client
              .getUrl(Uri.parse('http://${beadlineUrl.host}:${beadlineUrl.port}/thumbnail/$hash'));
          final response = await request.close().timeout(const Duration(seconds: 5));
          if (response.statusCode == 200) {
            final bytes = await response.fold<List<int>>(
              <int>[], (prev, chunk) => prev..addAll(chunk),
            );
            await ThumbnailCache.instance.cacheFromBytes(bytes);
            downloaded = true;
          }
          client.close();
        } catch (_) {}
      }
      if (downloaded) {
        state = state.bump();
      }
    });
  }

  void _handlePlaybackSync(PlaybackSync sync) {
    final oldIndex = state.remoteQueueIndex;
    state = state.withRemotePlayback(
      songUnitId: sync.songUnitId.isNotEmpty ? sync.songUnitId : null,
      positionMs: sync.positionMs,
      durationMs: sync.durationMs,
      isPlaying: sync.isPlaying,
      queueIndex: sync.queueIndex,
    );
    if (isGuest) {
      try {
        final playerVM = ref.read(playerViewModelProvider.notifier);
        final tagVM = ref.read(tagViewModelProvider.notifier);
        final song = sync.songUnitId.isNotEmpty
            ? tagVM.getRemoteSongUnit(sync.songUnitId)
            : null;
        playerVM.setRemotePlaybackState(
          songUnit: song,
          position: Duration(milliseconds: sync.positionMs),
          duration: Duration(milliseconds: sync.durationMs),
          isPlaying: sync.isPlaying,
        );
        if (oldIndex != sync.queueIndex) {
          tagVM.updateGuestIndex(sync.queueIndex);
        }
      } catch (_) {}
    }
  }

  /// Shared queue entries for guest display.
  List<Map<String, dynamic>> get guestQueueEntries {
    if (!isGuest) return [];
    final sharedQM = ref.read(sharedQueueManagerProvider);
    return sharedQM.state.value.entries
        .map((e) => e.toJson())
        .toList();
  }

  /// Library items from the host's catalog (for guest library panel).
  List<LibraryItem> get roomLibraryItems {
    if (!isGuest || !canViewLibrary) return [];
    final client = ref.read(sharingClientProvider);
    return client.remoteCatalog.value.map((remote) {
      final songUnit = SongUnit(
        id: remote.id,
        metadata: remote.metadata,
        sources: remote.sources,
        preferences: remote.preferences,
        tagIds: remote.tagIds,
        libraryLocationId: 'remote:${remote.originServerUrl}',
      );
      return LibraryItem(songUnit);
    }).toList();
  }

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
  bool get canRemoveFromQueue => myPermissions.canRemoveFromQueue;
  bool get canRearrangeQueue => myPermissions.canRearrangeQueue;
  bool get canShuffleQueue => myPermissions.canShuffleQueue;
  bool get canUseRemoveAfterPlay => myPermissions.canUseRemoveAfterPlay;

  bool get shouldPlayAudio {
    if (role == RoomRole.host) return true;
    final routing = effectiveSettings.playbackDeviceRouting;
    return switch (routing.mode) {
      PlaybackRoutingMode.hostOnly => false,
      PlaybackRoutingMode.all => true,
      PlaybackRoutingMode.custom => routing.customDeviceIds.isEmpty,
    };
  }

  /// The `beadline://` URL for this server, or `null` if not sharing.
  String? get beadlineUrl {
    final server = ref.read(sharingServerProvider);
    return server.beadlineUrl;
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
  bool get enableLyricsProgress => effectiveSettings.enableLyricsProgress;

  Future<void> setLyricsMode(LyricsMode mode) async {
    await updateRoomSettings(effectiveSettings.copyWith(lyricsMode: mode));
    _broadcastRoomSettings();
  }

  Future<void> setDisplayMode(DisplayMode mode) async {
    await updateRoomSettings(effectiveSettings.copyWith(displayMode: mode));
    _broadcastRoomSettings();
  }

  Future<void> setEnableLyricsProgress(bool value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(enableLyricsProgress: value),
    );
    _broadcastRoomSettings();
  }

  Future<void> setCountdownDotSize(double value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(countdownDotSize: value),
    );
    _broadcastRoomSettings();
  }

  Future<void> setCountdownThreshold(int value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(countdownThreshold: value),
    );
    _broadcastRoomSettings();
  }

  Future<void> setCountdownDisplaySeconds(int value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(countdownDisplaySeconds: value),
    );
    _broadcastRoomSettings();
  }

  Future<void> setNextLyricPreviewThreshold(int value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(nextLyricPreviewThreshold: value),
    );
    _broadcastRoomSettings();
  }

  Future<void> setLyricFadeDelay(int value) async {
    await updateRoomSettings(
      effectiveSettings.copyWith(lyricFadeDelay: value),
    );
    _broadcastRoomSettings();
  }

  Future<void> setSkipIntro(bool value) async {
    await updateRoomSettings(effectiveSettings.copyWith(skipIntro: value));
    _broadcastRoomSettings();
  }

  Future<void> setSkipBridge(bool value) async {
    await updateRoomSettings(effectiveSettings.copyWith(skipBridge: value));
    _broadcastRoomSettings();
  }

  Future<void> setSkipOutro(bool value) async {
    await updateRoomSettings(effectiveSettings.copyWith(skipOutro: value));
    _broadcastRoomSettings();
  }

  Future<void> setBreakKeepBeginning(int value) async {
    await updateRoomSettings(effectiveSettings.copyWith(breakKeepBeginning: value));
    _broadcastRoomSettings();
  }

  Future<void> setBreakKeepEnd(int value) async {
    await updateRoomSettings(effectiveSettings.copyWith(breakKeepEnd: value));
    _broadcastRoomSettings();
  }

  // ---------------------------------------------------------------------------
  // Remote queue operations (for RemoteRoom)
  // ---------------------------------------------------------------------------

  Future<void> addToRemoteQueue(String songUnitId) async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      await client.send(QueueChange(
        queueId: tagVM.activeQueueId,
        action: QueueChangeAction.add,
        entries: [{'songUnitId': songUnitId}],
        timestamp: DateTime.now().toIso8601String(),
      ));
    } catch (_) {}
  }

  Future<void> removeFromRemoteQueue(int flatIndex) async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final songs = tagVM.queueSongUnits;
      if (flatIndex < 0 || flatIndex >= songs.length) return;
      final songId = songs[flatIndex].id;
      await client.send(QueueChange(
        queueId: tagVM.activeQueueId,
        action: QueueChangeAction.remove,
        entries: [{'songUnitId': songId}],
        timestamp: DateTime.now().toIso8601String(),
      ));
    } catch (_) {}
  }

  Future<void> reorderRemoteQueue(List<String> orderedIds) async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      await client.send(QueueChange(
        queueId: tagVM.activeQueueId,
        action: QueueChangeAction.reorder,
        entries: orderedIds.map((id) => {'songUnitId': id}).toList(),
        timestamp: DateTime.now().toIso8601String(),
      ));
    } catch (_) {}
  }

  Future<void> switchRemoteQueue(String queueId) async {
    if (!isGuest) return;
    // Guest queue switching is not yet supported — sends request to host
  }

  Future<void> jumpToRemote(int index) async {
    if (!isGuest) return;
    // No-op: the host resolves the index from songUnitId in playRemote.
    // This is only called from onSongTap before playRemote, so the host
    // will handle the actual index change when it receives the play action.
  }

  // ---------------------------------------------------------------------------
  // Remote playback operations (for RemoteRoom)
  // ---------------------------------------------------------------------------

  Future<void> playRemote(SongUnit songUnit) async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      await client.send(PlaybackAction(
        action: PlaybackActionType.play,
        songUnitId: songUnit.id,
      ));
    } catch (_) {}
  }

  Future<void> stopRemote() async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      await client.send(PlaybackAction(
        action: PlaybackActionType.pause,
      ));
    } catch (_) {}
  }

  Future<void> togglePlayPauseRemote() async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      final action = state.remoteIsPlaying
          ? PlaybackActionType.pause
          : PlaybackActionType.play;
      await client.send(PlaybackAction(action: action));
    } catch (_) {}
  }

  Future<void> seekRemote(Duration position) async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      await client.send(PlaybackAction(
        action: PlaybackActionType.seek,
        positionMs: position.inMilliseconds,
      ));
    } catch (_) {}
  }

  Future<void> skipNextRemote() async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      await client.send(PlaybackAction(action: PlaybackActionType.next));
    } catch (_) {}
  }

  Future<void> skipPreviousRemote() async {
    if (!isGuest) return;
    try {
      final client = ref.read(sharingClientProvider);
      await client.send(PlaybackAction(action: PlaybackActionType.previous));
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Guest queue helpers
  // ---------------------------------------------------------------------------

  List<SongUnit> get guestQueueSongs {
    final tagVM = ref.read(tagViewModelProvider.notifier);
    return tagVM.queueSongUnits;
  }

  int get guestQueueIndex {
    final tagVM = ref.read(tagViewModelProvider.notifier);
    return tagVM.currentIndex;
  }

  void _broadcastRoomSettings() {
    if (!isHosting) return;
    try {
      final server = ref.read(sharingServerProvider);
      if (server.isRunning) {
        server.broadcast(RoomSettingsBroadcast(
          settingsJson: effectiveSettings.toJson(),
        ));
      }
    } catch (_) {}
  }
}

/// Provider (in providers.dart, re-exported for convenience)
final roomViewModelProvider =
    NotifierProvider<RoomNotifier, RoomState>(RoomNotifier.new);
