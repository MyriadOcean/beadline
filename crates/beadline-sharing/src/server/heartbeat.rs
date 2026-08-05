use std::sync::Arc;
use std::time::Duration;

use crate::protocol::{Heartbeat, HeartbeatAck, SharingMessage};
use crate::server::http_server::{self, HttpState};

/// Heartbeat interval (10 seconds).
pub const HEARTBEAT_INTERVAL: Duration = Duration::from_secs(10);

/// Send periodic heartbeats to all connected clients.
pub async fn run_heartbeat(state: Arc<HttpState>) {
    let mut interval = tokio::time::interval(HEARTBEAT_INTERVAL);
    loop {
        interval.tick().await;
        let hb = SharingMessage::Heartbeat(Heartbeat {
            timestamp: chrono::Utc::now().to_rfc3339(),
        });
        http_server::broadcast_to_all(&state, &hb.to_json_string()).await;
    }
}

/// Handle an incoming heartbeat ack.
pub fn handle_heartbeat_ack(_msg: HeartbeatAck) {
    // Placeholder for future per-connection stale tracking.
}
