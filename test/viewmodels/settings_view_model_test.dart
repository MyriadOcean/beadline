import 'dart:math';

import 'package:beadline/app/providers.dart';
import 'package:beadline/data/file_system_service.dart';
import 'package:beadline/data/settings_storage.dart';
import 'package:beadline/models/app_settings.dart';
import 'package:beadline/models/lyric_font.dart';
import 'package:beadline/settings/settings_repository.dart';
import 'package:beadline/settings/settings_view_model.dart';
import 'package:beadline/sharing/room_view_model.dart';
import 'package:beadline/src/rust/api/sharing_api.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory [SettingsStorage].
///
/// `SettingsNotifier` reads through the *real* [SettingsRepository] — only the
/// byte store is replaced. The previous version of this suite hand-mocked
/// `SettingsRepository` and drifted until it no longer compiled.
class InMemorySettingsStorage extends SettingsStorage {
  AppSettings _settings = AppSettings.defaults();

  /// When true the next [saveSettings] throws, to exercise rollback paths.
  bool failWrites = false;

  AppSettings get settings => _settings;

  @override
  Future<AppSettings> loadSettings() async => _settings;

  @override
  Future<void> saveSettings(AppSettings settings) async {
    if (failWrites) {
      throw StateError('settings write failed');
    }
    _settings = settings;
  }

  void clear() {
    _settings = AppSettings.defaults();
    failWrites = false;
  }
}

/// A [RoomNotifier] that keeps room settings in memory.
///
/// `SettingsNotifier.build()` reads `roomViewModelProvider`, which otherwise
/// drags in the whole sharing/Rust graph. Only the settings surface is faked;
/// every setter still goes through `RoomSettingsMixin`.
class FakeRoomNotifier extends RoomNotifier {
  RoomSettings _settings = defaultRoomSettings();

  @override
  RoomState build() => const RoomState();

  @override
  RoomSettings get effectiveSettings => _settings;

  @override
  bool get isHosting => true;

  @override
  Future<void> updateRoomSettings(RoomSettings settings) async {
    _settings = settings;
  }
}

/// The same defaults `room_state.dart` seeds the cached room with.
RoomSettings defaultRoomSettings() => const RoomSettings(
      lyricsMode: LyricsMode.off,
      displayMode: DisplayMode.enabled,
      enableLyricsProgress: false,
      countdownDotSize: 20,
      countdownThreshold: 5,
      countdownDisplaySeconds: 3,
      nextLyricPreviewThreshold: 10,
      lyricFadeDelay: 3,
      lyricFontFamily: kBundledLyricFontFamily,
      skipIntro: false,
      skipBridge: false,
      skipOutro: false,
      breakKeepBeginning: 1,
      breakKeepEnd: 5,
      audioMode: 'original',
      playbackMode: 'sequential',
      sourceSelection: {},
      volume: 1,
      muted: false,
      playbackDeviceRouting: PlaybackDeviceRouting(
        mode: PlaybackRoutingMode.hostOnly,
        customDeviceIds: [],
      ),
      guestContentPolicy: GuestContentPolicy.disabled,
      defaultParticipantPermissions: ParticipantPermissions(
        canAddToQueue: true,
        canViewLibrary: true,
        canViewPlaylists: true,
        canControlPlayback: true,
        canSkip: true,
        canSeek: true,
        canRemoveFromQueue: true,
        canRearrangeQueue: true,
        canShuffleQueue: true,
        canUseRemoveAfterPlay: true,
        canProvideLibrary: false,
      ),
    );

/// Test generators for settings tests
class SettingsTestGenerators {
  static final Random _random = Random();

  static String randomString({int minLength = 3, int maxLength = 15}) {
    final length = minLength + _random.nextInt(maxLength - minLength + 1);
    const chars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    return String.fromCharCodes(
      Iterable.generate(
        length,
        (_) => chars.codeUnitAt(_random.nextInt(chars.length)),
      ),
    );
  }

  static String randomPath() {
    return '/path/to/${randomString()}/${randomString()}';
  }

  static String randomThemeMode() {
    const modes = ['light', 'dark', 'system'];
    return modes[_random.nextInt(modes.length)];
  }
}

