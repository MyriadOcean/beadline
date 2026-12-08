use std::collections::HashSet;
use std::sync::Arc;
use std::sync::OnceLock;

use beadline_core::model::song_unit::SongUnit;
use beadline_core::model::source::SourceOrigin;
use beadline_sharing::access_code::AccessCodeHash;
use beadline_sharing::protocol::{
    ProviderCatalogChunk, QueueChange, QueueChangeAction, SharingMessage,
};
use beadline_sharing::server::http_server::{self, HttpState};
use beadline_sharing::server::provider_server::{self, ProviderState};
use beadline_tags::evaluator::SongUnitView;
use beadline_tags::model::collection::{CollectionItem, CollectionItemType};
use beadline_tags::model::tag::{Tag, TagType};
use tokio::sync::broadcast;

use super::database_api::lock_db;

// Re-export types so FRB-generated code can reference them
pub use beadline_sharing::queue_manager::{SharedQueueEntry, SharedQueueState};
pub use beadline_sharing::room::{
    ActiveRoomState, DisplayMode, GuestContentPolicy, LyricsMode, ParticipantPermissions,
    PlaybackDeviceRouting, PlaybackRoutingMode, Room, RoomParticipant, RoomRole, RoomSettings,
};
pub use beadline_sharing::room_content::{
    HostContent, ProviderPayload, RoomContent, RoomPlaylist, RoomPlaylistItem, RoomTag,
};

use crate::frb_generated::StreamSink;

// ---------------------------------------------------------------------------
// FRB mirrors for queue manager types
// ---------------------------------------------------------------------------

#[flutter_rust_bridge::frb(mirror(SharedQueueEntry))]
#[frb(unignore)]
pub struct _SharedQueueEntry {
    pub id: String,
    pub song_unit_id: String,
    pub added_by_user_id: String,
    pub added_by_device_name: String,
    pub added_at: String,
    pub order: i32,
    pub origin_server_url: Option<String>,
}

#[flutter_rust_bridge::frb(mirror(SharedQueueState))]
#[frb(unignore)]
pub struct _SharedQueueState {
    pub entries: Vec<SharedQueueEntry>,
    pub last_timestamp: String,
}

// ---------------------------------------------------------------------------
// FRB mirrors for room types
// ---------------------------------------------------------------------------

#[flutter_rust_bridge::frb(mirror(RoomRole))]
#[frb(unignore)]
pub enum _RoomRole {
    Host,
    Participant,
}

#[flutter_rust_bridge::frb(mirror(LyricsMode))]
#[frb(unignore)]
pub enum _LyricsMode {
    Off,
    Screen,
    Floating,
    Rolling,
}

#[flutter_rust_bridge::frb(mirror(DisplayMode))]
#[frb(unignore)]
pub enum _DisplayMode {
    Enabled,
    ImageOnly,
    Hidden,
    Disabled,
}

#[flutter_rust_bridge::frb(mirror(PlaybackRoutingMode))]
#[frb(unignore)]
pub enum _PlaybackRoutingMode {
    HostOnly,
    All,
    Custom,
}

#[flutter_rust_bridge::frb(mirror(GuestContentPolicy))]
#[frb(unignore)]
pub enum _GuestContentPolicy {
    Disabled,
    Enabled,
    Custom,
}

#[flutter_rust_bridge::frb(mirror(ParticipantPermissions))]
#[frb(unignore)]
pub struct _ParticipantPermissions {
    pub can_add_to_queue: bool,
    pub can_view_library: bool,
    pub can_view_playlists: bool,
    pub can_control_playback: bool,
    pub can_skip: bool,
    pub can_seek: bool,
    pub can_remove_from_queue: bool,
    pub can_rearrange_queue: bool,
    pub can_shuffle_queue: bool,
    pub can_use_remove_after_play: bool,
    pub can_provide_library: bool,
}

#[flutter_rust_bridge::frb(mirror(PlaybackDeviceRouting))]
#[frb(unignore)]
pub struct _PlaybackDeviceRouting {
    pub mode: PlaybackRoutingMode,
    pub custom_device_ids: Vec<String>,
}

#[flutter_rust_bridge::frb(mirror(RoomSettings))]
#[frb(unignore)]
pub struct _RoomSettings {
    pub lyrics_mode: LyricsMode,
    pub display_mode: DisplayMode,
    pub enable_lyrics_progress: bool,
    pub playback_device_routing: PlaybackDeviceRouting,
    pub default_participant_permissions: ParticipantPermissions,
    pub active_queue_id: Option<String>,
    pub countdown_dot_size: f64,
    pub countdown_threshold: i32,
    pub countdown_display_seconds: i32,
    pub next_lyric_preview_threshold: i32,
    pub lyric_fade_delay: i32,
    pub skip_intro: bool,
    pub skip_bridge: bool,
    pub skip_outro: bool,
    pub break_keep_beginning: i32,
    pub break_keep_end: i32,
    pub audio_mode: String,
    pub playback_mode: String,
    pub source_selection: std::collections::HashMap<String, String>,
    pub volume: f64,
    pub muted: bool,
    /// Lyric-layer typeface. Must match the face the cast renderer is handed,
    /// or the phone and the picture split onto different fonts — requirement 1
    /// (identical display) fails on the typeface alone.
    pub lyric_font_family: String,
    pub guest_content_policy: GuestContentPolicy,
}

#[flutter_rust_bridge::frb(mirror(RoomParticipant))]
#[frb(unignore)]
pub struct _RoomParticipant {
    pub device_id: String,
    pub device_name: String,
    pub role: RoomRole,
    pub permissions: ParticipantPermissions,
}

#[flutter_rust_bridge::frb(mirror(Room))]
#[frb(unignore)]
pub struct _Room {
    pub id: String,
    pub name: String,
    pub is_shared: bool,
    pub settings: RoomSettings,
    pub port: Option<u16>,
}

#[flutter_rust_bridge::frb(mirror(ActiveRoomState))]
#[frb(unignore)]
pub struct _ActiveRoomState {
    pub room: Room,
    pub role: RoomRole,
    pub remote_host_name: Option<String>,
    pub remote_server_url: Option<String>,
    pub participants: Vec<RoomParticipant>,
    pub connection_state: String,
}

// ---------------------------------------------------------------------------
// Auto-generated types (FRB will generate Dart bindings for these)
// ---------------------------------------------------------------------------

/// A discovered Beadline server on the local network.
#[derive(Debug, Clone)]
pub struct DiscoveredServerInfo {
    pub device_name: String,
    pub host: String,
    pub port: u16,
}

impl DiscoveredServerInfo {
    pub fn beadline_url(&self) -> String {
        format!("beadline://{}:{}", self.host, self.port)
    }
}

/// Result of a connection approval prompt.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ApprovalResult {
    Deny,
    AllowOnce,
    AlwaysAllow,
}

// ---------------------------------------------------------------------------
// Global server handle — same pattern as database_api.rs
// ---------------------------------------------------------------------------

static SERVER_STATE: OnceLock<Mutex<Option<Arc<HttpState>>>> = OnceLock::new();

/// Join handles of the server's spawned tasks (accept loop + heartbeat).
/// `stop_sharing_server` aborts them; the next `start_sharing_server` awaits
/// them so the port is released before binding again.
static SERVER_TASKS: OnceLock<Mutex<Vec<tokio::task::JoinHandle<()>>>> = OnceLock::new();

/// The currently running server's state, if any. The Arc clone keeps the
/// state alive for the duration of the call; the slot itself is replaced on
/// restart.
fn server_state() -> Option<Arc<HttpState>> {
    SERVER_STATE
        .get()
        .and_then(|slot| slot.lock().ok())
        .and_then(|guard| guard.clone())
}

// ---------------------------------------------------------------------------
// Server API
// ---------------------------------------------------------------------------

/// Start the combined HTTP + WebSocket sharing server.
///
/// Returns the beadline:// URL for guests to connect to.
pub async fn start_sharing_server(
    port: u16,
    device_name: String,
    thumbnail_dir: Option<String>,
) -> Result<String, String> {
    // A rapid stop→start used to fail with "address already in use": the
    // previous accept task was never cancelled, so the old listener kept the
    // port bound. Await the previous server tasks (aborted by stop) so their
    // listeners are dropped before we bind again.
    if let Some(slot) = SERVER_TASKS.get() {
        let old = std::mem::take(&mut *slot.lock().unwrap());
        for handle in old {
            let _ = handle.await;
        }
    }

    // Guest settings changes are applied by the host Dart layer, which then
    // broadcasts the resulting `room_settings` exactly once. Only the
    // server-side room store is updated here — broadcasting from both layers
    // sent every settings change (and every volume-slider tick) across the
    // wire twice.
    let settings_handler = Some(Arc::new(|settings_json: String| {
        update_room_settings_json(settings_json);
    }) as Arc<dyn Fn(String) + Send + Sync>);

    let (state, addr, serve_task) =
        http_server::start_server(port, device_name, thumbnail_dir, settings_handler)
            .await
            .map_err(|e| e.to_string())?;

    // Restore persisted room security state into the live server.
    *state.access_code_hash.write().await = load_persisted_access_code();
    *state.default_permissions.write().await = get_room().settings.default_participant_permissions;
    *state.guest_content_policy.write().await = get_room().settings.guest_content_policy;

    let slot = SERVER_STATE.get_or_init(|| Mutex::new(None));
    *slot.lock().unwrap() = Some(state.clone());
    // A fresh server has no host content; the next refresh must publish even
    // if the local snapshot hash is unchanged.
    if let Ok(mut last) = last_host_content_slot().lock() {
        *last = None;
    }

    // Heartbeat + stale-session janitor (prunes guests that stop acking).
    let heartbeat = tokio::spawn(beadline_sharing::server::heartbeat::run_heartbeat(
        state.clone(),
    ));
    SERVER_TASKS
        .get_or_init(|| Mutex::new(Vec::new()))
        .lock()
        .unwrap()
        .extend([serve_task, heartbeat]);

    Ok(format!("beadline://{}:{}", addr.ip(), addr.port()))
}

/// Stop the sharing server: abort the accept loop and the heartbeat janitor
/// so the port is released. The next [start_sharing_server] awaits the
/// aborted tasks before binding again — this is what makes rapid
/// stop→start cycles safe.
pub fn stop_sharing_server() -> Result<(), String> {
    if let Some(slot) = SERVER_TASKS.get() {
        for handle in slot.lock().unwrap().iter() {
            handle.abort();
        }
    }
    Ok(())
}

/// Get the beadline:// URL of the running server.
pub fn get_server_url() -> Option<String> {
    server_state().map(|s| {
        // The URL is constructed at startup; we store it in state
        // For now, return the bound address
        format!("beadline://127.0.0.1:{}", s.port)
    })
}

