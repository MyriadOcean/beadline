use futures_util::SinkExt;
use std::sync::Arc;
use tokio::sync::Mutex;

use crate::protocol::HandshakeRequest;

/// A pending connection awaiting approval.
pub struct PendingConnection {
    pub handshake: HandshakeRequest,
    pub approval_tx: Option<tokio::sync::oneshot::Sender<ApprovalResult>>,
}

/// The result of the approval flow.
#[derive(Debug, Clone)]
pub enum ApprovalResult {
    Deny,
    AllowOnce,
    AlwaysAllow,
}

/// An active client session.
pub struct Session {
    pub session_token: String,
    pub device_id: String,
    pub device_name: String,
    /// When this session last sent any message (heartbeat acks included).
    /// Used by the heartbeat janitor to prune stale connections.
    pub last_seen: std::sync::Mutex<std::time::Instant>,
    pub ws_sink: Arc<
        Mutex<
            futures_util::stream::SplitSink<
                axum::extract::ws::WebSocket,
                axum::extract::ws::Message,
            >,
        >,
    >,
}

impl Session {
    /// Send a text message to this client.
    pub async fn send_message(&self, json: &str) -> Result<(), crate::error::SharingError> {
        let mut sink = self.ws_sink.lock().await;
        sink.send(axum::extract::ws::Message::Text(json.to_string().into()))
            .await
            .map_err(|e| crate::error::SharingError::WebSocket(e.to_string()))
    }

    /// Close the WebSocket connection.
    pub async fn send_close(&self) -> Result<(), crate::error::SharingError> {
        let mut sink = self.ws_sink.lock().await;
        sink.send(axum::extract::ws::Message::Close(None))
            .await
            .map_err(|e| crate::error::SharingError::WebSocket(e.to_string()))
    }
}
