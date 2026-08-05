use std::sync::Arc;
use std::sync::OnceLock;

use beadline_sharing::queue_manager::SharedQueueManager;
use beadline_sharing::server::http_server::{self, HttpState};
use tokio::sync::broadcast;

// Re-export types so FRB-generated code can reference them
pub use beadline_sharing::queue_manager::{SharedQueueEntry, SharedQueueState};
pub use beadline_sharing::room::{
    ActiveRoomState, DisplayMode, LyricsMode, ParticipantPermissions, PlaybackDeviceRouting,
    PlaybackRoutingMode, Room, RoomParticipant, RoomRole, RoomSettings,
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

static SERVER_STATE: OnceLock<Arc<HttpState>> = OnceLock::new();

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
    let (state, addr) = http_server::start_server(port, device_name, thumbnail_dir)
        .await
        .map_err(|e| e.to_string())?;

    let _ = SERVER_STATE.set(state.clone());

    Ok(format!("beadline://{}:{}", addr.ip(), addr.port()))
}

/// Stop the sharing server.
pub fn stop_sharing_server() -> Result<(), String> {
    // OnceLock doesn't support clearing, but we can set it to a dummy.
    // In practice, the server shutdown is handled by dropping the Arc.
    Ok(())
}

/// Get the beadline:// URL of the running server.
pub fn get_server_url() -> Option<String> {
    SERVER_STATE.get().map(|s| {
        // The URL is constructed at startup; we store it in state
        // For now, return the bound address
        format!("beadline://127.0.0.1:{}", s.port)
    })
}

/// Broadcast a JSON message to all connected clients.
pub async fn broadcast_to_clients(message_json: String) -> Result<(), String> {
    let state = SERVER_STATE.get().ok_or("Server not running")?;
    http_server::broadcast_to_all(state, &message_json).await;
    Ok(())
}

/// Broadcast a JSON message to all clients except one.
pub async fn broadcast_except_client(
    exclude_token: String,
    message_json: String,
) -> Result<(), String> {
    let state = SERVER_STATE.get().ok_or("Server not running")?;
    http_server::broadcast_except(state, &exclude_token, &message_json).await;
    Ok(())
}

/// Update the queue state JSON (sent to new clients on connect).
pub async fn update_server_queue_json(queue_json: String) -> Result<(), String> {
    log::info!("[FFI] update_server_queue_json: {} bytes", queue_json.len());
    let state = SERVER_STATE.get().ok_or("Server not running")?;
    *state.queue_json.write().await = Some(queue_json);
    Ok(())
}

/// Update the playback state JSON (sent to new clients on connect).
pub async fn update_server_playback_json(playback_json: String) -> Result<(), String> {
    log::info!(
        "[FFI] update_server_playback_json: {} bytes",
        playback_json.len()
    );
    let state = SERVER_STATE.get().ok_or("Server not running")?;
    *state.playback_json.write().await = Some(playback_json);
    Ok(())
}

/// Update the catalog JSON (sent to new clients on connect).
pub async fn update_server_catalog_json(catalog_json: String) -> Result<(), String> {
    log::info!(
        "[FFI] update_server_catalog_json: {} bytes",
        catalog_json.len()
    );
    let state = SERVER_STATE.get().ok_or("Server not running")?;
    *state.catalog_json.write().await = Some(catalog_json);
    Ok(())
}

/// Approve a pending connection.
pub async fn approve_pending_connection(
    pending_token: String,
    allow_always: bool,
) -> Result<(), String> {
    let state = SERVER_STATE.get().ok_or("Server not running")?;
    let result = if allow_always {
        beadline_sharing::server::session::ApprovalResult::AlwaysAllow
    } else {
        beadline_sharing::server::session::ApprovalResult::AllowOnce
    };
    http_server::approve_connection(state, &pending_token, result)
        .await
        .map_err(|e| e.to_string())
}

