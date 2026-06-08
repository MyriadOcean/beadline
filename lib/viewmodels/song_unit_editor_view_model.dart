import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart' as mk;
import 'package:uuid/uuid.dart';

import '../models/configuration_mode.dart';
import '../models/metadata.dart';
import '../models/online_provider_config.dart';
import '../models/playback_preferences.dart';
import '../models/song_unit.dart';
import '../models/source.dart';
import '../models/source_collection.dart';
import '../models/source_origin.dart';
import '../services/metadata_extractor.dart';
import '../services/source_auto_matcher.dart';
import '../services/thumbnail_cache.dart';
import '../services/thumbnail_extractor.dart';
import '../services/video_audio_extraction_service.dart';
import '../views/song_unit_editor/source_with_validation.dart';
import 'library_view_model.dart';
import 'settings_view_model.dart';

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

class SongUnitEditorState {
  const SongUnitEditorState({
    this.name = '',
    this.album = '',
    this.time = '',
    this.artistValues = const [],
    this.thumbnailPath,
    this.availableThumbnails = const {},
    this.thumbnailToSourceId = const {},
    this.isExtractingThumbnails = false,
    this.displaySources = const [],
    this.audioSources = const [],
    this.accompanimentSources = const [],
    this.hoverSources = const [],
    this.selectedUserTagIds = const {},
    this.isLoading = false,
    this.isEditing = false,
    this.originalSongUnit,
    this.message,
    this.shouldPop = false,
  });

  final String name;
  final String album;
  final String time;
  final List<String> artistValues;

  final String? thumbnailPath;
  final Map<String, String> availableThumbnails;
  final Map<String, String> thumbnailToSourceId;
  final bool isExtractingThumbnails;

  final List<SourceWithValidation> displaySources;
  final List<SourceWithValidation> audioSources;
  final List<SourceWithValidation> accompanimentSources;
  final List<SourceWithValidation> hoverSources;

  final Set<String> selectedUserTagIds;

  final bool isLoading;
  final bool isEditing;
  final SongUnit? originalSongUnit;

  final EditorMessage? message;
  final bool shouldPop;

