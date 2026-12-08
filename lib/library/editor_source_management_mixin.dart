import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../models/online_provider_config.dart';
import '../models/source.dart';
import '../models/source_origin.dart';
import '../player/metadata_extractor.dart';
import '../player/thumbnail_extractor.dart';
import '../settings/settings_view_model.dart';
import 'library_view_model.dart';
import 'song_unit_editor/source_with_validation.dart';
import 'song_unit_editor_view_model.dart'
    show
        SongUnitEditorState,
        EditorMessage,
        VideoRemovalQuery,
        VideoRemovalChoice;
import 'source_auto_matcher.dart';
import 'video_audio_extraction_service.dart';

mixin EditorSourceManagementMixin on Notifier<SongUnitEditorState> {
  LibraryNotifier get libraryNotifier;
  SettingsNotifier get settingsNotifier;
  Uuid get uuid;
  MetadataExtractor get metadataExtractor;
  ThumbnailExtractor get thumbnailExtractor;
  SourceAutoMatcher get sourceAutoMatcher;
  VideoAudioExtractionService get videoAudioExtractionService;

  // Abstract declarations from other mixins
  Future<Duration?> extractDuration(SourceOrigin origin);
  Future<void> extractMetadataFromOrigin(SourceOrigin origin);
  Future<void> extractThumbnailFromOrigin(SourceOrigin origin, String sourceId);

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

  // ---------------------------------------------------------------------------
  // Source operations
  // ---------------------------------------------------------------------------

  void reorderSources(
    List<SourceWithValidation> sources,
    SourceType type,
    int oldIndex,
    int newIndex,
  ) {
    final mutable = List<SourceWithValidation>.from(sources);
    if (newIndex > oldIndex) newIndex--;
    final item = mutable.removeAt(oldIndex);
    mutable.insert(newIndex, item);
    updateSourcePriorities(mutable, type);
    emitSourceState(type, mutable);
  }

  void replaceSource(
    List<SourceWithValidation> sources,
    SourceType type,
    int index,
    SourceWithValidation newItem,
  ) {
    final mutable = List<SourceWithValidation>.from(sources);
    mutable[index] = newItem;
    emitSourceState(type, mutable);
  }

  VideoRemovalQuery? prepareRemoveSource(
    List<SourceWithValidation> sources,
    SourceType type,
    int index,
  ) {
    final mutable = List<SourceWithValidation>.from(sources);
    if (type == SourceType.display) {
      final source = mutable[index].source;
      if (source is DisplaySource && source.displayType == DisplayType.video) {
        for (var i = 0; i < state.audioSources.length; i++) {
          final audio = state.audioSources[i].source;
          if (audio is AudioSource && audio.linkedVideoSourceId == source.id) {
            return VideoRemovalQuery(
              sources: mutable,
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
    mutable.removeAt(index);
    updateSourcePriorities(mutable, type);
    emitSourceState(type, mutable);
    return null;
  }

  void executeVideoRemoval(VideoRemovalQuery query, VideoRemovalChoice choice) {
    switch (choice) {
      case VideoRemovalChoice.cancel:
        return;
      case VideoRemovalChoice.removeBoth:
        query.sources.removeAt(query.index);
        updateSourcePriorities(query.sources, query.type);
        final updatedAudio = List<SourceWithValidation>.from(
          state.audioSources,
        );
        updatedAudio.removeAt(query.linkedAudioIndex);
        updateSourcePriorities(updatedAudio, SourceType.audio);
        state = state.copyWith(
          displaySources: List.from(query.sources),
          audioSources: updatedAudio,
        );
      case VideoRemovalChoice.keepAudio:
        query.sources.removeAt(query.index);
        updateSourcePriorities(query.sources, query.type);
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
        final updatedAudio = List<SourceWithValidation>.from(
          state.audioSources,
        );
        updatedAudio[query.linkedAudioIndex] = SourceWithValidation(
          updated,
          state.audioSources[query.linkedAudioIndex].error,
        );
        updateSourcePriorities(updatedAudio, SourceType.audio);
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
    final mutable = List<SourceWithValidation>.from(sources);
    final item = mutable[index];
    Source updated;
    switch (type) {
      case SourceType.display:
        updated = (item.source as DisplaySource).copyWith(offset: offset);
      case SourceType.audio:
        updated = (item.source as AudioSource).copyWith(offset: offset);
      case SourceType.accompaniment:
        updated = (item.source as AccompanimentSource).copyWith(offset: offset);
      case SourceType.hover:
        updated = (item.source as HoverSource).copyWith(offset: offset);
    }
    mutable[index] = SourceWithValidation(updated, item.error);
    emitSourceState(type, mutable);
  }

  void updateSourceDisplayName(
    List<SourceWithValidation> sources,
    SourceType type,
    int index,
    String? displayName,
  ) {
    final mutable = List<SourceWithValidation>.from(sources);
    final item = mutable[index];
    Source updated;
    switch (type) {
      case SourceType.display:
        updated = (item.source as DisplaySource).copyWith(
          displayName: displayName,
        );
      case SourceType.audio:
        updated = (item.source as AudioSource).copyWith(
          displayName: displayName,
        );
      case SourceType.accompaniment:
        updated = (item.source as AccompanimentSource).copyWith(
          displayName: displayName,
        );
      case SourceType.hover:
        updated = (item.source as HoverSource).copyWith(
          displayName: displayName,
        );
    }
    mutable[index] = SourceWithValidation(updated, item.error);
    emitSourceState(type, mutable);
  }

  void updateSourcePriorities(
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

  void emitSourceState(SourceType type, List<SourceWithValidation> sources) {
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
        return List<SourceWithValidation>.from(state.displaySources);
      case SourceType.audio:
        return List<SourceWithValidation>.from(state.audioSources);
      case SourceType.accompaniment:
        return List<SourceWithValidation>.from(state.accompanimentSources);
      case SourceType.hover:
        return List<SourceWithValidation>.from(state.hoverSources);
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

  // ---------------------------------------------------------------------------
  // Add source
  // ---------------------------------------------------------------------------

  Future<bool> addSource(SourceType type, SourceOrigin origin) async {
    final id = uuid.v4();
    Source source;
    var urlWarning = false;
    if (origin is UrlOrigin &&
        (type == SourceType.audio ||
            type == SourceType.accompaniment ||
            type == SourceType.display)) {
      final uri = Uri.tryParse(origin.url);
      if (uri != null) {
        final path = uri.path.toLowerCase();
        final hasMediaExtension =
            path.endsWith('.mp3') ||
            path.endsWith('.m4a') ||
            path.endsWith('.aac') ||
            path.endsWith('.wav') ||
            path.endsWith('.flac') ||
            path.endsWith('.ogg') ||
            path.endsWith('.mp4') ||
            path.endsWith('.mkv') ||
            path.endsWith('.webm') ||
            path.endsWith('.avi') ||
            path.endsWith('.mov');
        if (!hasMediaExtension) urlWarning = true;
      }
    }
    switch (type) {
      case SourceType.display:
        source = DisplaySource(
          id: id,
          origin: origin,
          priority: state.displaySources.length,
          displayType: isVideoOrigin(origin)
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
          format: getAudioFormat(origin),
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
          format: getAudioFormat(origin),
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
      final duration = await extractDuration(origin);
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
              updatedSource = (sourceList[idx].source as AudioSource).copyWith(
                duration: duration,
              );
            case SourceType.accompaniment:
              updatedSource = (sourceList[idx].source as AccompanimentSource)
                  .copyWith(duration: duration);
            default:
              updatedSource = sourceList[idx].source;
          }
          sourceList[idx] = SourceWithValidation(updatedSource, null);
          emitSourceState(type, sourceList);
        }
      }
      if (duration == null && origin is UrlOrigin) {
        state = state.copyWith(message: const EditorMessage.failedToLoadUrl());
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
        await extractMetadataFromOrigin(origin);
      }
    }
    // Also extract metadata from video sources (title auto-fill)
    if (type == SourceType.display &&
        source is DisplaySource &&
        source.displayType == DisplayType.video &&
        state.name.isEmpty) {
      await extractMetadataFromOrigin(origin);
    }
    if (type == SourceType.audio || type == SourceType.accompaniment) {
      await extractThumbnailFromOrigin(origin, id);
    }
    if (origin is LocalFileOrigin) {
      await autoDiscoverRelatedSources(origin.path);
    }
    if (type == SourceType.display &&
        source is DisplaySource &&
        source.displayType == DisplayType.video) {
      await tryExtractAudioFromVideo(source);
    }
    return urlWarning;
  }

  void addOnlineSource(OnlineSourceResult result, SourceType sourceType) {
    Source source;
    final origin = UrlOrigin(result.url);
    final duration = result.duration != null
        ? Duration(seconds: result.duration!)
        : null;
    switch (sourceType) {
      case SourceType.display:
        source = DisplaySource(
          id: uuid.v4(),
          origin: origin,
          priority: 0,
          displayName: result.title,
          displayType: DisplayType.video,
          duration: duration,
        );
      case SourceType.audio:
        source = AudioSource(
          id: uuid.v4(),
          origin: origin,
          priority: 0,
          displayName: result.title,
          format: AudioFormat.other,
          duration: duration,
        );
      case SourceType.accompaniment:
        source = AccompanimentSource(
          id: uuid.v4(),
          origin: origin,
          priority: 0,
          displayName: result.title,
          format: AudioFormat.other,
          duration: duration,
        );
      case SourceType.hover:
        source = HoverSource(
          id: uuid.v4(),
          origin: origin,
          priority: 0,
          displayName: result.title,
          format: LyricsFormat.lrc,
        );
    }
    final sv = SourceWithValidation(source, null);
    switch (sourceType) {
      case SourceType.display:
        state = state.copyWith(displaySources: [...state.displaySources, sv]);
      case SourceType.audio:
        state = state.copyWith(audioSources: [...state.audioSources, sv]);
      case SourceType.accompaniment:
        state = state.copyWith(
          accompanimentSources: [...state.accompanimentSources, sv],
        );
      case SourceType.hover:
        state = state.copyWith(hoverSources: [...state.hoverSources, sv]);
    }
    state = state.copyWith(
      message: EditorMessage.addedSource(title: result.title),
    );
    if (sourceType == SourceType.display &&
        source is DisplaySource &&
        source.displayType == DisplayType.video) {
      tryExtractAudioFromVideo(source);
    }
  }

  // ---------------------------------------------------------------------------
  // Format / type helpers
  // ---------------------------------------------------------------------------

  bool isVideoOrigin(SourceOrigin origin) {
    switch (origin) {
      case LocalFileOrigin(:final path):
        return isVideoPath(path);
      case UrlOrigin(:final url):
        return isVideoPath(url);
      case ApiOrigin():
        return true;
      case RemoteSourceOrigin():
        return false;
    }
  }

  bool isVideoPath(String path) {
    final ext = path.split('.').last.toLowerCase();
    return ['mp4', 'mkv', 'avi', 'mov', 'webm'].contains(ext);
  }

  AudioFormat getAudioFormat(SourceOrigin origin) {
    switch (origin) {
      case LocalFileOrigin(:final path):
        return audioFormatFromPath(path);
      case UrlOrigin(:final url):
        return audioFormatFromPath(url);
      case ApiOrigin():
        return AudioFormat.other;
      case RemoteSourceOrigin():
        return AudioFormat.other;
    }
  }

  AudioFormat audioFormatFromPath(String path) {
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

  // ---------------------------------------------------------------------------
  // Extraction helpers
  // ---------------------------------------------------------------------------

  Future<void> tryExtractAudioFromVideo(DisplaySource videoSource) async {
    try {
      final audioSource = await videoAudioExtractionService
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

  Future<void> autoDiscoverRelatedSources(String filePath) async {
    try {
      final discovered = await sourceAutoMatcher.discoverAndCreateSources(
        filePath,
      );
      if (!discovered.hasAnySources) return;
      final addedTypes = <String>[];
      final updatedDisplay = List<SourceWithValidation>.from(
        state.displaySources,
      );
      final updatedAudio = List<SourceWithValidation>.from(state.audioSources);
      final updatedAccomp = List<SourceWithValidation>.from(
        state.accompanimentSources,
      );
      final updatedHover = List<SourceWithValidation>.from(state.hoverSources);
      addDiscoveredToList(
        discovered.audioSources,
        updatedAudio,
        'audio',
        addedTypes,
      );
      addDiscoveredToList(
        discovered.videoSources,
        updatedDisplay,
        'video',
        addedTypes,
      );
      addDiscoveredToList(
        discovered.imageSources,
        updatedDisplay,
        'image',
        addedTypes,
      );
      addDiscoveredToList(
        discovered.lyricsSources,
        updatedHover,
        'lyrics',
        addedTypes,
      );
      addDiscoveredToList(
        discovered.accompanimentSources,
        updatedAccomp,
        'accompaniment',
        addedTypes,
      );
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
          await extractThumbnailFromOrigin(source.origin, source.id);
        }
      }
      for (final source in discovered.videoSources) {
        if (source.origin is LocalFileOrigin) {
          final dur = await extractDuration(source.origin);
          if (dur != null) {
            final idx = state.displaySources.indexWhere(
              (s) => s.source.id == source.id,
            );
            if (idx != -1) {
              final updated = source.copyWith(duration: dur);
              final updatedDisplay2 = List<SourceWithValidation>.from(
                state.displaySources,
              );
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

  void addDiscoveredToList<T extends Source>(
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
}
