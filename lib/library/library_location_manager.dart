import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:uuid/uuid.dart';

import '../data/settings_storage.dart';
import '../models/app_settings.dart';
import '../models/beadline_url.dart';
import '../models/configuration_mode.dart';
import '../models/library_location.dart';
import '../models/remote_library_location.dart';
import '../settings/settings_repository.dart';

/// Exception thrown when a library location operation fails
class LibraryLocationException implements Exception {
  const LibraryLocationException(this.message, {this.code});
  final String message;
  final String? code;

  @override
  String toString() => 'LibraryLocationException: $message';
}

/// Manages the list of configured library locations
/// Persists locations to AppSettings via [SettingsRepository]
/// Discovery is automatically triggered when locations are added
///
/// Settings **must** be read and written through [SettingsRepository], never
/// through [SettingsStorage] directly: the repository holds the app's single
/// settings cache and is what emits [SettingsUpdated]. A second cache here
/// would let a location add and an unrelated settings write diverge — the
/// repository would then persist a stale snapshot and silently drop the
/// location. [SettingsStorage] is kept only for the settings *directory*,
/// which the remote-location JSON file lives next to.
class LibraryLocationManager {
  LibraryLocationManager(this._settingsRepository, this._settingsStorage);
  final SettingsRepository _settingsRepository;
  final SettingsStorage _settingsStorage;
  static const Uuid _uuid = Uuid();
  static const String _remoteLocationsFileName = 'remote_locations.json';

  /// Cached remote locations to avoid repeated disk reads
  List<RemoteLibraryLocation>? _cachedRemoteLocations;

  /// Get all configured library locations
  /// Returns locations with updated accessibility status
  Future<List<LibraryLocation>> getLocations() async {
    final settings = await _loadSettings();
    return settings.libraryLocations;
  }

  /// Add a new library location
  /// Validates the path exists and is accessible before adding
  /// Returns the created LibraryLocation
  /// Note: Discovery should be triggered after calling this method
  Future<LibraryLocation> addLocation(String path, {String? name}) async {
    // Validate the path first
    final validationResult = await validateLocation(path);
    if (!validationResult.isValid) {
      throw LibraryLocationException(
        validationResult.error ?? 'Invalid path',
        code: 'INVALID_PATH',
      );
    }

    final settings = await _loadSettings();

    // Check for duplicate path
    final normalizedPath = _normalizePath(path);
    if (settings.libraryLocations.any(
      (loc) => _normalizePath(loc.rootPath) == normalizedPath,
    )) {
      throw const LibraryLocationException(
        'Library location already exists',
        code: 'DUPLICATE_PATH',
      );
    }

    // Create new library location
    final location = LibraryLocation(
      id: _uuid.v4(),
      name: name ?? _generateNameFromPath(path),
      rootPath: normalizedPath,
      isDefault: settings.libraryLocations.isEmpty, // First location is default
      addedAt: DateTime.now().toUtc(),
    );

    // Add to settings and save
    final updatedLocations = [...settings.libraryLocations, location];
    await _saveSettings(settings.copyWith(libraryLocations: updatedLocations));

    return location;
  }

  /// Remove a library location by ID
  /// Does not delete any files, only removes the reference
  Future<void> removeLocation(String id) async {
    final settings = await _loadSettings();

    final locationIndex = settings.libraryLocations.indexWhere(
      (loc) => loc.id == id,
    );

    if (locationIndex == -1) {
      throw const LibraryLocationException(
        'Library location not found',
        code: 'NOT_FOUND',
      );
    }

    final removedLocation = settings.libraryLocations[locationIndex];
    final updatedLocations = [...settings.libraryLocations]
      ..removeAt(locationIndex);

    // If we removed the default location, make the first remaining one default
    if (removedLocation.isDefault && updatedLocations.isNotEmpty) {
      updatedLocations[0] = updatedLocations[0].copyWith(isDefault: true);
    }

    await _saveSettings(settings.copyWith(libraryLocations: updatedLocations));
  }

  /// Set a library location as the default
  Future<void> setDefaultLocation(String id) async {
    final settings = await _loadSettings();

    final locationIndex = settings.libraryLocations.indexWhere(
      (loc) => loc.id == id,
    );

    if (locationIndex == -1) {
      throw const LibraryLocationException(
        'Library location not found',
        code: 'NOT_FOUND',
      );
    }

    // Update all locations: clear existing default, set new default
    final updatedLocations = settings.libraryLocations.map((loc) {
      if (loc.id == id) {
        return loc.copyWith(isDefault: true);
      } else if (loc.isDefault) {
        return loc.copyWith(isDefault: false);
      }
      return loc;
    }).toList();

    await _saveSettings(settings.copyWith(libraryLocations: updatedLocations));
  }

