import 'package:beadline/models/sharing_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CastStatusSync', () {
    test('round-trips through JSON with all fields', () {
      const sync = CastStatusSync(
        active: true,
        deviceName: 'Living Room TV',
        phase: 'playing',
        playerState: 'PLAYING',
        positionMs: 12345,
        durationMs: 300000,
        isPlaying: true,
        timestamp: '2026-08-10T00:00:00.000Z',
      );
      final decoded =
          SharingMessage.fromJson(sync.toJson()) as CastStatusSync?;
      expect(decoded, isNotNull);
      expect(decoded, sync);
      expect(decoded!.type, 'cast_status_sync');
    });

    test('parse tolerates omitted optional fields (serde skip_serializing)', () {
      // The Rust side omits `deviceName`/`playerState` while idle, exactly
      // like a fresh `CastStatusSync { active: false }`.
      final decoded = SharingMessage.fromJson(const {
        'type': 'cast_status_sync',
        'active': false,
        'phase': 'idle',
        'positionMs': 0,
        'durationMs': 0,
        'isPlaying': false,
        'timestamp': '',
      }) as CastStatusSync?;
      expect(decoded, isNotNull);
      expect(decoded!.active, isFalse);
      expect(decoded.deviceName, isNull);
      expect(decoded.phase, 'idle');
      expect(decoded.playerState, isNull);
      expect(decoded.positionMs, 0);
    });

    test('matches the Rust wire shape (snake-case type tag)', () {
      const sync = CastStatusSync(
        active: true,
        phase: 'buffering',
        positionMs: 0,
        durationMs: 0,
        isPlaying: false,
        timestamp: 't',
      );
      expect(sync.toJson()['type'], 'cast_status_sync');
      expect(sync.toJson().keys, isNot(contains('deviceName')));
      expect(sync.toJson().keys, isNot(contains('playerState')));
    });
  });
}
