import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:uuid/uuid.dart';

import '../models/configuration_mode.dart';
import '../models/metadata.dart';
import '../models/playback_preferences.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../models/source_collection.dart';
import '../models/source_origin.dart';
import '../player/metadata_extractor.dart';
import '../player/thumbnail_cache.dart';
import '../player/thumbnail_extractor.dart';
import '../settings/settings_view_model.dart';
import 'library_view_model.dart';
import 'song_unit_editor/source_with_validation.dart';
import 'song_unit_editor_view_model.dart'
    show SongUnitEditorState, EditorMessage;
import 'source_auto_matcher.dart';
import 'video_audio_extraction_service.dart';

mixin EditorBasicFieldsMixin on Notifier<SongUnitEditorState> {
  LibraryNotifier get libraryNotifier;
  SettingsNotifier get settingsNotifier;
  Uuid get uuid;
  MetadataExtractor get metadataExtractor;
  ThumbnailExtractor get thumbnailExtractor;
  SourceAutoMatcher get sourceAutoMatcher;
  VideoAudioExtractionService get videoAudioExtractionService;

  List<SourceWithValidation> getSourceList(SourceType type);

  void toggleUserTag(String tagId, bool selected);

  static String getSourceName(Source source) {
    switch (source.origin) {
      case LocalFileOrigin(:final path):
        return path.split('/').last.split('\\').last;
      case UrlOrigin(:final url):
        return Uri.tryParse(url)?.pathSegments.lastOrNull ?? url;
      case ApiOrigin(:final provider, :final resourceId):
        return '$provider: $resourceId';
      case RemoteSourceOrigin(:final proxyUrl):
        return Uri.tryParse(proxyUrl)?.pathSegments.lastOrNull ?? proxyUrl;
    }
  }

  List<String> parseArtists(String artistString) {
    if (artistString.isEmpty) return [];
    final normalized = artistString
        .replaceAll(RegExp(r'\s*[,;/&]\s*'), '|')
        .replaceAll(RegExp(r'\s+feat\.?\s+', caseSensitive: false), '|')
        .replaceAll(RegExp(r'\s+ft\.?\s+', caseSensitive: false), '|')
        .replaceAll(RegExp(r'\s+featuring\s+', caseSensitive: false), '|')
        .replaceAll(RegExp(r'\s+×\s+'), '|')
        .replaceAll(RegExp(r'\s+x\s+', caseSensitive: false), '|');
    return normalized
        .split('|')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  List<String> getFileExtensions(SourceType type) {
    switch (type) {
      case SourceType.display:
        return [
          'mp4',
          'mkv',
          'avi',
          'mov',
          'webm',
          'jpg',
          'jpeg',
          'png',
          'gif',
          'webp',
        ];
      case SourceType.audio:
      case SourceType.accompaniment:
        return ['mp3', 'flac', 'wav', 'aac', 'ogg', 'm4a'];
      case SourceType.hover:
        return ['lrc'];
    }
  }

  // ---------------------------------------------------------------------------
  // Metadata setters
  // ---------------------------------------------------------------------------

  void setName(String v) => state = state.copyWith(name: v);
  void setAlbum(String v) => state = state.copyWith(album: v);
  void setTime(String v) => state = state.copyWith(time: v);

  void addArtists(String artistString) {
    state = state.copyWith(
      artistValues: [...state.artistValues, ...parseArtists(artistString)],
    );
  }

  void removeArtist(int index) {
    final updated = List<String>.from(state.artistValues);
    updated.removeAt(index);
    state = state.copyWith(artistValues: updated);
  }

  void clearThumbnail() {
    state = state.copyWith();
  }

  // ---------------------------------------------------------------------------
  // Load
  // ---------------------------------------------------------------------------

  Future<void> loadSongUnit(String songUnitId) async {
    state = state.copyWith(isEditing: true, isLoading: true);
    final songUnit = await libraryNotifier.getSongUnit(songUnitId);
    if (songUnit != null) {
      state = state.copyWith(
        originalSongUnit: songUnit,
        name: songUnit.metadata.title,
        artistValues: List.from(songUnit.metadata.artists),
        album: songUnit.metadata.album,
        time: songUnit.metadata.year?.toString() ?? '',
        displaySources: songUnit.sources.displaySources
            .map((s) => SourceWithValidation(s, null))
            .toList(),
        audioSources: songUnit.sources.audioSources
            .map((s) => SourceWithValidation(s, null))
            .toList(),
        accompanimentSources: songUnit.sources.accompanimentSources
            .map((s) => SourceWithValidation(s, null))
            .toList(),
        hoverSources: songUnit.sources.hoverSources
            .map((s) => SourceWithValidation(s, null))
            .toList(),
        selectedUserTagIds: Set.from(songUnit.tagIds),
        isLoading: false,
      );
      await loadThumbnailFromCache(songUnit);
      await extractThumbnailsSilently();
    } else {
      state = state.copyWith(isLoading: false);
    }
  }

  // ---------------------------------------------------------------------------
  // Save
  // ---------------------------------------------------------------------------

  Future<bool> saveSongUnit() async {
    if (settingsNotifier.configMode == ConfigurationMode.inPlace &&
        settingsNotifier.settings!.libraryLocations.isEmpty) {
      state = state.copyWith(
        message: const EditorMessage.cannotSaveInPlaceNoLocations(),
      );
      return false;
    }
    final duration = calculateDurationFromSources();
    String? thumbnailSourceId;
    if (state.thumbnailPath != null) {
      thumbnailSourceId = ThumbnailCache.hashFromPath(state.thumbnailPath!);
    }
    final metadata = Metadata(
      title: state.name,
      artists: state.artistValues,
      album: state.album,
      year: state.time.isNotEmpty ? int.tryParse(state.time) : null,
      duration: duration,
      thumbnailSourceId: thumbnailSourceId,
    );
    final sources = SourceCollection(
      displaySources: state.displaySources
          .map((s) => s.source as DisplaySource)
          .toList(),
      audioSources: state.audioSources
          .map((s) => s.source as AudioSource)
          .toList(),
      accompanimentSources: state.accompanimentSources
          .map((s) => s.source as AccompanimentSource)
          .toList(),
      hoverSources: state.hoverSources
          .map((s) => s.source as HoverSource)
          .toList(),
    );
    if (state.isEditing && state.originalSongUnit != null) {
      final updated = state.originalSongUnit!.copyWith(
        metadata: metadata,
        sources: sources,
        tagIds: state.selectedUserTagIds.toList(),
      );
      await libraryNotifier.updateSongUnitWithConfig(
        songUnit: updated,
        configMode: settingsNotifier.configMode,
        libraryLocations: settingsNotifier.settings!.libraryLocations,
      );
    } else {
      final songUnit = SongUnit(
        id: uuid.v4(),
        metadata: metadata,
        sources: sources,
        tagIds: state.selectedUserTagIds.toList(),
        preferences: const PlaybackPreferences(),
      );
      await libraryNotifier.addSongUnitWithConfig(
        songUnit: songUnit,
        configMode: settingsNotifier.configMode,
        libraryLocations: settingsNotifier.settings!.libraryLocations,
      );
    }
    state = state.copyWith(shouldPop: true);
    return true;
  }

  Duration calculateDurationFromSources() {
    for (final s in state.audioSources) {
      final d = s.source.getDuration();
      if (d != null && d > Duration.zero) return d;
    }
    for (final s in state.accompanimentSources) {
      final d = s.source.getDuration();
      if (d != null && d > Duration.zero) return d;
    }
    // Fall back to display (video) sources for duration
    for (final s in state.displaySources) {
      final d = s.source.getDuration();
      if (d != null && d > Duration.zero) return d;
    }
    return Duration.zero;
  }

  // ---------------------------------------------------------------------------
  // Thumbnail operations
  // ---------------------------------------------------------------------------

  Future<void> loadThumbnailFromCache(SongUnit songUnit) async {
    if (songUnit.metadata.thumbnailSourceId == null) return;
    final cachedPath = await ThumbnailCache.instance.getThumbnail(
      songUnit.metadata.thumbnailSourceId!,
    );
    if (cachedPath == null) return;
    final updatedThumbToSource = Map<String, String>.from(
      state.thumbnailToSourceId,
    );
    updatedThumbToSource[cachedPath] = songUnit.metadata.thumbnailSourceId!;
    final isCustom = songUnit.metadata.thumbnailSourceId!.startsWith('custom_');
    String displayName;
    if (isCustom) {
      displayName =
          'Custom: ${songUnit.metadata.thumbnailSourceId!.substring(7, 15)}...';
    } else {
      final matchingSource = [
        ...songUnit.sources.audioSources,
        ...songUnit.sources.accompanimentSources,
      ].where((s) => s.id == songUnit.metadata.thumbnailSourceId).firstOrNull;
      if (matchingSource != null && matchingSource.origin is LocalFileOrigin) {
        final fileName = (matchingSource.origin as LocalFileOrigin).path
            .split('/')
            .last
            .split('\\')
            .last;
        displayName = 'From: $fileName';
      } else {
        displayName =
            'From: ${songUnit.metadata.thumbnailSourceId!.substring(0, 8)}...';
      }
    }
    final updatedAvail = Map<String, String>.from(state.availableThumbnails);
    updatedAvail[displayName] = cachedPath;
    state = state.copyWith(
      thumbnailPath: cachedPath,
      availableThumbnails: updatedAvail,
      thumbnailToSourceId: updatedThumbToSource,
    );
  }

  Future<void> extractThumbnailsSilently() async {
    final audioFilePaths = <String, String>{};
    for (final s in [...state.audioSources, ...state.accompanimentSources]) {
      final origin = s.source.origin;
      if (origin is LocalFileOrigin) {
        audioFilePaths[origin.path] = s.source.id;
      }
    }
    if (audioFilePaths.isEmpty) return;
    for (final entry in audioFilePaths.entries) {
      final fileName = entry.key.split('/').last.split('\\').last;
      final displayName = 'From: $fileName';
      if (state.availableThumbnails.containsKey(displayName)) continue;
      try {
        final artworkBytes = await thumbnailExtractor.extractThumbnailBytes(
          entry.key,
        );
        if (artworkBytes != null && artworkBytes.isNotEmpty) {
          final cachedPath = await ThumbnailCache.instance.cacheFromBytes(
            artworkBytes,
          );
          final updatedAvail = Map<String, String>.from(
            state.availableThumbnails,
          );
          updatedAvail[displayName] = cachedPath;
          final updatedMap = Map<String, String>.from(
            state.thumbnailToSourceId,
          );
          updatedMap[cachedPath] = entry.value;
          state = state.copyWith(
            availableThumbnails: updatedAvail,
            thumbnailToSourceId: updatedMap,
          );
        }
      } catch (e) {
        // Silently ignore
      }
    }
  }

  Future<void> extractThumbnailFromOrigin(
    SourceOrigin origin,
    String sourceId,
  ) async {
    try {
      if (origin is! LocalFileOrigin) return;
      final filePath = origin.path;
      final fileName = filePath.split('/').last.split('\\').last;
      final displayName = 'From: $fileName';
      if (state.availableThumbnails.containsKey(displayName)) return;
      final artworkBytes = await thumbnailExtractor.extractThumbnailBytes(
        filePath,
      );
      if (artworkBytes != null && artworkBytes.isNotEmpty) {
        final cachedPath = await ThumbnailCache.instance.cacheFromBytes(
          artworkBytes,
        );
        final updatedAvail = Map<String, String>.from(
          state.availableThumbnails,
        );
        updatedAvail[displayName] = cachedPath;
        final updatedMap = Map<String, String>.from(state.thumbnailToSourceId);
        updatedMap[cachedPath] = sourceId;
        state = state.copyWith(
          availableThumbnails: updatedAvail,
          thumbnailToSourceId: updatedMap,
          thumbnailPath: state.thumbnailPath ?? cachedPath,
        );
      }
    } catch (e) {
      // Silently ignore
    }
  }

  Future<void> reloadThumbnailsFromSources() async {
    final audioFilePaths = <String, String>{};
    for (final s in [...state.audioSources, ...state.accompanimentSources]) {
      final origin = s.source.origin;
      if (origin is LocalFileOrigin) {
        audioFilePaths[origin.path] = s.source.id;
      }
    }
    if (audioFilePaths.isEmpty) return;
    state = state.copyWith(isExtractingThumbnails: true);
    try {
      for (final entry in audioFilePaths.entries) {
        final fileName = entry.key.split('/').last.split('\\').last;
        final displayName = 'From: $fileName';
        if (state.availableThumbnails.containsKey(displayName)) continue;
        final artworkBytes = await thumbnailExtractor.extractThumbnailBytes(
          entry.key,
        );
        if (artworkBytes != null && artworkBytes.isNotEmpty) {
          final cachedPath = await ThumbnailCache.instance.cacheFromBytes(
            artworkBytes,
          );
          final updatedAvail = Map<String, String>.from(
            state.availableThumbnails,
          );
          updatedAvail[displayName] = cachedPath;
          final updatedMap = Map<String, String>.from(
            state.thumbnailToSourceId,
          );
          updatedMap[cachedPath] = entry.value;
          state = state.copyWith(
            availableThumbnails: updatedAvail,
            thumbnailToSourceId: updatedMap,
          );
        }
      }
    } catch (e) {
      // Silently ignore
    }
    state = state.copyWith(isExtractingThumbnails: false);
  }

  Future<void> pickThumbnailFromBytes(Uint8List bytes, String fileName) async {
    final customId = 'custom_${uuid.v4()}';
    final cachedPath = await ThumbnailCache.instance.cacheFromBytes(bytes);
    final displayName = 'Custom: $fileName';
    final updatedAvail = Map<String, String>.from(state.availableThumbnails);
    updatedAvail[displayName] = cachedPath;
    final updatedMap = Map<String, String>.from(state.thumbnailToSourceId);
    updatedMap[cachedPath] = customId;
    state = state.copyWith(
      availableThumbnails: updatedAvail,
      thumbnailToSourceId: updatedMap,
      thumbnailPath: cachedPath,
    );
  }

  void selectThumbnail(String path) {
    state = state.copyWith(thumbnailPath: path);
  }

  void removeThumbnailEntry(String displayName) {
    final path = state.availableThumbnails[displayName];
    final updatedAvail = Map<String, String>.from(state.availableThumbnails);
    updatedAvail.remove(displayName);
    state = state.copyWith(
      availableThumbnails: updatedAvail,
      thumbnailPath: state.thumbnailPath == path ? null : state.thumbnailPath,
    );
  }

  // ---------------------------------------------------------------------------
  // Duration extraction
  // ---------------------------------------------------------------------------

  Future<Duration?> extractDuration(SourceOrigin origin) async {
    try {
      String mediaPath;
      switch (origin) {
        case LocalFileOrigin(:final path):
          mediaPath = path;
        case UrlOrigin(:final url):
          mediaPath = url;
        case ApiOrigin():
          return null;
        case RemoteSourceOrigin(:final proxyUrl):
          mediaPath = proxyUrl;
      }
      return await extractDurationWithMediaKit(mediaPath);
    } catch (e) {
      return null;
    }
  }

  Future<Duration?> extractDurationWithMediaKit(String mediaPath) async {
    try {
      final player = mk.Player();
      final completer = Completer<Duration?>();
      StreamSubscription<Duration>? sub;
      sub = player.stream.duration.listen((d) {
        if (d > Duration.zero && !completer.isCompleted) {
          completer.complete(d);
          sub?.cancel();
        }
      });
      await player
          .open(mk.Media(mediaPath), play: false)
          .timeout(
            const Duration(seconds: 10),
            onTimeout: () => throw TimeoutException('timeout'),
          );
      final duration = await completer.future.timeout(
        const Duration(seconds: 3),
        onTimeout: () => null,
      );
      await player.dispose();
      return duration;
    } catch (e) {
      debugPrint('Duration extraction error: $e');
      return null;
    }
  }

  // ---------------------------------------------------------------------------
  // Metadata extraction
  // ---------------------------------------------------------------------------

  Future<void> extractMetadataFromOrigin(SourceOrigin origin) async {
    try {
      String? filePath;
      switch (origin) {
        case LocalFileOrigin(:final path):
          filePath = path;
        case UrlOrigin(:final url):
          filePath = url;
        case ApiOrigin():
          return;
        case RemoteSourceOrigin():
          return;
      }
      final result = await metadataExtractor.extractFromFile(filePath);
      if (result.success && result.metadata != null) {
        state = state.copyWith(
          name: state.name.isEmpty ? result.metadata!.title : state.name,
          artistValues:
              state.artistValues.isEmpty && result.metadata!.artist.isNotEmpty
              ? parseArtists(result.metadata!.artist)
              : state.artistValues,
          album: state.album.isEmpty ? result.metadata!.album : state.album,
          time: state.time.isEmpty && result.metadata!.year != null
              ? result.metadata!.year.toString()
              : state.time,
        );
      }
    } catch (e) {
      debugPrint('Metadata extraction error: $e');
    }
  }

  Future<void> reloadMetadataFromSource() async {
    if (state.audioSources.isEmpty) {
      state = state.copyWith(
        message: const EditorMessage.noAudioSourcesForMetadata(),
      );
      return;
    }
    final source = state.audioSources.first.source;
    String? filePath;
    switch (source.origin) {
      case LocalFileOrigin(:final path):
        filePath = path;
      case UrlOrigin(:final url):
        filePath = url;
      case ApiOrigin():
        state = state.copyWith(
          message: const EditorMessage.cannotExtractFromApi(),
        );
        return;
      case RemoteSourceOrigin():
        state = state.copyWith(
          message: const EditorMessage.cannotExtractFromApi(),
        );
        return;
    }
    final result = await metadataExtractor.extractFromFile(filePath);
    if (result.success && result.metadata != null) {
      state = state.copyWith(
        name: result.metadata!.title,
        artistValues: parseArtists(result.metadata!.artist),
        album: result.metadata!.album,
        time: result.metadata!.year?.toString() ?? '',
        message: const EditorMessage.metadataReloaded(),
      );
    } else {
      state = state.copyWith(
        message: EditorMessage.error(detail: result.errorMessage ?? ''),
      );
    }
  }

  /// Abstract: emit source state (implemented in source mixin)
  void emitSourceState(SourceType type, List<SourceWithValidation> sources);
}
