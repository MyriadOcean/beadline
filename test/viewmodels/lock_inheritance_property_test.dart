/// Task 4.6: Property tests for lock inheritance
///
/// Properties tested:
/// - Property 24: Lock Inheritance from Playlist
/// - Property 25: Lock State Independence
///
/// **Validates: Requirements 8.2, 8.3, 8.5**
library;

import 'dart:math';

import 'package:beadline/app/providers.dart';
import 'package:beadline/models/song_unit.dart';
import 'package:beadline/models/tag_extensions.dart';
import 'package:beadline/player/player_view_model.dart';
import 'package:beadline/sharing/sharing_layer.dart';
import 'package:beadline/tags/tag_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

// Reuse mock infrastructure from shuffle_locks_property_test.dart
import 'shuffle_locks_property_test.dart';

import 'tag_test_support.dart';

// ============================================================================
// Rust-faithful mock repository + test context
// ============================================================================

/// [MockTagRepository] with Rust's lock-column sync restored.
///
/// Rust's `save_collection_metadata`
/// (`crates/beadline-tags/src/collection_repository.rs`) writes
/// `metadata.is_locked` back into the tag row's `is_locked` column on every
/// metadata save, so `Tag.isLocked` and `TagMetadata.isLocked` are always in
/// sync. The hub's shared mock only updates `metadata`, but
/// `TagNotifier.addCollectionToQueue` reads the tag-level `Tag.isLocked`
/// (`navigation_mixin.dart`) — without the sync, lock inheritance can never be
/// observed and Properties 24/25 fail.
///
/// Uses only the public mock API (`getTag`/`updateTag`) so the shared
/// `shuffle_locks_property_test.dart` stays untouched; see the repair report
/// for the equivalent one-line fix to apply there.
class LockInheritanceTagRepository extends MockTagRepository {
  LockInheritanceTagRepository(super.storage);

  @override
  Future<void> setCollectionLock(String collectionId, bool isLocked) async {
    final tag = await getTag(collectionId);
    if (tag == null || !tag.isCollection) {
      throw StateError('Not a collection');
    }
    final updated = tag.copyWith(
      metadata: tag.metadata!.copyWith(
        isLocked: isLocked,
        updatedAt: DateTime.now(),
      ),
      isLocked: isLocked,
    );
    await updateTag(updated);
  }
}

