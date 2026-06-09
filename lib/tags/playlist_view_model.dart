import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:uuid/uuid.dart';

import '../app/providers.dart';
import '../data/playback_state_storage.dart';
import '../library/library_repository.dart';
import '../models/song_unit.dart';
import '../player/playback_mode.dart';
import '../player/player_view_model.dart';
import '../settings/settings_repository.dart';
import 'playlist_playback_mixin.dart';
import 'playlist_queue_mixin.dart';
import 'tag_repository.dart';

part 'playlist_view_model.freezed.dart';

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

@freezed
abstract class PlaylistState with _$PlaylistState {
  const factory PlaylistState({
    @Default('default') String activeQueueId,
    @Default([]) List<SongUnit> currentQueueSongs,
    @Default(false) bool isLoading,
    String? error,
    @Default(PlaybackMode.sequential) PlaybackMode playbackMode,
    @Default(-1) int cachedCurrentIndex,
    @Default(false) bool cachedRemoveAfterPlay,
  }) = _PlaylistState;
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class PlaylistNotifier extends Notifier<PlaylistState>
    with PlaylistQueueMixin, PlaylistPlaybackMixin {
  @override
  late final LibraryRepository libraryRepository;
  @override
  late final TagRepository tagRepository;
  @override
  late final SettingsRepository settingsRepository;
  @override
  late final PlaybackStateStorage playbackStateStorage;
  @override
  late final PlayerNotifier playerNotifier;
  @override
  late final Random random;
  @override
  late final Uuid uuid;

  StreamSubscription<LibraryEvent>? librarySubscription;
  Timer? saveDebounceTimer;

  @override
  PlaylistState build() {
    libraryRepository = ref.watch(libraryRepositoryProvider);
    tagRepository = ref.watch(tagRepositoryProvider);
    settingsRepository = ref.watch(settingsRepositoryProvider);
    playbackStateStorage = ref.watch(playbackStateStorageProvider);
    playerNotifier = ref.watch(playerViewModelProvider.notifier);
    random = Random();
    uuid = const Uuid();

    librarySubscription = libraryRepository.events.listen(
      onLibraryEvent,
      onError: onLibraryError,
    );
    ref.onDispose(() {
      librarySubscription?.cancel();
      saveDebounceTimer?.cancel();
    });

    loadActiveQueue();
    return const PlaylistState();
  }

  /// Get the active queue ID
  String get activeQueueId => state.activeQueueId;

  /// Current playback queue (songs in active queue)
  List<SongUnit> get queue => List.unmodifiable(state.currentQueueSongs);

  /// Current index in the queue (-1 if nothing playing)
  int get currentIndex => state.cachedCurrentIndex;

  /// Number of songs in the queue
  int get queueLength => state.currentQueueSongs.length;

  /// Whether the queue is empty
  bool get isEmpty => state.currentQueueSongs.isEmpty;

  /// Whether the playlist is loading
  bool get isLoading => state.isLoading;

  /// Error message if any
  String? get error => state.error;

  /// Current playback mode
  PlaybackMode get playbackMode => state.playbackMode;

  /// Whether to remove song from queue after playing (from active queue)
  bool get removeAfterPlay => state.cachedRemoveAfterPlay;
}

// ---------------------------------------------------------------------------
// Song Group helper
// ---------------------------------------------------------------------------

/// Helper class for grouping songs by playlist
class SongGroup {
  const SongGroup({
    required this.playlistId,
    required this.isLocked,
    required this.songs,
  });

  final String? playlistId;
  final bool isLocked;
  final List<SongUnit> songs;
}

final playlistViewModelProvider =
    NotifierProvider<PlaylistNotifier, PlaylistState>(PlaylistNotifier.new);