/// Deny a pending connection.
pub async fn deny_pending_connection(pending_token: String, _reason: String) -> Result<(), String> {
    let state = SERVER_STATE.get().ok_or("Server not running")?;
    http_server::approve_connection(
        state,
        &pending_token,
        beadline_sharing::server::session::ApprovalResult::Deny,
    )
    .await
    .map_err(|e| e.to_string())
}

/// Get info about all active sessions.
pub async fn get_active_sessions_json() -> Result<String, String> {
    let state = SERVER_STATE.get().ok_or("Server not running")?;
    let sessions = http_server::get_sessions(state).await;
    serde_json::to_string(&sessions).map_err(|e| e.to_string())
}

/// Poll the next incoming message from a client.
/// Returns the raw JSON string, or empty if none available.
pub async fn poll_server_message() -> String {
    let result = SERVER_STATE.get().and_then(|state| {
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
    let state = match SERVER_STATE.get() {
        Some(s) => s.clone(),
        None => return,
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
    let state = SERVER_STATE.get().ok_or("Server not running")?;
    let token = state
        .source_proxy
        .generate_proxy_url(&file_path, &session_token)
        .await;
    let ip = resolve_local_ip();
    Ok(format!("http://{}:{}/source/{}", ip, state.port, token))
}

/// Revoke all proxy tokens for a session.
pub async fn revoke_session_tokens(session_token: String) -> Result<(), String> {
    let state = SERVER_STATE.get().ok_or("Server not running")?;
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
pub async fn connect_to_sharing_server(
    url: String,
    device_name: String,
    device_id: String,
) -> Result<(), String> {
    let config = ClientConfig {
        device_name,
        device_id,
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
            log::debug!("[FFI] poll_client_message: got {} bytes", msg.len());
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
// Queue Manager API
// ---------------------------------------------------------------------------

static QUEUE_MANAGER: OnceLock<Mutex<Option<SharedQueueManager>>> = OnceLock::new();

/// Initialize the shared queue manager.
pub fn init_queue_manager(device_name: String) {
    let mgr = SharedQueueManager::new(device_name);
    let slot = QUEUE_MANAGER.get_or_init(|| Mutex::new(None));
    *slot.lock().unwrap() = Some(mgr);
}

/// Get the current shared queue state as JSON.
pub fn get_queue_state_json() -> String {
    let result = QUEUE_MANAGER
        .get()
        .and_then(|slot| slot.lock().ok())
        .and_then(|guard| {
            guard
                .as_ref()
                .map(|mgr| serde_json::to_string(mgr.state()).unwrap_or_default())
        });
    result.unwrap_or_default()
}

/// Clear the shared queue.
pub fn clear_queue() {
    if let Some(slot) = QUEUE_MANAGER.get() {
        if let Ok(mut guard) = slot.lock() {
            if let Some(mgr) = guard.as_mut() {
                mgr.clear();
            }
        }
    }
}

/// Add an entry from JSON (used for QueueSync).
pub fn add_queue_entry_from_json(json: String) {
    let value: serde_json::Value = match serde_json::from_str(&json) {
        Ok(v) => v,
        Err(_) => return,
    };
    if let Some(slot) = QUEUE_MANAGER.get() {
        if let Ok(mut guard) = slot.lock() {
            if let Some(mgr) = guard.as_mut() {
                mgr.add_entry_from_json(&value);
            }
        }
    }
}

/// Add a song unit to the shared queue.
pub fn add_to_shared_queue(song_unit_id: String, added_by_user_id: String, id: String) {
    if let Some(slot) = QUEUE_MANAGER.get() {
        if let Ok(mut guard) = slot.lock() {
            if let Some(mgr) = guard.as_mut() {
                mgr.add_to_queue(song_unit_id, added_by_user_id, id);
            }
        }
    }
}

/// Remove an entry from the shared queue.
pub fn remove_from_shared_queue(entry_id: String) {
    if let Some(slot) = QUEUE_MANAGER.get() {
        if let Ok(mut guard) = slot.lock() {
            if let Some(mgr) = guard.as_mut() {
                mgr.remove_from_queue(&entry_id);
            }
        }
    }
}

/// Reorder the shared queue.
pub fn reorder_shared_queue(entry_ids: Vec<String>) {
    if let Some(slot) = QUEUE_MANAGER.get() {
        if let Ok(mut guard) = slot.lock() {
            if let Some(mgr) = guard.as_mut() {
                mgr.reorder(&entry_ids);
            }
        }
    }
}

/// Apply a remote queue change (JSON string).
pub fn apply_remote_queue_change(change_json: String) {
    let change: beadline_sharing::protocol::QueueChange = match serde_json::from_str(&change_json) {
        Ok(c) => c,
        Err(_) => return,
    };
    if let Some(slot) = QUEUE_MANAGER.get() {
        if let Ok(mut guard) = slot.lock() {
            if let Some(mgr) = guard.as_mut() {
                mgr.apply_remote_change(&change);
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Room State API — ALL room logic lives here
// ---------------------------------------------------------------------------

static ROOM: OnceLock<Mutex<Option<Room>>> = OnceLock::new();
static ROOM_BROADCAST: OnceLock<broadcast::Sender<Room>> = OnceLock::new();
static ROOM_PERSIST_DIR: OnceLock<String> = OnceLock::new();

fn broadcast_room(room: &Room) {
    if let Some(tx) = ROOM_BROADCAST.get() {
        let _ = tx.send(room.clone());
    }
}

/// Configure the directory where the room is persisted so room settings
/// survive app restarts. Called once at startup before the room is
/// initialized. When unset, the room stays in-memory only.
pub fn set_room_persist_dir(dir: String) {
    let _ = ROOM_PERSIST_DIR.set(dir);
}

fn room_persist_path() -> Option<std::path::PathBuf> {
    let dir = ROOM_PERSIST_DIR.get()?;
    Some(std::path::Path::new(dir).join("room.json"))
}

/// Load the room persisted by a previous session, if any.
fn load_persisted_room() -> Option<Room> {
    let path = room_persist_path()?;
    let raw = std::fs::read_to_string(path).ok()?;
    serde_json::from_str(&raw).ok()
}

/// Persist the current room so settings survive restarts.
fn save_room(room: &Room) {
    if let Some(dir) = ROOM_PERSIST_DIR.get() {
        let path = std::path::Path::new(dir).join("room.json");
        if let Some(parent) = path.parent() {
            let _ = std::fs::create_dir_all(parent);
        }
        if let Ok(json) = serde_json::to_string(room) {
            let _ = std::fs::write(path, json);
        }
    }
}

/// Initialize the room state.
pub fn init_room(id: String, name: String) {
    // Restore the persisted room (settings survive restarts), but always
    // start a fresh session: new id/name, not sharing, no port.
    let room = match load_persisted_room() {
        Some(mut persisted) => {
            persisted.id = id;
            persisted.name = name;
            persisted.is_shared = false;
            persisted.port = None;
            persisted
        }
        None => Room {
            id,
            name,
            ..Default::default()
        },
    };
    let slot = ROOM.get_or_init(|| Mutex::new(None));
    *slot.lock().unwrap() = Some(room.clone());
    broadcast_room(&room);
    save_room(&room);
}

/// Get the current room.
pub fn get_room() -> Room {
    ROOM.get()
        .and_then(|slot| slot.lock().ok())
        .and_then(|guard| guard.clone())
        .unwrap_or_default()
}

/// Update the room settings.
pub fn update_room_settings(settings: RoomSettings) {
    if let Some(slot) = ROOM.get() {
        if let Ok(mut guard) = slot.lock() {
            if let Some(room) = guard.as_mut() {
                room.settings = settings;
                broadcast_room(room);
                update_active_room(room.clone());
                save_room(room);
            }
        }
    }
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
    if let Some(slot) = ROOM.get() {
        if let Ok(mut guard) = slot.lock() {
            if let Some(room) = guard.as_mut() {
                room.name = name;
                broadcast_room(room);
                update_active_room(room.clone());
                save_room(room);
            }
        }
    }
}

/// Set room shared state.
pub fn set_room_shared(is_shared: bool) {
    if let Some(slot) = ROOM.get() {
        if let Ok(mut guard) = slot.lock() {
            if let Some(room) = guard.as_mut() {
                room.is_shared = is_shared;
                broadcast_room(room);
                update_active_room(room.clone());
                save_room(room);
            }
        }
    }
}

/// Set room port.
pub fn set_room_port(port: Option<u16>) {
    if let Some(slot) = ROOM.get() {
        if let Ok(mut guard) = slot.lock() {
            if let Some(room) = guard.as_mut() {
                room.port = port;
                broadcast_room(room);
                update_active_room(room.clone());
                save_room(room);
            }
        }
    }
}

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------
// Individual setting setters — eliminate Dart copyWith boilerplate
// ---------------------------------------------------------------------------

macro_rules! set_room_setting {
    ($setter:ident, $field:ident, $type:ty) => {
        pub fn $setter(value: $type) {
            if let Some(slot) = ROOM.get() {
                if let Ok(mut guard) = slot.lock() {
                    if let Some(room) = guard.as_mut() {
                        room.settings.$field = value;
                        broadcast_room(room);
                        update_active_room(room.clone());
                        save_room(room);
                    }
                }
            }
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
    if let Some(slot) = ROOM.get() {
        if let Ok(mut guard) = slot.lock() {
            if let Some(room) = guard.as_mut() {
                room.settings.playback_device_routing = PlaybackDeviceRouting {
                    mode,
                    custom_device_ids,
                };
                broadcast_room(room);
                update_active_room(room.clone());
                save_room(room);
            }
        }
    }
}

/// Set default participant permissions.
pub fn set_default_participant_permissions(permissions: ParticipantPermissions) {
    if let Some(slot) = ROOM.get() {
        if let Ok(mut guard) = slot.lock() {
            if let Some(room) = guard.as_mut() {
                room.settings.default_participant_permissions = permissions;
                broadcast_room(room);
                update_active_room(room.clone());
                save_room(room);
            }
        }
    }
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
// Helpers
// ---------------------------------------------------------------------------

fn resolve_local_ip() -> String {
    if let Ok(ip) = local_ip_address::local_ip() {
        return ip.to_string();
    }
    "127.0.0.1".into()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn room_settings_are_persisted_across_restart() {
        // Isolate this test's persistence to a unique temp directory.
        let dir = std::env::temp_dir().join(format!(
            "beadline_room_persist_test_{}",
            std::process::id()
        ));
        let path = dir.join("room.json");
        if path.exists() {
            let _ = std::fs::remove_file(&path);
        }
        set_room_persist_dir(dir.to_string_lossy().into_owned());

        // First "session": join a room, then change the room-wide settings.
        init_room("room-a".into(), "Session A".into());
        update_room_settings(RoomSettings {
            lyrics_mode: LyricsMode::Screen,
            display_mode: DisplayMode::ImageOnly,
            audio_mode: "accompaniment".into(),
            ..Default::default()
        });
        assert!(path.exists(), "room.json should be written after settings change");

        // Second "session": fresh process-equivalent — new id/name, but the
        // persisted settings must survive.
        init_room("room-b".into(), "Session B".into());
        let restored = get_room();
        assert_eq!(restored.id, "room-b", "room id resets every session");
        assert_eq!(restored.name, "Session B");
        assert!(!restored.is_shared, "sharing state resets every session");
        assert!(restored.port.is_none(), "port resets every session");
        assert_eq!(
            restored.settings.lyrics_mode, LyricsMode::Screen,
            "lyrics mode must persist across restart"
        );
        assert_eq!(
            restored.settings.display_mode, DisplayMode::ImageOnly,
            "display mode must persist across restart"
        );
        assert_eq!(
            restored.settings.audio_mode, "accompaniment",
            "audio mode must persist across restart"
        );

        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
