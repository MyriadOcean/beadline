//! HTTP media server for casting.
//!
//! The phone runs an axum server (bound to `0.0.0.0` on an ephemeral port)
//! that streams the currently-cast media to the receiver on the LAN:
//!
//! - `/cast/media/{token}` - streams a local file with HTTP Range support
//!   (mirrors `beadline-sharing`'s source proxy), or redirects to a remote
//!   URL when the source is a URL origin.
//! - `/cast/hls/{token}/{file}` - serves files from a legacy HLS directory
//!   (unused when recording produces MPEG-TS directly).
//!
//! Tokens are opaque UUIDs, valid for the lifetime of a cast session.
//!
//! The former `/cast/lyrics/{token}` (timeline JSON) and `/cast/vtt/{token}`
//! routes went with Google Cast: a DLNA renderer has no code path that could
//! fetch either, so they were dead weight. The lyric document is now an
//! input to the compositor, which draws it into the pixels served above.

use std::collections::HashMap;
use std::net::SocketAddr;
use std::path::{Path, PathBuf};
use std::sync::Arc;
use std::sync::atomic::{AtomicU16, Ordering};
use std::time::Duration;

use axum::Router;
use axum::extract::{Path as AxumPath, State};
use axum::http::{HeaderMap, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::get;
use beadline_sharing::source_proxy::SourceProxy;
use tokio::io::{AsyncReadExt, AsyncSeekExt};
use tokio::sync::RwLock;
use uuid::Uuid;

use crate::state::LyricStyle;

/// What a cast media token resolves to.
#[derive(Debug, Clone)]
pub struct MediaEntry {
    /// `"local"` (stream the file) or `"url"` (redirect).
    pub kind: String,
    /// Local file path or remote URL depending on `kind`.
    pub path_or_url: String,
    /// BLRC-encoded lyrics to draw **into the picture**. A DLNA renderer
    /// cannot render anything itself, so this is an input to the compositor,
    /// never a payload handed to the TV.
    pub lyrics_blrc: Option<String>,
    /// Display source offset in milliseconds — shifts the composited lyrics
    /// onto the video timeline the TV plays.
    pub video_offset_ms: i64,
    /// Lyric-layer style (`RoomSettings` subset) for the compositor.
    pub style: Option<LyricStyle>,
}

impl MediaEntry {
    /// Register media carrying a lyric layer.
    ///
    /// `lyrics_blrc` is parsed eagerly so a malformed payload degrades to "no
    /// lyrics" instead of failing the cast (or a 500 on the TV's only content
    /// source). The document is deliberately **not** serialised or rendered
    /// here: a DLNA renderer has no code path that could consume a payload,
    /// so the compositor will draw it into the served video instead.
    ///
    /// `video_offset_ms` shifts those composited lyrics onto the video
    /// timeline the TV plays.
    pub fn new(
        kind: String,
        path_or_url: String,
        lyrics_blrc: Option<&str>,
        style: Option<LyricStyle>,
        video_offset_ms: i64,
    ) -> Self {
        let lyrics_blrc = lyrics_blrc
            .filter(|b| !b.trim().is_empty())
            .filter(|blrc| match beadline_lyrics::parse_lyrics(blrc) {
                Ok(doc) if !doc.lines.is_empty() => true,
                Ok(_) => {
                    tracing::debug!("cast: lyric document has no lines; no lyric layer");
                    false
                }
                Err(e) => {
                    tracing::warn!(
                        "cast: lyric layer failed to decode ({e}); casting without lyrics"
                    );
                    false
                }
            })
            .map(str::to_string);

        Self {
            kind,
            path_or_url,
            lyrics_blrc,
            video_offset_ms,
            style,
        }
    }

    /// Build an entry without a lyric layer (legacy / fallback path).
    pub fn without_lyrics(kind: String, path_or_url: String) -> Self {
        Self::new(kind, path_or_url, None, None, 0)
    }
}

/// Shared HTTP server state: token store + bound address.
#[derive(Clone, Default)]
pub struct CastMediaServer {
    media: Arc<RwLock<HashMap<String, MediaEntry>>>,
    /// Token → registered HLS dir (if any).
    hls: Arc<RwLock<HashMap<String, PathBuf>>>,
    addr: Arc<RwLock<Option<SocketAddr>>>,
    /// Token for the **current cast session**, minted on the first
    /// `register_media` and reused for every later one.
    session_token: Arc<RwLock<Option<String>>>,
    /// Fixed TCP port to bind, or `0` for an ephemeral port.
    ///
    /// A host firewall (e.g. NixOS `networking.firewall`) drops inbound on
    /// ports it does not allow, and an ephemeral port changes every run — so
    /// the TV silently never fetches the stream. Pinning this to a port the
    /// firewall allows makes the cast reachable. Read once, on first bind.
    preferred_port: Arc<AtomicU16>,
}

impl CastMediaServer {
    pub fn new() -> Self {
        Self::default()
    }

    /// Pin the media server to a fixed TCP port instead of an ephemeral one.
    ///
    /// `port == 0` (or `None`) restores the default ephemeral behaviour. This
    /// only matters when a host firewall drops inbound on unlisted ports: an
    /// ephemeral port changes every run, so the TV can never be allow-listed
    /// ahead of time. Read on first bind — call before the first cast.
    ///
    /// When unset, the `BEADLINE_CAST_PORT` environment variable is consulted
    /// (see [`Self::resolve_port`]).
    pub fn set_preferred_port(&self, port: Option<u16>) {
        self.preferred_port
            .store(port.unwrap_or(0), Ordering::Relaxed);
    }

    /// The pinned port, or `0` for ephemeral.
    pub fn preferred_port(&self) -> u16 {
        self.preferred_port.load(Ordering::Relaxed)
    }

    /// The port the next bind will use.
    ///
    /// Precedence: the explicitly pinned port ([`Self::set_preferred_port`]),
    /// then the `BEADLINE_CAST_PORT` environment variable, then `0` (let the
    /// OS pick an ephemeral port — the original behaviour). An unparsable env
    /// value is ignored rather than failing the cast.
    fn resolve_port(&self) -> u16 {
        pick_port(
            self.preferred_port(),
            std::env::var(BEADLINE_CAST_PORT).ok().as_deref(),
        )
    }

    /// Bind to `0.0.0.0:<port>` and start serving. Returns the address.
    ///
    /// The port is [`Self::resolve_port`]: pinned, env-configured, or
    /// ephemeral.
    pub async fn start(&self) -> Result<SocketAddr, String> {
        let port = self.resolve_port();
        self.start_on(SocketAddr::from(([0, 0, 0, 0], port))).await
    }

    /// Start serving on an explicit bind address (tests bind 127.0.0.1).
    pub async fn start_on(&self, bind: SocketAddr) -> Result<SocketAddr, String> {
        let app = Router::new()
            .route("/cast/media/{token}", get(serve_media))
            .route("/cast/hls/{token}/{file}", get(serve_hls_file))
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
    ///
    /// The token is **session-scoped**, not per-media: the first call in a
    /// session mints one, and every later call — a song-unit change, a
    /// playback-settings change, a re-cast on the same device — reuses it and
    /// replaces the entry behind it.
    ///
    /// That keeps `http://<phone>/cast/media/{token}` constant for the whole
    /// session. A renderer that is handed a *new* URI has to drop its buffer
    /// and re-buffer from zero, which is a visible wait; a renderer that keeps
    /// reading the same URI can pick up the new bytes without one. This is
    /// what makes requirements 2 and 3 (no waiting after startup, live
    /// propagation of in-app changes) achievable at all — see
    /// `end_session` for when a fresh URL *is* wanted.
    pub async fn register_media(&self, entry: MediaEntry) -> String {
        let token = {
            let mut session = self.session_token.write().await;
            match session.as_ref() {
                Some(existing) => existing.clone(),
                None => {
                    let minted = Uuid::new_v4().simple().to_string();
                    tracing::debug!("cast: minting session token {minted}");
                    *session = Some(minted.clone());
                    minted
                }
            }
        };
        tracing::debug!("cast: registered media token {token} (kind={})", entry.kind,);
        self.media.write().await.insert(token.clone(), entry);
        token
    }

    /// End the current session so the next `register_media` mints a fresh
    /// token.
    ///
    /// Called from `cast_stop` — and only from there. A renderer may cache a
    /// URI or still hold it open, so a *new* cast must start from a URL it
    /// has never seen; but a settings change or song change inside one cast
    /// must keep the URL it already has.
    pub async fn end_session(&self) {
        let token = self.session_token.write().await.take();
        match token {
            Some(t) => {
                tracing::debug!("cast: ended session, token {t} retired");
                self.media.write().await.remove(&t);
                self.hls.write().await.remove(&t);
            }
            None => tracing::trace!("cast: end_session with no active session"),
        }
    }

    /// The session-scoped token, if a session is currently open.
    pub async fn session_token(&self) -> Option<String> {
        self.session_token.read().await.clone()
    }

    /// Remove a token and its associated media.
    ///
    /// Deliberately does **not** end the session: this also runs from
    /// `disconnect_session`, which `cast_start` calls first thing to free a
    /// stale target — and a re-entering `cast_start` must keep the URL it
    /// already pushed. Use [`Self::end_session`] to retire the URL.
    pub async fn remove_media(&self, token: &str) {
        tracing::debug!("cast: removing media token {token}");
        self.media.write().await.remove(token);
        self.hls.write().await.remove(token);
    }

    /// Register a directory for a media token (legacy HLS, unused).
    /// The receiver then fetches `/cast/hls/{token}/index.m3u8` and its segments.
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

/// `true` for the MPEG-TS segment names the picture pipeline actually writes.
///
/// The segmenter emits `seg{:05}.ts` (see `beadline-picture/src/segment.rs`),
/// so the whitelist matches that exact shape — `seg` + decimal digits + `.ts`.
/// Matching the producer's real naming is what keeps the route serving every
/// segment the pipeline emits; the previous `starts_with("seg_")` check (with
/// an underscore) rejected every real segment, so a renderer fetched a valid
/// `index.m3u8` and then 404'd on each `seg00000.ts`. Any digit count is
/// accepted so a sequence past 99999 still serves.
fn is_mpegts_segment(name: &str) -> bool {
    let Some(rest) = name.strip_prefix("seg") else {
        return false;
    };
    let Some(digits) = rest.strip_suffix(".ts") else {
        return false;
    };
    !digits.is_empty() && digits.chars().all(|c| c.is_ascii_digit())
}

/// How long a first `index.m3u8` request waits for the producer to publish a
/// segment. The pipeline writes an empty-but-well-formed playlist at `open`
/// so the URL exists immediately (requirement 2), but a strict HLS client —
/// GStreamer's `hlsdemux` is one — rejects a media playlist with no
/// `#EXTINF` entries. Serving the empty manifest at the instant
/// `SetAVTransportURI` is pushed therefore fails the first play on those
/// devices; holding the request for the first segment costs the client
/// nothing (it would have to wait for that segment anyway) and makes every
/// served playlist playable.
const HLS_PLAYLIST_READY_WAIT: Duration = Duration::from_secs(2);
const HLS_PLAYLIST_POLL: Duration = Duration::from_millis(20);

/// `true` once a playlist has something a client can play, or the producer
/// has declared the stream complete (an ENDLIST with no segments is empty,
/// not unready).
fn hls_playlist_is_ready(bytes: &[u8]) -> bool {
    let text = String::from_utf8_lossy(bytes);
    text.contains("#EXTINF:") || text.contains("#EXT-X-ENDLIST")
}

/// Read `index.m3u8`, waiting briefly for its first segment.
///
/// Only used for a live playlist: once the file has a segment (the normal
/// case for every re-fetch and every settings change) this is a single read.
async fn read_live_playlist(path: &Path) -> std::io::Result<Vec<u8>> {
    let deadline = tokio::time::Instant::now() + HLS_PLAYLIST_READY_WAIT;
    loop {
        match tokio::fs::read(path).await {
            Ok(data) if hls_playlist_is_ready(&data) => return Ok(data),
            Ok(data) if tokio::time::Instant::now() >= deadline => return Ok(data),
            Ok(_) => {}
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => {
                if tokio::time::Instant::now() >= deadline {
                    return Err(e);
                }
            }
            Err(e) => return Err(e),
        }
        tokio::time::sleep(HLS_PLAYLIST_POLL).await;
    }
}

/// Serve one file from a legacy HLS directory. File names are whitelisted so
/// arbitrary files cannot be reached via `/cast/hls/:token/:file`.
async fn serve_hls_file(
    AxumPath((token, file)): AxumPath<(String, String)>,
    State(state): State<CastMediaServer>,
) -> Response {
    tracing::debug!("cast HTTP: GET /cast/hls/{token}/{file}");
    let Some(dir) = state.hls_dir(&token).await else {
        return StatusCode::NOT_FOUND.into_response();
    };

    // The MIME has to match the container the renderer is being asked to
    // decode: a `.ts` segment is MPEG-TS, not MP4. A renderer that trusts the
    // header will refuse or stall the picture otherwise.
    let content_type = match file.as_str() {
        "index.m3u8" => "application/vnd.apple.mpegurl",
        "init.mp4" => "video/mp4",
        name if name.ends_with(".m4s") => "video/iso.segment",
        // Must match the segmenter's real naming (`seg{:05}.ts`) — see
        // `is_mpegts_segment`. The old `seg_` prefix rejected every real
        // segment, 404'ing the picture on a live cast.
        name if is_mpegts_segment(name) => "video/mp2t",
        _ => return StatusCode::NOT_FOUND.into_response(),
    };

    let path = dir.join(&file);
    let body = if file == "index.m3u8" {
        read_live_playlist(&path).await
    } else {
        tokio::fs::read(&path).await
    };
    match body {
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

/// Environment variable that overrides the cast media server's port.
const BEADLINE_CAST_PORT: &str = "BEADLINE_CAST_PORT";

/// Resolve the port to bind, from the pinned value and the raw env string.
///
/// Pure so the precedence can be tested without mutating the process
/// environment (edition 2024 made `set_var` unsafe, and a test that does it
/// race with every other test in the binary).
///
/// Precedence: a non-zero pinned port wins; otherwise a parsable
/// `BEADLINE_CAST_PORT`; otherwise `0`, which lets the OS choose.
fn pick_port(pinned: u16, env_value: Option<&str>) -> u16 {
    match pinned {
        0 => env_value
            .map(str::trim)
            .and_then(|value| value.parse::<u16>().ok())
            .unwrap_or(0),
        pinned => pinned,
    }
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

    #[test]
    fn preferred_port_roundtrips() {
        let server = CastMediaServer::new();
        // Default is ephemeral.
        assert_eq!(server.preferred_port(), 0);

        server.set_preferred_port(Some(8791));
        assert_eq!(server.preferred_port(), 8791);

        // None restores ephemeral.
        server.set_preferred_port(None);
        assert_eq!(server.preferred_port(), 0);
    }

    #[test]
    fn pick_port_prefers_pinned_over_env() {
        // Pinned wins over the env var.
        assert_eq!(pick_port(8791, Some("9000")), 8791);
    }

    #[test]
    fn pick_port_falls_through_to_env_when_unpinned() {
        assert_eq!(pick_port(0, Some("9000")), 9000);
        assert_eq!(pick_port(0, Some(" 9000 ")), 9000);
    }

    #[test]
    fn pick_port_ignores_unparsable_env() {
        // An unparsable env value degrades to ephemeral, never a panic.
        assert_eq!(pick_port(0, Some("not-a-port")), 0);
        assert_eq!(pick_port(0, Some("")), 0);
        assert_eq!(pick_port(0, Some("70000")), 0);
        assert_eq!(pick_port(0, None), 0);
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn start_binds_the_pinned_port() {
        // Ask the OS for a free port, release it, then pin the server to it.
        let free = {
            let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
            l.local_addr().unwrap().port()
        };

        let server = CastMediaServer::new();
        server.set_preferred_port(Some(free));
        let addr = server.start().await.unwrap();
        assert_eq!(addr.port(), free, "server must bind the pinned port");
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
            .register_media(MediaEntry::without_lyrics(
                "local".into(),
                path.to_str().unwrap().into(),
            ))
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
        // The name the picture pipeline actually writes — `seg{:05}.ts`, no
        // underscore. This is the regression guard for the whitelist bug where
        // `starts_with("seg_")` 404'd every real segment.
        std::fs::write(dir.join("seg00001.ts"), b"\x47ts").unwrap();

        let token = server
            .register_media(MediaEntry::without_lyrics(
                "local".into(),
                "/nope.mp4".into(),
            ))
            .await;
        server.register_hls(&token, dir.clone()).await;

        let (status, headers, body) =
            http_get(&addr, &format!("/cast/hls/{token}/index.m3u8"), None);
        assert_eq!(status, 200);
        assert!(String::from_utf8_lossy(&body).starts_with("#EXTM3U"));
        assert!(
            headers
                .iter()
                .any(|h| h == "content-type:application/vnd.apple.mpegurl")
        );

        let (status, _, body) = http_get(&addr, &format!("/cast/hls/{token}/seg_00000.m4s"), None);
        assert_eq!(status, 200);
        assert_eq!(body, b"seg");

        // An MPEG-TS segment must be declared as MPEG-TS, not as MP4 — a
        // renderer that trusts the header refuses or stalls the picture. The
        // path uses the segmenter's real name (`seg00001.ts`), which is what
        // a live cast actually requests.
        let (status, headers, body) =
            http_get(&addr, &format!("/cast/hls/{token}/seg00001.ts"), None);
        assert_eq!(status, 200);
        assert_eq!(body, b"\x47ts");
        assert!(headers.iter().any(|h| h == "content-type:video/mp2t"));

        // Unknown / disallowed file names are rejected (no path traversal).
        let (status, _, _) = http_get(&addr, &format!("/cast/hls/{token}/other.txt"), None);
        assert_eq!(status, 404);
        let (status, _, _) = http_get(&addr, "/cast/hls/nope/index.m3u8", None);
        assert_eq!(status, 404);

        let _ = std::fs::remove_dir_all(&dir);
    }

    /// A renderer may fetch `index.m3u8` the instant `SetAVTransportURI` is
    /// pushed — before the pipeline has produced its first segment. The route
    /// must not answer with the empty manifest: strict clients (GStreamer's
    /// `hlsdemux` among them) reject it outright. It waits for the first
    /// `#EXTINF` and then serves a playable playlist.
    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn media_server_waits_for_first_hls_segment() {
        let server = CastMediaServer::new();
        let addr = server.start_on(test_addr()).await.unwrap();
        let dir = std::env::temp_dir().join(format!(
            "beadline_cast_hls_wait_test_{}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(
            dir.join("index.m3u8"),
            "#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:1\n#EXT-X-PLAYLIST-TYPE:EVENT\n",
        )
        .unwrap();

        let token = server
            .register_media(MediaEntry::without_lyrics(
                "local".into(),
                "/nope.mp4".into(),
            ))
            .await;
        server.register_hls(&token, dir.clone()).await;

        let dir_for_writer = dir.clone();
        let writer = std::thread::spawn(move || {
            std::thread::sleep(std::time::Duration::from_millis(150));
            std::fs::write(
                dir_for_writer.join("index.m3u8"),
                "#EXTM3U\n#EXT-X-VERSION:3\n#EXT-X-TARGETDURATION:1\n#EXT-X-PLAYLIST-TYPE:EVENT\n#EXTINF:1.000,\nseg00000.ts\n",
            )
            .unwrap();
            std::fs::write(dir_for_writer.join("seg00000.ts"), b"\x47").unwrap();
        });

        let (status, headers, body) =
            http_get(&addr, &format!("/cast/hls/{token}/index.m3u8"), None);
        writer.join().unwrap();
        assert_eq!(status, 200);
        let text = String::from_utf8_lossy(&body);
        assert!(
            text.contains("#EXTINF:"),
            "the first playlist response must not be the empty manifest: {text}"
        );
        assert!(
            headers
                .iter()
                .any(|h| h == "content-type:application/vnd.apple.mpegurl")
        );

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn media_server_redirects_urls() {
        let server = CastMediaServer::new();
        let addr = server.start_on(test_addr()).await.unwrap();

        let url_token = server
            .register_media(MediaEntry::without_lyrics(
                "url".into(),
                "https://example.com/video.mp4".into(),
            ))
            .await;
        let (status, headers, _) = http_get(&addr, &format!("/cast/media/{url_token}"), None);
        assert_eq!(status, 302);
        assert!(
            headers
                .iter()
                .any(|h| h.contains("location:https://example.com/video.mp4"))
        );
    }

    /// A DLNA renderer has no code path that could fetch a lyric payload, so
    /// the entry keeps the BLRC *raw* for the compositor rather than
    /// serialising it. What must still hold is the degradation: a malformed
    /// document becomes "no lyrics" instead of failing the cast.
    #[test]
    fn entry_keeps_raw_blrc_and_degrades_bad_payloads() {
        let blrc = "###\n[meta]\ntitle = \"T\"\n###\n[0:00.000] hello\n";
        let good = MediaEntry::new(
            "local".into(),
            "/nope.mp4".into(),
            Some(blrc),
            Some(LyricStyle::default()),
            42,
        );
        assert_eq!(good.lyrics_blrc.as_deref(), Some(blrc));
        assert_eq!(good.video_offset_ms, 42);

        // No lyrics at all, and the legacy no-lyrics constructor.
        assert!(
            MediaEntry::without_lyrics("local".into(), "/x.mp4".into())
                .lyrics_blrc
                .is_none()
        );

        // Undecodable BLRC degrades to "no lyrics", not an error.
        let broken = MediaEntry::new(
            "local".into(),
            "/nope.mp4".into(),
            Some("###\nnot a lyric document at all\n"),
            None,
            0,
        );
        assert!(broken.lyrics_blrc.is_none());
    }

    // -----------------------------------------------------------------------
    // Session-scoped token — requirements 2 and 3
    //
    // A song change or a settings change re-enters `cast_start`, which mints a
    // fresh registration. If that also mints a fresh *URL*, the renderer has to
    // drop its buffer and re-buffer, which is a visible wait. These pin the
    // invariant the rest of the pipeline relies on: one session, one URL.
    // -----------------------------------------------------------------------

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn media_token_is_stable_for_the_whole_session() {
        let server = CastMediaServer::new();

        let first = server
            .register_media(MediaEntry::without_lyrics("local".into(), "/a.mp4".into()))
            .await;
        let song_change = server
            .register_media(MediaEntry::without_lyrics("local".into(), "/b.mp4".into()))
            .await;
        let settings_change = server
            .register_media(MediaEntry::without_lyrics("local".into(), "/c.mp4".into()))
            .await;

        assert_eq!(
            first, song_change,
            "a song-unit change must not change the URL"
        );
        assert_eq!(
            first, settings_change,
            "a playback-settings change must not change the URL"
        );
        assert_eq!(
            server.session_token().await.as_deref(),
            Some(first.as_str())
        );
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn end_session_retires_the_url_so_the_next_cast_gets_a_fresh_one() {
        let server = CastMediaServer::new();
        let first = server
            .register_media(MediaEntry::without_lyrics("local".into(), "/a.mp4".into()))
            .await;

        server.end_session().await;
        assert_eq!(server.session_token().await, None);
        assert!(
            server.media.read().await.get(&first).is_none(),
            "a retired session must not leave its media entry behind"
        );

        let second = server
            .register_media(MediaEntry::without_lyrics("local".into(), "/a.mp4".into()))
            .await;
        assert_ne!(
            first, second,
            "a new cast must not reuse a URL the renderer may have cached or still hold open"
        );
    }

    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn remove_media_does_not_end_the_session() {
        // `disconnect_session` runs first thing in every `cast_start` and
        // removes the previous session's media. If that retired the token, the
        // very next registration would mint a new URL and the invariant above
        // would never hold in practice.
        let server = CastMediaServer::new();
        let token = server
            .register_media(MediaEntry::without_lyrics("local".into(), "/a.mp4".into()))
            .await;

        server.remove_media(&token).await;

        assert_eq!(
            server.session_token().await.as_deref(),
            Some(token.as_str()),
            "remove_media must not retire the session URL"
        );
        let again = server
            .register_media(MediaEntry::without_lyrics("local".into(), "/b.mp4".into()))
            .await;
        assert_eq!(again, token);
    }

    /// The mechanism behind requirements 2 and 3: the *bytes* behind an already
    /// open URL change while the URL itself does not.
    #[tokio::test(flavor = "multi_thread", worker_threads = 2)]
    async fn bytes_behind_a_stable_url_are_replaced_without_a_new_url() {
        let dir = std::env::temp_dir().join(format!(
            "beadline_cast_session_{}_{}",
            std::process::id(),
            uuid::Uuid::new_v4().simple()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        let song_a = dir.join("a.mp4");
        let song_b = dir.join("b.mp4");
        std::fs::write(&song_a, b"FIRST SONG").unwrap();
        std::fs::write(&song_b, b"SECOND SONG").unwrap();

        let server = CastMediaServer::new();
        let addr = server.start_on(test_addr()).await.unwrap();

        let token = server
            .register_media(MediaEntry::without_lyrics(
                "local".into(),
                song_a.to_str().unwrap().into(),
            ))
            .await;
        let path = format!("/cast/media/{token}");

        let (status, _, body) = http_get(&addr, &path, None);
        assert_eq!(status, 200);
        assert_eq!(body, b"FIRST SONG");

        // Song change: same token, different bytes.
        let token_b = server
            .register_media(MediaEntry::without_lyrics(
                "local".into(),
                song_b.to_str().unwrap().into(),
            ))
            .await;
        assert_eq!(token_b, token, "the URL must not move on a song change");

        let (status, _, body) = http_get(&addr, &path, None);
        assert_eq!(status, 200);
        assert_eq!(
            body, b"SECOND SONG",
            "the bytes behind the open URL must already be the new song"
        );

        let _ = std::fs::remove_dir_all(&dir);
    }
}
