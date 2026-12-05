import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:beadline/models/sharing_session.dart';
import 'package:beadline/room/room_content.dart';
import 'package:beadline/sharing/sharing_layer.dart';
import 'package:beadline/src/rust/api/sharing_api.dart' as rust;
import 'package:flutter_test/flutter_test.dart';

import '../test_helpers/rust_bridge_init.dart';

Map<String, dynamic> _songJson(String id) => {
  'id': id,
  'metadata': {'title': id},
  'sources': <String, dynamic>{},
  'preferences': <String, dynamic>{},
};

Map<String, dynamic> _hostContentJson(List<String> ids) => {
  'songs': ids.map(_songJson).toList(),
  'playlists': <dynamic>[],
  'tags': <dynamic>[],
};

/// Wraps a [WebSocket] with a message queue so that multiple reads work.
class _TestClient {
  _TestClient(this._ws) {
    _ws.listen(
      (data) {
        try {
          final json = jsonDecode(data as String) as Map<String, dynamic>;
          final msg = SharingMessage.fromJson(json);
          if (msg != null) _messages.add(msg);
        } catch (_) {
          // Ignore malformed messages in tests.
        }
      },
      onDone: () => _done = true,
      onError: (_) => _done = true,
    );
  }

  final WebSocket _ws;
  final List<SharingMessage> _messages = [];
  bool _done = false;

  bool get isDone => _done;

  /// Send a [SharingMessage] to the server.
  void send(SharingMessage message) {
    _ws.add(jsonEncode(message.toJson()));
  }

  /// Send a raw JSON string to the server.
  void sendRaw(String raw) {
    _ws.add(raw);
  }

