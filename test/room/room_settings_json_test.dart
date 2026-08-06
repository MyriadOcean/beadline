import 'package:beadline/room/room_extensions.dart';
import 'package:beadline/src/rust/api/sharing_api.dart';
import 'package:flutter_test/flutter_test.dart';

/// Locks the `room_settings` wire contract between Rust (camelCase field
/// keys, `enum.name`-compatible values) and Dart `RoomSettingsJson`.
///
/// A mismatch here silently defaults every field on the receiving side:
/// the guest UI would show lyrics mode "off" and empty source selection no
/// matter what the host broadcasts, and a guest's `settings_change` would
/// wipe the host's room settings store with defaults.
void main() {
  group('RoomSettingsJson wire contract', () {
    test('parses a Rust camelCase room_settings broadcast', () {
      final json = {
        'lyricsMode': 'screen',
        'displayMode': 'imageOnly',
        'enableLyricsProgress': true,
        'playbackDeviceRouting': {
          'mode': 'custom',
          'customDeviceIds': ['d1'],
        },
        'defaultParticipantPermissions': {
          'canAddToQueue': true,
          'canSeek': false,
        },
        'activeQueueId': 'q1',
        'countdownDotSize': 30.0,
        'countdownThreshold': 8,
        'countdownDisplaySeconds': 5,
        'nextLyricPreviewThreshold': 12,
        'lyricFadeDelay': 4,
        'skipIntro': true,
        'skipBridge': false,
        'skipOutro': true,
        'breakKeepBeginning': 2,
        'breakKeepEnd': 6,
        'audioMode': 'accompaniment',
        'playbackMode': 'shuffle',
        'sourceSelection': {'audio': 'a1', 'display': 'd2'},
        'volume': 0.65,
        'muted': true,
      };
      final s = RoomSettingsJson.fromJson(json);
      expect(s.lyricsMode, LyricsMode.screen);
      expect(s.displayMode, DisplayMode.imageOnly);
      expect(s.enableLyricsProgress, isTrue);
      expect(s.playbackDeviceRouting.mode, PlaybackRoutingMode.custom);
      expect(s.playbackDeviceRouting.customDeviceIds, ['d1']);
      expect(s.defaultParticipantPermissions.canAddToQueue, isTrue);
      expect(s.defaultParticipantPermissions.canSeek, isFalse);
      expect(s.activeQueueId, 'q1');
      expect(s.countdownDotSize, 30.0);
      expect(s.countdownThreshold, 8);
      expect(s.audioMode, 'accompaniment');
      expect(s.sourceSelection['audio'], 'a1');
      expect(s.sourceSelection['display'], 'd2');
      expect(s.volume, 0.65);
      expect(s.muted, isTrue);

      // Roundtrip: what the guest sends must re-parse losslessly.
      final roundtrip = RoomSettingsJson.fromJson(s.toJson());
      expect(roundtrip.lyricsMode, LyricsMode.screen);
      expect(roundtrip.displayMode, DisplayMode.imageOnly);
      expect(roundtrip.sourceSelection, {'audio': 'a1', 'display': 'd2'});
      expect(roundtrip.playbackDeviceRouting.mode, PlaybackRoutingMode.custom);
      expect(roundtrip.playbackDeviceRouting.customDeviceIds, ['d1']);
      expect(roundtrip.defaultParticipantPermissions.canSeek, isFalse);
      expect(roundtrip.activeQueueId, 'q1');
      expect(roundtrip.countdownDotSize, 30.0);
      expect(roundtrip.volume, 0.65);
      expect(roundtrip.muted, isTrue);
    });

    test('missing fields fall back to safe defaults', () {
      final s = RoomSettingsJson.fromJson(const {});
      expect(s.lyricsMode, LyricsMode.off);
      expect(s.displayMode, DisplayMode.enabled);
      expect(s.sourceSelection, isEmpty);
      expect(s.playbackDeviceRouting.mode, PlaybackRoutingMode.hostOnly);
      expect(s.defaultParticipantPermissions.canSeek, isTrue);
      expect(s.activeQueueId, isNull);
      expect(s.volume, 1.0);
      expect(s.muted, isFalse);
    });

    test('unknown enum values degrade to defaults, never throw', () {
      // e.g. an older native lib emitting PascalCase `LyricsMode` values
      // ("Screen") or unknown modes — parsing must not throw.
      final s = RoomSettingsJson.fromJson(const {
        'lyricsMode': 'Screen',
        'displayMode': 'ImageOnly',
        'playbackDeviceRouting': {'mode': 'Custom'},
        'audioMode': 'karaoke',
      });
      expect(s.lyricsMode, LyricsMode.off);
      expect(s.displayMode, DisplayMode.enabled);
      expect(s.playbackDeviceRouting.mode, PlaybackRoutingMode.hostOnly);
      expect(s.audioMode, 'karaoke'); // free-form strings pass through
    });
  });
}
