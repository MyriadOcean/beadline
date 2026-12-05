/// Shared test infrastructure for collection / queue property tests.
///
/// This file used to also host Properties 21, 22, 26 and 27 (shuffle with
/// locks). Those asserted against `MockTagRepository`, so they verified the
/// mock rather than the product, and have moved to Rust where the shuffle,
/// deduplicate and deep-copy implementations actually live:
/// `crates/beadline-tags/tests/property_collection_shuffle.rs`.
///
/// What remains — the mocks, generators and `ShuffleTestContext` — is imported
/// by 11 other test files.
library;

import 'dart:async';
import 'dart:math';

import 'package:beadline/app/providers.dart';
import 'package:beadline/data/playback_state_storage.dart';
import 'package:beadline/library/entry_point_file_service.dart';
import 'package:beadline/library/library_repository.dart';
import 'package:beadline/library/path_resolver.dart';
import 'package:beadline/models/library_location.dart';
import 'package:beadline/models/metadata.dart';
import 'package:beadline/models/playback_preferences.dart';
import 'package:beadline/models/song_unit.dart';
import 'package:beadline/models/source_collection.dart';
import 'package:beadline/models/tag_extensions.dart';
import 'package:beadline/player/player_view_model.dart';
import 'package:beadline/settings/settings_repository.dart';
import 'package:beadline/sharing/sharing_layer.dart';
import 'package:beadline/tags/tag_repository.dart';
import 'package:beadline/tags/tag_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import 'tag_test_support.dart';

// ============================================================================
// Test generators
// ============================================================================

class ShuffleTestGenerators {
  static final Random _random = Random();
  static const Uuid _uuid = Uuid();

  static String id() => _uuid.v4();

  static int randomInt(int min, int max) =>
      min + _random.nextInt(max - min + 1);

  static SongUnit makeSongUnit({String? title}) {
    return SongUnit(
      id: _uuid.v4(),
      metadata: Metadata(
        title: title ?? 'Song_${_random.nextInt(10000)}',
        artists: const ['Artist'],
        album: 'Album',
        duration: Duration(seconds: 60 + _random.nextInt(240)),
      ),
      sources: const SourceCollection(),
      preferences: PlaybackPreferences.defaults(),
    );
  }
}

// ============================================================================
// In-memory storage helpers
// ============================================================================

class InMemorySongUnitStorage {
  final Map<String, SongUnit> _songUnits = {};
  void add(SongUnit su) => _songUnits[su.id] = su;
  void update(SongUnit su) => _songUnits[su.id] = su;
  void delete(String id) => _songUnits.remove(id);
  SongUnit? get(String id) => _songUnits[id];
  List<SongUnit> getAll() => _songUnits.values.toList();
  void clear() => _songUnits.clear();
}

class InMemoryTagStorage {
  final Map<String, Tag> _tags = {};
  final Map<String, String> _aliases = {};
  int _idCounter = 0;

  String generateId() => 'tag_${_idCounter++}';
  void add(Tag tag) => _tags[tag.id] = tag;
  void delete(String id) {
    _tags.remove(id);
    _aliases.removeWhere((_, primaryId) => primaryId == id);
  }

  Tag? get(String id) => _tags[id];
  Tag? getByName(String name) {
    for (final tag in _tags.values) {
      if (tag.name == name) return tag;
    }
    return null;
  }

  List<Tag> getAll() => _tags.values.toList();
  List<Tag> getByType(TagType type) =>
      _tags.values.where((t) => t.type == type).toList();
  void addAlias(String aliasName, String primaryTagId) =>
      _aliases[aliasName] = primaryTagId;
  void removeAlias(String aliasName) => _aliases.remove(aliasName);
  String? resolveAlias(String aliasName) => _aliases[aliasName];
  void clear() {
    _tags.clear();
    _aliases.clear();
    _idCounter = 0;
  }
}

// ============================================================================
// Mock implementations
// ============================================================================