/// Broadcast a JSON message to all connected clients.
pub async fn broadcast_to_clients(message_json: String) -> Result<(), String> {
    let state = server_state().ok_or("Server not running")?;
    http_server::broadcast_to_all(&state, &message_json).await;
    Ok(())
}

/// Broadcast a JSON message to all clients except one.
pub async fn broadcast_except_client(
    exclude_token: String,
    message_json: String,
) -> Result<(), String> {
    let state = server_state().ok_or("Server not running")?;
    http_server::broadcast_except(&state, &exclude_token, &message_json).await;
    Ok(())
}

/// Update the queue state JSON: store it as the canonical snapshot **and**
/// broadcast it to all connected guests (event-driven push on mutation).
///
/// `update_queue_json` owns the broadcast: it stores the snapshot, refreshes
/// the parsed queue view, and fans out exactly once. An extra
/// `broadcast_to_all` here used to send every queue payload twice to every
/// guest (the frequent path: one guest add = full queue to all guests ×2).
pub async fn update_server_queue_json(queue_json: String) -> Result<(), String> {
    tracing::info!("[FFI] update_server_queue_json: {} bytes", queue_json.len());
    let state = server_state().ok_or("Server not running")?;
    http_server::update_queue_json(&state, &queue_json).await;
    Ok(())
}

/// Update the playback state JSON: store it as the canonical snapshot **and**
/// broadcast it to all connected guests (event-driven push on playback
/// events + the 10s truth tick).
pub async fn update_server_playback_json(playback_json: String) -> Result<(), String> {
    tracing::info!(
        "[FFI] update_server_playback_json: {} bytes",
        playback_json.len()
    );
    let state = server_state().ok_or("Server not running")?;
    *state.playback_json.write().await = Some(playback_json.clone());
    http_server::broadcast_to_all(&state, &playback_json).await;
    Ok(())
}

// ---------------------------------------------------------------------------
// Room content
// ---------------------------------------------------------------------------

fn local_content_slot() -> &'static Mutex<Option<RoomContent>> {
    static SLOT: OnceLock<Mutex<Option<RoomContent>>> = OnceLock::new();
    SLOT.get_or_init(|| Mutex::new(None))
}

fn last_host_content_slot() -> &'static Mutex<Option<String>> {
    static SLOT: OnceLock<Mutex<Option<String>>> = OnceLock::new();
    SLOT.get_or_init(|| Mutex::new(None))
}

fn tag_type_name(tag_type: &TagType) -> &'static str {
    match tag_type {
        TagType::BuiltIn => "builtIn",
        TagType::User => "user",
        TagType::Automatic => "automatic",
    }
}

fn room_tag(tag: &Tag) -> RoomTag {
    RoomTag {
        id: tag.id.clone(),
        key: tag.key.clone(),
        name: tag.name.clone(),
        parent_id: tag.parent_id.clone(),
        alias_names: tag.alias_names.clone(),
        include_children: tag.include_children,
        tag_type: tag_type_name(&tag.tag_type).to_string(),
    }
}

fn push_playlist_items(
    items: &[CollectionItem],
    by_id: &std::collections::HashMap<&str, &Tag>,
    out: &mut Vec<RoomPlaylistItem>,
    order: &mut i32,
    visited: &mut std::collections::HashSet<String>,
) {
    for item in items {
        match item.item_type {
            CollectionItemType::SongUnit => {
                out.push(RoomPlaylistItem {
                    song_unit_id: item.target_id.clone(),
                    order: *order,
                });
                *order += 1;
            }
            CollectionItemType::TagReference => {
                if !visited.insert(item.target_id.clone()) {
                    continue;
                }
                if let Some(tag) = by_id.get(item.target_id.as_str()) {
                    if let Some(meta) = &tag.metadata {
                        push_playlist_items(&meta.items, by_id, out, order, visited);
                    }
                }
            }
        }
    }
}

/// Flatten a queue's items into wire entries while preserving the playlist
/// item id. That id is the stable identity the host, the server's canonical
/// queue, and every guest use for removal/reorder. Regenerating it on each
/// snapshot (the old `Uuid::new_v4()` per entry) made guest removals address
/// entries the server no longer had and forced the host to fall back to
/// song-id matching, which removes the wrong occurrence of a duplicate.
fn push_queue_entries(
    items: &[CollectionItem],
    by_id: &std::collections::HashMap<&str, &Tag>,
    out: &mut Vec<(String, String, i32)>,
    order: &mut i32,
    visited: &mut std::collections::HashSet<String>,
) {
    for item in items {
        match item.item_type {
            CollectionItemType::SongUnit => {
                out.push((item.id.clone(), item.target_id.clone(), *order));
                *order += 1;
            }
            CollectionItemType::TagReference => {
                if !visited.insert(item.target_id.clone()) {
                    continue;
                }
                if let Some(tag) = by_id.get(item.target_id.as_str()) {
                    if let Some(meta) = &tag.metadata {
                        push_queue_entries(&meta.items, by_id, out, order, visited);
                    }
                }
            }
        }
    }
}

fn build_playlists(tags: &[Tag]) -> Vec<RoomPlaylist> {
    let by_id: std::collections::HashMap<&str, &Tag> =
        tags.iter().map(|t| (t.id.as_str(), t)).collect();
    let mut playlists = Vec::new();
    for tag in tags {
        let Some(meta) = &tag.metadata else {
            continue;
        };
        if tag.is_group || meta.is_queue {
            continue;
        }
        let mut items = Vec::new();
        let mut order = 0;
        let mut visited = std::collections::HashSet::from([tag.id.clone()]);
        push_playlist_items(&meta.items, &by_id, &mut items, &mut order, &mut visited);
        playlists.push(RoomPlaylist {
            id: tag.id.clone(),
            name: tag.name.clone(),
            is_queue: false,
            is_locked: tag.is_locked,
            items,
            provider_id: None,
            provider_name: None,
        });
    }
    playlists
}

/// Convert a core SongUnit to the wire shape Dart already parses (camelCase
/// top-level keys; nested models are already camelCase).
fn song_unit_wire(song: &beadline_core::model::song_unit::SongUnit) -> serde_json::Value {
    let mut value = serde_json::to_value(song).unwrap_or(serde_json::Value::Null);
    rename_song_unit_keys(&mut value);
    value
}

/// The core `SongUnit` serde uses snake_case for its top-level fields while the
/// Dart model (and the previous Dart-produced catalog) uses camelCase. Nested
/// models are already camelCase.
fn rename_song_unit_keys(value: &mut serde_json::Value) {
    if let Some(obj) = value.as_object_mut() {
        for (from, to) in [
            ("tag_ids", "tagIds"),
            ("library_location_id", "libraryLocationId"),
            ("is_temporary", "isTemporary"),
            ("discovered_at", "discoveredAt"),
            ("original_file_path", "originalFilePath"),
        ] {
            if let Some(field) = obj.remove(from) {
                obj.insert(to.to_string(), field);
            }
        }
    }
}

async fn build_host_content(share_temporary: bool) -> Result<HostContent, String> {
    let guard = lock_db().await?;
    let conn = guard.as_ref().ok_or("database not initialized")?;
    let songs = beadline_core::repository::get_all_song_units(conn)
        .await
        .map_err(|e| e.to_string())?;
    let tags = beadline_tags::repository::get_all_tags(conn)
        .await
        .map_err(|e| e.to_string())?;
    Ok(HostContent {
        songs: songs
            .iter()
            .filter(|song| share_temporary || !song.is_temporary)
            .map(song_unit_wire)
            .collect(),
        playlists: build_playlists(&tags),
        tags: tags
            .iter()
            .filter(|tag| !matches!(tag.tag_type, TagType::BuiltIn))
            .map(room_tag)
            .collect(),
    })
}

async fn publish_local_content(host: HostContent) {
    let revision = local_content_slot()
        .lock()
        .ok()
        .and_then(|guard| guard.as_ref().map(|content| content.revision))
        .unwrap_or(0)
        .wrapping_add(1);
    let content = RoomContent {
        revision,
        songs: host.songs,
        playlists: host.playlists,
        tags: host.tags,
        providers: Vec::new(),
    };
    if let Ok(mut guard) = local_content_slot().lock() {
        *guard = Some(content);
    }
    beadline_sharing::room_content::publish_revision(revision);
}

/// Rebuild the host's shareable content from the local DB and publish the
/// effective room content (hosting) or a local snapshot (not hosting).
pub async fn refresh_room_content(share_temporary: bool) -> Result<(), String> {
    let host = build_host_content(share_temporary).await?;
    let serialized = serde_json::to_string(&host).map_err(|e| e.to_string())?;
    {
        let mut last = last_host_content_slot()
            .lock()
            .map_err(|_| "host content lock poisoned".to_string())?;
        if last.as_deref() == Some(serialized.as_str()) {
            return Ok(());
        }
        *last = Some(serialized);
    }
    if let Some(state) = server_state() {
        http_server::set_host_content(&state, host).await;
    } else {
        publish_local_content(host).await;
    }
    Ok(())
}

/// Seed content from JSON (tests and external producers).
pub async fn set_host_content_json(host_json: String) -> Result<(), String> {
    let host: HostContent = serde_json::from_str(&host_json).map_err(|e| e.to_string())?;
    if let Some(state) = server_state() {
        http_server::set_host_content(&state, host).await;
    } else {
        publish_local_content(host).await;
    }
    Ok(())
}

/// Current effective room content as JSON.
///
/// `prefer_client` is true when this device is a guest; the Rust client cache
/// then wins over a stale local snapshot from a previous hosting session.
pub async fn get_room_content_json(prefer_client: bool) -> String {
    if let Some(state) = server_state() {
        let content = state.room_content.read().await.clone();
        return serde_json::to_string(&content).unwrap_or_default();
    }
    if prefer_client {
        if let Some(content) = beadline_sharing::room_content::client_content() {
            return serde_json::to_string(&content).unwrap_or_default();
        }
    }
    if let Some(content) = local_content_slot()
        .lock()
        .ok()
        .and_then(|guard| guard.clone())
    {
        return serde_json::to_string(&content).unwrap_or_default();
    }
    if let Some(content) = beadline_sharing::room_content::client_content() {
        return serde_json::to_string(&content).unwrap_or_default();
    }
    String::new()
}

/// Evaluate a room search query against the authoritative content.
///
/// Rust owns both the content and the query evaluator; Dart passes only the
/// query text and the caller's role.
pub async fn search_room_content(
    query_text: String,
    name_auto_search: bool,
    prefer_client: bool,
) -> Result<Vec<String>, String> {
    let content = current_room_content(prefer_client)
        .await
        .ok_or("room content not available")?;
    search_content(&content, &query_text, name_auto_search)
}