  SongUnitEditorState copyWith({
    String? name,
    String? album,
    String? time,
    List<String>? artistValues,
    String? thumbnailPath,
    Map<String, String>? availableThumbnails,
    Map<String, String>? thumbnailToSourceId,
    bool? isExtractingThumbnails,
    List<SourceWithValidation>? displaySources,
    List<SourceWithValidation>? audioSources,
    List<SourceWithValidation>? accompanimentSources,
    List<SourceWithValidation>? hoverSources,
    Set<String>? selectedUserTagIds,
    bool? isLoading,
    bool? isEditing,
    SongUnit? originalSongUnit,
    EditorMessage? message,
    bool? shouldPop,
    bool clearMessage = false,
  }) {
    return SongUnitEditorState(
      name: name ?? this.name,
      album: album ?? this.album,
      time: time ?? this.time,
      artistValues: artistValues ?? this.artistValues,
      thumbnailPath: thumbnailPath ?? this.thumbnailPath,
      availableThumbnails: availableThumbnails ?? this.availableThumbnails,
      thumbnailToSourceId: thumbnailToSourceId ?? this.thumbnailToSourceId,
      isExtractingThumbnails:
          isExtractingThumbnails ?? this.isExtractingThumbnails,
      displaySources: displaySources ?? this.displaySources,
      audioSources: audioSources ?? this.audioSources,
      accompanimentSources:
          accompanimentSources ?? this.accompanimentSources,
      hoverSources: hoverSources ?? this.hoverSources,
      selectedUserTagIds: selectedUserTagIds ?? this.selectedUserTagIds,
      isLoading: isLoading ?? this.isLoading,
      isEditing: isEditing ?? this.isEditing,
      originalSongUnit: originalSongUnit ?? this.originalSongUnit,
      message: clearMessage ? null : (message ?? this.message),
      shouldPop: shouldPop ?? this.shouldPop,
    );
  }
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class SongUnitEditorNotifier
    extends Notifier<SongUnitEditorState> {

  SongUnitEditorNotifier([this._songUnitId]);
  final String? _songUnitId;

  late final LibraryNotifier _libraryNotifier;
  late final SettingsNotifier _settingsNotifier;
  final _uuid = const Uuid();

  final MetadataExtractor _metadataExtractor = MetadataExtractor();
  final ThumbnailExtractor _thumbnailExtractor = ThumbnailExtractor();
  final SourceAutoMatcher _sourceAutoMatcher = SourceAutoMatcher();
  final VideoAudioExtractionService _videoAudioExtractionService =
      VideoAudioExtractionService();

  @override
  SongUnitEditorState build() {
    _libraryNotifier = ref.watch(libraryViewModelProvider.notifier);
    _settingsNotifier = ref.watch(settingsViewModelProvider.notifier);

    if (_songUnitId != null) {
      // Schedule load after build
      Future.microtask(() => loadSongUnit(_songUnitId));
    }

    return const SongUnitEditorState();
  }

  // ---------------------------------------------------------------------------
  // Getters
  // ---------------------------------------------------------------------------

  String get name => state.name;
  String get album => state.album;
  String get time => state.time;
  List<String> get artistValues => List.unmodifiable(state.artistValues);

  String? get thumbnailPath => state.thumbnailPath;
  Map<String, String> get availableThumbnails =>
      Map.unmodifiable(state.availableThumbnails);
  bool get isExtractingThumbnails => state.isExtractingThumbnails;

  List<SourceWithValidation> get displaySources => state.displaySources;
  List<SourceWithValidation> get audioSources => state.audioSources;
  List<SourceWithValidation> get accompanimentSources =>
      state.accompanimentSources;
  List<SourceWithValidation> get hoverSources => state.hoverSources;

  Set<String> get selectedUserTagIds =>
      Set.unmodifiable(state.selectedUserTagIds);

  bool get isLoading => state.isLoading;
  bool get isEditing => state.isEditing;
  bool get hasAudioSources =>
      state.audioSources.isNotEmpty || state.accompanimentSources.isNotEmpty;

  EditorMessage? consumeMessage() {
    final msg = state.message;
    state = state.copyWith(clearMessage: true);
    return msg;
  }

  bool consumeShouldPop() {
    final v = state.shouldPop;
    state = state.copyWith(shouldPop: false);
    return v;
  }

  // ---------------------------------------------------------------------------
  // Metadata setters
  // ---------------------------------------------------------------------------

  void setName(String v) => state = state.copyWith(name: v);
  void setAlbum(String v) => state = state.copyWith(album: v);
  void setTime(String v) => state = state.copyWith(time: v);

  void addArtists(String artistString) {
    state = state.copyWith(
      artistValues: [
        ...state.artistValues,
        ..._parseArtists(artistString),
      ],
    );
  }

  void removeArtist(int index) {
    final updated = List<String>.from(state.artistValues);
    updated.removeAt(index);
    state = state.copyWith(artistValues: updated);
  }

  void toggleUserTag(String tagId, bool selected) {
    final updated = Set<String>.from(state.selectedUserTagIds);
    if (selected) {
      updated.add(tagId);
    } else {
      updated.remove(tagId);
    }
    state = state.copyWith(selectedUserTagIds: updated);
  }

  void clearThumbnail() {
    state = state.copyWith();
  }

  // ---------------------------------------------------------------------------
  // Load
  // ---------------------------------------------------------------------------

  Future<void> loadSongUnit(String songUnitId) async {
    state = state.copyWith(isEditing: true, isLoading: true);

    final songUnit = await _libraryNotifier.getSongUnit(songUnitId);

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

      await _loadThumbnailFromCache(songUnit);
      await _extractThumbnailsSilently();
    } else {
      state = state.copyWith(isLoading: false);
    }
  }

