import 'package:beadline/models/sharing_protocol.dart';
import 'package:beadline/models/sharing_session.dart';
import 'package:beadline/models/song_unit.dart';
import 'package:beadline/room/room_content.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SharingMessage.fromJson', () {
    test('returns null for missing type field', () {
      final result = SharingMessage.fromJson({'foo': 'bar'});
      expect(result, isNull);
    });

    test('returns null for unrecognized type', () {
      final result = SharingMessage.fromJson({'type': 'unknown_message'});
      expect(result, isNull);
    });

    test('returns null for empty type string', () {
      final result = SharingMessage.fromJson({'type': ''});
      expect(result, isNull);
    });
  });

  group('HandshakeRequest', () {
    test('constructor sets all fields', () {
      const msg = HandshakeRequest(
        version: '1.0',
        deviceName: 'My Phone',
        deviceId: 'abc123',
      );
      expect(msg.type, 'handshake_request');
      expect(msg.version, '1.0');
      expect(msg.deviceName, 'My Phone');
      expect(msg.deviceId, 'abc123');
    });

    test('toJson produces expected keys', () {
      const msg = HandshakeRequest(
        version: '1.0',
        deviceName: 'My Phone',
        deviceId: 'abc123',
      );
      final json = msg.toJson();
      expect(json['type'], 'handshake_request');
      expect(json['version'], '1.0');
      expect(json['deviceName'], 'My Phone');
      expect(json['deviceId'], 'abc123');
    });

    test('fromJson round-trip', () {
      const original = HandshakeRequest(
        version: '1.0',
        deviceName: 'My Phone',
        deviceId: 'abc123',
      );
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, isA<HandshakeRequest>());
      expect(restored, original);
    });

    test('equality', () {
      const a = HandshakeRequest(
          version: '1.0', deviceName: 'A', deviceId: 'id1');
      const b = HandshakeRequest(
          version: '1.0', deviceName: 'A', deviceId: 'id1');
      const c = HandshakeRequest(
          version: '2.0', deviceName: 'A', deviceId: 'id1');
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
    });
  });

  group('HandshakeAck', () {
    test('includes version field', () {
      const msg = HandshakeAck(version: '1.0', sessionToken: 'tok-123');
      expect(msg.version, '1.0');
      expect(msg.type, 'handshake_ack');
    });

    test('fromJson round-trip', () {
      const original = HandshakeAck(version: '1.0', sessionToken: 'tok-abc');
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, isA<HandshakeAck>());
      expect(restored, original);
    });

    test('equality', () {
      const a = HandshakeAck(version: '1.0', sessionToken: 'tok');
      const b = HandshakeAck(version: '1.0', sessionToken: 'tok');
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });
  });

  group('ConnectionDenied', () {
    test('fromJson round-trip', () {
      const original = ConnectionDenied(reason: 'access_denied');
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, isA<ConnectionDenied>());
      expect(restored, original);
    });

    test('equality', () {
      const a = ConnectionDenied(reason: 'access_denied');
      const b = ConnectionDenied(reason: 'access_denied');
      const c = ConnectionDenied(reason: 'incompatible_version');
      expect(a, b);
      expect(a, isNot(c));
    });
  });

  group('RoomContentRequestMessage', () {
    test('fromJson round-trip', () {
      const original = RoomContentRequestMessage();
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, isA<RoomContentRequestMessage>());
      expect(restored, original);
    });

    test('toJson only contains type', () {
      const msg = RoomContentRequestMessage();
      expect(msg.toJson(), {'type': 'room_content_request'});
    });
  });

  group('RoomContentMessage', () {
    test('fromJson round-trip', () {
      final original = RoomContentMessage(
        RoomContent(
          revision: 7,
          songs: [
            SongUnit.fromJson({
              'id': 'su-001',
              'metadata': {'title': 'Song A'},
              'sources': <String, dynamic>{},
              'preferences': <String, dynamic>{},
            }),
          ],
          playlists: const [
            RoomPlaylist(
              id: 'p-1',
              name: 'List',
              items: [RoomPlaylistItem(songUnitId: 'su-001', order: 0)],
            ),
          ],
        ),
      );
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, isA<RoomContentMessage>());
      expect(restored, original);
      expect(
        (restored as RoomContentMessage).content.playlists.single.name,
        'List',
      );
    });

    test('empty content round-trips', () {
      final original = RoomContentMessage(RoomContent(revision: 0));
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, isA<RoomContentMessage>());
      expect((restored as RoomContentMessage).content.isEmpty, isTrue);
    });

    test('equality is revision-based', () {
      final a = RoomContentMessage(RoomContent(revision: 3));
      final b = RoomContentMessage(RoomContent(revision: 3));
      final c = RoomContentMessage(RoomContent(revision: 4));
      expect(a, b);
      expect(a, isNot(c));
    });
  });

  group('QueueChange', () {
    test('fromJson round-trip with add action', () {
      const original = QueueChange(
        queueId: 'q-1',
        action: QueueChangeAction.add,
        entries: [
          {'id': 'entry-1', 'songUnitId': 'su-001'},
        ],
        timestamp: '2025-01-15T10:30:00Z',
      );
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, isA<QueueChange>());
      expect(restored, original);
    });

    test('fromJson round-trip with remove action', () {
      const original = QueueChange(
        queueId: 'q-1',
        action: QueueChangeAction.remove,
        entries: [
          {'id': 'entry-2'},
        ],
        timestamp: '2025-01-15T10:31:00Z',
      );
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, original);
    });

    test('fromJson round-trip with reorder action', () {
      const original = QueueChange(
        queueId: 'q-1',
        action: QueueChangeAction.reorder,
        entries: [
          {'id': 'entry-1', 'order': 0},
          {'id': 'entry-2', 'order': 1},
        ],
        timestamp: '2025-01-15T10:32:00Z',
      );
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, original);
    });

    test('action enum serializes as string', () {
      const msg = QueueChange(
        queueId: 'q-1',
        action: QueueChangeAction.add,
        entries: [],
        timestamp: '2025-01-15T10:30:00Z',
      );
      expect(msg.toJson()['action'], 'add');
    });
  });

  group('QueueSync', () {
    test('fromJson round-trip', () {
      const original = QueueSync(
        queueId: 'q-1',
        entries: [
          {'id': 'entry-1', 'songUnitId': 'su-001', 'order': 0},
          {'id': 'entry-2', 'songUnitId': 'su-002', 'order': 1},
        ],
      );
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, isA<QueueSync>());
      expect(restored, original);
    });
  });

  group('PlaybackSync', () {
    test('fromJson round-trip', () {
      const original = PlaybackSync(
        songUnitId: 'su-001',
        positionMs: 45000,
        durationMs: 180000,
        isPlaying: true,
        queueIndex: 0,
        timestamp: '2025-01-15T10:30:00Z',
      );
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, isA<PlaybackSync>());
      expect(restored, original);
    });

    test('equality', () {
      const a = PlaybackSync(
        songUnitId: 'su-001',
        positionMs: 45000,
        durationMs: 180000,
        isPlaying: true,
        queueIndex: 0,
        timestamp: '2025-01-15T10:30:00Z',
      );
      const b = PlaybackSync(
        songUnitId: 'su-001',
        positionMs: 45000,
        durationMs: 180000,
        isPlaying: true,
        queueIndex: 0,
        timestamp: '2025-01-15T10:30:00Z',
      );
      const c = PlaybackSync(
        songUnitId: 'su-001',
        positionMs: 46000,
        durationMs: 180000,
        isPlaying: true,
        queueIndex: 0,
        timestamp: '2025-01-15T10:30:00Z',
      );
      expect(a, b);
      expect(a, isNot(c));
    });
  });

  group('PlaybackAction', () {
    test('fromJson round-trip with seek', () {
      const original = PlaybackAction(
        action: PlaybackActionType.seek,
        positionMs: 30000,
      );
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, isA<PlaybackAction>());
      expect(restored, original);
    });

    test('fromJson round-trip without positionMs', () {
      const original = PlaybackAction(action: PlaybackActionType.play);
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, isA<PlaybackAction>());
      expect(restored, original);
    });

    test('positionMs omitted from JSON when null', () {
      const msg = PlaybackAction(action: PlaybackActionType.pause);
      final json = msg.toJson();
      expect(json.containsKey('positionMs'), isFalse);
    });

    test('all action types round-trip', () {
      for (final actionType in PlaybackActionType.values) {
        final original = PlaybackAction(action: actionType);
        final restored = SharingMessage.fromJson(original.toJson());
        expect(restored, original,
            reason: 'Failed for action type: ${actionType.name}');
      }
    });
  });

  group('Heartbeat', () {
    test('fromJson round-trip', () {
      const original = Heartbeat(timestamp: '2025-01-15T10:30:00Z');
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, isA<Heartbeat>());
      expect(restored, original);
    });
  });

  group('HeartbeatAck', () {
    test('fromJson round-trip', () {
      const original = HeartbeatAck(timestamp: '2025-01-15T10:30:00Z');
      final restored = SharingMessage.fromJson(original.toJson());
      expect(restored, isA<HeartbeatAck>());
      expect(restored, original);
    });
  });

  group('SessionModeChange', () {
    test('fromJson round-trip for all modes', () {
      for (final mode in SessionMode.values) {
        final original = SessionModeChange(mode: mode);
        final restored = SharingMessage.fromJson(original.toJson());
        expect(restored, isA<SessionModeChange>());
        expect(restored, original,
            reason: 'Failed for mode: ${mode.name}');
      }
    });

    test('mode serializes as string', () {
      const msg = SessionModeChange(mode: SessionMode.listenTogether);
      expect(msg.toJson()['mode'], 'listenTogether');
    });
  });

  group('all message types dispatch correctly', () {
    final allMessages = <SharingMessage>[
      const HandshakeRequest(version: '1.0', deviceName: 'Phone', deviceId: 'id1'),
      const HandshakeAck(version: '1.0', sessionToken: 'tok-1'),
      const ConnectionDenied(reason: 'access_denied'),
      const RoomContentRequestMessage(),
      const QueueRequest(),
      const PlaybackRequest(),
      RoomContentMessage(RoomContent(revision: 1)),
      RoomContentMessage(RoomContent(revision: 2)),
      const QueueChange(
        queueId: 'q-1',
        action: QueueChangeAction.add,
        entries: [
          {'id': 'e-1'},
        ],
        timestamp: '2025-01-15T10:30:00Z',
      ),
      const QueueSync(queueId: 'q-1', entries: [
        {'id': 'e-1'},
      ]),
      const PlaybackSync(
        songUnitId: 'su-001',
        positionMs: 0,
        durationMs: 0,
        isPlaying: false,
        queueIndex: 0,
        timestamp: '2025-01-15T10:30:00Z',
      ),
      const CastStatusSync(
        active: true,
        deviceName: 'Living Room TV',
        phase: 'playing',
        playerState: 'PLAYING',
        positionMs: 1000,
        durationMs: 180000,
        isPlaying: true,
        timestamp: '2025-01-15T10:30:00Z',
      ),
      const PlaybackAction(action: PlaybackActionType.play),
      const Heartbeat(timestamp: '2025-01-15T10:30:00Z'),
      const HeartbeatAck(timestamp: '2025-01-15T10:30:00Z'),
      const SessionModeChange(mode: SessionMode.normal),
      const RoomSettingsBroadcast(settingsJson: {'lyricMode': 'screen'}),
      const SettingsChange(settingsJson: {'volume': 80}),
      const PermissionsUpdate(
        deviceId: 'dev-1',
        permissionsJson: {'canControlPlayback': true},
      ),
      const PlaybackRoutingUpdate(routingJson: {'device': 'tv'}),
      const ParticipantJoined(deviceId: 'dev-1', deviceName: 'Phone'),
      const ParticipantLeft(deviceId: 'dev-1'),
      const ParticipantList(participantsJson: [
        {'deviceId': 'dev-1'},
      ]),
    ];

    test('all 23 message types round-trip through SharingMessage.fromJson',
        () {
      for (final msg in allMessages) {
        final json = msg.toJson();
        expect(json.containsKey('type'), isTrue,
            reason: '${msg.runtimeType} missing type field');
        final restored = SharingMessage.fromJson(json);
        expect(restored, isNotNull,
            reason: '${msg.runtimeType} returned null from fromJson');
        expect(restored, msg,
            reason: '${msg.runtimeType} round-trip failed');
      }
    });

    test('all 22 message types are covered', () {
      expect(allMessages.length, 23);
      final types = allMessages.map((m) => m.runtimeType).toSet();
      expect(types.length, 22, reason: 'Duplicate message types in test list');
    });
  });
}
