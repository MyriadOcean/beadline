//! WebSocket server module.
//!
//! The actual implementation lives in `http_server.rs` which uses Axum
//! to serve HTTP endpoints AND WebSocket upgrades on the same port.
//! This module re-exports the public API for backwards compatibility.

pub use super::http_server::{
    approve_connection, broadcast_except, broadcast_to_all, get_sessions, start_server, HttpState,
    ServerEvent, SessionInfo,
};

// Re-export the old WsServer type alias for any code that references it.
pub type WsServer = HttpState;
