/// Task 3.2: Property test for SharingMessage serialization round-trip
///
/// **Feature: library-sharing, Property 18: Protocol message serialization round-trip**
/// **Validates: Requirements 12.2, 12.5**
library;

import 'dart:math';

import 'package:beadline/models/sharing_protocol.dart';
import 'package:beadline/models/sharing_session.dart';
import 'package:beadline/room/room_content.dart';
import 'package:flutter_test/flutter_test.dart';

/// Generator helpers for SharingMessage property tests.
class _Generators {
  static final Random _random = Random();

  static const _alphaChars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';

  /// Generate a random alphanumeric string of length [minLen]..[maxLen].
  static String randomString({int minLen = 1, int maxLen = 20}) {
    final length = minLen + _random.nextInt(maxLen - minLen + 1);
    return String.fromCharCodes(
      Iterable.generate(
        length,
        (_) => _alphaChars.codeUnitAt(_random.nextInt(_alphaChars.length)),
      ),
    );
  }

  /// Generate a random version string like "1.0", "2.3".
  static String randomVersion() {
    return '${_random.nextInt(10)}.${_random.nextInt(10)}';
  }

  /// Generate a random ISO 8601 timestamp string.
  static String randomTimestamp() {
    final year = 2020 + _random.nextInt(6);
    final month = 1 + _random.nextInt(12);
    final day = 1 + _random.nextInt(28);
    final hour = _random.nextInt(24);
    final minute = _random.nextInt(60);
    final second = _random.nextInt(60);
    return '${year.toString().padLeft(4, '0')}-'
        '${month.toString().padLeft(2, '0')}-'
        '${day.toString().padLeft(2, '0')}T'
        '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}:'
        '${second.toString().padLeft(2, '0')}Z';
  }

  /// Generate a random non-negative int (for positionMs, etc.).
  static int randomPositiveInt() => _random.nextInt(1000000);

  /// Generate a random boolean.
  static bool randomBool() => _random.nextBool();

  /// Generate a random list of simple JSON maps (for songUnits, entries).
  static List<Map<String, dynamic>> randomJsonMapList({
    int minLen = 0,
    int maxLen = 5,
  }) {
    final length = minLen + _random.nextInt(maxLen - minLen + 1);
    return List.generate(length, (_) => randomJsonMap());
  }

  /// Generate a random simple JSON map with string/int/bool values.
  static Map<String, dynamic> randomJsonMap() {
    final entryCount = 1 + _random.nextInt(4);
    final map = <String, dynamic>{};
    for (var i = 0; i < entryCount; i++) {
      final key = randomString(minLen: 2, maxLen: 8);
      // Use only JSON-safe primitive types to ensure round-trip fidelity
      switch (_random.nextInt(3)) {
        case 0:
          map[key] = randomString(maxLen: 10);
        case 1:
          map[key] = _random.nextInt(10000);
        case 2:
          map[key] = _random.nextBool();
      }
    }
    return map;
  }

  /// Generate a random QueueChangeAction.
  static QueueChangeAction randomQueueChangeAction() {
    return QueueChangeAction
        .values[_random.nextInt(QueueChangeAction.values.length)];
  }

  /// Generate a random PlaybackActionType.
  static PlaybackActionType randomPlaybackActionType() {
    return PlaybackActionType
        .values[_random.nextInt(PlaybackActionType.values.length)];
  }

  /// Generate a random SessionMode.
  static SessionMode randomSessionMode() {
    return SessionMode.values[_random.nextInt(SessionMode.values.length)];
  }

