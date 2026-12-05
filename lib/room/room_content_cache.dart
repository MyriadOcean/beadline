import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/providers.dart';
import '../models/remote_song_unit.dart';
import '../player/player_view_model.dart';
import '../src/rust/api/sharing_api.dart';
import '../tags/tag_view_model.dart';
import 'room_content.dart';
import 'room_extensions.dart';
import 'room_state.dart';

/// Read-only Dart projection of Rust's authoritative room content.
///
/// Rust owns building/merging the content; this notifier only refreshes the
/// parsed snapshot on revision notifications and keeps the transport-layer
/// `remoteCatalog` mirror (still used for song resolution) in sync.
class RoomContentNotifier extends Notifier<RoomContent> {
  StreamSubscription<BigInt>? _revisionSub;
  bool _refreshing = false;
  bool _refreshQueued = false;
  Set<String> _knownProviderIds = {};

  @override
  RoomContent build() {
    _revisionSub?.cancel();
    _revisionSub = watchRoomContentRevision().listen((_) {
      _scheduleRefresh();
    });
    // Defer the first fetch as well: the FRB revision stream can emit
    // synchronously during build, and setting state/reading providers inside
    // the build lifecycle is rejected by Riverpod.
    _scheduleRefresh();
    ref.onDispose(() => _revisionSub?.cancel());
    return RoomContent.empty;
  }

  void _scheduleRefresh() {
    Future.microtask(() => unawaited(refresh()));
  }

  Future<void> refresh() async {
    if (_refreshing) {
      // Do not lose a revision that lands mid-refresh.
      _refreshQueued = true;
      return;
    }
    _refreshing = true;
    try {
      final json = await getRoomContentJson(
        preferClient: activeRoomState.isGuest,
      );
      if (json.isEmpty) return;
      final decoded = jsonDecode(json);
      if (decoded is! Map<String, dynamic>) return;
      final content = RoomContent.fromJson(decoded);
      state = content;
      _syncClientCatalog(content);
      _reconcileRemovedProviders(content);
    } catch (_) {
      // A malformed/partial snapshot must not break the UI; the next revision
      // will retry.
    } finally {
      _refreshing = false;
      if (_refreshQueued) {
        _refreshQueued = false;
        _scheduleRefresh();
      }
    }
  }

  /// Apply a `room_content` frame received directly from the host.
  ///
  /// Rust caches the same snapshot and publishes a revision, but the join
  /// handshake can deliver the frame before this notifier's async refresh
  /// completes (or the revision can be published before the stream is
  /// armed). Applying the wire snapshot immediately keeps `remoteCatalog` —
  /// and therefore guest queue song resolution — correct from the first frame.
  void applyRemoteContent(RoomContent content) {
    state = content;
    _syncClientCatalog(content);
  }

  void _reconcileRemovedProviders(RoomContent content) {
    final providerIds = content.providers.map((p) => p.deviceId).toSet();
    final removed = _knownProviderIds.difference(providerIds);
    final hadProviders = _knownProviderIds.isNotEmpty;
    _knownProviderIds = providerIds;
    if (hadProviders && removed.isNotEmpty && activeRoomState.isHosting) {
      unawaited(_reconcileQueues());
    }
  }

  Future<void> _reconcileQueues() async {
    try {
      final tagVM = ref.read(tagViewModelProvider.notifier);
      final currentSongId = tagVM.currentSongUnit?.id;
      final result = await reconcileRoomQueues(currentSongId: currentSongId);
      if (result.removed == 0) return;
      await tagVM.loadTagsSilent();
      await tagVM.loadCurrentQueueSongs();
      if (result.currentSongRemoved) {
        final playerVM = ref.read(playerViewModelProvider.notifier);
        final nextSongId = result.nextSongId;
        final nextIndex = nextSongId == null
            ? -1
            : tagVM.queueSongUnits.indexWhere((song) => song.id == nextSongId);
        if (nextIndex >= 0) {
          await tagVM.jumpTo(nextIndex);
          final next = tagVM.currentSongUnit;
          if (next != null) {
            await playerVM.play(next);
          } else {
            await playerVM.stop();
          }
        } else {
          await playerVM.stop();
        }
      }
    } catch (_) {}
  }

  /// Keep the legacy `RemoteSongUnit` mirror populated for the player/queue
  /// resolution paths while they still read it.
  void _syncClientCatalog(RoomContent content) {
    try {
      final client = ref.read(sharingClientProvider);
      final hostUrl = activeRoomState.remoteServerUrl ?? '';
      client.remoteCatalog.value = content.songs.map((song) {
        final provider = content.providerForSong(song.id);
        return RemoteSongUnit(
          id: song.id,
          metadata: song.metadata,
          sources: song.sources,
          originUserId: '',
          originServerUrl: provider?.serverUrl ?? hostUrl,
          preferences: song.preferences,
          tagIds: song.tagIds,
        );
      }).toList();
    } catch (_) {}
  }
}

final roomContentProvider = NotifierProvider<RoomContentNotifier, RoomContent>(
  RoomContentNotifier.new,
);
