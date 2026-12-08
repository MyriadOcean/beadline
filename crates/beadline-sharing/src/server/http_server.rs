use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::Arc;

use axum::{
    extract::ws::Message as WsMessage,
    extract::{Path as AxumPath, State, WebSocketUpgrade},
    http::{HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    routing::get,
    Router,
};
use futures_util::{SinkExt, StreamExt};
use tokio::sync::{broadcast, RwLock};
use tower_http::cors::{Any, CorsLayer};
use uuid::Uuid;

use crate::access_code::AccessCodeHash;
use crate::error::SharingError;
use crate::permissions::is_action_allowed;
use crate::protocol::{ParticipantList, ProviderCatalogChunk, QueueSync, SharingMessage};
use crate::queue_manager::SharedQueueManager;
use crate::room::{GuestContentPolicy, ParticipantPermissions};
use crate::room_content::{HostContent, ProviderPayload, RoomContent};
use crate::server::heartbeat::touch_session;
use crate::server::session::{ApprovalResult, PendingConnection, Session};
use crate::source_proxy::SourceProxy;

use chrono::Utc;

// ---------------------------------------------------------------------------
// Shared state
// ---------------------------------------------------------------------------

/// Shared application state for all HTTP + WS handlers.
pub struct HttpState {
    pub source_proxy: Arc<SourceProxy>,
    pub thumbnail_dir: Option<String>,
    /// Server event bus — pushed to Dart layer for connection events.
    pub event_tx: broadcast::Sender<ServerEvent>,
    /// Incoming message channel — raw JSON from connected clients.
    /// Server pushes here; FFI polls via try_recv.
    pub message_tx: tokio::sync::mpsc::Sender<String>,
    pub message_rx: tokio::sync::Mutex<tokio::sync::mpsc::Receiver<String>>,
    /// Broadcast channel for FRB stream forwarding of client messages.
    pub message_broadcast: broadcast::Sender<String>,
    /// Active sessions keyed by session token.
    pub sessions: Arc<RwLock<HashMap<String, Session>>>,
    /// Pending connections awaiting approval (unused while the access code
    /// is the gate; kept for API compatibility).
    pub pending: Arc<RwLock<HashMap<String, PendingConnection>>>,
    /// Device name of this server (for self-advertisement filtering).
    pub device_name: String,
    /// Server port.
    pub port: u16,
    /// Optional queue state as JSON (sent to new clients on connect).
    pub queue_json: Arc<RwLock<Option<String>>>,
    /// Optional playback state as JSON (sent to new clients on connect).
    pub playback_json: Arc<RwLock<Option<String>>>,
    /// Host's own shareable content (built by the FFI from the local DB).
    pub host_content: Arc<RwLock<Option<HostContent>>>,
    /// Guest-contributed provider catalogs, keyed by device id.
    pub provider_content: Arc<RwLock<HashMap<String, ProviderPayload>>>,
    /// In-flight chunked provider catalog transfers, keyed by device id.
    pub provider_transfers: Arc<RwLock<HashMap<String, ProviderTransfer>>>,
    /// Effective room content (host + allowed providers).
    pub room_content: Arc<RwLock<RoomContent>>,
    /// Canonical parsed view of the queue — activated `SharedQueueManager`.
    pub queue_mgr: Arc<RwLock<SharedQueueManager>>,
    /// Room access code (salted hash only; never the plaintext).
    /// `None` means the room is open.
    pub access_code_hash: Arc<RwLock<Option<AccessCodeHash>>>,
    /// Per-device permission overrides (host pushes via FRB).
    pub permissions: Arc<RwLock<HashMap<String, ParticipantPermissions>>>,
    /// Fallback permissions for devices without an override.
    pub default_permissions: Arc<RwLock<ParticipantPermissions>>,
    /// Host policy for guest-contributed library content.
    pub guest_content_policy: Arc<RwLock<GuestContentPolicy>>,
    /// Invoked on a (permitted) guest `settings_change`; the host applies the
    /// settings and broadcasts `room_settings`.
    pub settings_handler: Option<Arc<dyn Fn(String) + Send + Sync>>,
}

// ---------------------------------------------------------------------------
// Server events
// ---------------------------------------------------------------------------

/// An event emitted by the server to the Dart layer.
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
pub struct ServerEvent {
    pub kind: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub session_token: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub device_name: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub device_id: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub pending_token: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub error: Option<String>,
}

impl Default for ServerEvent {
    fn default() -> Self {
        Self {
            kind: String::new(),
            session_token: None,
            device_name: None,
            device_id: None,
            pending_token: None,
            error: None,
        }
    }
}

/// Active session info exposed to Dart.
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
pub struct SessionInfo {
    pub session_token: String,
    pub device_id: String,
    pub device_name: String,
}

// ---------------------------------------------------------------------------
// Server start
// ---------------------------------------------------------------------------

/// Start the combined HTTP + WebSocket server on a single port.
///
/// Returns the bound address, the shared state handle, and the join handle
/// of the accept loop task (abort it to stop serving and release the port).
///
/// `settings_handler` is invoked with the settings JSON of every (permitted)
/// guest `settings_change` so the host can apply the new settings and
/// broadcast `room_settings`. `None` disables guest settings changes.
pub async fn start_server(
    port: u16,
    device_name: String,
    thumbnail_dir: Option<String>,
    settings_handler: Option<Arc<dyn Fn(String) + Send + Sync>>,
) -> Result<(Arc<HttpState>, SocketAddr, tokio::task::JoinHandle<()>), SharingError> {
    let (event_tx, _) = broadcast::channel(64);
    let (message_tx, message_rx) = tokio::sync::mpsc::channel(256);
    let (message_broadcast, _) = broadcast::channel(256);

    let state = Arc::new(HttpState {
        source_proxy: Arc::new(SourceProxy::new()),
        thumbnail_dir,
        event_tx,
        message_tx,
        message_rx: tokio::sync::Mutex::new(message_rx),
        message_broadcast,
        sessions: Arc::new(RwLock::new(HashMap::new())),
        pending: Arc::new(RwLock::new(HashMap::new())),
        device_name: device_name.clone(),
        port,
        queue_json: Arc::new(RwLock::new(None)),
        playback_json: Arc::new(RwLock::new(None)),
        host_content: Arc::new(RwLock::new(None)),
        provider_content: Arc::new(RwLock::new(HashMap::new())),
        provider_transfers: Arc::new(RwLock::new(HashMap::new())),
        room_content: Arc::new(RwLock::new(RoomContent::default())),
        queue_mgr: Arc::new(RwLock::new(SharedQueueManager::new(device_name))),
        access_code_hash: Arc::new(RwLock::new(None)),
        permissions: Arc::new(RwLock::new(HashMap::new())),
        default_permissions: Arc::new(RwLock::new(ParticipantPermissions::default())),
        guest_content_policy: Arc::new(RwLock::new(GuestContentPolicy::default())),
        settings_handler,
    });

    let router = Router::new()
        .route("/source/{token}", get(serve_source))
        .route("/thumbnail/{hash}", get(serve_thumbnail))
        .route("/ws", get(ws_upgrade_handler))
        .with_state(state.clone())
        .layer(
            CorsLayer::new()
                .allow_origin(Any)
                .allow_methods(Any)
                .allow_headers(Any),
        );

    let addr = SocketAddr::from(([0, 0, 0, 0], port));
    let listener = tokio::net::TcpListener::bind(addr)
        .await
        .map_err(SharingError::Io)?;

    let bound_addr = listener.local_addr().map_err(SharingError::Io)?;

    let serve_task = tokio::spawn(async move {
        axum::serve(listener, router)
            .await
            .map_err(|e| tracing::error!("HTTP/WS server error: {}", e))
            .ok();
    });

    Ok((state, bound_addr, serve_task))
}

// ---------------------------------------------------------------------------
// WebSocket upgrade handler: GET /ws
// ---------------------------------------------------------------------------

async fn ws_upgrade_handler(ws: WebSocketUpgrade, State(state): State<Arc<HttpState>>) -> Response {
    ws.on_upgrade(move |socket| handle_ws_connection(socket, state))
}

/// Handle a new WebSocket connection: handshake → access-code gate → session.
async fn handle_ws_connection(socket: axum::extract::ws::WebSocket, state: Arc<HttpState>) {
    let (mut ws_sink, mut ws_source) = socket.split();

    // Wait for handshake request (10s timeout)
    let handshake =
        match tokio::time::timeout(std::time::Duration::from_secs(10), ws_source.next()).await {
            Ok(Some(Ok(WsMessage::Text(text)))) => match SharingMessage::from_json_str(&text) {
                Some(SharingMessage::HandshakeRequest(hr)) => hr,
                _ => {
                    tracing::warn!("First message was not HandshakeRequest");
                    return;
                }
            },
            _ => {
                tracing::warn!("Handshake timeout");
                return;
            }
        };

    // Access code gate: the code is a credential. Only the salted hash lives
    // in server state; the plaintext is compared here and never stored.
    let expected = state.access_code_hash.read().await.clone();
    if let Some(expected) = expected {
        let provided = handshake.access_code.as_deref().unwrap_or("");
        if !expected.verify(provided) {
            tracing::warn!(
                "[Server] Denying connection from '{}' — wrong access code",
                handshake.device_name
            );
            let denied = SharingMessage::ConnectionDenied(crate::protocol::ConnectionDenied {
                reason: "wrong_code".into(),
            });
            let _ = ws_sink
                .send(WsMessage::Text(denied.to_json_string().into()))
                .await;
            let _ = ws_sink.close().await;
            return;
        }
    }

    // Send handshake ack
    let session_token = Uuid::new_v4().to_string();
    let ack = SharingMessage::HandshakeAck(crate::protocol::HandshakeAck {
        session_token: session_token.clone(),
        version: "1.0".into(),
        host_name: state.device_name.clone(),
    });
    let _ = ws_sink
        .send(WsMessage::Text(ack.to_json_string().into()))
        .await;

    // Create session
    let ws_sink_arc = Arc::new(tokio::sync::Mutex::new(ws_sink));
    let device_id = handshake.device_id.clone();
    let device_name = handshake.device_name.clone();
    let session = Session {
        session_token: session_token.clone(),
        device_id: device_id.clone(),
        device_name: device_name.clone(),
        last_seen: std::sync::Mutex::new(std::time::Instant::now()),
        ws_sink: ws_sink_arc.clone(),
    };

    state
        .sessions
        .write()
        .await
        .insert(session_token.clone(), session);

    let _ = state.event_tx.send(ServerEvent {
        kind: "client_connected".into(),
        session_token: Some(session_token.clone()),
        device_name: Some(device_name.clone()),
        device_id: Some(device_id.clone()),
        ..Default::default()
    });

    // Announce the new participant to everyone (guests + host Dart).
    let joined = SharingMessage::ParticipantJoined(crate::protocol::ParticipantJoined {
        device_id: device_id.clone(),
        device_name: device_name.clone(),
        role: "participant".into(),
    });
    broadcast_to_all_and_host(&state, &joined.to_json_string()).await;

    // One roster build serves both audiences: the existing guests get a
    // roster-replace (guests must not incrementally mutate their list — an
    // async add racing the replace could leave stale grants standing), and
    // the joining device gets its dedicated full list below.
    let participants = build_participant_roster(&state).await;
    let roster = SharingMessage::ParticipantList(ParticipantList {
        participants: participants.clone(),
    });
    broadcast_except(&state, &session_token, &roster.to_json_string()).await;

    // The participant list is the most critical handshake message — it
    // carries the HOST's effective grants (per-device override, else room
    // defaults) that guests resolve permissions from. Send it BEFORE the
    // (potentially enormous) snapshot blobs so a slow catalog/queue copy can
    // never starve or lose it.
    let list = SharingMessage::ParticipantList(ParticipantList { participants });
    {
        let mut sink = ws_sink_arc.lock().await;
        let _ = sink
            .send(WsMessage::Text(list.to_json_string().into()))
            .await;
    }

    // Send the effective room content (possibly empty) so the guest never
    // waits for the first host mutation.
    {
        let content = state.room_content.read().await.clone();
        let msg = SharingMessage::RoomContent(content);
        let mut sink = ws_sink_arc.lock().await;
        let _ = sink
            .send(WsMessage::Text(msg.to_json_string().into()))
            .await;
    }
    if let Some(q) = state.queue_json.read().await.as_ref() {
        tracing::info!(
            "[Server] Sending queue_sync ({} bytes) to new client",
            q.len()
        );
        let mut sink = ws_sink_arc.lock().await;
        let _ = sink.send(WsMessage::Text(q.clone().into())).await;
    } else {
        tracing::warn!("[Server] queue_json is None — not sending queue_sync");
    }
    if let Some(p) = state.playback_json.read().await.as_ref() {
        tracing::info!(
            "[Server] Sending playback_sync ({} bytes) to new client",
            p.len()
        );
        let mut sink = ws_sink_arc.lock().await;
        let _ = sink.send(WsMessage::Text(p.clone().into())).await;
    } else {
        tracing::warn!("[Server] playback_json is None — not sending playback_sync");
    }

    // Read messages until disconnect
    while let Some(msg) = ws_source.next().await {
        match msg {
            Ok(WsMessage::Text(text)) => {
                // Every message proves the session is alive.
                touch_session(&state, &session_token).await;
                dispatch_client_message(&state, &text, &session_token, &device_id, &device_name)
                    .await;
            }
            Ok(WsMessage::Close(_)) => break,
            Err(e) => {
                tracing::warn!("WebSocket error for {}: {}", session_token, e);
                break;
            }
            _ => {}
        }
    }

    // Clean up — only broadcast participant_left if we actually removed the
    // session (the heartbeat janitor may have pruned it already).
    let removed = state.sessions.write().await.remove(&session_token);
    if removed.is_some() {
        let left = SharingMessage::ParticipantLeft(crate::protocol::ParticipantLeft {
            device_id: device_id.clone(),
        });
        broadcast_to_all_and_host(&state, &left.to_json_string()).await;
        // Refresh the roster for the remaining guests so the departed
        // device disappears from their views (roster-replace semantics).
        broadcast_participant_list(&state).await;
    }
    // A departing provider's content and partial transfers leave with it.
    state.provider_transfers.write().await.remove(&device_id);
    remove_provider(&state, &device_id).await;
    let _ = state.event_tx.send(ServerEvent {
        kind: "client_disconnected".into(),
        session_token: Some(session_token),
        ..Default::default()
    });
}

/// Dispatch a single client message: gate by permissions, handle locally,
/// and forward to the host.
async fn dispatch_client_message(
    state: &HttpState,
    text: &str,
    session_token: &str,
    device_id: &str,
    device_name: &str,
) {
    // A client-side disconnect sends an empty frame on purpose; never
    // forward it to the host or other clients (it would fail JSON parsing
    // on the receiving side and spam the logs).
    if text.trim().is_empty() {
        return;
    }
    // Large client frames (provider catalogs/chunks) may be gzip envelopes.
    let decoded = crate::transport::decode_envelope(text);
    let text = decoded.as_deref().unwrap_or(text);
    let Some(message) = SharingMessage::from_json_str(text) else {
        // Unknown/undecodable — forward as-is for forward compatibility.
        let _ = state.message_tx.try_send(text.to_string());
        let _ = state.message_broadcast.send(text.to_string());
        return;
    };

    match message {
        // Heartbeat acks stay server-side (alive tracking only).
        SharingMessage::HeartbeatAck(_) => {}

        // Read requests are answered from the stored state, not forwarded.
        SharingMessage::RoomContentRequest(_) => {
            let content = state.room_content.read().await.clone();
            let msg = SharingMessage::RoomContent(content);
            let _ = send_to_session(state, session_token, &msg.to_json_string()).await;
        }
        SharingMessage::ProviderCatalog(payload) => {
            let perms = permissions_for(state, device_id).await;
            if is_action_allowed(&perms, &SharingMessage::ProviderCatalog(payload.clone())) {
                // A complete catalog supersedes any partial chunked transfer.
                state.provider_transfers.write().await.remove(device_id);
                if payload.songs.is_empty() && payload.playlists.is_empty() {
                    remove_provider(state, device_id).await;
                } else {
                    let mut payload = payload;
                    // The session identity is authoritative, not the wire field.
                    payload.device_id = device_id.to_string();
                    payload.device_name = device_name.to_string();
                    upsert_provider(state, payload).await;
                }
            } else {
                tracing::warn!(
                    "[Server] Dropping provider_catalog from '{}' (permission denied)",
                    device_id
                );
            }
        }
        SharingMessage::ProviderCatalogChunk(chunk) => {
            let perms = permissions_for(state, device_id).await;
            if perms.can_provide_library {
                handle_provider_chunk(state, device_id, device_name, chunk).await;
            } else {
                tracing::warn!(
                    "[Server] Dropping provider_catalog_chunk from '{}' (permission denied)",
                    device_id
                );
            }
        }
        SharingMessage::QueueRequest(_) => {
            if let Some(q) = state.queue_json.read().await.clone() {
                let _ = send_to_session(state, session_token, &q).await;
            }
        }
        SharingMessage::PlaybackRequest(_) => {
            if let Some(p) = state.playback_json.read().await.clone() {
                let _ = send_to_session(state, session_token, &p).await;
            } else {
                // The host has never pushed playback (e.g. a fresh idle
                // host): answer with an explicit empty sync so guests know
                // nothing is playing instead of waiting for the first host
                // playback event.
                let empty = serde_json::json!({
                    "type": "playback_sync",
                    "songUnitId": "",
                    "positionMs": 0,
                    "durationMs": 0,
                    "isPlaying": false,
                    "queueIndex": -1,
                    "timestamp": Utc::now().to_rfc3339(),
                });
                let _ = send_to_session(state, session_token, &empty.to_string()).await;
            }
        }

        // Permission-gated state mutations: gate → apply → forward.
        SharingMessage::QueueChange(qc) => {
            let perms = permissions_for(state, device_id).await;
            if is_action_allowed(&perms, &SharingMessage::QueueChange(qc.clone())) {
                // Keep the canonical parsed view in sync (LWW).
                state.queue_mgr.write().await.apply_remote_change(&qc);
                let _ = state.message_tx.try_send(text.to_string());
                let _ = state.message_broadcast.send(text.to_string());
            } else {
                tracing::warn!(
                    "[Server] Dropping queue_change from '{}' (permission denied)",
                    device_id
                );
            }
        }
        SharingMessage::PlaybackAction(pa) => {
            let perms = permissions_for(state, device_id).await;
            if is_action_allowed(&perms, &SharingMessage::PlaybackAction(pa.clone())) {
                tracing::info!(
                    "[Server] Forwarding playback_action {:?} from '{}'",
                    pa.action,
                    device_id
                );
                let _ = state.message_tx.try_send(text.to_string());
                let _ = state.message_broadcast.send(text.to_string());
            } else {
                tracing::warn!(
                    "[Server] Dropping playback_action from '{}' (permission denied)",
                    device_id
                );
            }
        }
        SharingMessage::SettingsChange(sc) => {
            let perms = permissions_for(state, device_id).await;
            if is_action_allowed(&perms, &SharingMessage::SettingsChange(sc.clone())) {
                // Forward to host Dart…
                let _ = state.message_tx.try_send(text.to_string());
                let _ = state.message_broadcast.send(text.to_string());
                // …and let the host apply + broadcast room_settings.
                if let Some(handler) = &state.settings_handler {
                    handler(sc.settings_json.to_string());
                }
            } else {
                tracing::warn!(
                    "[Server] Dropping settings_change from '{}' (permission denied)",
                    device_id
                );
            }
        }

        // Everything else (session changes, unknown future messages) forwards.
        _ => {
            let _ = state.message_tx.try_send(text.to_string());
            let _ = state.message_broadcast.send(text.to_string());
        }
    }
}

/// Apply the host's guest-content policy to one device's stored permissions.
fn apply_guest_content_policy(
    mut permissions: ParticipantPermissions,
    policy: GuestContentPolicy,
) -> ParticipantPermissions {
    permissions.can_provide_library = match policy {
        GuestContentPolicy::Disabled => false,
        GuestContentPolicy::Enabled => true,
        // The per-device grant is the override value.
        GuestContentPolicy::Custom => permissions.can_provide_library,
    };
    permissions
}

/// Resolve the effective permissions for a device: per-device override, else
/// the room's default participant permissions, then the host policy.
async fn permissions_for(state: &HttpState, device_id: &str) -> ParticipantPermissions {
    let stored = if let Some(p) = state.permissions.read().await.get(device_id) {
        p.clone()
    } else {
        state.default_permissions.read().await.clone()
    };
    let policy = state.guest_content_policy.read().await.clone();
    apply_guest_content_policy(stored, policy)
}

/// Build the participant roster as `participant_list` payload: one entry per
/// session with the device's effective permissions attached.
pub async fn build_participant_roster(state: &HttpState) -> Vec<serde_json::Value> {
    let sessions = get_sessions(state).await;
    let mut roster = Vec::with_capacity(sessions.len());
    for s in sessions {
        let perms = permissions_for(state, &s.device_id).await;
        roster.push(serde_json::json!({
            "deviceId": s.device_id,
            "deviceName": s.device_name,
            "role": "participant",
            "permissions": {
                "canAddToQueue": perms.can_add_to_queue,
                "canViewLibrary": perms.can_view_library,
                "canViewPlaylists": perms.can_view_playlists,
                "canControlPlayback": perms.can_control_playback,
                "canSkip": perms.can_skip,
                "canSeek": perms.can_seek,
                "canRemoveFromQueue": perms.can_remove_from_queue,
                "canRearrangeQueue": perms.can_rearrange_queue,
                "canShuffleQueue": perms.can_shuffle_queue,
                "canUseRemoveAfterPlay": perms.can_use_remove_after_play,
                "canProvideLibrary": perms.can_provide_library,
            },
        }));
    }
    roster
}

/// Broadcast the current roster (with effective permissions) to all sessions.
/// Called after permission changes so live guests re-resolve their grants.
pub async fn broadcast_participant_list(state: &HttpState) {
    let participants = build_participant_roster(state).await;
    let list = SharingMessage::ParticipantList(ParticipantList { participants });
    broadcast_to_all(state, &list.to_json_string()).await;
}

/// Send a JSON message to a specific session.
async fn send_to_session(
    state: &HttpState,
    session_token: &str,
    message_json: &str,
) -> Result<(), SharingError> {
    let payload = crate::transport::maybe_compress(message_json);
    let sessions = state.sessions.read().await;
    match sessions.get(session_token) {
        Some(session) => session.send_message(&payload).await,
        None => Ok(()), // Session already gone; nothing to do.
    }
}

// ---------------------------------------------------------------------------
// Send helpers
// ---------------------------------------------------------------------------

/// Send a JSON message to all connected clients.
pub async fn broadcast_to_all(state: &HttpState, message_json: &str) {
    let payload = crate::transport::maybe_compress(message_json);
    let sessions = state.sessions.read().await;
    for (token, session) in sessions.iter() {
        if let Err(e) = session.send_message(&payload).await {
            tracing::warn!("Failed to send to {}: {}", token, e);
        }
    }
}

/// Send a JSON message to all clients except one.
pub async fn broadcast_except(state: &HttpState, exclude_token: &str, message_json: &str) {
    let payload = crate::transport::maybe_compress(message_json);
    let sessions = state.sessions.read().await;
    for (token, session) in sessions.iter() {
        if token != exclude_token {
            if let Err(e) = session.send_message(&payload).await {
                tracing::warn!("Failed to send to {}: {}", token, e);
            }
        }
    }
}

/// Send a JSON message to all connected clients **and** to the host Dart
/// layer (via the message channels). Used for server-generated events
/// (participant joined/left) and host-visible broadcasts.
pub async fn broadcast_to_all_and_host(state: &HttpState, message_json: &str) {
    broadcast_to_all(state, message_json).await;
    let _ = state.message_tx.try_send(message_json.to_string());
    let _ = state.message_broadcast.send(message_json.to_string());
}

/// Remove sessions that have not sent anything for `timeout` and announce
/// their departure. Called by the heartbeat janitor.
pub async fn prune_stale_sessions(state: &HttpState, timeout: std::time::Duration) {
    let stale: Vec<(String, String)> = {
        let sessions = state.sessions.read().await;
        let now = std::time::Instant::now();
        sessions
            .iter()
            .filter(|(_, s)| {
                s.last_seen
                    .lock()
                    .map(|last_seen| now.duration_since(*last_seen) > timeout)
                    .unwrap_or(false)
            })
            .map(|(token, s)| (token.clone(), s.device_id.clone()))
            .collect()
    };
    for (token, device_id) in stale {
        tracing::warn!(
            "[Server] Pruning stale session {} (no heartbeat ack for {:?})",
            token,
            timeout
        );
        if let Some(session) = state.sessions.write().await.remove(&token) {
            let _ = session.send_close().await;
            let left = SharingMessage::ParticipantLeft(crate::protocol::ParticipantLeft {
                device_id: device_id.clone(),
            });
            broadcast_to_all_and_host(state, &left.to_json_string()).await;
            // Refresh the roster for the remaining guests (roster-replace
            // semantics — same as the connect/disconnect paths).
            broadcast_participant_list(state).await;
            state.provider_transfers.write().await.remove(&device_id);
            remove_provider(state, &device_id).await;
        }
    }
}

// ---------------------------------------------------------------------------
// Chunked provider catalogs
// ---------------------------------------------------------------------------

const PROVIDER_CHUNK_MAX_CHUNKS: u32 = 1024;
const PROVIDER_CHUNK_MAX_SONGS: usize = 1000;
const PROVIDER_CHUNK_MAX_BYTES: usize = 64 * 1024 * 1024;
const PROVIDER_CHUNK_TTL: std::time::Duration = std::time::Duration::from_secs(120);

pub struct ProviderTransfer {
    transfer_id: String,
    total: u32,
    chunks: Vec<Option<ProviderCatalogChunk>>,
    received_count: u32,
    bytes: usize,
    started: std::time::Instant,
}

async fn handle_provider_chunk(
    state: &HttpState,
    device_id: &str,
    device_name: &str,
    chunk: ProviderCatalogChunk,
) {
    if chunk.total == 0
        || chunk.total > PROVIDER_CHUNK_MAX_CHUNKS
        || chunk.index >= chunk.total
        || chunk.songs.len() > PROVIDER_CHUNK_MAX_SONGS
    {
        tracing::warn!(
            "[Server] Dropping invalid provider_catalog_chunk from '{}'",
            device_id
        );
        return;
    }

    let completed = {
        let mut transfers = state.provider_transfers.write().await;
        let restart = transfers
            .get(device_id)
            .map(|transfer| {
                transfer.transfer_id != chunk.transfer_id
                    || transfer.total != chunk.total
                    || transfer.started.elapsed() > PROVIDER_CHUNK_TTL
            })
            .unwrap_or(true);
        if restart {
            transfers.insert(
                device_id.to_string(),
                ProviderTransfer {
                    transfer_id: chunk.transfer_id.clone(),
                    total: chunk.total,
                    chunks: (0..chunk.total).map(|_| None).collect(),
                    received_count: 0,
                    bytes: 0,
                    started: std::time::Instant::now(),
                },
            );
        }

        let Some(transfer) = transfers.get_mut(device_id) else {
            return;
        };
        let index = chunk.index as usize;
        if transfer.chunks[index].is_some() {
            return;
        }
        transfer.bytes += serde_json::to_vec(&chunk)
            .map(|bytes| bytes.len())
            .unwrap_or(0);
        if transfer.bytes > PROVIDER_CHUNK_MAX_BYTES {
            transfers.remove(device_id);
            tracing::warn!(
                "[Server] Provider catalog transfer from '{}' exceeded the size cap",
                device_id
            );
            return;
        }
        transfer.chunks[index] = Some(chunk);
        transfer.received_count += 1;
        if transfer.received_count >= transfer.total {
            transfers.remove(device_id)
        } else {
            None
        }
    };

    let Some(transfer) = completed else {
        return;
    };

    let mut provider_url = String::new();
    let mut share_songs = false;
    let mut share_playlists = false;
    let mut songs = Vec::new();
    let mut playlists = Vec::new();
    let mut tags = Vec::new();
    for chunk in transfer.chunks.into_iter().flatten() {
        if provider_url.is_empty() {
            provider_url = chunk.provider_url;
        }
        share_songs |= chunk.share_songs;
        share_playlists |= chunk.share_playlists;
        songs.extend(chunk.songs);
        playlists.extend(chunk.playlists);
        tags.extend(chunk.tags);
    }

    let payload = ProviderPayload {
        device_id: device_id.to_string(),
        device_name: device_name.to_string(),
        provider_url,
        share_songs,
        share_playlists,
        songs,
        playlists,
        tags,
    };
    if payload.songs.is_empty() && payload.playlists.is_empty() {
        remove_provider(state, device_id).await;
    } else {
        upsert_provider(state, payload).await;
    }
}

// ---------------------------------------------------------------------------
// Room content
// ---------------------------------------------------------------------------

/// Merge the host content and all provider catalogs into the effective room
/// content, bump the revision, store the join snapshot, and broadcast it once.
async fn rebuild_and_broadcast(state: &HttpState) -> RoomContent {
    let (host, providers, revision) = {
        let host = state.host_content.read().await.clone().unwrap_or_default();
        let providers = state.provider_content.read().await.clone();
        let revision = state.room_content.read().await.revision.wrapping_add(1);
        (host, providers, revision)
    };
    let content = crate::room_content::build_content(&host, &providers, revision);
    *state.room_content.write().await = content.clone();
    crate::room_content::publish_revision(content.revision);
    let json = SharingMessage::RoomContent(content.clone()).to_json_string();
    broadcast_to_all(state, &json).await;
    content
}

/// Replace the host's own content and publish the merged snapshot.
pub async fn set_host_content(state: &HttpState, host: HostContent) {
    *state.host_content.write().await = Some(host);
    let _ = rebuild_and_broadcast(state).await;
}

/// Replace one guest's contributed content and publish the merged snapshot.
pub async fn upsert_provider(state: &HttpState, payload: ProviderPayload) {
    state
        .provider_content
        .write()
        .await
        .insert(payload.device_id.clone(), payload);
    let _ = rebuild_and_broadcast(state).await;
}

/// Drop a guest's contributed content (leave, revoke, empty payload).
pub async fn remove_provider(state: &HttpState, device_id: &str) {
    let removed = state.provider_content.write().await.remove(device_id);
    if removed.is_some() {
        let _ = rebuild_and_broadcast(state).await;
    }
}

/// Store a new queue snapshot (canonical host truth) and keep the parsed
/// `SharedQueueManager` view in sync. Also broadcasts the snapshot to all
/// connected clients so guests see host-initiated queue changes live.
pub async fn update_queue_json(state: &HttpState, queue_json: &str) {
    if let Ok(sync) = serde_json::from_str::<QueueSync>(queue_json) {
        let mut mgr = state.queue_mgr.write().await;
        mgr.clear();
        for entry in &sync.entries {
            mgr.add_entry_from_json(entry);
        }
    }
    *state.queue_json.write().await = Some(queue_json.to_string());
    broadcast_to_all(state, queue_json).await;
}

/// Get all active session infos.
pub async fn get_sessions(state: &HttpState) -> Vec<SessionInfo> {
    let sessions = state.sessions.read().await;
    sessions
        .values()
        .map(|s| SessionInfo {
            session_token: s.session_token.clone(),
            device_id: s.device_id.clone(),
            device_name: s.device_name.clone(),
        })
        .collect()
}

/// Approve a pending connection.
pub async fn approve_connection(
    state: &HttpState,
    pending_token: &str,
    result: ApprovalResult,
) -> Result<(), SharingError> {
    let mut pending = state.pending.write().await;
    let conn = pending
        .remove(pending_token)
        .ok_or_else(|| SharingError::SessionNotFound(pending_token.into()))?;
    if let Some(tx) = conn.approval_tx {
        let _ = tx.send(result);
    }
    Ok(())
}

// ---------------------------------------------------------------------------
// HTTP handlers
// ---------------------------------------------------------------------------

/// Serve a file via opaque token with Range request support.
async fn serve_source(
    AxumPath(token): AxumPath<String>,
    State(state): State<Arc<HttpState>>,
    headers: HeaderMap,
) -> Response {
    let file_path = match state.source_proxy.get_file_path(&token).await {
        Some(p) => p,
        None => return StatusCode::NOT_FOUND.into_response(),
    };

    let meta = match tokio::fs::metadata(&file_path).await {
        Ok(m) if m.is_file() => m,
        _ => return StatusCode::NOT_FOUND.into_response(),
    };

    let file_size = meta.len();
    let content_type = SourceProxy::content_type_for_file(&file_path);

    // Range request?
    if let Some(range_val) = headers.get("range").and_then(|v| v.to_str().ok()) {
        match SourceProxy::parse_range_header(range_val, file_size) {
            Some((start, end)) => {
                let content_length = end - start + 1;
                let mut hdrs = HeaderMap::new();
                hdrs.insert("content-type", content_type.parse().unwrap());
                hdrs.insert("content-length", content_length.into());
                hdrs.insert("accept-ranges", "bytes".parse().unwrap());
                hdrs.insert(
                    "content-range",
                    format!("bytes {}-{}/{}", start, end, file_size)
                        .parse()
                        .unwrap(),
                );

                match read_file_range(&file_path, start, end).await {
                    Ok(data) => (StatusCode::PARTIAL_CONTENT, hdrs, data).into_response(),
                    Err(_) => StatusCode::INTERNAL_SERVER_ERROR.into_response(),
                }
            }
            None => {
                let mut hdrs = HeaderMap::new();
                hdrs.insert(
                    "content-range",
                    format!("bytes */{}", file_size).parse().unwrap(),
                );
                (StatusCode::RANGE_NOT_SATISFIABLE, hdrs).into_response()
            }
        }
    } else {
        // Full file
        let mut hdrs = HeaderMap::new();
        hdrs.insert("content-type", content_type.parse().unwrap());
        hdrs.insert("content-length", file_size.into());
        hdrs.insert("accept-ranges", "bytes".parse().unwrap());

        match tokio::fs::read(&file_path).await {
            Ok(data) => (StatusCode::OK, hdrs, data).into_response(),
            Err(_) => StatusCode::INTERNAL_SERVER_ERROR.into_response(),
        }
    }
}

/// Read bytes [start..=end] from a file.
async fn read_file_range(path: &str, start: u64, end: u64) -> Result<Vec<u8>, std::io::Error> {
    use tokio::io::{AsyncReadExt, AsyncSeekExt};
    let mut file = tokio::fs::File::open(path).await?;
    file.seek(std::io::SeekFrom::Start(start)).await?;
    let len = (end - start + 1) as usize;
    let mut buf = vec![0u8; len];
    file.read_exact(&mut buf).await?;
    Ok(buf)
}

/// Serve a cached thumbnail image by its content hash.
async fn serve_thumbnail(
    AxumPath(hash): AxumPath<String>,
    State(state): State<Arc<HttpState>>,
) -> Response {
    let dir = match &state.thumbnail_dir {
        Some(d) => d,
        None => {
            return (
                StatusCode::OK,
                [("content-type", "text/plain")],
                "thumbnail_dir is None".as_bytes().to_vec(),
            )
                .into_response();
        }
    };

    for ext in &["jpg", "jpeg", "png", "webp"] {
        let path = format!("{}/{}.{}", dir, hash, ext);
        if let Ok(meta) = tokio::fs::metadata(&path).await {
            if meta.is_file() {
                let content_type = match *ext {
                    "jpg" | "jpeg" => "image/jpeg",
                    "png" => "image/png",
                    "webp" => "image/webp",
                    _ => "application/octet-stream",
                };

                let mut hdrs = HeaderMap::new();
                hdrs.insert("content-type", content_type.parse().unwrap());
                hdrs.insert("content-length", meta.len().into());

                match tokio::fs::read(&path).await {
                    Ok(data) => return (StatusCode::OK, hdrs, data).into_response(),
                    Err(_) => return StatusCode::INTERNAL_SERVER_ERROR.into_response(),
                }
            }
        }
    }

    // Return path info for debugging
    let body = format!("Not found: dir={}, hash={}", dir, hash);
    (
        StatusCode::OK,
        [("content-type", "text/plain")],
        body.into_bytes(),
    )
        .into_response()
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn guest_content_policy_derives_the_provide_grant() {
        let base = ParticipantPermissions::default();
        assert!(
            !apply_guest_content_policy(base.clone(), GuestContentPolicy::Disabled)
                .can_provide_library
        );
        assert!(
            apply_guest_content_policy(base.clone(), GuestContentPolicy::Enabled)
                .can_provide_library
        );
        assert!(
            !apply_guest_content_policy(base.clone(), GuestContentPolicy::Custom)
                .can_provide_library
        );

        let mut granted = base;
        granted.can_provide_library = true;
        assert!(
            apply_guest_content_policy(granted, GuestContentPolicy::Custom).can_provide_library
        );
    }

    #[tokio::test]
    async fn test_server_starts_and_stops() {
        let (state, addr, task) = start_server(0, "test".into(), None, None).await.unwrap();
        assert!(addr.port() > 0);
        let sessions = get_sessions(&state).await;
        assert!(sessions.is_empty());
        // The serve task must be abortable so a restart can release the port.
        task.abort();
        assert!(task.await.is_err(), "aborted task completes with JoinError");
    }

    #[tokio::test]
    async fn test_source_proxy_in_server() {
        let (state, _addr, task) = start_server(0, "test".into(), None, None).await.unwrap();
        let token = state
            .source_proxy
            .generate_proxy_url("/fake/path.mp3", "sess-1")
            .await;
        assert!(state.source_proxy.get_file_path(&token).await.is_some());
        assert!(state
            .source_proxy
            .get_file_path("nonexistent")
            .await
            .is_none());
        task.abort();
    }

    /// HTTP-level behavior of the `/source/{token}` handler: status codes,
    /// headers, byte-exact bodies and Range semantics (the behavior the
    /// retired Dart-side proxy tests used to assert).
    #[tokio::test]
    async fn test_serve_source_statuses_range_and_content_type() {
        let (state, _addr, task) = start_server(0, "test".into(), None, None).await.unwrap();

        // Stream a real file: 16 deterministic bytes.
        let file_path =
            std::env::temp_dir().join(format!("beadline_serve_source_{}.mp3", Uuid::new_v4()));
        let content: &[u8] = b"0123456789ABCDEF";
        tokio::fs::write(&file_path, content).await.unwrap();
        let file_str = file_path.to_string_lossy().to_string();

        let token = state
            .source_proxy
            .generate_proxy_url(&file_str, "sess-1")
            .await;

        // 200: full file with headers and byte-identical body.
        let resp = serve_source(
            AxumPath(token.clone()),
            State(state.clone()),
            HeaderMap::new(),
        )
        .await;
        assert_eq!(resp.status(), StatusCode::OK);
        assert_eq!(resp.headers().get("content-type").unwrap(), "audio/mpeg");
        assert_eq!(resp.headers().get("accept-ranges").unwrap(), "bytes");
        assert_eq!(resp.headers().get("content-length").unwrap(), "16");
        let body = axum::body::to_bytes(resp.into_body(), usize::MAX)
            .await
            .unwrap();
        assert_eq!(body.as_ref(), content);

        // 206: explicit byte range.
        let mut headers = HeaderMap::new();
        headers.insert("range", "bytes=0-3".parse().unwrap());
        let resp = serve_source(AxumPath(token.clone()), State(state.clone()), headers).await;
        assert_eq!(resp.status(), StatusCode::PARTIAL_CONTENT);
        assert_eq!(resp.headers().get("content-range").unwrap(), "bytes 0-3/16");
        assert_eq!(resp.headers().get("accept-ranges").unwrap(), "bytes");
        let body = axum::body::to_bytes(resp.into_body(), usize::MAX)
            .await
            .unwrap();
        assert_eq!(body.as_ref(), &b"0123"[..]);

        // 206: open-ended range (offset to end).
        let mut headers = HeaderMap::new();
        headers.insert("range", "bytes=12-".parse().unwrap());
        let resp = serve_source(AxumPath(token.clone()), State(state.clone()), headers).await;
        assert_eq!(resp.status(), StatusCode::PARTIAL_CONTENT);
        let body = axum::body::to_bytes(resp.into_body(), usize::MAX)
            .await
            .unwrap();
        assert_eq!(body.as_ref(), &b"CDEF"[..]);

        // 206: suffix range (last N bytes).
        let mut headers = HeaderMap::new();
        headers.insert("range", "bytes=-4".parse().unwrap());
        let resp = serve_source(AxumPath(token.clone()), State(state.clone()), headers).await;
        assert_eq!(resp.status(), StatusCode::PARTIAL_CONTENT);
        let body = axum::body::to_bytes(resp.into_body(), usize::MAX)
            .await
            .unwrap();
        assert_eq!(body.as_ref(), &b"CDEF"[..]);

        // 416: malformed range.
        let mut headers = HeaderMap::new();
        headers.insert("range", "not-a-range".parse().unwrap());
        let resp = serve_source(AxumPath(token.clone()), State(state.clone()), headers).await;
        assert_eq!(resp.status(), StatusCode::RANGE_NOT_SATISFIABLE);

        // 416: multi-range is not supported.
        let mut headers = HeaderMap::new();
        headers.insert("range", "bytes=0-1,4-5".parse().unwrap());
        let resp = serve_source(AxumPath(token.clone()), State(state.clone()), headers).await;
        assert_eq!(resp.status(), StatusCode::RANGE_NOT_SATISFIABLE);
        assert_eq!(resp.headers().get("content-range").unwrap(), "bytes */16");

        // 404: unknown token.
        let resp = serve_source(
            AxumPath("no-such-token".to_string()),
            State(state.clone()),
            HeaderMap::new(),
        )
        .await;
        assert_eq!(resp.status(), StatusCode::NOT_FOUND);

        // 404: valid token whose file no longer exists.
        let ghost = state
            .source_proxy
            .generate_proxy_url("/definitely/missing/file.mp4", "sess-1")
            .await;
        let resp = serve_source(AxumPath(ghost), State(state.clone()), HeaderMap::new()).await;
        assert_eq!(resp.status(), StatusCode::NOT_FOUND);

        // Content-type mapping for video.
        let video_path =
            std::env::temp_dir().join(format!("beadline_serve_source_{}.mp4", Uuid::new_v4()));
        tokio::fs::write(&video_path, b"mp4-bytes").await.unwrap();
        let video_token = state
            .source_proxy
            .generate_proxy_url(&video_path.to_string_lossy(), "sess-1")
            .await;
        let resp = serve_source(
            AxumPath(video_token),
            State(state.clone()),
            HeaderMap::new(),
        )
        .await;
        assert_eq!(resp.status(), StatusCode::OK);
        assert_eq!(resp.headers().get("content-type").unwrap(), "video/mp4");

        // Tokens are distinct per session and session-scoped for access.
        let t1 = state
            .source_proxy
            .generate_proxy_url(&file_str, "sess-A")
            .await;
        let t2 = state
            .source_proxy
            .generate_proxy_url(&file_str, "sess-B")
            .await;
        assert_ne!(t1, t2);
        assert!(state
            .source_proxy
            .validate_access(&t1, "sess-A")
            .await
            .is_some());
        assert!(state
            .source_proxy
            .validate_access(&t1, "sess-B")
            .await
            .is_none());

        let _ = tokio::fs::remove_file(&file_path).await;
        let _ = tokio::fs::remove_file(&video_path).await;
        task.abort();
    }
}
