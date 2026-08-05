import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../app/providers.dart';
import '../models/beadline_url.dart';
import '../models/library_item.dart';
import '../models/remote_song_unit.dart';
import '../room/room_state.dart';
import '../room/room_extensions.dart';
import '../src/rust/api/sharing_api.dart';
import '../models/sharing_protocol.dart';
import '../models/song_unit.dart';
import '../player/player_engine.dart' show AudioMode;
import '../player/playback_mode.dart';
import '../player/player_view_model.dart';
import '../player/thumbnail_cache.dart';
import '../settings/settings_view_model.dart';
import '../src/rust/api/tag_api.dart';
import '../tags/tag_view_model.dart';
import 'room_remote_ops_mixin.dart';
import 'room_service.dart';
import 'room_settings_mixin.dart';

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

class RoomNotifier extends Notifier<RoomState>
    with RoomSettingsMixin, RoomRemoteOpsMixin {
  late final RoomService _service;
  StreamSubscription<SharingMessage>? _remoteMessageSub;
  VoidCallback? _remoteCatalogSub;

  @override
  RoomState build() {
    _service = ref.watch(roomServiceProvider);
    ref.onDispose(() {
      _remoteMessageSub?.cancel();
      if (_remoteCatalogSub != null) {
        ref
            .read(sharingClientProvider)
            .remoteCatalog
            .removeListener(_remoteCatalogSub!);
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
            if (action.songUnitId != null && action.songUnitId!.isNotEmpty) {
              // Use explicit queueIndex if provided (handles duplicate songs),
              // otherwise fall back to songUnitId lookup
              final idx =
                  (action.queueIndex != null &&
                      action.queueIndex! >= 0 &&
                      action.queueIndex! < tagVM.queueSongUnits.length &&
                      tagVM.queueSongUnits[action.queueIndex!].id ==
                          action.songUnitId)
                  ? action.queueIndex!
                  : tagVM.queueSongUnits.indexWhere(
                      (s) => s.id == action.songUnitId,
                    );
              if (idx >= 0) {
                tagVM.jumpTo(idx).then((_) {
                  final song = tagVM.currentSongUnit;
                  if (song != null) playerVM.play(song);
                  _broadcastPlaybackImmediate();
                });
              }
            } else {
              playerVM.resume();
            }
          case PlaybackAction(action: PlaybackActionType.pause):
            playerVM.pause();
            _broadcastPlaybackImmediate();
          case PlaybackAction(action: PlaybackActionType.seek):
            if (action.positionMs != null) {
              playerVM.seekTo(Duration(milliseconds: action.positionMs!));
            }
            _broadcastPlaybackImmediate();
          case PlaybackAction(action: PlaybackActionType.next):
            tagVM.next().then((_) {
              final next = tagVM.currentSongUnit;
              if (next != null) playerVM.play(next);
              _broadcastPlaybackImmediate();
            });
          case PlaybackAction(action: PlaybackActionType.previous):
            tagVM.previous().then((_) {
              final prev = tagVM.currentSongUnit;
              if (prev != null) playerVM.play(prev);
              _broadcastPlaybackImmediate();
            });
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

    // Sync room state from Rust on first build
    _syncActiveRoomFromRust();

    // Broadcast queue/playback changes to guests when hosting

    return const RoomState();
  }

  void _onRoomChanged() => state = state.bump();

  void _handleRemoteMessage(SharingMessage message) {
    debugPrint('[RoomVM] _handleRemoteMessage: ${message.runtimeType}');
    switch (message) {
      case final CatalogResponse catalog:
        _handleCatalogResponse(catalog);
      case final QueueSync sync:
        _handleQueueSync(sync);
      case final QueueChange change:
        _handleQueueChange(change);
      case final PlaybackSync sync:
        _handlePlaybackSync(sync);
      case final RoomSettingsBroadcast broadcast:
        _handleRoomSettingsBroadcast(broadcast);
      case final SettingsChange change:
        _handleSettingsChange(change);
      default:
        break;
    }
  }

  void _handleCatalogResponse(CatalogResponse catalog) {
    try {
      debugPrint(
        '[RoomVM] _handleCatalogResponse: ${catalog.songUnits.length} songs',
      );
      final client = ref.read(sharingClientProvider);
      // Parse catalog as SongUnit (not RemoteSongUnit — catalog comes from
      // the host's local library as SongUnit.toJson(), not RemoteSongUnit)
      final songs = catalog.songUnits
          .map((json) => SongUnit.fromJson(json))
          .toList();
      debugPrint('[RoomVM] Parsed ${songs.length} SongUnits');
      // Store as RemoteSongUnit-compatible list for queue sync
      client.remoteCatalog.value = songs
          .map(
            (s) => RemoteSongUnit(
              id: s.id,
              metadata: s.metadata,
              sources: s.sources,
              originUserId: '',
              originServerUrl: '',
              preferences: s.preferences,
              tagIds: s.tagIds,
            ),
          )
          .toList();
      debugPrint(
        '[RoomVM] remoteCatalog updated, now has ${client.remoteCatalog.value.length} songs',
      );
      _syncGuestQueueFromShared();
    } catch (e) {
      debugPrint('[RoomVM] _handleCatalogResponse error: $e');
    }
  }

  void _handleRoomSettingsBroadcast(RoomSettingsBroadcast broadcast) {
    try {
      final settingsMap = broadcast.settingsJson;
      if (settingsMap is! Map<String, dynamic>) return;
      final settings = RoomSettingsJson.fromJson(settingsMap);
      final current = activeRoomState.room;
      updateActiveRoom(
        room: Room(
          id: current.id,
          name: current.name,
          isShared: current.isShared,
          settings: settings,
          port: current.port,
        ),
      );
      _service.refreshActiveRoomCache();
      if (isGuest) {
        _applySettingsToLocalVMs(settings);
      }
      state = state.bump();
    } catch (_) {}
  }

  /// Handle settings change from participant (host only).
  void _handleSettingsChange(SettingsChange change) {
    if (!isHosting) return;
    try {
      final settingsMap = change.settingsJson;
      if (settingsMap is! Map<String, dynamic>) return;
      final newSettings = RoomSettingsJson.fromJson(settingsMap);
      final current = effectiveSettings;
      final merged = current.copyWith(
        displayMode: newSettings.displayMode,
        lyricsMode: newSettings.lyricsMode,
        audioMode: newSettings.audioMode,
        playbackMode: newSettings.playbackMode,
        sourceSelection: newSettings.sourceSelection,
      );
      updateRoomSettings(merged);
    } catch (_) {}
  }

  /// Apply synced room settings to local player/tag/settings VMs.
  Future<void> _applySettingsToLocalVMs(RoomSettings settings) async {
    try {
      final playerVM = ref.read(playerViewModelProvider.notifier);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final settingsVM = ref.read(settingsViewModelProvider.notifier);

      // Display mode & lyrics mode
      settingsVM.setDisplayMode(settings.displayMode);
      settingsVM.setLyricsMode(settings.lyricsMode);

      // Audio mode — only switch if not already in the correct mode
      final currentAudioMode = playerVM.audioMode;
      if (settings.audioMode == 'accompaniment' &&
          currentAudioMode != AudioMode.accompaniment) {
        await playerVM.switchToAccompaniment();
      } else if (settings.audioMode == 'original' &&
          currentAudioMode != AudioMode.original) {
        await playerVM.switchToOriginal();
      }

      // Playback mode
      final mode = PlaybackMode.values.asNameMap()[settings.playbackMode];
      if (mode != null) tagVM.setPlaybackMode(mode);

      // Source selection — apply to current song's preferences
      if (settings.sourceSelection.isNotEmpty) {
        final song = playerVM.currentSongUnit;
        if (song != null) {
          await playerVM.updateSourceSelection(
            audioSourceId: settings.sourceSelection['audio'],
            accompanimentSourceId: settings.sourceSelection['accompaniment'],
            hoverSourceId: settings.sourceSelection['hover'],
            displaySourceId: settings.sourceSelection['display'],
          );
        }
      }
    } catch (_) {}
  }

  void _handleQueueSync(QueueSync sync) {
    final sharedQM = ref.read(sharedQueueManagerProvider);
    final syncIds = sync.entries
        .map((e) => e['songUnitId'] as String? ?? '')
        .join(',');
    final currentIds = sharedQM.state.value.entries
        .map((e) => e.songUnitId)
        .join(',');
    if (currentIds == syncIds) return;

    // Queue actually changed — update sharedQM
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
          items.add(
            QueueDisplayItem.song(
              songUnit: song,
              flatIndex: i,
              playlistItemId: entries[i].id,
            ),
          );
        }
      }

      if (songs.isEmpty) return;

      final existingIds = tagVM.queueSongUnits.map((s) => s.id).join(',');
      final newIds = songs.map((s) => s.id).join(',');
      if (existingIds == newIds) return;

      final savedIndex = tagVM.currentIndex;
      tagVM.setGuestQueue(
        queueSongs: songs,
        displayItems: items,
        currentIndex: savedIndex,
      );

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
    final serverUrl = activeRoomState.remoteServerUrl;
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
          final request = await client.getUrl(
            Uri.parse(
              'http://${beadlineUrl.host}:${beadlineUrl.port + 1}/thumbnail/$hash',
            ),
          );
          final response = await request.close().timeout(
            const Duration(seconds: 5),
          );
          if (response.statusCode == 200) {
            final bytes = await response.fold<List<int>>(
              <int>[],
              (prev, chunk) => prev..addAll(chunk),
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
    final songId = sync.songUnitId.isNotEmpty ? sync.songUnitId : null;
    final sameSong = state.remoteCurrentSongId == songId;
    final sameIndex = state.remoteQueueIndex == sync.queueIndex;
    final samePlay = state.remoteIsPlaying == sync.isPlaying;
    debugPrint(
      '[RoomVM] _handlePlaybackSync: songId=$songId sameSong=$sameSong sameIndex=$sameIndex samePlay=$samePlay queueIndex=${sync.queueIndex}',
    );
    final stateChanged = !(sameSong && sameIndex && samePlay);
    if (stateChanged) {
      state = state.withRemotePlayback(
        songUnitId: songId,
        positionMs: sync.positionMs,
        durationMs: sync.durationMs,
        isPlaying: sync.isPlaying,
        queueIndex: sync.queueIndex,
      );
    }
    if (isGuest) {
      try {
        final playerVM = ref.read(playerViewModelProvider.notifier);
        final tagVM = ref.read(tagViewModelProvider.notifier);
        final song = sync.songUnitId.isNotEmpty
            ? tagVM.getRemoteSongUnit(sync.songUnitId)
            : null;
        final currentIndex = tagVM.currentIndex;
        if (currentIndex != sync.queueIndex) {
          tagVM.updateGuestIndex(sync.queueIndex);
          tagVM.getActiveQueue().then((q) {
            if (q?.metadata != null) {
              final old = q!.metadata!;
              tagVM.updateActiveQueue(
                TagMetadata(
                  isLocked: old.isLocked,
                  displayOrder: old.displayOrder,
                  items: old.items,
                  currentIndex: sync.queueIndex,
                  playbackPositionMs: old.playbackPositionMs,
                  wasPlaying: old.wasPlaying,
                  removeAfterPlay: old.removeAfterPlay,
                  isQueue: old.isQueue,
                  createdAt: old.createdAt,
                  updatedAt: DateTime.now(),
                ),
              );
            }
          });
        }
        playerVM.setRemotePlaybackState(
          songUnit: song,
          position: Duration(milliseconds: sync.positionMs),
          duration: Duration(milliseconds: sync.durationMs),
          isPlaying: sync.isPlaying,
        );
      } catch (_) {}
    }
  }

  /// Broadcast current playback state to guests immediately (host only).
  void _broadcastPlaybackImmediate() {
    try {
      final server = ref.read(sharingServerProvider);
      if (!server.isRunning) return;
      final playerVM = ref.read(playerViewModelProvider.notifier);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final currentSong = tagVM.currentSongUnit;
      server.broadcast(
        PlaybackSync(
          songUnitId: currentSong?.id ?? '',
          positionMs: playerVM.position.inMilliseconds,
          durationMs: playerVM.duration.inMilliseconds,
          isPlaying: playerVM.isPlaying,
          queueIndex: tagVM.currentIndex,
          timestamp: DateTime.now().toUtc().toIso8601String(),
        ),
      );
    } catch (_) {}
  }

  /// Shared queue entries for guest display.
  List<Map<String, dynamic>> get guestQueueEntries {
    if (!isGuest) return [];
    final sharedQM = ref.read(sharedQueueManagerProvider);
    return sharedQM.state.value.entries.map((e) => e.toJson()).toList();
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
  ActiveRoomState get activeRoom => activeRoomState;
  Room get effectiveRoom => activeRoomState.room;
  RoomSettings get effectiveSettings => activeRoomState.room.settings;
  RoomRole get role => activeRoomState.role;
  bool get isHosting => activeRoomState.isHosting;
  bool get isGuest => activeRoomState.isGuest;
  bool get isLocalRoom => activeRoomState.isLocalRoom;
  bool get isRemoteRoom => activeRoomState.isRemoteRoom;
  ParticipantPermissions get myPermissions => activeRoomState.myPermissions;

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

  Future<void> initialize({String defaultName = 'My Room'}) async {
    await _service.loadOrCreateRoom(defaultName: defaultName);
    await _syncActiveRoomFromRust();
    state = state.bump();
  }

  Future<void> updateRoomName(String name) async {
    await _service.updateMyRoomName(name);
    await _syncActiveRoomFromRust();
    state = state.bump();
  }

  // --- Sharing ---

  Future<void> startSharing({int port = 18520}) async {
    await _service.startSharing(port: port);
    state = state.bump();
    await _syncQueueToServer();
  }

  /// Push current queue, playback state, and catalog to the Rust server
  /// so newly connected clients receive it.
  Future<void> _syncQueueToServer() async {
    try {
      final server = ref.read(sharingServerProvider);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final queue = tagVM.queue;
      debugPrint(
        '[RoomVM] _syncQueueToServer: queue has ${queue.length} songs',
      );

      // Push queue
      final entries = <Map<String, dynamic>>[];
      final now = DateTime.now().toUtc().toIso8601String();
      for (var i = 0; i < queue.length; i++) {
        entries.add({
          'id': const Uuid().v7(),
          'songUnitId': queue[i].id,
          'order': i,
          'addedByUserId': 'host',
          'addedByDeviceName': 'Host',
          'addedAt': now,
        });
      }
      await server.updateQueueJson(
        jsonEncode({
          'type': 'queue_sync',
          'queueId': tagVM.activeQueueId,
          'entries': entries,
        }),
      );

      // Push playback state
      final playerVM = ref.read(playerViewModelProvider.notifier);
      final currentSong = tagVM.currentSongUnit;
      if (currentSong != null) {
        await server.updatePlaybackJson(
          jsonEncode({
            'type': 'playback_sync',
            'songUnitId': currentSong.id,
            'positionMs': playerVM.position.inMilliseconds,
            'durationMs': playerVM.duration.inMilliseconds,
            'isPlaying': playerVM.isPlaying,
            'queueIndex': tagVM.currentIndex,
            'timestamp': now,
          }),
        );
      }

      // Push catalog (song units as JSON array)
      try {
        final repo = ref.read(libraryRepositoryProvider);
        final allSongs = await repo.getAllSongUnits();
        final songJsons = allSongs.map((s) => s.toJson()).toList();
        await server.updateCatalogJson(
          jsonEncode({'type': 'catalog_response', 'songUnits': songJsons}),
        );
      } catch (_) {}
    } catch (_) {}
  }

  Future<void> stopSharing() async {
    await _service.stopSharing();
    state = state.bump();
  }

  // --- Join/Leave ---

  Future<void> joinRoom(String serverUrl) async {
    await _service.joinRoom(serverUrl);
    // Clear local queue so the guest starts fresh —
    // the host will send QueueSync with the real queue.
    try {
      final tagVM = ref.read(tagViewModelProvider.notifier);
      tagVM.setGuestQueue(queueSongs: [], displayItems: [], currentIndex: 0);
    } catch (_) {}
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
  Future<void> scanSubnetFallback({required int port}) =>
      _service.scanSubnetFallback(port: port);

  // --- Participant management ---

  Future<void> updateParticipantPermissions(
    String deviceId,
    ParticipantPermissions permissions,
  ) async {
    await _service.updateParticipantPermissions(deviceId, permissions);
    state = state.bump();
  }

  Future<void> setPlaybackDeviceRouting(PlaybackDeviceRouting routing) async {
    await _service.updatePlaybackDeviceRouting(routing);
    await _syncActiveRoomFromRust();
    state = state.bump();
  }

  // --- Effective settings helpers (delegated to RoomSettingsMixin) ---

  @override
  Future<void> updateRoomSettings(RoomSettings settings) async {
    await _service.updateMyRoomSettings(settings);
    await _syncActiveRoomFromRust();
    state = state.bump();
    _broadcastRoomSettings();
  }

  // --- Remote operations (delegated to RoomRemoteOpsMixin) ---

  Future<void> _syncActiveRoomFromRust() async {
    final state = await getActiveRoom();
    updateCachedActiveRoomState(state);
  }

  void _broadcastRoomSettings() {
    if (!isHosting) return;
    try {
      final server = ref.read(sharingServerProvider);
      if (server.isRunning) {
        server.broadcast(
          RoomSettingsBroadcast(settingsJson: effectiveSettings.toJson()),
        );
      }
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
}

/// Provider (in providers.dart, re-exported for convenience)
final roomViewModelProvider = NotifierProvider<RoomNotifier, RoomState>(
  RoomNotifier.new,
);