/// Same wiring as the hub's `ShuffleTestContext`, backed by
/// [LockInheritanceTagRepository] so tag-level locks behave as they do under
/// Rust. Only the pieces these tests use are kept.
class LockInheritanceTestContext {
  LockInheritanceTestContext() {
    songUnitStorage = InMemorySongUnitStorage();
    tagStorage = InMemoryTagStorage();
    libraryRepo = MockLibraryRepository(songUnitStorage);
    tagRepo = LockInheritanceTagRepository(tagStorage);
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
  late final LockInheritanceTagRepository tagRepo;
  late final MockSettingsRepository settingsRepo;
  late final MockPlaybackStateStorage playbackStorage;
  late final TagNotifier viewModel;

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

  void dispose() {
    container.dispose();
    libraryRepo.dispose();
    tagRepo.dispose();
    songUnitStorage.clear();
    tagStorage.clear();
  }
}

void main() {
  group('Lock Inheritance Property Tests (Task 4.6)', () {
    // ========================================================================
    // Feature: queue-playlist-system, Property 24: Lock Inheritance from Playlist
    // **Validates: Requirements 8.2, 8.3**
    //
    // For any playlist with a lock state, adding it to the queue should
    // create a group with the same lock state.
    // ========================================================================
    test('Property 24: Lock Inheritance from Playlist - '
        'group inherits lock state from source playlist', () async {
      const iterations = 100;
      final random = Random();

      for (var i = 0; i < iterations; i++) {
        final ctx = LockInheritanceTestContext();

        // Create a playlist with random songs
        final songCount = 2 + random.nextInt(5); // 2-6 songs
        final songs = await ctx.createSongs(songCount, prefix: 'P24');

        final playlist = await ctx.tagRepo.createCollection('Playlist_$i');
        for (var j = 0; j < songs.length; j++) {
          await ctx.tagRepo.addItemToCollection(
            playlist.id,
            makeItem(
              id: ShuffleTestGenerators.id(),
              type: TagItemType.songUnit,
              targetId: songs[j].id,
              order: j,
            ),
          );
        }

        // Randomly set lock state on the playlist
        final sourceLocked = random.nextBool();
        if (sourceLocked) {
          await ctx.tagRepo.setCollectionLock(playlist.id, true);
        }

        // Add playlist to queue
        final group = await ctx.viewModel.addCollectionToQueue(playlist.id);

        // Verify group was created
        expect(
          group,
          isNotNull,
          reason: 'Iteration $i: group should be created',
        );

        // Verify group's lock state matches the source playlist
        expect(
          group!.isLocked,
          equals(sourceLocked),
          reason:
              'Iteration $i: group lock state (${group.isLocked}) '
              'should match source playlist lock state ($sourceLocked)',
        );

        // Verify group is actually a group
        expect(
          group.isGroup,
          isTrue,
          reason: 'Iteration $i: created tag should be a group',
        );

        // Verify group contains the correct number of songs
        expect(
          group.playlistMetadata!.items.length,
          equals(songCount),
          reason: 'Iteration $i: group should contain all songs',
        );

        ctx.dispose();
      }
    });

    // ========================================================================
    // Feature: queue-playlist-system, Property 25: Lock State Independence
    // **Validates: Requirements 8.5**
    //
    // For any playlist and group created from it in the queue, changing the
    // playlist's lock state should not affect the group's lock state.
    // ========================================================================
    test('Property 25: Lock State Independence - '
        'changing playlist lock does not affect queue group lock', () async {
      const iterations = 100;
      final random = Random();

      for (var i = 0; i < iterations; i++) {
        final ctx = LockInheritanceTestContext();

        // Create a playlist with random songs
        final songCount = 2 + random.nextInt(4); // 2-5 songs
        final songs = await ctx.createSongs(songCount, prefix: 'P25');

        final playlist = await ctx.tagRepo.createCollection('Playlist_$i');
        for (var j = 0; j < songs.length; j++) {
          await ctx.tagRepo.addItemToCollection(
            playlist.id,
            makeItem(
              id: ShuffleTestGenerators.id(),
              type: TagItemType.songUnit,
              targetId: songs[j].id,
              order: j,
            ),
          );
        }

        // Set initial lock state randomly
        final initialLocked = random.nextBool();
        await ctx.tagRepo.setCollectionLock(playlist.id, initialLocked);

        // Add playlist to queue - group inherits lock state
        final group = await ctx.viewModel.addCollectionToQueue(playlist.id);
        expect(
          group,
          isNotNull,
          reason: 'Iteration $i: group should be created',
        );

        final groupId = group!.id;
        final groupLockAfterCreation = group.isLocked;

        // Verify initial inheritance
        expect(
          groupLockAfterCreation,
          equals(initialLocked),
          reason: 'Iteration $i: group should initially inherit lock state',
        );

        // Now toggle the playlist's lock state 1-3 times
        final toggleCount = 1 + random.nextInt(3);
        var currentPlaylistLock = initialLocked;
        for (var t = 0; t < toggleCount; t++) {
          currentPlaylistLock = !currentPlaylistLock;
          await ctx.tagRepo.setCollectionLock(playlist.id, currentPlaylistLock);
        }

        // Verify the playlist lock actually changed
        final updatedPlaylist = await ctx.tagRepo.getTag(playlist.id);
        expect(
          updatedPlaylist!.isLocked,
          equals(currentPlaylistLock),
          reason: 'Iteration $i: playlist lock should have changed',
        );

        // Verify the group's lock state is UNCHANGED
        final updatedGroup = await ctx.tagRepo.getTag(groupId);
        expect(
          updatedGroup!.isLocked,
          equals(groupLockAfterCreation),
          reason:
              'Iteration $i: group lock state should remain '
              '$groupLockAfterCreation after playlist lock changed to '
              '$currentPlaylistLock',
        );

        ctx.dispose();
      }
    });
  });
}

/// Replaces the real [PlayerNotifier], whose `build()` pulls in the player
/// engine (audio/video platform channels). Nothing in these tests drives
/// playback through it.
class _FakePlayerNotifier extends PlayerNotifier {
  @override
  PlayerState build() => const PlayerState();
}
