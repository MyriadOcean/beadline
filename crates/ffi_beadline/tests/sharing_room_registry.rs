//! Room-registry persistence and legacy `room.json` migration.
//!
//! This test lives in its own test binary (own process) on purpose:
//! `ROOM_PERSIST_DIR` and `ROOM_REGISTRY` are process-wide `OnceLock`s in
//! `sharing_api`. In a shared test process the first `set_room_persist_dir`
//! call wins and later calls are silently ignored, so a sibling test that
//! runs first points this test's `room_paths()` at the wrong directory and
//! the legacy migration never happens. One process, one owner: no race.

use beadline_sharing::room::{DisplayMode, LyricsMode, Room, RoomSettings};
use ffi_beadline::api::sharing_api::{
    get_room, init_room, set_room_persist_dir, update_room_name, update_room_settings,
};

#[test]
fn room_registry_persists_across_restart_and_migrates_legacy() {
    // Isolate this test's persistence to a unique temp directory.
    let dir =
        std::env::temp_dir().join(format!("beadline_room_persist_test_{}", std::process::id()));
    let rooms_path = dir.join("rooms.json");
    let legacy_path = dir.join("room.json");
    let _ = std::fs::create_dir_all(&dir);
    if rooms_path.exists() {
        let _ = std::fs::remove_file(&rooms_path);
    }
    if legacy_path.exists() {
        let _ = std::fs::remove_file(&legacy_path);
    }

    // Upgrade path: a legacy single-room `room.json` from a previous
    // version is migrated into the registry on first init.
    let legacy = Room {
        id: "room-a".into(),
        name: "Legacy Room".into(),
        is_shared: true,
        settings: RoomSettings {
            lyrics_mode: LyricsMode::Screen,
            ..Default::default()
        },
        port: Some(18520),
    };
    std::fs::write(&legacy_path, serde_json::to_string(&legacy).unwrap()).unwrap();
    set_room_persist_dir(dir.to_string_lossy().into_owned());

    // "Session" one: migration restores the legacy room; a rename and a
    // settings change are applied afterwards.
    init_room("room-a".into(), "Ignored".into());
    let restored = get_room();
    assert_eq!(restored.id, "room-a");
    assert_eq!(restored.name, "Legacy Room", "legacy name preserved");
    assert_eq!(
        restored.settings.lyrics_mode,
        LyricsMode::Screen,
        "legacy settings preserved"
    );
    assert!(!restored.is_shared, "sharing state resets every session");
    assert!(restored.port.is_none(), "port resets every session");
    assert!(rooms_path.exists(), "registry persisted after migration");
    assert!(!legacy_path.exists(), "legacy file removed once migrated");
    update_room_name("Karaoke Night".into());
    update_room_settings(RoomSettings {
        lyrics_mode: LyricsMode::Screen,
        display_mode: DisplayMode::ImageOnly,
        audio_mode: "accompaniment".into(),
        ..Default::default()
    });

    // "Session" two: restart-equivalent — the SAME room id is
    // reactivated; its user-chosen name and settings must survive.
    init_room("room-a".into(), "Session A again".into());
    let restored = get_room();
    assert_eq!(restored.id, "room-a", "stable id survives restarts");
    assert_eq!(restored.name, "Karaoke Night", "rename survives restarts");
    assert!(!restored.is_shared, "sharing state resets every session");
    assert!(restored.port.is_none(), "port resets every session");
    assert_eq!(
        restored.settings.lyrics_mode,
        LyricsMode::Screen,
        "lyrics mode must persist across restart"
    );
    assert_eq!(
        restored.settings.display_mode,
        DisplayMode::ImageOnly,
        "display mode must persist across restart"
    );
    assert_eq!(
        restored.settings.audio_mode, "accompaniment",
        "audio mode must persist across restart"
    );

    // The store supports multiple rooms: another id is a separate room,
    // and the first room keeps its data when reactivated.
    init_room("room-b".into(), "Session B".into());
    assert_eq!(get_room().id, "room-b");
    init_room("room-a".into(), "ignored".into());
    assert_eq!(get_room().name, "Karaoke Night");
    let _ = std::fs::remove_file(&rooms_path);
    let _ = std::fs::remove_dir_all(&dir);
}
