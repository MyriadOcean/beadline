import 'package:beadline/models/sharing_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2025, 1, 15, 10, 30);

  SharingSession createSession({
    String sessionToken = 'token-abc-123',
    String deviceId = 'device-xyz',
    String deviceName = 'My Phone',
    DateTime? connectedAt,
    SessionMode mode = SessionMode.normal,
    ConnectionState connectionState = ConnectionState.connected,
  }) {
    return SharingSession(
      sessionToken: sessionToken,
      deviceId: deviceId,
      deviceName: deviceName,
      connectedAt: connectedAt ?? now,
      mode: mode,
      connectionState: connectionState,
    );
  }

  group('SharingSession', () {
    test('constructor sets all fields', () {
      final session = createSession();
      expect(session.sessionToken, 'token-abc-123');
      expect(session.deviceId, 'device-xyz');
      expect(session.deviceName, 'My Phone');
      expect(session.connectedAt, now);
      expect(session.mode, SessionMode.normal);
      expect(session.connectionState, ConnectionState.connected);
    });

    group('JSON serialization', () {
      test('toJson produces expected keys and values', () {
        final session = createSession();
        final json = session.toJson();

        expect(json['sessionToken'], 'token-abc-123');
        expect(json['deviceId'], 'device-xyz');
        expect(json['deviceName'], 'My Phone');
        expect(json['connectedAt'], now.toIso8601String());
        expect(json['mode'], 'normal');
        expect(json['connectionState'], 'connected');
      });

      test('fromJson restores equivalent object', () {
        final original = createSession();
        final restored = SharingSession.fromJson(original.toJson());

        expect(restored, original);
      });

      test('round-trip preserves all fields', () {
        final session = createSession(
          sessionToken: 'sess-999',
          deviceId: 'dev-456',
          deviceName: 'Tablet',
          connectedAt: DateTime.utc(2024, 12, 25, 18),
          mode: SessionMode.listenTogether,
          connectionState: ConnectionState.reconnecting,
        );
        final roundTripped = SharingSession.fromJson(session.toJson());

        expect(roundTripped.sessionToken, session.sessionToken);
        expect(roundTripped.deviceId, session.deviceId);
        expect(roundTripped.deviceName, session.deviceName);
        expect(roundTripped.connectedAt, session.connectedAt);
        expect(roundTripped.mode, session.mode);
        expect(roundTripped.connectionState, session.connectionState);
      });

      test('round-trip with ktv mode and disconnected state', () {
        final session = createSession(
          mode: SessionMode.ktv,
          connectionState: ConnectionState.disconnected,
        );
        final roundTripped = SharingSession.fromJson(session.toJson());

        expect(roundTripped, session);
      });

      test('round-trip with connecting state', () {
        final session = createSession(
          connectionState: ConnectionState.connecting,
        );
        final roundTripped = SharingSession.fromJson(session.toJson());

        expect(roundTripped, session);
      });
    });

    group('equality', () {
      test('equal objects are equal', () {
        final a = createSession();
        final b = createSession();
        expect(a, b);
        expect(a.hashCode, b.hashCode);
      });

      test('different sessionToken means not equal', () {
        final a = createSession(sessionToken: 'token-a');
        final b = createSession(sessionToken: 'token-b');
        expect(a, isNot(b));
      });

      test('different deviceId means not equal', () {
        final a = createSession(deviceId: 'dev-a');
        final b = createSession(deviceId: 'dev-b');
        expect(a, isNot(b));
      });

      test('different deviceName means not equal', () {
        final a = createSession(deviceName: 'Phone');
        final b = createSession(deviceName: 'Tablet');
        expect(a, isNot(b));
      });

      test('different connectedAt means not equal', () {
        final a = createSession(connectedAt: now);
        final b = createSession(
          connectedAt: DateTime.utc(2024),
        );
        expect(a, isNot(b));
      });

      test('different mode means not equal', () {
        final a = createSession();
        final b = createSession(mode: SessionMode.ktv);
        expect(a, isNot(b));
      });

      test('different connectionState means not equal', () {
        final a = createSession();
        final b = createSession(connectionState: ConnectionState.disconnected);
        expect(a, isNot(b));
      });
    });

    test('toString contains all fields', () {
      final session = createSession();
      final str = session.toString();
      expect(str, contains('SharingSession'));
      expect(str, contains('token-abc-123'));
      expect(str, contains('device-xyz'));
      expect(str, contains('My Phone'));
      expect(str, contains('SessionMode.normal'));
      expect(str, contains('ConnectionState.connected'));
    });

    test('copyWith replaces specified fields', () {
      final session = createSession();
      final updated = session.copyWith(
        mode: SessionMode.ktv,
        connectionState: ConnectionState.reconnecting,
      );

      expect(updated.sessionToken, session.sessionToken);
      expect(updated.deviceId, session.deviceId);
      expect(updated.deviceName, session.deviceName);
      expect(updated.connectedAt, session.connectedAt);
      expect(updated.mode, SessionMode.ktv);
      expect(updated.connectionState, ConnectionState.reconnecting);
    });

    test('copyWith with no arguments returns equal object', () {
      final session = createSession();
      final copy = session.copyWith();
      expect(copy, session);
    });
  });

  group('SessionMode', () {
    test('has exactly three values', () {
      expect(SessionMode.values.length, 3);
    });

    test('contains expected values', () {
      expect(SessionMode.values, contains(SessionMode.normal));
      expect(SessionMode.values, contains(SessionMode.listenTogether));
      expect(SessionMode.values, contains(SessionMode.ktv));
    });
  });

  group('ConnectionState', () {
    test('has exactly four values', () {
      expect(ConnectionState.values.length, 4);
    });

    test('contains expected values', () {
      expect(ConnectionState.values, contains(ConnectionState.connecting));
      expect(ConnectionState.values, contains(ConnectionState.connected));
      expect(ConnectionState.values, contains(ConnectionState.reconnecting));
      expect(ConnectionState.values, contains(ConnectionState.disconnected));
    });
  });
}
