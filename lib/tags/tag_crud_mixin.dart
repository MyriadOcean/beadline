import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../library/library_repository.dart';
import '../models/tag_extensions.dart';
import '../src/rust/api/tag_api.dart' as rust_tag;
import '../src/rust/frb_generated.dart' show RustLib;
import 'tag_repository.dart';
import 'tag_view_model.dart' show TagState;

mixin TagCrudMixin on Notifier<TagState> {
  TagRepository get tagRepository;
  LibraryRepository get libraryRepository;

  bool get _rustAvailable {
    try {
      RustLib.instance.api;
      return true;
    } catch (_) {
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Tag Loading
  // ---------------------------------------------------------------------------

  Future<void> loadAllTags() async {
    try {
      final isInitialLoad = state.allTags.isEmpty;
      if (isInitialLoad) {
        state = state.copyWith(isLoading: true);
      }
      state = state.copyWith(error: null);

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

      recategorizeTags();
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
    recategorizeTags();
  }

  // ---------------------------------------------------------------------------
  // Tag CRUD
  // ---------------------------------------------------------------------------

  Future<Tag?> createTag(String name, {String? parentId}) async {
    try {
      state = state.copyWith(error: null);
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
      state = state.copyWith(error: null);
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
      state = state.copyWith(error: null);
      await tagRepository.deleteTag(tagId);
      syncDeleteTagFromRust(tagId);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  // ---------------------------------------------------------------------------
  // Aliases
  // ---------------------------------------------------------------------------

  Future<void> addAlias(String primaryTagId, String aliasName) async {
    try {
      state = state.copyWith(error: null);
      await tagRepository.addAlias(primaryTagId, aliasName);
      syncAddAliasToRust(primaryTagId, aliasName);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  Future<void> removeAlias(String primaryTagId, String aliasName) async {
    try {
      state = state.copyWith(error: null);
      await tagRepository.removeAlias(primaryTagId, aliasName);
      syncRemoveAliasFromRust(aliasName);
    } catch (e) {
      state = state.copyWith(error: e.toString());
    }
  }

  // ---------------------------------------------------------------------------
  // Tag-SongUnit Associations
  // ---------------------------------------------------------------------------

  Future<void> addTagToSongUnit(String songUnitId, String tagId) async {
    try {
      state = state.copyWith(error: null);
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
      state = state.copyWith(error: null);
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

  // ---------------------------------------------------------------------------
  // Batch Operations
  // ---------------------------------------------------------------------------

  Future<void> batchAddTags(
    List<String> songUnitIds,
    List<String> tagIds,
  ) async {
    try {
      state = state.copyWith(error: null, isLoading: true);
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
      state = state.copyWith(error: null, isLoading: true);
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

  // ---------------------------------------------------------------------------
  // Tag Queries
  // ---------------------------------------------------------------------------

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

  // ---------------------------------------------------------------------------
  // Categorization (called by event handlers and other mixins)
  // ---------------------------------------------------------------------------

  void categorizeTag(Tag tag) {
    switch (tag.tagType) {
      case TagType.builtIn:
        state = state.copyWith(builtInTags: [...state.builtInTags, tag]);
      case TagType.user:
        state = state.copyWith(userTags: [...state.userTags, tag]);
      case TagType.automatic:
        state = state.copyWith(automaticTags: [...state.automaticTags, tag]);
    }
  }

  void recategorizeTags() {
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

  // ---------------------------------------------------------------------------
  // Rust FRB Sync
  // ---------------------------------------------------------------------------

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
    rust_tag.deleteTag(id: tagId).catchError((Object e) {
      debugPrint('Rust sync: deleteTag failed for "$tagId": $e');
    });
  }

  void syncAddAliasToRust(String tagId, String alias) {
    if (!_rustAvailable) return;
    rust_tag.addAlias(tagId: tagId, alias: alias).catchError((Object e) {
      debugPrint('Rust sync: addAlias failed for "$tagId" / "$alias": $e');
    });
  }

  void syncRemoveAliasFromRust(String alias) {
    if (!_rustAvailable) return;
    rust_tag.removeAlias(alias: alias).catchError((Object e) {
      debugPrint('Rust sync: removeAlias failed for "$alias": $e');
    });
  }
}
