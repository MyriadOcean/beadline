use std::sync::Arc;
use std::time::{Duration, Instant};

use crate::protocol::{Heartbeat, SharingMessage};
use crate::server::http_server::{self, HttpState};

/// Heartbeat interval (10 seconds).
pub const HEARTBEAT_INTERVAL: Duration = Duration::from_secs(10);

/// Sessions that have not been heard from in this long are pruned.
pub const STALE_TIMEOUT: Duration = Duration::from_secs(30);

/// Send periodic heartbeats to all connected clients and prune sessions that
/// stopped responding.
pub async fn run_heartbeat(state: Arc<HttpState>) {
    let mut interval = tokio::time::interval(HEARTBEAT_INTERVAL);
    loop {
        interval.tick().await;
        let hb = SharingMessage::Heartbeat(Heartbeat {
            timestamp: chrono::Utc::now().to_rfc3339(),
        });
        http_server::broadcast_to_all(&state, &hb.to_json_string()).await;
        http_server::prune_stale_sessions(&state, STALE_TIMEOUT).await;
    }
}

/// Record that a session is alive (called on any message from it, including
/// heartbeat acks).
pub async fn touch_session(state: &HttpState, session_token: &str) {
    let sessions = state.sessions.read().await;
    if let Some(session) = sessions.get(session_token) {
        if let Ok(mut guard) = session.last_seen.lock() {
            *guard = Instant::now();
        }
    }
}
