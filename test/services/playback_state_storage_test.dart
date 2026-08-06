import 'package:beadline/data/playback_state_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlaybackStateStorage', () {
    late PlaybackStateStorage storage;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      storage = PlaybackStateStorage();
    });

    test('saves and restores volume and muted together with playback state',
        () async {
      await storage.savePlaybackState(
        currentSongId: 'song-1',
        currentPositionMs: 5000,
        isPlaying: true,
        audioMode: 'original',
        volume: 0.35,
        muted: true,
      );

      final state = await storage.getPlaybackState();
      expect(state['currentSongId'], 'song-1');
      expect(state['currentPositionMs'], 5000);
      expect(state['isPlaying'], true);
      expect(state['audioMode'], 'original');
      expect(state['volume'], 0.35);
      expect(state['muted'], true);
    });

    test('defaults volume to 1.0 and muted to false when never saved', () async {
      final state = await storage.getPlaybackState();

      expect(state['volume'], 1.0);
      expect(state['muted'], false);
    });

    test('clearPlaybackState keeps volume and mute (user preference)',
        () async {
      await storage.savePlaybackState(
        currentSongId: 'song-1',
        volume: 0.5,
        muted: true,
      );

      await storage.clearPlaybackState();

      final state = await storage.getPlaybackState();
      expect(state['currentSongId'], isNull);
      expect(state['volume'], 0.5);
      expect(state['muted'], true);
    });

    test('round-trips a zero volume', () async {
      await storage.savePlaybackState(volume: 0.0, muted: false);

      final state = await storage.getPlaybackState();
      expect(state['volume'], 0.0);
      expect(state['muted'], false);
    });
  });
}