  /// Validate that a path exists, is a directory, and is accessible
  Future<ValidationResult> validateLocation(String path) async {
    try {
      // First check if the path exists at all using FileSystemEntity
      final entityType = FileSystemEntity.typeSync(path);

      if (entityType == FileSystemEntityType.notFound) {
        return const ValidationResult(
          isValid: false,
          error: 'Path does not exist',
          code: 'PATH_NOT_EXISTS',
        );
      }

      // Check if it's a directory (not a file)
      if (entityType != FileSystemEntityType.directory) {
        return const ValidationResult(
          isValid: false,
          error: 'Path is not a directory',
          code: 'NOT_DIRECTORY',
        );
      }

      final directory = Directory(path);

      // Check if directory is readable by listing contents
      try {
        directory.listSync();
      } catch (e) {
        return const ValidationResult(
          isValid: false,
          error: 'Directory is not accessible (permission denied)',
          code: 'PERMISSION_DENIED',
        );
      }

      return const ValidationResult(isValid: true);
    } catch (e) {
      return ValidationResult(
        isValid: false,
        error: 'Failed to validate path: $e',
        code: 'VALIDATION_ERROR',
      );
    }
  }

  /// Refresh accessibility status for all library locations
  /// Updates isAccessible field based on current file system state
  Future<List<LibraryLocation>> refreshAccessibility() async {
    final settings = await _loadSettings();

    final updatedLocations = <LibraryLocation>[];
    for (final location in settings.libraryLocations) {
      final validationResult = await validateLocation(location.rootPath);
      updatedLocations.add(
        location.copyWith(isAccessible: validationResult.isValid),
      );
    }

    await _saveSettings(settings.copyWith(libraryLocations: updatedLocations));
    return updatedLocations;
  }

  /// Get the default library location
  /// Returns null if no locations are configured
  Future<LibraryLocation?> getDefaultLocation() async {
    final settings = await _loadSettings();
    try {
      return settings.libraryLocations.firstWhere((loc) => loc.isDefault);
    } catch (e) {
      // No default found, return first location if available
      return settings.libraryLocations.isNotEmpty
          ? settings.libraryLocations.first
          : null;
    }
  }

  /// Get a library location by ID
  Future<LibraryLocation?> getLocationById(String id) async {
    final settings = await _loadSettings();
    try {
      return settings.libraryLocations.firstWhere((loc) => loc.id == id);
    } catch (e) {
      return null;
    }
  }

  /// Find which library location contains a given path
  /// Returns null if the path is not within any library location
  LibraryLocation? findLocationForPath(
    String absolutePath,
    List<LibraryLocation> locations,
  ) {
    final normalizedPath = _normalizePath(absolutePath);
    for (final location in locations) {
      final normalizedRoot = _normalizePath(location.rootPath);
      if (normalizedPath.startsWith(normalizedRoot)) {
        // Ensure it's actually within the directory, not just a prefix match
        if (normalizedPath == normalizedRoot ||
            normalizedPath.startsWith('$normalizedRoot/')) {
          return location;
        }
      }
    }
    return null;
  }

  /// Update a library location's name
  Future<void> updateLocationName(String id, String newName) async {
    final settings = await _loadSettings();

    final updatedLocations = settings.libraryLocations.map((loc) {
      if (loc.id == id) {
        return loc.copyWith(name: newName);
      }
      return loc;
    }).toList();

    await _saveSettings(settings.copyWith(libraryLocations: updatedLocations));
  }

  /// Update a library location's configuration mode
  Future<void> updateLocationConfigMode(
    String id,
    ConfigurationMode? configMode,
  ) async {
    final settings = await _loadSettings();

    final updatedLocations = settings.libraryLocations.map((loc) {
      if (loc.id == id) {
        return configMode == null
            ? loc.copyWith(configMode: null)
            : loc.copyWith(configMode: configMode);
      }
      return loc;
    }).toList();

    await _saveSettings(settings.copyWith(libraryLocations: updatedLocations));
  }

