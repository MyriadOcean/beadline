import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/providers.dart';
import '../data/playback_state_storage.dart';
import '../models/remote_song_unit.dart';
import '../models/song_unit.dart';
import '../models/tag_extensions.dart';
import '../repositories/library_repository.dart';
import '../repositories/settings_repository.dart';
import '../repositories/tag_repository.dart'
    show
        TagRepository,
        TagEvent,
        TagCreated,
        TagUpdated,
        TagDeleted,
        AliasAdded,
        AliasRemoved;
import '../services/platform_media_player.dart'
    show PlaybackStatus;
import '../services/sharing_client.dart';
import '../src/rust/api/tag_api.dart' as rust_tag;
import '../src/rust/frb_generated.dart' show RustLib;
import '../views/player_control_panel.dart';
import 'player_view_model.dart';

// ---------------------------------------------------------------------------
// QueueDisplayItem
// ---------------------------------------------------------------------------

class QueueDisplayItem {
  const QueueDisplayItem.song({
    required this.songUnit,
    required this.flatIndex,
    this.playlistItemId,
    this.groupId,
    this.isRemote = false,
  })  : type = QueueDisplayItemType.song,
        groupName = null,
        songCount = 0,
        isLocked = false,
        groupSongs = null,
        subItems = null;

  const QueueDisplayItem.group({
    required this.groupName,
    required this.groupId,
    required this.songCount,
    required this.isLocked,
    this.groupSongs,
    this.subItems,
  })  : type = QueueDisplayItemType.group,
        songUnit = null,
        flatIndex = -1,
        playlistItemId = null,
        isRemote = false;

  final QueueDisplayItemType type;
  final SongUnit? songUnit;
  final int flatIndex;
  final String? groupName;
  final String? groupId;
  final int songCount;
  final bool isLocked;
  final bool isRemote;
  final String? playlistItemId;
  final List<SongUnit>? groupSongs;
  final List<QueueDisplayItem>? subItems;

  bool get isSong => type == QueueDisplayItemType.song;
  bool get isGroup => type == QueueDisplayItemType.group;
}

enum QueueDisplayItemType { song, group }

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

class TagState {
  const TagState({
    this.allTags = const [],
    this.builtInTags = const [],
    this.userTags = const [],
    this.automaticTags = const [],
    this.activeQueueId = 'default',
    this.currentQueueSongs = const [],
    this.queueDisplayItems = const [],
    this.cachedCurrentIndex = -1,
    this.cachedRemoveAfterPlay = false,
    this.playbackMode = PlaybackMode.sequential,
    this.isLoading = false,
    this.error,
    this.selectedItemIds = const {},
    this.selectionModeActive = false,
  });

  final List<Tag> allTags;
  final List<Tag> builtInTags;
  final List<Tag> userTags;
  final List<Tag> automaticTags;
  final String activeQueueId;
  final List<SongUnit> currentQueueSongs;
  final List<QueueDisplayItem> queueDisplayItems;
  final int cachedCurrentIndex;
  final bool cachedRemoveAfterPlay;
  final PlaybackMode playbackMode;
  final bool isLoading;
  final String? error;
  final Set<String> selectedItemIds;
  final bool selectionModeActive;

  TagState copyWith({
    List<Tag>? allTags,
    List<Tag>? builtInTags,
    List<Tag>? userTags,
    List<Tag>? automaticTags,
    String? activeQueueId,
    List<SongUnit>? currentQueueSongs,
    List<QueueDisplayItem>? queueDisplayItems,
    int? cachedCurrentIndex,
    bool? cachedRemoveAfterPlay,
    PlaybackMode? playbackMode,
    bool? isLoading,
    String? error,
    Set<String>? selectedItemIds,
    bool? selectionModeActive,
    bool clearError = false,
  }) {
    return TagState(
      allTags: allTags ?? this.allTags,
      builtInTags: builtInTags ?? this.builtInTags,
      userTags: userTags ?? this.userTags,
      automaticTags: automaticTags ?? this.automaticTags,
      activeQueueId: activeQueueId ?? this.activeQueueId,
      currentQueueSongs: currentQueueSongs ?? this.currentQueueSongs,
      queueDisplayItems: queueDisplayItems ?? this.queueDisplayItems,
      cachedCurrentIndex: cachedCurrentIndex ?? this.cachedCurrentIndex,
      cachedRemoveAfterPlay:
          cachedRemoveAfterPlay ?? this.cachedRemoveAfterPlay,
      playbackMode: playbackMode ?? this.playbackMode,
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      selectedItemIds: selectedItemIds ?? this.selectedItemIds,
      selectionModeActive: selectionModeActive ?? this.selectionModeActive,
    );
  }
}

// ---------------------------------------------------------------------------
// Notifier
// ---------------------------------------------------------------------------

class TagNotifier extends Notifier<TagState> {
  late final TagRepository tagRepository;
  late final LibraryRepository libraryRepository;
  late final SettingsRepository settingsRepository;
  late final PlaybackStateStorage playbackStateStorage;
  late final SharingClient? sharingClient;
  late final PlayerNotifier _playerNotifier;
  final Random _random = Random();
  final Uuid _uuid = const Uuid();

  StreamSubscription<TagEvent>? _eventSubscription;
  StreamSubscription<LibraryEvent>? _librarySubscription;
  Timer? _saveDebounceTimer;

  @protected
  bool suppressEvents = false;

  @override
  TagState build() {
    tagRepository = ref.watch(tagRepositoryProvider);
    libraryRepository = ref.watch(libraryRepositoryProvider);
    settingsRepository = ref.watch(settingsRepositoryProvider);
    playbackStateStorage = ref.watch(playbackStateStorageProvider);
    sharingClient = ref.watch(sharingClientProvider);
    _playerNotifier = ref.watch(playerViewModelProvider.notifier);

    _eventSubscription = tagRepository.events.listen(
      _onTagEvent,
      onError: _onTagError,
    );
    _librarySubscription = libraryRepository.events.listen(
      _onLibraryEvent,
      onError: _onLibraryError,
    );
    ref.onDispose(() {
      _eventSubscription?.cancel();
      _librarySubscription?.cancel();
      _saveDebounceTimer?.cancel();
    });

    _loadActiveQueue();
    return const TagState();
  }

  // ---------------------------------------------------------------------------
  // Public getters
  // ---------------------------------------------------------------------------

  List<Tag> get allTags => List.unmodifiable(state.allTags);
  List<Tag> get builtInTags => List.unmodifiable(state.builtInTags);
  List<Tag> get userTags => List.unmodifiable(state.userTags);
  List<Tag> get automaticTags => List.unmodifiable(state.automaticTags);
  bool get isLoading => state.isLoading;
  String? get error => state.error;
  String get activeQueueId => state.activeQueueId;
  List<SongUnit> get queueSongUnits =>
      List.unmodifiable(state.currentQueueSongs);
  List<QueueDisplayItem> get queueDisplayItems =>
      List.unmodifiable(state.queueDisplayItems);
  int get currentIndex => state.cachedCurrentIndex;
  SongUnit? get currentSongUnit =>
      state.cachedCurrentIndex >= 0 &&
              state.cachedCurrentIndex < state.currentQueueSongs.length
          ? state.currentQueueSongs[state.cachedCurrentIndex]
          : null;
  bool get hasNext =>
      state.cachedCurrentIndex < state.currentQueueSongs.length - 1;
  bool get hasPrevious => state.cachedCurrentIndex > 0;
  int get queueLength => state.currentQueueSongs.length;
  bool get isEmpty => state.currentQueueSongs.isEmpty;
  PlaybackMode get playbackMode => state.playbackMode;
  bool get removeAfterPlay => state.cachedRemoveAfterPlay;
  Future<Tag?> get activeQueue async => getActiveQueue();

  List<SongUnit> get queue => queueSongUnits;

  Set<String> get selectedItemIds => Set.unmodifiable(state.selectedItemIds);
  bool get hasSelection => state.selectionModeActive;
  int get selectionCount => state.selectedItemIds.length;

  // ---------------------------------------------------------------------------
  // PlayerViewModel
  // ---------------------------------------------------------------------------

  void setPlayerViewModel(PlayerNotifier pvm) {
    // Already set via build()
  }

  // ---------------------------------------------------------------------------
  // Shared helpers
  // ---------------------------------------------------------------------------

  Future<Tag?> getActiveQueue() async {
    return tagRepository.getCollectionTag(state.activeQueueId);
  }

  Future<void> updateActiveQueue(TagMetadata updatedMetadata) async {
    final updated = updatedMetadata.copyWith(updatedAt: DateTime.now());
    await tagRepository.updateCollectionMetadata(state.activeQueueId, updated);
  }

  Future<void> _updateCachedValues() async {
    final aq = await getActiveQueue();
    if (aq?.metadata != null) {
      state = state.copyWith(
        cachedCurrentIndex: aq!.metadata!.currentIndex,
        cachedRemoveAfterPlay: aq.metadata!.removeAfterPlay,
      );
    } else {
      state = state.copyWith(
        cachedCurrentIndex: -1,
        cachedRemoveAfterPlay: false,
      );
    }
  }

  void _categorizeTag(Tag tag) {
    switch (tag.tagType) {
      case TagType.builtIn:
        state = state.copyWith(builtInTags: [...state.builtInTags, tag]);
      case TagType.user:
        state = state.copyWith(userTags: [...state.userTags, tag]);
      case TagType.automatic:
        state = state.copyWith(
            automaticTags: [...state.automaticTags, tag]);
    }
  }

  void _recategorizeTags() {
    state = state.copyWith(
      builtInTags:
          state.allTags.where((t) => t.tagType == TagType.builtIn).toList(),
      userTags:
          state.allTags.where((t) => t.tagType == TagType.user).toList(),
      automaticTags: state.allTags
          .where((t) => t.tagType == TagType.automatic)
          .toList(),
    );
  }

  void clearError() {
    state = state.copyWith(clearError: true);
  }

  Future<SongUnit?> getSongUnitFromLocalOrRemote(String songUnitId) async {
    final localUnit = await libraryRepository.getSongUnit(songUnitId);
    if (localUnit != null) return localUnit;

    if (sharingClient != null) {
      final remoteCatalog = sharingClient!.remoteCatalog.value;
      for (final remote in remoteCatalog) {
        if (remote.id == songUnitId) {
          return _remoteSongUnitToSongUnit(remote);
        }
      }
    }

    return null;
  }

  SongUnit _remoteSongUnitToSongUnit(RemoteSongUnit remote) {
    return SongUnit(
      id: remote.id,
      metadata: remote.metadata,
      sources: remote.sources,
      preferences: remote.preferences,
      tagIds: remote.tagIds,
      libraryLocationId: 'remote:${remote.originServerUrl}',
    );
  }

  // ---------------------------------------------------------------------------
  // Initialization
  // ---------------------------------------------------------------------------

  Future<void> _loadActiveQueue() async {
    await reloadActiveQueue();
  }

