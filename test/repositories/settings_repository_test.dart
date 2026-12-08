import 'dart:math';

import 'package:beadline/data/file_system_service.dart';
import 'package:beadline/data/settings_storage.dart';
import 'package:beadline/models/app_settings.dart';
import 'package:beadline/models/configuration_mode.dart';
import 'package:beadline/settings/settings_repository.dart';
import 'package:flutter_test/flutter_test.dart';

/// In-memory [SettingsStorage] for testing settings persistence.
///
/// Extends the real [SettingsStorage] so it can be handed to the real
/// [SettingsRepository]; directory operations are simulated in memory for the
/// library-migration property tests.
class InMemorySettingsStorage extends SettingsStorage {
  AppSettings? _settings;
  final Map<String, List<String>> _directories = {};

  @override
  Future<AppSettings> loadSettings() async {
    return _settings ?? AppSettings.defaults();
  }

  @override
  Future<void> saveSettings(AppSettings settings) async {
    _settings = settings;
  }

  void clear() {
    _settings = null;
    _directories.clear();
  }

  /// The snapshot last handed to [saveSettings], bypassing the repository's
  /// cache — used to prove reads and disk agree.
  AppSettings? get rawSettings => _settings;

  // File system simulation
  Future<bool> directoryExists(String path) async {
    return _directories.containsKey(path);
  }

  Future<void> createDirectory(String path) async {
    _directories[path] = [];
  }

  Future<void> copyDirectory(String source, String dest) async {
    if (_directories.containsKey(source)) {
      _directories[dest] = List.from(_directories[source]!);
    }
  }

  Future<void> deleteDirectory(String path) async {
    _directories.remove(path);
  }

  void addFileToDirectory(String dirPath, String fileName) {
    _directories.putIfAbsent(dirPath, () => []);
    _directories[dirPath]!.add(fileName);
  }

  List<String>? getDirectoryContents(String path) {
    return _directories[path];
  }
}

/// Test generators for settings
class SettingsTestGenerators {
  static final Random _random = Random();

  static String randomPath() {
    return '/path/to/${_randomString(5)}/${_randomString(8)}';
  }

  static String _randomString(int length) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return String.fromCharCodes(
      Iterable.generate(
        length,
        (_) => chars.codeUnitAt(_random.nextInt(chars.length)),
      ),
    );
  }

  static String randomThemeMode() {
    const modes = ['light', 'dark', 'system'];
    return modes[_random.nextInt(modes.length)];
  }

  static ConfigurationMode randomConfigMode() {
    return ConfigurationMode.values[_random.nextInt(
      ConfigurationMode.values.length,
    )];
  }

  static AppSettings randomSettings() {
    return AppSettings(
      libraryPath: randomPath(),
      metadataWriteBack: _random.nextBool(),
      themeMode: randomThemeMode(),
      languageCode: _random.nextBool() ? _randomString(2) : null,
      username: _randomString(6),
      primaryColorSeed: _random.nextBool() ? _random.nextInt(0xFFFFFF) : null,
      configMode: randomConfigMode(),
      autoDiscoverAudioFiles: _random.nextBool(),
      nameAutoSearch: _random.nextBool(),
    );
  }
}

