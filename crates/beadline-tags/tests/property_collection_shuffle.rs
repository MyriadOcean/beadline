// Feature: collection-rust-migration, shuffle / dedup / deep-copy
//
// Properties 21, 22, 26, 27 — **Validates: Requirements 7.4, 7.5, 7.8, 12.2,
// 12.3, 12.4, 12.5, 12.6**
//
// These formerly lived in `test/viewmodels/shuffle_locks_property_test.dart`,
// where they exercised `TagRepository.shuffleCollection` **on a Dart mock** —
// i.e. they proved the mock, not the product. `shuffle_collection`,
// `deduplicate_collection` and `deep_copy_collection` are all Rust, so the
// coverage belongs here against a real SQLite database.
//
// Also covers the two `deep_copy_inner` defects fixed alongside bug 3:
// song units missing from the library must not be copied through as ghosts,
// and a copied group must be linked into the target by a `TagReference`
// (`create_collection` only sets `parent_id` and never writes that link).

use sea_orm::{ConnectionTrait, DatabaseConnection, DbBackend, Statement};
use tokio::runtime::Runtime;

use beadline_core::database::init_song_units_schema;
use beadline_tags::collection_repository::*;
use beadline_tags::model::collection::*;

// ---------------------------------------------------------------------------
// Test DB helper
// ---------------------------------------------------------------------------

async fn test_db() -> DatabaseConnection {
    let conn = beadline_tags::database::init_database(":memory:")
        .await
        .expect("init tags database failed");
    init_song_units_schema(&conn)
        .await
        .expect("init song_units schema failed");
    conn.execute_raw(Statement::from_string(
        DbBackend::Sqlite,
        "PRAGMA foreign_keys = OFF".to_owned(),
    ))
    .await
    .ok();
    conn
}

/// Register a song unit row so `get_song_unit` finds it — i.e. the song
/// exists in the library. Anything not registered is a "ghost" from the
/// library's point of view.
///
/// Goes through `insert_song_unit` rather than a raw INSERT: `created_at` is a
/// `DateTime<Utc>` column and hand-written unix integers are rejected on read.
async fn insert_dummy_song_unit(conn: &DatabaseConnection, id: &str) {
    use beadline_core::model::metadata::Metadata;
    use beadline_core::model::playback_preferences::PlaybackPreferences;
    use beadline_core::model::song_unit::SongUnit;
    use beadline_core::model::source_collection::SourceCollection;

    let su = SongUnit {
        id: id.to_owned(),
        metadata: Metadata {
            title: id.to_owned(),
            artists: vec![],
            album: String::new(),
            year: None,
            duration: 0,
            thumbnail_path: None,
            thumbnail_source_id: None,
        },
        sources: SourceCollection {
            display_sources: vec![],
            audio_sources: vec![],
            instrumental_sources: vec![],
            hover_sources: vec![],
        },
        tag_ids: vec![],
        preferences: PlaybackPreferences {
            prefer_instrumental: false,
            preferred_display_source_id: None,
            preferred_audio_source_id: None,
            preferred_instrumental_source_id: None,
            preferred_hover_source_id: None,
        },
        library_location_id: None,
        is_temporary: false,
        discovered_at: None,
        original_file_path: None,
    };
    beadline_core::repository::insert_song_unit(conn, &su)
        .await
        .expect("insert song unit");
}

async fn add_song(conn: &DatabaseConnection, collection_id: &str, song_id: &str) {
    add_item_to_collection(
        conn,
        collection_id,
        CollectionItemType::SongUnit,
        song_id,
        true,
    )
    .await
    .expect("add song unit");
}

/// Creates a group under `parent`, links it with a `TagReference` (the link
/// `create_collection` does NOT write itself) and optionally locks it.
async fn make_group(conn: &DatabaseConnection, parent: &str, name: &str, locked: bool) -> String {
    let group = create_collection(
        conn,
        name.to_owned(),
        Some(parent.to_owned()),
        CollectionType::Group,
    )
    .await
    .expect("create group");

    add_item_to_collection(
        conn,
        parent,
        CollectionItemType::TagReference,
        &group.id,
        true,
    )
    .await
    .expect("link group into parent");

    if locked {
        set_collection_lock(conn, &group.id, true)
            .await
            .expect("lock group");
    }
    group.id
}

