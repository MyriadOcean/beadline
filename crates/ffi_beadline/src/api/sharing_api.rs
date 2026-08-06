use std::sync::Arc;
use std::sync::OnceLock;

use beadline_sharing::access_code::AccessCodeHash;
use beadline_sharing::protocol::{RoomSettingsBroadcast, SharingMessage};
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
    pub volume: f64,
    pub muted: bool,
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

    // Guest settings changes are applied by the host and broadcast back to
    // guests as `room_settings`. The closure captures nothing (static state).
    let settings_handler = Some(Arc::new(|settings_json: String| {
        update_room_settings_json(settings_json);
        broadcast_room_settings_to_guests();
    }) as Arc<dyn Fn(String) + Send + Sync>);

    let (state, addr, serve_task) = http_server::start_server(
        port,
        device_name,
        thumbnail_dir,
        settings_handler,
    )
    .await
    .map_err(|e| e.to_string())?;

    // Restore persisted room security state into the live server.
    *state.access_code_hash.write().await = load_persisted_access_code();
    *state.default_permissions.write().await = get_room()
        .settings
        .default_participant_permissions;

    let slot = SERVER_STATE.get_or_init(|| Mutex::new(None));
    *slot.lock().unwrap() = Some(state.clone());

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

/// Broadcast the current room settings to all connected guests.
fn broadcast_room_settings_to_guests() {
    let Some(state) = server_state() else {
        return;
    };
    let settings_json = serde_json::to_value(get_room().settings)
        .unwrap_or_else(|_| serde_json::json!({}));
    let msg = SharingMessage::RoomSettingsBroadcast(RoomSettingsBroadcast { settings_json });
    let json = msg.to_json_string();
    let state = state.clone();
    tokio::spawn(async move {
        http_server::broadcast_to_all(&state, &json).await;
    });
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
pub async fn update_server_queue_json(queue_json: String) -> Result<(), String> {
    tracing::info!("[FFI] update_server_queue_json: {} bytes", queue_json.len());
    let state = server_state().ok_or("Server not running")?;
    http_server::update_queue_json(&state, &queue_json).await;
    http_server::broadcast_to_all(&state, &queue_json).await;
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

/// Update the catalog JSON: store it as the canonical snapshot **and**
/// broadcast it to all connected guests (event-driven push on mutation).
pub async fn update_server_catalog_json(catalog_json: String) -> Result<(), String> {
    tracing::info!(
        "[FFI] update_server_catalog_json: {} bytes",
        catalog_json.len()
    );
    let state = server_state().ok_or("Server not running")?;
    *state.catalog_json.write().await = Some(catalog_json.clone());
    http_server::broadcast_to_all(&state, &catalog_json).await;
    Ok(())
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
pub fn get_room() -> Room {
    ROOM_REGISTRY
        .get()
        .and_then(|slot| slot.lock().ok())
        .and_then(|guard| guard.current_room().cloned())
        .unwrap_or_default()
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

    /// Both tests below mutate process-global persistence statics
    /// (`set_room_persist_dir`, the room registry), so they must not run
    /// concurrently with each other.
    static PERSIST_LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());

    #[test]
    fn room_registry_persists_across_restart_and_migrates_legacy() {
        let _guard = PERSIST_LOCK.lock().unwrap();
        // Isolate this test's persistence to a unique temp directory.
        let dir = std::env::temp_dir().join(format!(
            "beadline_room_persist_test_{}",
            std::process::id()
        ));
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
        assert!(
            !legacy_path.exists(),
            "legacy file removed once migrated"
        );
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

    #[tokio::test]
    async fn server_restarts_and_releases_port() {
        // Regression test: `stop_sharing_server` used to be a no-op, so the
        // accept loop kept the port bound and a rapid restart failed with
        // "Only one usage of each socket address ... (os error 10048)".
        let _guard = PERSIST_LOCK.lock().unwrap();
        let dir = std::env::temp_dir().join(format!(
            "beadline_server_restart_test_{}",
            std::process::id()
        ));
        let rooms_path = dir.join("rooms.json");
        let _ = std::fs::create_dir_all(&dir);
        if rooms_path.exists() {
            let _ = std::fs::remove_file(&rooms_path);
        }
        set_room_persist_dir(dir.to_string_lossy().into_owned());
        init_room("room-restart-test".into(), "Restart Room".into());

        // Pin a concrete port so a lingering listener is guaranteed to clash.
        let probe = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let port = probe.local_addr().unwrap().port();
        drop(probe);

        let url1 = start_sharing_server(port, "test".into(), None)
            .await
            .expect("first start");
        assert!(!url1.is_empty());
        stop_sharing_server().expect("stop");

        // The exact failing scenario: immediately re-start on the same port.
        let url2 = start_sharing_server(port, "test".into(), None)
            .await
            .expect("restart on the same port must succeed");
        assert!(!url2.is_empty());
        stop_sharing_server().expect("stop");

        let _ = std::fs::remove_file(&rooms_path);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