fn current_room_content_sync(prefer_client: bool) -> Option<RoomContent> {
    if let Some(content) = local_content_slot()
        .lock()
        .ok()
        .and_then(|guard| guard.clone())
    {
        if !prefer_client {
            return Some(content);
        }
    }
    if let Some(content) = beadline_sharing::room_content::client_content() {
        return Some(content);
    }
    local_content_slot()
        .lock()
        .ok()
        .and_then(|guard| guard.clone())
}

async fn current_room_content(prefer_client: bool) -> Option<RoomContent> {
    if let Some(state) = server_state() {
        return Some(state.room_content.read().await.clone());
    }
    current_room_content_sync(prefer_client)
}

fn tag_type_from_wire(value: &str) -> TagType {
    match value {
        "builtIn" => TagType::BuiltIn,
        "automatic" => TagType::Automatic,
        _ => TagType::User,
    }
}

fn search_content(
    content: &RoomContent,
    query_text: &str,
    name_auto_search: bool,
) -> Result<Vec<String>, String> {
    let expr = beadline_tags::parser::parse_query(query_text, name_auto_search)
        .map_err(|e| e.to_string())?;

    let mut tags: Vec<Tag> = content
        .tags
        .iter()
        .map(|tag| Tag {
            id: tag.id.clone(),
            key: tag.key.clone(),
            name: tag.name.clone(),
            tag_type: tag_type_from_wire(&tag.tag_type),
            parent_id: tag.parent_id.clone(),
            alias_names: tag.alias_names.clone(),
            include_children: tag.include_children,
            is_group: false,
            is_locked: false,
            display_order: 0,
            metadata: None,
        })
        .collect();

    let mut units: Vec<SongUnitView> = Vec::with_capacity(content.songs.len());
    for (index, song) in content.songs.iter().enumerate() {
        let Some(object) = song.as_object() else {
            continue;
        };
        let id = object
            .get("id")
            .and_then(|value| value.as_str())
            .unwrap_or_default()
            .to_string();
        let metadata = object.get("metadata").and_then(|value| value.as_object());
        let title = metadata
            .and_then(|meta| meta.get("title"))
            .and_then(|value| value.as_str())
            .unwrap_or_default();
        let artists = metadata
            .and_then(|meta| meta.get("artists"))
            .and_then(|value| value.as_array())
            .map(|items| {
                items
                    .iter()
                    .filter_map(|item| item.as_str())
                    .collect::<Vec<_>>()
                    .join(", ")
            })
            .unwrap_or_default();
        let album = metadata
            .and_then(|meta| meta.get("album"))
            .and_then(|value| value.as_str())
            .unwrap_or_default();

        let mut tag_ids: Vec<String> = object
            .get("tagIds")
            .and_then(|value| value.as_array())
            .map(|items| {
                items
                    .iter()
                    .filter_map(|item| item.as_str().map(str::to_string))
                    .collect()
            })
            .unwrap_or_default();

        let metadata_fields: [(&str, &str); 3] = [
            ("name", title),
            ("artist", artists.as_str()),
            ("album", album),
        ];
        for (key, value) in metadata_fields {
            if value.is_empty() {
                continue;
            }
            let synthetic_id = format!("__syn_{key}_{index}");
            tags.push(Tag {
                id: synthetic_id.clone(),
                key: Some(key.to_string()),
                name: value.to_string(),
                tag_type: TagType::BuiltIn,
                parent_id: None,
                alias_names: vec![],
                include_children: false,
                is_group: false,
                is_locked: false,
                display_order: 0,
                metadata: None,
            });
            tag_ids.push(synthetic_id);
        }

        units.push(SongUnitView { id, tag_ids });
    }

    Ok(beadline_tags::evaluator::filter_song_units(
        &expr, &units, &tags,
    ))
}

/// Watch room-content revisions (host rebuilds + guest client updates).
pub async fn watch_room_content_revision(sink: StreamSink<u64>) {
    let mut rx = beadline_sharing::room_content::subscribe_revisions();
    tokio::spawn(async move {
        loop {
            match rx.recv().await {
                Ok(revision) => {
                    let _ = sink.add(revision);
                }
                Err(broadcast::error::RecvError::Lagged(_)) => continue,
                Err(broadcast::error::RecvError::Closed) => break,
            }
        }
    });
}

/// Build and publish the host's queue snapshot from the tag DB.
///
/// Dart only triggers this on queue/player events; membership, ordering,
/// timestamps, and the queue list are assembled here.
pub async fn publish_queue_snapshot(active_queue_id: Option<String>) -> Result<(), String> {
    if server_state().is_none() {
        return Ok(());
    }

    // The live tag VM value wins; room settings are the restart fallback.
    let active_queue_id = active_queue_id.or_else(|| get_room().settings.active_queue_id);
    let guard = lock_db().await?;
    let conn = guard.as_ref().ok_or("database not initialized")?;
    let tags = beadline_tags::repository::get_all_tags(conn)
        .await
        .map_err(|e| e.to_string())?;
    let by_id: std::collections::HashMap<&str, &Tag> =
        tags.iter().map(|tag| (tag.id.as_str(), tag)).collect();
    let queue_tags: Vec<&Tag> = tags
        .iter()
        .filter(|tag| tag.metadata.as_ref().map_or(false, |meta| meta.is_queue))
        .collect();

    let active = active_queue_id
        .as_deref()
        .and_then(|id| by_id.get(id).copied())
        .or_else(|| queue_tags.first().copied());

    let now = chrono::Utc::now().to_rfc3339();
    let mut entries = Vec::new();
    let mut remove_after_play = false;
    if let Some(queue) = active {
        if let Some(meta) = &queue.metadata {
            remove_after_play = meta.remove_after_play;
            let mut flattened = Vec::new();
            let mut order = 0;
            let mut visited = HashSet::from([queue.id.clone()]);
            push_queue_entries(
                &meta.items,
                &by_id,
                &mut flattened,
                &mut order,
                &mut visited,
            );
            entries.extend(flattened.into_iter().map(|(id, song_unit_id, order)| {
                serde_json::json!({
                    "id": id,
                    "songUnitId": song_unit_id,
                    "order": order,
                    "addedByUserId": "host",
                    "addedByDeviceName": "Host",
                    "addedAt": now,
                })
            }));
        }
    }

    let queue_list: Vec<serde_json::Value> = queue_tags
        .iter()
        .map(|queue| {
            serde_json::json!({
                "id": queue.id,
                "name": queue.name,
                "itemCount": queue.item_count(),
                "isActive": active.map(|a| a.id == queue.id).unwrap_or(false),
            })
        })
        .collect();

    let payload = serde_json::json!({
        "type": "queue_sync",
        "queueId": active.map(|queue| queue.id.clone()).unwrap_or_else(|| "default".into()),
        "entries": entries,
        "queueList": queue_list,
        "removeAfterPlay": remove_after_play,
    })
    .to_string();

    update_server_queue_json(payload).await
}

// ---------------------------------------------------------------------------
// Guest content provider
// ---------------------------------------------------------------------------

struct ProviderHandle {
    state: Arc<ProviderState>,
    task: tokio::task::JoinHandle<()>,
    url: String,
}

struct ProviderSharingState {
    share_songs: bool,
    share_playlists: bool,
    hash: Option<String>,
    /// (file path, source id) -> proxy token, so catalog refreshes reuse
    /// tokens for unchanged sources instead of breaking active streams.
    tokens: std::collections::HashMap<String, String>,
}

fn provider_server_slot() -> &'static Mutex<Option<ProviderHandle>> {
    static SLOT: OnceLock<Mutex<Option<ProviderHandle>>> = OnceLock::new();
    SLOT.get_or_init(|| Mutex::new(None))
}

fn provider_sharing_slot() -> &'static Mutex<Option<ProviderSharingState>> {
    static SLOT: OnceLock<Mutex<Option<ProviderSharingState>>> = OnceLock::new();
    SLOT.get_or_init(|| Mutex::new(None))
}

fn provider_handle() -> Option<(Arc<ProviderState>, String)> {
    provider_server_slot().lock().ok().and_then(|guard| {
        guard
            .as_ref()
            .map(|handle| (handle.state.clone(), handle.url.clone()))
    })
}

/// Start the guest's provider HTTP server (idempotent) and return its URL.
pub async fn start_provider_server(
    port: u16,
    thumbnail_dir: Option<String>,
) -> Result<String, String> {
    if let Some((_, url)) = provider_handle() {
        return Ok(url);
    }

    let session_id = uuid::Uuid::new_v4().to_string();
    let (state, addr, task) =
        provider_server::start_provider_server(port, thumbnail_dir, session_id)
            .await
            .map_err(|e| e.to_string())?;
    let url = format!("http://{}:{}", resolve_local_ip(), addr.port());
    if let Ok(mut guard) = provider_server_slot().lock() {
        *guard = Some(ProviderHandle {
            state,
            task,
            url: url.clone(),
        });
    }
    Ok(url)
}

/// Stop the provider server and revoke every source token.
pub async fn stop_provider_server() -> Result<(), String> {
    let handle = provider_server_slot()
        .lock()
        .ok()
        .and_then(|mut guard| guard.take());
    if let Some(handle) = handle {
        handle.task.abort();
        handle
            .state
            .source_proxy
            .revoke_session(&handle.state.session_id)
            .await;
    }
    if let Ok(mut guard) = provider_sharing_slot().lock() {
        *guard = None;
    }
    Ok(())
}

/// Proxy URL for one local file on the provider server.
pub async fn provider_source_url(file_path: String) -> Result<String, String> {
    let (state, url) = provider_handle().ok_or("Provider server not running")?;
    let token = state
        .source_proxy
        .generate_proxy_url(&file_path, &state.session_id)
        .await;
    Ok(format!("{url}/source/{token}"))
}

async fn rewrite_origin(
    source_id: &str,
    origin: &mut SourceOrigin,
    state: &ProviderState,
    provider_url: &str,
    tokens: &mut std::collections::HashMap<String, String>,
) -> Result<(), String> {
    let SourceOrigin::LocalFile { path } = origin else {
        return Ok(());
    };
    let key = format!("{path}\u{0}{source_id}");
    let token = if let Some(token) = tokens.get(&key) {
        token.clone()
    } else {
        let token = state
            .source_proxy
            .generate_proxy_url(path, &state.session_id)
            .await;
        tokens.insert(key, token.clone());
        token
    };
    *origin = SourceOrigin::Remote {
        proxy_url: format!("{provider_url}/source/{token}"),
        server_url: provider_url.to_string(),
        remote_source_id: source_id.to_string(),
    };
    Ok(())
}