/// Positions of each group's first song inside the resolved queue.
fn group_start_positions(resolved: &[String], groups: &[Vec<String>]) -> Vec<usize> {
    groups
        .iter()
        .map(|ids| {
            resolved
                .iter()
                .position(|id| Some(id) == ids.first())
                .expect("group's first song should be present")
        })
        .collect()
}

/// Asserts every group's songs appear contiguously and in their original order.
fn assert_groups_contiguous(resolved: &[String], groups: &[Vec<String>]) {
    for ids in groups {
        let positions: Vec<usize> = resolved
            .iter()
            .enumerate()
            .filter(|(_, id)| ids.contains(id))
            .map(|(i, _)| i)
            .collect();

        assert_eq!(
            positions.len(),
            ids.len(),
            "all songs of a locked group must survive the shuffle"
        );
        for w in positions.windows(2) {
            assert_eq!(
                w[1],
                w[0] + 1,
                "locked group songs must stay contiguous: {resolved:?}"
            );
        }
        let present: Vec<&String> = positions.iter().map(|&p| &resolved[p]).collect();
        assert_eq!(
            present,
            ids.iter().collect::<Vec<_>>(),
            "locked group must keep its original song order: {resolved:?}"
        );
    }
}

fn assert_renumbered(items: &[CollectionItem]) {
    for (i, item) in items.iter().enumerate() {
        assert_eq!(item.order, i as i32, "orders must be renumbered 0..n-1");
    }
}

// ---------------------------------------------------------------------------
// Property 21: Locked Collection Shuffle Integrity
// **Validates: Requirements 7.4, 7.8, 12.2, 12.5**
// ---------------------------------------------------------------------------

#[test]
fn locked_group_stays_contiguous_and_in_original_order_after_shuffle() {
    let rt = Runtime::new().unwrap();
    rt.block_on(async {
        let conn = test_db().await;
        let queue = create_collection(&conn, "Queue".into(), None, CollectionType::Queue)
            .await
            .unwrap();

        // One locked group holding 5 songs, in a known order.
        let locked_ids: Vec<String> = (0..5).map(|i| format!("locked_{i}")).collect();
        for id in &locked_ids {
            insert_dummy_song_unit(&conn, id).await;
        }
        let group_id = make_group(&conn, &queue.id, "Locked", true).await;
        for id in &locked_ids {
            add_song(&conn, &group_id, id).await;
        }

        // Several loose songs interleaved around it.
        let loose_ids: Vec<String> = (0..7).map(|i| format!("loose_{i}")).collect();
        for id in &loose_ids {
            insert_dummy_song_unit(&conn, id).await;
            add_song(&conn, &queue.id, id).await;
        }

        shuffle_collection(&conn, &queue.id, None).await.unwrap();

        let resolved = resolve_content(&conn, &queue.id, 10).await.unwrap();
        assert_eq!(resolved.len(), locked_ids.len() + loose_ids.len());

        let mut sorted = locked_ids.clone();
        sorted.sort();
        let mut got: Vec<String> = resolved
            .iter()
            .filter(|id| sorted.contains(id))
            .cloned()
            .collect();
        got.sort();
        assert_eq!(got, sorted, "all locked songs must be present");

        assert_groups_contiguous(&resolved, std::slice::from_ref(&locked_ids));
    });
}

// ---------------------------------------------------------------------------
// Property 22: Unlocked Song Unit Shuffle
// **Validates: Requirements 7.5, 12.3**
// ---------------------------------------------------------------------------

