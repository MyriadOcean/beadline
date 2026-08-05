use thiserror::Error;

#[derive(Debug, Error)]
pub enum SharingError {
    #[error("IO error: {0}")]
    Io(#[from] std::io::Error),

    #[error("WebSocket error: {0}")]
    WebSocket(String),

    #[error("Connection denied: {0}")]
    ConnectionDenied(String),

    #[error("Connection timeout")]
    ConnectionTimeout,

    #[error("Server not running")]
    NotRunning,

    #[error("Invalid address: {0}")]
    InvalidAddress(String),

    #[error("Protocol error: {0}")]
    Protocol(String),

    #[error("Session not found: {0}")]
    SessionNotFound(String),

    #[error("Approval timeout for pending connection")]
    ApprovalTimeout,

    #[error("Source proxy error: {0}")]
    SourceProxy(String),
}
