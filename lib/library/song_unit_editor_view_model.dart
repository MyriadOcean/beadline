import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:uuid/uuid.dart';

import '../models/song_unit.dart';
import '../models/source.dart';
import '../player/metadata_extractor.dart';
import '../player/thumbnail_extractor.dart';
import '../settings/settings_view_model.dart';
import 'editor_basic_fields_mixin.dart';
import 'editor_source_management_mixin.dart';
import 'editor_tag_operations_mixin.dart';
import 'library_view_model.dart';
import 'song_unit_editor/source_with_validation.dart';
import 'source_auto_matcher.dart';
import 'video_audio_extraction_service.dart';

part 'song_unit_editor_view_model.freezed.dart';

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

@freezed
abstract class SongUnitEditorState with _$SongUnitEditorState {
  const factory SongUnitEditorState({
    @Default('') String name,
    @Default('') String album,
    @Default('') String time,
    @Default([]) List<String> artistValues,
    String? thumbnailPath,
    @Default({}) Map<String, String> availableThumbnails,
    @Default({}) Map<String, String> thumbnailToSourceId,
    @Default(false) bool isExtractingThumbnails,
    @Default([]) List<SourceWithValidation> displaySources,
    @Default([]) List<SourceWithValidation> audioSources,
    @Default([]) List<SourceWithValidation> accompanimentSources,
    @Default([]) List<SourceWithValidation> hoverSources,
    @Default({}) Set<String> selectedUserTagIds,
    @Default(false) bool isLoading,
    @Default(false) bool isEditing,
    SongUnit? originalSongUnit,
    EditorMessage? message,
    @Default(false) bool shouldPop,
  }) = _SongUnitEditorState;
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class SongUnitEditorNotifier extends Notifier<SongUnitEditorState>
    with
        EditorBasicFieldsMixin,
        EditorSourceManagementMixin,
        EditorTagOperationsMixin {
  SongUnitEditorNotifier([this.songUnitId]);
  final String? songUnitId;

  @override
  late LibraryNotifier libraryNotifier;
  @override
  late SettingsNotifier settingsNotifier;
  @override
  late Uuid uuid;
  @override
  late MetadataExtractor metadataExtractor;
  @override
  late ThumbnailExtractor thumbnailExtractor;
  @override
  late SourceAutoMatcher sourceAutoMatcher;
  @override
  late VideoAudioExtractionService videoAudioExtractionService;

  @override
  SongUnitEditorState build() {
    libraryNotifier = ref.watch(libraryViewModelProvider.notifier);
    settingsNotifier = ref.watch(settingsViewModelProvider.notifier);
    uuid = const Uuid();
    metadataExtractor = MetadataExtractor();
    thumbnailExtractor = ThumbnailExtractor();
    sourceAutoMatcher = SourceAutoMatcher();
    videoAudioExtractionService = VideoAudioExtractionService();

    if (songUnitId != null) {
      Future.microtask(() => loadSongUnit(songUnitId!));
    }

    // Always start with a fresh state — the family provider may be cached
    return const SongUnitEditorState();
  }

  bool get hasAudioSources =>
      state.audioSources.isNotEmpty || state.accompanimentSources.isNotEmpty;

  /// Reset to fresh empty state for creating a new song unit.
  /// The family provider caches by key, so null-keyed instances retain stale data.
  void resetForNew() {
    state = const SongUnitEditorState();
  }

  EditorMessage? consumeMessage() {
    final msg = state.message;
    state = state.copyWith(message: null);
    return msg;
  }

  bool consumeShouldPop() {
    final v = state.shouldPop;
    state = state.copyWith(shouldPop: false);
    return v;
  }

  // Getters kept for UI binding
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
    NotifierProvider.family<
      SongUnitEditorNotifier,
      SongUnitEditorState,
      String?
    >(SongUnitEditorNotifier.new);