  Future<void> _loadThumbnailFromCache(SongUnit songUnit) async {
    if (songUnit.metadata.thumbnailSourceId == null) return;

    final cachedPath = await ThumbnailCache.instance.getThumbnail(
      songUnit.metadata.thumbnailSourceId!,
    );
    if (cachedPath == null) return;

    final updatedThumbToSource =
        Map<String, String>.from(state.thumbnailToSourceId);
    updatedThumbToSource[cachedPath] = songUnit.metadata.thumbnailSourceId!;

    final isCustom =
        songUnit.metadata.thumbnailSourceId!.startsWith('custom_');
    String displayName;

    if (isCustom) {
      displayName =
          'Custom: ${songUnit.metadata.thumbnailSourceId!.substring(7, 15)}...';
    } else {
      final matchingSource = [
        ...songUnit.sources.audioSources,
        ...songUnit.sources.accompanimentSources,
      ]
          .where((s) => s.id == songUnit.metadata.thumbnailSourceId)
          .firstOrNull;

      if (matchingSource != null &&
          matchingSource.origin is LocalFileOrigin) {
        final fileName = (matchingSource.origin as LocalFileOrigin)
            .path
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

  // ---------------------------------------------------------------------------
  // Save
  // ---------------------------------------------------------------------------

  Future<bool> saveSongUnit() async {
    if (_settingsNotifier.configMode == ConfigurationMode.inPlace &&
        _settingsNotifier.settings!.libraryLocations.isEmpty) {
      state = state.copyWith(
        message: const EditorMessage.cannotSaveInPlaceNoLocations(),
      );
      return false;
    }

    final duration = _calculateDurationFromSources();

    String? thumbnailSourceId;
    if (state.thumbnailPath != null) {
      final fileName =
          state.thumbnailPath!.split('/').last.split('\\').last;
      final hash = fileName.endsWith('.jpg')
          ? fileName.substring(0, fileName.length - 4)
          : fileName;
      if (hash.length == 64) thumbnailSourceId = hash;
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
      displaySources:
          state.displaySources.map((s) => s.source as DisplaySource).toList(),
      audioSources:
          state.audioSources.map((s) => s.source as AudioSource).toList(),
      accompanimentSources: state.accompanimentSources
          .map((s) => s.source as AccompanimentSource)
          .toList(),
      hoverSources:
          state.hoverSources.map((s) => s.source as HoverSource).toList(),
    );

    if (state.isEditing && state.originalSongUnit != null) {
      final updated = state.originalSongUnit!.copyWith(
        metadata: metadata,
        sources: sources,
        tagIds: state.selectedUserTagIds.toList(),
      );
      await _libraryNotifier.updateSongUnitWithConfig(
        songUnit: updated,
        configMode: _settingsNotifier.configMode,
        libraryLocations: _settingsNotifier.settings!.libraryLocations,
      );
    } else {
      final songUnit = SongUnit(
        id: _uuid.v4(),
        metadata: metadata,
        sources: sources,
        tagIds: state.selectedUserTagIds.toList(),
        preferences: const PlaybackPreferences(),
      );
      await _libraryNotifier.addSongUnitWithConfig(
        songUnit: songUnit,
        configMode: _settingsNotifier.configMode,
        libraryLocations: _settingsNotifier.settings!.libraryLocations,
      );
    }

    state = state.copyWith(shouldPop: true);
    return true;
  }

  Duration _calculateDurationFromSources() {
    for (final s in state.audioSources) {
      final d = s.source.getDuration();
      if (d != null && d > Duration.zero) return d;
    }
    for (final s in state.accompanimentSources) {
      final d = s.source.getDuration();
      if (d != null && d > Duration.zero) return d;
    }
    return Duration.zero;
  }

  // ---------------------------------------------------------------------------
  // Source operations
  // ---------------------------------------------------------------------------

  void reorderSources(
    List<SourceWithValidation> sources,
    SourceType type,
    int oldIndex,
    int newIndex,
  ) {
    if (newIndex > oldIndex) newIndex--;
    final item = sources.removeAt(oldIndex);
    sources.insert(newIndex, item);
    _updateSourcePriorities(sources, type);
    _emitSourceState(type, sources);
  }

  void replaceSource(
    List<SourceWithValidation> sources,
    int index,
    SourceWithValidation newItem,
  ) {
    sources[index] = newItem;
    // Determine type from the list reference and emit
    if (identical(sources, state.displaySources)) {
      state = state.copyWith(displaySources: List.from(sources));
    } else if (identical(sources, state.audioSources)) {
      state = state.copyWith(audioSources: List.from(sources));
    } else if (identical(sources, state.accompanimentSources)) {
      state = state.copyWith(accompanimentSources: List.from(sources));
    } else if (identical(sources, state.hoverSources)) {
      state = state.copyWith(hoverSources: List.from(sources));
    }
  }

  VideoRemovalQuery? prepareRemoveSource(
    List<SourceWithValidation> sources,
    SourceType type,
    int index,
  ) {
    if (type == SourceType.display) {
      final source = sources[index].source;
      if (source is DisplaySource && source.displayType == DisplayType.video) {
        for (var i = 0; i < state.audioSources.length; i++) {
          final audio = state.audioSources[i].source;
          if (audio is AudioSource && audio.linkedVideoSourceId == source.id) {
            return VideoRemovalQuery(
              sources: sources,
              type: type,
              index: index,
              videoSource: source,
              linkedAudio: audio,
              linkedAudioIndex: i,
            );
          }
        }
      }
    }
    sources.removeAt(index);
    _updateSourcePriorities(sources, type);
    _emitSourceState(type, sources);
    return null;
  }

  void executeVideoRemoval(VideoRemovalQuery query, VideoRemovalChoice choice) {
    switch (choice) {
      case VideoRemovalChoice.cancel:
        return;
      case VideoRemovalChoice.removeBoth:
        query.sources.removeAt(query.index);
        _updateSourcePriorities(query.sources, query.type);
        final updatedAudio = List<SourceWithValidation>.from(state.audioSources);
        updatedAudio.removeAt(query.linkedAudioIndex);
        _updateSourcePriorities(updatedAudio, SourceType.audio);
        state = state.copyWith(
          displaySources: List.from(query.sources),
          audioSources: updatedAudio,
        );
      case VideoRemovalChoice.keepAudio:
        query.sources.removeAt(query.index);
        _updateSourcePriorities(query.sources, query.type);
        final la = query.linkedAudio;
        final updated = AudioSource(
          id: la.id,
          origin: la.origin,
          priority: la.priority,
          displayName: la.displayName,
          format: la.format,
          duration: la.duration,
          offset: la.offset,
        );
        final updatedAudio = List<SourceWithValidation>.from(state.audioSources);
        updatedAudio[query.linkedAudioIndex] = SourceWithValidation(
          updated,
          state.audioSources[query.linkedAudioIndex].error,
        );
        _updateSourcePriorities(updatedAudio, SourceType.audio);
        state = state.copyWith(
          displaySources: List.from(query.sources),
          audioSources: updatedAudio,
        );
    }
  }

  void updateSourceOffset(
    List<SourceWithValidation> sources,
    SourceType type,
    int index,
    Duration offset,
  ) {
    final item = sources[index];
    Source updated;
    switch (type) {
      case SourceType.display:
        updated = (item.source as DisplaySource).copyWith(offset: offset);
      case SourceType.audio:
        updated = (item.source as AudioSource).copyWith(offset: offset);
      case SourceType.accompaniment:
        updated =
            (item.source as AccompanimentSource).copyWith(offset: offset);
      case SourceType.hover:
        updated = (item.source as HoverSource).copyWith(offset: offset);
    }
    sources[index] = SourceWithValidation(updated, item.error);
    _emitSourceState(type, sources);
  }

  void updateSourceDisplayName(
    List<SourceWithValidation> sources,
    SourceType type,
    int index,
    String? displayName,
  ) {
    final item = sources[index];
    Source updated;
    switch (type) {
      case SourceType.display:
        updated =
            (item.source as DisplaySource).copyWith(displayName: displayName);
      case SourceType.audio:
        updated =
            (item.source as AudioSource).copyWith(displayName: displayName);
      case SourceType.accompaniment:
        updated = (item.source as AccompanimentSource).copyWith(
          displayName: displayName,
        );
      case SourceType.hover:
        updated =
            (item.source as HoverSource).copyWith(displayName: displayName);
    }
    sources[index] = SourceWithValidation(updated, item.error);
    _emitSourceState(type, sources);
  }

  void _updateSourcePriorities(
    List<SourceWithValidation> sources,
    SourceType type,
  ) {
    for (var i = 0; i < sources.length; i++) {
      final s = sources[i].source;
      Source updated;
      switch (type) {
        case SourceType.display:
          updated = (s as DisplaySource).copyWith(priority: i);
        case SourceType.audio:
          updated = (s as AudioSource).copyWith(priority: i);
        case SourceType.accompaniment:
          updated = (s as AccompanimentSource).copyWith(priority: i);
        case SourceType.hover:
          updated = (s as HoverSource).copyWith(priority: i);
      }
      sources[i] = SourceWithValidation(updated, sources[i].error);
    }
  }

  void _emitSourceState(SourceType type, List<SourceWithValidation> sources) {
    switch (type) {
      case SourceType.display:
        state = state.copyWith(displaySources: List.from(sources));
      case SourceType.audio:
        state = state.copyWith(audioSources: List.from(sources));
      case SourceType.accompaniment:
        state = state.copyWith(accompanimentSources: List.from(sources));
      case SourceType.hover:
        state = state.copyWith(hoverSources: List.from(sources));
    }
  }

  List<SourceWithValidation> getSourceList(SourceType type) {
    switch (type) {
      case SourceType.display:
        return state.displaySources;
      case SourceType.audio:
        return state.audioSources;
      case SourceType.accompaniment:
        return state.accompanimentSources;
      case SourceType.hover:
        return state.hoverSources;
    }
  }

  // ---------------------------------------------------------------------------
  // Add source
  // ---------------------------------------------------------------------------

  Future<bool> addSource(SourceType type, SourceOrigin origin) async {
    final id = _uuid.v4();
    Source source;
    var urlWarning = false;

    if (origin is UrlOrigin &&
        (type == SourceType.audio ||
            type == SourceType.accompaniment ||
            type == SourceType.display)) {
      final uri = Uri.tryParse(origin.url);
      if (uri != null) {
        final path = uri.path.toLowerCase();
        final hasMediaExtension = path.endsWith('.mp3') ||
            path.endsWith('.m4a') || path.endsWith('.aac') ||
            path.endsWith('.wav') || path.endsWith('.flac') ||
            path.endsWith('.ogg') || path.endsWith('.mp4') ||
            path.endsWith('.mkv') || path.endsWith('.webm') ||
            path.endsWith('.avi') || path.endsWith('.mov');
        if (!hasMediaExtension) {
          urlWarning = true;
        }
      }
    }

    switch (type) {
      case SourceType.display:
        source = DisplaySource(
          id: id,
          origin: origin,
          priority: state.displaySources.length,
          displayType: _isVideoOrigin(origin)
              ? DisplayType.video
              : DisplayType.image,
        );
        state = state.copyWith(
          displaySources: [
            ...state.displaySources,
            SourceWithValidation(source, null),
          ],
        );
      case SourceType.audio:
        source = AudioSource(
          id: id,
          origin: origin,
          priority: state.audioSources.length,
          format: _getAudioFormat(origin),
        );
        state = state.copyWith(
          audioSources: [
            ...state.audioSources,
            SourceWithValidation(source, null),
          ],
        );
      case SourceType.accompaniment:
        source = AccompanimentSource(
          id: id,
          origin: origin,
          priority: state.accompanimentSources.length,
          format: _getAudioFormat(origin),
        );
        state = state.copyWith(
          accompanimentSources: [
            ...state.accompanimentSources,
            SourceWithValidation(source, null),
          ],
        );
      case SourceType.hover:
        source = HoverSource(
          id: id,
          origin: origin,
          priority: state.hoverSources.length,
          format: LyricsFormat.lrc,
        );
        state = state.copyWith(
          hoverSources: [
            ...state.hoverSources,
            SourceWithValidation(source, null),
          ],
        );
    }

    if (type == SourceType.audio ||
        type == SourceType.accompaniment ||
        type == SourceType.display) {
      final duration = await _extractDuration(origin);
      if (duration != null) {
        final sourceList = getSourceList(type);
        final idx = sourceList.indexWhere((s) => s.source.id == id);
        if (idx != -1) {
          Source updatedSource;
          switch (type) {
            case SourceType.display:
              updatedSource = (sourceList[idx].source as DisplaySource)
                  .copyWith(duration: duration);
            case SourceType.audio:
              updatedSource = (sourceList[idx].source as AudioSource)
                  .copyWith(duration: duration);
            case SourceType.accompaniment:
              updatedSource =
                  (sourceList[idx].source as AccompanimentSource)
                      .copyWith(duration: duration);
            default:
              updatedSource = sourceList[idx].source;
          }
          sourceList[idx] = SourceWithValidation(updatedSource, null);
          _emitSourceState(type, sourceList);
        }
      }
      if (duration == null && origin is UrlOrigin) {
        state = state.copyWith(
          message: const EditorMessage.failedToLoadUrl(),
        );
      }
    }

    if (type == SourceType.audio) {
      final hasOtherReal = state.audioSources.any((s) {
        final src = s.source;
        return src.id != id &&
            src is AudioSource &&
            src.linkedVideoSourceId == null;
      });
      if (!hasOtherReal) {
        await _extractMetadataFromOrigin(origin);
      }
    }

    if (type == SourceType.audio || type == SourceType.accompaniment) {
      await _extractThumbnailFromOrigin(origin, id);
    }

    if (origin is LocalFileOrigin) {
      await _autoDiscoverRelatedSources(origin.path);
    }

    if (type == SourceType.display &&
        source is DisplaySource &&
        source.displayType == DisplayType.video) {
      await _tryExtractAudioFromVideo(source);
    }

    return urlWarning;
  }

  // ---------------------------------------------------------------------------
  // Format / type helpers
  // ---------------------------------------------------------------------------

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

  String? getLinkedVideoName(Source source) {
    if (source is! AudioSource || source.linkedVideoSourceId == null) {
      return null;
    }
    final videoId = source.linkedVideoSourceId!;
    for (final item in state.displaySources) {
      if (item.source.id == videoId) {
        return item.source.displayName ?? getSourceName(item.source);
      }
    }
    return videoId.substring(0, 8);
  }

  bool _isVideoOrigin(SourceOrigin origin) {
    switch (origin) {
      case LocalFileOrigin(:final path):
        return _isVideoPath(path);
      case UrlOrigin(:final url):
        return _isVideoPath(url);
      case ApiOrigin():
        return true;
      case RemoteSourceOrigin():
        return false;
    }
  }

  bool _isVideoPath(String path) {
    final ext = path.split('.').last.toLowerCase();
    return ['mp4', 'mkv', 'avi', 'mov', 'webm'].contains(ext);
  }

  AudioFormat _getAudioFormat(SourceOrigin origin) {
    switch (origin) {
      case LocalFileOrigin(:final path):
        return _audioFormatFromPath(path);
      case UrlOrigin(:final url):
        return _audioFormatFromPath(url);
      case ApiOrigin():
        return AudioFormat.other;
      case RemoteSourceOrigin():
        return AudioFormat.other;
    }
  }

  AudioFormat _audioFormatFromPath(String path) {
    final ext = path.split('.').last.toLowerCase();
    return switch (ext) {
      'mp3' => AudioFormat.mp3,
      'flac' => AudioFormat.flac,
      'wav' => AudioFormat.wav,
      'aac' => AudioFormat.aac,
      'ogg' => AudioFormat.ogg,
      'm4a' => AudioFormat.m4a,
      _ => AudioFormat.other,
    };
  }

  List<String> _parseArtists(String artistString) {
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
          'mp4', 'mkv', 'avi', 'mov', 'webm',
          'jpg', 'jpeg', 'png', 'gif', 'webp',
        ];
      case SourceType.audio:
      case SourceType.accompaniment:
        return ['mp3', 'flac', 'wav', 'aac', 'ogg', 'm4a'];
      case SourceType.hover:
        return ['lrc'];
    }
  }

  // ---------------------------------------------------------------------------
  // Extraction helpers
  // ---------------------------------------------------------------------------

  Future<void> _tryExtractAudioFromVideo(DisplaySource videoSource) async {
    try {
      final audioSource = await _videoAudioExtractionService
          .createLinkedAudioSource(videoSource);

      final videoName = videoSource.displayName ?? getSourceName(videoSource);

      if (audioSource != null) {
        state = state.copyWith(
          audioSources: [
            ...state.audioSources,
            SourceWithValidation(audioSource, null),
          ],
          message: EditorMessage.audioExtracted(name: videoName),
        );
      } else {
        state = state.copyWith(
          message: EditorMessage.noAudioFound(name: videoName),
        );
      }
    } catch (e) {
      debugPrint('Video audio extraction error: $e');
    }
  }

  Future<void> _autoDiscoverRelatedSources(String filePath) async {
    try {
      final discovered =
          await _sourceAutoMatcher.discoverAndCreateSources(filePath);
      if (!discovered.hasAnySources) return;

      final addedTypes = <String>[];

      final updatedDisplay = List<SourceWithValidation>.from(state.displaySources);
      final updatedAudio = List<SourceWithValidation>.from(state.audioSources);
      final updatedAccomp =
          List<SourceWithValidation>.from(state.accompanimentSources);
      final updatedHover = List<SourceWithValidation>.from(state.hoverSources);

      _addDiscoveredToList(
          discovered.audioSources, updatedAudio, 'audio', addedTypes);
      _addDiscoveredToList(
          discovered.videoSources, updatedDisplay, 'video', addedTypes);
      _addDiscoveredToList(
          discovered.imageSources, updatedDisplay, 'image', addedTypes);
      _addDiscoveredToList(
          discovered.lyricsSources, updatedHover, 'lyrics', addedTypes);
      _addDiscoveredToList(discovered.accompanimentSources, updatedAccomp,
          'accompaniment', addedTypes);

      EditorMessage? msg;
      if (addedTypes.isNotEmpty) {
        msg = EditorMessage.autoDiscovered(types: addedTypes.join(', '));
      }

      state = state.copyWith(
        displaySources: updatedDisplay,
        audioSources: updatedAudio,
        accompanimentSources: updatedAccomp,
        hoverSources: updatedHover,
        message: msg,
      );

      for (final source in [
        ...discovered.audioSources,
        ...discovered.accompanimentSources,
      ]) {
        if (source.origin is LocalFileOrigin) {
          await _extractThumbnailFromOrigin(source.origin, source.id);
        }
      }

      for (final source in discovered.videoSources) {
        if (source.origin is LocalFileOrigin) {
          final dur = await _extractDuration(source.origin);
          if (dur != null) {
            final idx =
                state.displaySources.indexWhere((s) => s.source.id == source.id);
            if (idx != -1) {
              final updated = source.copyWith(duration: dur);
              final updatedDisplay2 =
                  List<SourceWithValidation>.from(state.displaySources);
              updatedDisplay2[idx] = SourceWithValidation(updated, null);
              state = state.copyWith(displaySources: updatedDisplay2);
            }
          }
        }
      }
    } catch (e) {
      debugPrint('Error during auto-discovery: $e');
    }
  }

  void _addDiscoveredToList<T extends Source>(
    List<T> discovered,
    List<SourceWithValidation> target,
    String label,
    List<String> addedTypes,
  ) {
    if (discovered.isEmpty) return;
    for (final source in discovered) {
      final alreadyExists = target.any((s) {
        final origin = s.source.origin;
        return origin is LocalFileOrigin &&
            source.origin is LocalFileOrigin &&
            origin.path == (source.origin as LocalFileOrigin).path;
      });
      if (!alreadyExists) {
        target.add(SourceWithValidation(source, null));
      }
    }
    if (discovered.isNotEmpty) {
      addedTypes.add('${discovered.length} $label');
    }
  }

  Future<Duration?> _extractDuration(SourceOrigin origin) async {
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
      return await _extractDurationWithMediaKit(mediaPath);
    } catch (e) {
      return null;
    }
  }

