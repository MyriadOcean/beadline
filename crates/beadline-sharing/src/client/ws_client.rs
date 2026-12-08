use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::Duration;

use std::sync::Mutex;

use futures_util::{SinkExt, StreamExt};
use tokio::sync::{broadcast, mpsc};
use tokio_tungstenite::{connect_async, tungstenite::Message};

use crate::error::SharingError;
use crate::protocol::{HandshakeRequest, SharingMessage};

/// Configuration for the sharing client.
pub struct ClientConfig {
    pub device_name: String,
    pub device_id: String,
    /// Room access code (credential). Sent once during the handshake.
    pub access_code: Option<String>,
}

/// Connection state exposed to Dart.
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ConnectionState {
    Connecting,
    Connected,
    Reconnecting,
    Disconnected,
}

/// A WebSocket client that connects to a sharing server.
pub struct WsClient {
    /// Channel to send messages to the writer task.
    write_tx: mpsc::Sender<String>,
    /// Incoming messages from the server (reader puts JSON strings here).
    message_tx: broadcast::Sender<String>,
    /// Receiver for incoming messages — wrapped in Mutex for interior mutability.
    message_rx: Mutex<broadcast::Receiver<String>>,
    /// Connection state changes.
    state_tx: broadcast::Sender<ConnectionState>,
    /// Host's device name from handshake.
    host_name: String,
    /// Bounded cache of inbound messages. The server floods the join
    /// snapshot (catalog + queue + playback) immediately after the handshake
    /// — before the FRB bridge has subscribed to this client's channel — so
    /// a broadcast channel alone would drop those frames for late
    /// subscribers. The cache is drained by the first subscriber.
    replay: Arc<tokio::sync::Mutex<VecDeque<String>>>,
    /// Whether [replay] still accepts frames. Cleared by the first drain:
    /// steady-state traffic is delivered live by the broadcast channel, and
    /// retaining the last N frames of it (a catalog frame can be megabytes)
    /// for the life of the connection is pure memory waste.
    replay_active: Arc<AtomicBool>,
}

