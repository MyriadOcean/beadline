/// Test-support adapter bridging the legacy tag API used by the property tests
/// onto the current Rust-backed (FRB) types.
///
/// The production code migrated `Tag`/`TagMetadata`/`TagItem` to
/// `lib/src/rust/api/tag_api.dart` (re-exported by
/// `lib/models/tag_extensions.dart`), replacing the hand-written freezed
/// models. Those FRB types are immutable, have **no default values**, no
/// `copyWith`, and renamed a few members:
///
/// | legacy / older-FRB shape   | current FRB shape            |
/// |----------------------------|------------------------------|
/// | `Tag(type: ...)`           | `Tag(tagType: ...)`          |
/// | `tag.playlistMetadata`     | `tag.metadata`               |
/// | `tag.copyWith(...)`        | none — rebuild               |
/// | `TagItem(type: ...)`       | `TagItem(itemType: ...)`     |
/// | `TagItem` `inheritLock`    | now required                 |
/// | `TagItemType.collectionReference` | `TagItemType.tagReference` |
/// | `PlaylistMetadata`         | `TagMetadata`                |
///
/// Rewriting every property-test call site to the new shape would add noise
/// without adding coverage, so this file keeps the tests on the API they were
/// written against and maps it onto the FRB types underneath.
///
/// **Test-support only — never imported by `lib/`.**
library;

import 'package:beadline/models/tag_extensions.dart';

/// Constructs an FRB [Tag] using the legacy parameter names.
///
/// Defaults mirror the old freezed model's `@Default`s so that a call site
/// that omitted a parameter keeps behaving the way it did before the
/// migration.
Tag makeTag({
  required String id,
  required String name,
  String? key,
  TagType type = TagType.builtIn,
  String? parentId,
  TagMetadata? metadata,
  List<String> aliasNames = const [],
  bool includeChildren = true,
  bool isGroup = false,
  bool isLocked = false,
  int displayOrder = 0,
}) =>
    Tag(
      id: id,
      name: name,
      key: key,
      tagType: type,
      parentId: parentId,
      aliasNames: aliasNames,
      includeChildren: includeChildren,
      isGroup: isGroup,
      isLocked: isLocked,
      displayOrder: displayOrder,
      metadata: metadata,
    );

/// Legacy `type` getter on top of the immutable FRB [Tag]; lib's
/// `TagExtensions` already provides `copyWith`.
extension LegacyTagAccessors on Tag {
  TagType get type => tagType;

  TagMetadata? get playlistMetadata => metadata;
}

/// Constructs an FRB [TagItem] using the older `type:` parameter name.
///
/// `inheritLock` defaulted to `false` because it used to be optional.
TagItem makeItem({
  required String id,
  required TagItemType type,
  required String targetId,
  required int order,
  bool inheritLock = false,
}) =>
    TagItem(
      id: id,
      itemType: type,
      targetId: targetId,
      order: order,
      inheritLock: inheritLock,
    );

/// Legacy `type` getter on top of the immutable FRB [TagItem]; lib's
/// `TagItemExtensions` already provides `copyWith`.
extension LegacyTagItemAccessors on TagItem {
  TagItemType get type => itemType;
}

/// Replaces the old `PlaylistMetadata.empty({bool isQueue})` factory.
TagMetadata testMetadata({
  bool isQueue = false,
  bool isLocked = false,
  int displayOrder = 0,
  List<TagItem> items = const [],
  int currentIndex = -1,
  int playbackPositionMs = 0,
  bool wasPlaying = false,
  bool removeAfterPlay = false,
  DateTime? createdAt,
  DateTime? updatedAt,
}) {
  final now = createdAt ?? DateTime.now();
  return TagMetadata(
    isLocked: isLocked,
    displayOrder: displayOrder,
    items: items,
    currentIndex: currentIndex,
    playbackPositionMs: playbackPositionMs,
    wasPlaying: wasPlaying,
    removeAfterPlay: removeAfterPlay,
    isQueue: isQueue,
    createdAt: now,
    updatedAt: updatedAt ?? now,
  );
}