#[test]
fn unlocked_shuffle_preserves_the_set_and_renumbers_orders() {
    let rt = Runtime::new().unwrap();
    rt.block_on(async {
        let conn = test_db().await;
        let queue = create_collection(&conn, "Queue".into(), None, CollectionType::Queue)
            .await
            .unwrap();

        let ids: Vec<String> = (0..12).map(|i| format!("song_{i}")).collect();
        for id in &ids {
            insert_dummy_song_unit(&conn, id).await;
            add_song(&conn, &queue.id, id).await;
        }

        shuffle_collection(&conn, &queue.id, None).await.unwrap();

        let resolved = resolve_content(&conn, &queue.id, 10).await.unwrap();

        // Set is preserved exactly — nothing lost, nothing duplicated.
        let mut before = ids.clone();
        before.sort();
        let mut after = resolved.clone();
        after.sort();
        assert_eq!(before, after, "shuffle must preserve the song set");

        // Orders are renumbered so the UI reads a gap-free sequence.
        assert_renumbered(&get_collection_items(&conn, &queue.id).await.unwrap());
    });
}

/// The RNG is seeded per call, so a given arrangement always shuffles to the
/// same result. Host-authority playback depends on that: every guest must
/// derive the same order as the host from the same broadcast state.
#[test]
fn shuffle_is_deterministic_for_the_same_arrangement() {
    let rt = Runtime::new().unwrap();
    rt.block_on(async {
        let conn = test_db().await;
        let queue = create_collection(&conn, "Queue".into(), None, CollectionType::Queue)
            .await
            .unwrap();
        for i in 0..12 {
            let id = format!("song_{i}");
            insert_dummy_song_unit(&conn, &id).await;
            add_song(&conn, &queue.id, &id).await;
        }

        shuffle_collection(&conn, &queue.id, None).await.unwrap();
        let first = resolve_content(&conn, &queue.id, 10).await.unwrap();

        // Rebuild the identical arrangement in a second database and shuffle once.
        let conn2 = test_db().await;
        let queue2 = create_collection(&conn2, "Queue".into(), None, CollectionType::Queue)
            .await
            .unwrap();
        for i in 0..12 {
            let id = format!("song_{i}");
            insert_dummy_song_unit(&conn2, &id).await;
            add_song(&conn2, &queue2.id, &id).await;
        }
        shuffle_collection(&conn2, &queue2.id, None).await.unwrap();
        let second = resolve_content(&conn2, &queue2.id, 10).await.unwrap();

        assert_eq!(first, second, "identical inputs must shuffle identically");
    });
}

#[test]
fn shuffle_puts_the_current_song_first() {
    let rt = Runtime::new().unwrap();
    rt.block_on(async {
        let conn = test_db().await;
        let queue = create_collection(&conn, "Queue".into(), None, CollectionType::Queue)
            .await
            .unwrap();
        for i in 0..10 {
            let id = format!("song_{i}");
            insert_dummy_song_unit(&conn, &id).await;
            add_song(&conn, &queue.id, &id).await;
        }

        shuffle_collection(&conn, &queue.id, Some("song_7"))
            .await
            .unwrap();
        let resolved = resolve_content(&conn, &queue.id, 10).await.unwrap();
        assert_eq!(resolved.first().map(String::as_str), Some("song_7"));
        assert_eq!(resolved.len(), 10, "moving to front must not drop a song");
    });
}

// ---------------------------------------------------------------------------
// Property 26: Locked Group Position Randomization
// **Validates: Requirements 12.4**
// ---------------------------------------------------------------------------

#[test]
fn locked_groups_are_repositioned_as_units_during_shuffle() {
    let rt = Runtime::new().unwrap();
    rt.block_on(async {
        let conn = test_db().await;
        let queue = create_collection(&conn, "Queue".into(), None, CollectionType::Queue)
            .await
            .unwrap();

        let mut groups: Vec<Vec<String>> = Vec::new();
        for g in 0..3 {
            let mut ids = Vec::new();
            for s in 0..3 {
                let id = format!("g{g}_s{s}");
                insert_dummy_song_unit(&conn, &id).await;
                ids.push(id);
            }
            let group_id = make_group(&conn, &queue.id, &format!("Group{g}"), true).await;
            for id in &ids {
                add_song(&conn, &group_id, id).await;
            }
            groups.push(ids);
        }
        for i in 0..6 {
            let id = format!("loose_{i}");
            insert_dummy_song_unit(&conn, &id).await;
            add_song(&conn, &queue.id, &id).await;
        }

        let initial = resolve_content(&conn, &queue.id, 10).await.unwrap();
        let initial_starts = group_start_positions(&initial, &groups);

        let mut moved = false;
        for _ in 0..15 {
            shuffle_collection(&conn, &queue.id, None).await.unwrap();
            let resolved = resolve_content(&conn, &queue.id, 10).await.unwrap();

            // Every shuffle must keep each group intact.
            assert_groups_contiguous(&resolved, &groups);

            if group_start_positions(&resolved, &groups) != initial_starts {
                moved = true;
                break;
            }
        }
        assert!(
            moved,
            "locked groups should be repositioned as units across shuffles"
        );
    });
}