async fn rewrite_song_sources(
    song: &mut SongUnit,
    state: &ProviderState,
    provider_url: &str,
    tokens: &mut std::collections::HashMap<String, String>,
) -> Result<(), String> {
    for source in &mut song.sources.audio_sources {
        rewrite_origin(&source.id, &mut source.origin, state, provider_url, tokens).await?;
    }
    for source in &mut song.sources.display_sources {
        rewrite_origin(&source.id, &mut source.origin, state, provider_url, tokens).await?;
    }
    for source in &mut song.sources.instrumental_sources {
        rewrite_origin(&source.id, &mut source.origin, state, provider_url, tokens).await?;
    }
    for source in &mut song.sources.hover_sources {
        rewrite_origin(&source.id, &mut source.origin, state, provider_url, tokens).await?;
    }
    Ok(())
}

/// Songs per provider-catalog chunk. A 10k-song library becomes ~50 frames
/// instead of one multi-MB allocation; the last frame also carries playlists
/// and tags.
const PROVIDER_CATALOG_CHUNK_SONGS: usize = 200;

fn provider_chunks(payload: ProviderPayload) -> Vec<ProviderCatalogChunk> {
    let total = payload.songs.len().div_ceil(PROVIDER_CATALOG_CHUNK_SONGS);
    let transfer_id = uuid::Uuid::new_v4().to_string();
    payload
        .songs
        .chunks(PROVIDER_CATALOG_CHUNK_SONGS)
        .enumerate()
        .map(|(index, songs)| {
            let is_last = index + 1 == total;
            ProviderCatalogChunk {
                transfer_id: transfer_id.clone(),
                index: index as u32,
                total: total as u32,
                provider_url: payload.provider_url.clone(),
                share_songs: payload.share_songs,
                share_playlists: payload.share_playlists,
                songs: songs.to_vec(),
                playlists: if is_last {
                    payload.playlists.clone()
                } else {
                    Vec::new()
                },
                tags: if is_last {
                    payload.tags.clone()
                } else {
                    Vec::new()
                },
            }
        })
        .collect()
}

async fn send_provider_catalog(payload: ProviderPayload) -> Result<(), String> {
    if payload.songs.len() <= PROVIDER_CATALOG_CHUNK_SONGS {
        return send_client_message(SharingMessage::ProviderCatalog(payload).to_json_string())
            .await;
    }
    for chunk in provider_chunks(payload) {
        send_client_message(SharingMessage::ProviderCatalogChunk(chunk).to_json_string()).await?;
    }
    Ok(())
}

async fn build_provider_payload(
    share_songs: bool,
    share_playlists: bool,
    tokens: &mut std::collections::HashMap<String, String>,
) -> Result<ProviderPayload, String> {
    let (state, provider_url) = provider_handle().ok_or("Provider server not running")?;
    let guard = lock_db().await?;
    let conn = guard.as_ref().ok_or("database not initialized")?;
    let songs = beadline_core::repository::get_all_song_units(conn)
        .await
        .map_err(|e| e.to_string())?;
    let tags = beadline_tags::repository::get_all_tags(conn)
        .await
        .map_err(|e| e.to_string())?;

    let all_playlists = build_playlists(&tags);
    let shared_playlists = if share_playlists {
        all_playlists
    } else {
        Vec::new()
    };
    let playlist_song_ids: HashSet<String> = shared_playlists
        .iter()
        .flat_map(|playlist| playlist.items.iter())
        .map(|item| item.song_unit_id.clone())
        .collect();

    let mut payload_songs = Vec::new();
    for mut song in songs {
        if !share_songs && !playlist_song_ids.contains(&song.id) {
            continue;
        }
        rewrite_song_sources(&mut song, &state, &provider_url, tokens).await?;
        payload_songs.push(song_unit_wire(&song));
    }

    let provider_tags = tags
        .iter()
        .filter(|tag| !matches!(tag.tag_type, TagType::BuiltIn))
        .map(room_tag)
        .collect();

    Ok(ProviderPayload {
        device_id: String::new(),
        device_name: String::new(),
        provider_url,
        share_songs,
        share_playlists,
        songs: payload_songs,
        playlists: shared_playlists,
        tags: provider_tags,
    })
}

/// Start (or reconfigure) guest library sharing and publish the catalog once.
pub async fn start_provider_sharing(
    share_songs: bool,
    share_playlists: bool,
    port: u16,
    thumbnail_dir: Option<String>,
) -> Result<(), String> {
    if !share_songs && !share_playlists {
        return stop_provider_sharing().await;
    }
    // A network change makes the previously advertised provider URL stale;
    // restart with the current LAN address so hosts can still fetch sources.
    if let Some((_, url)) = provider_handle() {
        let expected_prefix = format!("http://{}:", resolve_local_ip());
        if !url.starts_with(&expected_prefix) {
            stop_provider_server().await?;
        }
    }
    let _ = start_provider_server(port, thumbnail_dir).await?;
    if let Ok(mut guard) = provider_sharing_slot().lock() {
        *guard = Some(ProviderSharingState {
            share_songs,
            share_playlists,
            hash: None,
            tokens: std::collections::HashMap::new(),
        });
    }
    let _ = refresh_provider_catalog().await?;
    Ok(())
}

/// Rebuild and send the provider catalog when its content changed.
pub async fn refresh_provider_catalog() -> Result<bool, String> {
    let flags = provider_sharing_slot().lock().ok().and_then(|guard| {
        guard.as_ref().map(|state| {
            (
                state.share_songs,
                state.share_playlists,
                state.hash.clone(),
                state.tokens.clone(),
            )
        })
    });
    let Some((share_songs, share_playlists, last_hash, mut tokens)) = flags else {
        return Ok(false);
    };
    if !share_songs && !share_playlists {
        return Ok(false);
    }

    let payload = build_provider_payload(share_songs, share_playlists, &mut tokens).await?;

    // Revoke tokens for sources that are no longer in the catalog; unchanged
    // sources keep their token so an active stream is not interrupted.
    if let Some((state, _)) = provider_handle() {
        let keep: std::collections::HashSet<String> = tokens.values().cloned().collect();
        state.source_proxy.retain_tokens(&keep).await;
    }

    let serialized = serde_json::to_string(&payload).map_err(|e| e.to_string())?;
    let changed = last_hash.as_deref() != Some(serialized.as_str());
    if changed {
        send_provider_catalog(payload).await?;
    }
    if let Ok(mut guard) = provider_sharing_slot().lock() {
        if let Some(state) = guard.as_mut() {
            state.hash = Some(serialized);
            state.tokens = tokens;
        }
    }
    Ok(changed)
}

/// Tell the host the provider content is gone, then stop the provider server.
pub async fn stop_provider_sharing() -> Result<(), String> {
    let was_sharing = provider_sharing_slot()
        .lock()
        .ok()
        .and_then(|mut guard| guard.take())
        .is_some();
    if was_sharing {
        let payload = ProviderPayload {
            device_id: String::new(),
            device_name: String::new(),
            provider_url: String::new(),
            share_songs: false,
            share_playlists: false,
            songs: vec![],
            playlists: vec![],
            tags: vec![],
        };
        let _ =
            send_client_message(SharingMessage::ProviderCatalog(payload).to_json_string()).await;
    }
    stop_provider_server().await
}

/// Remove queue/collection entries whose song is no longer in the room
/// content (e.g. after a provider disconnects).
#[derive(Debug, Clone)]
pub struct QueueReconcileResult {
    pub removed: u32,
    pub current_song_removed: bool,
    /// The next surviving queue song after the removed current song, if any.
    pub next_song_id: Option<String>,
}

fn next_surviving_song(
    items: &[CollectionItem],
    current_song_id: &str,
    valid_song_ids: &HashSet<String>,
) -> Option<String> {
    let mut after_current = false;
    for item in items {
        if item.item_type != CollectionItemType::SongUnit {
            continue;
        }
        if item.target_id == current_song_id {
            after_current = true;
            continue;
        }
        if after_current && valid_song_ids.contains(&item.target_id) {
            return Some(item.target_id.clone());
        }
    }
    None
}

pub async fn reconcile_room_queues(
    current_song_id: Option<String>,
) -> Result<QueueReconcileResult, String> {
    let content = current_room_content(false)
        .await
        .ok_or("room content not available")?;
    let valid_song_ids: HashSet<String> = content
        .songs
        .iter()
        .filter_map(|song| song.get("id").and_then(|value| value.as_str()))
        .map(str::to_string)
        .collect();
    let current_song_removed = current_song_id
        .as_deref()
        .map_or(false, |id| !valid_song_ids.contains(id));
    let active_queue_id = get_room().settings.active_queue_id;

    let guard = lock_db().await?;
    let conn = guard.as_ref().ok_or("database not initialized")?;
    let tags = beadline_tags::repository::get_all_tags(conn)
        .await
        .map_err(|e| e.to_string())?;

    let mut removed = 0u32;
    let mut next_song_id = None;
    for tag in tags {
        let Some(metadata) = &tag.metadata else {
            continue;
        };
        if current_song_removed && active_queue_id.as_deref() == Some(tag.id.as_str()) {
            if let Some(current_id) = current_song_id.as_deref() {
                next_song_id = next_surviving_song(&metadata.items, current_id, &valid_song_ids);
            }
        }
        let kept: Vec<CollectionItem> = metadata
            .items
            .iter()
            .filter(|item| {
                item.item_type != CollectionItemType::SongUnit
                    || valid_song_ids.contains(&item.target_id)
            })
            .cloned()
            .collect();
        if kept.len() == metadata.items.len() {
            continue;
        }
        removed += (metadata.items.len() - kept.len()) as u32;
        let mut updated = metadata.clone();
        updated.items = kept;
        updated.updated_at = chrono::Utc::now();
        beadline_tags::collection_repository::save_collection_metadata(
            conn,
            &tag.id,
            &updated,
            tag.is_group,
        )
        .await
        .map_err(|e| e.to_string())?;
    }

    if removed > 0 {
        let _ = publish_queue_snapshot(None).await;
    }
    Ok(QueueReconcileResult {
        removed,
        current_song_removed,
        next_song_id,
    })
}