  // ---------------------------------------------------------------------------
  // Remote library locations
  // ---------------------------------------------------------------------------

  /// Add a new remote library location backed by a `beadline://` URL.
  ///
  /// Returns the created [RemoteLibraryLocation] with a generated UUID.
  Future<RemoteLibraryLocation> addRemoteLocation(
    BeadlineUrl url,
    String name,
  ) async {
    final remoteLocations = await _loadRemoteLocations();

    // Check for duplicate URL
    final urlString = url.toUrlString();
    if (remoteLocations.any(
      (loc) => loc.beadlineUrl.toUrlString() == urlString,
    )) {
      throw const LibraryLocationException(
        'Remote library location already exists',
        code: 'DUPLICATE_URL',
      );
    }

    final location = RemoteLibraryLocation(
      id: _uuid.v4(),
      name: name,
      beadlineUrl: url,
    );

    final updated = [...remoteLocations, location];
    await _saveRemoteLocations(updated);

    return location;
  }

  /// Get all persisted remote library locations.
  Future<List<RemoteLibraryLocation>> getRemoteLocations() async {
    return List.unmodifiable(await _loadRemoteLocations());
  }

  /// Remove a remote library location by its [id].
  ///
  /// Throws [LibraryLocationException] if the ID is not found.
  Future<void> removeRemoteLocation(String id) async {
    final remoteLocations = await _loadRemoteLocations();

    final index = remoteLocations.indexWhere((loc) => loc.id == id);
    if (index == -1) {
      throw const LibraryLocationException(
        'Remote library location not found',
        code: 'NOT_FOUND',
      );
    }

    final updated = [...remoteLocations]..removeAt(index);
    await _saveRemoteLocations(updated);
  }

  // Private helper methods

  Future<AppSettings> _loadSettings() async {
    return _settingsRepository.loadSettings();
  }

  Future<void> _saveSettings(AppSettings settings) async {
    await _settingsRepository.saveSettings(settings);
  }

  /// Normalize a path for consistent comparison
  String _normalizePath(String path) {
    // Remove trailing slashes and normalize
    var normalized = path.replaceAll(RegExp(r'/+$'), '');
    // Handle Windows paths
    normalized = normalized.replaceAll('\\', '/');
    return normalized;
  }

  /// Generate a user-friendly name from a path
  String _generateNameFromPath(String path) {
    final normalized = _normalizePath(path);
    final parts = normalized.split('/');
    // Use the last non-empty part as the name
    for (var i = parts.length - 1; i >= 0; i--) {
      if (parts[i].isNotEmpty) {
        return parts[i];
      }
    }
    return 'Library';
  }

  /// Clear the cached settings (useful for testing)
  void clearCache() {
    _settingsRepository.clearCache();
    _cachedRemoteLocations = null;
  }

  // ---------------------------------------------------------------------------
  // Remote location persistence helpers
  // ---------------------------------------------------------------------------

  Future<String> _remoteLocationsFilePath() async {
    final dir = await _settingsStorage.getSettingsDirectoryPath();
    return path.join(dir, _remoteLocationsFileName);
  }

  Future<List<RemoteLibraryLocation>> _loadRemoteLocations() async {
    if (_cachedRemoteLocations != null) return _cachedRemoteLocations!;

    try {
      final filePath = await _remoteLocationsFilePath();
      final file = File(filePath);
      if (!file.existsSync()) {
        _cachedRemoteLocations = [];
        return _cachedRemoteLocations!;
      }
      final jsonString = await file.readAsString();
      final jsonList = json.decode(jsonString) as List<dynamic>;
      _cachedRemoteLocations = jsonList
          .map((e) => RemoteLibraryLocation.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      _cachedRemoteLocations = [];
    }
    return _cachedRemoteLocations!;
  }

  Future<void> _saveRemoteLocations(
    List<RemoteLibraryLocation> locations,
  ) async {
    _cachedRemoteLocations = locations;
    final filePath = await _remoteLocationsFilePath();
    final file = File(filePath);
    await file.parent.create(recursive: true);
    final jsonString = const JsonEncoder.withIndent(
      '  ',
    ).convert(locations.map((l) => l.toJson()).toList());
    await file.writeAsString(jsonString);
  }
}

/// Result of a library location validation
class ValidationResult {
  const ValidationResult({required this.isValid, this.error, this.code});
  final bool isValid;
  final String? error;
  final String? code;
}