// ---------------------------------------------------------------------------
// Property 27: Shuffle Preserves Lock State
// **Validates: Requirements 12.6**
// ---------------------------------------------------------------------------

#[test]
fn shuffle_preserves_lock_state_of_every_group() {
    let rt = Runtime::new().unwrap();
    rt.block_on(async {
        let conn = test_db().await;
        let queue = create_collection(&conn, "Queue".into(), None, CollectionType::Queue)
            .await
            .unwrap();

        let mut locked_groups = Vec::new();
        for g in 0..2 {
            let id = format!("l{g}_s");
            insert_dummy_song_unit(&conn, &id).await;
            let group_id = make_group(&conn, &queue.id, &format!("Locked{g}"), true).await;
            add_song(&conn, &group_id, &id).await;
            locked_groups.push(group_id);
        }

        let mut unlocked_groups = Vec::new();
        for g in 0..2 {
            let id = format!("u{g}_s");
            insert_dummy_song_unit(&conn, &id).await;
            let group_id = make_group(&conn, &queue.id, &format!("Unlocked{g}"), false).await;
            add_song(&conn, &group_id, &id).await;
            unlocked_groups.push(group_id);
        }

        shuffle_collection(&conn, &queue.id, None).await.unwrap();

        for id in &locked_groups {
            assert!(
                get_collection(&conn, id).await.unwrap().unwrap().is_locked,
                "locked group {id} must stay locked"
            );
        }
        for id in &unlocked_groups {
            assert!(
                !get_collection(&conn, id).await.unwrap().unwrap().is_locked,
                "unlocked group {id} must stay unlocked"
            );
        }
    });
}

// ---------------------------------------------------------------------------
// Deep copy: ghost song units must not be copied through
// ---------------------------------------------------------------------------

#[test]
fn deep_copy_skips_song_units_missing_from_the_library() {
    let rt = Runtime::new().unwrap();
    rt.block_on(async {
        let conn = test_db().await;
        let source = create_collection(&conn, "Mixed".into(), None, CollectionType::Playlist)
            .await
            .unwrap();
        let target = create_collection(&conn, "Target".into(), None, CollectionType::Playlist)
            .await
            .unwrap();

        // Two real songs and one that was deleted from the library.
        for id in ["real_1", "real_2"] {
            insert_dummy_song_unit(&conn, id).await;
            add_song(&conn, &source.id, id).await;
        }
        add_song(&conn, &source.id, "ghost_song").await;

        let copied = deep_copy_collection(&conn, &source.id, &target.id, 10)
            .await
            .unwrap();

        assert_eq!(copied, 2, "only the two songs in the library count");
        let items = get_collection_items(&conn, &target.id).await.unwrap();
        assert_eq!(items.len(), 2, "ghost song must not be copied through");
        let target_ids: Vec<&str> = items.iter().map(|i| i.target_id.as_str()).collect();
        assert_eq!(target_ids, vec!["real_1", "real_2"]);
        assert!(!target_ids.contains(&"ghost_song"));
    });
}

// ---------------------------------------------------------------------------
// Deep copy: a copied group must be linked into the target
// ---------------------------------------------------------------------------

