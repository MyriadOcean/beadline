import 'dart:convert';

import 'package:beadline/app/providers.dart';
import 'package:beadline/main.dart' as app;
import 'package:beadline/models/metadata.dart';
import 'package:beadline/models/playback_preferences.dart';
import 'package:beadline/models/sharing_protocol.dart';
import 'package:beadline/models/song_unit.dart';
import 'package:beadline/models/source_collection.dart';
import 'package:beadline/player/cast_view_model.dart';
import 'package:beadline/player/player_view_model.dart';
import 'package:beadline/sharing/room_view_model.dart';
import 'package:beadline/src/rust/api/sharing_api.dart'
    show getRoomContentJson, updateServerPermissions;
import 'package:beadline/tags/tag_view_model.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

/// E2E: room sync between a host and a connected guest client on one device.
///
/// Uses the REAL pipeline: `initializeBeadline` boots the app exactly as
/// production (engine, Rust, storage, providers) and returns the provider
/// container; the host broadcast cadence lives in the room layer, so no
/// widget tree is needed. A guest `SharingClient` connects over loopback and
/// the host adds a song mid-session. Asserts that the guest receives:
///   - `ConnectionDenied(wrong_code)` when joining with a bad access code,
///   - `QueueSync` / `RoomContentMessage` / `PlaybackSync` pushed by host
///     mutations (event-driven, no polling),
///   - fresh `RoomContentMessage` / `QueueSync` answers to explicit guest pulls
///     (`RoomContentRequestMessage` / `QueueRequest`) from the server's stored
///     state,
///   - a `PlaybackSync` arriving ~10s after the last event (truth tick)
///     with no host activity in between,
///   - no access code plaintext leaking onto the wire.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  test('room sync: access code gate + queue/catalog/playback + truth tick', () async {
    // Boot the real app; the returned container drives everything below
    // without reaching into the widget tree.
    final container = await app.initializeBeadline([]);

    // 1) Regression (playback persistence across launches): engine state
    // events arrive at boot BEFORE the post-frame song restore runs (the
    // volume restore in PlayerNotifier.build() emits an engine state with
    // no unit loaded). Auto-saves must never wipe the persisted state —
    // previously `_savePlaybackState` hit `clearPlaybackState()` on such
    // a null-unit event, and every launch started silent. The player
    // provider is BUILT FOR THE FIRST TIME here (exactly the app-boot
    // path) with a seeded "previous session" in storage — before the room
    // layer initializes, so nothing else reacts to the engine events.
    // Prove the seed survives the boot events, then that restore returns
    // the song.
    final song = SongUnit(
      id: 'e2e-queue-song-1',
      metadata: const Metadata(
        title: 'E2E Queue Song',
        artists: ['E2E'],
        album: 'E2E',
        duration: Duration(seconds: 30),
      ),
      sources: const SourceCollection(),
      tagIds: const [],
      preferences: PlaybackPreferences.defaults(),
    );
    final repo = container.read(libraryRepositoryProvider);
    await repo.addSongUnit(song);
    addTearDown(() async {
      try {
        await repo.deleteSongUnit(song.id);
      } catch (_) {}
    });

    final storage = container.read(playbackStateStorageProvider);
    await storage.savePlaybackState(
      currentSongId: song.id, // real, in-repo song
      currentPositionMs: 42000,
      isPlaying: true,
      audioMode: 'original',
      volume: 0.8,
      muted: false,
    );
    debugPrint('E2E: building player provider (simulated app boot)...');
    final bootPlayerVM = container.read(playerViewModelProvider.notifier);
    // Let the unawaited volume route apply (storage read + engine emit +
    // automatic throttled save).
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final afterBoot = await storage.getPlaybackState();
    expect(
      afterBoot['currentSongId'],
      song.id,
      reason: 'boot-time engine events must not clear the saved song',
    );
    expect(
      afterBoot['currentPositionMs'],
      42000,
      reason: 'boot-time engine events must not reset the saved position',
    );

    final restoredSongId = await bootPlayerVM.restorePlaybackState();
    expect(
      restoredSongId,
      song.id,
      reason: 'restore must load the song persisted by the last session',
    );
    // The engine state stream is a non-sync broadcast: the loadOnly state
    // lands on the loop shortly after loadOnly returns. Settle before
    // asserting the player state reflects the restored unit.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(
      bootPlayerVM.currentSongUnit?.id,
      song.id,
      reason: 'restored song must be loaded into the player',
    );
    debugPrint(
      'E2E: playback persistence regression passed '
      '(restored=${restoredSongId})',
    );

    final roomVM = container.read(roomViewModelProvider.notifier);
    try {
      await roomVM.initialize(defaultName: 'E2E Host');
    } catch (_) {}
    await roomVM.startSharing(port: 19876);
    final url = roomVM.beadlineUrl;
    debugPrint('E2E: server url = $url');
    expect(url, isNotNull, reason: 'startSharing must yield a beadline URL');
    // The advertised URL carries the bind address (0.0.0.0) which is not
    // connectable; target loopback for the in-process guest.
    final uri = Uri.parse(url!);
    final loopbackUrl = 'beadline://127.0.0.1:${uri.port}';
    debugPrint('E2E: guest loopback url = $loopbackUrl');

    // Secure the room with an access code (salted-hashed in Rust).
    const secret = 'e2e-secret-1';
    await roomVM.setAccessCode(secret);
    expect(
      await roomVM.hasAccessCode(),
      isTrue,
      reason: 'host must report the access code is set',
    );
    // The reactive flag drives the host settings UI (Set/Change/Clear tile).
    expect(
      roomVM.accessCodeSet.value,
      isTrue,
      reason: 'accessCodeSet notifier must turn true after setting a code',
    );
    // Never leak the test code into the host's persisted state.
    addTearDown(() async {
      await roomVM.clearAccessCode();
      try {
        await roomVM.stopSharing();
      } catch (_) {}
    });

    // Guest client: listen BEFORE connecting so no message is missed.
    final guest = container.read(sharingClientProvider);
    final received = <String>[];
    final sub = guest.messages.listen(
      (m) => received.add('${m.runtimeType}:${jsonEncode(m.toJson())}'),
    );
    addTearDown(() async {
      await sub.cancel();
      try {
        await guest.disconnect();
      } catch (_) {}
    });

    // 1) Wrong access code must be rejected with "wrong_code".
    var wrongCodeRejected = false;
    try {
      await guest.connect(loopbackUrl, accessCode: 'wrong-code');
    } catch (e) {
      wrongCodeRejected = '$e'.contains('wrong_code');
    }
    expect(
      wrongCodeRejected,
      isTrue,
      reason: 'wrong access code must be rejected with wrong_code',
    );

    // 2) Correct access code joins, and the join snapshot arrives.
    await guest.connect(loopbackUrl, accessCode: secret);
    debugPrint('E2E: guest connected, waiting for join snapshot...');
    await Future<void>.delayed(const Duration(seconds: 3));
    debugPrint('E2E: messages after join:\n${received.join('\n')}');

    // 2b) The guest must be able to pull playback right after joining —
    // the server answers immediately from its stored playback snapshot
    // (answering with an explicit empty sync when the host has never
    // pushed playback, e.g. a fresh idle host).
    final playbacksBeforePull = received
        .where((r) => r.startsWith('PlaybackSync:'))
        .length;
    await guest.send(const PlaybackRequest());
    await Future<void>.delayed(const Duration(seconds: 2));
    final playbacksAfterPull = received
        .where((r) => r.startsWith('PlaybackSync:'))
        .length;
    expect(
      playbacksAfterPull > playbacksBeforePull,
      isTrue,
      reason: 'a PlaybackRequest pull must be answered from stored state',
    );

    // Host adds a song to its queue mid-session. Persist it in the
    // library repository first so the catalog push can carry it (in
    // production songs come from the library already).
    final tagVM = container.read(tagViewModelProvider.notifier);
    // TagNotifier.build() starts loadActiveQueue() unawaited; on a fresh
    // install the persisted queue id may not be mirrored into the notifier
    // yet. Resolve it before the host-add path reads getActiveQueue().
    await tagVM.loadActiveQueue();
    final added = await tagVM.requestSongWithUnit(song);
    debugPrint(
      'E2E: host add result = $added, queue = ${tagVM.queue.length}, '
      'activeQueueId=${tagVM.activeQueueId}, error=${tagVM.error}',
    );

    // Event-driven pushes: queue mutation broadcasts queue + catalog +
    // playback to guests immediately (no polling cadence).
    await Future<void>.delayed(const Duration(seconds: 5));
    final all = received.join('\n');
    debugPrint('E2E: messages after host add:\n$all');

    final gotQueueSync = received.any(
      (r) => r.startsWith('QueueSync:') && r.contains('e2e-queue-song-1'),
    );
    final gotCatalog = received.any(
      (r) =>
          r.startsWith('RoomContentMessage:') && r.contains('e2e-queue-song-1'),
    );
    final gotPlaybackSync = received.any((r) => r.startsWith('PlaybackSync:'));

    expect(
      gotPlaybackSync,
      isTrue,
      reason: 'playback sync must reach the guest after the queue change',
    );
    expect(
      gotQueueSync,
      isTrue,
      reason: 'QueueSync with the added song must reach the guest',
    );
    expect(
      gotCatalog,
      isTrue,
      reason: 'catalog update must reach the guest so songs resolve',
    );

    // The access code is a credential: never in plaintext on the wire.
    expect(
      received.any((r) => r.contains(secret)),
      isFalse,
      reason: 'access code plaintext must never be transmitted',
    );

    // 3) Explicit guest pulls are answered from the server's stored state.
    final queueSyncsBefore = received
        .where((r) => r.startsWith('QueueSync:'))
        .length;
    final catalogBefore = received
        .where((r) => r.startsWith('RoomContentMessage:'))
        .length;
    await guest.send(const RoomContentRequestMessage());
    await guest.send(const QueueRequest());
    await Future<void>.delayed(const Duration(seconds: 2));
    final queueSyncsAfter = received
        .where((r) => r.startsWith('QueueSync:'))
        .length;
    final catalogAfter = received
        .where((r) => r.startsWith('RoomContentMessage:'))
        .length;
    expect(
      queueSyncsAfter > queueSyncsBefore,
      isTrue,
      reason: 'QueueRequest must be answered from stored state',
    );
    expect(
      catalogAfter > catalogBefore,
      isTrue,
      reason: 'RoomContentRequest must be answered from stored state',
    );

    // 4) 10s truth tick: a PlaybackSync must arrive ~10s after the last
    // event-driven push while the host is idle (bounds guest clock
    // drift). Timestamps come from the wire, so the assertion is
    // deterministic regardless of where the 10s grid lands.
    DateTime? lastSyncBeforeWait;
    for (final r in received.reversed) {
      if (r.startsWith('PlaybackSync:')) {
        final ts = _playbackTimestampOf(r);
        if (ts != null) {
          lastSyncBeforeWait = ts;
          break;
        }
      }
    }
    expect(
      lastSyncBeforeWait,
      isNotNull,
      reason: 'a PlaybackSync must have arrived before the idle window',
    );
    await Future<void>.delayed(const Duration(seconds: 11));
    DateTime? newestSyncInWindow;
    for (final r in received.reversed) {
      if (r.startsWith('PlaybackSync:')) {
        final ts = _playbackTimestampOf(r);
        if (ts != null) {
          newestSyncInWindow = ts;
          break;
        }
      }
    }
    final gap = newestSyncInWindow?.difference(lastSyncBeforeWait!).inSeconds;
    debugPrint('E2E: idle window gap between playback syncs = ${gap}s');
    expect(
      gap != null && gap >= 8,
      isTrue,
      reason: '10s truth tick must push playback without host mutations',
    );

    // 6) Regression (CircularDependencyError on queue click / play): the
    // real app builds the cast provider through the widget tree and
    // playback actions read it. In debug mode Riverpod's cycle detection
    // throws CircularDependencyError when a provider is read from a
    // provider that transitively depends on it (CastNotifier listens to
    // room settings via a plain Dart stream — not ref.listen — exactly to
    // keep that graph acyclic). Prove the user-facing playback paths
    // never trip it. Media may fail to load (empty sources) — only the
    // cycle error is a failure.
    final playerVM = container.read(playerViewModelProvider.notifier);
    debugPrint('E2E: building cast provider (widget-tree equivalent)...');
    final cast = container.read(castViewModelProvider);
    debugPrint('E2E: cast provider built: phase=${cast.phase}');
    Future<void> act(Future<void> Function() action) async {
      try {
        await action();
      } catch (e) {
        expect(
          '$e'.contains('CircularDependencyError'),
          isFalse,
          reason: 'playback action must not trip cycle detection: $e',
        );
      }
    }

    await act(() => playerVM.play(song));
    await act(() => playerVM.togglePlayPause());
    await act(playerVM.pause);
    await act(playerVM.resume);
    await act(() => playerVM.seekTo(const Duration(seconds: 3)));
    debugPrint(
      'E2E: playback actions exercised without CircularDependencyError '
      '(isPlaying=${playerVM.isPlaying}, error=${playerVM.error})',
    );

    // 7) Regression (join-time playback — guest sees nothing until the
    // host interacts): a guest connecting to a host that already has a
    // song loaded must receive the current playback state immediately in
    // the join snapshot, not after the next host mutation.
    final e2eIdx = tagVM.queueSongUnits.indexWhere((s) => s.id == song.id);
    if (e2eIdx >= 0) {
      await tagVM.jumpTo(e2eIdx);
    }
    await playerVM.play(song);
    await Future<void>.delayed(const Duration(seconds: 2));
    await guest.disconnect();
    received.clear();
    await guest.connect(loopbackUrl, accessCode: secret);
    await Future<void>.delayed(const Duration(seconds: 3));
    final joinSyncs = received
        .where((r) => r.startsWith('PlaybackSync:'))
        .toList();
    debugPrint(
      'E2E: playback syncs after fresh join:\n${joinSyncs.join('\n')}',
    );
    expect(
      joinSyncs.isNotEmpty,
      isTrue,
      reason:
          'a joining guest must receive playback state immediately '
          '(issue 1: nothing until the host plays again)',
    );
    expect(
      joinSyncs.any((r) => r.contains(song.id)),
      isTrue,
      reason: 'the join playback sync must identify the current song',
    );

    // 7b) Pulling playback after reconnecting must be answered from the
    // server's stored playback snapshot.
    final playbacksBeforePull2 = received
        .where((r) => r.startsWith('PlaybackSync:'))
        .length;
    await guest.send(const PlaybackRequest());
    await Future<void>.delayed(const Duration(seconds: 2));
    final playbacksAfterPull2 = received
        .where((r) => r.startsWith('PlaybackSync:'))
        .length;
    expect(
      playbacksAfterPull2 > playbacksBeforePull2,
      isTrue,
      reason:
          'a PlaybackRequest pull after rejoin must be answered '
          'from stored state',
    );

    // 8) Regression (guest play/pause/seek/next round trip — issue 2):
    // actions a guest sends must be forwarded by the server, applied by
    // the host, and the resulting playback state pushed back to the guest.
    int syncCount() =>
        received.where((r) => r.startsWith('PlaybackSync:')).length;

    // Partition probe: a DIRECT local seek must move the host player,
    // independently of the room pipeline.
    await playerVM.seekTo(const Duration(seconds: 5));
    // The engine publishes state on a broadcast stream; let the notifier
    // consume the event before reading its mirrored position.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    debugPrint(
      'E2E: direct local seek result: '
      'pos=${playerVM.position.inMilliseconds}ms',
    );
    expect(
      (playerVM.position - const Duration(seconds: 5)).abs() <
          const Duration(seconds: 2),
      isTrue,
      reason: 'local seek must move the host player position',
    );

    // 8a. seek to 00:05.
    final syncsBeforeSeek = syncCount();
    final posBeforeSeek = playerVM.position;
    await guest.send(
      const PlaybackAction(action: PlaybackActionType.seek, positionMs: 5000),
    );
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(
      syncCount() > syncsBeforeSeek,
      isTrue,
      reason: 'host must push playback state after a guest seek',
    );
    expect(
      (playerVM.position - const Duration(seconds: 5)).abs() <
          const Duration(seconds: 2),
      isTrue,
      reason:
          'host player must apply the guest seek '
          '(posBefore=$posBeforeSeek, posAfter=${playerVM.position})',
    );

    // 8b. pause.
    final syncsBeforePause = syncCount();
    await guest.send(const PlaybackAction(action: PlaybackActionType.pause));
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(
      syncCount() > syncsBeforePause,
      isTrue,
      reason: 'host must push playback state after a guest pause',
    );
    expect(
      playerVM.isPlaying,
      isFalse,
      reason: 'host player must apply the guest pause',
    );

    // 8c. next — at least a state push must bounce back to the guest.
    final idxBeforeNext = tagVM.currentIndex;
    final syncsBeforeNext = syncCount();
    await guest.send(const PlaybackAction(action: PlaybackActionType.next));
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(
      syncCount() > syncsBeforeNext,
      isTrue,
      reason: 'host must push playback state after a guest next',
    );
    debugPrint(
      'E2E: guest control round trip passed (queue index '
      '$idxBeforeNext -> ${tagVM.currentIndex}, '
      'pos=${playerVM.position.inMilliseconds}ms, '
      'isPlaying=${playerVM.isPlaying})',
    );

    // 9) Real guest-room path: run the actual joinRoom flow (RoomService
    // -> Rust connect -> snapshot + participant list -> cache refresh)
    // and assert the permission facade the guest UI renders from. The
    // raw client sections above never flip activeRoomState to
    // participant, so only this section exercises the guest's permission
    // resolution end to end.
    final roomNotifier = container.read(roomViewModelProvider.notifier);
    await roomNotifier.joinRoom(loopbackUrl, accessCode: secret);
    await Future<void>.delayed(const Duration(seconds: 2));
    final guestActive = roomNotifier.activeRoom;
    final permsSummary = guestActive.participants
        .map((p) => '${p.deviceId}:ctl=${p.permissions.canControlPlayback}')
        .join(', ');
    debugPrint(
      'E2E: guest state role=${guestActive.role} '
      'participants=$permsSummary '
      'defaultPermissionCtl='
      '${guestActive.room.settings.defaultParticipantPermissions.canControlPlayback}',
    );
    expect(
      roomNotifier.isGuest,
      isTrue,
      reason: 'the join flow must flip the role to participant',
    );
    expect(
      roomNotifier.canControlPlayback,
      isTrue,
      reason:
          'a default guest must be able to control playback — every '
          'player control is disabled when this is false',
    );
    expect(
      roomNotifier.canSkip,
      isTrue,
      reason: 'a default guest must be able to skip songs',
    );
    expect(
      roomNotifier.canSeek,
      isTrue,
      reason: 'a default guest must be able to seek',
    );
    expect(
      roomNotifier.canRemoveFromQueue,
      isTrue,
      reason: 'a default guest must be able to remove queue entries',
    );
    expect(
      roomNotifier.canRearrangeQueue,
      isTrue,
      reason: 'a default guest must be able to rearrange the queue',
    );

    // 9b) While the guest is still connected, the host restricts the
    // default participant permissions: the refreshed roster (with
    // effective permissions) must reach the connected guest and flip
    // its capability facade.
    await updateServerPermissions(
      permissionsJson: jsonEncode({
        'default': _restrictedPermissions(),
        'overrides': <String, dynamic>{},
      }),
    );
    await Future<void>.delayed(const Duration(seconds: 2));
    expect(
      roomNotifier.canControlPlayback,
      isFalse,
      reason:
          'a connected guest must lose control when the host '
          'restricts defaults (roster re-broadcast must flip the facade)',
    );
    expect(
      roomNotifier.canSeek,
      isFalse,
      reason: 'guest must lose the seek grant on restriction',
    );
    expect(
      roomNotifier.canSkip,
      isFalse,
      reason: 'guest must lose the skip grant on restriction',
    );

    // Restore host role so the tearDown (stopSharing etc.) runs cleanly.
    await roomNotifier.leaveRoom();
    await Future<void>.delayed(const Duration(milliseconds: 500));

    // 9c) A fresh join must inherit the restricted grants from the wire
    // (the participant list carries effective permissions) — never the
    // guest's own local room settings.
    await roomNotifier.joinRoom(loopbackUrl, accessCode: secret);
    // The roster (carrying the effective grants) is the LAST message of
    // the join handshake; under load it can land after a flat delay.
    // Poll for the restricted facade with a bounded deadline instead —
    // a real regression still fails via the expect below.
    final restrictionDeadline = DateTime.now().add(const Duration(seconds: 8));
    var pollTicks = 0;
    while (roomNotifier.canControlPlayback &&
        DateTime.now().isBefore(restrictionDeadline)) {
      pollTicks++;
      debugPrint(
        '[E2E] 9c poll #$pollTicks: ctl=${roomNotifier.canControlPlayback} '
        'role=${roomNotifier.activeRoom.role} '
        'participants=[${roomNotifier.activeRoom.participants.map((p) => '${p.deviceId}:${p.permissions.canControlPlayback}').join(',')}] '
        'localDefaultCtl='
        '${roomNotifier.activeRoom.room.settings.defaultParticipantPermissions.canControlPlayback}',
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    expect(
      roomNotifier.canControlPlayback,
      isFalse,
      reason:
          'a join under restricted defaults must resolve restricted '
          'from the wire, not the guest local room',
    );
    await roomNotifier.leaveRoom();
    await Future<void>.delayed(const Duration(milliseconds: 500));

    // 9d) Restore the permissive defaults (live server state only).
    await updateServerPermissions(
      permissionsJson: jsonEncode({
        'default': _permissivePermissions(),
        'overrides': <String, dynamic>{},
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));

    // 10) Guest DISPLAY regression (reported issue): after the real join
    // flow, the guest's mirrors the UI renders from — the queue
    // (tagVM.queue) and the remote catalog (client.remoteCatalog, the
    // "remote song unit" source) — must reflect the host's state. Then a
    // queue_sync + catalog pushed MID-SESSION (the exact payloads
    // _syncQueueToServer sends when the host adds a song) must appear in
    // those mirrors without any guest action.
    debugPrint('E2E: section 10 — guest display mirrors...');
    await roomNotifier.joinRoom(loopbackUrl, accessCode: secret);
    await Future<void>.delayed(const Duration(seconds: 3));
    final guestTagVM = container.read(tagViewModelProvider.notifier);
    final guestClient = container.read(sharingClientProvider);
    debugPrint(
      'E2E: guest mirrors after join: '
      'queue=[${guestTagVM.queueSongUnits.map((s) => s.id).join(',')}] '
      'catalog=${guestClient.remoteCatalog.value.length}',
    );
    expect(
      guestClient.remoteCatalog.value.any((r) => r.id == song.id),
      isTrue,
      reason:
          'guest display library must contain the host song '
          '(remote song unit)',
    );
    expect(
      guestTagVM.queueSongUnits.any((s) => s.id == song.id),
      isTrue,
      reason: 'guest display queue must contain the host song after join',
    );

    // Host "adds" a song mid-session: push exactly what the host notifier
    // broadcasts. Queue first, catalog second — the ordering the host
    // uses, which exercises the resolve-on-catalog-arrival path.
    final song2 = SongUnit(
      id: 'e2e-pushed-song-2',
      metadata: const Metadata(
        title: 'E2E Pushed Song',
        artists: ['E2E'],
        album: 'E2E',
        duration: Duration(seconds: 20),
      ),
      sources: const SourceCollection(),
      tagIds: const [],
      preferences: PlaybackPreferences.defaults(),
    );
    await repo.addSongUnit(song2);
    addTearDown(() async {
      try {
        await repo.deleteSongUnit(song2.id);
      } catch (_) {}
    });
    final currentIds = guestTagVM.queueSongUnits.map((s) => s.id).toList();
    final entriesJson = <Map<String, dynamic>>[];
    for (var i = 0; i < currentIds.length; i++) {
      entriesJson.add({
        'id': 'push-e-$i',
        'songUnitId': currentIds[i],
        'order': i,
        'addedByUserId': 'host',
        'addedByDeviceName': 'Host',
        'addedAt': '2026-08-15T00:00:00Z',
      });
    }
    entriesJson.add({
      'id': 'push-e-new',
      'songUnitId': song2.id,
      'order': currentIds.length,
      'addedByUserId': 'host',
      'addedByDeviceName': 'Host',
      'addedAt': '2026-08-15T00:00:00Z',
    });
    final server = container.read(sharingServerProvider);
    await server.updateQueueJson(
      jsonEncode({
        'type': 'queue_sync',
        'queueId': 'active',
        'entries': entriesJson,
        'queueList': <Map<String, dynamic>>[],
        'removeAfterPlay': false,
      }),
    );
    // Full catalog resend: existing songs + the newly added one.
    final catalogSongs = [
      ...guestClient.remoteCatalog.value.map(
        (r) => SongUnit(
          id: r.id,
          metadata: r.metadata,
          sources: r.sources,
          preferences: r.preferences,
          tagIds: r.tagIds,
        ).toJson(),
      ),
      song2.toJson(),
    ];
    await server.updateHostContentJson(
      jsonEncode({
        'songs': catalogSongs,
        'playlists': <dynamic>[],
        'tags': <dynamic>[],
      }),
    );
    await Future<void>.delayed(const Duration(seconds: 3));
    debugPrint(
      'E2E: guest mirrors after mid-session push: '
      'queue=[${guestTagVM.queueSongUnits.map((s) => s.id).join(',')}] '
      'catalog=${guestClient.remoteCatalog.value.length}',
    );
    expect(
      guestTagVM.queueSongUnits.any((s) => s.id == song2.id),
      isTrue,
      reason:
          'a queue_sync pushed mid-session must appear in the guest '
          'display queue (reported: guest does not sync host adds)',
    );
    expect(
      guestClient.remoteCatalog.value.any((r) => r.id == song2.id),
      isTrue,
      reason:
          'a catalog push mid-session must refresh the guest library '
          '(reported: remote song unit not shown)',
    );

    // 10b) Redundant queue snapshots must be effective without being
    // destructive: the host re-sends the identical snapshot twice (join
    // replay / retry path). The guest mirror must stay byte-for-byte the
    // same list — no duplicated entries, no dropped current index.
    // Compare the shared entry identity, not song ids: the queue may
    // legitimately contain the same song more than once, so a song-id list
    // is not an entry-duplication check.
    final sharedQM = container.read(sharedQueueManagerProvider);
    final entriesBeforeRedundant = sharedQM.state.value.entries
        .map((entry) => '${entry.id}:${entry.songUnitId}')
        .toList();
    final redundantQueuePayload = jsonEncode({
      'type': 'queue_sync',
      'queueId': 'active',
      'entries': entriesJson,
      'queueList': <Map<String, dynamic>>[],
      'removeAfterPlay': false,
    });
    await server.updateQueueJson(redundantQueuePayload);
    await server.updateQueueJson(redundantQueuePayload);
    await Future<void>.delayed(const Duration(seconds: 2));
    final entriesAfterRedundant = sharedQM.state.value.entries
        .map((entry) => '${entry.id}:${entry.songUnitId}')
        .toList();
    debugPrint(
      'E2E: guest entries after redundant snapshots: '
      '$entriesAfterRedundant',
    );
    expect(
      entriesAfterRedundant,
      entriesBeforeRedundant,
      reason:
          're-applying an identical queue_sync must not change the '
          'guest queue entries',
    );
    expect(
      entriesAfterRedundant.toSet().length,
      entriesAfterRedundant.length,
      reason: 'redundant queue snapshots must not duplicate entry ids',
    );

    // 11) Guest provider: the host grants the policy, the guest consents,
    // the provider publishes, the server merges; revoking the consent
    // removes the content again. The room notifier is still the guest from
    // 9c, so the real consent orchestration is what runs here.
    await updateServerPermissions(
      permissionsJson: jsonEncode({
        'guestContentPolicy': 'enabled',
        'default': <String, dynamic>{},
        'overrides': <String, dynamic>{},
      }),
    );
    final grantDeadline = DateTime.now().add(const Duration(seconds: 5));
    while (!roomNotifier.canProvideLibrary &&
        DateTime.now().isBefore(grantDeadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(
      roomNotifier.canProvideLibrary,
      isTrue,
      reason: 'the enabled policy must reach the guest roster',
    );

    final settingsRepo = container.read(settingsRepositoryProvider);
    await settingsRepo.setProviderShareSongs(true);
    await settingsRepo.setProviderSharePlaylists(false);
    await roomNotifier.syncProviderConsent();
    await Future<void>.delayed(const Duration(seconds: 2));

    final mergedJson = await getRoomContentJson(preferClient: false);
    final merged = jsonDecode(mergedJson) as Map<String, dynamic>;
    final mergedProviders = merged['providers'] as List<dynamic>? ?? [];
    expect(
      mergedProviders,
      isNotEmpty,
      reason: 'a granted, consented guest library must merge into the room',
    );

    await settingsRepo.setProviderShareSongs(false);
    await roomNotifier.syncProviderConsent();
    await Future<void>.delayed(const Duration(seconds: 1));
    final cleanedJson = await getRoomContentJson(preferClient: false);
    final cleaned = jsonDecode(cleanedJson) as Map<String, dynamic>;
    expect(
      cleaned['providers'] as List<dynamic>? ?? [],
      isEmpty,
      reason: 'withdrawing consent must remove the provider content',
    );

    await updateServerPermissions(
      permissionsJson: jsonEncode({
        'guestContentPolicy': 'disabled',
        'default': <String, dynamic>{},
        'overrides': <String, dynamic>{},
      }),
    );

    await roomNotifier.leaveRoom();
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }, timeout: const Timeout(Duration(minutes: 5)));
}

/// Extract the host-written `timestamp` (ISO-8601 UTC) from a raw
/// `PlaybackSync:...` wire capture, or null when absent.
DateTime? _playbackTimestampOf(String wire) {
  try {
    final json = wire.substring(wire.indexOf(':') + 1);
    final map = jsonDecode(json) as Map<String, dynamic>;
    final ts = map['timestamp'] as String?;
    return ts == null ? null : DateTime.tryParse(ts);
  } catch (_) {
    return null;
  }
}

/// All-false permission map for `updateServerPermissions` (restricted host).
Map<String, dynamic> _restrictedPermissions() => {
  'canAddToQueue': false,
  'canViewLibrary': false,
  'canViewPlaylists': false,
  'canControlPlayback': false,
  'canSkip': false,
  'canSeek': false,
  'canRemoveFromQueue': false,
  'canRearrangeQueue': false,
  'canShuffleQueue': false,
  'canUseRemoveAfterPlay': false,
};

/// All-true permission map for `updateServerPermissions` (permissive host).
Map<String, dynamic> _permissivePermissions() => {
  'canAddToQueue': true,
  'canViewLibrary': true,
  'canViewPlaylists': true,
  'canControlPlayback': true,
  'canSkip': true,
  'canSeek': true,
  'canRemoveFromQueue': true,
  'canRearrangeQueue': true,
  'canShuffleQueue': true,
  'canUseRemoveAfterPlay': true,
};