void main() {
  group('SettingsNotifier Property Tests', () {
    late InMemorySettingsStorage storage;
    late SettingsRepository settingsRepository;
    late ProviderContainer container;
    late SettingsNotifier viewModel;

    setUp(() async {
      storage = InMemorySettingsStorage();
      settingsRepository = SettingsRepository(storage, FileSystemService());
      container = ProviderContainer(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(settingsRepository),
          roomViewModelProvider.overrideWith(FakeRoomNotifier.new),
        ],
      );
      viewModel = container.read(settingsViewModelProvider.notifier);
      await viewModel.loadSettings();
    });

    tearDown(() {
      container.dispose();
      settingsRepository.dispose();
      storage.clear();
    });

    /// Repository writes reach the notifier's state through the
    /// `SettingsUpdated` broadcast, which is delivered asynchronously.
    Future<void> settle() => pumpEventQueue();

    // Feature: song-unit-core, Property 43: Metadata write-back correctness
    // **Validates: Requirements 14.4**
    // Note: tests that the setting persists. Actual file modification is
    // handled by a separate service, not the ViewModel.
    test(
      'Property 43: For any Song Unit with write-back enabled, changes to Built-in Tag values SHALL be reflected in the source file metadata (setting persistence)',
      () async {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          await viewModel.setMetadataWriteBack(true);
          await settle();

          var settings = await settingsRepository.loadSettings();
          expect(
            settings.metadataWriteBack,
            isTrue,
            reason: 'Metadata write-back should be enabled',
          );
          expect(
            viewModel.metadataWriteBack,
            isTrue,
            reason: 'ViewModel should reflect enabled write-back',
          );

          await viewModel.setMetadataWriteBack(false);
          await settle();

          settings = await settingsRepository.loadSettings();
          expect(
            settings.metadataWriteBack,
            isFalse,
            reason: 'Metadata write-back should be disabled',
          );
          expect(
            viewModel.metadataWriteBack,
            isFalse,
            reason: 'ViewModel should reflect disabled write-back',
          );
        }
      },
    );

    // Feature: song-unit-core, Property 44: Metadata write-back disabled invariant
    // **Validates: Requirements 14.5**
    test(
      'Property 44: For any Song Unit with write-back disabled, source file metadata SHALL remain unchanged regardless of tag modifications (setting invariant)',
      () async {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          await viewModel.setMetadataWriteBack(false);
          await settle();

          expect(
            viewModel.metadataWriteBack,
            isFalse,
            reason: 'Write-back should be disabled',
          );

          // Make other settings changes
          await viewModel.setThemeMode(
            Random().nextBool() ? 'light' : 'dark',
          );
          await viewModel.setLanguageCode(SettingsTestGenerators.randomString());
          await settle();

          expect(
            viewModel.metadataWriteBack,
            isFalse,
            reason: 'Write-back should remain disabled after other changes',
          );

          final settings = await settingsRepository.loadSettings();
          expect(
            settings.metadataWriteBack,
            isFalse,
            reason: 'Persisted write-back should remain disabled',
          );
        }
      },
    );

    // Feature: song-unit-core, Property 46: Lyrics off state
    // **Validates: Requirements 13.1**
    //
    // Lyrics mode is a *room* setting now (persisted Rust-side); it no longer
    // lives on `AppSettings`. What must still hold on the Dart side is that a
    // settings.json write cannot disturb it — the two stores are independent.
    test(
      'Property 46: For any system state with lyrics mode set to "off", no lyrics SHALL be displayed in any output (setting correctness)',
      () async {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          await viewModel.setLyricsMode(LyricsMode.off);
          expect(
            viewModel.lyricsMode,
            equals(LyricsMode.off),
            reason: 'Lyrics mode should be off',
          );

          await viewModel.setThemeMode(
            Random().nextBool() ? 'light' : 'dark',
          );
          await settle();

          expect(
            viewModel.lyricsMode,
            equals(LyricsMode.off),
            reason: 'Lyrics mode should remain off after other settings writes',
          );
        }
      },
    );

    test(
      'Property 46 (lyrics off persistence): Lyrics off survives a settings reload',
      () async {
        await viewModel.setLyricsMode(LyricsMode.off);
        expect(viewModel.lyricsMode, equals(LyricsMode.off));

        settingsRepository.clearCache();
        await viewModel.loadSettings();

        expect(viewModel.lyricsMode, equals(LyricsMode.off));
      },
    );

    test('Room-backed display settings round-trip through the notifier',
        () async {
      await viewModel.setLyricsMode(LyricsMode.screen);
      expect(viewModel.lyricsMode, equals(LyricsMode.screen));

      await viewModel.setDisplayMode(DisplayMode.enabled);
      expect(viewModel.displayMode, equals(DisplayMode.enabled));

      await viewModel.setEnableLyricsProgress(true);
      expect(viewModel.enableLyricsProgress, isTrue);

      // Independent room settings do not disturb each other.
      await viewModel.setLyricsMode(LyricsMode.rolling);
      expect(viewModel.lyricsMode, equals(LyricsMode.rolling));
      expect(viewModel.enableLyricsProgress, isTrue);
    });

    // Additional tests for settings persistence
    test(
      'Settings persistence: All settings are immediately retrievable',
      () async {
        const iterations = 50;

        for (var i = 0; i < iterations; i++) {
          final path = SettingsTestGenerators.randomPath();
          final writeBack = Random().nextBool();
          final theme = Random().nextBool() ? 'light' : 'dark';

          await viewModel.updateLibraryPath(path);
          await viewModel.setMetadataWriteBack(writeBack);
          await viewModel.setThemeMode(theme);
          await settle();

          expect(viewModel.libraryPath, equals(path));
          expect(viewModel.metadataWriteBack, equals(writeBack));
          expect(viewModel.themeMode, equals(theme));

          final settings = await settingsRepository.loadSettings();
          expect(settings.libraryPath, equals(path));
          expect(settings.metadataWriteBack, equals(writeBack));
          expect(settings.themeMode, equals(theme));
        }
      },
    );

    test('resetToFactory restores defaults', () async {
      await viewModel.setUsername('Nana');
      await viewModel.setThemeMode('dark');
      await viewModel.setMetadataWriteBack(true);
      await settle();

      await viewModel.resetToFactory();
      await settle();

      expect(viewModel.username, equals('User'));
      expect(viewModel.themeMode, equals('system'));
      expect(viewModel.metadataWriteBack, isFalse);
    });

    test('setAutoDiscoverAudioFiles fires the matching callback', () async {
      final log = <String>[];
      viewModel
        ..setAutoDiscoverCallback(() async => log.add('on'))
        ..setAutoDiscoverDisabledCallback(() async => log.add('off'));

      await viewModel.setAutoDiscoverAudioFiles(true);
      await viewModel.setAutoDiscoverAudioFiles(false);
      await settle();

      expect(log, equals(['on', 'off']));
      expect(viewModel.autoDiscoverAudioFiles, isFalse);
    });

    test('clearError clears a surfaced error', () async {
      storage.failWrites = true;
      await viewModel.setThemeMode('dark');
      await settle();

      expect(viewModel.error, isNotNull);

      viewModel.clearError();
      expect(viewModel.error, isNull);
    });
  });

}
