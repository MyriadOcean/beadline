//! Minimal HTTP server a guest runs to contribute local sources to a room.
//!
//! Only two routes exist: tokenized `/source/{token}` streaming (with Range
//! support) and `/thumbnail/{hash}`. There is no WebSocket, heartbeat, room
//! state, or discovery here — the guest remains a normal room client.

use std::net::SocketAddr;
use std::path::PathBuf;
use std::sync::Arc;

use axum::{
    extract::{Path as AxumPath, State},
    http::{HeaderMap, StatusCode},
    response::{IntoResponse, Response},
    routing::get,
    Router,
};
use tower_http::cors::{Any, CorsLayer};

use crate::error::SharingError;
use crate::source_proxy::SourceProxy;

#[derive(Clone)]
pub struct ProviderState {
    pub source_proxy: Arc<SourceProxy>,
    pub thumbnail_dir: Option<PathBuf>,
    /// Session the proxy tokens belong to; revoked when the provider stops.
    pub session_id: String,
}

/// Start the provider HTTP server and return its state, bound address, and
/// serving task.
pub async fn start_provider_server(
    port: u16,
    thumbnail_dir: Option<String>,
    session_id: String,
) -> Result<(Arc<ProviderState>, SocketAddr, tokio::task::JoinHandle<()>), SharingError> {
    let state = Arc::new(ProviderState {
        source_proxy: Arc::new(SourceProxy::new()),
        thumbnail_dir: thumbnail_dir.map(PathBuf::from),
        session_id,
    });

    let router = Router::new()
        .route("/source/{token}", get(serve_source))
        .route("/thumbnail/{hash}", get(serve_thumbnail))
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

    let task = tokio::spawn(async move {
        if let Err(error) = axum::serve(listener, router).await {
            tracing::warn!("[ProviderServer] stopped: {error}");
        }
    });

    Ok((state, bound_addr, task))
}

async fn serve_source(
    AxumPath(token): AxumPath<String>,
    State(state): State<Arc<ProviderState>>,
    headers: HeaderMap,
) -> Response {
    let file_path = match state.source_proxy.get_file_path(&token).await {
        Some(path) => path,
        None => return StatusCode::NOT_FOUND.into_response(),
    };

    let meta = match tokio::fs::metadata(&file_path).await {
        Ok(meta) if meta.is_file() => meta,
        _ => return StatusCode::NOT_FOUND.into_response(),
    };

    let file_size = meta.len();
    let content_type = SourceProxy::content_type_for_file(&file_path);

    if let Some(range_val) = headers.get("range").and_then(|value| value.to_str().ok()) {
        match SourceProxy::parse_range_header(range_val, file_size) {
            Some((start, end)) => {
                let content_length = end - start + 1;
                let mut response_headers = HeaderMap::new();
                response_headers.insert("content-type", content_type.parse().unwrap());
                response_headers.insert("content-length", content_length.into());
                response_headers.insert("accept-ranges", "bytes".parse().unwrap());
                response_headers.insert(
                    "content-range",
                    format!("bytes {start}-{end}/{file_size}").parse().unwrap(),
                );

                match read_file_range(&file_path, start, end).await {
                    Ok(data) => {
                        (StatusCode::PARTIAL_CONTENT, response_headers, data).into_response()
                    }
                    Err(_) => StatusCode::INTERNAL_SERVER_ERROR.into_response(),
                }
            }
            None => {
                let mut response_headers = HeaderMap::new();
                response_headers.insert(
                    "content-range",
                    format!("bytes */{file_size}").parse().unwrap(),
                );
                (StatusCode::RANGE_NOT_SATISFIABLE, response_headers).into_response()
            }
        }
    } else {
        let mut response_headers = HeaderMap::new();
        response_headers.insert("content-type", content_type.parse().unwrap());
        response_headers.insert("content-length", file_size.into());
        response_headers.insert("accept-ranges", "bytes".parse().unwrap());

        match tokio::fs::read(&file_path).await {
            Ok(data) => (StatusCode::OK, response_headers, data).into_response(),
            Err(_) => StatusCode::INTERNAL_SERVER_ERROR.into_response(),
        }
    }
}

async fn read_file_range(path: &str, start: u64, end: u64) -> Result<Vec<u8>, std::io::Error> {
    use tokio::io::{AsyncReadExt, AsyncSeekExt};
    let mut file = tokio::fs::File::open(path).await?;
    file.seek(std::io::SeekFrom::Start(start)).await?;
    let len = (end - start + 1) as usize;
    let mut buf = vec![0u8; len];
    file.read_exact(&mut buf).await?;
    Ok(buf)
}

async fn serve_thumbnail(
    AxumPath(hash): AxumPath<String>,
    State(state): State<Arc<ProviderState>>,
) -> Response {
    let Some(dir) = &state.thumbnail_dir else {
        return StatusCode::NOT_FOUND.into_response();
    };

    for ext in &["jpg", "jpeg", "png", "webp"] {
        let path = dir.join(format!("{hash}.{ext}"));
        if let Ok(meta) = tokio::fs::metadata(&path).await {
            if meta.is_file() {
                let content_type = match *ext {
                    "jpg" | "jpeg" => "image/jpeg",
                    "png" => "image/png",
                    "webp" => "image/webp",
                    _ => "application/octet-stream",
                };
                let mut headers = HeaderMap::new();
                headers.insert("content-type", content_type.parse().unwrap());
                headers.insert("content-length", meta.len().into());
                return match tokio::fs::read(&path).await {
                    Ok(data) => (StatusCode::OK, headers, data).into_response(),
                    Err(_) => StatusCode::INTERNAL_SERVER_ERROR.into_response(),
                };
            }
        }
    }

    StatusCode::NOT_FOUND.into_response()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn starts_and_binds() {
        let (state, addr, task) = start_provider_server(0, None, "provider-session".into())
            .await
            .expect("provider server");
        assert!(addr.port() > 0);
        let token = state
            .source_proxy
            .generate_proxy_url("/tmp/provider.mp3", &state.session_id)
            .await;
        assert!(state.source_proxy.get_file_path(&token).await.is_some());
        task.abort();
    }
}
