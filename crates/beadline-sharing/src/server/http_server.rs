use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::Arc;

use axum::{
    extract::{Path as AxumPath, State, WebSocketUpgrade},
    extract::ws::{Message as WsMessage},
    http::{HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    routing::get,
    Router,
};
use futures_util::{SinkExt, StreamExt};
use tokio::sync::{broadcast, RwLock};
use tower_http::cors::{Any, CorsLayer};
use uuid::Uuid;

use crate::error::SharingError;
use crate::protocol::SharingMessage;
use crate::server::heartbeat::handle_heartbeat_ack;
use crate::server::session::{ApprovalResult, PendingConnection, Session};
use crate::source_proxy::SourceProxy;

// ---------------------------------------------------------------------------
// Shared state
// ---------------------------------------------------------------------------

/// Shared application state for all HTTP + WS handlers.
pub struct HttpState {
    pub source_proxy: Arc<SourceProxy>,
    pub thumbnail_dir: Option<String>,
    /// Server event bus — pushed to Dart layer for approval/connection events.
    pub event_tx: broadcast::Sender<ServerEvent>,
    /// Incoming message channel — raw JSON from connected clients.
    /// Server pushes here; FFI polls via try_recv.
    pub message_tx: tokio::sync::mpsc::Sender<String>,
    pub message_rx: tokio::sync::Mutex<tokio::sync::mpsc::Receiver<String>>,
    /// Broadcast channel for FRB stream forwarding of client messages.
    pub message_broadcast: broadcast::Sender<String>,
    /// Active sessions keyed by session token.
    pub sessions: Arc<RwLock<HashMap<String, Session>>>,
    /// Pending connections awaiting approval.
    pub pending: Arc<RwLock<HashMap<String, PendingConnection>>>,
    /// Device name of this server (for self-advertisement filtering).
    pub device_name: String,
    /// Server port.
    pub port: u16,
    /// Optional queue state as JSON (sent to new clients on connect).
    pub queue_json: Arc<RwLock<Option<String>>>,
    /// Optional playback state as JSON (sent to new clients on connect).
    pub playback_json: Arc<RwLock<Option<String>>>,
    /// Optional catalog state as JSON (sent to new clients on connect).
    pub catalog_json: Arc<RwLock<Option<String>>>,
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
/// Returns the bound address and shared state handle.
pub async fn start_server(
    port: u16,
    device_name: String,
    thumbnail_dir: Option<String>,
) -> Result<(Arc<HttpState>, SocketAddr), SharingError> {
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
        device_name,
        port,
        queue_json: Arc::new(RwLock::new(None)),
        playback_json: Arc::new(RwLock::new(None)),
        catalog_json: Arc::new(RwLock::new(None)),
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

    tokio::spawn(async move {
        axum::serve(listener, router)
            .await
            .map_err(|e| log::error!("HTTP/WS server error: {}", e))
            .ok();
    });

    Ok((state, bound_addr))
}

// ---------------------------------------------------------------------------
// WebSocket upgrade handler: GET /ws
// ---------------------------------------------------------------------------

async fn ws_upgrade_handler(
    ws: WebSocketUpgrade,
    State(state): State<Arc<HttpState>>,
) -> Response {
    ws.on_upgrade(move |socket| handle_ws_connection(socket, state))
}

/// Handle a new WebSocket connection: handshake → approval flow → session.
async fn handle_ws_connection(
    socket: axum::extract::ws::WebSocket,
    state: Arc<HttpState>,
) {
    let (mut ws_sink, mut ws_source) = socket.split();

    // Wait for handshake request (10s timeout)
    let handshake = match tokio::time::timeout(
        std::time::Duration::from_secs(10),
        ws_source.next(),
    )
    .await
    {
        Ok(Some(Ok(WsMessage::Text(text)))) => {
            match SharingMessage::from_json_str(&text) {
                Some(SharingMessage::HandshakeRequest(hr)) => hr,
                _ => {
                    log::warn!("First message was not HandshakeRequest");
                    return;
                }
            }
        }
        _ => {
            log::warn!("Handshake timeout");
            return;
        }
    };

    // Auto-approve all connections for now.
    // TODO: wire approval dialog via event_tx + oneshot channel

    // Send handshake ack
    let session_token = Uuid::new_v4().to_string();
    let ack = SharingMessage::HandshakeAck(crate::protocol::HandshakeAck {
        session_token: session_token.clone(),
        version: "1.0".into(),
        host_name: state.device_name.clone(),
    });
    let _ = ws_sink.send(WsMessage::Text(ack.to_json_string())).await;

    // Create session
    let ws_sink_arc = Arc::new(tokio::sync::Mutex::new(ws_sink));
    let session = Session {
        session_token: session_token.clone(),
        device_id: handshake.device_id.clone(),
        device_name: handshake.device_name.clone(),
        ws_sink: ws_sink_arc.clone(),
    };

    state.sessions.write().await.insert(session_token.clone(), session);

    let _ = state.event_tx.send(ServerEvent {
        kind: "client_connected".into(),
        session_token: Some(session_token.clone()),
        device_name: Some(handshake.device_name),
        device_id: Some(handshake.device_id),
        ..Default::default()
    });

    // Send initial state to the new client
    if let Some(c) = state.catalog_json.read().await.as_ref() {
        log::info!("[Server] Sending catalog ({} bytes) to new client", c.len());
        let mut sink = ws_sink_arc.lock().await;
        let _ = sink.send(WsMessage::Text(c.clone())).await;
    } else {
        log::warn!("[Server] catalog_json is None — not sending catalog");
    }
    if let Some(q) = state.queue_json.read().await.as_ref() {
        log::info!("[Server] Sending queue_sync ({} bytes) to new client", q.len());
        let mut sink = ws_sink_arc.lock().await;
        let _ = sink.send(WsMessage::Text(q.clone())).await;
    } else {
        log::warn!("[Server] queue_json is None — not sending queue_sync");
    }
    if let Some(p) = state.playback_json.read().await.as_ref() {
        log::info!("[Server] Sending playback_sync ({} bytes) to new client", p.len());
        let mut sink = ws_sink_arc.lock().await;
        let _ = sink.send(WsMessage::Text(p.clone())).await;
    } else {
        log::warn!("[Server] playback_json is None — not sending playback_sync");
    }

    // Read messages until disconnect
    while let Some(msg) = ws_source.next().await {
        match msg {
            Ok(WsMessage::Text(text)) => {
                // Handle heartbeat locally, forward everything else to Dart
                if let Some(SharingMessage::HeartbeatAck(hb)) =
                    SharingMessage::from_json_str(&text)
                {
                    handle_heartbeat_ack(hb);
                } else {
                    println!("[Server] Received client message: {} bytes", text.len());
                    let _ = state.message_tx.try_send(text.clone());
                    let _ = state.message_broadcast.send(text);
                }
            }
            Ok(WsMessage::Close(_)) => break,
            Err(e) => {
                log::warn!("WebSocket error for {}: {}", session_token, e);
                break;
            }
            _ => {}
        }
    }

    // Clean up
    state.sessions.write().await.remove(&session_token);
    let _ = state.event_tx.send(ServerEvent {
        kind: "client_disconnected".into(),
        session_token: Some(session_token),
        ..Default::default()
    });
}

// ---------------------------------------------------------------------------
// Send helpers
// ---------------------------------------------------------------------------

/// Send a JSON message to all connected clients.
pub async fn broadcast_to_all(state: &HttpState, message_json: &str) {
    let sessions = state.sessions.read().await;
    for (token, session) in sessions.iter() {
        if let Err(e) = session.send_message(message_json).await {
            log::warn!("Failed to send to {}: {}", token, e);
        }
    }
}

/// Send a JSON message to all clients except one.
pub async fn broadcast_except(state: &HttpState, exclude_token: &str, message_json: &str) {
    let sessions = state.sessions.read().await;
    for (token, session) in sessions.iter() {
        if token != exclude_token {
            if let Err(e) = session.send_message(message_json).await {
                log::warn!("Failed to send to {}: {}", token, e);
            }
        }
    }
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
async fn read_file_range(
    path: &str,
    start: u64,
    end: u64,
) -> Result<Vec<u8>, std::io::Error> {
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
    (StatusCode::OK, [("content-type", "text/plain")], body.into_bytes()).into_response()
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn test_server_starts_and_stops() {
        let (state, addr) = start_server(0, "test".into(), None).await.unwrap();
        assert!(addr.port() > 0);
        let sessions = get_sessions(&state).await;
        assert!(sessions.is_empty());
    }

    #[tokio::test]
    async fn test_source_proxy_in_server() {
        let (state, _addr) = start_server(0, "test".into(), None).await.unwrap();
        let token = state.source_proxy.generate_proxy_url("/fake/path.mp3", "sess-1").await;
        assert!(state.source_proxy.get_file_path(&token).await.is_some());
        assert!(state.source_proxy.get_file_path("nonexistent").await.is_none());
    }
}