  Future<Duration?> _extractDurationWithMediaKit(String mediaPath) async {
    try {
      final player = mk.Player();
      final completer = Completer<Duration?>();
      StreamSubscription? sub;

      sub = player.stream.duration.listen((d) {
        if (d > Duration.zero && !completer.isCompleted) {
          completer.complete(d);
          sub?.cancel();
        }
      });

      await player
          .open(mk.Media(mediaPath), play: false)
          .timeout(const Duration(seconds: 10),
              onTimeout: () => throw TimeoutException('timeout'));

      final duration = await completer.future
          .timeout(const Duration(seconds: 3), onTimeout: () => null);
      await player.dispose();
      return duration;
    } catch (e) {
      debugPrint('Duration extraction error: $e');
      return null;
    }
  }

  Future<void> _extractMetadataFromOrigin(SourceOrigin origin) async {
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

      final result = await _metadataExtractor.extractFromFile(filePath);
      if (result.success && result.metadata != null) {
        state = state.copyWith(
          name: state.name.isEmpty ? result.metadata!.title : state.name,
          artistValues: state.artistValues.isEmpty && result.metadata!.artist.isNotEmpty
              ? _parseArtists(result.metadata!.artist)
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

  // ---------------------------------------------------------------------------
  // Thumbnail operations
  // ---------------------------------------------------------------------------

  Future<void> _extractThumbnailFromOrigin(
    SourceOrigin origin,
    String sourceId,
  ) async {
    try {
      if (origin is! LocalFileOrigin) return;
      final filePath = origin.path;
      final fileName = filePath.split('/').last.split('\\').last;
      final displayName = 'From: $fileName';
      if (state.availableThumbnails.containsKey(displayName)) return;

      final artworkBytes =
          await _thumbnailExtractor.extractThumbnailBytes(filePath);
      if (artworkBytes != null && artworkBytes.isNotEmpty) {
        final cachedPath =
            await ThumbnailCache.instance.cacheFromBytes(artworkBytes);
        final updatedAvail =
            Map<String, String>.from(state.availableThumbnails);
        updatedAvail[displayName] = cachedPath;
        final updatedMap =
            Map<String, String>.from(state.thumbnailToSourceId);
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

  Future<void> _extractThumbnailsSilently() async {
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
        final artworkBytes =
            await _thumbnailExtractor.extractThumbnailBytes(entry.key);
        if (artworkBytes != null && artworkBytes.isNotEmpty) {
          final cachedPath =
              await ThumbnailCache.instance.cacheFromBytes(artworkBytes);
          final updatedAvail =
              Map<String, String>.from(state.availableThumbnails);
          updatedAvail[displayName] = cachedPath;
          final updatedMap =
              Map<String, String>.from(state.thumbnailToSourceId);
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

        final artworkBytes =
            await _thumbnailExtractor.extractThumbnailBytes(entry.key);
        if (artworkBytes != null && artworkBytes.isNotEmpty) {
          final cachedPath =
              await ThumbnailCache.instance.cacheFromBytes(artworkBytes);
          final updatedAvail =
              Map<String, String>.from(state.availableThumbnails);
          updatedAvail[displayName] = cachedPath;
          final updatedMap =
              Map<String, String>.from(state.thumbnailToSourceId);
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

  Future<void> pickThumbnailFromBytes(
    Uint8List bytes,
    String fileName,
  ) async {
    final customId = 'custom_${_uuid.v4()}';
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
  // Metadata reload
  // ---------------------------------------------------------------------------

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

    final result = await _metadataExtractor.extractFromFile(filePath);
    if (result.success && result.metadata != null) {
      state = state.copyWith(
        name: result.metadata!.title,
        artistValues: _parseArtists(result.metadata!.artist),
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

  // ---------------------------------------------------------------------------
  // Online source
  // ---------------------------------------------------------------------------

  void addOnlineSource(OnlineSourceResult result, SourceType sourceType) {
    Source source;
    final origin = UrlOrigin(result.url);
    final duration =
        result.duration != null ? Duration(seconds: result.duration!) : null;

    switch (sourceType) {
      case SourceType.display:
        source = DisplaySource(
          id: _uuid.v4(), origin: origin, priority: 0,
          displayName: result.title, displayType: DisplayType.video,
          duration: duration,
        );
      case SourceType.audio:
        source = AudioSource(
          id: _uuid.v4(), origin: origin, priority: 0,
          displayName: result.title, format: AudioFormat.other,
          duration: duration,
        );
      case SourceType.accompaniment:
        source = AccompanimentSource(
          id: _uuid.v4(), origin: origin, priority: 0,
          displayName: result.title, format: AudioFormat.other,
          duration: duration,
        );
      case SourceType.hover:
        source = HoverSource(
          id: _uuid.v4(), origin: origin, priority: 0,
          displayName: result.title, format: LyricsFormat.lrc,
        );
    }

    final sv = SourceWithValidation(source, null);
    switch (sourceType) {
      case SourceType.display:
        state = state.copyWith(
          displaySources: [...state.displaySources, sv],
        );
      case SourceType.audio:
        state = state.copyWith(
          audioSources: [...state.audioSources, sv],
        );
      case SourceType.accompaniment:
        state = state.copyWith(
          accompanimentSources: [...state.accompanimentSources, sv],
        );
      case SourceType.hover:
        state = state.copyWith(
          hoverSources: [...state.hoverSources, sv],
        );
    }

    state = state.copyWith(
      message: EditorMessage.addedSource(title: result.title),
    );

    if (sourceType == SourceType.display &&
        source is DisplaySource &&
        source.displayType == DisplayType.video) {
      _tryExtractAudioFromVideo(source);
    }
  }
}

// ---------------------------------------------------------------------------
// Helper types for video removal prompt
// ---------------------------------------------------------------------------

enum VideoRemovalChoice { cancel, removeBoth, keepAudio }

class VideoRemovalQuery {
  const VideoRemovalQuery({
    required this.sources,
    required this.type,
    required this.index,
    required this.videoSource,
    required this.linkedAudio,
    required this.linkedAudioIndex,
  });
  final List<SourceWithValidation> sources;
  final SourceType type;
  final int index;
  final DisplaySource videoSource;
  final AudioSource linkedAudio;
  final int linkedAudioIndex;
}

/// Typed messages emitted by the ViewModel.
sealed class EditorMessage {
  const EditorMessage();

  const factory EditorMessage.cannotSaveInPlaceNoLocations() =
      CannotSaveInPlaceNoLocationsMsg;
  const factory EditorMessage.failedToLoadUrl() = FailedToLoadUrlMsg;
  const factory EditorMessage.noAudioSourcesForMetadata() =
      NoAudioSourcesForMetadataMsg;
  const factory EditorMessage.cannotExtractFromApi() = CannotExtractFromApiMsg;
  const factory EditorMessage.metadataReloaded() = MetadataReloadedMsg;
  const factory EditorMessage.audioExtracted({required String name}) =
      AudioExtractedMsg;
  const factory EditorMessage.noAudioFound({required String name}) =
      NoAudioFoundMsg;
  const factory EditorMessage.autoDiscovered({required String types}) =
      AutoDiscoveredMsg;
  const factory EditorMessage.addedSource({required String title}) =
      AddedSourceMsg;
  const factory EditorMessage.error({required String detail}) = ErrorMsg;
}

class CannotSaveInPlaceNoLocationsMsg extends EditorMessage {
  const CannotSaveInPlaceNoLocationsMsg();
}

class FailedToLoadUrlMsg extends EditorMessage {
  const FailedToLoadUrlMsg();
}

class NoAudioSourcesForMetadataMsg extends EditorMessage {
  const NoAudioSourcesForMetadataMsg();
}

class CannotExtractFromApiMsg extends EditorMessage {
  const CannotExtractFromApiMsg();
}

class MetadataReloadedMsg extends EditorMessage {
  const MetadataReloadedMsg();
}

class AudioExtractedMsg extends EditorMessage {
  const AudioExtractedMsg({required this.name});
  final String name;
}

class NoAudioFoundMsg extends EditorMessage {
  const NoAudioFoundMsg({required this.name});
  final String name;
}

class AutoDiscoveredMsg extends EditorMessage {
  const AutoDiscoveredMsg({required this.types});
  final String types;
}

class AddedSourceMsg extends EditorMessage {
  const AddedSourceMsg({required this.title});
  final String title;
}

class ErrorMsg extends EditorMessage {
  const ErrorMsg({required this.detail});
  final String detail;
}

final songUnitEditorViewModelProvider =
    NotifierProvider.family<SongUnitEditorNotifier, SongUnitEditorState, String?>(
        SongUnitEditorNotifier.new);