/// Build and publish a playback snapshot (Dart passes player values only).
pub async fn publish_playback_snapshot(
    song_unit_id: String,
    position_ms: i64,
    duration_ms: i64,
    is_playing: bool,
    queue_index: i32,
) -> Result<(), String> {
    let state = server_state().ok_or("Server not running")?;
    let payload = serde_json::json!({
        "type": "playback_sync",
        "songUnitId": song_unit_id,
        "positionMs": position_ms,
        "durationMs": duration_ms,
        "isPlaying": is_playing,
        "queueIndex": queue_index,
        "timestamp": chrono::Utc::now().to_rfc3339(),
    })
    .to_string();
    *state.playback_json.write().await = Some(payload.clone());
    http_server::broadcast_to_all(&state, &payload).await;
    Ok(())
}

/// Add a room playlist to the active queue.
///
/// The playlist lives in the Rust room-content snapshot (host or client
/// cache), not in the caller's tag DB. The host path mutates the tag DB; the
/// guest path sends one `QueueChange` to the host.
pub async fn add_room_playlist_to_queue(
    playlist_id: String,
    active_queue_id: Option<String>,
    as_guest: bool,
) -> Result<u32, String> {
    let content = if as_guest {
        beadline_sharing::room_content::client_content()
    } else if let Some(state) = server_state() {
        Some(state.room_content.read().await.clone())
    } else {
        local_content_slot()
            .lock()
            .ok()
            .and_then(|guard| guard.clone())
    }
    .ok_or("room content not available")?;

    let playlist = content
        .playlists
        .iter()
        .find(|playlist| playlist.id == playlist_id)
        .ok_or("playlist not found")?;
    let song_ids: Vec<String> = playlist
        .items
        .iter()
        .map(|item| item.song_unit_id.clone())
        .collect();
    if song_ids.is_empty() {
        return Ok(0);
    }

    if as_guest {
        let entries: Vec<serde_json::Value> = song_ids
            .iter()
            .map(|song_unit_id| {
                serde_json::json!({
                    "id": uuid::Uuid::new_v4().to_string(),
                    "songUnitId": song_unit_id,
                })
            })
            .collect();
        let change = SharingMessage::QueueChange(QueueChange {
            queue_id: active_queue_id.unwrap_or_default(),
            action: QueueChangeAction::Add,
            entries,
            timestamp: chrono::Utc::now().to_rfc3339(),
        });
        send_client_message(change.to_json_string()).await?;
        return Ok(song_ids.len() as u32);
    }

    let queue_id = active_queue_id
        .or_else(|| get_room().settings.active_queue_id)
        .ok_or("active queue is not set")?;
    let guard = lock_db().await?;
    let conn = guard.as_ref().ok_or("database not initialized")?;
    let mut added = 0;
    for song_unit_id in &song_ids {
        beadline_tags::collection_repository::add_item_to_collection(
            conn,
            &queue_id,
            CollectionItemType::SongUnit,
            song_unit_id,
            true,
        )
        .await
        .map_err(|e| e.to_string())?;
        added += 1;
    }
    Ok(added)
}

/// Push the host's permission map into server state for enforcement.
///
/// `permissions_json` shape:
/// `{"default": {...}, "overrides": {"<deviceId>": {...}}}` — each value a
/// `ParticipantPermissions` object. Devices without an override fall back to
/// `default` (the room's default participant permissions).
pub async fn update_server_permissions(permissions_json: String) -> Result<(), String> {
    let state = server_state().ok_or("Server not running")?;
    let value: serde_json::Value =
        serde_json::from_str(&permissions_json).map_err(|e| e.to_string())?;

    if let Some(def) = value.get("default") {
        if let Ok(p) = serde_json::from_value::<ParticipantPermissions>(def.clone()) {
            *state.default_permissions.write().await = p;
        }
    }
    if let Some(policy) = value.get("guestContentPolicy") {
        if let Ok(policy) = serde_json::from_value::<GuestContentPolicy>(policy.clone()) {
            *state.guest_content_policy.write().await = policy;
        }
    }
    if let Some(overrides) = value.get("overrides").and_then(|v| v.as_object()) {
        let mut map = state.permissions.write().await;
        map.clear();
        for (device_id, perms) in overrides {
            if let Ok(p) = serde_json::from_value::<ParticipantPermissions>(perms.clone()) {
                map.insert(device_id.clone(), p);
            }
        }
    }
    // Permission grants changed: push the refreshed roster (with effective
    // permissions) so connected guests re-resolve their capabilities.
    http_server::broadcast_participant_list(&state).await;
    Ok(())
}

/// Approve a pending connection.
pub async fn approve_pending_connection(
    pending_token: String,
    allow_always: bool,
) -> Result<(), String> {
    let state = server_state().ok_or("Server not running")?;
    let result = if allow_always {
        beadline_sharing::server::session::ApprovalResult::AlwaysAllow
    } else {
        beadline_sharing::server::session::ApprovalResult::AllowOnce
    };
    http_server::approve_connection(&state, &pending_token, result)
        .await
        .map_err(|e| e.to_string())
}

/// Deny a pending connection.
pub async fn deny_pending_connection(pending_token: String, _reason: String) -> Result<(), String> {
    let state = server_state().ok_or("Server not running")?;
    http_server::approve_connection(
        &state,
        &pending_token,
        beadline_sharing::server::session::ApprovalResult::Deny,
    )
    .await
    .map_err(|e| e.to_string())
}

/// Get info about all active sessions.
pub async fn get_active_sessions_json() -> Result<String, String> {
    let state = server_state().ok_or("Server not running")?;
    let sessions = http_server::get_sessions(&state).await;
    serde_json::to_string(&sessions).map_err(|e| e.to_string())
}

/// Poll the next incoming message from a client.
/// Returns the raw JSON string, or empty if none available.
pub async fn poll_server_message() -> String {
    let result = server_state().and_then(|state| {
        state
            .message_rx
            .try_lock()
            .ok()
            .and_then(|mut rx| rx.try_recv().ok())
    });
    if result.is_some() {
        println!("[FFI] poll_server_message: got message");
    }
    result.unwrap_or_default()
}

/// Watch incoming client messages as an FRB stream.
/// Each item is a raw JSON string from a connected client.
pub async fn watch_server_messages(sink: StreamSink<String>) {
    let Some(state) = server_state() else {
        return;
    };
    let mut rx = state.message_broadcast.subscribe();
    tokio::spawn(async move {
        loop {
            match rx.recv().await {
                Ok(msg) => {
                    let _ = sink.add(msg);
                }
                Err(broadcast::error::RecvError::Lagged(_)) => continue,
                Err(broadcast::error::RecvError::Closed) => break,
            }
        }
    });
}

/// Watch incoming server messages as an FRB stream (client side).
/// Each item is a raw JSON string from the connected server.
pub async fn watch_client_messages(sink: StreamSink<String>) {
    let client = match CLIENT
        .get()
        .and_then(|slot| slot.lock().ok())
        .and_then(|guard| guard.clone())
    {
        Some(c) => c,
        None => return,
    };
    let mut rx = client.subscribe_messages();
    tokio::spawn(async move {
        // The server sends the join snapshot (catalog + queue + playback)
        // during the handshake — before this bridge subscribed — so replay
        // the client's inbound cache first, then follow the live channel.
        // A broadcast receiver created after those sends cannot see them.
        for msg in client.replay_messages().await {
            let _ = sink.add(msg);
        }
        loop {
            match rx.recv().await {
                Ok(msg) => {
                    let _ = sink.add(msg);
                }
                Err(broadcast::error::RecvError::Lagged(_)) => continue,
                Err(broadcast::error::RecvError::Closed) => break,
            }
        }
    });
}

// ---------------------------------------------------------------------------
// Source Proxy API
// ---------------------------------------------------------------------------

/// Generate a proxy URL for a source file.
pub async fn generate_proxy_url(
    file_path: String,
    session_token: String,
) -> Result<String, String> {
    let state = server_state().ok_or("Server not running")?;
    let token = state
        .source_proxy
        .generate_proxy_url(&file_path, &session_token)
        .await;
    let ip = resolve_local_ip();
    Ok(format!("http://{}:{}/source/{}", ip, state.port, token))
}

/// Revoke all proxy tokens for a session.
pub async fn revoke_session_tokens(session_token: String) -> Result<(), String> {
    let state = server_state().ok_or("Server not running")?;
    state.source_proxy.revoke_session(&session_token).await;
    Ok(())
}

// ---------------------------------------------------------------------------
// Client API
// ---------------------------------------------------------------------------

use beadline_sharing::client::ws_client::{ClientConfig, WsClient};
use std::sync::Mutex;

static CLIENT: OnceLock<Mutex<Option<Arc<WsClient>>>> = OnceLock::new();

/// Connect to a remote sharing server.
///
/// `access_code` is the room credential — sent once during the handshake;
/// the server only ever stores/compares its salted hash.
pub async fn connect_to_sharing_server(
    url: String,
    device_name: String,
    device_id: String,
    access_code: Option<String>,
) -> Result<(), String> {
    let config = ClientConfig {
        device_name,
        device_id,
        access_code,
    };
    let client = WsClient::connect(config, url)
        .await
        .map_err(|e| e.to_string())?;

    let slot = CLIENT.get_or_init(|| Mutex::new(None));
    *slot.lock().unwrap() = Some(client);
    Ok(())
}

/// Get the host's device name from the last connected server.
pub fn get_client_host_name() -> String {
    CLIENT
        .get()
        .and_then(|slot| slot.lock().ok())
        .and_then(|guard| guard.as_ref().cloned())
        .map(|c| c.host_name().to_string())
        .unwrap_or_default()
}

/// Send a message to the connected server.
pub async fn send_client_message(message_json: String) -> Result<(), String> {
    let slot = CLIENT.get().ok_or("Not connected")?;
    let client = {
        let guard = slot.lock().unwrap();
        guard.as_ref().ok_or("Not connected")?.clone()
    };
    client
        .send_message(&message_json)
        .await
        .map_err(|e| e.to_string())
}

/// Disconnect from the server.
pub fn disconnect_from_server() {
    if let Some(slot) = CLIENT.get() {
        let mut guard = slot.lock().unwrap();
        if let Some(client) = guard.take() {
            client.disconnect();
        }
    }
}

/// Poll the next incoming message from the server (non-blocking).
/// Returns the JSON string of the message, or empty string if none available.
pub fn poll_client_message() -> String {
    let result = CLIENT
        .get()
        .and_then(|slot| slot.lock().ok())
        .and_then(|guard| guard.as_ref().cloned())
        .and_then(|client| client.try_recv_message());
    match &result {
        Some(msg) if !msg.is_empty() => {
            tracing::debug!("[FFI] poll_client_message: got {} bytes", msg.len());
        }
        _ => {}
    }
    result.unwrap_or_default()
}

// ---------------------------------------------------------------------------
// Discovery API
// ---------------------------------------------------------------------------

use std::sync::Mutex as StdMutex;