class MockLibraryRepository implements LibraryRepository {
  MockLibraryRepository(this._storage);
  final InMemorySongUnitStorage _storage;
  final StreamController<LibraryEvent> _eventController =
      StreamController<LibraryEvent>.broadcast();

  @override
  Stream<LibraryEvent> get events => _eventController.stream;
  @override
  Future<void> addSongUnit(SongUnit su) async {
    _storage.add(su);
    _eventController.add(SongUnitAdded(su));
  }

  @override
  Future<void> updateSongUnit(SongUnit su) async {
    _storage.update(su);
    _eventController.add(SongUnitUpdated(su));
  }

  @override
  Future<void> deleteSongUnit(String id) async {
    _storage.delete(id);
    _eventController.add(SongUnitDeleted(id));
  }

  @override
  Future<SongUnit?> getSongUnit(String id) async => _storage.get(id);
  @override
  Future<List<SongUnit>> getAllSongUnits() async => _storage.getAll();
  @override
  Future<List<SongUnit>> getSongUnitsByHash(String hash) async =>
      _storage.getAll().where((s) => s.calculateHash() == hash).toList();
  @override
  Future<bool> existsByHash(String hash) async =>
      _storage.getAll().any((s) => s.calculateHash() == hash);
  @override
  Future<List<SongUnit>> getSongUnitsPaginated({
    required int page,
    int pageSize = 50,
  }) async {
    final all = _storage.getAll();
    final start = page * pageSize;
    if (start >= all.length) return [];
    return all.sublist(start, (start + pageSize).clamp(0, all.length));
  }

  @override
  Future<int> getSongUnitCount() async => _storage.getAll().length;
  @override
  Future<List<SongUnit>> getByLibraryLocation(String id) async =>
      _storage.getAll().where((s) => s.libraryLocationId == id).toList();
  @override
  Future<List<SongUnit>> getSongUnitsWithoutLibraryLocation() async =>
      _storage.getAll().where((s) => s.libraryLocationId == null).toList();
  @override
  Future<List<SongUnit>> getAggregatedFromLibraryLocations(
    List<String> ids,
  ) async {
    if (ids.isEmpty) return _storage.getAll();
    return _storage
        .getAll()
        .where((s) => ids.contains(s.libraryLocationId))
        .toList();
  }

  @override
  Future<List<SongUnit>> getByStorageLocation(String id) =>
      getByLibraryLocation(id);
  @override
  Future<List<SongUnit>> getSongUnitsWithoutStorageLocation() =>
      getSongUnitsWithoutLibraryLocation();
  @override
  Future<List<SongUnit>> getAggregatedFromStorageLocations(List<String> ids) =>
      getAggregatedFromLibraryLocations(ids);
  @override
  void clearCache() {}
  @override
  Future<SongUnit> moveSongUnit({
    required String songUnitId,
    required LibraryLocation sourceLocation,
    required LibraryLocation destinationLocation,
    required EntryPointFileService entryPointFileService,
    required PathResolver pathResolver,
    String? sourceEntryPointPath,
    String? destinationDirectory,
  }) async => throw UnimplementedError();

  @override
  Future<bool> hasTemporarySongUnitForPath(String filePath) async => false;

  @override
  Future<List<SongUnit>> getTemporarySongUnits() async =>
      _storage.getAll().where((s) => s.isTemporary).toList();

  @override
  Future<void> deleteAllTemporarySongUnits() async {
    for (final s in _storage.getAll().where((s) => s.isTemporary).toList()) {
      _storage.delete(s.id);
    }
  }

  @override
  Future<void> deleteTemporarySongUnitByPath(String filePath) async {}

  @override
  void dispose() => _eventController.close();
}

class MockTagRepository implements TagRepository {
  MockTagRepository(this._storage);
  final InMemoryTagStorage _storage;
  final StreamController<TagEvent> _eventController =
      StreamController<TagEvent>.broadcast(sync: true);