impl WsClient {
    /// Connect to a server. Returns the client handle.
    pub async fn connect(config: ClientConfig, url: String) -> Result<Arc<Self>, SharingError> {
        let (message_tx, _) = broadcast::channel(256);
        let (state_tx, _) = broadcast::channel(16);

        let _ = state_tx.send(ConnectionState::Connecting);

        let ws_url = if url.starts_with("beadline://") {
            let stripped = url.strip_prefix("beadline://").unwrap_or(&url);
            format!("ws://{stripped}/ws")
        } else if url.starts_with("ws://") || url.starts_with("wss://") {
            if url.ends_with("/ws") {
                url.clone()
            } else {
                format!("{url}/ws")
            }
        } else {
            format!("ws://{url}/ws")
        };

        // Bound the TCP/WebSocket connect as well as the handshake below.
        // Without this a filtered port (e.g. the host's firewall silently
        // dropping SYNs) hangs for the kernel's TCP timeout, leaving the join
        // UI spinning indefinitely.
        let (ws_stream, _) = tokio::time::timeout(Duration::from_secs(10), connect_async(&ws_url))
            .await
            .map_err(|_| SharingError::ConnectionTimeout)?
            .map_err(|e| SharingError::WebSocket(e.to_string()))?;

        let (mut ws_sink, mut ws_source) = ws_stream.split();

        // Send handshake
        let handshake = SharingMessage::HandshakeRequest(HandshakeRequest {
            version: "1.0".into(),
            device_name: config.device_name,
            device_id: config.device_id,
            access_code: config.access_code,
        });
        ws_sink
            .send(Message::Text(handshake.to_json_string().into()))
            .await
            .map_err(|e| SharingError::WebSocket(e.to_string()))?;

        // Wait for handshake response (10s timeout)
        let response = tokio::time::timeout(Duration::from_secs(10), ws_source.next())
            .await
            .map_err(|_| SharingError::ConnectionTimeout)?
            .ok_or_else(|| SharingError::WebSocket("Connection closed during handshake".into()))?
            .map_err(|e| SharingError::WebSocket(e.to_string()))?;

        let (session_token, host_name) = match response {
            Message::Text(text) => match SharingMessage::from_json_str(&text) {
                Some(SharingMessage::HandshakeAck(ack)) => (ack.session_token, ack.host_name),
                Some(SharingMessage::ConnectionDenied(denied)) => {
                    return Err(SharingError::ConnectionDenied(denied.reason));
                }
                _ => {
                    return Err(SharingError::Protocol(
                        "Unexpected handshake response".into(),
                    ));
                }
            },
            _ => {
                return Err(SharingError::Protocol(
                    "Non-text response during handshake".into(),
                ));
            }
        };
        tracing::debug!("sharing: connected to '{host_name}' (session {session_token})");

        let _ = state_tx.send(ConnectionState::Connected);

        // Channel for sending messages to the writer task
        let (write_tx, mut write_rx) = mpsc::channel::<String>(64);

        // Heartbeat acks are generated client-side and go through the same
        // writer channel as everything else.
        let heartbeat_tx = write_tx.clone();

        let replay = Arc::new(tokio::sync::Mutex::new(VecDeque::<String>::new()));

        let replay_active = Arc::new(AtomicBool::new(true));

        let client = Arc::new(Self {
            write_tx,
            message_tx: message_tx.clone(),
            message_rx: Mutex::new(message_tx.subscribe()),
            state_tx: state_tx.clone(),
            host_name,
            replay: replay.clone(),
            replay_active: replay_active.clone(),
        });

        // Spawn writer task — reads from write_rx and writes to ws_sink
        tokio::spawn(async move {
            while let Some(json) = write_rx.recv().await {
                if ws_sink.send(Message::Text(json.into())).await.is_err() {
                    break;
                }
            }
            let _ = ws_sink.close().await;
        });

        // Spawn reader task — reads from ws_source, replies to heartbeats,
        // and forwards everything else to message_tx.
        let msg_tx = message_tx.clone();
        let st_tx = state_tx.clone();
        let replay_reader = replay.clone();
        let replay_active_reader = replay_active.clone();
        tokio::spawn(async move {
            while let Some(msg_result) = ws_source.next().await {
                match msg_result {
                    Ok(Message::Text(text)) => {
                        // Unwrap gzip envelopes before parsing/caching so the
                        // rest of the client (and Dart) sees plain JSON.
                        let text = crate::transport::decode_envelope(&text)
                            .unwrap_or_else(|| text.to_string());
                        let parsed = SharingMessage::from_json_str(&text);
                        if matches!(&parsed, Some(SharingMessage::Heartbeat(_))) {
                            // Liveness: acknowledge so the host can prune
                            // dead sessions.
                            let ack = SharingMessage::HeartbeatAck(crate::protocol::HeartbeatAck {
                                timestamp: chrono::Utc::now().to_rfc3339(),
                            });
                            let _ = heartbeat_tx.send(ack.to_json_string()).await;
                        } else {
                            // The authoritative room content is stored in Rust
                            // so the UI/search read one source (no Dart merge).
                            if let Some(SharingMessage::RoomContent(content)) = &parsed {
                                crate::room_content::set_client_content(content.clone());
                            }
                            // Cache before broadcasting: the join snapshot
                            // (sent by the server right after the handshake)
                            // must survive until the FRB bridge subscribes.
                            // Only until the first drain — after that the
                            // stream is live and retention is just memory.
                            if replay_active_reader.load(Ordering::Relaxed) {
                                let mut guard = replay_reader.lock().await;
                                if guard.len() < 128 {
                                    guard.push_back(text.to_string());
                                }
                            }
                            let _ = msg_tx.send(text.to_string());
                        }
                    }
                    Ok(Message::Close(_)) => {
                        let _ = st_tx.send(ConnectionState::Disconnected);
                        break;
                    }
                    Err(e) => {
                        tracing::warn!("Client read error: {}", e);
                        let _ = st_tx.send(ConnectionState::Disconnected);
                        break;
                    }
                    _ => {}
                }
            }
        });

        Ok(client)
    }

    /// Send a message to the server (large frames are gzip-compressed).
    pub async fn send_message(&self, json: &str) -> Result<(), SharingError> {
        self.write_tx
            .send(crate::transport::maybe_compress(json))
            .await
            .map_err(|_| SharingError::WebSocket("Writer channel closed".into()))
    }

    /// Subscribe to incoming messages from the server.
    pub fn subscribe_messages(&self) -> broadcast::Receiver<String> {
        self.message_tx.subscribe()
    }

    /// Drain the cached inbound messages received before the caller
    /// subscribed (the join snapshot lands during the handshake, which
    /// precedes the FRB stream subscription).
    ///
    /// The cache is closed for new frames after this call: a subscriber now
    /// receives everything live, so continuing to retain steady-state
    /// payloads (catalogs, queues, playback ticks) would be dead weight for
    /// the rest of the connection.
    pub async fn replay_messages(&self) -> Vec<String> {
        self.replay_active.store(false, Ordering::Relaxed);
        let mut guard = self.replay.lock().await;
        guard.drain(..).collect()
    }

    /// Subscribe to connection state changes.
    pub fn subscribe_state(&self) -> broadcast::Receiver<ConnectionState> {
        self.state_tx.subscribe()
    }

    /// Disconnect from the server by dropping the write channel.
    pub fn disconnect(&self) {
        let _ = self.write_tx.try_send(String::new());
    }

    /// Get the host's device name from the handshake.
    pub fn host_name(&self) -> &str {
        &self.host_name
    }

    /// Receive the next message from the server (non-blocking).
    pub fn try_recv_message(&self) -> Option<String> {
        self.message_rx.try_lock().ok()?.try_recv().ok()
    }
}