static ADV_STOP: StdMutex<Option<tokio::sync::watch::Sender<bool>>> = StdMutex::new(None);
static DISC_STOP: StdMutex<Option<tokio::sync::watch::Sender<bool>>> = StdMutex::new(None);
static ADV_INFO: StdMutex<Option<(u16, String)>> = StdMutex::new(None);

/// Start advertising this server on the LAN via UDP broadcast.
pub async fn start_udp_advertising(port: u16, device_name: String) -> Result<(), String> {
    // Stop previous loop if any
    if let Some(tx) = ADV_STOP.lock().unwrap().take() {
        let _ = tx.send(true);
    }

    // Store advertise info for self-filtering in discovery
    *ADV_INFO.lock().unwrap() = Some((port, device_name.clone()));

    let (stop_tx, stop_rx) = tokio::sync::watch::channel(false);
    *ADV_STOP.lock().unwrap() = Some(stop_tx);

    tokio::spawn(beadline_sharing::discovery::udp::run_advertise_loop(
        port,
        device_name,
        stop_rx,
    ));
    Ok(())
}

/// Stop advertising.
pub fn stop_udp_advertising() {
    if let Some(tx) = ADV_STOP.lock().unwrap().take() {
        let _ = tx.send(true);
    }
}

/// Start discovering nearby servers on the LAN.
pub async fn start_discovering() -> Result<(), String> {
    // Stop previous loop if any
    if let Some(tx) = DISC_STOP.lock().unwrap().take() {
        let _ = tx.send(true);
    }

    // Read the currently-advertising port/name for self-filtering
    let (adv_port, adv_name) = ADV_INFO
        .lock()
        .unwrap()
        .clone()
        .unwrap_or((0, String::new()));

    let (stop_tx, stop_rx) = tokio::sync::watch::channel(false);
    *DISC_STOP.lock().unwrap() = Some(stop_tx);

    tokio::spawn(beadline_sharing::discovery::udp::run_discover_loop(
        adv_port, adv_name, stop_rx,
    ));
    Ok(())
}

/// Stop discovering.
pub fn stop_discovering() {
    if let Some(tx) = DISC_STOP.lock().unwrap().take() {
        let _ = tx.send(true);
    }
}

/// Get the current list of discovered servers as a JSON string.
pub async fn get_discovered_servers_json() -> Result<String, String> {
    let servers = beadline_sharing::discovery::udp::get_discovered_servers().await;
    serde_json::to_string(&servers).map_err(|e| e.to_string())
}

// ---------------------------------------------------------------------------
// Room State API — ALL room logic lives here
// ---------------------------------------------------------------------------

use beadline_sharing::room::RoomRegistry;

static ROOM_REGISTRY: OnceLock<Mutex<RoomRegistry>> = OnceLock::new();
static ROOM_BROADCAST: OnceLock<broadcast::Sender<Room>> = OnceLock::new();
static ROOM_PERSIST_DIR: OnceLock<String> = OnceLock::new();

fn broadcast_room(room: &Room) {
    if let Some(tx) = ROOM_BROADCAST.get() {
        let _ = tx.send(room.clone());
    }
}

/// Configure the directory where rooms are persisted so room settings
/// survive app restarts. Called once at startup before the room is
/// initialized. When unset, rooms stay in-memory only.
pub fn set_room_persist_dir(dir: String) {
    let _ = ROOM_PERSIST_DIR.set(dir);
}

/// The multi-room store path and the legacy single-room file (if any).
fn room_paths() -> Option<(std::path::PathBuf, std::path::PathBuf)> {
    let dir = ROOM_PERSIST_DIR.get()?;
    let base = std::path::Path::new(dir);
    Some((base.join("rooms.json"), base.join("room.json")))
}

/// Load the room registry, migrating the legacy single-room `room.json`
/// on the first run after an upgrade.
fn load_registry() -> RoomRegistry {
    let Some((rooms_path, legacy_path)) = room_paths() else {
        return RoomRegistry::default();
    };
    if let Ok(raw) = std::fs::read_to_string(&rooms_path) {
        if let Ok(reg) = serde_json::from_str::<RoomRegistry>(&raw) {
            return reg;
        }
    }
    // Legacy layout: one `room.json` from previous versions.
    if let Ok(raw) = std::fs::read_to_string(&legacy_path) {
        if let Ok(room) = serde_json::from_str::<Room>(&raw) {
            let id = room.id.clone();
            let mut reg = RoomRegistry::default();
            reg.rooms.insert(id.clone(), room);
            reg.current_room_id = Some(id);
            return reg;
        }
    }
    RoomRegistry::default()
}

/// Persist the whole registry to `rooms.json`; the legacy single-room file
/// is removed once the new store is in place.
fn save_registry(registry: &RoomRegistry) {
    let Some((rooms_path, legacy_path)) = room_paths() else {
        return;
    };
    if let Some(parent) = rooms_path.parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    if let Ok(json) = serde_json::to_string(registry) {
        if std::fs::write(&rooms_path, json).is_ok() {
            let _ = std::fs::remove_file(legacy_path);
        }
    }
}

/// Apply `f` to the current room, then persist it and mirror it into the
/// active room state (server-side truth).
fn update_current_room(f: impl FnOnce(&mut Room)) {
    if let Some(slot) = ROOM_REGISTRY.get() {
        if let Ok(mut guard) = slot.lock() {
            if let Some(room) = guard.current_room_mut() {
                f(room);
                let room = room.clone();
                broadcast_room(&room);
                update_active_room(room);
                save_registry(&guard);
            }
        }
    }
}

/// Initialize the room state. The registry is loaded from disk (migrating
/// the legacy single-room layout), then `id` is activated as the current
/// room: created with `name` when unknown, or reused as-is — its settings
/// and user-chosen name are preserved, so renames survive restarts. A
/// fresh session always starts unshared with no port.
pub fn init_room(id: String, name: String) {
    let mut registry = load_registry();
    {
        let room = registry.activate(id, name);
        room.is_shared = false;
        room.port = None;
    }
    let room = registry.current_room().cloned().unwrap_or_default();
    let slot = ROOM_REGISTRY.get_or_init(|| Mutex::new(RoomRegistry::default()));
    *slot.lock().unwrap() = registry.clone();
    broadcast_room(&room);
    save_registry(&registry);
}

/// Get the current room.
///
/// When `ROOM_REGISTRY` has not been initialized yet (cold start before
/// `init_room`), the registry is loaded from disk so that the persisted room
/// id and settings are visible.  Without this fallback every app restart
/// would see an empty id, create a brand-new room with default settings,
/// and orphan the previously persisted room.
pub fn get_room() -> Room {
    if let Some(slot) = ROOM_REGISTRY.get() {
        return slot
            .lock()
            .ok()
            .and_then(|guard| guard.current_room().cloned())
            .unwrap_or_default();
    }
    // ROOM_REGISTRY not yet initialized — answer from the on-disk store.
    let registry = load_registry();
    registry.current_room().cloned().unwrap_or_default()
}

/// Update the room settings.
pub fn update_room_settings(settings: RoomSettings) {
    update_current_room(|room| room.settings = settings);
}

/// Update room settings from JSON.
pub fn update_room_settings_json(settings_json: String) {
    if let Ok(settings) = serde_json::from_str::<RoomSettings>(&settings_json) {
        update_room_settings(settings);
    }
}

/// Get room as JSON.
pub fn get_room_json() -> String {
    serde_json::to_string(&get_room()).unwrap_or_default()
}

/// Update room name.
pub fn update_room_name(name: String) {
    update_current_room(|room| room.name = name);
}

/// Set room shared state.
pub fn set_room_shared(is_shared: bool) {
    update_current_room(|room| room.is_shared = is_shared);
}

