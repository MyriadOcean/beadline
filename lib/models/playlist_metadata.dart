import 'package:freezed_annotation/freezed_annotation.dart';

part 'playlist_metadata.freezed.dart';
part 'playlist_metadata.g.dart';

/// Type of item in a playlist
enum PlaylistItemType {
  songUnit, // Direct song unit member
  collectionReference, // Reference to another collection (playlist/group)
}

/// Single item in a playlist
@freezed
abstract class PlaylistItem with _$PlaylistItem {
  const factory PlaylistItem({
    required String id,
    required PlaylistItemType type,
    required String targetId,
    required int order,
    @Default(true) bool inheritLock,
  }) = _PlaylistItem;

  factory PlaylistItem.fromJson(Map<String, dynamic> json) =>
      _$PlaylistItemFromJson(json);
}

/// Metadata for collection tags (playlists/queues)
@freezed
abstract class PlaylistMetadata with _$PlaylistMetadata {

  const factory PlaylistMetadata({
    required bool isLocked,
    required int displayOrder,
    required List<PlaylistItem> items,
    required DateTime createdAt,
    required DateTime updatedAt,
    @Default(-1) int currentIndex,
    @Default(0) int playbackPositionMs,
    @Default(false) bool wasPlaying,
    @Default(false) bool removeAfterPlay,
    @Default(false) bool isQueue,
  }) = _PlaylistMetadata;
  const PlaylistMetadata._();

  /// Create an empty collection metadata
  factory PlaylistMetadata.empty({bool isQueue = false}) {
    final now = DateTime.now();
    return PlaylistMetadata(
      isLocked: false,
      displayOrder: 0,
      items: const [],
      createdAt: now,
      updatedAt: now,
      isQueue: isQueue,
    );
  }

  factory PlaylistMetadata.fromJson(Map<String, dynamic> json) =>
      _$PlaylistMetadataFromJson(json);

  /// Check if this collection is currently being played
  bool get isPlaying => currentIndex >= 0;

  /// Check if this collection has any playback state
  bool get hasPlaybackState =>
      currentIndex != -1 ||
      playbackPositionMs != 0 ||
      wasPlaying;
}
