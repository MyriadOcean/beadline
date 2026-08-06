import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../app/providers.dart';
import '../models/beadline_url.dart';
import '../models/display_mode.dart' as app_display;
import '../models/library_item.dart';
import '../models/remote_song_unit.dart';
import '../models/sharing_protocol.dart';
import '../models/song_unit.dart';
import '../models/tag_extensions.dart';
import '../player/playback_mode.dart';
import '../player/player_engine.dart' show AudioMode;
import '../player/player_view_model.dart';
import '../player/thumbnail_cache.dart';
import '../room/room_extensions.dart';
import '../room/room_state.dart';
import '../src/rust/api/sharing_api.dart';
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
    this.hostCastActive = false,
    this.hostCastDeviceName,
    this.hostCastPhase = 'idle',
    this.hostCastPositionMs = 0,
    this.hostCastDurationMs = 0,
    this.hostCastIsPlaying = false,
  });
  final int version;
  final String? remoteCurrentSongId;
  final int remotePositionMs;
  final int remoteDurationMs;
  final bool remoteIsPlaying;
  final int remoteQueueIndex;

  /// Host cast session visibility (guests): whether the host is currently
  /// casting and the mirror of the host's `CastStatusSnapshot` (phase as
  /// the camelCase `CastPhase` name, e.g. `"playing"`, `"buffering"`).
  final bool hostCastActive;
  final String? hostCastDeviceName;
  final String hostCastPhase;
  final int hostCastPositionMs;
  final int hostCastDurationMs;
  final bool hostCastIsPlaying;

  RoomState bump() => RoomState(
    version: version + 1,
    remoteCurrentSongId: remoteCurrentSongId,
    remotePositionMs: remotePositionMs,
    remoteDurationMs: remoteDurationMs,
    remoteIsPlaying: remoteIsPlaying,
    remoteQueueIndex: remoteQueueIndex,
    hostCastActive: hostCastActive,
    hostCastDeviceName: hostCastDeviceName,
    hostCastPhase: hostCastPhase,
    hostCastPositionMs: hostCastPositionMs,
    hostCastDurationMs: hostCastDurationMs,
    hostCastIsPlaying: hostCastIsPlaying,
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
      hostCastActive: hostCastActive,
      hostCastDeviceName: hostCastDeviceName,
      hostCastPhase: hostCastPhase,
      hostCastPositionMs: hostCastPositionMs,
      hostCastDurationMs: hostCastDurationMs,
      hostCastIsPlaying: hostCastIsPlaying,
    );
  }
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class RoomNotifier extends Notifier<RoomState>
    with RoomSettingsMixin, RoomRemoteOpsMixin {
  /// Not `late final`: Riverpod preserves the notifier instance across
  /// rebuilds and re-runs `build()`, so a `late final` field assigned in
  /// `build()` would throw `LateInitializationError` on the second run.
  late RoomService _service;
  StreamSubscription<SharingMessage>? _remoteMessageSub;
  VoidCallback? _remoteCatalogSub;

  /// Host→guest 10s truth tick (playback drift bound). Guests predict
  /// between events with the Rust playback clock; this tick is the only
  /// steady-state host→guest traffic while playing.
  Timer? _truthTimer;

  /// Guest-only 1s timer: advances the displayed position via the Rust
  /// playback clock (no network traffic —pure local prediction).
  Timer? _guestClockTimer;

  /// Guest seek bookkeeping: while a seek is in flight the guest mirrors the
  /// target position optimistically; syncs that echo an OLDER position are
  /// ignored until the host confirms the seek (or the timeout elapses).
  int? _pendingSeekTargetMs;
  Timer? _pendingSeekTimeout;

  /// Latest host queue list (`{id, name, itemCount, isActive}` maps) for the
  /// guest's queue-management dialog. Populated from QueueSync snapshots.
  List<Map<String, dynamic>> remoteQueueList = [];

  /// Signature of the last queue+catalog state pushed to the server; the
  /// full catalog (large) is only pushed when this changes.
  String? _lastQueueCatalogSignature;

  /// Plain-Dart settings-change signal for non-Riverpod subscribers.
  ///
  /// The cast session subscribes here (instead of `ref.listen`-ing
  /// `roomViewModelProvider`) and SettingsNotifier mirrors room settings
  /// through it: a Riverpod edge Cast→Room combined with Room→Player
  /// (listener) and Player→Cast (event-time reads) forms a cycle that
  /// Riverpod's debug cycle detection rejects
  /// (`CircularDependencyError: CastNotifier`).
  final StreamController<void> _roomSettingsChanged =
      StreamController.broadcast();

  /// Fires after room settings change (host edits, remote broadcast, or a
  /// participant's settings change) — always AFTER the Rust room cache the
  /// subscribers read has been refreshed.
  Stream<void> get roomSettingsChanged => _roomSettingsChanged.stream;

  @override
  RoomState build() {
    _service = ref.watch(roomServiceProvider);
    ref
      ..onDispose(() {
        _truthTimer?.cancel();
        _guestClockTimer?.cancel();
        _remoteMessageSub?.cancel();
        // Do NOT close `_roomSettingsChanged` here: Riverpod 3 runs
        // `onDispose` callbacks on EVERY rebuild (not just final disposal),
        // and closing the shared broadcast controller would permanently kill
        // the settings-sync stream that SettingsNotifier and CastViewModel
        // subscribe to. The controller is owned by this notifier and becomes
        // unreachable once the provider element is disposed.
        if (_remoteCatalogSub != null) {
          ref
              .read(sharingClientProvider)
              .remoteCatalog
              .removeListener(_remoteCatalogSub!);
        }
      })
      // Event-driven host→guest pushes:
      //  - queue/catalog: pushed when the host's queue changes;
      //  - playback: pushed on play/pause/song-change/seek events (jump > 1.5s).
      // Steady-state cadence is the 10s truth tick; nothing else polls.
      ..listen(tagViewModelProvider, (prev, next) {
        _maybePushQueueToServer();
      })
      ..listen(playerViewModelProvider, _maybePushPlayback);

    // Wire up server callbacks for queue/playback sync
    final server = ref.watch(sharingServerProvider)
      ..queueProvider = () async {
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
      }
      ..playbackStateProvider = () async {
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
      }
      ..onQueueChange = (QueueChange change) {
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
          } else if (change.action == QueueChangeAction.switchQueue) {
            // Switch the room's active queue. The target id travels in
            // `entries[0].queueId` (the `queueId` field carries the active
            // queue id on the wire, which a guest may not know).
            final targetId = change.entries
                .firstOrNull?['queueId'] as String?;
            if (targetId != null && targetId.isNotEmpty) {
              final playerVM = ref.read(playerViewModelProvider.notifier);
              tagVM.switchQueue(targetId, playerVM: playerVM);
            }
          } else if (change.action == QueueChangeAction.shuffle) {
            tagVM.shuffle(tagVM.activeQueueId);
          } else if (change.action == QueueChangeAction.clear) {
            final playerVM = ref.read(playerViewModelProvider.notifier);
            playerVM.stop();
            tagVM.clearQueue();
          } else if (change.action == QueueChangeAction.deduplicate) {
            tagVM.deduplicateQueue();
          } else if (change.action == QueueChangeAction.toggleRemoveAfterPlay) {
            tagVM.setRemoveAfterPlay(!tagVM.removeAfterPlay);
          }
        } catch (_) {}
      }
      ..onPlaybackAction = (PlaybackAction action) {
        debugPrint(
          '[RoomVM] onPlaybackAction: action=${action.action} '
          'posMs=${action.positionMs} song=${action.songUnitId}',
        );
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
                    _pushPlaybackToServer();
                  });
                }
              } else {
                playerVM.resume();
              }
            case PlaybackAction(action: PlaybackActionType.pause):
              playerVM.pause();
              _pushPlaybackToServer();
            case PlaybackAction(action: PlaybackActionType.seek):
              if (action.positionMs != null) {
                playerVM.seekTo(Duration(milliseconds: action.positionMs!));
              }
              _pushPlaybackToServer();
            case PlaybackAction(action: PlaybackActionType.next):
              tagVM.next().then((_) {
                final next = tagVM.currentSongUnit;
                if (next != null) playerVM.play(next);
                _pushPlaybackToServer();
              });
            case PlaybackAction(action: PlaybackActionType.previous):
              tagVM.previous().then((_) {
                final prev = tagVM.currentSongUnit;
                if (prev != null) playerVM.play(prev);
                _pushPlaybackToServer();
              });
          }
        } catch (_) {}
      }
      ..onSettingsChange = _handleSettingsChange
      ..onParticipantJoined = (ParticipantJoined joined) {
        // The server snapshots catalog + queue on join but not room
        // settings; push them so the new guest's mirror starts current
        // (otherwise it keeps its own defaults until the next change).
        _broadcastRoomSettings();
        // Update the host's participant roster (the server announces the
        // join via `broadcast_to_all_and_host`; the client-message path
        // below is guest-only, so the roster would otherwise stay empty).
        _service
            .addParticipant(
              deviceId: joined.deviceId,
              deviceName: joined.deviceName,
            )
            .then((_) => state = state.bump());
      }
      ..onParticipantLeft = (ParticipantLeft left) {
        // Same story: the server's `participant_left` reaches the host via
        // this server-message stream, not the client stream.
        _service.removeParticipant(left.deviceId).then((_) {
          state = state.bump();
        });
      }
      ..thumbnailProvider = (String hash) async {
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
      // A QueueSync may have arrived before the catalog (race on join), in
      // which case `_syncGuestQueueFromShared` bailed on unresolvable songs;
      // re-apply now that the catalog is populated.
      _syncGuestQueueFromShared();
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
      case final CastStatusSync sync:
        _handleCastStatusSync(sync);
      case final RoomSettingsBroadcast broadcast:
        _handleRoomSettingsBroadcast(broadcast);
      case final SettingsChange change:
        _handleSettingsChange(change);
      case final ParticipantJoined joined:
        _handleParticipantJoined(joined);
      case final ParticipantLeft left:
        _handleParticipantLeft(left);
      case final ParticipantList list:
        _handleParticipantList(list);
      default:
        break;
    }
  }

  /// Server-generated participant events: the host's participant roster and
  /// guests' "who else is here" view both come from the server now.
  void _handleParticipantJoined(ParticipantJoined joined) {
    debugPrint(
      '[RoomVM] participant joined: ${joined.deviceName} (${joined.deviceId})',
    );
    try {
      _service
          .addParticipant(
            deviceId: joined.deviceId,
            deviceName: joined.deviceName,
          )
          .then((_) => state = state.bump());
    } catch (_) {}
  }

  void _handleParticipantLeft(ParticipantLeft left) {
    debugPrint('[RoomVM] participant left: ${left.deviceId}');
    try {
      _service.removeParticipant(left.deviceId).then((_) {
        state = state.bump();
      });
    } catch (_) {}
  }

  void _handleParticipantList(ParticipantList list) {
    try {
      final participants = list.participantsJson
          .map(
            (json) => RoomParticipant(
              deviceId: json['deviceId'] as String? ?? '',
              deviceName: json['deviceName'] as String? ?? '',
              role: RoomRole.participant,
              // The server attaches each device's effective permissions
              // (per-device override, else the room default) so guests
              // inherit the HOST's grants — never the local room settings.
              permissions: json['permissions'] is Map<String, dynamic>
                  ? _permissionsFromJson(json['permissions'] as Map<String, dynamic>)
                  : effectiveSettings.defaultParticipantPermissions,
            ),
          )
          .toList();
      debugPrint(
        '[RoomVM] participant list: ${participants.length} devices, '
        'ctl=${participants.map((p) => p.permissions.canControlPlayback).join(',')}',
      );
      _service.setParticipantList(participants).then((_) {
        state = state.bump();
      });
    } catch (e) {
      debugPrint('[RoomVM] participant list failed: $e');
    }
  }

  static ParticipantPermissions _permissionsFromJson(
    Map<String, dynamic> json,
  ) {
    bool b(String key, bool fallback) => json[key] as bool? ?? fallback;
    // Missing fields fall back to true (the room default semantics).
    return ParticipantPermissions(
      canAddToQueue: b('canAddToQueue', true),
      canViewLibrary: b('canViewLibrary', true),
      canViewPlaylists: b('canViewPlaylists', true),
      canControlPlayback: b('canControlPlayback', true),
      canSkip: b('canSkip', true),
      canSeek: b('canSeek', true),
      canRemoveFromQueue: b('canRemoveFromQueue', true),
      canRearrangeQueue: b('canRearrangeQueue', true),
      canShuffleQueue: b('canShuffleQueue', true),
      canUseRemoveAfterPlay: b('canUseRemoveAfterPlay', true),
    );
  }

  void _handleCatalogResponse(CatalogResponse catalog) {
    try {
      debugPrint(
        '[RoomVM] _handleCatalogResponse: ${catalog.songUnits.length} songs',
      );
      final client = ref.read(sharingClientProvider);
      // Parse catalog as SongUnit (not RemoteSongUnit —catalog comes from
      // the host's local library as SongUnit.toJson(), not RemoteSongUnit)
      final songs = catalog.songUnits.map(SongUnit.fromJson).toList();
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

  /// Mirror the host's cast session into the room state so guests can show
  /// "host is casting". Phase/playerState stay opaque strings (wire values);
  /// guests only display them.
  void _handleCastStatusSync(CastStatusSync sync) {
    state = RoomState(
      version: state.version + 1,
      remoteCurrentSongId: state.remoteCurrentSongId,
      remotePositionMs: state.remotePositionMs,
      remoteDurationMs: state.remoteDurationMs,
      remoteIsPlaying: state.remoteIsPlaying,
      remoteQueueIndex: state.remoteQueueIndex,
      hostCastActive: sync.active,
      hostCastDeviceName: sync.deviceName,
      hostCastPhase: sync.phase,
      hostCastPositionMs: sync.positionMs,
      hostCastDurationMs: sync.durationMs,
      hostCastIsPlaying: sync.isPlaying,
    );
  }

  Future<void> _handleRoomSettingsBroadcast(
    RoomSettingsBroadcast broadcast,
  ) async {
    final RoomSettings settings;
    try {
      settings = RoomSettingsJson.fromJson(broadcast.settingsJson);
    } catch (_) {
      return;
    }
    final current = activeRoomState.room;
    // Best-effort native mirror (non-UI consumers such as the playback
    // clock). A stale native lib (FRB struct layout mismatch silently drops
    // trailing fields such as volume/muted) makes this roundtrip lossy, so
    // the direct Dart cache write below is the authoritative mirror.
    try {
      await updateActiveRoom(
        room: Room(
          id: current.id,
          name: current.name,
          isShared: current.isShared,
          settings: settings,
          port: current.port,
        ),
      );
      await _service.refreshActiveRoomCache();
    } catch (_) {}
    // Direct UI mirror — last write wins. The guest UI must reflect the
    // parsed payload even if the native roundtrip above failed or dropped
    // fields, otherwise the volume/mute bar (and any future setting) goes
    // stale on the guest.
    final c = activeRoomState;
    updateCachedActiveRoomState(
      ActiveRoomState(
        room: Room(
          id: c.room.id,
          name: c.room.name,
          isShared: c.room.isShared,
          settings: settings,
          port: c.room.port,
        ),
        role: c.role,
        remoteHostName: c.remoteHostName,
        remoteServerUrl: c.remoteServerUrl,
        participants: c.participants,
        connectionState: c.connectionState,
      ),
    );
    // Notify non-Riverpod subscribers (cast session) AFTER the mirror is
    // fresh so their settings reads are current.
    _roomSettingsChanged.add(null);
    if (isGuest) {
      unawaited(_applySettingsToLocalVMs(settings));
    }
    state = state.bump();
  }

  /// Handle settings change from participant (host only).
  ///
  /// The Rust server's settings handler already ran `update_room_settings_json`;
  /// its serde parse is all-or-nothing, so a payload whose schema doesn't
  /// match the compiled native lib is silently dropped. Re-apply here through
  /// the typed FRB path (`updateMyRoomSettings`, no serde) so the host's store,
  /// active-room state, engine prefs, playing song, and cast signature all
  /// reflect the participant's change regardless of the compiled lib.
  void _handleSettingsChange(SettingsChange change) {
    if (!isHosting) return;
    try {
      final newSettings = RoomSettingsJson.fromJson(change.settingsJson);
      unawaited(_applyParticipantSettings(newSettings));
    } catch (_) {}
  }

  /// Host-side application of a participant's settings change.
  Future<void> _applyParticipantSettings(RoomSettings newSettings) async {
    try {
      await _service.updateMyRoomSettings(newSettings);
      await _syncActiveRoomFromRust();
      state = state.bump();
      // Push the (Dart-side, always-correct casing) settings to guests; the
      // Rust-side broadcast from the settings handler may carry values the
      // compiled lib cannot serialize properly.
      _broadcastRoomSettings();
      // Mirror playback preferences into the local engine (the engine
      // learns them at startup otherwise).
      _syncEnginePlaybackSettings(newSettings);
      // A participant's source selection must reach the playing song.
      await _applySourceSelectionFromSettings(newSettings);
      // Notify subscribers (cast recast, settings VM) with fresh state.
      if (_roomSettingsChanged.hasListener) {
        _roomSettingsChanged.add(null);
      }
    } catch (_) {}
  }

  /// Apply a settings payload's source selection to the current song.
  /// Guests mirror host broadcasts; the host applies participant changes.
  Future<void> _applySourceSelectionFromSettings(RoomSettings settings) async {
    if (settings.sourceSelection.isEmpty) return;
    try {
      final playerVM = ref.read(playerViewModelProvider.notifier);
      final song = playerVM.currentSongUnit;
      if (song == null) return;
      // No-op when the selection is unchanged: re-publishing the unit
      // (mirrorOnly) churns its identity and makes thumbnail/artwork
      // widgets reload on every unrelated broadcast (e.g. volume-only).
      final prefs = song.preferences;
      final sel = settings.sourceSelection;
      if (prefs.preferredAudioSourceId == sel['audio'] &&
          prefs.preferredAccompanimentSourceId == sel['accompaniment'] &&
          prefs.preferredHoverSourceId == sel['hover'] &&
          prefs.preferredDisplaySourceId == sel['display']) {
        return;
      }
      await playerVM.updateSourceSelection(
        audioSourceId: sel['audio'],
        accompanimentSourceId: sel['accompaniment'],
        hoverSourceId: sel['hover'],
        displaySourceId: sel['display'],
        // Host: persist local prefs (local song = real DB row) and drive
        // the engine (real playback). Guest: the current unit is a host
        // mirror — mirror the selection into state only; engine switches
        // would reset the mirrored playback (blink).
        persist: !isGuest,
        mirrorOnly: isGuest,
      );
    } catch (_) {}
  }

  /// Apply synced room settings to local player/tag/settings VMs.
  ///
  /// NOTE: this runs on the guest only. It must NOT call
  /// `settingsVM.setLyricsMode`/`setDisplayMode` — those route back through
  /// `updateRoomSettings`, which forwards a `settings_change` to the host
  /// (echo loop: host applies → broadcast → apply → forward…). The settings
  /// VM's lyric/display getters already delegate to the room mirror
  /// (`effectiveSettings`), which `_handleRoomSettingsBroadcast` refreshes
  /// before calling this.
  Future<void> _applySettingsToLocalVMs(RoomSettings settings) async {
    try {
      final playerVM = ref.read(playerViewModelProvider.notifier);
      final tagVM = ref.read(tagViewModelProvider.notifier);

      // Display mode is intentionally NOT mirrored into the guest engine:
      // `PlayerEngine.setDisplayMode` reloads/drops the display source and
      // emits engine state, which `_onPlaybackStateChanged` applies over the
      // mirrored state — the guest UI would snap back to the pre-join local
      // song (lost thumbnail/artwork) on every settings broadcast. The
      // guest's display-mode UI reads the room mirror (`effectiveSettings`)
      // instead; engine-side filtering matters only on the host.

      // Audio mode — this method only ever runs on the guest (called from
      // `_handleRoomSettingsBroadcast` under `if (isGuest)`): mirror the
      // mode into state without engine/media ops (an engine switch would
      // restart the mirrored session and reset position/playing — blink).
      final targetMode = AudioMode.values.asNameMap()[settings.audioMode];
      if (targetMode != null) {
        playerVM.setMirroredAudioMode(targetMode);
      }

      // Playback mode
      final mode = PlaybackMode.values.asNameMap()[settings.playbackMode];
      if (mode != null) tagVM.setPlaybackMode(mode);

      // Source selection —apply to current song's preferences
      await _applySourceSelectionFromSettings(settings);
    } catch (_) {}
  }

  void _handleQueueSync(QueueSync sync) {
    final sharedQM = ref.read(sharedQueueManagerProvider);
    // Host queue list (for the guest's queue-management dialog).
    if (sync.queues.isNotEmpty) {
      remoteQueueList = sync.queues;
    }
    // Mirror the host's remove-after-play setting (guests display the
    // toggle from tagVM state, which the wire never updated before).
    final removeAfterPlay = sync.removeAfterPlay;
    if (removeAfterPlay != null) {
      ref.read(tagViewModelProvider.notifier)
          .setMirroredRemoveAfterPlay(removeAfterPlay);
    }
    final syncIds = sync.entries
        .map((e) => e['songUnitId'] as String? ?? '')
        .join(',');
    final currentIds = sharedQM.state.value.entries
        .map((e) => e.songUnitId)
        .join(',');
    if (currentIds == syncIds) return;

    // Queue actually changed —update sharedQM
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

      if (entries.isEmpty) {
        // The host queue is empty: mirror the empty queue to the display
        // (e.g. after a remote clear).
        final savedIndex = tagVM.currentIndex;
        tagVM.setGuestQueue(
          queueSongs: const [],
          displayItems: const [],
          currentIndex: savedIndex >= 0 ? 0 : savedIndex,
        );
        return;
      }
      if (songs.isEmpty) return; // catalog not loaded yet — retry on catalog arrival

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

  Future<void> _handlePlaybackSync(PlaybackSync sync) async {
    final songId = sync.songUnitId.isNotEmpty ? sync.songUnitId : null;
    final prevSongId = state.remoteCurrentSongId;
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
        // Stale-echo guard for the guest's optimistic seek: a sync carrying
        // an older position for the SAME song (sent before the host applied
        // the seek) must not snap the thumb back. Keep predicting from the
        // optimistic basis until a sync catches up to the target.
        final pending = _pendingSeekTargetMs;
        final staleEcho =
            pending != null &&
            songId == prevSongId &&
            sync.positionMs < pending - 800;
        if (staleEcho) {
          debugPrint(
            '[RoomVM] ignoring stale seek echo: pos=${sync.positionMs}ms pending=$pending',
          );
          return;
        }
        if (pending != null) {
          _clearPendingSeek();
        }
        // Rust playback clock: update the prediction basis from this sync,
        // then display the drift-corrected position (snap on big changes,
        // ease otherwise). Between syncs the 1s guest clock timer advances
        // the position locally — no polling of the host.
        final now = DateTime.now().millisecondsSinceEpoch;
        final syncJson = jsonEncode(sync.toJson());
        await playbackClockUpdate(syncJson: syncJson, receivedAtMs: now);
        final corrected = await playbackClockCorrectedPositionMs(
          syncJson: syncJson,
          nowMs: now,
          truthArrivedAtMs: now,
        );
        playerVM.setRemotePlaybackState(
          songUnit: song,
          position: Duration(milliseconds: corrected),
          duration: Duration(milliseconds: sync.durationMs),
          isPlaying: sync.isPlaying,
        );
        _startGuestClockTimer();
      } catch (_) {}
    }
  }

  // --- Guest playback clock (local prediction, no network) ---------------

  void _startGuestClockTimer() {
    if (_guestClockTimer != null) return;
    _guestClockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      _tickGuestClock();
    });
  }

  void _stopGuestClockTimer() {
    _guestClockTimer?.cancel();
    _guestClockTimer = null;
  }

  void _tickGuestClock() {
    if (!isGuest) {
      _stopGuestClockTimer();
      return;
    }
    try {
      final playerVM = ref.read(playerViewModelProvider.notifier);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      Future.wait([playbackClockSongUnitId(), playbackClockIsPlaying()]).then((
        values,
      ) async {
        final songId = values[0] as String;
        if (songId.isEmpty) return;
        final isPlaying = values[1] as bool;
        if (!isPlaying) return;
        final song = tagVM.getRemoteSongUnit(songId);
        if (song == null) return;
        final now = DateTime.now().millisecondsSinceEpoch;
        final predicted = await playbackClockPredictPositionMs(nowMs: now);
        playerVM.setRemotePlaybackState(
          songUnit: song,
          position: Duration(milliseconds: predicted),
          duration: playerVM.duration,
          isPlaying: true,
        );
      });
    } catch (_) {}
  }

  /// Push current playback state to the server (store + broadcast to guests).
  /// Called on playback events and the 10s truth tick.
  ///
  /// Cast status is NOT mirrored here: CastViewModel owns the cast status
  /// stream and broadcasts it itself (reading it back from the room layer
  /// would create a Riverpod circular dependency, since CastViewModel
  /// listens to the room state).
  void _pushPlaybackToServer() {
    try {
      final server = ref.read(sharingServerProvider);
      if (!server.isRunning) return;
      final playerVM = ref.read(playerViewModelProvider.notifier);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final currentSong = tagVM.currentSongUnit;
      final timestamp = DateTime.now().toUtc().toIso8601String();
      Future.microtask(() async {
        await server.updatePlaybackJson(
          jsonEncode({
            'type': 'playback_sync',
            'songUnitId': currentSong?.id ?? '',
            'positionMs': playerVM.position.inMilliseconds,
            'durationMs': playerVM.duration.inMilliseconds,
            'isPlaying': playerVM.isPlaying,
            'queueIndex': tagVM.currentIndex,
            'timestamp': timestamp,
          }),
        );
      });
    } catch (_) {}
  }

  /// Event hook: push queue+catalog (store + broadcast) when the host's
  /// queue or current song changes. The signature check keeps the full
  /// catalog from being re-pushed on unrelated tag VM updates (e.g. the
  /// 1s playback-position bookkeeping).
  void _maybePushQueueToServer() {
    if (!isHosting) return;
    try {
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final queueSig = tagVM.queue.map((s) => s.id).join(',');
      final currentId = tagVM.currentSongUnit?.id ?? '';
      final removeAfterPlay = tagVM.removeAfterPlay;
      final sig = '$queueSig|$currentId|$removeAfterPlay';
      if (sig == _lastQueueCatalogSignature) return;
      _lastQueueCatalogSignature = sig;
      _syncQueueToServer();
    } catch (_) {}
  }

  /// Event hook: push playback on play/pause toggles, song changes, and
  /// seek jumps (> 1.5s). Smooth position advance is predicted locally by
  /// guests via the Rust playback clock.
  void _maybePushPlayback(PlayerState? prev, PlayerState next) {
    if (!isHosting) return;
    try {
      final prevState = prev?.currentState;
      final nextState = next.currentState;
      final jumpMs =
          (nextState.position - (prevState?.position ?? nextState.position))
              .inMilliseconds
              .abs();
      final stateChanged = prevState?.isPlaying != nextState.isPlaying;
      final songChanged =
          prevState?.currentUnit?.id != nextState.currentUnit?.id;
      if (stateChanged || songChanged || jumpMs > 1500) {
        _pushPlaybackToServer();
      }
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

  // --- Capability facade ------------------------------------------------
  // The rest of the app asks "may I act" (effective capabilities) and
  // "where does the action land" (routing ops below), never "am I in a
  // remote room". Hosts/local devices always may; guests inherit the
  // host's grant (`myPermissions` stays available for the room UI).

  /// Whether this device's engine is the playback surface and playback
  /// commands land locally (host/local: true, guest: false).
  bool get canPlayLocally => !isGuest;

  /// Whether this device is displaying the host's catalog (guest view).
  bool get isViewingRemoteCatalog => isGuest;

  bool get canAddToQueue => !isGuest || myPermissions.canAddToQueue;
  bool get canViewLibrary => !isGuest || myPermissions.canViewLibrary;
  bool get canViewPlaylists => !isGuest || myPermissions.canViewPlaylists;
  bool get canControlPlayback => !isGuest || myPermissions.canControlPlayback;
  bool get canSkip => !isGuest || myPermissions.canSkip;
  bool get canSeek => !isGuest || myPermissions.canSeek;
  bool get canRemoveFromQueue => !isGuest || myPermissions.canRemoveFromQueue;
  bool get canRearrangeQueue => !isGuest || myPermissions.canRearrangeQueue;
  bool get canShuffleQueue => !isGuest || myPermissions.canShuffleQueue;
  bool get canUseRemoveAfterPlay =>
      !isGuest || myPermissions.canUseRemoveAfterPlay;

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

  /// Rename the user's own room (host only). Guests never rename the
  /// remote room — the name is owned by the host's room store.
  Future<void> updateRoomName(String name) async {
    if (isGuest) return;
    await _service.updateMyRoomName(name);
    await _syncActiveRoomFromRust();
    state = state.bump();
  }

  // --- Sharing ---

  Future<void> startSharing({int port = 18520}) async {
    await _service.startSharing(port: port);
    state = state.bump();
    await _syncQueueToServer();
    // Server-side permission enforcement starts with the current defaults
    // (and any per-device overrides from a previous session).
    _pushPermissionsToServer();
    // A code persisted from a previous session may have been restored.
    await refreshAccessCodeSet();
    _startTruthTick();
  }

  /// Push the host's permission map to the Rust server for enforcement:
  /// `{"default": {...}, "overrides": {"<deviceId>": {...}}}`.
  void _pushPermissionsToServer() {
    try {
      final server = ref.read(sharingServerProvider);
      if (!server.isRunning) return;
      final roomState = activeRoomState;
      final overrides = <String, Map<String, dynamic>>{};
      for (final p in roomState.participants) {
        if (p.role == RoomRole.participant) {
          overrides[p.deviceId] = {
            'canAddToQueue': p.permissions.canAddToQueue,
            'canViewLibrary': p.permissions.canViewLibrary,
            'canViewPlaylists': p.permissions.canViewPlaylists,
            'canControlPlayback': p.permissions.canControlPlayback,
            'canSkip': p.permissions.canSkip,
            'canSeek': p.permissions.canSeek,
            'canRemoveFromQueue': p.permissions.canRemoveFromQueue,
            'canRearrangeQueue': p.permissions.canRearrangeQueue,
            'canShuffleQueue': p.permissions.canShuffleQueue,
            'canUseRemoveAfterPlay': p.permissions.canUseRemoveAfterPlay,
          };
        }
      }
      final defaultPerms =
          roomState.room.settings.defaultParticipantPermissions;
      final json = jsonEncode({
        'default': {
          'canAddToQueue': defaultPerms.canAddToQueue,
          'canViewLibrary': defaultPerms.canViewLibrary,
          'canViewPlaylists': defaultPerms.canViewPlaylists,
          'canControlPlayback': defaultPerms.canControlPlayback,
          'canSkip': defaultPerms.canSkip,
          'canSeek': defaultPerms.canSeek,
          'canRemoveFromQueue': defaultPerms.canRemoveFromQueue,
          'canRearrangeQueue': defaultPerms.canRearrangeQueue,
          'canShuffleQueue': defaultPerms.canShuffleQueue,
          'canUseRemoveAfterPlay': defaultPerms.canUseRemoveAfterPlay,
        },
        'overrides': overrides,
      });
      updateServerPermissions(permissionsJson: json);
    } catch (_) {}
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

      // Push the host's queue list so guests can list and switch queues.
      var queueList = <Map<String, dynamic>>[];
      try {
        final allQueues = await tagVM.allQueues;
        queueList = allQueues
            .map(
              (q) => {
                'id': q.id,
                'name': q.name,
                'itemCount': q.itemCount,
                'isActive': q.id == tagVM.activeQueueId,
              },
            )
            .toList();
      } catch (_) {}

      await server.updateQueueJson(
        jsonEncode({
          'type': 'queue_sync',
          'queueId': tagVM.activeQueueId,
          'entries': entries,
          'queueList': queueList,
          'removeAfterPlay': tagVM.removeAfterPlay,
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

  // --- Host sync cadence (host -> guests) --------------------------------
  // Event-driven pushes (queue mutation, playback events) carry the state;
  // the 10s truth tick bounds clock drift. Lives in the room layer so the
  // pipeline runs and can be tested without a widget tree.

  void _startTruthTick() {
    _stopTruthTick();
    _truthTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      try {
        final server = ref.read(sharingServerProvider);
        if (!server.isRunning) return;
        _pushPlaybackToServer();
      } catch (_) {}
    });
  }

  void _stopTruthTick() {
    _truthTimer?.cancel();
    _truthTimer = null;
  }

  Future<void> stopSharing() async {
    _stopTruthTick();
    await _service.stopSharing();
    state = state.bump();
  }

  // --- Join/Leave ---

  Future<void> joinRoom(String serverUrl, {String? accessCode}) async {
    _stopTruthTick();
    _stopGuestClockTimer();
    await _service.joinRoom(serverUrl, accessCode: accessCode);
    // Clear local queue so the guest starts fresh —
    // the host will send QueueSync with the real queue.
    try {
      final tagVM = ref.read(tagViewModelProvider.notifier);
      tagVM.setGuestQueue(queueSongs: [], displayItems: [], currentIndex: 0);
    } catch (_) {}
    // Activate the shared state: explicitly pull the current catalog,
    // queue, and playback (the server answers from its stored snapshots —
    // playback answers with an explicit empty sync when the host has never
    // pushed, so the guest never waits for the first host mutation).
    try {
      final client = ref.read(sharingClientProvider);
      await client.send(const CatalogRequest());
      await client.send(const QueueRequest());
      await client.send(const PlaybackRequest());
    } catch (_) {}
    state = state.bump();
  }

  Future<void> leaveRoom() async {
    _stopGuestClockTimer();
    playbackClockClear();
    await _service.leaveRoom();
    state = state.bump();
  }

  // --- Discovery ---

  ValueNotifier<List<DiscoveredRoom>> get nearbyRooms => _service.nearbyRooms;

  Future<void> startDiscovering() => _service.startDiscovering();
  Future<void> stopDiscovering() => _service.stopDiscovering();
  Future<void> scanSubnetFallback({required int port}) =>
      _service.scanSubnetFallback(port: port);

  // --- Room access code (credential, salted-hashed in Rust) ---

  /// Reactive "is an access code set" flag for host settings UI. Kept in
  /// sync with the Rust state; the Rust server state is authoritative.
  final ValueNotifier<bool> accessCodeSet = ValueNotifier(false);

  /// Refresh [accessCodeSet] from the Rust server state (e.g. after a
  /// restart restored a persisted code).
  Future<void> refreshAccessCodeSet() async {
    try {
      accessCodeSet.value = await hasRoomAccessCode();
    } catch (_) {}
  }

  Future<void> setAccessCode(String code) async {
    await setRoomAccessCode(code: code);
    accessCodeSet.value = code.isNotEmpty;
  }

  Future<void> clearAccessCode() async {
    await clearRoomAccessCode();
    accessCodeSet.value = false;
  }

  Future<bool> hasAccessCode() => hasRoomAccessCode();

  // --- Participant management ---

  Future<void> updateParticipantPermissions(
    String deviceId,
    ParticipantPermissions permissions,
  ) async {
    await _service.updateParticipantPermissions(deviceId, permissions);
    _pushPermissionsToServer();
    state = state.bump();
  }

  Future<void> setPlaybackDeviceRouting(PlaybackDeviceRouting routing) async {
    await _service.updatePlaybackDeviceRouting(routing);
    await _syncActiveRoomFromRust();
    state = state.bump();
  }

  /// Set the shared room volume (0..1). Role-aware: the host applies it to
  /// the local engine and persists+broadcasts; the guest forwards it to the
  /// host, which broadcasts it back (mirroring into this device's UI).
  Future<void> setVolume(double volume) =>
      updateRoomSettings(
        effectiveSettings.copyWith(volume: volume, muted: volume <= 0),
      );

  /// Mute/unmute the shared room output. Unmuting restores the last
  /// non-zero volume (kept in the settings).
  Future<void> setMuted(bool muted) =>
      updateRoomSettings(effectiveSettings.copyWith(muted: muted));

  // --- Effective settings helpers (delegated to RoomSettingsMixin) ---

  @override
  Future<void> updateRoomSettings(RoomSettings settings) async {
    if (isGuest) {
      // Guests never write the local Rust room store: it belongs to the
      // guest's OWN room, and writing it both clobbers the active-room
      // mirror (the host's broadcast state) and corrupts the persisted
      // room.json. Forward the change to the host instead; the host
      // applies + broadcasts `room_settings`, which refreshes this
      // guest's mirror.
      try {
        await ref
            .read(sharingClientProvider)
            .send(SettingsChange(settingsJson: settings.toJson()));
      } catch (_) {}
      return;
    }
    await _service.updateMyRoomSettings(settings);
    await _syncActiveRoomFromRust();
    // Keep server-side enforcement (and the roster pushed to guests) in
    // sync with the room's current default participant permissions.
    _pushPermissionsToServer();
    // Notify non-Riverpod subscribers (cast session) AFTER the Rust cache
    // is refreshed so their settings reads are current.
    _roomSettingsChanged.add(null);
    state = state.bump();
    _broadcastRoomSettings();
    // Keep the local engine in sync: playback preferences reach the engine
    // only at app startup (main.dart). Without this, an in-session change
    // (e.g. display mode toggled to "disabled" then back) leaves the engine
    // filtering display sources with a stale mode and the UI stuck on
    // "No display source".
    _syncEnginePlaybackSettings(settings);
    // Keep the Rust gate's default permissions in sync with host edits.
    _pushPermissionsToServer();
  }

  /// Mirror the room's playback preferences into the local player engine so
  /// songs honor the latest settings, not just the ones seen at startup.
  void _syncEnginePlaybackSettings(RoomSettings settings) {
    try {
      final playerVM = ref.read(playerViewModelProvider.notifier);
      playerVM.setPreferredAudioMode(
        settings.audioMode == 'accompaniment'
            ? AudioMode.accompaniment
            : AudioMode.original,
      );
      // The room settings carry the Rust-side DisplayMode enum; the engine
      // takes the Dart model enum (same values).
      playerVM.setDisplayMode(
        app_display.DisplayMode.values.byName(settings.displayMode.name),
      );
      // Shared room volume/mute: the host engine is the authoritative output.
      playerVM.setVolume(settings.volume);
      playerVM.setMuted(settings.muted);
    } catch (_) {}
  }

  // --- Playback routing facade ------------------------------------------
  // Widgets call these unconditionally; the room decides host-local vs
  // guest-remote routing internally.

  /// Route one playback command: host/local drives the local engine (with
  /// queue navigation for next/previous); guests send a `PlaybackAction`
  /// to the host.
  Future<void> sendPlaybackAction(PlaybackActionType action) async {
    try {
      if (isGuest) {
        await ref
            .read(sharingClientProvider)
            .send(PlaybackAction(action: action));
        return;
      }
      final playerVM = ref.read(playerViewModelProvider.notifier);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      switch (action) {
        case PlaybackActionType.play:
        case PlaybackActionType.pause:
          if (playerVM.isPlaying) {
            playerVM.pause();
          } else {
            playerVM.resume();
          }
        case PlaybackActionType.next:
          await tagVM.next();
          final nextSong = tagVM.currentSongUnit;
          if (nextSong != null) await playerVM.play(nextSong);
        case PlaybackActionType.previous:
          await tagVM.previous();
          final prevSong = tagVM.currentSongUnit;
          if (prevSong != null) await playerVM.play(prevSong);
        default:
          break;
      }
    } catch (_) {}
  }

  /// Play the queue entry at [flatIndex]: host/local switches the queue and
  /// plays it; guests ask the host to play it.
  Future<void> playQueueEntry(int flatIndex, SongUnit song) async {
    try {
      if (isGuest) {
        await ref
            .read(sharingClientProvider)
            .send(
              PlaybackAction(
                action: PlaybackActionType.play,
                songUnitId: song.id,
                queueIndex: flatIndex,
              ),
            );
        return;
      }
      final tagVM = ref.read(tagViewModelProvider.notifier);
      await tagVM.jumpTo(flatIndex);
      await ref.read(playerViewModelProvider.notifier).play(song);
    } catch (_) {}
  }

  /// Remove a queue entry. When the removed entry was playing, the host
  /// plays the next one; guests ask the host to remove it.
  Future<void> removeQueueEntry(int flatIndex) async {
    try {
      if (isGuest) {
        await removeFromRemoteQueue(flatIndex);
        return;
      }
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final wasPlaying = await tagVM.removeFromQueue(flatIndex);
      if (wasPlaying) {
        final playerVM = ref.read(playerViewModelProvider.notifier);
        await playerVM.stop();
        final next = tagVM.currentSongUnit;
        if (next != null) await playerVM.play(next);
      }
    } catch (_) {}
  }

  /// Reorder queue entries: host/local reorders its queue (and broadcasts),
  /// guests send the target order to the host.
  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    try {
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final orderedIds = tagVM.queueSongUnits.map((s) => s.id).toList();
      if (oldIndex < 0 || oldIndex >= orderedIds.length) return;
      final item = orderedIds.removeAt(oldIndex);
      orderedIds.insert(newIndex, item);
      if (isGuest) {
        await reorderRemoteQueue(orderedIds);
        return;
      }
      tagVM.reorderQueueByIds(orderedIds);
    } catch (_) {}
  }

  /// Seek the playback surface: host/local seeks the local engine; guests
  /// ask the host to seek.
  Future<void> seekTo(Duration position) async {
    try {
      if (isGuest) {
        await ref
            .read(sharingClientProvider)
            .send(
              PlaybackAction(
                action: PlaybackActionType.seek,
                positionMs: position.inMilliseconds,
              ),
            );
        await _optimisticSeek(position);
        return;
      }
      ref.read(playerViewModelProvider.notifier).seekTo(position);
    } catch (_) {}
  }

  /// Guest-side optimistic seek: mirror the target position immediately and
  /// rebase the playback clock, so the thumb does not blink back to the old
  /// position while the host processes the seek and syncs back.
  Future<void> _optimisticSeek(Duration position) async {
    try {
      final playerVM = ref.read(playerViewModelProvider.notifier);
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final songId = await playbackClockSongUnitId();
      if (songId.isEmpty) return;
      final isPlaying = await playbackClockIsPlaying();
      final song = tagVM.getRemoteSongUnit(songId);
      if (song == null) return;
      final now = DateTime.now().millisecondsSinceEpoch;
      final sync = PlaybackSync(
        songUnitId: songId,
        positionMs: position.inMilliseconds,
        durationMs: playerVM.duration.inMilliseconds,
        isPlaying: isPlaying,
        queueIndex: state.remoteQueueIndex,
        timestamp: DateTime.now().toUtc().toIso8601String(),
      );
      await playbackClockUpdate(
        syncJson: jsonEncode(sync.toJson()),
        receivedAtMs: now,
      );
      playerVM.setRemotePlaybackState(
        songUnit: song,
        position: position,
        duration: playerVM.duration,
        isPlaying: isPlaying,
      );
      _pendingSeekTargetMs = position.inMilliseconds;
      _pendingSeekTimeout?.cancel();
      _pendingSeekTimeout = Timer(
        const Duration(seconds: 5),
        _clearPendingSeek,
      );
    } catch (_) {}
  }

  void _clearPendingSeek() {
    _pendingSeekTargetMs = null;
    _pendingSeekTimeout?.cancel();
    _pendingSeekTimeout = null;
  }

  /// Commit a settings update from the UI: hosts persist and broadcast,
  /// guests forward the change to the host.
  Future<void> syncSettings(RoomSettings settings) async {
    await updateRoomSettings(settings);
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