  @override
  Stream<TagEvent> get events => _eventController.stream;
  @override
  Future<Tag?> getTag(String id) async => _storage.get(id);
  @override
  Future<Tag?> getTagByName(String name) async => _storage.getByName(name);
  @override
  Future<Tag> createTag(String name, {String? parentId}) async {
    final id = _storage.generateId();
    final tag = makeTag(id: id, name: name, type: TagType.user, parentId: parentId);
    _storage.add(tag);
    _eventController.add(TagCreated(tag));
    return tag;
  }

  @override
  Future<Tag> createAutomaticTag(String name, {String? parentId}) async {
    final existing = _storage.getByName(name);
    if (existing != null) return existing;
    final id = _storage.generateId();
    final tag = makeTag(
      id: id,
      name: name,
      type: TagType.automatic,
      parentId: parentId,
    );
    _storage.add(tag);
    _eventController.add(TagCreated(tag));
    return tag;
  }

  @override
  Future<void> deleteTag(String id) async {
    _storage.delete(id);
    _eventController.add(TagDeleted(id));
  }

  @override
  Future<Tag> updateTag(Tag tag) async {
    _storage.add(tag);
    _eventController.add(TagUpdated(tag));
    return tag;
  }

  @override
  Future<void> addAlias(String primaryTagId, String aliasName) async {
    _storage.addAlias(aliasName, primaryTagId);
    _eventController.add(AliasAdded(aliasName, primaryTagId));
  }

  @override
  Future<void> removeAlias(String primaryTagId, String aliasName) async {
    _storage.removeAlias(aliasName);
  }

  @override
  Future<Tag?> resolveAlias(String aliasName) async {
    final primaryId = _storage.resolveAlias(aliasName);
    if (primaryId == null) return null;
    return _storage.get(primaryId);
  }

  @override
  Future<Tag?> getTagByNameOrAlias(String nameOrAlias) async {
    final byName = _storage.getByName(nameOrAlias);
    if (byName != null) return byName;
    return resolveAlias(nameOrAlias);
  }

  @override
  Future<List<Tag>> getAllTags() async => _storage.getAll();
  @override
  Future<List<Tag>> getBuiltInTags() async =>
      _storage.getByType(TagType.builtIn);
  @override
  Future<List<Tag>> getUserTags() async => _storage.getByType(TagType.user);
  @override
  Future<List<Tag>> getAutomaticTags() async =>
      _storage.getByType(TagType.automatic);
  @override
  Future<List<Tag>> getChildTags(String parentId) async =>
      _storage.getAll().where((t) => t.parentId == parentId).toList();
  @override
  Future<List<Tag>> getDescendants(String tagId) async {
    final descendants = <Tag>[];
    final children = await getChildTags(tagId);
    for (final child in children) {
      descendants
        ..add(child)
        ..addAll(await getDescendants(child.id));
    }
    return descendants;
  }

  @override
  Future<void> initializeBuiltInTags() async {
    for (final name in BuiltInTags.all) {
      if (_storage.getByName(name) == null) {
        final id = _storage.generateId();
        _storage.add(makeTag(id: id, name: name));
      }
    }
  }

  @override
  Future<void> updateIncludeChildren(String tagId, bool includeChildren) async {
    final tag = _storage.get(tagId);
    if (tag == null) return;
    final updated = tag.copyWith(includeChildren: includeChildren);
    _storage.add(updated);
    _eventController.add(TagUpdated(updated));
  }

  @override
  Future<Tag> createCollection(
    String name, {
    String? parentId,
    bool isGroup = false,
    bool isQueue = false,
  }) async {
    final id = _storage.generateId();
    final metadata = testMetadata(isQueue: isQueue);
    final tag = makeTag(
      id: id,
      name: name,
      type: TagType.user,
      parentId: parentId,
      metadata: metadata,
      isGroup: isGroup,
    );
    _storage.add(tag);
    _eventController.add(TagCreated(tag));
    return tag;
  }

  @override
  Future<void> addItemToCollection(
    String collectionId,
    TagItem item,
  ) async {
    final tag = _storage.get(collectionId);
    if (tag == null || !tag.isCollection) throw StateError('Not a collection');
    final metadata = tag.playlistMetadata!;
    final updated = tag.copyWith(
      metadata: metadata.copyWith(
        items: [...metadata.items, item],
        updatedAt: DateTime.now(),
      ),
    );
    _storage.add(updated);
    _eventController.add(TagUpdated(updated));
  }