  /// Wait for the next message, with a timeout.
  Future<SharingMessage> nextMessage({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (_messages.isEmpty && !_done) {
      if (DateTime.now().isAfter(deadline)) {
        throw TimeoutException('No message received within $timeout');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    if (_messages.isEmpty) {
      throw StateError('WebSocket closed without receiving a message');
    }
    return _messages.removeAt(0);
  }

  /// Wait for the next message of type [T], skipping other messages.
  Future<T> nextOfType<T extends SharingMessage>({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      for (var i = 0; i < _messages.length; i++) {
        final msg = _messages[i];
        if (msg is T) {
          _messages.removeAt(i);
          return msg;
        }
      }
      if (_done) {
        throw StateError(
          'WebSocket closed without receiving $T '
          '(saw ${_messages.map((m) => m.type).toList()})',
        );
      }
      if (DateTime.now().isAfter(deadline)) {
        throw TimeoutException(
          'No $T received within $timeout '
          '(saw ${_messages.map((m) => m.type).toList()})',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  Future<void> close() async {
    await _ws.close();
  }
}

void main() {
  setUpAll(initRustBridgeForTests);

  group('SharingServer', () {
    late SharingServer server;

    setUp(() {
      server = SharingServer();
    });

    tearDown(() async {
      await server.stop();
    });

    int portOf(SharingServer s) => int.parse(s.beadlineUrl!.split(':').last);

    /// The Rust session table — the authoritative source (the Dart shell's
    /// `activeSessions` list is never populated by the FFI layer).
    Future<List<Map<String, dynamic>>> activeSessions() async {
      final json = await rust.getActiveSessionsJson();
      return (jsonDecode(json) as List).cast<Map<String, dynamic>>();
    }

    /// Connect a raw WebSocket client and complete the handshake.
    ///
    /// The access code is sent as `access_code`: the Rust protocol struct
    /// has no serde rename, so that is the only field name its parser reads.
    /// (The Dart [HandshakeRequest] class emits `accessCode` — a wire-name
    /// mismatch reported separately; no production path sends handshakes
    /// through the Dart class.)
    Future<_TestClient> connectClient(
      String deviceName,
      String deviceId, {
      String? accessCode,
    }) async {
      final ws = await WebSocket.connect('ws://127.0.0.1:${portOf(server)}/ws');
      final handshake = Map<String, dynamic>.from(
        HandshakeRequest(
          version: '1.0',
          deviceName: deviceName,
          deviceId: deviceId,
        ).toJson(),
      );
      if (accessCode != null) {
        handshake['access_code'] = accessCode;
      }
      final client = _TestClient(ws)..sendRaw(jsonEncode(handshake));
      return client;
    }

    /// Poll until [activeSessions] satisfies [condition], or time out.
    Future<void> waitForSessions(
      bool Function(List<Map<String, dynamic>>) condition, {
      Duration timeout = const Duration(seconds: 3),
    }) async {
      final deadline = DateTime.now().add(timeout);
      while (true) {
        final sessions = await activeSessions();
        if (condition(sessions)) return;
        if (DateTime.now().isAfter(deadline)) {
          throw TimeoutException(
            'Session condition not met within $timeout: $sessions',
          );
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    /// Wait until the client's socket is closed by the server.
    Future<void> waitForClose(_TestClient client) async {
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (!client.isDone) {
        if (DateTime.now().isAfter(deadline)) {
          throw TimeoutException('Server did not close the connection');
        }
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    // -----------------------------------------------------------------------
    // Lifecycle
    // -----------------------------------------------------------------------
    group('lifecycle', () {
      test('isRunning is false before start', () {
        expect(server.isRunning, isFalse);
        expect(server.beadlineUrl, isNull);
      });

      test('start binds to the given port', () async {
        await server.start(port: 0);
        expect(server.isRunning, isTrue);
        expect(server.beadlineUrl, startsWith('beadline://'));
        expect(portOf(server), greaterThan(0));
      });

      test('stop shuts down the server', () async {
        await server.start(port: 0);
        final port = portOf(server);
        await server.stop();
        expect(server.isRunning, isFalse);
        expect(server.beadlineUrl, isNull);
        // A stopped server refuses new connections.
        await expectLater(
          WebSocket.connect('ws://127.0.0.1:$port/ws'),
          throwsA(isA<SocketException>()),
        );
      });

      test('rapid stop then start rebinds and serves', () async {
        await server.start(port: 0);
        await server.stop();
        await server.start(port: 0);
        expect(server.isRunning, isTrue);

        final client = await connectClient('TestDevice', 'dev-1');
        final ack = await client.nextOfType<HandshakeAck>();
        expect(ack.sessionToken, isNotEmpty);
        await client.close();
      });

      test('stop is safe when not running', () async {
        await server.stop(); // should not throw
        expect(server.isRunning, isFalse);
      });

      test('activeSessions is empty initially', () async {
        await server.start(port: 0);
        expect(await activeSessions(), isEmpty);
      });
    });

    // -----------------------------------------------------------------------
    // Access-code gating (the live connection gate)
    // -----------------------------------------------------------------------
    group('access code', () {
      test('open room (no code set) admits any handshake', () async {
        await server.start(port: 0);

        final client = await connectClient('TestDevice', 'dev-1');
        final ack = await client.nextOfType<HandshakeAck>();
        expect(ack.version, equals('1.0'));
        expect(ack.sessionToken, isNotEmpty);

        await waitForSessions((s) => s.length == 1);
        final sessions = await activeSessions();
        expect(sessions.single['device_name'], equals('TestDevice'));
        expect(sessions.single['device_id'], equals('dev-1'));

        await client.close();
      });

      test('wrong access code is denied with reason wrong_code', () async {
        await server.start(port: 0);
        await rust.setRoomAccessCode(code: 'correct-code');

        final client = await connectClient(
          'TestDevice',
          'dev-1',
          accessCode: 'wrong-code',
        );
        final denied = await client.nextOfType<ConnectionDenied>();
        expect(denied.reason, equals('wrong_code'));
        await waitForClose(client);
        expect(await activeSessions(), isEmpty);

        await client.close();
      });

      test('missing access code is denied when a code is required', () async {
        await server.start(port: 0);
        await rust.setRoomAccessCode(code: 'correct-code');

        final client = await connectClient('TestDevice', 'dev-1');
        final denied = await client.nextOfType<ConnectionDenied>();
        expect(denied.reason, equals('wrong_code'));
        await waitForClose(client);

        await client.close();
      });

      test('correct access code is admitted', () async {
        await server.start(port: 0);
        await rust.setRoomAccessCode(code: 'correct-code');

        final client = await connectClient(
          'TestDevice',
          'dev-1',
          accessCode: 'correct-code',
        );
        final ack = await client.nextOfType<HandshakeAck>();
        expect(ack.sessionToken, isNotEmpty);
        await waitForSessions((s) => s.length == 1);

        await client.close();
      });

      test('clearing the code reopens the room', () async {
        await server.start(port: 0);
        await rust.setRoomAccessCode(code: 'correct-code');
        await rust.clearRoomAccessCode();

        final client = await connectClient('TestDevice', 'dev-1');
        final ack = await client.nextOfType<HandshakeAck>();
        expect(ack.sessionToken, isNotEmpty);

        await client.close();
      });
    });

    // -----------------------------------------------------------------------
    // Session management
    // -----------------------------------------------------------------------
    group('session management', () {
      test('removes session when client disconnects', () async {
        await server.start(port: 0);

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextOfType<HandshakeAck>();
        await waitForSessions((s) => s.length == 1);

        await client.close();
        await waitForSessions((s) => s.isEmpty);
      });

      test('supports multiple concurrent sessions', () async {
        await server.start(port: 0);

        final client1 = await connectClient('Device1', 'dev-1');
        await client1.nextOfType<HandshakeAck>();

        final client2 = await connectClient('Device2', 'dev-2');
        await client2.nextOfType<HandshakeAck>();

        await waitForSessions((s) => s.length == 2);

        await client1.close();
        await waitForSessions((s) => s.length == 1);
        final remaining = await activeSessions();
        expect(remaining.single['device_name'], equals('Device2'));

        await client2.close();
      });
    });

    // -----------------------------------------------------------------------
    // Participant roster
    // -----------------------------------------------------------------------
    group('participant roster', () {
      test('new client receives participant_list containing itself', () async {
        await server.start(port: 0);

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextOfType<HandshakeAck>();

        final list = await client.nextOfType<ParticipantList>();
        expect(list.participantsJson, hasLength(1));
        final self = list.participantsJson.single;
        expect(self['deviceId'], equals('dev-1'));
        expect(self['deviceName'], equals('TestDevice'));
        expect(self['role'], equals('participant'));
        expect(self['permissions'], isA<Map<String, dynamic>>());

        await client.close();
      });

      test('second join notifies the first client', () async {
        await server.start(port: 0);

        final client1 = await connectClient('Device1', 'dev-1');
        await client1.nextOfType<HandshakeAck>();
        // The server announces the join to the joining client itself too.
        final selfJoin = await client1.nextOfType<ParticipantJoined>();
        expect(selfJoin.deviceId, equals('dev-1'));
        await client1.nextOfType<ParticipantList>();

        final client2 = await connectClient('Device2', 'dev-2');
        await client2.nextOfType<HandshakeAck>();

        final joined = await client1.nextOfType<ParticipantJoined>();
        expect(joined.deviceId, equals('dev-2'));
        expect(joined.deviceName, equals('Device2'));

        // The roster refresh for existing guests lists both participants.
        final roster = await client1.nextOfType<ParticipantList>();
        final ids = roster.participantsJson.map((p) => p['deviceId']);
        expect(ids, containsAll(['dev-1', 'dev-2']));

        await client1.close();
        await client2.close();
      });

      test(
          'updateServerPermissions pushes refreshed roster with effective '
          'grants', () async {
        await server.start(port: 0);

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextOfType<HandshakeAck>();
        await client.nextOfType<ParticipantList>();

        await rust.updateServerPermissions(
          permissionsJson: jsonEncode({
            'default': {'canAddToQueue': false},
            'overrides': <String, dynamic>{},
          }),
        );

        final roster = await client.nextOfType<ParticipantList>();
        final self = roster.participantsJson.singleWhere(
          (p) => p['deviceId'] == 'dev-1',
        );
        final permissions = self['permissions'] as Map<String, dynamic>;
        expect(permissions['canAddToQueue'], isFalse);
        // Untouched grants keep their defaults.
        expect(permissions['canControlPlayback'], isTrue);

        await client.close();
      });

      test('guest content policy derives canProvideLibrary in the roster',
          () async {
        await server.start(port: 0);
        await rust.updateServerPermissions(
          permissionsJson: jsonEncode({
            'guestContentPolicy': 'enabled',
            'default': <String, dynamic>{},
            'overrides': <String, dynamic>{},
          }),
        );

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextOfType<HandshakeAck>();
        final enabledRoster = await client.nextOfType<ParticipantList>();
        final enabledPermissions = enabledRoster.participantsJson.singleWhere(
              (p) => p['deviceId'] == 'dev-1',
            )['permissions']
            as Map<String, dynamic>;
        expect(enabledPermissions['canProvideLibrary'], isTrue);

        await rust.updateServerPermissions(
          permissionsJson: jsonEncode({
            'guestContentPolicy': 'disabled',
            'default': <String, dynamic>{},
            'overrides': <String, dynamic>{},
          }),
        );
        final disabledRoster = await client.nextOfType<ParticipantList>();
        final disabledPermissions = disabledRoster.participantsJson.singleWhere(
              (p) => p['deviceId'] == 'dev-1',
            )['permissions']
            as Map<String, dynamic>;
        expect(disabledPermissions['canProvideLibrary'], isFalse);

        await rust.updateServerPermissions(
          permissionsJson: jsonEncode({
            'guestContentPolicy': 'custom',
            'default': {'canProvideLibrary': false},
            'overrides': {
              'dev-1': {'canProvideLibrary': true},
            },
          }),
        );
        final customRoster = await client.nextOfType<ParticipantList>();
        final customPermissions = customRoster.participantsJson.singleWhere(
              (p) => p['deviceId'] == 'dev-1',
            )['permissions']
            as Map<String, dynamic>;
        expect(customPermissions['canProvideLibrary'], isTrue);

        await client.close();
      });
    });

    // -----------------------------------------------------------------------
    // Catalog and state snapshots
    // -----------------------------------------------------------------------
    group('room content and snapshots', () {
      test('updateHostContentJson pushes the merged content to clients',
          () async {
        await server.start(port: 0);

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextOfType<HandshakeAck>();
        await client.nextOfType<ParticipantList>();
        // Join snapshot: empty room content.
        await client.nextOfType<RoomContentMessage>();

        await server.updateHostContentJson(
          jsonEncode(_hostContentJson(['su-1', 'su-2'])),
        );

        final content = await client.nextOfType<RoomContentMessage>();
        final ids = content.content.songs.map((song) => song.id).toList();
        expect(ids, containsAll(['su-1', 'su-2']));

        await client.close();
      });

      test('RoomContentRequest re-serves the stored content', () async {
        await server.start(port: 0);
        await server.updateHostContentJson(
          jsonEncode(_hostContentJson(['su-1'])),
        );

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextOfType<HandshakeAck>();
        await client.nextOfType<ParticipantList>();
        // Join snapshot: the stored content arrives without a request.
        final join = await client.nextOfType<RoomContentMessage>();
        expect(join.content.songs, hasLength(1));

        client.send(const RoomContentRequestMessage());
        final content = await client.nextOfType<RoomContentMessage>();
        expect(content.content.songs, hasLength(1));
        expect(content.content.songs.single.id, equals('su-1'));

        await client.close();
      });

      test('RoomContentRequest with no host content returns an empty room',
          () async {
        await server.start(port: 0);

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextOfType<HandshakeAck>();
        await client.nextOfType<ParticipantList>();
        // Join snapshot is always sent, even for an empty room.
        final join = await client.nextOfType<RoomContentMessage>();
        expect(join.content.songs, isEmpty);

        client.send(const RoomContentRequestMessage());
        final content = await client.nextOfType<RoomContentMessage>();
        expect(content.content.songs, isEmpty);

        await client.close();
      });

      test('chunked provider catalog is reassembled and merged', () async {
        await server.start(port: 0);
        await rust.updateServerPermissions(
          permissionsJson: jsonEncode({
            'guestContentPolicy': 'enabled',
            'default': <String, dynamic>{},
            'overrides': <String, dynamic>{},
          }),
        );

        final client = await connectClient('ProviderGuest', 'provider-dev');
        await client.nextOfType<HandshakeAck>();
        await client.nextOfType<ParticipantList>();
        await client.nextOfType<RoomContentMessage>(); // empty join snapshot

        client.sendRaw(
          jsonEncode({
            'type': 'provider_catalog_chunk',
            'transferId': 't1',
            'index': 0,
            'total': 2,
            'providerUrl': 'http://10.0.0.2:19000',
            'shareSongs': true,
            'sharePlaylists': true,
            'songs': [_songJson('p-1')],
            'playlists': <dynamic>[],
            'tags': <dynamic>[],
          }),
        );
        client.sendRaw(
          jsonEncode({
            'type': 'provider_catalog_chunk',
            'transferId': 't1',
            'index': 1,
            'total': 2,
            'providerUrl': 'http://10.0.0.2:19000',
            'shareSongs': true,
            'sharePlaylists': true,
            'songs': [_songJson('p-2')],
            'playlists': [
              {
                'id': 'p-1',
                'name': 'Provided',
                'items': [
                  {'songUnitId': 'p-1', 'order': 0},
                ],
              },
            ],
            'tags': [
              {'id': 't-1', 'name': 'provider-tag', 'tagType': 'user'},
            ],
          }),
        );

        final content = await client.nextOfType<RoomContentMessage>();
        expect(content.content.providers.single.deviceId, 'provider-dev');
        expect(
          content.content.songs.map((song) => song.id),
          containsAll(['p-1', 'p-2']),
        );
        expect(content.content.playlists.single.name, 'Provided');
        expect(content.content.tags.single.name, 'provider-tag');

        await client.close();
      });

      test('queue and playback snapshots are pushed to connected clients',
          () async {
        await server.start(port: 0);

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextOfType<HandshakeAck>();
        await client.nextOfType<ParticipantList>();

        await server.updateQueueJson(
          jsonEncode({
            'type': 'queue_sync',
            'queueId': 'main',
            'entries': <dynamic>[],
          }),
        );
        final queue = await client.nextOfType<QueueSync>();
        expect(queue.queueId, equals('main'));

        await server.updatePlaybackJson(
          jsonEncode({
            'type': 'playback_sync',
            'songUnitId': 'su-1',
            'positionMs': 1000,
            'durationMs': 180000,
            'isPlaying': true,
            'queueIndex': 0,
            'timestamp': '2026-01-01T00:00:00Z',
          }),
        );
        final playback = await client.nextOfType<PlaybackSync>();
        expect(playback.songUnitId, equals('su-1'));
        expect(playback.isPlaying, isTrue);

        await client.close();
      });
    });

    // -----------------------------------------------------------------------
    // Session mode changes
    // -----------------------------------------------------------------------
    group('session mode', () {
      test('startListenTogether broadcasts mode change', () async {
        await server.start(port: 0);

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextOfType<HandshakeAck>();
        await client.nextOfType<ParticipantList>();

        await server.startListenTogether();

        final msg = await client.nextOfType<SessionModeChange>();
        expect(msg.mode, equals(SessionMode.listenTogether));

        await client.close();
      });

      test('endSessionMode broadcasts normal mode', () async {
        await server.start(port: 0);

        final client = await connectClient('TestDevice', 'dev-1');
        await client.nextOfType<HandshakeAck>();
        await client.nextOfType<ParticipantList>();

        await server.startListenTogether();
        await client.nextOfType<SessionModeChange>();

        await server.endSessionMode();

        final msg = await client.nextOfType<SessionModeChange>();
        expect(msg.mode, equals(SessionMode.normal));

        await client.close();
      });
    });

    // -----------------------------------------------------------------------
    // Broadcast
    // -----------------------------------------------------------------------
    group('broadcast', () {
      test('broadcast sends message to all connected clients', () async {
        await server.start(port: 0);

        final client1 = await connectClient('Device1', 'dev-1');
        await client1.nextOfType<HandshakeAck>();
        await client1.nextOfType<ParticipantList>();
        await client1.nextOfType<RoomContentMessage>();

        final client2 = await connectClient('Device2', 'dev-2');
        await client2.nextOfType<HandshakeAck>();
        await client2.nextOfType<ParticipantList>();
        await client2.nextOfType<RoomContentMessage>();

        await waitForSessions((s) => s.length == 2);

        server.broadcast(RoomContentMessage(RoomContent(revision: 42)));

        final msg1 = await client1.nextOfType<RoomContentMessage>();
        final msg2 = await client2.nextOfType<RoomContentMessage>();
        expect(msg1.content.revision, 42);
        expect(msg2.content.revision, 42);

        await client1.close();
        await client2.close();
      });

      test('broadcastExcept excludes only the named session', () async {
        await server.start(port: 0);

        final client1 = await connectClient('Device1', 'dev-1');
        final ack1 = await client1.nextOfType<HandshakeAck>();
        await client1.nextOfType<ParticipantList>();
        await client1.nextOfType<RoomContentMessage>();

        final client2 = await connectClient('Device2', 'dev-2');
        await client2.nextOfType<HandshakeAck>();
        await client2.nextOfType<ParticipantList>();
        await client2.nextOfType<RoomContentMessage>();

        await waitForSessions((s) => s.length == 2);

        server.broadcastExcept(
          ack1.sessionToken,
          RoomContentMessage(RoomContent(revision: 42)),
        );

        // client2 receives it; client1 (the excluded token) does not.
        final msg2 = await client2.nextOfType<RoomContentMessage>();
        expect(msg2.content.revision, 42);
        await expectLater(
          client1.nextOfType<RoomContentMessage>(
            timeout: const Duration(milliseconds: 400),
          ),
          throwsA(isA<TimeoutException>()),
        );

        await client1.close();
        await client2.close();
      });
    });

    // -----------------------------------------------------------------------
    // Guest messages reach the host layer
    // -----------------------------------------------------------------------
    group('guest to host wiring', () {
      test('guest QueueChange reaches the host onQueueChange callback',
          () async {
        final changes = <QueueChange>[];
        server = SharingServer(onQueueChange: changes.add);
        await server.start(port: 0);

        final client = await connectClient('Guest', 'guest-1');
        await client.nextOfType<HandshakeAck>();
        await client.nextOfType<ParticipantList>();

        client.send(
          const QueueChange(
            queueId: 'main',
            action: QueueChangeAction.add,
            entries: [
              {'id': 'su-1'},
            ],
            timestamp: '2026-01-01T00:00:00Z',
          ),
        );

        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (changes.isEmpty) {
          if (DateTime.now().isAfter(deadline)) {
            throw TimeoutException('onQueueChange not fired within 5s');
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(changes.single.action, equals(QueueChangeAction.add));
        expect(changes.single.entries.single['id'], equals('su-1'));

        await client.close();
      });
    });

    // -----------------------------------------------------------------------
    // Invalid handshake
    // -----------------------------------------------------------------------
    group('invalid handshake', () {
      test('non-handshake first message closes the connection silently',
          () async {
        await server.start(port: 0);

        final ws = await WebSocket.connect('ws://127.0.0.1:${portOf(server)}/ws');
        final client = _TestClient(ws)..send(const RoomContentRequestMessage());

        await waitForClose(client);
        // No response was sent and no session was created.
        expect(await activeSessions(), isEmpty);

        await ws.close();
      });

      test('malformed JSON first message closes the connection silently',
          () async {
        await server.start(port: 0);

        final ws = await WebSocket.connect('ws://127.0.0.1:${portOf(server)}/ws');
        final client = _TestClient(ws)..sendRaw('not json at all');

        await waitForClose(client);
        expect(await activeSessions(), isEmpty);

        await ws.close();
      });
    });
  });
}
