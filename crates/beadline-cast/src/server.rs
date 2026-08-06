//! HTTP media server for casting.
//!
//! The phone runs an axum server (bound to `0.0.0.0` on an ephemeral port)
//! that streams the currently-cast media to the receiver on the LAN:
//!
//! - `/cast/media/{token}` - streams a local file with HTTP Range support
//!   (mirrors `beadline-sharing`'s source proxy), or redirects to a remote
//!   URL when the source is a URL origin.
//! - `/cast/lyrics/{token}` - serves the pre-generated WebVTT lyric track,
//!   fetched by the Cast receiver as a text track.
//! - `/cast/hls/{token}/{file}` - serves files of a live HLS transcode
//!   (`index.m3u8`, `init.mp4`, `seg_*.m4s`) when the source codec needs
//!   transcoding for the receiver (see `transcode`).
//!
//! Tokens are opaque UUIDs, valid for the lifetime of a cast session.

use std::collections::HashMap;
use std::net::SocketAddr;
use std::path::PathBuf;
use std::sync::Arc;

use axum::extract::{Path as AxumPath, State};
use axum::http::{HeaderMap, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::get;
use axum::Router;
use beadline_sharing::source_proxy::SourceProxy;
use tokio::io::{AsyncReadExt, AsyncSeekExt};
use tokio::sync::RwLock;
use uuid::Uuid;

/// What a cast media token resolves to.
#[derive(Debug, Clone)]
pub struct MediaEntry {
    /// `"local"` (stream the file) or `"url"` (redirect).
    pub kind: String,
    /// Local file path or remote URL depending on `kind`.
    pub path_or_url: String,
    /// Pre-generated WebVTT lyrics (None when the song has no lyrics).
    pub lyrics_vtt: Option<String>,
}

/// Shared HTTP server state: token store + bound address.
#[derive(Clone, Default)]
pub struct CastMediaServer {
    media: Arc<RwLock<HashMap<String, MediaEntry>>>,
    /// Token → HLS transcode output dir (see `transcode::HlsTranscoder`).
    hls: Arc<RwLock<HashMap<String, PathBuf>>>,
    addr: Arc<RwLock<Option<SocketAddr>>>,
}

impl CastMediaServer {
    pub fn new() -> Self {
        Self::default()
    }

    /// Bind to `0.0.0.0:<ephemeral>` and start serving. Returns the address.
    pub async fn start(&self) -> Result<SocketAddr, String> {
        self.start_on(SocketAddr::from(([0, 0, 0, 0], 0))).await
    }

    /// Start serving on an explicit bind address (tests bind 127.0.0.1).
    pub async fn start_on(&self, bind: SocketAddr) -> Result<SocketAddr, String> {
        let app = Router::new()
            .route("/cast/media/:token", get(serve_media))
            .route("/cast/lyrics/:token", get(serve_lyrics))
            .route("/cast/hls/:token/:file", get(serve_hls_file))
            .with_state(self.clone());

        let listener = tokio::net::TcpListener::bind(bind)
            .await
            .map_err(|e| format!("cast server bind ({bind}) failed: {e}"))?;
        let addr = listener
            .local_addr()
            .map_err(|e| format!("cast server addr failed: {e}"))?;

        *self.addr.write().await = Some(addr);
        tracing::info!("cast media server listening on {addr}");

        tokio::spawn(async move {
            if let Err(e) = axum::serve(listener, app).await {
                tracing::error!("cast media server stopped: {e}");
            }
        });

        Ok(addr)
    }

    /// Register media for casting, returning its opaque token.
    pub async fn register_media(&self, entry: MediaEntry) -> String {
        let token = Uuid::new_v4().simple().to_string();
        tracing::debug!(
            "cast: registered media token {token} (kind={}, has_lyrics={})",
            entry.kind,
            entry.lyrics_vtt.is_some()
        );
        self.media.write().await.insert(token.clone(), entry);
        token
    }

    /// Remove a token and its associated media (on disconnect).
    pub async fn remove_media(&self, token: &str) {
        tracing::debug!("cast: removing media token {token}");
        self.media.write().await.remove(token);
        self.hls.write().await.remove(token);
    }

    /// Register the HLS transcode output dir for a media token. The receiver
    /// then fetches `/cast/hls/{token}/index.m3u8` and its segments.
    pub async fn register_hls(&self, token: &str, dir: PathBuf) {
        tracing::debug!(
            "cast: registered hls dir for token {token}: {}",
            dir.display()
        );
        self.hls.write().await.insert(token.to_string(), dir);
    }

    /// The HLS output dir registered for a token, if any.
    pub async fn hls_dir(&self, token: &str) -> Option<PathBuf> {
        self.hls.read().await.get(token).cloned()
    }

    /// Whether a registered token carries a WebVTT lyrics track.
    pub async fn has_lyrics(&self, token: &str) -> bool {
        self.media
            .read()
            .await
            .get(token)
            .and_then(|e| e.lyrics_vtt.as_ref())
            .is_some()
    }

    pub async fn bound_addr(&self) -> Option<SocketAddr> {
        *self.addr.read().await
    }

    /// The externally reachable base URL, e.g. `http://192.168.1.5:41567`.
    pub async fn public_base_url(&self, local_ip: &str) -> String {
        let port = {
            let guard = self.addr.read().await;
            match guard.as_ref() {
                Some(addr) => addr.port(),
                None => 0,
            }
        };
        format!("http://{local_ip}:{port}")
    }
}

async fn serve_media(
    AxumPath(token): AxumPath<String>,
    State(state): State<CastMediaServer>,
    headers: HeaderMap,
) -> Response {
    tracing::debug!("cast HTTP: GET /cast/media/{token}");
    let entry = state.media.read().await.get(&token).cloned();
    match entry {
        None => {
            tracing::warn!("cast HTTP: unknown media token {token}");
            StatusCode::NOT_FOUND.into_response()
        }
        Some(entry) if entry.kind == "url" => {
            tracing::info!(
                "cast HTTP: redirecting media {token} -> {}",
                entry.path_or_url
            );
            (
                StatusCode::FOUND,
                [("location", entry.path_or_url.as_str())],
            )
                .into_response()
        }
        Some(entry) => serve_local_file(&entry.path_or_url, &headers).await,
    }
}

async fn serve_local_file(file_path: &str, headers: &HeaderMap) -> Response {
    let meta = match tokio::fs::metadata(file_path).await {
        Ok(m) if m.is_file() => m,
        _ => return StatusCode::NOT_FOUND.into_response(),
    };
    let file_size = meta.len();
    let content_type = SourceProxy::content_type_for_file(file_path);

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

                match read_file_range(file_path, start, end).await {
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
        let mut hdrs = HeaderMap::new();
        hdrs.insert("content-type", content_type.parse().unwrap());
        hdrs.insert("content-length", file_size.into());
        hdrs.insert("accept-ranges", "bytes".parse().unwrap());

        match tokio::fs::read(file_path).await {
            Ok(data) => (StatusCode::OK, hdrs, data).into_response(),
            Err(_) => StatusCode::INTERNAL_SERVER_ERROR.into_response(),
        }
    }
}

async fn serve_lyrics(
    AxumPath(token): AxumPath<String>,
    State(state): State<CastMediaServer>,
) -> Response {
    let vtt = state
        .media
        .read()
        .await
        .get(&token)
        .and_then(|e| e.lyrics_vtt.clone());
    tracing::debug!("cast HTTP: GET /cast/lyrics/{token}");
    match vtt {
        Some(vtt) => (
            StatusCode::OK,
            [
                ("content-type", "text/vtt; charset=utf-8"),
                ("cache-control", "no-store"),
                ("access-control-allow-origin", "*"),
            ],
            vtt.into_bytes(),
        )
            .into_response(),
        None => StatusCode::NOT_FOUND.into_response(),
    }
}

/// Serve one file of an HLS transcode output. File names are whitelisted so
/// arbitrary files cannot be reached via `/cast/hls/:token/:file`.
async fn serve_hls_file(
    AxumPath((token, file)): AxumPath<(String, String)>,
    State(state): State<CastMediaServer>,
) -> Response {
    tracing::debug!("cast HTTP: GET /cast/hls/{token}/{file}");
    let Some(dir) = state.hls_dir(&token).await else {
        return StatusCode::NOT_FOUND.into_response();
    };

    let content_type = match file.as_str() {
        "index.m3u8" => "application/vnd.apple.mpegurl",
        "init.mp4" => "video/mp4",
        name if name.starts_with("seg_") && (name.ends_with(".ts") || name.ends_with(".m4s")) => {
            "video/mp4"
        }
        _ => return StatusCode::NOT_FOUND.into_response(),
    };

    let path = dir.join(&file);
    match tokio::fs::read(&path).await {
        Ok(data) => (
            StatusCode::OK,
            [
                ("content-type", content_type),
                ("cache-control", "no-store"),
                ("access-control-allow-origin", "*"),
            ],
            data,
        )
            .into_response(),
        Err(_) => StatusCode::NOT_FOUND.into_response(),
    }
}

/// Read bytes `[start..=end]` from a file.
async fn read_file_range(path: &str, start: u64, end: u64) -> Result<Vec<u8>, std::io::Error> {
    let mut file = tokio::fs::File::open(path).await?;
    file.seek(std::io::SeekFrom::Start(start)).await?;
    let len = (end - start + 1) as usize;
    let mut buf = vec![0u8; len];
    file.read_exact(&mut buf).await?;
    Ok(buf)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Write;
    use std::net::TcpStream;

    fn test_addr() -> SocketAddr {
        SocketAddr::from(([127, 0, 0, 1], 0))
    }

    /// Blocking HTTP GET helper for tests.
    fn http_get(addr: &SocketAddr, path: &str, range: Option<&str>) -> (u16, Vec<String>, Vec<u8>) {
        let mut stream = TcpStream::connect(addr).unwrap();
        let _ = write!(
            stream,
            "GET {} HTTP/1.1\r\nHost: localhost\r\n{}\r\n\r\n",
            path,
            range
                .map(|r| format!("Range: {}\r\n", r))
                .unwrap_or_default()
        );
        let mut buf = Vec::new();
        stream
            .set_read_timeout(Some(std::time::Duration::from_secs(5)))
            .unwrap();
        use std::io::Read;
        let _ = stream.read_to_end(&mut buf);

        let body_idx = buf
            .windows(4)
            .position(|w| w == b"\r\n\r\n")
            .map(|i| i + 4)
            .unwrap_or(buf.len());
        let head = String::from_utf8_lossy(&buf[..body_idx]).to_string();
        let body = &buf[body_idx..];

        let status = head
            .split_whitespace()
            .nth(1)
            .and_then(|s| s.parse().ok())
            .unwrap_or(0);
        let headers = head
            .lines()
            .filter_map(|l| {
                let (name, value) = l.split_once(':')?;
                Some(format!("{}:{}", name.trim().to_lowercase(), value.trim()))
            })
            .collect();
        (status, headers, body.to_vec())
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn media_server_streams_local_file_with_range() {
        // Create a temp file with known contents.
        let dir = std::env::temp_dir().join(format!("beadline_cast_test_{}", std::process::id()));
        let _ = std::fs::create_dir_all(&dir);
        let path = dir.join("sample.mp4");
        let content: Vec<u8> = (0..100).map(|i| (i % 251) as u8).collect();
        std::fs::write(&path, &content).unwrap();

        let server = CastMediaServer::new();
        let addr = server.start_on(test_addr()).await.unwrap();
        let token = server
            .register_media(MediaEntry {
                kind: "local".into(),
                path_or_url: path.to_str().unwrap().into(),
                lyrics_vtt: None,
            })
            .await;

        // Full GET.
        let (status, headers, body) = http_get(&addr, &format!("/cast/media/{token}"), None);
        assert_eq!(status, 200);
        assert_eq!(body, content);
        assert!(headers.iter().any(|h| h == "content-type:video/mp4"));
        assert!(headers.iter().any(|h| h == "accept-ranges:bytes"));

        // Range GET.
        let (status, headers, body) =
            http_get(&addr, &format!("/cast/media/{token}"), Some("bytes=10-19"));
        assert_eq!(status, 206);
        assert_eq!(body, content[10..20].to_vec());
        assert!(headers.iter().any(|h| h == "content-range:bytes 10-19/100"));

        // Unsatisfiable range.
        let (status, _, _) = http_get(&addr, &format!("/cast/media/{token}"), Some("bytes=500-"));
        assert_eq!(status, 416);

        // Unknown token.
        let (status, _, _) = http_get(&addr, "/cast/media/nope", None);
        assert_eq!(status, 404);

        let _ = std::fs::remove_file(&path);
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn media_server_serves_hls_files() {
        let server = CastMediaServer::new();
        let addr = server.start_on(test_addr()).await.unwrap();
        let dir =
            std::env::temp_dir().join(format!("beadline_cast_hls_test_{}", std::process::id()));
        let _ = std::fs::create_dir_all(&dir);
        std::fs::write(
            dir.join("index.m3u8"),
            "#EXTM3U\n#EXT-X-VERSION:7\n#EXTINF:4.0,\nseg_00000.m4s\n",
        )
        .unwrap();
        std::fs::write(dir.join("init.mp4"), b"init").unwrap();
        std::fs::write(dir.join("seg_00000.m4s"), b"seg").unwrap();

        let token = server
            .register_media(MediaEntry {
                kind: "local".into(),
                path_or_url: "/nope.mp4".into(),
                lyrics_vtt: None,
            })
            .await;
        server.register_hls(&token, dir.clone()).await;

        let (status, headers, body) =
            http_get(&addr, &format!("/cast/hls/{token}/index.m3u8"), None);
        assert_eq!(status, 200);
        assert!(String::from_utf8_lossy(&body).starts_with("#EXTM3U"));
        assert!(headers
            .iter()
            .any(|h| h == "content-type:application/vnd.apple.mpegurl"));

        let (status, _, body) = http_get(&addr, &format!("/cast/hls/{token}/seg_00000.m4s"), None);
        assert_eq!(status, 200);
        assert_eq!(body, b"seg");

        // Unknown / disallowed file names are rejected (no path traversal).
        let (status, _, _) = http_get(&addr, &format!("/cast/hls/{token}/other.txt"), None);
        assert_eq!(status, 404);
        let (status, _, _) = http_get(&addr, "/cast/hls/nope/index.m3u8", None);
        assert_eq!(status, 404);

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn media_server_serves_vtt_and_redirects_urls() {
        let server = CastMediaServer::new();
        let addr = server.start_on(test_addr()).await.unwrap();

        let token = server
            .register_media(MediaEntry {
                kind: "local".into(),
                path_or_url: "/nonexistent.mp4".into(),
                lyrics_vtt: Some("WEBVTT\n\n00:00:00.500 --> 00:00:02.500\nHello\n".into()),
            })
            .await;
        let (status, headers, body) = http_get(&addr, &format!("/cast/lyrics/{token}"), None);
        assert_eq!(status, 200);
        assert!(String::from_utf8_lossy(&body).starts_with("WEBVTT"));
        assert!(headers
            .iter()
            .any(|h| h.starts_with("content-type:text/vtt")));

        let url_token = server
            .register_media(MediaEntry {
                kind: "url".into(),
                path_or_url: "https://example.com/video.mp4".into(),
                lyrics_vtt: None,
            })
            .await;
        let (status, headers, _) = http_get(&addr, &format!("/cast/media/{url_token}"), None);
        assert_eq!(status, 302);
        assert!(headers
            .iter()
            .any(|h| h.contains("location:https://example.com/video.mp4")));
    }
}