  @override
  Future<void> addItemToPlaylist(String playlistId, TagItem item) async =>
      addItemToCollection(playlistId, item);
  @override
  Future<void> removeItemFromCollection(
    String collectionId,
    String itemId,
  ) async {
    final tag = _storage.get(collectionId);
    if (tag == null || !tag.isCollection) throw StateError('Not a collection');
    final metadata = tag.playlistMetadata!;
    final updated = tag.copyWith(
      metadata: metadata.copyWith(
        items: metadata.items.where((i) => i.id != itemId).toList(),
        updatedAt: DateTime.now(),
      ),
    );
    _storage.add(updated);
    _eventController.add(TagUpdated(updated));
  }

  @override
  Future<void> removeItemFromPlaylist(String playlistId, String itemId) async =>
      removeItemFromCollection(playlistId, itemId);
  @override
  Future<void> setCollectionLock(String collectionId, bool isLocked) async {
    final tag = _storage.get(collectionId);
    if (tag == null || !tag.isCollection) throw StateError('Not a collection');
    final metadata = tag.playlistMetadata!;
    final updated = tag.copyWith(
      metadata: metadata.copyWith(
        isLocked: isLocked,
        updatedAt: DateTime.now(),
      ),
      isLocked: isLocked,
    );
    _storage.add(updated);
    _eventController.add(TagUpdated(updated));
  }

  @override
  Future<bool> toggleLock(String collectionId) async {
    final tag = _storage.get(collectionId);
    if (tag == null || !tag.isCollection) throw StateError('Not a collection');
    final newState = !tag.playlistMetadata!.isLocked;
    await setCollectionLock(collectionId, newState);
    return newState;
  }

  @override
  @Deprecated('Use setCollectionLock instead')
  Future<void> setPlaylistLock(String playlistId, bool isLocked) async =>
      setCollectionLock(playlistId, isLocked);
  @override
  Future<void> reorderCollection(
    String collectionId,
    int oldIndex,
    int newIndex,
  ) async {
    final tag = _storage.get(collectionId);
    if (tag == null || !tag.isCollection) throw StateError('Not a collection');
    final metadata = tag.playlistMetadata!;
    final items = List<TagItem>.from(metadata.items);
    final item = items.removeAt(oldIndex);
    items.insert(newIndex, item);
    for (var i = 0; i < items.length; i++) {
      items[i] = items[i].copyWith(order: i);
    }
    final updated = tag.copyWith(
      metadata: metadata.copyWith(
        items: items,
        updatedAt: DateTime.now(),
      ),
    );
    _storage.add(updated);
    _eventController.add(TagUpdated(updated));
  }

  @override
  Future<void> startPlaying(
    String collectionId, {
    int startIndex = 0,
    int playbackPositionMs = 0,
  }) async {
    final tag = _storage.get(collectionId);
    if (tag == null || !tag.isCollection) throw StateError('Not a collection');
    final updated = tag.copyWith(
      metadata: tag.playlistMetadata!.copyWith(
        currentIndex: startIndex,
        playbackPositionMs: playbackPositionMs,
        wasPlaying: true,
      ),
    );
    _storage.add(updated);
    _eventController.add(TagUpdated(updated));
  }

  @override
  Future<void> stopPlaying(String collectionId) async {
    final tag = _storage.get(collectionId);
    if (tag == null || !tag.isCollection) throw StateError('Not a collection');
    final updated = tag.copyWith(
      metadata: tag.playlistMetadata!.copyWith(
        currentIndex: -1,
        playbackPositionMs: 0,
        wasPlaying: false,
      ),
    );
    _storage.add(updated);
    _eventController.add(TagUpdated(updated));
  }