#[test]
fn deep_copy_links_the_copied_group_into_the_target() {
    let rt = Runtime::new().unwrap();
    rt.block_on(async {
        let conn = test_db().await;
        let source = create_collection(&conn, "Source".into(), None, CollectionType::Playlist)
            .await
            .unwrap();
        let target = create_collection(&conn, "Target".into(), None, CollectionType::Playlist)
            .await
            .unwrap();

        insert_dummy_song_unit(&conn, "solo").await;
        add_song(&conn, &source.id, "solo").await;

        insert_dummy_song_unit(&conn, "inner").await;
        let source_group = make_group(&conn, &source.id, "Nested", true).await;
        add_song(&conn, &source_group, "inner").await;

        let copied = deep_copy_collection(&conn, &source.id, &target.id, 10)
            .await
            .unwrap();
        assert_eq!(copied, 2, "solo + the song inside the group");

        // The target must contain a reference to a *new* group, not the source's.
        let items = get_collection_items(&conn, &target.id).await.unwrap();
        let refs: Vec<&CollectionItem> = items
            .iter()
            .filter(|i| i.item_type == CollectionItemType::TagReference)
            .collect();
        assert_eq!(
            refs.len(),
            1,
            "the copied group must be linked into the target by a TagReference"
        );
        let copied_group_id = &refs[0].target_id;
        assert_ne!(
            *copied_group_id, source_group,
            "deep copy must not alias the source group"
        );

        // And it must actually resolve — an orphaned group would be invisible.
        let resolved = resolve_content(&conn, &target.id, 10).await.unwrap();
        assert_eq!(
            resolved,
            vec!["solo".to_owned(), "inner".to_owned()],
            "resolution must reach both the top-level song and the group's song"
        );
    });
}

// ---------------------------------------------------------------------------
// Dedup
// ---------------------------------------------------------------------------

#[test]
fn deduplicate_keeps_the_first_occurrence_and_renumbers() {
    let rt = Runtime::new().unwrap();
    rt.block_on(async {
        let conn = test_db().await;
        let queue = create_collection(&conn, "Queue".into(), None, CollectionType::Playlist)
            .await
            .unwrap();

        for id in ["a", "b", "c"] {
            insert_dummy_song_unit(&conn, id).await;
        }
        add_song(&conn, &queue.id, "a").await;
        add_song(&conn, &queue.id, "b").await;
        add_song(&conn, &queue.id, "a").await; // duplicate
        add_song(&conn, &queue.id, "c").await;
        add_song(&conn, &queue.id, "b").await; // duplicate

        let removed = deduplicate_collection(&conn, &queue.id).await.unwrap();
        assert_eq!(removed, 2);

        let items = get_collection_items(&conn, &queue.id).await.unwrap();
        let target_ids: Vec<&str> = items.iter().map(|i| i.target_id.as_str()).collect();
        assert_eq!(
            target_ids,
            vec!["a", "b", "c"],
            "first occurrence wins, order preserved"
        );
        assert_renumbered(&items);

        // Idempotent.
        assert_eq!(deduplicate_collection(&conn, &queue.id).await.unwrap(), 0);
    });
}

#[test]
fn deduplicate_never_removes_group_references() {
    let rt = Runtime::new().unwrap();
    rt.block_on(async {
        let conn = test_db().await;
        let queue = create_collection(&conn, "Queue".into(), None, CollectionType::Playlist)
            .await
            .unwrap();

        insert_dummy_song_unit(&conn, "s").await;
        add_song(&conn, &queue.id, "s").await;
        add_song(&conn, &queue.id, "s").await;

        // Two references to the same group are both legitimate (a group may
        // appear more than once), so dedup must leave them alone.
        let g1 = make_group(&conn, &queue.id, "G", false).await;
        add_item_to_collection(
            &conn,
            &queue.id,
            CollectionItemType::TagReference,
            &g1,
            true,
        )
        .await
        .unwrap();

        let removed = deduplicate_collection(&conn, &queue.id).await.unwrap();
        assert_eq!(removed, 1, "only the duplicate song unit is removed");

        let items = get_collection_items(&conn, &queue.id).await.unwrap();
        assert_eq!(items.len(), 3);
        assert_eq!(
            items
                .iter()
                .filter(|i| i.item_type == CollectionItemType::TagReference)
                .count(),
            2,
            "both group references must survive — only song units dedupe"
        );
    });
}
