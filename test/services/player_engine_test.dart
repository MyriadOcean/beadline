import 'dart:async';

import 'package:beadline/models/display_mode.dart';
import 'package:beadline/models/playback_preferences.dart';
import 'package:beadline/models/song_unit.dart';
import 'package:beadline/models/source.dart';
import 'package:beadline/models/source_collection.dart';
import 'package:beadline/models/source_origin.dart';
import 'package:beadline/player/platform_media_player.dart';
import 'package:beadline/player/player_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../models/test_generators.dart';
import 'fake_playback_policy.dart';

void main() {
  // The Rust policy is not loadable under `flutter test`; the oracle mirrors
  // the rules pinned by `crates/beadline-core/src/playback.rs`.
  PlayerEngine.policyFactory = () => const FakePlaybackPolicy();
  group('PlayerEngine Property Tests', () {
    late PlayerEngine engine;

    setUp(() {
      engine = PlayerEngine();
    });

    tearDown(() async {
      await engine.dispose();
    });

    // Feature: song-unit-core, Property 6: Audio-accompaniment mutual exclusion
    // *For any* Song Unit with both Audio and Accompaniment sources,
    // at most one SHALL be active for playback at any given time
    // **Validates: Requirements 2.3**
    group('Property 6: Audio-accompaniment mutual exclusion', () {
      test('only one audio type is active at a time', () async {
        // Run 100 iterations with random data
        for (var i = 0; i < 100; i++) {
          final engine = PlayerEngine();

          // Generate a SongUnit with both audio and accompaniment sources
          final audioSources = List.generate(
            TestGenerators.randomInt(1, 3),
            (idx) => TestGenerators.randomAudioSource(priority: idx),
          );
          final accompanimentSources = List.generate(
            TestGenerators.randomInt(1, 3),
            (idx) => TestGenerators.randomAccompanimentSource(priority: idx),
          );

          final sources = SourceCollection(
            audioSources: audioSources,
            accompanimentSources: accompanimentSources,
            displaySources: [TestGenerators.randomDisplaySource()],
          );

          final songUnit = SongUnit(
            id: 'test-$i',
            metadata: TestGenerators.randomMetadata(),
            sources: sources,
            preferences: PlaybackPreferences.defaults(),
          );

          // Play the song unit
          await engine.play(songUnit);

          // Verify mutual exclusion - active source is either audio OR accompaniment
          expect(
            engine.isAudioAccompanimentMutuallyExclusive(),
            isTrue,
            reason: 'Audio and accompaniment should be mutually exclusive',
          );

          // Switch to accompaniment
          await engine.switchToAccompaniment();
          expect(
            engine.isAudioAccompanimentMutuallyExclusive(),
            isTrue,
            reason:
                'After switching to accompaniment, mutual exclusion should hold',
          );

          // Verify active source is accompaniment type
          final activeAfterSwitch = engine.currentState.activeAudioSource;
          expect(
            activeAfterSwitch is AccompanimentSource,
            isTrue,
            reason: 'Active source should be AccompanimentSource after switch',
          );

          // Switch back to original
          await engine.switchToOriginal();
          expect(
            engine.isAudioAccompanimentMutuallyExclusive(),
            isTrue,
            reason:
                'After switching back to original, mutual exclusion should hold',
          );

          // Verify active source is audio type
          final activeAfterOriginal = engine.currentState.activeAudioSource;
          expect(
            activeAfterOriginal is AudioSource,
            isTrue,
            reason:
                'Active source should be AudioSource after switching to original',
          );

          await engine.dispose();
        }
      });
    });

    // Feature: display-mode, Property: Display source filtering by mode
    // *For any* display mode, the active display source SHALL be derived from
    // the mode: disabled/hidden yield no source, image-only yields image
    // sources only, enabled yields any source. Toggling modes while a song is
    // loaded must reload (or clear) the active display source accordingly.
    // **Validates: display-mode requirements**
    group('Display mode source filtering', () {
      test(
        'disabled clears the active source; re-enabling restores it',
        () async {
          final engine = PlayerEngine();
          try {
            final unit = SongUnit(
              id: 'display-mode-toggle',
              metadata: TestGenerators.randomMetadata(),
              sources: SourceCollection(
                audioSources: [TestGenerators.randomAudioSource()],
                accompanimentSources: [],
                displaySources: [TestGenerators.randomDisplaySource()],
              ),
              preferences: PlaybackPreferences.defaults(),
            );

            await engine.play(unit);
            expect(engine.currentState.activeDisplaySource, isNotNull);

            // Disable: the stale source must leave the state, not linger.
            engine.setDisplayMode(DisplayMode.disabled);
            await pumpEventQueue();
            expect(
              engine.currentState.activeDisplaySource,
              isNull,
              reason: 'disabled mode must drop the active display source',
            );

            // Re-enable: the source must come back via reload.
            engine.setDisplayMode(DisplayMode.enabled);
            await pumpEventQueue();
            expect(
              engine.currentState.activeDisplaySource,
              isNotNull,
              reason: 're-enabling display mode must restore the source',
            );
          } finally {
            await engine.dispose();
          }
        },
      );

      test('imageOnly filters video sources out', () async {
        final engine = PlayerEngine();
        try {
          final unit = SongUnit(
            id: 'display-mode-image-only',
            metadata: TestGenerators.randomMetadata(),
            sources: SourceCollection(
              audioSources: [TestGenerators.randomAudioSource()],
              accompanimentSources: [],
              displaySources: [
                TestGenerators.randomVideoDisplaySource(priority: 0),
              ],
            ),
            preferences: PlaybackPreferences.defaults(),
          );

          await engine.play(unit);
          expect(
            (engine.currentState.activeDisplaySource as DisplaySource?)
                ?.displayType,
            DisplayType.video,
          );

          // imageOnly must reject the only (video) source.
          engine.setDisplayMode(DisplayMode.imageOnly);
          await pumpEventQueue();
          expect(engine.currentState.activeDisplaySource, isNull);

          // Back to enabled: the video source returns.
          engine.setDisplayMode(DisplayMode.enabled);
          await pumpEventQueue();
          expect(
            (engine.currentState.activeDisplaySource as DisplaySource?)
                ?.displayType,
            DisplayType.video,
          );
        } finally {
          await engine.dispose();
        }
      });
    });

    // Feature: song-unit-core, Property 7: Source priority ordering preservation
    // *For any* Song Unit with multiple sources of the same type,
    // the user-defined priority order SHALL be maintained and SHALL determine selection order
    // **Validates: Requirements 2.5, 2.6**
    group('Property 7: Source priority ordering preservation', () {
      test('sources are returned in priority order', () async {
        for (var i = 0; i < 100; i++) {
          final engine = PlayerEngine();

          // Generate sources with random priorities
          final numSources = TestGenerators.randomInt(2, 5);
          final priorities = List.generate(
            numSources,
            (_) => TestGenerators.randomInt(0, 100),
          );

          final audioSources = List.generate(
            numSources,
            (idx) =>
                TestGenerators.randomAudioSource(priority: priorities[idx]),
          );

          final displaySources = List.generate(
            numSources,
            (idx) =>
                TestGenerators.randomDisplaySource(priority: priorities[idx]),
          );

          final sources = SourceCollection(
            audioSources: audioSources,
            displaySources: displaySources,
          );

          final songUnit = SongUnit(
            id: 'test-$i',
            metadata: TestGenerators.randomMetadata(),
            sources: sources,
            preferences: PlaybackPreferences.defaults(),
          );

          await engine.play(songUnit);

          // Get sources by priority
          final sortedAudio = engine.getSourcesByPriority(SourceType.audio);
          final sortedDisplay = engine.getSourcesByPriority(SourceType.display);

          // Verify audio sources are sorted by priority
          for (var j = 0; j < sortedAudio.length - 1; j++) {
            expect(
              sortedAudio[j].priority <= sortedAudio[j + 1].priority,
              isTrue,
              reason: 'Audio sources should be sorted by priority (ascending)',
            );
          }

          // Verify display sources are sorted by priority
          for (var j = 0; j < sortedDisplay.length - 1; j++) {
            expect(
              sortedDisplay[j].priority <= sortedDisplay[j + 1].priority,
              isTrue,
              reason:
                  'Display sources should be sorted by priority (ascending)',
            );
          }

          await engine.dispose();
        }
      });
    });

    // Feature: song-unit-core, Property 8: Priority-based source selection
    // *For any* Song Unit with multiple sources of a given type,
    // playback SHALL select the source with the highest priority (lowest priority number)
    // **Validates: Requirements 3.1, 3.2, 3.3**
    group('Property 8: Priority-based source selection', () {
      test('highest priority source is selected for playback', () async {
        for (var i = 0; i < 100; i++) {
          final engine = PlayerEngine();

          // Generate sources with distinct priorities
          final audioSources = [
            TestGenerators.randomAudioSource(priority: 5),
            TestGenerators.randomAudioSource(priority: 1), // Highest priority
            TestGenerators.randomAudioSource(priority: 10),
          ];

          final displaySources = [
            TestGenerators.randomDisplaySource(priority: 3),
            TestGenerators.randomDisplaySource(priority: 0), // Highest priority
            TestGenerators.randomDisplaySource(priority: 7),
          ];

          final hoverSources = [
            TestGenerators.randomHoverSource(priority: 2),
            TestGenerators.randomHoverSource(priority: 8),
            TestGenerators.randomHoverSource(priority: 0), // Highest priority
          ];

          final sources = SourceCollection(
            audioSources: audioSources,
            displaySources: displaySources,
            hoverSources: hoverSources,
          );

          final songUnit = SongUnit(
            id: 'test-$i',
            metadata: TestGenerators.randomMetadata(),
            sources: sources,
            preferences: PlaybackPreferences.defaults(),
          );

          await engine.play(songUnit);

          // Verify highest priority audio source is selected (priority 1)
          expect(
            engine.currentState.activeAudioSource?.priority,
            equals(1),
            reason:
                'Audio source with lowest priority number should be selected',
          );

          // Verify highest priority display source is selected (priority 0)
          expect(
            engine.currentState.activeDisplaySource?.priority,
            equals(0),
            reason:
                'Display source with lowest priority number should be selected',
          );

          // Verify highest priority hover source is selected (priority 0)
          expect(
            engine.currentState.activeHoverSource?.priority,
            equals(0),
            reason:
                'Hover source with lowest priority number should be selected',
          );

          await engine.dispose();
        }
      });
    });

    // Feature: song-unit-core, Property 9: Audio duration authority
    // *For any* Song Unit with sources of inconsistent durations,
    // the Audio Source duration SHALL be used as the authoritative duration for the Song Unit
    // **Validates: Requirements 3.4**
    group('Property 9: Audio duration authority', () {
      test('audio source duration is used as authoritative', () async {
        for (var i = 0; i < 100; i++) {
          final engine = PlayerEngine();

          // Generate sources with different durations
          final audioDuration = Duration(
            seconds: TestGenerators.randomInt(100, 300),
          );
          final displayDuration = Duration(
            seconds: TestGenerators.randomInt(50, 400),
          );
          final accompanimentDuration = Duration(
            seconds: TestGenerators.randomInt(80, 350),
          );

          final audioSource = AudioSource(
            id: 'audio-$i',
            origin: TestGenerators.randomSourceOrigin(),
            priority: 0,
            format: AudioFormat.mp3,
            duration: audioDuration,
          );

          final displaySource = DisplaySource(
            id: 'display-$i',
            origin: TestGenerators.randomSourceOrigin(),
            priority: 0,
            displayType: DisplayType.video,
            duration: displayDuration,
          );

          final accompanimentSource = AccompanimentSource(
            id: 'accompaniment-$i',
            origin: TestGenerators.randomSourceOrigin(),
            priority: 0,
            format: AudioFormat.mp3,
            duration: accompanimentDuration,
          );

          final sources = SourceCollection(
            audioSources: [audioSource],
            displaySources: [displaySource],
            accompanimentSources: [accompanimentSource],
          );

          final songUnit = SongUnit(
            id: 'test-$i',
            metadata: TestGenerators.randomMetadata(),
            sources: sources,
            preferences: PlaybackPreferences.defaults(),
          );

          await engine.play(songUnit);

          // Verify audio duration is used as authoritative
          expect(
            engine.currentState.duration,
            equals(audioDuration),
            reason: 'Audio source duration should be authoritative',
          );

          // Verify that audio duration is used regardless of display/accompaniment durations
          // (We only check that audio is authoritative, not that others are different)

          await engine.dispose();
        }
      });

      test('fallback to other sources when audio has no duration', () async {
        for (var i = 0; i < 100; i++) {
          final engine = PlayerEngine();

          final accompanimentDuration = Duration(
            seconds: TestGenerators.randomInt(100, 300),
          );

          // Audio source without duration
          final audioSource = AudioSource(
            id: 'audio-$i',
            origin: TestGenerators.randomSourceOrigin(),
            priority: 0,
            format: AudioFormat.mp3,
          );

          final accompanimentSource = AccompanimentSource(
            id: 'accompaniment-$i',
            origin: TestGenerators.randomSourceOrigin(),
            priority: 0,
            format: AudioFormat.mp3,
            duration: accompanimentDuration,
          );

          final sources = SourceCollection(
            audioSources: [audioSource],
            accompanimentSources: [accompanimentSource],
          );

          final songUnit = SongUnit(
            id: 'test-$i',
            metadata: TestGenerators.randomMetadata(),
            sources: sources,
            preferences: PlaybackPreferences.defaults(),
          );

          await engine.play(songUnit);

          // When audio has no duration, fallback to accompaniment
          expect(
            engine.currentState.duration,
            equals(accompanimentDuration),
            reason:
                'Should fallback to accompaniment duration when audio has none',
          );

          await engine.dispose();
        }
      });
    });

    // Feature: song-unit-core, Property 10: Playback position preservation during source switching
    // *For any* source switch operation (original →accompaniment, video →image) during playback,
    // the playback position SHALL be maintained within a tolerance of 100ms
    // **Validates: Requirements 3.5, 3.6**
    group('Property 10: Playback position preservation during source switching', () {
      test(
        'position is preserved when switching audio to accompaniment',
        () async {
          for (var i = 0; i < 100; i++) {
            final engine = PlayerEngine();

            final audioSource = TestGenerators.randomAudioSource(priority: 0);
            final accompanimentSource =
                TestGenerators.randomAccompanimentSource(priority: 0);

            final sources = SourceCollection(
              audioSources: [audioSource],
              accompanimentSources: [accompanimentSource],
              displaySources: [TestGenerators.randomDisplaySource()],
            );

            final songUnit = SongUnit(
              id: 'test-$i',
              metadata: TestGenerators.randomMetadata(),
              sources: sources,
              preferences: PlaybackPreferences.defaults(),
            );

            await engine.play(songUnit);

            // Seek to a random position
            final seekPosition = Duration(
              seconds: TestGenerators.randomInt(10, 100),
            );
            await engine.seekTo(seekPosition);

            // Record position before switch
            final positionBeforeSwitch = engine.currentState.position;

            // Switch to accompaniment
            await engine.switchToAccompaniment();

            // Record position after switch
            final positionAfterSwitch = engine.currentState.position;

            // Verify position is preserved within 100ms tolerance
            final difference = (positionAfterSwitch - positionBeforeSwitch)
                .abs();
            expect(
              difference.inMilliseconds <= 100,
              isTrue,
              reason:
                  'Position should be preserved within 100ms tolerance during audio switch. '
                  'Before: ${positionBeforeSwitch.inMilliseconds}ms, '
                  'After: ${positionAfterSwitch.inMilliseconds}ms, '
                  'Difference: ${difference.inMilliseconds}ms',
            );

            await engine.dispose();
          }
        },
      );

      test(
        'position is preserved when switching accompaniment to original',
        () async {
          for (var i = 0; i < 100; i++) {
            final engine = PlayerEngine();

            final audioSource = TestGenerators.randomAudioSource(priority: 0);
            final accompanimentSource =
                TestGenerators.randomAccompanimentSource(priority: 0);

            final sources = SourceCollection(
              audioSources: [audioSource],
              accompanimentSources: [accompanimentSource],
              displaySources: [TestGenerators.randomDisplaySource()],
            );

            final songUnit = SongUnit(
              id: 'test-$i',
              metadata: TestGenerators.randomMetadata(),
              sources: sources,
              preferences: PlaybackPreferences.defaults(),
            );

            await engine.play(songUnit);
            await engine.switchToAccompaniment();

            // Seek to a random position
            final seekPosition = Duration(
              seconds: TestGenerators.randomInt(10, 100),
            );
            await engine.seekTo(seekPosition);

            // Record position before switch
            final positionBeforeSwitch = engine.currentState.position;

            // Switch back to original
            await engine.switchToOriginal();

            // Record position after switch
            final positionAfterSwitch = engine.currentState.position;

            // Verify position is preserved within 100ms tolerance
            final difference = (positionAfterSwitch - positionBeforeSwitch)
                .abs();
            expect(
              difference.inMilliseconds <= 100,
              isTrue,
              reason:
                  'Position should be preserved within 100ms tolerance during switch to original. '
                  'Before: ${positionBeforeSwitch.inMilliseconds}ms, '
                  'After: ${positionAfterSwitch.inMilliseconds}ms, '
                  'Difference: ${difference.inMilliseconds}ms',
            );

            await engine.dispose();
          }
        },
      );

      test('position is preserved when switching display sources', () async {
        for (var i = 0; i < 100; i++) {
          final engine = PlayerEngine();

          final displaySource1 = TestGenerators.randomDisplaySource(
            priority: 0,
          );
          final displaySource2 = TestGenerators.randomDisplaySource(
            priority: 1,
          );

          final sources = SourceCollection(
            audioSources: [TestGenerators.randomAudioSource()],
            displaySources: [displaySource1, displaySource2],
          );

          final songUnit = SongUnit(
            id: 'test-$i',
            metadata: TestGenerators.randomMetadata(),
            sources: sources,
            preferences: PlaybackPreferences.defaults(),
          );

          await engine.play(songUnit);

          // Seek to a random position
          final seekPosition = Duration(
            seconds: TestGenerators.randomInt(10, 100),
          );
          await engine.seekTo(seekPosition);

          // Record position before switch
          final positionBeforeSwitch = engine.currentState.position;

          // Switch display source
          await engine.switchDisplaySource(displaySource2);

          // Record position after switch
          final positionAfterSwitch = engine.currentState.position;

          // Verify position is preserved within 100ms tolerance
          final difference = (positionAfterSwitch - positionBeforeSwitch).abs();
          expect(
            difference.inMilliseconds <= 100,
            isTrue,
            reason:
                'Position should be preserved within 100ms tolerance during display switch. '
                'Before: ${positionBeforeSwitch.inMilliseconds}ms, '
                'After: ${positionAfterSwitch.inMilliseconds}ms, '
                'Difference: ${difference.inMilliseconds}ms',
          );

          await engine.dispose();
        }
      });
    });
  });

  // Audio mode is a priority, not a hard switch: when the selected mode's
  // source is unavailable, playback falls back to the other mode (and vice
  // versa), and the state reflects the effective mode while the preference
  // survives for the next song.
  group('Audio mode priority fallback', () {
    SongUnit unitWith({
      List<AudioSource> audio = const [],
      List<AccompanimentSource> accompaniment = const [],
    }) {
      return SongUnit(
        id: 'fallback-test',
        metadata: TestGenerators.randomMetadata(),
        sources: SourceCollection(
          audioSources: audio,
          accompanimentSources: accompaniment,
          displaySources: const [],
          hoverSources: const [],
        ),
        preferences: PlaybackPreferences.defaults(),
      );
    }

    test(
      'preferred accompaniment falls back to original when unavailable',
      () async {
        final engine = PlayerEngine();
        engine.setPreferredAudioMode(AudioMode.accompaniment);

        final audio = TestGenerators.randomAudioSource(priority: 0);
        await engine.play(unitWith(audio: [audio]));

        expect(engine.currentState.status, isNot(PlaybackStatus.error));
        expect(
          engine.currentState.audioMode,
          AudioMode.original,
          reason: 'No accompaniment source exists, so original must be used',
        );
        expect(
          engine.currentState.activeAudioSource,
          isA<AudioSource>(),
          reason: 'Fallen-back source must be the original audio',
        );
        await engine.dispose();
      },
    );

    test(
      'preferred original falls back to accompaniment when unavailable',
      () async {
        final engine = PlayerEngine();

        final accompaniment = TestGenerators.randomAccompanimentSource(
          priority: 0,
        );
        await engine.play(unitWith(accompaniment: [accompaniment]));

        expect(engine.currentState.status, isNot(PlaybackStatus.error));
        expect(
          engine.currentState.audioMode,
          AudioMode.accompaniment,
          reason: 'No original source exists, so accompaniment must be used',
        );
        expect(
          engine.currentState.activeAudioSource,
          isA<AccompanimentSource>(),
          reason: 'Fallen-back source must be the accompaniment',
        );
        await engine.dispose();
      },
    );

    test('setAudioMode(accompaniment) falls back to original when the '
        'accompaniment fails to load', () async {
      final audio = TestGenerators.randomAudioSource(priority: 0);
      final accompaniment = TestGenerators.randomAccompanimentSource(
        priority: 0,
      );
      final engine = PlayerEngine(
        audioPlayer: _SelectiveFailPlayer({accompaniment.id}),
      );

      await engine.play(
        unitWith(audio: [audio], accompaniment: [accompaniment]),
      );
      expect(engine.currentState.audioMode, AudioMode.original);

      await engine.switchToAccompaniment();

      expect(engine.currentState.status, isNot(PlaybackStatus.error));
      expect(
        engine.currentState.audioMode,
        AudioMode.original,
        reason: 'Accompaniment failed to load, so effective mode is original',
      );
      expect(
        engine.currentState.preferredAudioMode,
        AudioMode.accompaniment,
        reason:
            'The user selection is a priority and must survive the fallback',
      );
      expect(engine.currentState.activeAudioSource, isA<AudioSource>());
      await engine.dispose();
    });

    test('setAudioMode(original) falls back to accompaniment when the '
        'original fails to load', () async {
      final audio = TestGenerators.randomAudioSource(priority: 0);
      final accompaniment = TestGenerators.randomAccompanimentSource(
        priority: 0,
      );
      final engine = PlayerEngine(
        audioPlayer: _SelectiveFailPlayer({audio.id}),
      );

      // Original fails during play() as well: must land on accompaniment.
      await engine.play(
        unitWith(audio: [audio], accompaniment: [accompaniment]),
      );
      expect(engine.currentState.status, isNot(PlaybackStatus.error));
      expect(engine.currentState.audioMode, AudioMode.accompaniment);

      await engine.switchToOriginal();

      expect(engine.currentState.status, isNot(PlaybackStatus.error));
      expect(
        engine.currentState.audioMode,
        AudioMode.accompaniment,
        reason: 'Original failed to load, so effective mode is accompaniment',
      );
      expect(
        engine.currentState.preferredAudioMode,
        AudioMode.original,
        reason:
            'The user selection is a priority and must survive the fallback',
      );
      expect(engine.currentState.activeAudioSource, isA<AccompanimentSource>());
      await engine.dispose();
    });

    test(
      'preference survives a fallback and is honored by the next song',
      () async {
        final audio = TestGenerators.randomAudioSource(priority: 0);
        final accompaniment = TestGenerators.randomAccompanimentSource(
          priority: 0,
        );
        final engine = PlayerEngine(
          audioPlayer: _SelectiveFailPlayer({accompaniment.id}),
        );

        await engine.play(
          unitWith(audio: [audio], accompaniment: [accompaniment]),
        );
        await engine.switchToAccompaniment();
        expect(engine.currentState.audioMode, AudioMode.original);
        expect(engine.currentState.preferredAudioMode, AudioMode.accompaniment);

        // Next song has a loadable accompaniment: the preference must win again.
        final nextAccompaniment = TestGenerators.randomAccompanimentSource(
          priority: 0,
        );
        await engine.play(
          unitWith(audio: [audio], accompaniment: [nextAccompaniment]),
        );

        expect(engine.currentState.status, isNot(PlaybackStatus.error));
        expect(
          engine.currentState.audioMode,
          AudioMode.accompaniment,
          reason: 'Preferred mode must be re-applied when it becomes available',
        );
        expect(
          engine.currentState.activeAudioSource,
          isA<AccompanimentSource>(),
        );
        await engine.dispose();
      },
    );

    test('mode can be switched back and forth even when the selected mode\'s '
        'sources are entirely unavailable', () async {
      final audio = TestGenerators.randomAudioSource(priority: 0);
      final engine = PlayerEngine();

      // Song has NO accompaniment sources at all.
      await engine.play(unitWith(audio: [audio]));

      // Switch to accompaniment: preference registers, playback stays on
      // the original (fallback) — no error.
      await engine.switchToAccompaniment();
      expect(engine.currentState.status, isNot(PlaybackStatus.error));
      expect(engine.currentState.audioMode, AudioMode.original);
      expect(
        engine.currentState.preferredAudioMode,
        AudioMode.accompaniment,
        reason:
            'The priority selection must be changeable even when it cannot '
            'be honored by the current song',
      );

      // Switch back to original: preference registers again.
      await engine.switchToOriginal();
      expect(engine.currentState.status, isNot(PlaybackStatus.error));
      expect(engine.currentState.audioMode, AudioMode.original);
      expect(engine.currentState.preferredAudioMode, AudioMode.original);
      await engine.dispose();
    });

    test(
      'switching to the already-effective mode refreshes the preference',
      () async {
        final audio = TestGenerators.randomAudioSource(priority: 0);
        final engine = PlayerEngine();

        // Preferred accompaniment but only original available: effective mode
        // is original while the preference stays accompaniment.
        engine.setPreferredAudioMode(AudioMode.accompaniment);
        await engine.play(unitWith(audio: [audio]));
        expect(engine.currentState.audioMode, AudioMode.original);
        expect(engine.currentState.preferredAudioMode, AudioMode.accompaniment);

        // Tapping "original" hits the early-return path (already effective)
        // but must still flip the stored preference.
        await engine.switchToOriginal();
        expect(engine.currentState.audioMode, AudioMode.original);
        expect(
          engine.currentState.preferredAudioMode,
          AudioMode.original,
          reason: 'Early-return switch must still update the preference',
        );
        await engine.dispose();
      },
    );
  });

  group('Cast source selection', () {
    test(
      'loadOnly(openPlayers: false) selects without opening local media',
      () async {
        final engine = PlayerEngine();
        final display = TestGenerators.randomDisplaySource(priority: 0);
        final audio = TestGenerators.randomAudioSource(priority: 0);
        final unit = SongUnit(
          id: 'cast-select',
          metadata: TestGenerators.randomMetadata(),
          sources: SourceCollection(
            audioSources: [audio],
            accompanimentSources: const [],
            displaySources: [display],
            hoverSources: const [],
          ),
          preferences: PlaybackPreferences.defaults(),
        );

        await engine.loadOnly(
          unit,
          seekPosition: const Duration(seconds: 2),
          openPlayers: false,
        );

        expect(engine.localPlayersLoaded, isFalse);
        expect(engine.currentState.status, PlaybackStatus.paused);
        expect(engine.currentState.currentUnit?.id, unit.id);
        expect(engine.currentState.activeDisplaySource?.id, display.id);
        expect(engine.currentState.position, const Duration(seconds: 2));
        await engine.dispose();
      },
    );
  });

  group('Single-player routing', () {
    test('a video hosts a separate audio file and owns the clock', () async {
      final audioPlayer = _SelectiveFailPlayer({});
      final videoPlayer = _ExternalHostPlayer();
      final engine = PlayerEngine(
        audioPlayer: audioPlayer,
        videoPlayer: videoPlayer,
      );

      final video = DisplaySource(
        id: 'video-1',
        origin: const LocalFileOrigin('/tmp/movie.mp4'),
        priority: 0,
        displayType: DisplayType.video,
        duration: const Duration(minutes: 4),
        offset: const Duration(seconds: -7),
      );
      final audio = AudioSource(
        id: 'audio-1',
        origin: const LocalFileOrigin('/tmp/song.flac'),
        priority: 0,
        format: AudioFormat.flac,
        duration: const Duration(minutes: 4),
      );

      final unit = SongUnit(
        id: 'unit-1',
        metadata: TestGenerators.randomMetadata(),
        sources: SourceCollection(
          displaySources: [video],
          audioSources: [audio],
        ),
        preferences: PlaybackPreferences.defaults(),
      );

      await engine.play(unit);

      // The audio file went onto the video player's clock, with the delay that
      // maps audio content 0 onto the song timeline (a - d = 0 - (-7s)).
      expect(videoPlayer.attachedUris, ['/tmp/song.flac']);
      expect(videoPlayer.lastDelay, const Duration(seconds: 7));
      // The video owns playback: it is unmuted, the separate player is silent.
      expect(videoPlayer.lastVolume, 1.0);
      expect(audioPlayer.lastVolume, 0.0);

      // Song position = video position + display offset: 10s of video is 3s
      // of song; the duration stays the authoritative audio's.
      videoPlayer.emit(
        const MediaPlayerState(
          status: PlaybackStatus.playing,
          position: Duration(seconds: 10),
          duration: Duration(minutes: 4),
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(engine.currentState.position, const Duration(seconds: 3));
      expect(engine.currentState.duration, const Duration(minutes: 4));

      await engine.dispose();
    });
  });
}

/// Video player mock with the optional external-track capability.
class _ExternalHostPlayer implements PlatformMediaPlayer, ExternalAudioHost {
  final StreamController<MediaPlayerState> _stateController =
      StreamController<MediaPlayerState>.broadcast();
  MediaPlayerState _state = const MediaPlayerState();

  final List<String> attachedUris = [];
  Duration? lastDelay;
  double lastVolume = 1.0;

  @override
  Stream<MediaPlayerState> get stateStream => _stateController.stream;

  @override
  MediaPlayerState get currentState => _state;

  @override
  Duration get position => _state.position;

  @override
  Duration get duration => _state.duration;

  @override
  bool get isPlaying => _state.status == PlaybackStatus.playing;

  @override
  void clearError() {
    _state = MediaPlayerState(status: _state.status);
  }

  @override
  Future<void> load(Source source) async {
    _state = MediaPlayerState(
      status: PlaybackStatus.stopped,
      duration: source.getDuration() ?? const Duration(minutes: 3),
    );
  }

  @override
  Future<void> play() async =>
      _state = _state.copyWith(status: PlaybackStatus.playing);

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> seekTo(Duration position) async {
    _state = _state.copyWith(position: position);
  }

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
  }

  @override
  Future<void> dispose() async {
    await _stateController.close();
  }

  @override
  Future<bool> attachExternalAudio(
    String pathOrUrl, {
    Duration delay = Duration.zero,
  }) async {
    attachedUris.add(pathOrUrl);
    lastDelay = delay;
    return true;
  }

  @override
  Future<void> selectEmbeddedAudio() async {
    lastDelay = Duration.zero;
  }

  @override
  Future<void> setAudioDelay(Duration delay) async {
    lastDelay = delay;
  }

  void emit(MediaPlayerState state) {
    _state = state;
    _stateController.add(state);
  }
}

/// Test player that fails to load any source whose id is in [failIds].
class _SelectiveFailPlayer implements PlatformMediaPlayer {
  _SelectiveFailPlayer(this.failIds);

  final Set<String> failIds;
  final StreamController<MediaPlayerState> _stateController =
      StreamController<MediaPlayerState>.broadcast();
  MediaPlayerState _state = const MediaPlayerState();
  double lastVolume = 1.0;

  @override
  Stream<MediaPlayerState> get stateStream => _stateController.stream;

  @override
  MediaPlayerState get currentState => _state;

  @override
  Duration get position => _state.position;

  @override
  Duration get duration => _state.duration;

  @override
  void clearError() {
    _state = MediaPlayerState(
      status: _state.status,
      position: _state.position,
      duration: _state.duration,
    );
  }

  @override
  bool get isPlaying => _state.status == PlaybackStatus.playing;

  @override
  Future<void> load(Source source) async {
    _state = MediaPlayerState(
      status: failIds.contains(source.id)
          ? PlaybackStatus.error
          : PlaybackStatus.stopped,
      duration: source.getDuration() ?? const Duration(minutes: 3),
    );
  }

  @override
  Future<void> play() async =>
      _state = _state.copyWith(status: PlaybackStatus.playing);

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> seekTo(Duration position) async {}

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
  }

  @override
  Future<void> dispose() async {}
}