  @override
  Future<void> updatePlaybackState(
    String collectionId, {
    required int currentIndex,
    required int playbackPositionMs,
    required bool wasPlaying,
  }) async {
    final tag = _storage.get(collectionId);
    if (tag == null || !tag.isCollection) return;
    final updated = tag.copyWith(
      metadata: tag.playlistMetadata!.copyWith(
        currentIndex: currentIndex,
        playbackPositionMs: playbackPositionMs,
        wasPlaying: wasPlaying,
      ),
    );
    _storage.add(updated);
    _eventController.add(TagUpdated(updated));
  }

  @override
  Future<List<TagItem>> getCollectionItems(String collectionId) async {
    final tag = _storage.get(collectionId);
    if (tag == null || !tag.isCollection) return [];
    return tag.playlistMetadata?.items ?? [];
  }

  Future<List<TagItem>> getTagItems(String playlistId) async =>
      getCollectionItems(playlistId);
  @override
  Future<List<Tag>> getCollections({
    bool includeGroups = true,
    bool includeQueues = true,
  }) async {
    return _storage.getAll().where((t) {
      if (!t.isCollection) return false;
      if (!includeGroups && t.isGroup) return false;
      if (!includeQueues && t.isActiveQueue) return false;
      return true;
    }).toList();
  }

  @override
  Future<List<Tag>> getActiveQueues() async =>
      _storage.getAll().where((t) => t.isActiveQueue).toList();
  @override
  Future<List<Tag>> getPlaylists() async =>
      _storage.getAll().where((t) => t.isPlaylist).toList();
  @override
  Future<List<Tag>> getPlaylistTags() async => getCollections();
  @override
  Future<void> reorderCollectionItems(
    String collectionId,
    List<String> itemIds,
  ) async {
    final tag = _storage.get(collectionId);
    if (tag == null || !tag.isCollection) throw StateError('Not a collection');
    final metadata = tag.playlistMetadata!;
    final itemMap = {for (final item in metadata.items) item.id: item};
    final reordered = <TagItem>[];
    for (var i = 0; i < itemIds.length; i++) {
      final item = itemMap[itemIds[i]];
      if (item != null) reordered.add(item.copyWith(order: i));
    }
    final updated = tag.copyWith(
      metadata: metadata.copyWith(
        items: reordered,
        updatedAt: DateTime.now(),
      ),
    );
    _storage.add(updated);
    _eventController.add(TagUpdated(updated));
  }

  Future<void> reorderTagItems(
    String playlistId,
    List<String> itemIds,
  ) async => reorderCollectionItems(playlistId, itemIds);
  @override
  Future<void> addToCollection(String collectionId, TagItem item) async =>
      addItemToCollection(collectionId, item);
  @override
  Future<void> removeFromCollection(String collectionId, String itemId) async =>
      removeItemFromCollection(collectionId, itemId);
  @override
  Future<List<String>> resolveContent(
    String collectionId, {
    int maxDepth = 10,
    Set<String>? visited,
    dynamic libraryRepository,
  }) async {
    visited ??= <String>{};
    if (maxDepth <= 0 || visited.contains(collectionId)) return [];
    visited.add(collectionId);
    final tag = _storage.get(collectionId);
    if (tag == null || !tag.isCollection) return [];
    final metadata = tag.playlistMetadata;
    if (metadata == null) return [];
    final result = <String>[];
    for (final item in metadata.items) {
      if (item.type == TagItemType.songUnit) {
        result.add(item.targetId);
      } else {
        result.addAll(
          await resolveContent(
            item.targetId,
            maxDepth: maxDepth - 1,
            visited: visited,
            libraryRepository: libraryRepository,
          ),
        );
      }
    }
    return result;
  }

  @override
  Future<bool> wouldCreateCircularReference(
    String parentId,
    String targetId,
  ) async {
    if (parentId == targetId) return true;
    final visited = <String>{};
    return _checkCircular(targetId, parentId, visited);
  }