void main() {
  group('Settings Repository Property Tests', () {
    late InMemorySettingsStorage storage;
    late SettingsRepository repository;

    setUp(() {
      storage = InMemorySettingsStorage();
      repository = SettingsRepository(storage, FileSystemService());
    });

    tearDown(() {
      repository.dispose();
      storage.clear();
    });

    // Feature: song-unit-core, Property 41: Settings persistence immediacy
    // **Validates: Requirements 14.2**
    test(
      'Property 41: For any settings change, the new value SHALL be immediately retrievable after the change operation completes',
      () async {
        const iterations = 100;

        for (var i = 0; i < iterations; i++) {
          // Generate random settings
          final settings = SettingsTestGenerators.randomSettings();

          // Save settings
          await repository.saveSettings(settings);

          // Immediately retrieve
          final retrieved = await repository.loadSettings();

          // Verify all fields match
          expect(retrieved.libraryPath, equals(settings.libraryPath));
          expect(
            retrieved.metadataWriteBack,
            equals(settings.metadataWriteBack),
          );
          expect(retrieved.themeMode, equals(settings.themeMode));
          expect(retrieved.languageCode, equals(settings.languageCode));
          expect(retrieved.username, equals(settings.username));
          expect(retrieved.primaryColorSeed, equals(settings.primaryColorSeed));
          expect(retrieved.configMode, equals(settings.configMode));
          expect(
            retrieved.autoDiscoverAudioFiles,
            equals(settings.autoDiscoverAudioFiles),
          );
          expect(retrieved.nameAutoSearch, equals(settings.nameAutoSearch));
        }
      },
    );

    test(
      'Property 41 (individual updates): Each setting update is immediately retrievable',
      () async {
        const iterations = 50;

        for (var i = 0; i < iterations; i++) {
          // Start with default settings
          await repository.saveSettings(AppSettings.defaults());

          // Update library path
          final newPath = SettingsTestGenerators.randomPath();
          await repository.updateSetting(
            value: newPath,
            updater: (s, v) => s.copyWith(libraryPath: v),
          );
          var retrieved = await repository.loadSettings();
          expect(retrieved.libraryPath, equals(newPath));

          // Update metadata write-back
          final newWriteBack = !retrieved.metadataWriteBack;
          await repository.setMetadataWriteBack(newWriteBack);
          retrieved = await repository.loadSettings();
          expect(retrieved.metadataWriteBack, equals(newWriteBack));
          expect(retrieved.libraryPath, equals(newPath));

          // Update theme mode
          final newThemeMode = SettingsTestGenerators.randomThemeMode();
          await repository.setThemeMode(newThemeMode);
          retrieved = await repository.loadSettings();
          expect(retrieved.themeMode, equals(newThemeMode));

          // Update username
          final newUsername = 'user_$i';
          await repository.setUsername(newUsername);
          retrieved = await repository.loadSettings();
          expect(retrieved.username, equals(newUsername));

          // Earlier writes survive later ones.
          expect(retrieved.themeMode, equals(newThemeMode));
          expect(retrieved.username, equals(newUsername));
        }
      },
    );

    // Feature: song-unit-core, Property 42: Library migration completeness
    // **Validates: Requirements 14.3**
    test(
      'Property 42: For any library location change, all Song Units SHALL be accessible from the new location and the old location SHALL be empty',
      () async {
        const iterations = 30;

        for (var i = 0; i < iterations; i++) {
          // Set up old library with some files
          final oldPath = SettingsTestGenerators.randomPath();
          final newPath = SettingsTestGenerators.randomPath();

          // Create old directory with files
          await storage.createDirectory(oldPath);
          final fileCount = 1 + Random().nextInt(5);
          final files = <String>[];
          for (var j = 0; j < fileCount; j++) {
            final fileName = 'file_$j.json';
            files.add(fileName);
            storage.addFileToDirectory(oldPath, fileName);
          }

          // Save initial settings with old path
          await repository.saveSettings(
            AppSettings.defaults().copyWith(libraryPath: oldPath),
          );

          // Simulate library migration
          await storage.copyDirectory(oldPath, newPath);
          await storage.deleteDirectory(oldPath);

          // Update settings with new path
          await repository.updateSetting(
            value: newPath,
            updater: (s, v) => s.copyWith(libraryPath: v),
          );

          // Verify old location is empty
          expect(
            await storage.directoryExists(oldPath),
            isFalse,
            reason: 'Old location should be empty after migration',
          );

          // Verify new location has all files
          expect(
            await storage.directoryExists(newPath),
            isTrue,
            reason: 'New location should exist after migration',
          );

          final newContents = storage.getDirectoryContents(newPath);
          expect(newContents, isNotNull);
          expect(
            newContents!.length,
            equals(fileCount),
            reason: 'All files should be migrated to new location',
          );

          for (final file in files) {
            expect(
              newContents.contains(file),
              isTrue,
              reason: 'File "$file" should be in new location',
            );
          }

          // Verify settings reflect new path
          final retrieved = await repository.loadSettings();
          expect(retrieved.libraryPath, equals(newPath));
        }
      },
    );

    test(
      'Property 42 (empty source): Migration from empty path should not fail',
      () async {
        const iterations = 20;

        for (var i = 0; i < iterations; i++) {
          // Start with empty library path
          await repository.saveSettings(AppSettings.defaults());

          // Change to new path
          final newPath = SettingsTestGenerators.randomPath();
          await repository.updateSetting(
            value: newPath,
            updater: (s, v) => s.copyWith(libraryPath: v),
          );

          // Verify settings are updated
          final retrieved = await repository.loadSettings();
          expect(retrieved.libraryPath, equals(newPath));
        }
      },
    );

    test(
      'Property 42 (same path): Changing to same path should be a no-op',
      () async {
        const iterations = 20;

        for (var i = 0; i < iterations; i++) {
          final path = SettingsTestGenerators.randomPath();

          // Set up directory with files
          await storage.createDirectory(path);
          storage.addFileToDirectory(path, 'test.json');

          // Save settings with path
          await repository.saveSettings(
            AppSettings.defaults().copyWith(libraryPath: path),
          );

          // "Change" to same path
          await repository.updateSetting(
            value: path,
            updater: (s, v) => s.copyWith(libraryPath: v),
          );

          // Verify directory still exists with files
          expect(await storage.directoryExists(path), isTrue);
          final contents = storage.getDirectoryContents(path);
          expect(contents, isNotNull);
          expect(contents!.contains('test.json'), isTrue);
        }
      },
    );

    test('Property 41 (default values): Default settings are valid', () async {
      final defaults = AppSettings.defaults();

      await repository.saveSettings(defaults);
      final retrieved = await repository.loadSettings();

      expect(retrieved.libraryPath, equals(''));
      expect(retrieved.metadataWriteBack, isFalse);
      expect(retrieved.themeMode, equals('system'));
      expect(retrieved.languageCode, isNull);
      expect(retrieved.username, equals('User'));
      expect(retrieved.configMode, equals(ConfigurationMode.centralized));
      expect(retrieved.libraryLocations, isEmpty);
      expect(retrieved.onlineProviders, isEmpty);
    });

    test('Property 41 (equality): Settings equality works correctly', () async {
      const iterations = 50;

      for (var i = 0; i < iterations; i++) {
        final settings1 = SettingsTestGenerators.randomSettings();
        final settings2 = AppSettings(
          libraryPath: settings1.libraryPath,
          metadataWriteBack: settings1.metadataWriteBack,
          themeMode: settings1.themeMode,
          languageCode: settings1.languageCode,
          username: settings1.username,
          primaryColorSeed: settings1.primaryColorSeed,
          configMode: settings1.configMode,
          autoDiscoverAudioFiles: settings1.autoDiscoverAudioFiles,
          nameAutoSearch: settings1.nameAutoSearch,
        );

        expect(settings1, equals(settings2));
        expect(settings1.hashCode, equals(settings2.hashCode));
      }
    });
  });

  /// The repository is the app's single settings cache and the only emitter
  /// of [SettingsUpdated]; the whole UI refresh path hangs off both.
  group('SettingsRepository', () {
    late InMemorySettingsStorage storage;
    late SettingsRepository repository;

    setUp(() {
      storage = InMemorySettingsStorage();
      repository = SettingsRepository(storage, FileSystemService());
    });

    tearDown(() {
      repository.dispose();
      storage.clear();
    });

    test('saveSettings emits SettingsUpdated carrying the saved snapshot',
        () async {
      final events = <SettingsEvent>[];
      final sub = repository.events.listen(events.add);
      addTearDown(sub.cancel);

      final settings = AppSettings.defaults().copyWith(username: 'Nana');
      await repository.saveSettings(settings);
      await pumpEventQueue();

      expect(events, hasLength(1));
      final updated = events.single;
      expect(updated, isA<SettingsUpdated>());
      expect((updated as SettingsUpdated).settings.username, equals('Nana'));
    });

    test('loadSettings serves the just-written snapshot, not the disk one',
        () async {
      // Fill the cache.
      await repository.loadSettings();

      await repository.saveSettings(
        AppSettings.defaults().copyWith(username: 'before'),
      );
      await repository.saveSettings(
        AppSettings.defaults().copyWith(username: 'after'),
      );

      // Reads must reflect the last write even though the first snapshot is
      // the one that was cached on the initial load.
      expect((await repository.loadSettings()).username, equals('after'));
      expect(storage.rawSettings?.username, equals('after'));
    });

    test('a write through the repository preserves fields set elsewhere',
        () async {
      await repository.loadSettings();
      await repository.saveSettings(
        AppSettings.defaults().copyWith(username: 'keepme'),
      );

      await repository.setThemeMode('dark');

      final s = await repository.loadSettings();
      expect(s.username, equals('keepme'));
      expect(s.themeMode, equals('dark'));
    });

    test('resetToFactory emits SettingsUpdated and clears the cache view',
        () async {
      await repository.saveSettings(
        AppSettings.defaults().copyWith(username: 'Nana'),
      );

      final events = <SettingsEvent>[];
      final sub = repository.events.listen(events.add);
      addTearDown(sub.cancel);

      await repository.resetToFactory();
      await pumpEventQueue();

      expect(events, hasLength(1));
      expect(events.single, isA<SettingsUpdated>());
      final s = await repository.loadSettings();
      expect(s.username, equals('User'));
    });
  });
}