/// Set room port.
pub fn set_room_port(port: Option<u16>) {
    update_current_room(|room| room.port = port);
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------
// Individual setting setters — eliminate Dart copyWith boilerplate
// ---------------------------------------------------------------------------

macro_rules! set_room_setting {
    ($setter:ident, $field:ident, $type:ty) => {
        pub fn $setter(value: $type) {
            update_current_room(|room| room.settings.$field = value);
        }
    };
}

set_room_setting!(set_lyrics_mode, lyrics_mode, LyricsMode);
set_room_setting!(set_display_mode, display_mode, DisplayMode);
set_room_setting!(set_enable_lyrics_progress, enable_lyrics_progress, bool);
set_room_setting!(set_countdown_dot_size, countdown_dot_size, f64);
set_room_setting!(set_countdown_threshold, countdown_threshold, i32);
set_room_setting!(
    set_countdown_display_seconds,
    countdown_display_seconds,
    i32
);
set_room_setting!(
    set_next_lyric_preview_threshold,
    next_lyric_preview_threshold,
    i32
);
set_room_setting!(set_lyric_fade_delay, lyric_fade_delay, i32);
set_room_setting!(set_skip_intro, skip_intro, bool);
set_room_setting!(set_skip_bridge, skip_bridge, bool);
set_room_setting!(set_skip_outro, skip_outro, bool);
set_room_setting!(set_break_keep_beginning, break_keep_beginning, i32);
set_room_setting!(set_break_keep_end, break_keep_end, i32);
set_room_setting!(set_audio_mode, audio_mode, String);
set_room_setting!(set_playback_mode, playback_mode, String);

/// Set playback device routing.
pub fn set_playback_device_routing(mode: PlaybackRoutingMode, custom_device_ids: Vec<String>) {
    update_current_room(|room| {
        room.settings.playback_device_routing = PlaybackDeviceRouting {
            mode,
            custom_device_ids,
        };
    });
}

/// Set default participant permissions.
pub fn set_default_participant_permissions(permissions: ParticipantPermissions) {
    update_current_room(|room| room.settings.default_participant_permissions = permissions);
}

// ---------------------------------------------------------------------------
// Active Room State API
// ---------------------------------------------------------------------------

static ACTIVE_ROOM: OnceLock<Mutex<Option<ActiveRoomState>>> = OnceLock::new();
static ACTIVE_ROOM_BROADCAST: OnceLock<broadcast::Sender<ActiveRoomState>> = OnceLock::new();

fn broadcast_active_room(state: &ActiveRoomState) {
    if let Some(tx) = ACTIVE_ROOM_BROADCAST.get() {
        let _ = tx.send(state.clone());
    }
}

/// Initialize active room state.
pub fn init_active_room(room: Room, role: RoomRole) {
    let state = ActiveRoomState {
        room,
        role,
        ..Default::default()
    };
    let slot = ACTIVE_ROOM.get_or_init(|| Mutex::new(None));
    *slot.lock().unwrap() = Some(state.clone());
    broadcast_active_room(&state);
}

/// Get the current active room state.
pub fn get_active_room() -> ActiveRoomState {
    ACTIVE_ROOM
        .get_or_init(|| Mutex::new(None))
        .lock()
        .ok()
        .and_then(|guard| guard.clone())
        .unwrap_or_default()
}

/// Update the room in active state.
pub fn update_active_room(room: Room) {
    let slot = ACTIVE_ROOM.get_or_init(|| Mutex::new(None));
    if let Ok(mut guard) = slot.lock() {
        if let Some(state) = guard.as_mut() {
            state.room = room;
            broadcast_active_room(state);
        } else {
            *guard = Some(ActiveRoomState {
                room,
                ..Default::default()
            });
            if let Some(state) = guard.as_ref() {
                broadcast_active_room(state);
            }
        }
    }
}

/// Update the role in active state.
pub fn update_active_role(role: RoomRole) {
    let slot = ACTIVE_ROOM.get_or_init(|| Mutex::new(None));
    if let Ok(mut guard) = slot.lock() {
        if let Some(state) = guard.as_mut() {
            state.role = role;
            broadcast_active_room(state);
        }
    }
}

/// Update remote host info.
pub fn update_active_remote_info(
    remote_host_name: Option<String>,
    remote_server_url: Option<String>,
) {
    let slot = ACTIVE_ROOM.get_or_init(|| Mutex::new(None));
    if let Ok(mut guard) = slot.lock() {
        if let Some(state) = guard.as_mut() {
            state.remote_host_name = remote_host_name;
            state.remote_server_url = remote_server_url;
            broadcast_active_room(state);
        }
    }
}

/// Update participants list.
pub fn update_active_participants(participants: Vec<RoomParticipant>) {
    let slot = ACTIVE_ROOM.get_or_init(|| Mutex::new(None));
    if let Ok(mut guard) = slot.lock() {
        if let Some(state) = guard.as_mut() {
            state.participants = participants;
            broadcast_active_room(state);
        }
    }
}

/// Update connection state.
pub fn update_active_connection_state(connection_state: String) {
    let slot = ACTIVE_ROOM.get_or_init(|| Mutex::new(None));
    if let Ok(mut guard) = slot.lock() {
        if let Some(state) = guard.as_mut() {
            state.connection_state = connection_state;
            broadcast_active_room(state);
        }
    }
}

/// Clear remote state (return to local room).
pub fn clear_active_remote_state() {
    let slot = ACTIVE_ROOM.get_or_init(|| Mutex::new(None));
    if let Ok(mut guard) = slot.lock() {
        if let Some(state) = guard.as_mut() {
            state.role = RoomRole::Host;
            state.remote_host_name = None;
            state.remote_server_url = None;
            state.participants = Vec::new();
            state.connection_state = "disconnected".into();
            broadcast_active_room(state);
        }
    }
}

// ---------------------------------------------------------------------------
// Guest playback clock — Rust-side prediction/correction
// ---------------------------------------------------------------------------
//
// Guests never poll the host: a `PlaybackSync` event updates the clock, the
// UI predicts the position locally between events, and the 10s truth push
// corrects drift (snap > 1s, ease ≤ 50ms/s).

use beadline_sharing::playback_clock::PlaybackClock;
use std::sync::Mutex as StdMutexClock;

static PLAYBACK_CLOCK: OnceLock<StdMutexClock<Option<PlaybackClock>>> = OnceLock::new();

fn playback_clock_slot() -> &'static StdMutexClock<Option<PlaybackClock>> {
    PLAYBACK_CLOCK.get_or_init(|| StdMutexClock::new(None))
}

/// Update the guest playback clock from a raw `PlaybackSync` wire message.
/// Returns false if the JSON is not a valid PlaybackSync.
pub fn playback_clock_update(sync_json: String, received_at_ms: i64) -> bool {
    let Ok(sync) = serde_json::from_str::<beadline_sharing::protocol::PlaybackSync>(&sync_json)
    else {
        return false;
    };
    let mut slot = playback_clock_slot().lock().unwrap();
    let clock = slot.get_or_insert_with(|| PlaybackClock::from_sync(&sync, received_at_ms));
    clock.update(&sync, received_at_ms);
    true
}

/// Predicted playback position at local time `now_ms` (ms epoch).
/// Returns 0 when no sync has arrived yet.
pub fn playback_clock_predict_position_ms(now_ms: i64) -> i64 {
    let slot = playback_clock_slot().lock().unwrap();
    slot.as_ref()
        .map(|c| c.predict_position_ms(now_ms))
        .unwrap_or(0)
}

/// Corrected display position toward a fresh truth sync: snap on big drift,
/// ease toward truth otherwise. Call right after `playback_clock_update`.
pub fn playback_clock_corrected_position_ms(
    sync_json: String,
    now_ms: i64,
    truth_arrived_at_ms: i64,
) -> i64 {
    let Ok(sync) = serde_json::from_str::<beadline_sharing::protocol::PlaybackSync>(&sync_json)
    else {
        return 0;
    };
    let slot = playback_clock_slot().lock().unwrap();
    match slot.as_ref() {
        Some(clock) => clock.corrected_position_ms(&sync, now_ms, truth_arrived_at_ms),
        None => sync.position_ms.max(0),
    }
}

/// Whether the tracked playback is playing.
pub fn playback_clock_is_playing() -> bool {
    let slot = playback_clock_slot().lock().unwrap();
    slot.as_ref().map(|c| c.is_playing()).unwrap_or(false)
}

/// The song unit id the clock is tracking ("" when no sync).
pub fn playback_clock_song_unit_id() -> String {
    let slot = playback_clock_slot().lock().unwrap();
    slot.as_ref()
        .map(|c| c.song_unit_id().to_string())
        .unwrap_or_default()
}

/// The queue index the clock is tracking (-1 when no sync).
pub fn playback_clock_queue_index() -> i32 {
    let slot = playback_clock_slot().lock().unwrap();
    slot.as_ref().map(|c| c.queue_index()).unwrap_or(-1)
}

/// Clear the clock (guest disconnect / room leave).
pub fn playback_clock_clear() {
    *playback_clock_slot().lock().unwrap() = None;
}

// ---------------------------------------------------------------------------
// Room Access Code API — the code is a credential
// ---------------------------------------------------------------------------
//
// The plaintext code never persists and never reaches server state: only the
// salted SHA-256 hash does. It is stored in a separate file
// (`access_code.json` next to `room.json`) so the hash can never leak into a
// `Room` snapshot, a broadcast, or the FRB `Room` mirror.

fn access_code_persist_path() -> Option<std::path::PathBuf> {
    let dir = ROOM_PERSIST_DIR.get()?;
    Some(std::path::Path::new(dir).join("access_code.json"))
}

fn load_persisted_access_code() -> Option<AccessCodeHash> {
    let path = access_code_persist_path()?;
    let raw = std::fs::read_to_string(path).ok()?;
    serde_json::from_str(&raw).ok()
}

fn save_access_code(hash: &AccessCodeHash) {
    if let Some(dir) = ROOM_PERSIST_DIR.get() {
        let path = std::path::Path::new(dir).join("access_code.json");
        if let Some(parent) = path.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        if let Ok(json) = serde_json::to_string(hash) {
            let _ = std::fs::write(path, json);
        }
    }
}

fn remove_persisted_access_code() {
    if let Some(path) = access_code_persist_path() {
        let _ = std::fs::remove_file(path);
    }
}

/// Set the room access code (hashed before storage; the plaintext is never
/// kept). An empty string clears the code.
pub async fn set_room_access_code(code: String) {
    if code.is_empty() {
        clear_room_access_code().await;
        return;
    }
    let hash = AccessCodeHash::from_code(&code);
    save_access_code(&hash);
    if let Some(state) = server_state() {
        *state.access_code_hash.write().await = Some(hash);
    }
}

/// Clear the room access code (the room becomes open).
pub async fn clear_room_access_code() {
    remove_persisted_access_code();
    if let Some(state) = server_state() {
        *state.access_code_hash.write().await = None;
    }
}