  /// Generate a random SharingMessage from one of the 23 variants.
  static SharingMessage randomMessage() {
    final variant = _random.nextInt(23);
    switch (variant) {
      case 0:
        return HandshakeRequest(
          version: randomVersion(),
          deviceName: randomString(),
          deviceId: randomString(),
        );
      case 1:
        return HandshakeAck(
          version: randomVersion(),
          sessionToken: randomString(),
        );
      case 2:
        return ConnectionDenied(reason: randomString());
      case 3:
        return const RoomContentRequestMessage();
      case 4:
        return RoomContentMessage(
          RoomContent(revision: randomPositiveInt()),
        );
      case 5:
        return RoomContentMessage(
          RoomContent(revision: randomPositiveInt()),
        );
      case 6:
        return QueueChange(
          queueId: randomString(),
          action: randomQueueChangeAction(),
          entries: randomJsonMapList(),
          timestamp: randomTimestamp(),
        );
      case 7:
        return QueueSync(
          queueId: randomString(),
          entries: randomJsonMapList(),
        );
      case 8:
        return PlaybackSync(
          songUnitId: randomString(),
          positionMs: randomPositiveInt(),
          durationMs: randomPositiveInt(),
          isPlaying: randomBool(),
          queueIndex: randomPositiveInt(),
          timestamp: randomTimestamp(),
        );
      case 9:
        return PlaybackAction(
          action: randomPlaybackActionType(),
          positionMs: randomBool() ? randomPositiveInt() : null,
        );
      case 10:
        return Heartbeat(timestamp: randomTimestamp());
      case 11:
        return HeartbeatAck(timestamp: randomTimestamp());
      case 12:
        return SessionModeChange(mode: randomSessionMode());
      case 13:
        return const QueueRequest();
      case 14:
        return const PlaybackRequest();
      case 15:
        return CastStatusSync(
          active: randomBool(),
          deviceName: randomBool() ? randomString() : null,
          phase: randomString(),
          playerState: randomBool() ? randomString() : null,
          positionMs: randomPositiveInt(),
          durationMs: randomPositiveInt(),
          isPlaying: randomBool(),
          timestamp: randomTimestamp(),
        );
      case 16:
        return RoomSettingsBroadcast(settingsJson: randomJsonMap());
      case 17:
        return SettingsChange(settingsJson: randomJsonMap());
      case 18:
        return PermissionsUpdate(
          deviceId: randomString(),
          permissionsJson: randomJsonMap(),
        );
      case 19:
        return PlaybackRoutingUpdate(routingJson: randomJsonMap());
      case 20:
        return ParticipantJoined(
          deviceId: randomString(),
          deviceName: randomString(),
        );
      case 21:
        return ParticipantLeft(deviceId: randomString());
      case 22:
        return ParticipantList(participantsJson: randomJsonMapList());
      default:
        // Should never happen, but fallback to a room content request.
        return const RoomContentRequestMessage();
    }
  }
}