  Future<bool> _checkCircular(
    String currentId,
    String searchForId,
    Set<String> visited,
  ) async {
    if (visited.contains(currentId)) return false;
    visited.add(currentId);
    final tag = _storage.get(currentId);
    if (tag == null || !tag.isCollection) return false;
    final metadata = tag.playlistMetadata;
    if (metadata == null) return false;
    for (final item in metadata.items) {
      if (item.type == TagItemType.tagReference) {
        if (item.targetId == searchForId) return true;
        if (await _checkCircular(item.targetId, searchForId, visited)) {
          return true;
        }
      }
    }
    return false;
  }

  @override
  Future<String> getTagPath(String tagId) async {
    final tag = _storage.get(tagId);
    if (tag == null) return '';
    final parts = <String>[];
    Tag? current = tag;
    while (current != null) {
      parts.insert(0, current.name);
      current = current.parentId != null
          ? _storage.get(current.parentId!)
          : null;
    }
    return parts.join('/');
  }

  @override
  @Deprecated('Use createCollection instead')
  Future<Tag> createPlaylist(String name, {String? parentId}) async =>
      createCollection(name, parentId: parentId);
  @override
  Future<Tag?> getCollectionTag(String collectionId) async =>
      _storage.get(collectionId);
  @override
  Future<void> updateCollectionMetadata(
    String collectionId,
    TagMetadata metadata,
  ) async {
    final tag = _storage.get(collectionId);
    if (tag == null || !tag.isCollection) return;
    final updated = tag.copyWith(
      metadata: metadata,
      isLocked: metadata.isLocked,
    );
    _storage.add(updated);
    _eventController.add(TagUpdated(updated));
  }

  // ---------------------------------------------------------------------------
  // Members that moved to Rust (`collection_repository.rs`). The in-memory mock
  // reimplements them so the Dart property tests can still exercise the
  // ViewModel plumbing that calls them.
  // ---------------------------------------------------------------------------

  /// Mirrors `rust_collection::shuffle_collection`: locked group references are
  /// kept as contiguous blocks, everything else is shuffled, then the current
  /// song is moved to the front.
  @override
  Future<void> shuffleCollection(
    String collectionId, {
    String? currentSongId,
  }) async {
    final tag = _storage.get(collectionId);
    final metadata = tag?.metadata;
    if (tag == null || metadata == null || metadata.items.length <= 1) return;

    final rng = Random();
    final lockedBlocks = <List<TagItem>>[];
    final unlocked = <TagItem>[];
    for (final item in metadata.items) {
      if (item.itemType == TagItemType.tagReference) {
        final ref = _storage.get(item.targetId);
        if (ref != null && ref.isLocked) {
          lockedBlocks.add([item]);
          continue;
        }
      }
      unlocked.add(item);
    }

    unlocked.shuffle(rng);
    lockedBlocks.shuffle(rng);

    final result = List<TagItem>.from(unlocked);
    for (final block in lockedBlocks) {
      final pos = result.isEmpty ? 0 : rng.nextInt(result.length + 1);
      result.insertAll(pos, block);
    }

    if (currentSongId != null) {
      final idx = result.indexWhere((i) => i.targetId == currentSongId);
      if (idx > 0) {
        final item = result.removeAt(idx);
        result.insert(0, item);
      }
    }

    final renumbered = <TagItem>[];
    for (var i = 0; i < result.length; i++) {
      renumbered.add(result[i].copyWith(order: i));
    }
    await updateCollectionMetadata(
      collectionId,
      metadata.copyWith(items: renumbered, updatedAt: DateTime.now()),
    );
  }

  /// Removes duplicate entries, keeping the first occurrence of each
  /// (itemType, targetId). Returns how many were removed.
  @override
  Future<int> deduplicateCollection(String collectionId) async {
    final tag = _storage.get(collectionId);
    final metadata = tag?.metadata;
    if (tag == null || metadata == null) return 0;

    final seen = <String>{};
    final kept = <TagItem>[];
    var removed = 0;
    for (final item in metadata.items) {
      final key = '${item.itemType}:${item.targetId}';
      if (seen.add(key)) {
        kept.add(item);
      } else {
        removed++;
      }
    }
    if (removed == 0) return 0;

    final renumbered = <TagItem>[];
    for (var i = 0; i < kept.length; i++) {
      renumbered.add(kept[i].copyWith(order: i));
    }
    await updateCollectionMetadata(
      collectionId,
      metadata.copyWith(items: renumbered, updatedAt: DateTime.now()),
    );
    return removed;
  }