  Future<void> reloadActiveQueue() async {
    try {
      final queueId = await settingsRepository.getActiveQueueId();
      state = state.copyWith(activeQueueId: queueId);
      final aq = await tagRepository.getTag(queueId);
      if (aq == null) return;
      await loadCurrentQueueSongs();
      await _updateCachedValues();
    } catch (e) {
      debugPrint('Failed to load active queue: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Tag Loading (from TagOperationsMixin)
  // ---------------------------------------------------------------------------

  Future<void> loadAllTags() async {
    try {
      final isInitialLoad = state.allTags.isEmpty;
      if (isInitialLoad) {
        state = state.copyWith(isLoading: true);
      }
      state = state.copyWith(clearError: true);

      final pureTags = await tagRepository.getAllTags();
      final collections = await tagRepository.getCollections();
      final collectionIds = {for (final c in collections) c.id};
      final updatedAll = [
        ...pureTags.where((t) => !collectionIds.contains(t.id)),
        ...collections,
      ];

      state = state.copyWith(
        allTags: updatedAll,
        isLoading: false,
      );

      _recategorizeTags();
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
    }
  }

  Future<void> loadTagsSilent() async {
    final pureTags = await tagRepository.getAllTags();
    final collections = await tagRepository.getCollections();
    final collectionIds = {for (final c in collections) c.id};
    final updatedAll = [
      ...pureTags.where((t) => !collectionIds.contains(t.id)),
      ...collections,
    ];
    state = state.copyWith(allTags: updatedAll);
    _recategorizeTags();
  }

  // ==========================================================================
  // Tag Operations (TagOperationsMixin)
  // ==========================================================================

  Future<Tag?> createTag(String name, {String? parentId}) async {
    try {
      state = state.copyWith(clearError: true);
      final tag = await tagRepository.createTag(name, parentId: parentId);
      syncCreateTagToRust(tag);
      return tag;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return null;
    }
  }

  Future<void> renameTag(String tagId, String newName) async {
    try {
      state = state.copyWith(clearError: true);
      final tag = await tagRepository.getTag(tagId);
      if (tag == null) {
        state = state.copyWith(error: 'Tag not found');
        return;
      }
      final updatedTag = tag.copyWith(name: newName);
      await tagRepository.updateTag(updatedTag);
      syncDeleteTagFromRust(tagId);
      syncCreateTagToRust(updatedTag);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> deleteTag(String tagId) async {
    try {
      state = state.copyWith(clearError: true);
      await tagRepository.deleteTag(tagId);
      syncDeleteTagFromRust(tagId);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  // Aliases
  Future<void> addAlias(String primaryTagId, String aliasName) async {
    try {
      state = state.copyWith(clearError: true);
      await tagRepository.addAlias(primaryTagId, aliasName);
      syncAddAliasToRust(primaryTagId, aliasName);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> removeAlias(String primaryTagId, String aliasName) async {
    try {
      state = state.copyWith(clearError: true);
      await tagRepository.removeAlias(primaryTagId, aliasName);
      syncRemoveAliasFromRust(aliasName);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  // Tag-SongUnit Associations
  Future<void> addTagToSongUnit(String songUnitId, String tagId) async {
    try {
      state = state.copyWith(clearError: true);
      final songUnit = await libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return;
      }
      if (songUnit.tagIds.contains(tagId)) return;
      final updatedSongUnit = songUnit.copyWith(
        tagIds: [...songUnit.tagIds, tagId],
      );
      await libraryRepository.updateSongUnit(updatedSongUnit);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> removeTagFromSongUnit(String songUnitId, String tagId) async {
    try {
      state = state.copyWith(clearError: true);
      final songUnit = await libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return;
      }
      final updatedSongUnit = songUnit.copyWith(
        tagIds: songUnit.tagIds.where((id) => id != tagId).toList(),
      );
      await libraryRepository.updateSongUnit(updatedSongUnit);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  // Batch Operations
  Future<void> batchAddTags(
    List<String> songUnitIds,
    List<String> tagIds,
  ) async {
    try {
      state = state.copyWith(clearError: true, isLoading: true);
      final updates = <Future<void>>[];
      for (final songUnitId in songUnitIds) {
        final songUnit = await libraryRepository.getSongUnit(songUnitId);
        if (songUnit == null) continue;
        final newTagIds =
            tagIds.where((tagId) => !songUnit.tagIds.contains(tagId));
        if (newTagIds.isNotEmpty) {
          final updatedSongUnit = songUnit.copyWith(
            tagIds: [...songUnit.tagIds, ...newTagIds],
          );
          updates.add(libraryRepository.updateSongUnit(updatedSongUnit));
        }
      }
      await Future.wait(updates);
      state = state.copyWith(isLoading: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
      rethrow;
    }
  }

  Future<void> batchRemoveTags(
    List<String> songUnitIds,
    List<String> tagIds,
  ) async {
    try {
      state = state.copyWith(clearError: true, isLoading: true);
      final updates = <Future<void>>[];
      for (final songUnitId in songUnitIds) {
        final songUnit = await libraryRepository.getSongUnit(songUnitId);
        if (songUnit == null) continue;
        final updatedTagIds = songUnit.tagIds
            .where((tagId) => !tagIds.contains(tagId))
            .toList();
        if (updatedTagIds.length != songUnit.tagIds.length) {
          final updatedSongUnit = songUnit.copyWith(tagIds: updatedTagIds);
          updates.add(libraryRepository.updateSongUnit(updatedSongUnit));
        }
      }
      await Future.wait(updates);
      state = state.copyWith(isLoading: false);
    } catch (e) {
      state = state.copyWith(error: e.toString(), isLoading: false);
      rethrow;
    }
  }

  // Tag Queries
  Tag? getTagById(String id) {
    try {
      return state.allTags.firstWhere((t) => t.id == id);
    } catch (_) {
      return null;
    }
  }

  Future<Tag?> getTagAsync(String id) async {
    return tagRepository.getTag(id);
  }

  Tag? getTagByName(String name) {
    try {
      return state.allTags.firstWhere(
        (t) => t.name.toLowerCase() == name.toLowerCase(),
      );
    } catch (_) {
      return null;
    }
  }

  List<Tag> getChildTags(String parentId) {
    return state.allTags.where((t) => t.parentId == parentId).toList();
  }

  List<Tag> getRootTags() {
    return state.allTags.where((t) => t.parentId == null).toList();
  }

  List<Tag> getTagPanelTags() {
    return state.allTags
        .where((tag) =>
            tag.tagType == TagType.user && !tag.isGroup && !tag.isCollection)
        .toList();
  }

  // ==========================================================================
  // Rust FRB Sync
  // ==========================================================================

  bool get _rustAvailable {
    try {
      RustLib.instance.api;
      return true;
    } catch (_) {
      return false;
    }
  }

  void syncCreateTagToRust(Tag tag) {
    if (tag.isCollection) return;
    if (!_rustAvailable) return;
    final String? key;
    if (tag.tagType == TagType.builtIn) {
      key = tag.name;
    } else {
      key = null;
    }
    rust_tag
        .createTag(key: key, name: tag.name, parentId: tag.parentId)
        .then((_) {})
        .catchError((Object e) {
      debugPrint('Rust sync: createTag failed for "${tag.name}": $e');
    });
  }

  void syncDeleteTagFromRust(String tagId) {
    if (!_rustAvailable) return;
    rust_tag.deleteTag(id: tagId).catchError((e) {
      debugPrint('Rust sync: deleteTag failed for "$tagId": $e');
    });
  }

  void syncAddAliasToRust(String tagId, String alias) {
    if (!_rustAvailable) return;
    rust_tag.addAlias(tagId: tagId, alias: alias).catchError((e) {
      debugPrint('Rust sync: addAlias failed for "$tagId" / "$alias": $e');
    });
  }

  void syncRemoveAliasFromRust(String alias) {
    if (!_rustAvailable) return;
    rust_tag.removeAlias(alias: alias).catchError((e) {
      debugPrint('Rust sync: removeAlias failed for "$alias": $e');
    });
  }

  // ==========================================================================
  // Queue Display Building (QueueDisplayBuilderMixin)
  // ==========================================================================

  Future<void> loadCurrentQueueSongs() async {
    final aq = await getActiveQueue();
    if (aq == null || aq.metadata == null) {
      state = state.copyWith(
          currentQueueSongs: [], queueDisplayItems: []);
      return;
    }

    final metadata = aq.metadata!;
    final songUnits = <SongUnit>[];
    final displayItems = <QueueDisplayItem>[];

    for (final item in metadata.items) {
      if (item.itemType == TagItemType.songUnit) {
        final songUnitId = item.targetId;
        final songUnit = await getSongUnitFromLocalOrRemote(songUnitId);
        if (songUnit != null) {
          displayItems.add(QueueDisplayItem.song(
            songUnit: songUnit,
            flatIndex: songUnits.length,
            playlistItemId: item.id,
            isRemote: songUnit.isRemote,
          ));
          songUnits.add(songUnit);
        }
      } else if (item.itemType == TagItemType.tagReference) {
        final groupDisplayItem =
            await _buildGroupDisplayItem(item.targetId, songUnits);
        if (groupDisplayItem != null) {
          displayItems.add(groupDisplayItem);
          _addFlatSongsFromGroup(
              groupDisplayItem, displayItems, item.targetId);
        }
      }
    }
    state = state.copyWith(
      currentQueueSongs: songUnits,
      queueDisplayItems: displayItems,
    );
  }

  Future<QueueDisplayItem?> _buildGroupDisplayItem(
    String groupId,
    List<SongUnit> flatSongList, {
    int depth = 0,
  }) async {
    if (depth > 10) {
      debugPrint('Max depth exceeded for group $groupId');
      return null;
    }

    final groupTag = await tagRepository.getCollectionTag(groupId);
    if (groupTag == null) return null;
    final groupMetadata = groupTag.metadata;
    if (groupMetadata == null) return null;

    final subItems = <QueueDisplayItem>[];
    final allSongs = <SongUnit>[];

    for (final item in groupMetadata.items) {
      if (item.itemType == TagItemType.songUnit) {
        final songUnit =
            await getSongUnitFromLocalOrRemote(item.targetId);
        if (songUnit != null) {
          subItems.add(QueueDisplayItem.song(
            songUnit: songUnit,
            flatIndex: flatSongList.length,
            playlistItemId: item.id,
            groupId: groupId,
            isRemote: songUnit.isRemote,
          ));
          flatSongList.add(songUnit);
          allSongs.add(songUnit);
        }
      } else if (item.itemType == TagItemType.tagReference) {
        final subGroup = await _buildGroupDisplayItem(
          item.targetId,
          flatSongList,
          depth: depth + 1,
        );
        if (subGroup != null) {
          subItems.add(subGroup);
          if (subGroup.groupSongs != null) {
            allSongs.addAll(subGroup.groupSongs!);
          }
        }
      }
    }

    return QueueDisplayItem.group(
      groupName: groupTag.name,
      groupId: groupId,
      songCount: allSongs.length,
      isLocked: groupTag.isLocked,
      groupSongs: allSongs,
      subItems: subItems,
    );
  }

  void _addFlatSongsFromGroup(
    QueueDisplayItem group,
    List<QueueDisplayItem> displayItems,
    String topGroupId,
  ) {
    final subs = group.subItems ?? [];
    for (final sub in subs) {
      if (sub.isSong) {
        displayItems.add(QueueDisplayItem.song(
          songUnit: sub.songUnit!,
          flatIndex: sub.flatIndex,
          playlistItemId: sub.playlistItemId,
          groupId: sub.groupId,
          isRemote: sub.isRemote,
        ));
      } else if (sub.isGroup) {
        _addFlatSongsFromGroup(sub, displayItems, topGroupId);
      }
    }
  }

  Future<List<QueueDisplayItem>> buildDisplayItemsForCollection(
    String collectionId,
  ) async {
    final collection = await tagRepository.getCollectionTag(collectionId);
    if (collection == null || collection.metadata == null) return [];

    final metadata = collection.metadata!;
    final songUnits = <SongUnit>[];
    final displayItems = <QueueDisplayItem>[];

    for (final item in metadata.items) {
      if (item.itemType == TagItemType.songUnit) {
        final songUnit =
            await getSongUnitFromLocalOrRemote(item.targetId);
        if (songUnit != null) {
          displayItems.add(QueueDisplayItem.song(
            songUnit: songUnit,
            flatIndex: songUnits.length,
            playlistItemId: item.id,
            isRemote: songUnit.isRemote,
          ));
          songUnits.add(songUnit);
        }
      } else if (item.itemType == TagItemType.tagReference) {
        final groupDisplayItem =
            await _buildGroupDisplayItem(item.targetId, songUnits);
        if (groupDisplayItem != null) {
          displayItems.add(groupDisplayItem);
        }
      }
    }
    return displayItems;
  }

  void updateDisplayItemsForSongUnit(SongUnit songUnit) {
    state = state.copyWith(
      queueDisplayItems: state.queueDisplayItems.map((item) {
        if (item.isSong && item.songUnit?.id == songUnit.id) {
          return QueueDisplayItem.song(
            songUnit: songUnit,
            flatIndex: item.flatIndex,
            playlistItemId: item.playlistItemId,
            groupId: item.groupId,
            isRemote: item.isRemote,
          );
        }
        if (item.isGroup) {
          return _updateGroupDisplayItem(item, songUnit);
        }
        return item;
      }).toList(),
    );
  }

  QueueDisplayItem _updateGroupDisplayItem(
    QueueDisplayItem group,
    SongUnit songUnit,
  ) {
    final updatedSubItems = group.subItems?.map((sub) {
      if (sub.isSong && sub.songUnit?.id == songUnit.id) {
        return QueueDisplayItem.song(
          songUnit: songUnit,
          flatIndex: sub.flatIndex,
          playlistItemId: sub.playlistItemId,
          groupId: sub.groupId,
          isRemote: sub.isRemote,
        );
      }
      if (sub.isGroup) return _updateGroupDisplayItem(sub, songUnit);
      return sub;
    }).toList();

    final updatedGroupSongs = group.groupSongs
        ?.map((s) => s.id == songUnit.id ? songUnit : s)
        .toList();

    return QueueDisplayItem.group(
      groupName: group.groupName,
      groupId: group.groupId,
      songCount: group.songCount,
      isLocked: group.isLocked,
      groupSongs: updatedGroupSongs,
      subItems: updatedSubItems,
    );
  }

  // ==========================================================================
  // Collection CRUD (CollectionCrudMixin)
  // ==========================================================================

  Future<Tag> createCollection(
    String name, {
    String? parentId,
    bool isGroup = false,
    bool isQueue = false,
  }) async {
    try {
      state = state.copyWith(clearError: true);
      final tag = await tagRepository.createCollection(
        name,
        parentId: parentId,
        isGroup: isGroup,
        isQueue: isQueue,
      );
      return tag;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      rethrow;
    }
  }

  Future<Tag?> createNestedGroup(String parentCollectionId, String name,
      {int? insertIndex}) async {
    try {
      state = state.copyWith(clearError: true);
      final parentTag =
          await tagRepository.getCollectionTag(parentCollectionId);
      if (parentTag == null || !parentTag.isCollection) {
        state = state.copyWith(error: 'Parent collection not found');
        return null;
      }

      final group = await tagRepository.createCollection(
        name,
        parentId: parentCollectionId,
        isGroup: true,
      );

      final metadata = parentTag.metadata!;
      final nextOrder = metadata.items.isEmpty
          ? 0
          : metadata.items.map((i) => i.order).reduce((a, b) => a > b ? a : b) +
              1;

      final newItem = TagItem(
        id: _uuid.v4(),
        itemType: TagItemType.tagReference,
        targetId: group.id,
        order: nextOrder,
        inheritLock: true,
      );

      await tagRepository.addItemToCollection(parentCollectionId, newItem);

      if (insertIndex != null) {
        final freshParent =
            await tagRepository.getCollectionTag(parentCollectionId);
        if (freshParent?.metadata != null) {
          final items = List<TagItem>.from(freshParent!.metadata!.items)
            ..sort((a, b) => a.order.compareTo(b.order));
          final addedIndex = items.lastIndexWhere(
            (i) =>
                i.targetId == group.id &&
                i.itemType == TagItemType.tagReference,
          );
          if (addedIndex >= 0) {
            final addedItem = items.removeAt(addedIndex);
            final clampedIdx = insertIndex.clamp(0, items.length);
            items.insert(clampedIdx, addedItem);
            await tagRepository.reorderCollectionItems(
              parentCollectionId,
              items.map((i) => i.id).toList(),
            );
          }
        }
      }

      await loadAllTags();
      await loadCurrentQueueSongs();
      await _updateCachedValues();
      return group;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return null;
    }
  }

  Future<void> reorderPlaylists(List<String> playlistIds) async {
    try {
      state = state.copyWith(clearError: true);
      for (var i = 0; i < playlistIds.length; i++) {
        final tag = await tagRepository.getCollectionTag(playlistIds[i]);
        if (tag != null && tag.isCollection) {
          final updated = tag.copyWith(
            metadata: tag.metadata?.copyWith(displayOrder: i),
          );
          await tagRepository.updateTag(updated);
        }
      }
      await loadAllTags();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<List<Tag>> getCollections({
    bool includeGroups = true,
    bool includeQueues = true,
  }) async {
    try {
      final collections = await tagRepository.getCollections(
        includeGroups: includeGroups,
      );
      if (!includeQueues) {
        return collections.where((c) => !c.isActiveQueue).toList();
      }
      return collections;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return [];
    }
  }

  Future<void> createPlaylist(String name) async {
    try {
      state = state.copyWith(clearError: true);
      await tagRepository.createCollection(name);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> addToPlaylist(String playlistId, String songUnitId) async {
    await addSongUnitToCollection(playlistId, songUnitId);
  }

  Future<void> addSongUnitToCollection(
    String collectionId,
    String songUnitId,
  ) async {
    try {
      state = state.copyWith(clearError: true);
      final collectionTag =
          await tagRepository.getCollectionTag(collectionId);
      if (collectionTag == null || !collectionTag.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        return;
      }
      final songUnit = await libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return;
      }

      final metadata =
          collectionTag.metadata ?? TagMetadataExtensions.empty();
      final nextOrder = metadata.items.isEmpty
          ? 0
          : metadata.items.map((i) => i.order).reduce((a, b) => a > b ? a : b) +
              1;

      final item = TagItem(
        id: _uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: songUnitId,
        order: nextOrder,
        inheritLock: true,
      );

      await tagRepository.addItemToPlaylist(collectionId, item);

      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> addCollectionReference(
      String parentId, String targetId) async {
    try {
      state = state.copyWith(clearError: true);
      if (await _wouldCreateCircularReference(parentId, targetId)) {
        state = state.copyWith(
          error: 'Cannot add collection: would create circular reference',
        );
        return;
      }

      final parentTag = await tagRepository.getCollectionTag(parentId);
      if (parentTag == null || !parentTag.isCollection) {
        state = state.copyWith(error: 'Parent collection not found');
        return;
      }

      final metadata =
          parentTag.metadata ?? TagMetadataExtensions.empty();
      final nextOrder = metadata.items.isEmpty
          ? 0
          : metadata.items.map((i) => i.order).reduce((a, b) => a > b ? a : b) +
              1;

      final item = TagItem(
        id: _uuid.v4(),
        itemType: TagItemType.tagReference,
        targetId: targetId,
        order: nextOrder,
        inheritLock: true,
      );

      await tagRepository.addItemToPlaylist(parentId, item);

      if (parentId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> removeFromCollection(
      String collectionId, String itemId) async {
    try {
      state = state.copyWith(clearError: true);
      await tagRepository.removeItemFromPlaylist(collectionId, itemId);
      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<bool> _wouldCreateCircularReference(
    String parentId,
    String targetId,
  ) async {
    if (parentId == targetId) return true;
    final visited = <String>{};
    return _checkCircularReference(targetId, parentId, visited);
  }

  Future<bool> _checkCircularReference(
    String currentId,
    String searchForId,
    Set<String> visited,
  ) async {
    if (visited.contains(currentId)) return false;
    visited.add(currentId);

    final tag = await tagRepository.getCollectionTag(currentId);
    if (tag == null || !tag.isCollection) return false;

    final metadata = tag.metadata;
    if (metadata == null) return false;

    for (final item in metadata.items) {
      if (item.itemType == TagItemType.tagReference) {
        if (item.targetId == searchForId) return true;
        if (await _checkCircularReference(
          item.targetId,
          searchForId,
          visited,
        )) {
          return true;
        }
      }
    }
    return false;
  }

  Future<void> toggleLock(String collectionId) async {
    try {
      state = state.copyWith(clearError: true);
      final tag = await tagRepository.getCollectionTag(collectionId);
      if (tag == null || !tag.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        return;
      }
      final metadata = tag.metadata ?? TagMetadataExtensions.empty();
      await tagRepository.setPlaylistLock(collectionId, !metadata.isLocked);
      await loadCurrentQueueSongs();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  // ==========================================================================
  // Collection Reorder (CollectionReorderMixin)
  // ==========================================================================

  Future<void> reorderCollection(
    String collectionId,
    int oldIndex,
    int newIndex,
  ) async {
    if (oldIndex == newIndex) return;
    try {
      state = state.copyWith(clearError: true);
      suppressEvents = true;

      final collection =
          await tagRepository.getCollectionTag(collectionId);
      if (collection == null || !collection.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        suppressEvents = false;
        return;
      }

      final metadata = collection.metadata!;
      final items = List<TagItem>.from(metadata.items);
      final item = items.removeAt(oldIndex);
      items.insert(newIndex, item);
      for (var i = 0; i < items.length; i++) {
        items[i] = items[i].copyWith(order: i);
      }

      final updatedTag = collection.copyWith(
        metadata: metadata.copyWith(items: items),
      );
      await tagRepository.updateTag(updatedTag);
      await loadTagsSilent();

      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }

      await Future<void>.delayed(Duration.zero);
      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> reorderWithinCollection(
    String collectionId,
    String songUnitId,
    int newIndex,
  ) async {
    try {
      state = state.copyWith(clearError: true);
      suppressEvents = true;

      final collection =
          await tagRepository.getCollectionTag(collectionId);
      if (collection == null || !collection.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        suppressEvents = false;
        return;
      }

      final metadata = collection.metadata!;
      final items = List<TagItem>.from(metadata.items);

      final oldIndex = items.indexWhere(
        (item) =>
            item.itemType == TagItemType.songUnit &&
            item.targetId == songUnitId,
      );
      if (oldIndex < 0) {
        debugPrint(
            'reorderWithinCollection: song "$songUnitId" not found in "$collectionId"');
        suppressEvents = false;
        return;
      }
      if (oldIndex == newIndex) {
        suppressEvents = false;
        return;
      }

      final item = items.removeAt(oldIndex);
      final adjustedIndex = newIndex > oldIndex ? newIndex - 1 : newIndex;
      items.insert(adjustedIndex.clamp(0, items.length), item);

      final orderedIds = items.map((i) => i.id).toList();
      await tagRepository.reorderCollectionItems(collectionId, orderedIds);
      await loadTagsSilent();

      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }

      await Future<void>.delayed(Duration.zero);
      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> reorderCollectionByIds(
    String collectionId,
    List<String> orderedItemIds,
  ) async {
    try {
      state = state.copyWith(clearError: true);
      suppressEvents = true;
      await tagRepository.reorderCollectionItems(
          collectionId, orderedItemIds);
      final freshTag =
          await tagRepository.getCollectionTag(collectionId);
      if (freshTag != null) {
        final idx = state.allTags.indexWhere((t) => t.id == collectionId);
        if (idx != -1) {
          final updatedAll = [...state.allTags];
          updatedAll[idx] = freshTag;
          state = state.copyWith(allTags: updatedAll);
          _recategorizeTags();
        }
      }
      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }
      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> reorderGroupItems(
    String groupId,
    List<String> orderedItemIds,
  ) async {
    try {
      state = state.copyWith(clearError: true);
      suppressEvents = true;
      await tagRepository.reorderCollectionItems(groupId, orderedItemIds);
      final freshTag = await tagRepository.getCollectionTag(groupId);
      if (freshTag != null) {
        final idx = state.allTags.indexWhere((t) => t.id == groupId);
        if (idx != -1) {
          final updatedAll = [...state.allTags];
          updatedAll[idx] = freshTag;
          state = state.copyWith(allTags: updatedAll);
          _recategorizeTags();
        }
      }
      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> reorderQueue(int oldIndex, int newIndex) async {
    if (oldIndex < 0 ||
        oldIndex >= state.currentQueueSongs.length) {
      return;
    }
    if (newIndex < 0 ||
        newIndex >= state.currentQueueSongs.length) {
      return;
    }
    if (oldIndex == newIndex) return;

    suppressEvents = true;

    final aq = await getActiveQueue();
    if (aq?.metadata == null) {
      suppressEvents = false;
      return;
    }

    final metadata = aq!.metadata!;

    final topLevelSongItems = <TagItem>[];
    for (final item in metadata.items) {
      if (item.itemType == TagItemType.songUnit) {
        topLevelSongItems.add(item);
      }
    }

    if (oldIndex >= topLevelSongItems.length ||
        newIndex >= topLevelSongItems.length) {
      await loadCurrentQueueSongs();
      await _updateCachedValues();
      suppressEvents = false;
      return;
    }

    final movedItem = topLevelSongItems[oldIndex];
    final allItems = List<TagItem>.from(metadata.items)
      ..remove(movedItem);

    final remainingSongItems = allItems
        .where((i) => i.itemType == TagItemType.songUnit)
        .toList();

    int insertPos;
    if (newIndex >= remainingSongItems.length) {
      insertPos = allItems.length;
    } else {
      final adjustedIndex = oldIndex < newIndex ? newIndex - 1 : newIndex;
      final targetItem = remainingSongItems[adjustedIndex];
      insertPos = allItems.indexOf(targetItem);
      if (oldIndex < newIndex) {
        insertPos++;
      }
    }

    allItems.insert(insertPos, movedItem);

    for (var i = 0; i < allItems.length; i++) {
      allItems[i] = allItems[i].copyWith(order: i);
    }

    final newQueue = List<SongUnit>.from(state.currentQueueSongs);
    final songUnit = newQueue.removeAt(oldIndex);
    newQueue.insert(newIndex, songUnit);

    var newCurrentIndex = metadata.currentIndex;
    if (newCurrentIndex == oldIndex) {
      newCurrentIndex = newIndex;
    } else if (oldIndex < newCurrentIndex &&
        newIndex >= newCurrentIndex) {
      newCurrentIndex--;
    } else if (oldIndex > newCurrentIndex &&
        newIndex <= newCurrentIndex) {
      newCurrentIndex++;
    }

    await updateActiveQueue(
      metadata.copyWith(items: allItems, currentIndex: newCurrentIndex),
    );

    final topLevelDisplaySongs = state.queueDisplayItems
        .where((e) => e.isSong && e.groupId == null)
        .toList();
    if (oldIndex < topLevelDisplaySongs.length &&
        newIndex < topLevelDisplaySongs.length) {
      final movedDisplay = topLevelDisplaySongs.removeAt(oldIndex);
      topLevelDisplaySongs.insert(newIndex, movedDisplay);

      final rebuilt = <QueueDisplayItem>[];
      var songCursor = 0;
      var flatIdx = 0;
      for (final item in state.queueDisplayItems) {
        if (item.isSong && item.groupId == null) {
          rebuilt.add(QueueDisplayItem.song(
            songUnit: topLevelDisplaySongs[songCursor].songUnit!,
            flatIndex: flatIdx,
            playlistItemId:
                topLevelDisplaySongs[songCursor].playlistItemId,
          ));
          songCursor++;
          flatIdx++;
        } else if (item.isSong) {
          rebuilt.add(QueueDisplayItem.song(
            songUnit: item.songUnit!,
            flatIndex: flatIdx,
            playlistItemId: item.playlistItemId,
            groupId: item.groupId,
          ));
          flatIdx++;
        } else {
          rebuilt.add(item);
        }
      }
      state = state.copyWith(queueDisplayItems: rebuilt);
    }

    state = state.copyWith(
      currentQueueSongs: newQueue,
      cachedCurrentIndex: newCurrentIndex,
    );
    await Future<void>.delayed(Duration.zero);
    suppressEvents = false;
  }

  Future<void> recomputeDisplayOrders(String collectionId) async {
    final tag = await tagRepository.getCollectionTag(collectionId);
    if (tag == null || !tag.isCollection) return;
    final metadata = tag.metadata;
    if (metadata == null || metadata.items.isEmpty) return;

    final sortedItems = List<TagItem>.from(metadata.items)
      ..sort((a, b) => a.order.compareTo(b.order));

    final reorderedIds = sortedItems.map((i) => i.id).toList();
    await tagRepository.reorderCollectionItems(
        collectionId, reorderedIds);
  }

  // ==========================================================================
  // Collection Shuffle (CollectionShuffleMixin)
  // ==========================================================================

  Future<bool> removeFromQueue(int index) async {
    if (index < 0 || index >= state.currentQueueSongs.length) return false;

    final aq = await getActiveQueue();
    if (aq?.metadata == null) return false;

    final metadata = aq!.metadata!;
    final wasCurrentlyPlaying = index == metadata.currentIndex;

    final displayItem = state.queueDisplayItems
        .where((d) => d.isSong && d.flatIndex == index)
        .firstOrNull;

    if (displayItem != null && displayItem.playlistItemId != null) {
      if (displayItem.groupId != null) {
        await tagRepository.removeItemFromCollection(
          displayItem.groupId!,
          displayItem.playlistItemId!,
        );
      } else {
        await tagRepository.removeItemFromCollection(
          state.activeQueueId,
          displayItem.playlistItemId!,
        );
      }
    } else {
      final su = state.currentQueueSongs[index];
      final topLevelItem = metadata.items.firstWhere(
        (i) =>
            i.itemType == TagItemType.songUnit && i.targetId == su.id,
        orElse: () => throw StateError('Song not found in queue metadata'),
      );
      await tagRepository.removeItemFromCollection(
        state.activeQueueId,
        topLevelItem.id,
      );
    }

    var newIndex = metadata.currentIndex;
    if (index < newIndex) {
      newIndex--;
    } else if (index == newIndex) {
      if (newIndex >= state.currentQueueSongs.length - 1) {
        newIndex = state.currentQueueSongs.length - 2;
      }
    }
    if (newIndex < -1) newIndex = -1;

    final refreshedQueue = await getActiveQueue();
    if (refreshedQueue?.metadata != null) {
      await updateActiveQueue(
        refreshedQueue!.metadata!.copyWith(currentIndex: newIndex),
      );
    }

    await loadCurrentQueueSongs();
    await _updateCachedValues();
    return wasCurrentlyPlaying;
  }

  Future<void> clearQueue() async {
    await clearCollection(state.activeQueueId);
  }

  Future<int> deduplicateQueue() async {
    if (state.currentQueueSongs.length <= 1) return 0;

    final aq = await getActiveQueue();
    if (aq?.metadata == null) return 0;

    final metadata = aq!.metadata!;
    final currentSong = currentSongUnit;
    final originalLength = state.currentQueueSongs.length;

    final seenIds = <String>{};
    final deduplicated = <SongUnit>[];
    for (final song in state.currentQueueSongs) {
      if (!seenIds.contains(song.id)) {
        seenIds.add(song.id);
        deduplicated.add(song);
      }
    }

    var newIdx = metadata.currentIndex;
    if (currentSong != null) {
      newIdx = deduplicated.indexWhere((s) => s.id == currentSong.id);
      if (newIdx == -1 && deduplicated.isNotEmpty) newIdx = 0;
    } else if (newIdx >= deduplicated.length) {
      newIdx = deduplicated.length - 1;
    }

    final removedCount = originalLength - deduplicated.length;

    if (removedCount > 0) {
      final newItems = deduplicated.asMap().entries.map((entry) {
        return TagItem(
          id: _uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: entry.value.id,
          order: entry.key,
          inheritLock: true,
        );
      }).toList();

      await updateActiveQueue(
        metadata.copyWith(items: newItems, currentIndex: newIdx),
      );
      await loadCurrentQueueSongs();
      await _updateCachedValues();
    }

    return removedCount;
  }

  Future<void> shuffle(String collectionId) async {
    try {
      state = state.copyWith(clearError: true);
      final currentSong = currentSongUnit;
      await tagRepository.shuffleCollection(
        collectionId,
        currentSongId: currentSong?.id,
      );

      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }
    } catch (e, stackTrace) {
      debugPrint('TagNotifier: shuffle() - caught exception: $e');
      debugPrint('TagNotifier: shuffle() - stack trace: $stackTrace');
      state = state.copyWith(error: e.toString());
    }
  }

  Future<int> deduplicate(String collectionId) async {
    try {
      state = state.copyWith(clearError: true);
      final removedCount =
          await tagRepository.deduplicateCollection(collectionId);

      if (removedCount > 0) {
        if (collectionId == state.activeQueueId) {
          await loadCurrentQueueSongs();
          await _updateCachedValues();
        }
      }

      return removedCount;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return 0;
    }
  }

  Future<void> clearCollection(String collectionId) async {
    try {
      state = state.copyWith(clearError: true);
      final collection =
          await tagRepository.getCollectionTag(collectionId);
      if (collection == null || !collection.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        return;
      }

      final metadata = collection.metadata!;

      if (metadata.isQueue) {
        await _recursivelyDeleteQueueOnlyGroups(
            collectionId, metadata.items);
        await loadAllTags();
      }

      final clearedMetadata =
          metadata.copyWith(items: [], currentIndex: -1);
      await tagRepository.updateCollectionMetadata(
          collectionId, clearedMetadata);

      if (collectionId == state.activeQueueId) {
        state = state.copyWith(
          currentQueueSongs: [],
          queueDisplayItems: [],
        );
        await _updateCachedValues();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> _recursivelyDeleteQueueOnlyGroups(
    String queueId,
    List<TagItem> items,
  ) async {
    for (final item in items) {
      if (item.itemType == TagItemType.tagReference) {
        final groupId = item.targetId;
        final groupTag = await tagRepository.getCollectionTag(groupId);
        if (groupTag != null && groupTag.isGroup) {
          final groupMetadata = groupTag.metadata;
          if (groupMetadata != null &&
              groupMetadata.items.isNotEmpty) {
            await _recursivelyDeleteQueueOnlyGroups(
                groupId, groupMetadata.items);
          }
          final isOnlyReferencedHere =
              await _isGroupOnlyReferencedInCollection(
                  groupId, queueId);
          if (isOnlyReferencedHere) {
            debugPrint(
                'Deleting queue-only group: ${groupTag.name} ($groupId)');
            await tagRepository.deleteTag(groupId);
          }
        }
      }
    }
  }

  Future<bool> _isGroupOnlyReferencedInCollection(
    String groupId,
    String collectionId,
  ) async {
    final allCollections =
        state.allTags.where((t) => t.isCollection).toList();
    var referenceCount = 0;
    for (final collection in allCollections) {
      if (collection.metadata == null) continue;
      final hasReference = await _collectionReferencesGroup(
        collection.id,
        groupId,
        collection.metadata!.items,
      );
      if (hasReference) {
        referenceCount++;
        if (referenceCount > 1) return false;
      }
    }
    return referenceCount == 1;
  }

  Future<bool> _collectionReferencesGroup(
    String collectionId,
    String groupId,
    List<TagItem> items,
  ) async {
    for (final item in items) {
      if (item.itemType == TagItemType.tagReference) {
        if (item.targetId == groupId) return true;
        final nestedGroup =
            await tagRepository.getCollectionTag(item.targetId);
        if (nestedGroup?.metadata != null) {
          final hasReference = await _collectionReferencesGroup(
            item.targetId,
            groupId,
            nestedGroup!.metadata!.items,
          );
          if (hasReference) return true;
        }
      }
    }
    return false;
  }

  // ==========================================================================
  // Collection Queue (CollectionQueueMixin)
  // ==========================================================================

  Future<List<SongUnit>> resolveContent(
    String collectionId, {
    int depth = 0,
  }) async {
    if (depth > 10) {
      debugPrint('Max collection nesting depth reached');
      return [];
    }

    final tag = await tagRepository.getCollectionTag(collectionId);
    if (tag == null || !tag.isCollection) return [];

    final metadata = tag.metadata;
    if (metadata == null) return [];

    final result = <SongUnit>[];

    for (final item in metadata.items) {
      switch (item.itemType) {
        case TagItemType.songUnit:
          final songUnit =
              await libraryRepository.getSongUnit(item.targetId);
          if (songUnit != null) result.add(songUnit);
          break;
        case TagItemType.tagReference:
          final nestedSongs = await resolveContent(
            item.targetId,
            depth: depth + 1,
          );
          result.addAll(nestedSongs);
          break;
      }
    }

    return result;
  }

  Future<Tag?> addCollectionToQueue(
    String collectionId, {
    bool? overrideLock,
  }) async {
    try {
      state = state.copyWith(clearError: true);
      final sourceCollection =
          await tagRepository.getCollectionTag(collectionId);
      if (sourceCollection == null || !sourceCollection.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        return null;
      }

      final sourceItems =
          await tagRepository.getCollectionItems(collectionId);
      if (sourceItems.isEmpty) {
        state = state.copyWith(error: 'Collection is empty');
        return null;
      }

      final lockState = overrideLock ?? sourceCollection.isLocked;

      final group = await tagRepository.createCollection(
        sourceCollection.name,
        parentId: state.activeQueueId,
        isGroup: true,
      );

      if (lockState) {
        await tagRepository.setCollectionLock(group.id, true);
      }

      final copiedCount =
          await tagRepository.deepCopyCollection(collectionId, group.id);

      if (copiedCount == 0) {
        await tagRepository.deleteTag(group.id);
        state = state.copyWith(error: 'Collection is empty');
        return null;
      }

      final aq = await getActiveQueue();
      if (aq?.metadata == null) return null;

      final metadata = aq!.metadata!;
      final nextOrder = metadata.items.isEmpty
          ? 0
          : metadata.items
                  .map((i) => i.order)
                  .reduce((a, b) => a > b ? a : b) +
              1;

      final groupRef = TagItem(
        id: _uuid.v4(),
        itemType: TagItemType.tagReference,
        targetId: group.id,
        order: nextOrder,
        inheritLock: true,
      );

      await tagRepository.addItemToCollection(
          state.activeQueueId, groupRef);

      await loadCurrentQueueSongs();
      await _updateCachedValues();

      return await tagRepository.getCollectionTag(group.id);
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return null;
    }
  }

  Future<int> addCollectionItemsToQueue(String collectionId) async {
    try {
      state = state.copyWith(clearError: true);
      final addedCount = await tagRepository.deepCopyCollection(
        collectionId, state.activeQueueId,
      );

      if (addedCount == 0) {
        state = state.copyWith(error: 'Collection is empty');
        return 0;
      }

      await loadCurrentQueueSongs();
      await _updateCachedValues();
      return addedCount;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return 0;
    }
  }

  Future<void> dissolveGroup(
      String parentCollectionId, String groupId) async {
    try {
      state = state.copyWith(clearError: true);
      suppressEvents = true;

      final actualParentId =
          await _resolveParentForGroup(parentCollectionId, groupId);
      if (actualParentId == null) {
        suppressEvents = false;
        return;
      }

      final parent =
          await tagRepository.getCollectionTag(actualParentId);
      if (parent == null || !parent.isCollection) {
        suppressEvents = false;
        return;
      }

      final parentMeta = parent.metadata!;
      final items = List<TagItem>.from(parentMeta.items);

      final groupRefIndex = items.indexWhere(
        (i) =>
            i.itemType == TagItemType.tagReference &&
            i.targetId == groupId,
      );
      if (groupRefIndex == -1) {
        suppressEvents = false;
        return;
      }

      final groupTag = await tagRepository.getCollectionTag(groupId);
      if (groupTag == null || groupTag.metadata == null) {
        suppressEvents = false;
        return;
      }

      final groupItems = groupTag.metadata!.items;
      items.removeAt(groupRefIndex);

      for (var i = 0; i < groupItems.length; i++) {
        items.insert(
          groupRefIndex + i,
          TagItem(
            id: _uuid.v4(),
            itemType: groupItems[i].itemType,
            targetId: groupItems[i].targetId,
            order: groupRefIndex + i,
            inheritLock: groupItems[i].inheritLock,
          ),
        );
      }

      for (var i = 0; i < items.length; i++) {
        items[i] = items[i].copyWith(order: i);
      }

      final updatedMetadata = parentMeta.copyWith(
        items: items,
        updatedAt: DateTime.now(),
      );
      await tagRepository.updateCollectionMetadata(
          actualParentId, updatedMetadata);

      if (!await _isReferencedByOtherCollections(groupId,
          excludeCollectionId: actualParentId)) {
        await tagRepository.deleteTag(groupId);
      }

      await loadTagsSilent();
      await loadCurrentQueueSongs();
      await _updateCachedValues();

      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> removeGroupFromQueue(
    String parentCollectionId,
    String groupId,
  ) async {
    try {
      state = state.copyWith(clearError: true);
      suppressEvents = true;

      final actualParentId =
          await _resolveParentForGroup(parentCollectionId, groupId);
      if (actualParentId == null) {
        state = state.copyWith(
            error: 'Group reference not found in any parent');
        suppressEvents = false;
        return;
      }

      final parent =
          await tagRepository.getCollectionTag(actualParentId);
      if (parent == null || !parent.isCollection) {
        suppressEvents = false;
        return;
      }

      final parentMeta = parent.metadata!;
      final refItem = parentMeta.items.firstWhere(
        (i) =>
            i.itemType == TagItemType.tagReference &&
            i.targetId == groupId,
        orElse: () => throw StateError('Group reference not found'),
      );

      await tagRepository.removeItemFromCollection(
          actualParentId, refItem.id);

      if (!await _isReferencedByOtherCollections(groupId,
          excludeCollectionId: actualParentId)) {
        await tagRepository.deleteTag(groupId);
      }

      await loadTagsSilent();
      await loadCurrentQueueSongs();
      await _updateCachedValues();

      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<String?> _resolveParentForGroup(
    String parentCollectionId,
    String groupId,
  ) async {
    final parent =
        await tagRepository.getCollectionTag(parentCollectionId);
    if (parent != null && parent.metadata != null) {
      final hasRef = parent.metadata!.items.any(
        (i) =>
            i.itemType == TagItemType.tagReference &&
            i.targetId == groupId,
      );
      if (hasRef) return parentCollectionId;
    }

    final groupTag = await tagRepository.getCollectionTag(groupId);
    if (groupTag?.parentId != null) {
      final realParent =
          await tagRepository.getCollectionTag(groupTag!.parentId!);
      if (realParent != null && realParent.metadata != null) {
        final hasRef = realParent.metadata!.items.any(
          (i) =>
              i.itemType == TagItemType.tagReference &&
              i.targetId == groupId,
        );
        if (hasRef) return groupTag.parentId;
      }
    }

    return null;
  }

  Future<bool> _isReferencedByOtherCollections(
    String groupId, {
    required String excludeCollectionId,
  }) async {
    final allTags = await tagRepository.getAllTags();
    for (final tag in allTags) {
      if (tag.id == excludeCollectionId) continue;
      if (!tag.isCollection) continue;
      final items = tag.metadata?.items ?? [];
      for (final item in items) {
        if (item.itemType == TagItemType.tagReference &&
            item.targetId == groupId) {
          return true;
        }
      }
    }
    return false;
  }

  // ==========================================================================
  // Queue Requests (QueueRequestMixin)
  // ==========================================================================

  Future<bool> requestSong(String songUnitId) async {
    try {
      state = state.copyWith(clearError: true);
      final songUnit =
          await getSongUnitFromLocalOrRemote(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return false;
      }
      return await requestSongWithUnit(songUnit);
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> requestSongWithUnit(SongUnit songUnit) async {
    try {
      state = state.copyWith(clearError: true);
      final aq = await getActiveQueue();
      if (aq?.metadata == null) return false;
      final metadata = aq!.metadata!;
      final wasEmpty = state.currentQueueSongs.isEmpty;

      final newItem = TagItem(
        id: _uuid.v4(),
        itemType: TagItemType.songUnit,
        targetId: songUnit.id,
        order: metadata.items.length,
        inheritLock: true,
      );

      final newIndex =
          metadata.currentIndex < 0 ? 0 : metadata.currentIndex;

      await updateActiveQueue(
        metadata.copyWith(
          items: [...metadata.items, newItem],
          currentIndex: newIndex,
        ),
      );

      await loadCurrentQueueSongs();
      await _updateCachedValues();
      return wasEmpty;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<bool> requestSongsBatch(List<SongUnit> songUnits) async {
    if (songUnits.isEmpty) return false;
    try {
      state = state.copyWith(clearError: true);
      final aq = await getActiveQueue();
      if (aq?.metadata == null) return false;
      final metadata = aq!.metadata!;
      final wasEmpty = state.currentQueueSongs.isEmpty;

      final newItems = <TagItem>[];
      for (var i = 0; i < songUnits.length; i++) {
        final songUnit = songUnits[i];
        newItems.add(TagItem(
          id: _uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: songUnit.id,
          order: metadata.items.length + i,
          inheritLock: true,
        ));
      }

      final newIndex =
          metadata.currentIndex < 0 ? 0 : metadata.currentIndex;

      await updateActiveQueue(
        metadata.copyWith(
          items: [...metadata.items, ...newItems],
          currentIndex: newIndex,
        ),
      );

      await loadCurrentQueueSongs();
      await _updateCachedValues();
      return wasEmpty;
    } catch (e) {
      state = state.copyWith(error: e.toString());
      return false;
    }
  }

  Future<void> requestPrioritySong(String songUnitId) async {
    try {
      state = state.copyWith(clearError: true);
      final songUnit =
          await libraryRepository.getSongUnit(songUnitId);
      if (songUnit == null) {
        state = state.copyWith(error: 'Song Unit not found');
        return;
      }

      final aq = await getActiveQueue();
      if (aq?.metadata == null) return;
      final metadata = aq!.metadata!;

      if (state.currentQueueSongs.isEmpty ||
          metadata.currentIndex < 0) {
        final newItem = TagItem(
          id: _uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: songUnit.id,
          order: 0,
          inheritLock: true,
        );
        await updateActiveQueue(
          metadata.copyWith(items: [newItem], currentIndex: 0),
        );
      } else {
        final insertIndex = metadata.currentIndex + 1;
        final newItem = TagItem(
          id: _uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: songUnit.id,
          order: insertIndex,
          inheritLock: true,
        );
        final updatedItems = [
          ...metadata.items.sublist(0, insertIndex),
          newItem,
          ...metadata.items
              .sublist(insertIndex)
              .map((item) => item.copyWith(order: item.order + 1)),
        ];
        await updateActiveQueue(
            metadata.copyWith(items: updatedItems));
      }

      await loadCurrentQueueSongs();
      await _updateCachedValues();
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> ensureQueuePopulated() async {
    if (state.currentQueueSongs.isNotEmpty) return;
    await loadCurrentQueueSongs();
    await _updateCachedValues();
    if (state.currentQueueSongs.isNotEmpty) return;

    final currentSong = _playerNotifier.currentSongUnit;
    if (currentSong == null) return;

    final allSongs = await libraryRepository.getAllSongUnits();
    if (allSongs.isEmpty) {
      await requestSongWithUnit(currentSong);
      return;
    }

    await requestSongsBatch(allSongs);

    final idx = state.currentQueueSongs.indexWhere(
      (s) => s.id == currentSong.id,
    );
    if (idx >= 0) {
      final aq = await getActiveQueue();
      if (aq?.metadata != null) {
        await updateActiveQueue(
          aq!.metadata!.copyWith(currentIndex: idx),
        );
        await _updateCachedValues();
      }
    }
  }

  void savePlaybackMode() {
    final modeStr = state.playbackMode.toString().split('.').last;
    playbackStateStorage.saveQueueState(
      currentQueueId: state.activeQueueId,
      repeatMode: modeStr,
      shuffleEnabled: false,
    );
  }

  Future<void> restorePlaybackMode() async {
    try {
      final storedState = await playbackStateStorage.getQueueState();
      final modeStr = storedState['repeatMode'] as String? ?? 'sequential';
      PlaybackMode mode;
      switch (modeStr) {
        case 'sequential':
          mode = PlaybackMode.sequential;
          break;
        case 'repeatAll':
          mode = PlaybackMode.repeatAll;
          break;
        case 'repeatOne':
          mode = PlaybackMode.repeatOne;
          break;
        case 'random':
          mode = PlaybackMode.random;
          break;
        default:
          mode = PlaybackMode.sequential;
      }
      state = state.copyWith(playbackMode: mode);
    } catch (e) {
      debugPrint('Failed to restore playback mode: $e');
    }
  }

  Future<List<Tag>> get allQueues async {
    final collections = await tagRepository.getCollections(
      includeGroups: false,
    );
    return collections.where((c) => c.isQueueCollection).toList();
  }

  Future<void> switchQueue(
    String queueId, {
    required PlayerNotifier playerVM,
  }) async {
    try {
      if (queueId == state.activeQueueId) return;

      final targetQueue =
          await tagRepository.getCollectionTag(queueId);
      if (targetQueue == null || !targetQueue.isCollection) {
        state = state.copyWith(error: 'Queue not found');
        return;
      }

      final currentQueue = await getActiveQueue();
      if (currentQueue?.metadata != null) {
        final currentPosition = playerVM.position.inMilliseconds;
        final isPlaying = playerVM.isPlaying;
        await updateActiveQueue(
          currentQueue!.metadata!.copyWith(
            playbackPositionMs: currentPosition,
            wasPlaying: isPlaying,
          ),
        );
      }

      state = state.copyWith(activeQueueId: queueId);
      await settingsRepository.setActiveQueueId(queueId);
      await loadCurrentQueueSongs();
      await _updateCachedValues();

      final targetMetadata = targetQueue.metadata;
      if (targetMetadata != null &&
          targetMetadata.currentIndex >= 0 &&
          targetMetadata.currentIndex <
              state.currentQueueSongs.length) {
        final songToPlay =
            state.currentQueueSongs[targetMetadata.currentIndex];
        await playerVM.play(songToPlay);

        var attempts = 0;
        while (attempts < 20 &&
            playerVM.status != PlaybackStatus.playing &&
            playerVM.status != PlaybackStatus.paused) {
          await Future.delayed(const Duration(milliseconds: 50));
          attempts++;
        }

        if (targetMetadata.playbackPositionMs > 0) {
          await playerVM.seekTo(
            Duration(milliseconds: targetMetadata.playbackPositionMs),
          );
        }

        if (!targetMetadata.wasPlaying) {
          await playerVM.pause();
        }
      } else {
        await playerVM.stop();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> duplicateQueue(String queueId) async {
    try {
      final sourceQueue =
          await tagRepository.getCollectionTag(queueId);
      if (sourceQueue == null || !sourceQueue.isCollection) {
        state = state.copyWith(error: 'Queue not found');
        return;
      }
      final metadata = sourceQueue.metadata!;
      final newTag = await tagRepository.createCollection(
        '${sourceQueue.name} (Copy)',
      );
      final newMetadata = metadata.copyWith(
        currentIndex: -1,
        playbackPositionMs: 0,
        wasPlaying: false,
      );
      final updatedTag = newTag.copyWith(metadata: newMetadata);
      await tagRepository.updateTag(updatedTag);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  // ==========================================================================
  // Playback Mode & Navigation (QueuePlaybackMixin)
  // ==========================================================================

  void setPlaybackMode(PlaybackMode mode) async {
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    if (metadata.removeAfterPlay &&
        (mode == PlaybackMode.repeatAll ||
            mode == PlaybackMode.repeatOne)) {
      return;
    }
    state = state.copyWith(playbackMode: mode);
    savePlaybackMode();
  }

  void setRemoveAfterPlay(bool value) async {
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    PlaybackMode? newMode;
    if (value &&
        (state.playbackMode == PlaybackMode.repeatAll ||
            state.playbackMode == PlaybackMode.repeatOne)) {
      newMode = PlaybackMode.sequential;
    }
    await updateActiveQueue(
        metadata.copyWith(removeAfterPlay: value));
    await _updateCachedValues();
    if (newMode != null) {
      state = state.copyWith(playbackMode: newMode);
    }
  }

  Future<SongUnit?> advanceToNext() async {
    if (state.currentQueueSongs.isEmpty) return null;
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return null;
    final metadata = aq!.metadata!;
    var newIndex = metadata.currentIndex;

    switch (state.playbackMode) {
      case PlaybackMode.sequential:
        if (hasNext) {
          newIndex++;
        } else {
          // Notify listeners that we're at end (no state change needed)
          return null;
        }
        break;
      case PlaybackMode.repeatAll:
        newIndex = (newIndex + 1) % state.currentQueueSongs.length;
        break;
      case PlaybackMode.repeatOne:
        break;
      case PlaybackMode.random:
        if (state.currentQueueSongs.length > 1) {
          do {
            newIndex =
                _random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
        break;
    }

    await updateActiveQueue(
        metadata.copyWith(currentIndex: newIndex));
    await _updateCachedValues();
    return currentSongUnit;
  }

  Future<void> previous() async {
    if (state.currentQueueSongs.isEmpty) return;
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    var newIndex = metadata.currentIndex;

    switch (state.playbackMode) {
      case PlaybackMode.sequential:
      case PlaybackMode.repeatOne:
        if (hasPrevious) newIndex--;
        break;
      case PlaybackMode.repeatAll:
        newIndex = (newIndex - 1 + state.currentQueueSongs.length) %
            state.currentQueueSongs.length;
        break;
      case PlaybackMode.random:
        if (state.currentQueueSongs.length > 1) {
          do {
            newIndex =
                _random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
        break;
    }

    await updateActiveQueue(
        metadata.copyWith(currentIndex: newIndex));
    await _updateCachedValues();
  }

  Future<void> jumpTo(int index) async {
    if (index < 0 || index >= state.currentQueueSongs.length) return;
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    await updateActiveQueue(
      aq!.metadata!.copyWith(currentIndex: index),
    );
    await _updateCachedValues();
  }

  Future<void> next() async {
    await advanceToNext();
  }

  void updatePlaybackPosition(
      Duration position, bool isPlaying) async {
    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    await updateActiveQueue(
      metadata.copyWith(
        playbackPositionMs: position.inMilliseconds,
        wasPlaying: isPlaying,
      ),
    );
    await _updateCachedValues();
  }

  Future<void> playAndMoveToNext() async {
    await ensureQueuePopulated();
    final nextSong = await advanceToNext();
    if (nextSong != null) {
      await _playerNotifier.play(nextSong);
    }
  }

  Future<void> playAndMoveToPrevious() async {
    await ensureQueuePopulated();
    if (state.currentQueueSongs.isEmpty) return;

    final aq = await getActiveQueue();
    if (aq?.metadata == null) return;
    final metadata = aq!.metadata!;
    var newIndex = metadata.currentIndex;

    switch (state.playbackMode) {
      case PlaybackMode.sequential:
      case PlaybackMode.repeatOne:
        if (hasPrevious) {
          newIndex--;
        } else {
          return;
        }
        break;
      case PlaybackMode.repeatAll:
        newIndex = (newIndex - 1 + state.currentQueueSongs.length) %
            state.currentQueueSongs.length;
        break;
      case PlaybackMode.random:
        if (state.currentQueueSongs.length > 1) {
          do {
            newIndex =
                _random.nextInt(state.currentQueueSongs.length);
          } while (newIndex == metadata.currentIndex);
        }
        break;
    }

    await updateActiveQueue(
        metadata.copyWith(currentIndex: newIndex));
    await _updateCachedValues();

    final previousSong = currentSongUnit;
    if (previousSong != null) {
      await _playerNotifier.play(previousSong);
    }
  }

  // ==========================================================================
  // Drag Drop (DragDropMixin)
  // ==========================================================================

  Future<TagItem?> _findTagItem(
    String collectionId,
    String itemId,
  ) async {
    final tag = await tagRepository.getCollectionTag(collectionId);
    if (tag == null || !tag.isCollection) return null;
    final items = tag.metadata?.items ?? [];
    try {
      return items.firstWhere((i) => i.id == itemId);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _findContainingCollection(
    String parentCollectionId,
    String itemId, {
    int depth = 0,
  }) async {
    if (depth > 10) return null;
    final parentItem =
        await _findTagItem(parentCollectionId, itemId);
    if (parentItem != null) return parentCollectionId;

    final parentTag =
        await tagRepository.getCollectionTag(parentCollectionId);
    if (parentTag == null || !parentTag.isCollection) return null;
    final items = parentTag.metadata?.items ?? [];
    for (final item in items) {
      if (item.itemType == TagItemType.tagReference) {
        final refTag =
            await tagRepository.getCollectionTag(item.targetId);
        if (refTag != null && refTag.isGroup) {
          final found = await _findContainingCollection(
            item.targetId,
            itemId,
            depth: depth + 1,
          );
          if (found != null) return found;
        }
      }
    }
    return null;
  }

  Future<(String, TagItem)?> _findTagItemByTargetId(
    String parentCollectionId,
    String itemIdOrTargetId, {
    int depth = 0,
  }) async {
    if (depth > 10) return null;
    final parentTag =
        await tagRepository.getCollectionTag(parentCollectionId);
    if (parentTag == null || !parentTag.isCollection) return null;
    final parentItems = parentTag.metadata?.items ?? [];

    for (final pi in parentItems) {
      if (pi.itemType == TagItemType.songUnit &&
          pi.targetId == itemIdOrTargetId) {
        return (parentCollectionId, pi);
      }
    }

    for (final pi in parentItems) {
      if (pi.itemType == TagItemType.tagReference) {
        final groupTag =
            await tagRepository.getCollectionTag(pi.targetId);
        if (groupTag != null && groupTag.isGroup) {
          final result = await _findTagItemByTargetId(
            pi.targetId,
            itemIdOrTargetId,
            depth: depth + 1,
          );
          if (result != null) return result;
        }
      }
    }

    return null;
  }

  Future<void> moveSongUnitToGroup(
    String collectionId,
    String songUnitItemId,
    String targetGroupId, {
    int? insertIndex,
  }) async {
    try {
      state = state.copyWith(clearError: true);
      suppressEvents = true;

      final result = await _findTagItemByTargetId(
        collectionId,
        songUnitItemId,
      );

      if (result == null) {
        debugPrint(
            'moveSongUnitToGroup: song "$songUnitItemId" not found in "$collectionId"');
        state = state.copyWith(error: 'Item not found in collection');
        suppressEvents = false;
        return;
      }

      final sourceCollectionId = result.$1;
      final item = result.$2;
      final targetId = item.targetId;
      final actualItemId = item.id;

      await tagRepository.removeItemFromCollection(
        sourceCollectionId,
        actualItemId,
      );

      final groupTag =
          await tagRepository.getCollectionTag(targetGroupId);
      final groupItems = groupTag?.metadata?.items ?? [];
      int order;
      if (insertIndex != null &&
          insertIndex >= 0 &&
          insertIndex <= groupItems.length) {
        order = insertIndex;
      } else {
        order = groupItems.length;
      }

      await tagRepository.addItemToCollection(
        targetGroupId,
        TagItem(
          id: _uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: targetId,
          order: 0,
          inheritLock: true,
        ),
      );

      final freshGroup =
          await tagRepository.getCollectionTag(targetGroupId);
      if (freshGroup?.metadata != null &&
          order < (freshGroup!.metadata!.items.length - 1)) {
        final freshItems =
            List<TagItem>.from(freshGroup.metadata!.items);
        if (freshItems.isNotEmpty) {
          final newItem = freshItems.removeLast();
          final clampedIdx = order.clamp(0, freshItems.length);
          freshItems.insert(clampedIdx, newItem);
          await tagRepository.reorderCollectionItems(
            targetGroupId,
            freshItems.map((i) => i.id).toList(),
          );
        }
      }

      await recomputeDisplayOrders(sourceCollectionId);
      await loadTagsSilent();

      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }

      await Future<void>.delayed(Duration.zero);
      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> moveSongUnitOutOfGroup(
    String groupId,
    String songUnitItemId,
    String parentCollectionId, {
    required int insertIndex,
  }) async {
    try {
      state = state.copyWith(clearError: true);
      suppressEvents = true;

      final result =
          await _findTagItemByTargetId(groupId, songUnitItemId);
      final resolved = result ??
          await _findTagItemByTargetId(
              parentCollectionId, songUnitItemId);

      if (resolved == null) {
        state = state.copyWith(
            error: 'Item not found in group or not a song unit');
        suppressEvents = false;
        return;
      }

      final actualGroupId = resolved.$1;
      final item = resolved.$2;
      final targetId = item.targetId;
      final actualItemId = item.id;

      await tagRepository.removeItemFromCollection(
        actualGroupId,
        actualItemId,
      );

      await tagRepository.addItemToCollection(
        parentCollectionId,
        TagItem(
          id: _uuid.v4(),
          itemType: TagItemType.songUnit,
          targetId: targetId,
          order: 0,
          inheritLock: true,
        ),
      );

      final freshParent =
          await tagRepository.getCollectionTag(parentCollectionId);
      if (freshParent?.metadata != null) {
        final freshItems =
            List<TagItem>.from(freshParent!.metadata!.items);
        if (freshItems.isNotEmpty) {
          final newItem = freshItems.removeLast();
          final clampedIdx = insertIndex.clamp(0, freshItems.length);
          freshItems.insert(clampedIdx, newItem);
          await tagRepository.reorderCollectionItems(
            parentCollectionId,
            freshItems.map((i) => i.id).toList(),
          );
        }
      }

      await recomputeDisplayOrders(actualGroupId);
      await loadTagsSilent();

      if (parentCollectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }

      await Future<void>.delayed(Duration.zero);
      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> moveGroup(
    String parentCollectionId,
    String groupItemId,
    int newIndex,
  ) async {
    try {
      state = state.copyWith(clearError: true);
      suppressEvents = true;

      final actualParentId = await _findContainingCollection(
        parentCollectionId,
        groupItemId,
      );
      if (actualParentId == null) {
        state = state.copyWith(
            error: 'Group item not found in collection');
        suppressEvents = false;
        return;
      }

      final collection =
          await tagRepository.getCollectionTag(actualParentId);

      if (collection == null || !collection.isCollection) {
        state = state.copyWith(error: 'Collection not found');
        suppressEvents = false;
        return;
      }

      final metadata = collection.metadata!;
      final items = List<TagItem>.from(metadata.items);

      final currentIndex =
          items.indexWhere((i) => i.id == groupItemId);
      if (currentIndex == -1) {
        state = state.copyWith(
            error: 'Group item not found in collection');
        suppressEvents = false;
        return;
      }

      final clampedIndex = newIndex.clamp(0, items.length - 1);
      if (currentIndex == clampedIndex) {
        suppressEvents = false;
        return;
      }

      final item = items.removeAt(currentIndex);
      items.insert(clampedIndex, item);

      final reorderedIds = items.map((i) => i.id).toList();
      await tagRepository.reorderCollectionItems(
          actualParentId, reorderedIds);

      await loadTagsSilent();

      if (parentCollectionId == state.activeQueueId ||
          actualParentId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }

      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> moveGroupIntoGroup(
    String rootCollectionId,
    String groupItemId,
    String targetGroupId,
  ) async {
    try {
      state = state.copyWith(clearError: true);
      suppressEvents = true;

      final sourceParentId = await _findContainingCollection(
        rootCollectionId,
        groupItemId,
      );
      if (sourceParentId == null) {
        state = state.copyWith(error: 'Group item not found');
        suppressEvents = false;
        return;
      }

      final item =
          await _findTagItem(sourceParentId, groupItemId);
      if (item == null ||
          item.itemType != TagItemType.tagReference) {
        state = state.copyWith(error: 'Group reference not found');
        suppressEvents = false;
        return;
      }

      final groupId = item.targetId;
      if (groupId == targetGroupId) return;

      await tagRepository.removeItemFromCollection(
          sourceParentId, item.id);

      final targetTag =
          await tagRepository.getCollectionTag(targetGroupId);
      final targetItems = targetTag?.metadata?.items ?? [];
      await tagRepository.addItemToCollection(
        targetGroupId,
        TagItem(
          id: _uuid.v4(),
          itemType: TagItemType.tagReference,
          targetId: groupId,
          order: targetItems.length,
          inheritLock: true,
        ),
      );

      await recomputeDisplayOrders(sourceParentId);
      await recomputeDisplayOrders(targetGroupId);
      await loadTagsSilent();

      if (rootCollectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }

      await Future<void>.delayed(Duration.zero);
      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> moveGroupOutToCollection(
    String rootCollectionId,
    String groupItemId,
    String targetCollectionId,
    int insertIndex,
  ) async {
    try {
      state = state.copyWith(clearError: true);
      suppressEvents = true;

      final sourceParentId = await _findContainingCollection(
        rootCollectionId,
        groupItemId,
      );
      if (sourceParentId == null) {
        state = state.copyWith(error: 'Group item not found');
        suppressEvents = false;
        return;
      }

      if (sourceParentId == targetCollectionId) {
        suppressEvents = false;
        await moveGroup(rootCollectionId, groupItemId, insertIndex);
        return;
      }

      final item =
          await _findTagItem(sourceParentId, groupItemId);
      if (item == null ||
          item.itemType != TagItemType.tagReference) {
        state = state.copyWith(error: 'Group reference not found');
        suppressEvents = false;
        return;
      }

      final groupId = item.targetId;

      await tagRepository.removeItemFromCollection(
          sourceParentId, item.id);

      await tagRepository.addItemToCollection(
        targetCollectionId,
        TagItem(
          id: _uuid.v4(),
          itemType: TagItemType.tagReference,
          targetId: groupId,
          order: insertIndex,
          inheritLock: true,
        ),
      );

      await recomputeDisplayOrders(sourceParentId);
      await recomputeDisplayOrders(targetCollectionId);
      await loadTagsSilent();

      if (rootCollectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }

      suppressEvents = false;
    } catch (e) {
      suppressEvents = false;
      state = state.copyWith(error: e.toString());
    }
  }

  // ==========================================================================
  // Selection (SelectionMixin)
  // ==========================================================================

  void enterSelectionMode() {
    state = state.copyWith(selectionModeActive: true);
  }

  void toggleSelection(String itemId) {
    final updated = Set<String>.from(state.selectedItemIds);
    if (updated.contains(itemId)) {
      updated.remove(itemId);
    } else {
      updated.add(itemId);
    }
    state = state.copyWith(
      selectedItemIds: updated,
      selectionModeActive: true,
    );
  }

  void clearSelection() {
    state = state.copyWith(
      selectedItemIds: const {},
      selectionModeActive: false,
    );
  }

  bool isSelected(String itemId) =>
      state.selectedItemIds.contains(itemId);

  Future<List<TagItem>> _collectSelectedItemsFromGroups(
    String collectionId,
  ) async {
    final result = <TagItem>[];
    final parentTag =
        await tagRepository.getCollectionTag(collectionId);
    if (parentTag == null || !parentTag.isCollection) return result;

    final items = parentTag.metadata?.items ?? [];
    for (final item in items) {
      if (item.itemType == TagItemType.tagReference) {
        final refTag =
            await tagRepository.getCollectionTag(item.targetId);
        if (refTag != null && refTag.isGroup) {
          final groupItems =
              await tagRepository.getCollectionItems(item.targetId);
          for (final gi in groupItems) {
            if (state.selectedItemIds.contains(gi.id)) {
              result.add(gi);
            }
          }
        }
      }
    }
    return result;
  }

  Future<void> _removeItemFromCurrentLocation(
    String collectionId,
    String itemId,
  ) async {
    final containingId =
        await _findContainingCollectionForBulk(collectionId, itemId);
    if (containingId != null) {
      await tagRepository.removeItemFromCollection(
          containingId, itemId);
    }
  }

  Future<String?> _findContainingCollectionForBulk(
    String parentCollectionId,
    String itemId, {
    int depth = 0,
  }) async {
    if (depth > 10) return null;
    final parentTag =
        await tagRepository.getCollectionTag(parentCollectionId);
    if (parentTag == null || !parentTag.isCollection) return null;
    final items = parentTag.metadata?.items ?? [];

    for (final item in items) {
      if (item.id == itemId) return parentCollectionId;
    }

    for (final item in items) {
      if (item.itemType == TagItemType.tagReference) {
        final refTag =
            await tagRepository.getCollectionTag(item.targetId);
        if (refTag != null && refTag.isGroup) {
          final found = await _findContainingCollectionForBulk(
            item.targetId,
            itemId,
            depth: depth + 1,
          );
          if (found != null) return found;
        }
      }
    }
    return null;
  }

  Future<void> bulkMoveToGroup(
    String collectionId,
    String targetGroupId,
  ) async {
    if (state.selectedItemIds.isEmpty) return;

    try {
      state = state.copyWith(clearError: true);

      final allItems =
          await tagRepository.getCollectionItems(collectionId);
      final selectedItems = allItems
          .where((item) => state.selectedItemIds.contains(item.id))
          .toList();

      final groupItems =
          await _collectSelectedItemsFromGroups(collectionId);
      selectedItems.addAll(groupItems);

      if (selectedItems.isEmpty) {
        state = state.copyWith(
          selectedItemIds: const {},
          selectionModeActive: false,
        );
        return;
      }

      selectedItems.sort((a, b) => a.order.compareTo(b.order));

      for (final item in selectedItems) {
        await _removeItemFromCurrentLocation(collectionId, item.id);
      }

      final existingGroupItems =
          await tagRepository.getCollectionItems(targetGroupId);
      var insertOrder = existingGroupItems.isEmpty
          ? 0
          : existingGroupItems.map((i) => i.order).reduce(max) + 1;

      for (final item in selectedItems) {
        await tagRepository.addItemToCollection(
          targetGroupId,
          TagItem(
            id: _uuid.v4(),
            itemType: TagItemType.songUnit,
            targetId: item.targetId,
            order: insertOrder++,
            inheritLock: true,
          ),
        );
      }

      state = state.copyWith(
        selectedItemIds: const {},
        selectionModeActive: false,
      );

      await recomputeDisplayOrders(collectionId);
      await recomputeDisplayOrders(targetGroupId);

      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> bulkRemoveFromGroup(String collectionId) async {
    if (state.selectedItemIds.isEmpty) return;

    try {
      state = state.copyWith(clearError: true);

      final selectedItems =
          await _collectSelectedItemsFromGroups(collectionId);
      selectedItems.sort((a, b) => a.order.compareTo(b.order));

      if (selectedItems.isEmpty) {
        state = state.copyWith(
          selectedItemIds: const {},
          selectionModeActive: false,
        );
        return;
      }

      for (final item in selectedItems) {
        await _removeItemFromCurrentLocation(collectionId, item.id);
      }

      final topLevelItems =
          await tagRepository.getCollectionItems(collectionId);
      var insertOrder = topLevelItems.isEmpty
          ? 0
          : topLevelItems.map((i) => i.order).reduce(max) + 1;

      for (final item in selectedItems) {
        await tagRepository.addItemToCollection(
          collectionId,
          TagItem(
            id: _uuid.v4(),
            itemType: TagItemType.songUnit,
            targetId: item.targetId,
            order: insertOrder++,
            inheritLock: true,
          ),
        );
      }

      state = state.copyWith(
        selectedItemIds: const {},
        selectionModeActive: false,
      );

      await recomputeDisplayOrders(collectionId);

      if (collectionId == state.activeQueueId) {
        await loadCurrentQueueSongs();
        await _updateCachedValues();
      }
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  // ==========================================================================
  // Event Handlers
  // ==========================================================================

  void _onTagEvent(TagEvent event) {
    if (suppressEvents) return;
    debugPrint('TagNotifier._onTagEvent: $event');
    switch (event) {
      case TagCreated(tag: final tag):
        debugPrint('Tag created: ${tag.id} ${tag.name}');
        state = state.copyWith(allTags: [...state.allTags, tag]);
        _categorizeTag(tag);
      case TagUpdated(tag: final tag):
        debugPrint('Tag updated: ${tag.id} ${tag.name}');
        final index = state.allTags.indexWhere((t) => t.id == tag.id);
        if (index != -1) {
          final updatedAll = [...state.allTags];
          updatedAll[index] = tag;
          state = state.copyWith(allTags: updatedAll);
          _recategorizeTags();
        }
      case TagDeleted(tagId: final id):
        debugPrint('Tag deleted: $id');
        state = state.copyWith(
          allTags: state.allTags.where((t) => t.id != id).toList(),
        );
        _recategorizeTags();
      case AliasAdded():
        debugPrint('AliasAdded event');
        loadAllTags();
      case AliasRemoved():
        debugPrint('AliasRemoved event');
        loadAllTags();
    }
  }

  void _onLibraryError(Object error) {
    state = state.copyWith(error: error.toString());
  }

  void _onTagError(Object error) {
    state = state.copyWith(error: error.toString());
  }

  void _onLibraryEvent(LibraryEvent event) async {
    switch (event) {
      case SongUnitUpdated(songUnit: final songUnit):
        final index = state.currentQueueSongs
            .indexWhere((s) => s.id == songUnit.id);
        if (index != -1) {
          state = state.copyWith(currentQueueSongs: [
            ...state.currentQueueSongs.sublist(0, index),
            songUnit,
            ...state.currentQueueSongs.sublist(index + 1),
          ]);
          updateDisplayItemsForSongUnit(songUnit);
        }
      case SongUnitDeleted(songUnitId: final id):
        final index =
            state.currentQueueSongs.indexWhere((s) => s.id == id);
        if (index != -1) {
          final updatedSongs = state.currentQueueSongs
              .where((s) => s.id != id)
              .toList();

          final aq = await getActiveQueue();
          if (aq?.metadata != null) {
            final metadata = aq!.metadata!;
            var newIndex = metadata.currentIndex;
            if (index < newIndex) {
              newIndex--;
            } else if (index == newIndex) {
              if (newIndex >= updatedSongs.length) {
                newIndex = updatedSongs.length - 1;
              }
            }

            final updatedItems = metadata.items
                .where((item) => item.targetId != id)
                .toList();

            await updateActiveQueue(metadata.copyWith(
                items: updatedItems, currentIndex: newIndex));
          }
          state = state.copyWith(currentQueueSongs: updatedSongs);
        }
      case SongUnitAdded():
        break;
      case SongUnitMoved(songUnit: final songUnit):
        final index = state.currentQueueSongs
            .indexWhere((s) => s.id == songUnit.id);
        if (index != -1) {
          state = state.copyWith(currentQueueSongs: [
            ...state.currentQueueSongs.sublist(0, index),
            songUnit,
            ...state.currentQueueSongs.sublist(index + 1),
          ]);
          updateDisplayItemsForSongUnit(songUnit);
        }
    }
  }
}

final tagViewModelProvider =
    NotifierProvider<TagNotifier, TagState>(TagNotifier.new);