void main() {
  group('SharingMessage Round-Trip Property Tests (Task 3.2)', () {
    // ========================================================================
    // Feature: library-sharing, Property 18: Protocol message serialization
    // round-trip
    // **Validates: Requirements 12.2, 12.5**
    //
    // For any valid SharingMessage variant, serializing to JSON via toJson()
    // and deserializing back via SharingMessage.fromJson() should produce a
    // semantically equivalent message with the same type field and all data
    // fields preserved.
    // ========================================================================
    test(
      'Property 18: Protocol message round-trip —fromJson(toJson()) produces equivalent message',
      () {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          final original = _Generators.randomMessage();

          // Serialize to JSON
          final json = original.toJson();

          // Deserialize back
          final deserialized = SharingMessage.fromJson(json);

          // fromJson returns nullable —must not be null for valid messages
          expect(
            deserialized,
            isNotNull,
            reason:
                'Iteration $i: fromJson should not return null for a valid '
                '${original.type} message. JSON: $json',
          );

          // Type field must survive the round trip
          expect(
            deserialized!.type,
            equals(original.type),
            reason:
                'Iteration $i: type should survive round trip '
                '(original type: "${original.type}", '
                'deserialized type: "${deserialized.type}")',
          );

          // Full equality check —all data fields preserved
          expect(
            deserialized,
            equals(original),
            reason:
                'Iteration $i: full equality should hold after round trip '
                'for ${original.type}. '
                'Original: $original, '
                'Deserialized: $deserialized',
          );
        }
      },
    );

    // Ensure every variant is exercised at least once by generating each
    // variant deterministically.
    test(
      'Property 18: All 23 message variants survive round-trip',
      () {
        final messages = <SharingMessage>[
          HandshakeRequest(
            version: _Generators.randomVersion(),
            deviceName: _Generators.randomString(),
            deviceId: _Generators.randomString(),
          ),
          HandshakeAck(
            version: _Generators.randomVersion(),
            sessionToken: _Generators.randomString(),
          ),
          ConnectionDenied(reason: _Generators.randomString()),
          const RoomContentRequestMessage(),
          const QueueRequest(),
          const PlaybackRequest(),
          RoomContentMessage(
            RoomContent(revision: _Generators.randomPositiveInt()),
          ),
          RoomContentMessage(
            RoomContent(revision: _Generators.randomPositiveInt()),
          ),
          QueueChange(
            queueId: _Generators.randomString(),
            action: _Generators.randomQueueChangeAction(),
            entries: _Generators.randomJsonMapList(),
            timestamp: _Generators.randomTimestamp(),
          ),
          QueueSync(
            queueId: _Generators.randomString(),
            entries: _Generators.randomJsonMapList(),
          ),
          PlaybackSync(
            songUnitId: _Generators.randomString(),
            positionMs: _Generators.randomPositiveInt(),
            durationMs: _Generators.randomPositiveInt(),
            isPlaying: _Generators.randomBool(),
            queueIndex: _Generators.randomPositiveInt(),
            timestamp: _Generators.randomTimestamp(),
          ),
          CastStatusSync(
            active: _Generators.randomBool(),
            deviceName: _Generators.randomString(),
            phase: _Generators.randomString(),
            playerState: _Generators.randomString(),
            positionMs: _Generators.randomPositiveInt(),
            durationMs: _Generators.randomPositiveInt(),
            isPlaying: _Generators.randomBool(),
            timestamp: _Generators.randomTimestamp(),
          ),
          PlaybackAction(
            action: _Generators.randomPlaybackActionType(),
            positionMs: _Generators.randomPositiveInt(),
          ),
          Heartbeat(timestamp: _Generators.randomTimestamp()),
          HeartbeatAck(timestamp: _Generators.randomTimestamp()),
          SessionModeChange(mode: _Generators.randomSessionMode()),
          RoomSettingsBroadcast(
            settingsJson: _Generators.randomJsonMap(),
          ),
          SettingsChange(
            settingsJson: _Generators.randomJsonMap(),
          ),
          PermissionsUpdate(
            deviceId: _Generators.randomString(),
            permissionsJson: _Generators.randomJsonMap(),
          ),
          PlaybackRoutingUpdate(
            routingJson: _Generators.randomJsonMap(),
          ),
          ParticipantJoined(
            deviceId: _Generators.randomString(),
            deviceName: _Generators.randomString(),
          ),
          ParticipantLeft(deviceId: _Generators.randomString()),
          ParticipantList(
            participantsJson: _Generators.randomJsonMapList(),
          ),
        ];

        // Also test PlaybackAction with null positionMs
        messages.add(
          PlaybackAction(
            action: _Generators.randomPlaybackActionType(),
          ),
        );

        for (final original in messages) {
          final json = original.toJson();
          final deserialized = SharingMessage.fromJson(json);

          expect(
            deserialized,
            isNotNull,
            reason:
                'fromJson should not return null for valid '
                '${original.type} message',
          );

          expect(
            deserialized!.type,
            equals(original.type),
            reason:
                'type should survive round trip for ${original.type}',
          );

          expect(
            deserialized,
            equals(original),
            reason:
                'Full equality should hold for ${original.type}. '
                'Original: $original, Deserialized: $deserialized',
          );
        }
      },
    );
  });
}