  /// Appends [sourceId]'s items to [targetId]. Nested groups are copied only
  /// one level deep (the tests that reach this use flat collections).
  @override
  Future<int> deepCopyCollection(
    String sourceId,
    String targetId, {
    int maxDepth = 10,
  }) async {
    final source = _storage.get(sourceId);
    final target = _storage.get(targetId);
    final sourceMeta = source?.metadata;
    final targetMeta = target?.metadata;
    if (sourceMeta == null || targetMeta == null) return 0;

    var songCount = 0;
    final added = <TagItem>[];
    for (final item in sourceMeta.items) {
      if (item.itemType == TagItemType.songUnit) songCount++;
      added.add(item.copyWith(id: _storage.generateId()));
    }
    await updateCollectionMetadata(
      targetId,
      targetMeta.copyWith(
        items: [...targetMeta.items, ...added],
        updatedAt: DateTime.now(),
      ),
    );
    return songCount;
  }

  @override
  Future<List<TagItem>> getPlaylistItems(String id) => getCollectionItems(id);

  @override
  Future<void> reorderPlaylistItems(String id, List<String> ids) =>
      reorderCollectionItems(id, ids);

  @override
  void dispose() => _eventController.close();
}

class MockSettingsRepository implements SettingsRepository {
  String _activeQueueId = 'default';
  @override
  Future<String> getActiveQueueId() async => _activeQueueId;
  @override
  Future<void> setActiveQueueId(String queueId, {String? roomId}) async =>
      _activeQueueId = queueId;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class MockPlaybackStateStorage implements PlaybackStateStorage {
  @override
  Future<void> saveQueueState({
    String? currentQueueId,
    String? repeatMode,
    bool? shuffleEnabled,
  }) async {}
  @override
  Future<Map<String, dynamic>> getQueueState() async => {
    'currentQueueId': null,
    'repeatMode': 'off',
    'shuffleEnabled': false,
  };
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

// ============================================================================
// Test context helper
// ============================================================================

class ShuffleTestContext {
  ShuffleTestContext() {
    songUnitStorage = InMemorySongUnitStorage();
    tagStorage = InMemoryTagStorage();
    libraryRepo = MockLibraryRepository(songUnitStorage);
    tagRepo = MockTagRepository(tagStorage);
    settingsRepo = MockSettingsRepository();
    playbackStorage = MockPlaybackStateStorage();

    // Create default queue
    tagStorage.add(
      makeTag(
        id: 'default',
        name: 'Default Queue',
        type: TagType.user,
        metadata: testMetadata(currentIndex: 0),
      ),
    );

    container = ProviderContainer(
      overrides: [
        tagRepositoryProvider.overrideWithValue(tagRepo),
        libraryRepositoryProvider.overrideWithValue(libraryRepo),
        settingsRepositoryProvider.overrideWithValue(settingsRepo),
        playbackStateStorageProvider.overrideWithValue(playbackStorage),
        // `SharingClient` only wires up ValueNotifiers/streams, so it is safe
        // to build directly; the connection manager would need real IO.
        sharingClientProvider.overrideWithValue(SharingClient()),
        // `PlayerNotifier.build()` pulls in the real player engine.
        playerViewModelProvider.overrideWith(_FakePlayerNotifier.new),
      ],
    );
    viewModel = container.read(tagViewModelProvider.notifier);
  }

  late final ProviderContainer container;
  late final InMemorySongUnitStorage songUnitStorage;
  late final InMemoryTagStorage tagStorage;
  late final MockLibraryRepository libraryRepo;
  late final MockTagRepository tagRepo;
  late final MockSettingsRepository settingsRepo;
  late final MockPlaybackStateStorage playbackStorage;
  late final TagNotifier viewModel;

  static const Uuid _uuid = Uuid();

  /// Create a locked group in the default queue with the given songs.
  /// Returns the group tag ID.
  Future<String> createLockedGroupInQueue(List<SongUnit> songs) async {
    // Create a source playlist with the songs
    final playlist = await tagRepo.createCollection(
      'LockedPL_${_uuid.v4().substring(0, 8)}',
    );
    for (var i = 0; i < songs.length; i++) {
      await tagRepo.addItemToCollection(
        playlist.id,
        makeItem(
          id: _uuid.v4(),
          type: TagItemType.songUnit,
          targetId: songs[i].id,
          order: i,
        ),
      );
    }
    await tagRepo.setCollectionLock(playlist.id, true);

    // Add to queue via addCollectionToQueue (creates a locked group)
    final group = await viewModel.addCollectionToQueue(playlist.id);
    return group!.id;
  }

  /// Create an unlocked group in the default queue with the given songs.
  /// Returns the group tag ID.
  Future<String> createUnlockedGroupInQueue(List<SongUnit> songs) async {
    final playlist = await tagRepo.createCollection(
      'UnlockedPL_${_uuid.v4().substring(0, 8)}',
    );
    for (var i = 0; i < songs.length; i++) {
      await tagRepo.addItemToCollection(
        playlist.id,
        makeItem(
          id: _uuid.v4(),
          type: TagItemType.songUnit,
          targetId: songs[i].id,
          order: i,
        ),
      );
    }
    // Don't lock it

    final group = await viewModel.addCollectionToQueue(playlist.id);
    return group!.id;
  }

  /// Add a loose (ungrouped) song directly to the queue.
  Future<void> addLooseSong(SongUnit song) async {
    await viewModel.requestSong(song.id);
  }

  /// Create and register a list of song units in the library.
  Future<List<SongUnit>> createSongs(
    int count, {
    String prefix = 'Song',
  }) async {
    final songs = <SongUnit>[];
    for (var i = 0; i < count; i++) {
      final song = ShuffleTestGenerators.makeSongUnit(title: '${prefix}_$i');
      await libraryRepo.addSongUnit(song);
      songs.add(song);
    }
    return songs;
  }

  /// Resolve the queue items into a flat list of song unit IDs,
  /// expanding collection references into their constituent songs.
  Future<List<String>> resolveQueueSongIds() async {
    final queueTag = await tagRepo.getTag('default');
    if (queueTag == null || queueTag.playlistMetadata == null) return [];
    final items = queueTag.playlistMetadata!.items;
    final result = <String>[];
    for (final item in items) {
      if (item.type == TagItemType.songUnit) {
        result.add(item.targetId);
      } else if (item.type == TagItemType.tagReference) {
        final refTag = await tagRepo.getTag(item.targetId);
        if (refTag != null && refTag.isCollection) {
          for (final refItem in refTag.playlistMetadata!.items) {
            if (refItem.type == TagItemType.songUnit) {
              result.add(refItem.targetId);
            }
          }
        }
      }
    }
    return result;
  }

  void dispose() {
    container.dispose();
    libraryRepo.dispose();
    tagRepo.dispose();
    songUnitStorage.clear();
    tagStorage.clear();
  }
}

// ============================================================================
// Property tests
// ============================================================================

// The four properties that used to run here — 21, 22, 26 and 27 — asserted
// against `MockTagRepository.shuffleCollection`, an in-memory copy of the
// real algorithm. They therefore proved the mock, not the product.
//
// Shuffle / deduplicate / deep-copy are Rust, so the coverage now lives with
// them: `crates/beadline-tags/tests/property_collection_shuffle.rs`, run
// against a real SQLite database. Everything below is the shared test
// infrastructure that 11 other test files import.
void main() {}


/// Replaces the real [PlayerNotifier], whose `build()` pulls in the player
/// engine (audio/video platform channels). Nothing in these tests drives
/// playback through it.
class _FakePlayerNotifier extends PlayerNotifier {
  @override
  PlayerState build() => const PlayerState();
}