/// Whether the room currently requires an access code.
pub fn has_room_access_code() -> bool {
    load_persisted_access_code().is_some()
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

pub(crate) fn resolve_local_ip() -> String {
    if let Ok(ip) = local_ip_address::local_ip() {
        return ip.to_string();
    }
    "127.0.0.1".into()
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Tests below mutate process-global persistence statics
    /// (`set_room_persist_dir`, the room registry), so they must not run
    /// concurrently with each other. Tests that additionally depend on
    /// those `OnceLock`s being *fresh* live in `tests/` instead — each in
    /// its own process, so no other test can win the first-setter race.
    static PERSIST_LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());

    #[tokio::test]
    async fn host_queue_push_reaches_connected_guest_live() {
        // End-to-end relay check: a queue_sync pushed by the host (exactly as
        // room_view_model._syncQueueToServer does) must reach a connected
        // guest over the WS live — not just via the join snapshot.
        let _guard = PERSIST_LOCK.lock().unwrap();
        let dir =
            std::env::temp_dir().join(format!("beadline_queue_push_test_{}", std::process::id()));
        let rooms_path = dir.join("rooms.json");
        let _ = std::fs::create_dir_all(&dir);
        if rooms_path.exists() {
            let _ = std::fs::remove_file(&rooms_path);
        }
        set_room_persist_dir(dir.to_string_lossy().into_owned());
        init_room("room-push-test".into(), "Push Room".into());

        let probe = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = probe.local_addr().unwrap().port();
        drop(probe);

        let url = start_sharing_server(port, "host".into(), None)
            .await
            .expect("server start");
        assert!(url.starts_with("beadline://"));

        // Guest connects over loopback (the server binds 0.0.0.0).
        connect_to_sharing_server(
            format!("ws://127.0.0.1:{port}/ws"),
            "guest".into(),
            "guest".into(),
            None,
        )
        .await
        .expect("guest connect");
        let client = CLIENT.get().unwrap().lock().unwrap().clone().unwrap();
        let mut rx = client.subscribe_messages();
        let _ = client.replay_messages().await; // drain join-time snapshot

        // Host "adds a song": the exact payload shape _syncQueueToServer
        // pushes through updateServerQueueJson.
        let queue_payload = serde_json::json!({
            "type": "queue_sync",
            "queueId": "main",
            "entries": [
                {
                    "id": "e1", "songUnitId": "song-1", "order": 0,
                    "addedByUserId": "host", "addedByDeviceName": "Host",
                    "addedAt": "2026-08-15T00:00:00Z"
                },
                {
                    "id": "e2", "songUnitId": "song-2", "order": 1,
                    "addedByUserId": "host", "addedByDeviceName": "Host",
                    "addedAt": "2026-08-15T00:00:00Z"
                }
            ],
            "queueList": [
                {"id": "main", "name": "Main", "itemCount": 2, "isActive": true}
            ],
            "removeAfterPlay": false,
        })
        .to_string();
        update_server_queue_json(queue_payload.clone())
            .await
            .expect("host push");

        // The join announcement (participant_joined) races ahead of the live
        // broadcast, so drain frames until the queue_sync arrives. Then hold a
        // short quiet window and count the copies: the FFI layer and the HTTP
        // helper each used to broadcast, so every queue payload crossed the
        // wire twice (and was re-encoded/sent to every guest twice).
        let deadline = tokio::time::Instant::now() + std::time::Duration::from_secs(5);
        let mut copies = 0;
        while tokio::time::Instant::now() < deadline {
            let wait = if copies == 0 {
                std::time::Duration::from_secs(5)
            } else {
                std::time::Duration::from_millis(300)
            };
            match tokio::time::timeout(wait, rx.recv()).await {
                Ok(Ok(frame)) => {
                    if frame == queue_payload {
                        copies += 1;
                    }
                }
                Ok(Err(_)) => break,
                // Quiet window after the first copy: stop counting.
                Err(_) if copies > 0 => break,
                Err(_) => {}
            }
        }
        assert_eq!(
            copies, 1,
            "a host queue push must fan out exactly once (got {copies})"
        );

        stop_sharing_server().expect("stop");
        let _ = std::fs::remove_file(&rooms_path);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn song_unit_wire_renames_top_level_keys() {
        let mut value = serde_json::json!({
            "id": "su-1",
            "tag_ids": ["t1"],
            "library_location_id": "lib-1",
            "is_temporary": true,
            "discovered_at": "2026-01-01T00:00:00Z",
            "original_file_path": "/music/a.mp3"
        });
        rename_song_unit_keys(&mut value);
        assert_eq!(value["tagIds"], serde_json::json!(["t1"]));
        assert_eq!(value["libraryLocationId"], "lib-1");
        assert_eq!(value["isTemporary"], true);
        assert!(value.get("tag_ids").is_none());
        assert!(value.get("library_location_id").is_none());
    }

    fn metadata_with_items(
        items: Vec<CollectionItem>,
    ) -> beadline_tags::model::collection::CollectionMetadata {
        let now = chrono::Utc::now();
        beadline_tags::model::collection::CollectionMetadata {
            is_locked: false,
            display_order: 0,
            items,
            current_index: -1,
            playback_position_ms: 0,
            was_playing: false,
            remove_after_play: false,
            is_queue: false,
            created_at: now,
            updated_at: now,
        }
    }

    fn song_item(id: &str, order: i32) -> CollectionItem {
        CollectionItem {
            id: format!("item-{id}"),
            item_type: CollectionItemType::SongUnit,
            target_id: id.to_string(),
            order,
            inherit_lock: true,
        }
    }

    #[test]
    fn playlists_flatten_nested_group_references() {
        let group = Tag {
            id: "group-1".into(),
            key: None,
            name: "Group".into(),
            tag_type: TagType::User,
            parent_id: None,
            alias_names: vec![],
            include_children: false,
            is_group: true,
            is_locked: false,
            display_order: 0,
            metadata: Some(metadata_with_items(vec![song_item("s2", 0)])),
        };
        let root = Tag {
            id: "playlist-1".into(),
            key: None,
            name: "Playlist".into(),
            tag_type: TagType::User,
            parent_id: None,
            alias_names: vec![],
            include_children: false,
            is_group: false,
            is_locked: false,
            display_order: 0,
            metadata: Some(metadata_with_items(vec![
                song_item("s1", 0),
                CollectionItem {
                    id: "ref-1".into(),
                    item_type: CollectionItemType::TagReference,
                    target_id: "group-1".into(),
                    order: 1,
                    inherit_lock: true,
                },
            ])),
        };

        let playlists = build_playlists(&[root, group]);
        assert_eq!(playlists.len(), 1, "groups are not playlists");
        let ids: Vec<&str> = playlists[0]
            .items
            .iter()
            .map(|item| item.song_unit_id.as_str())
            .collect();
        assert_eq!(ids, vec!["s1", "s2"]);
        assert_eq!(playlists[0].items[0].order, 0);
        assert_eq!(playlists[0].items[1].order, 1);
    }

    #[test]
    fn queue_entries_keep_stable_playlist_item_ids() {
        let group = Tag {
            id: "group-1".into(),
            key: None,
            name: "Group".into(),
            tag_type: TagType::User,
            parent_id: None,
            alias_names: vec![],
            include_children: false,
            is_group: true,
            is_locked: false,
            display_order: 0,
            metadata: Some(metadata_with_items(vec![song_item("s2", 0)])),
        };
        let by_id = std::collections::HashMap::from([("group-1", &group)]);
        let items = vec![
            song_item("s1", 0),
            CollectionItem {
                id: "ref-1".into(),
                item_type: CollectionItemType::TagReference,
                target_id: "group-1".into(),
                order: 1,
                inherit_lock: true,
            },
            song_item("s3", 2),
        ];

        let mut out = Vec::new();
        let mut order = 0;
        let mut visited = std::collections::HashSet::new();
        push_queue_entries(&items, &by_id, &mut out, &mut order, &mut visited);

        assert_eq!(
            out,
            vec![
                ("item-s1".to_string(), "s1".to_string(), 0),
                ("item-s2".to_string(), "s2".to_string(), 1),
                ("item-s3".to_string(), "s3".to_string(), 2),
            ],
            "queue entries must carry the playlist item ids, not fresh UUIDs"
        );
    }

    #[tokio::test]
    async fn provider_rewrites_local_sources_to_proxy_urls() {
        let (state, _, task) =
            provider_server::start_provider_server(0, None, "provider-session".into())
                .await
                .expect("provider server");
        let mut song: SongUnit = serde_json::from_value(serde_json::json!({
            "id": "s1",
            "metadata": {"title": "Provider Song"},
            "sources": {
                "audioSources": [{
                    "id": "a1",
                    "origin": {"type": "localFile", "path": "/tmp/provider.mp3"},
                    "priority": 0,
                    "format": "mp3",
                    "sourceType": "audio"
                }]
            },
            "preferences": {}
        }))
        .expect("song unit");

        let mut tokens = std::collections::HashMap::new();
        rewrite_song_sources(&mut song, &state, "http://127.0.0.1:9999", &mut tokens)
            .await
            .expect("rewrite");

        match &song.sources.audio_sources[0].origin {
            SourceOrigin::Remote {
                proxy_url,
                server_url,
                remote_source_id,
            } => {
                assert!(proxy_url.starts_with("http://127.0.0.1:9999/source/"));
                assert_eq!(server_url, "http://127.0.0.1:9999");
                assert_eq!(remote_source_id, "a1");
            }
            other => panic!("expected remote origin, got {other:?}"),
        }
        task.abort();
    }

    #[test]
    fn provider_catalog_chunks_preserve_the_payload() {
        let payload = ProviderPayload {
            device_id: "dev-1".into(),
            device_name: "Phone".into(),
            provider_url: "http://10.0.0.2:19000".into(),
            share_songs: true,
            share_playlists: true,
            songs: (0..450)
                .map(|index| serde_json::json!({"id": format!("s{index}")}))
                .collect(),
            playlists: vec![RoomPlaylist {
                id: "p-1".into(),
                name: "Provided".into(),
                ..Default::default()
            }],
            tags: vec![RoomTag {
                id: "t-1".into(),
                name: "provider-tag".into(),
                tag_type: "user".into(),
                ..Default::default()
            }],
        };
        let chunks = provider_chunks(payload);

        assert_eq!(chunks.len(), 3);
        assert!(chunks.iter().all(|chunk| chunk.total == 3));
        assert!(chunks
            .iter()
            .all(|chunk| chunk.transfer_id == chunks[0].transfer_id));
        assert_eq!(chunks[0].songs.len(), 200);
        assert_eq!(chunks[1].songs.len(), 200);
        assert_eq!(chunks[2].songs.len(), 50);
        assert!(chunks[0].playlists.is_empty());
        assert!(chunks[0].tags.is_empty());
        assert_eq!(chunks[2].playlists.len(), 1);
        assert_eq!(chunks[2].tags.len(), 1);
        assert!(chunks
            .iter()
            .all(|chunk| chunk.provider_url == "http://10.0.0.2:19000"));
    }

    #[test]
    fn next_surviving_song_skips_removed_entries() {
        let items = vec![
            song_item("s1", 0),
            song_item("removed", 1),
            song_item("s3", 2),
            song_item("s4", 3),
        ];
        let valid = HashSet::from(["s1".to_string(), "s3".to_string(), "s4".to_string()]);
        assert_eq!(
            next_surviving_song(&items, "removed", &valid),
            Some("s3".to_string())
        );
        assert_eq!(next_surviving_song(&items, "s4", &valid), None);
    }

    #[test]
    fn room_search_matches_metadata_and_room_tags() {
        let content = RoomContent {
            revision: 1,
            songs: vec![
                serde_json::json!({
                    "id": "s1",
                    "metadata": {"title": "Blue Bird", "artists": ["Artist A"], "album": "X"},
                    "tagIds": ["t1"],
                }),
                serde_json::json!({
                    "id": "s2",
                    "metadata": {"title": "Red Song", "artists": ["Artist B"], "album": "Y"},
                    "tagIds": [],
                }),
            ],
            tags: vec![RoomTag {
                id: "t1".into(),
                name: "anime".into(),
                tag_type: "user".into(),
                ..Default::default()
            }],
            ..Default::default()
        };

        assert_eq!(
            search_content(&content, "blue", true).expect("search"),
            vec!["s1".to_string()]
        );
        assert_eq!(
            search_content(&content, "anime", false).expect("tag search"),
            vec!["s1".to_string()]
        );
        assert_eq!(
            search_content(&content, "red", true).expect("search"),
            vec!["s2".to_string()]
        );
    }

    #[test]
    fn playlist_flattening_guards_cycles() {
        let tag = Tag {
            id: "playlist-1".into(),
            key: None,
            name: "Loop".into(),
            tag_type: TagType::User,
            parent_id: None,
            alias_names: vec![],
            include_children: false,
            is_group: false,
            is_locked: false,
            display_order: 0,
            metadata: Some(metadata_with_items(vec![CollectionItem {
                id: "ref-self".into(),
                item_type: CollectionItemType::TagReference,
                target_id: "playlist-1".into(),
                order: 0,
                inherit_lock: true,
            }])),
        };
        let playlists = build_playlists(&[tag]);
        assert!(playlists[0].items.is_empty());
    }
}
