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

/// A raw WebSocket peer with a buffered message queue, used where the Dart
/// shell cannot provide a second client (the Rust client is a process-wide
/// singleton).
class _RawPeer {
  _RawPeer(this._ws) {
    _ws.listen(
      (data) {
        try {
          final json = jsonDecode(data as String) as Map<String, dynamic>;
          final msg = SharingMessage.fromJson(json);
          if (msg != null) messages.add(msg);
        } catch (_) {}
      },
      onDone: () => _done = true,
      onError: (_) => _done = true,
    );
  }

  final WebSocket _ws;
  final List<SharingMessage> messages = [];
  bool _done = false;

  bool get isDone => _done;

  void send(SharingMessage message) {
    _ws.add(jsonEncode(message.toJson()));
  }

  /// Wait until a handshake ack has been received.
  Future<void> waitForAck({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (!messages.whereType<HandshakeAck>().isNotEmpty) {
      if (_done || DateTime.now().isAfter(deadline)) {
        throw TimeoutException('Raw peer got no handshake ack within $timeout');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  Future<void> close() => _ws.close();
}

void main() {
  setUpAll(initRustBridgeForTests);

  group('SharingClient', () {
    late SharingServer server;
    SharingClient? clientToDisconnect;

    setUp(() {
      server = SharingServer();
    });

    tearDown(() async {
      // The Rust client is a process-wide singleton: always disconnect so
      // the next test's connect is not racing a stale slot.
      final client = clientToDisconnect;
      clientToDisconnect = null;
      if (client != null) {
        try {
          await client.disconnect();
        } catch (_) {}
        client.dispose();
      }
      await rust.clearRoomAccessCode();
      await server.stop();
    });

    /// Create a client and register it for tearDown cleanup.
    SharingClient createClient() {
      final client = SharingClient();
      clientToDisconnect = client;
      return client;
    }

    int portOf(SharingServer s) => int.parse(s.beadlineUrl!.split(':').last);

    Future<List<Map<String, dynamic>>> activeSessions() async {
      final json = await rust.getActiveSessionsJson();
      return (jsonDecode(json) as List).cast<Map<String, dynamic>>();
    }

    /// Wait until [activeSessions] satisfies [condition], or time out.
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

    /// Connect a raw second client (the Dart shell shares one Rust client
    /// per process, so multi-client scenarios use a raw WebSocket peer).
    Future<_RawPeer> connectRawClient(String deviceId) async {
      final ws = await WebSocket.connect('ws://127.0.0.1:${portOf(server)}/ws');
      final peer = _RawPeer(ws)
        ..send(
          HandshakeRequest(
            version: '1.0',
            deviceName: 'RawPeer-$deviceId',
            deviceId: deviceId,
          ),
        );
      await peer.waitForAck();
      return peer;
    }

    // -----------------------------------------------------------------------
    // Connection and handshake
    // -----------------------------------------------------------------------
    group('connection and handshake', () {
      test('connects successfully and returns SharingSession', () async {
        await server.start(port: 0);

        final client = createClient();
        final session = await client.connect(server.beadlineUrl!);

        expect(session.deviceName, equals('beadline')); // host device name
        expect(session.mode, equals(SessionMode.normal));
        expect(
          session.connectionState,
          equals(ConnectionState.connected),
        );
        expect(
          client.connectionState.value,
          equals(ConnectionState.connected),
        );
        expect(client.connectedServerUrl, equals(server.beadlineUrl));

        // The server registered the guest session under the shell's fixed
        // identity.
        await waitForSessions((s) => s.length == 1);
        final sessions = await activeSessions();
        expect(sessions.single['device_id'], equals('guest'));
        expect(sessions.single['device_name'], equals('beadline'));
      });

      test('throws when the access code is wrong', () async {
        await server.start(port: 0);
        await rust.setRoomAccessCode(code: 'correct-code');

        final client = createClient();
        await expectLater(
          client.connect(server.beadlineUrl!),
          throwsA(
            predicate(
              (e) => e.toString().contains('Connection denied'),
              'is a Connection denied error',
            ),
          ),
        );
        expect(
          client.connectionState.value,
          equals(ConnectionState.disconnected),
        );
        expect(client.connectedServerUrl, isNull);
      });

      test('throws for invalid beadline URL', () async {
        final client = createClient();
        await expectLater(
          client.connect('http://invalid-url'),
          throwsA(
            predicate(
              (e) => e.toString().isNotEmpty,
              'is an error with a message',
            ),
          ),
        );
        expect(
          client.connectionState.value,
          equals(ConnectionState.disconnected),
        );
      });

      test('connectionState starts as disconnected', () {
        final client = createClient();
        expect(
          client.connectionState.value,
          equals(ConnectionState.disconnected),
        );
        expect(client.connectedServerUrl, isNull);
      });
    });

    // -----------------------------------------------------------------------
    // Disconnect
    // -----------------------------------------------------------------------
    group('disconnect', () {
      test('disconnect sets state to disconnected and clears catalog',
          () async {
        await server.start(port: 0);

        final client = createClient();
        await client.connect(server.beadlineUrl!);
        expect(
          client.connectionState.value,
          equals(ConnectionState.connected),
        );
        await waitForSessions((s) => s.length == 1);

        await client.disconnect();

        expect(
          client.connectionState.value,
          equals(ConnectionState.disconnected),
        );
        expect(client.connectedServerUrl, isNull);
        expect(client.remoteCatalog.value, isEmpty);
        // Note: the Rust client's disconnect only signals; the server prunes
        // the lingering session via the 30s heartbeat janitor, so the
        // session table is not asserted here.
      });

      test('disconnect is safe when not connected', () async {
        final client = createClient();
        await client.disconnect(); // should not throw
        expect(
          client.connectionState.value,
          equals(ConnectionState.disconnected),
        );
      });
    });

    // -----------------------------------------------------------------------
    // Message sending and receiving
    // -----------------------------------------------------------------------
    group('messages', () {
      test('send delivers RoomContentRequest and the response arrives',
          () async {
        await server.start(port: 0);
        await server.updateHostContentJson(
          jsonEncode(_hostContentJson(['su-1', 'su-2'])),
        );

        final client = createClient();
        final received = <SharingMessage>[];
        final sub = client.messages.listen(received.add);
        await client.connect(server.beadlineUrl!);

        await client.send(const RoomContentRequestMessage());
        await Future<void>.delayed(const Duration(milliseconds: 300));

        final contents = received.whereType<RoomContentMessage>().toList();
        expect(contents, isNotEmpty);
        final ids = contents.last.content.songs.map((song) => song.id);
        expect(ids, containsAll(['su-1', 'su-2']));

        await sub.cancel();
        await client.disconnect();
      });

      test('messages stream receives server broadcasts', () async {
        await server.start(port: 0);

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        final received = <SharingMessage>[];
        final sub = client.messages.listen(received.add);

        await server.startListenTogether();
        await Future<void>.delayed(const Duration(milliseconds: 300));

        expect(
          received
              .whereType<SessionModeChange>()
              .any((m) => m.mode == SessionMode.listenTogether),
          isTrue,
        );

        await sub.cancel();
        await client.disconnect();
      });
    });

    // -----------------------------------------------------------------------
    // Catalog handling
    // -----------------------------------------------------------------------
    group('catalog', () {
      test('room content is cached in Rust for the guest', () async {
        await server.start(port: 0);
        await server.updateHostContentJson(
          jsonEncode(_hostContentJson(['su-1'])),
        );

        final client = createClient();
        await client.connect(server.beadlineUrl!);
        await Future<void>.delayed(const Duration(milliseconds: 300));

        final json = await rust.getRoomContentJson(preferClient: true);
        final content = RoomContent.fromJson(
          jsonDecode(json) as Map<String, dynamic>,
        );
        expect(content.songs.map((song) => song.id), contains('su-1'));

        await client.disconnect();
      });

      test('provider server advertises a tokenized source URL', () async {
        final url = await rust.startProviderServer(
          port: 0,
          thumbnailDir: null,
        );
        expect(url, startsWith('http://'));

        final sourceUrl = await rust.providerSourceUrl(
          filePath: '/tmp/provider-source.mp3',
        );
        expect(sourceUrl, startsWith('$url/source/'));

        await rust.stopProviderServer();
      });

      test('room search evaluates against the guest content cache', () async {
        await server.start(port: 0);
        await server.updateHostContentJson(
          jsonEncode({
            'songs': [
              {
                ..._songJson('s1'),
                'metadata': {
                  'title': 'Blue Bird',
                  'artists': ['Artist A'],
                  'album': 'X',
                },
                'tagIds': ['t1'],
              },
              {
                ..._songJson('s2'),
                'metadata': {
                  'title': 'Red Song',
                  'artists': ['Artist B'],
                  'album': 'Y',
                },
              },
            ],
            'playlists': <dynamic>[],
            'tags': [
              {'id': 't1', 'name': 'anime', 'tagType': 'user'},
            ],
          }),
        );

        final client = createClient();
        await client.connect(server.beadlineUrl!);
        await Future<void>.delayed(const Duration(milliseconds: 300));

        final byTag = await rust.searchRoomContent(
          queryText: 'anime',
          nameAutoSearch: false,
          preferClient: true,
        );
        expect(byTag, ['s1']);

        final byName = await rust.searchRoomContent(
          queryText: 'blue',
          nameAutoSearch: true,
          preferClient: true,
        );
        expect(byName, ['s1']);

        await client.disconnect();
      });

      test('guest adds a room playlist as one QueueChange', () async {
        final changes = <QueueChange>[];
        server = SharingServer(onQueueChange: changes.add);
        await server.start(port: 0);
        await server.updateHostContentJson(
          jsonEncode({
            'songs': [_songJson('su-1'), _songJson('su-2')],
            'playlists': [
              {
                'id': 'p-1',
                'name': 'Room List',
                'items': [
                  {'songUnitId': 'su-1', 'order': 0},
                  {'songUnitId': 'su-2', 'order': 1},
                ],
              },
            ],
            'tags': <dynamic>[],
          }),
        );

        final client = createClient();
        await client.connect(server.beadlineUrl!);
        await Future<void>.delayed(const Duration(milliseconds: 300));

        final added = await rust.addRoomPlaylistToQueue(
          playlistId: 'p-1',
          activeQueueId: 'q-1',
          asGuest: true,
        );
        expect(added, 2);

        final deadline = DateTime.now().add(const Duration(seconds: 3));
        while (changes.isEmpty && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(changes, hasLength(1));
        expect(changes.single.queueId, 'q-1');
        final ids = changes.single.entries
            .map((entry) => entry['songUnitId'])
            .toList();
        expect(ids, containsAll(['su-1', 'su-2']));

        await client.disconnect();
      });

      test(
          'remoteCatalog is never populated by the shell and stays empty '
          'across connect, push, and disconnect', () async {
        await server.start(port: 0);

        final client = createClient();
        expect(client.remoteCatalog.value, isEmpty);

        await client.connect(server.beadlineUrl!);
        await server.updateHostContentJson(
          jsonEncode(_hostContentJson(['su-1'])),
        );
        // The catalog rides the messages stream; the ValueNotifier mirror is
        // not maintained by the shell (host app state, not transport state).
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(client.remoteCatalog.value, isEmpty);

        await client.disconnect();
        expect(client.remoteCatalog.value, isEmpty);
      });
    });

    // -----------------------------------------------------------------------
    // Session mode updates
    // -----------------------------------------------------------------------
    group('session mode', () {
      test('SessionModeChange updates arrive on the messages stream',
          () async {
        await server.start(port: 0);

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        final modes = <SessionMode>[];
        final sub = client.messages.listen((m) {
          if (m is SessionModeChange) modes.add(m.mode);
        });

        await server.startListenTogether();
        await server.endSessionMode();
        await Future<void>.delayed(const Duration(milliseconds: 300));

        expect(modes, containsAll([SessionMode.listenTogether, SessionMode.normal]));

        await sub.cancel();
        await client.disconnect();
      });
    });

    // -----------------------------------------------------------------------
    // Unrecognized message handling
    // -----------------------------------------------------------------------
    group('unrecognized messages', () {
      test('ignores messages with unknown type and stays connected',
          () async {
        await server.start(port: 0);

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        final received = <SharingMessage>[];
        final sub = client.messages.listen(received.add);

        // A future protocol message the current parser does not know.
        await rust.broadcastToClients(
          messageJson: jsonEncode({'type': 'future_thing', 'payload': 1}),
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));

        // A known broadcast right after still arrives: the unknown type was
        // skipped without breaking the stream.
        await server.startListenTogether();
        await Future<void>.delayed(const Duration(milliseconds: 300));

        expect(
          received.whereType<SessionModeChange>(),
          isNotEmpty,
        );
        expect(
          client.connectionState.value,
          equals(ConnectionState.connected),
        );

        await sub.cancel();
        await client.disconnect();
      });
    });

    // -----------------------------------------------------------------------
    // Multiple clients
    // -----------------------------------------------------------------------
    group('multiple clients', () {
      test('Dart client and a raw second client both stay connected',
          () async {
        await server.start(port: 0);

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        final rawWs = await connectRawClient('raw-1');
        await waitForSessions((s) => s.length == 2);

        expect(
          client.connectionState.value,
          equals(ConnectionState.connected),
        );

        await rawWs.close();
        await waitForSessions((s) => s.length == 1);
        await client.disconnect();
      });

      test('both clients receive server broadcasts', () async {
        await server.start(port: 0);

        final client = createClient();
        await client.connect(server.beadlineUrl!);

        final peer = await connectRawClient('raw-1');
        await waitForSessions((s) => s.length == 2);

        final dartMessages = <SharingMessage>[];
        final sub = client.messages.listen(dartMessages.add);

        await server.startListenTogether();
        await Future<void>.delayed(const Duration(milliseconds: 400));

        expect(
          dartMessages.whereType<SessionModeChange>(),
          isNotEmpty,
        );
        expect(
          peer.messages.whereType<SessionModeChange>(),
          isNotEmpty,
        );

        await sub.cancel();
        await peer.close();
        await client.disconnect();
      });
    });
  });
}
