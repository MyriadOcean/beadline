//! `container_probe` — **diagnostic only — not a deliverable**.
//!
//! Pushes three candidate containers at one black-box DLNA renderer and
//! measures what the renderer actually does, so the container/transport can be
//! settled on real hardware **before** the picture pipeline is built.
//!
//! Requirement mapping (read before trusting any number):
//!
//! | # | Mapping |
//! |---|---------|
//! | 1 | **Not claimed.** Test video, no lyrics. Never described as meeting req 1. |
//! | 2 | **Not claimed.** No song-change path under test. |
//! | 3 | **Not claimed.** No settings propagation under test. |
//! | 4 | **Satisfied.** Cast only; nothing installed on the TV. |
//! | 5 | **Instrument only.** Measures acceptance, start latency and steady-state lag against `N`. Does not itself satisfy req 5. |
//!
//! What it measures per candidate:
//!
//! * **accepted** — `SetAVTransportURI` + `Play` succeeded *and* the reported
//!   position actually advances (a renderer that accepts the call but never
//!   plays is a reject).
//! * **start_ms** — wall time from `Play` to the first non-zero position: the
//!   unambiguous "how long until the TV reacts to a push".
//! * **lag** — `(now − stream_start) − position`, the age of the picture the
//!   TV is showing on a stream produced in realtime. This is the number that
//!   has to fit inside `N`. Only meaningful for the two realtime candidates
//!   (HLS, growing TS); for the progressive MP4 the whole file is available at
//!   `Play`, so only `start_ms` is reported.
//!
//! Caveat, stated up front: `lag` assumes the renderer reports `RelTime` on
//! the stream's own clock (PTS from 0), the common DLNA behaviour. The probe
//! prints `join` (how far the stream had already advanced when `Play` was
//! issued) so `lag − join` — the value under the alternative "position is
//! relative to my join point" model — can be read straight off the output.
//!
//! ```sh
//! # 1. Discover the TV.
//! nix develop --command cargo run -q -p beadline-cast --example container_probe
//!
//! # 2. Run all three candidates against it.
//! nix develop --command cargo run -q -p beadline-cast --example container_probe -- \
//!     --control-url http://192.168.1.5:6000/ctl/AVTransport
//!
//! # 3. Only the growing-TS candidate, as `206 Range` instead of chunked.
//! nix develop --command cargo run -q -p beadline-cast --example container_probe -- \
//!     --control-url http://192.168.1.5:6000/ctl/AVTransport \
//!     --probe ts --range
//!
//! # 4. Same, joining 376000 bytes (≈ 1 s of this test source) behind the
//!      head instead of replaying from byte 0 — trades join offset for lag.
//! nix develop --command cargo run -q -p beadline-cast --example container_probe -- \
//!     --control-url http://192.168.1.5:6000/ctl/AVTransport \
//!     --probe ts --range --live-edge 376000
//!
//! # 5. Add the requirement 5 round-trips (Seek, Pause → Play).
//! nix develop --command cargo run -q -p beadline-cast --example container_probe -- \
//!     --control-url http://192.168.1.5:6000/ctl/AVTransport --seek --pause
//! ```

use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant};

use axum::extract::{Path as AxumPath, State};
use axum::http::{header, HeaderMap, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::get;
use axum::Router;
use beadline_cast::dlna::{build_didl_lite, discover_devices, upnp_class_for, AvTransport};
// (the VOD slice is read with the seek/read pair below)
use tokio::process::{Child, Command};

// ── arguments ───────────────────────────────────────────────────────────────

fn arg_value(args: &[String], name: &str) -> Option<String> {
    args.iter()
        .position(|a| a == name)
        .and_then(|i| args.get(i + 1))
        .cloned()
}

fn has_flag(args: &[String], name: &str) -> bool {
    args.iter().any(|a| a == name)
}

fn arg_num<T: std::str::FromStr>(args: &[String], name: &str, default: T) -> T {
    arg_value(args, name)
        .and_then(|v| v.parse().ok())
        .unwrap_or(default)
}

fn usage() {
    eprintln!(
        "container_probe — diagnostic only — not a deliverable\n\
         \n\
         options:\n\
         \x20 --timeout <secs>      SSDP scan window (default 4)\n\
         \x20 --control-url <url>   AVTransport control URL (from the listing)\n\
         \x20 --probe <which>       all | vod | hls | ts   (default all)\n\
         \x20 --watch <secs>        observation window per candidate (default 20)\n\
         \x20 --local-ip <ip>       address the TV should dial back to\n\
         \x20 --hls-mime <mime>     playlist MIME (default application/vnd.apple.mpegurl)\n\
         \x20 --ts-mime <mime>      growing-TS MIME (default video/mp2t)\n\
         \x20 --live-edge <bytes>   read the growing TS this far behind its head\n\
         \x20                       instead of byte 0 (0 = from the start)\n\
         \x20 --range               serve /live.ts as 206 + Content-Range\n\
         \x20                       instead of a chunked 200 (default)\n\
         \x20 --no-audio            drop the AAC track from the test sources\n\
         \x20 --seek                after the window, measure Seek latency\n\
         \x20 --pause               after the window, measure Pause/Play latency\n\
         \x20 --n <ms>              latency budget to judge against (default 1000)\n\
         \n\
         Without --control-url the probe only lists renderers and exits."
    );
}

// ── shared probe state (served over HTTP) ───────────────────────────────────

#[derive(Clone)]
struct ProbeState {
    dir: PathBuf,
    hls_mime: String,
    ts_mime: String,
    /// Read the growing TS this far behind its head, or 0 for byte 0.
    live_edge: u64,
    /// Serve `/live.ts` as `206` + `Content-Range` instead of a chunked `200`.
    range_mode: bool,
    /// Set once the realtime producer has exited and the file is complete.
    done: Arc<AtomicBool>,
    /// Bytes handed out on the live-TS route — proves the TV keeps coming back.
    live_bytes_served: Arc<AtomicU64>,
    live_requests: Arc<AtomicU64>,
}

// ── HTTP: progressive MP4 (the control case) ───────────────────────────────

/// One byte range, already clamped to `len`. `None` means "no Range header".
fn parse_range(headers: &HeaderMap, len: u64) -> Option<(u64, u64)> {
    let raw = headers.get(header::RANGE)?.to_str().ok()?;
    let spec = raw.strip_prefix("bytes=")?;
    let (start_raw, end_raw) = spec.split_once('-')?;
    let end_incl = if start_raw.is_empty() {
        let n: u64 = end_raw.parse().ok()?;
        let n = n.min(len - 1);
        (len - n)..=len - 1
    } else {
        let s: u64 = start_raw.parse().ok()?;
        let e = match end_raw.parse::<u64>() {
            Ok(e) => e.min(len - 1),
            Err(_) => len - 1,
        };
        if s > e {
            return None;
        }
        s..=e
    };
    Some((*end_incl.start(), *end_incl.end()))
}

async fn serve_vod(State(state): State<ProbeState>, headers: HeaderMap) -> Response {
    let path = state.dir.join("vod.mp4");
    let Ok(meta) = tokio::fs::metadata(&path).await else {
        return StatusCode::NOT_FOUND.into_response();
    };
    let len = meta.len();
    let mime = "video/mp4";

    let Some((start, end)) = parse_range(&headers, len) else {
        return (
            StatusCode::OK,
            [
                (header::CONTENT_TYPE, mime.to_string()),
                (header::ACCEPT_RANGES, "bytes".to_string()),
                (header::CONTENT_LENGTH, len.to_string()),
                (header::CACHE_CONTROL, "no-store".to_string()),
            ],
            tokio::fs::read(&path).await.unwrap_or_default(),
        )
            .into_response();
    };

    let mut file = match tokio::fs::File::open(&path).await {
        Ok(f) => f,
        Err(_) => return StatusCode::INTERNAL_SERVER_ERROR.into_response(),
    };
    use tokio::io::AsyncSeekExt as _;
    if file.seek(std::io::SeekFrom::Start(start)).await.is_err() {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    }
    let mut buf = vec![0u8; (end - start + 1) as usize];
    use tokio::io::AsyncReadExt as _;
    if file.read_exact(&mut buf).await.is_err() {
        return StatusCode::INTERNAL_SERVER_ERROR.into_response();
    }
    (
        StatusCode::PARTIAL_CONTENT,
        [
            (header::CONTENT_TYPE, mime.to_string()),
            (header::ACCEPT_RANGES, "bytes".to_string()),
            (header::CONTENT_RANGE, format!("bytes {start}-{end}/{len}")),
            (header::CONTENT_LENGTH, buf.len().to_string()),
        ],
        buf,
    )
        .into_response()
}

// ── HTTP: HLS ───────────────────────────────────────────────────────────────

async fn serve_playlist(State(state): State<ProbeState>) -> Response {
    let path = state.dir.join("hls").join("index.m3u8");
    match tokio::fs::read(&path).await {
        Ok(data) => (
            StatusCode::OK,
            [
                (header::CONTENT_TYPE, state.hls_mime.clone()),
                // The playlist must never be cached, or the TV replays history.
                (header::CACHE_CONTROL, "no-store, no-cache".to_string()),
            ],
            data,
        )
            .into_response(),
        Err(_) => StatusCode::NOT_FOUND.into_response(),
    }
}

async fn serve_segment(
    State(state): State<ProbeState>,
    AxumPath(file): AxumPath<String>,
) -> Response {
    if !(file.starts_with("seg_") && (file.ends_with(".ts") || file.ends_with(".m4s"))) {
        return StatusCode::NOT_FOUND.into_response();
    }
    let path = state.dir.join("hls").join(&file);
    match tokio::fs::read(&path).await {
        Ok(data) => (
            StatusCode::OK,
            [
                // Default is video/mp2t — the correct MIME for MPEG-TS.
                // `--ts-mime` lets the same probe retry with whatever the
                // renderer is known to accept.
                (header::CONTENT_TYPE, state.ts_mime.clone()),
                (header::CACHE_CONTROL, "no-store".to_string()),
            ],
            data,
        )
            .into_response(),
        Err(_) => StatusCode::NOT_FOUND.into_response(),
    }
}

// ── HTTP: growing MPEG-TS (the near-live candidate) ─────────────────────────

/// Read the next chunk of a file that is still being written.
///
/// The handle is kept across calls: re-reading the whole file for every
/// chunk would be quadratic in the stream length. Reads wait (up to 400 ms)
/// for `want` bytes to arrive, so a response never ends just because the
/// producer had a quiet moment. Returns `None` only at true end of stream —
/// i.e. once the producer is marked done *and* the file stops growing.
async fn read_growing(
    file: &mut Option<tokio::fs::File>,
    path: &Path,
    pos: &mut u64,
    stop_at: Option<u64>,
    done: &AtomicBool,
) -> Option<Vec<u8>> {
    // Bounded: a file that never appears must not hang the connection.
    let mut open_attempts = 0;
    while file.is_none() {
        match tokio::fs::File::open(path).await {
            Ok(f) => *file = Some(f),
            Err(_) => {
                // Not there yet (or already cleaned up). `serve_live` only
                // routes here once the file exists, so this is transient.
                open_attempts += 1;
                if open_attempts > 50 || done.load(Ordering::SeqCst) {
                    return None;
                }
                tokio::time::sleep(Duration::from_millis(40)).await;
            }
        }
    }
    let f = file.as_mut()?;

    use tokio::io::{AsyncReadExt as _, AsyncSeekExt as _};
    if f.seek(std::io::SeekFrom::Start(*pos)).await.is_err() {
        *file = None;
        return None;
    }

    let want = match stop_at {
        Some(limit) if limit > *pos => (limit - *pos).min(188 * 40) as usize,
        Some(_) => return None,
        None => 188 * 40,
    };
    let mut out = vec![0u8; want];
    let mut got = 0usize;
    let deadline = Instant::now() + Duration::from_millis(400);
    while got < want && Instant::now() < deadline {
        match f.read(&mut out[got..]).await {
            Ok(0) => {
                if done.load(Ordering::SeqCst) && stop_at.is_none() {
                    break;
                }
                if done.load(Ordering::SeqCst) && stop_at.is_some() {
                    // Producer finished: no more bytes will ever arrive.
                    if let Some(limit) = stop_at {
                        if *pos >= limit {
                            break;
                        }
                    }
                }
                tokio::time::sleep(Duration::from_millis(30)).await;
            }
            Ok(n) => {
                got += n;
                *pos += n as u64;
            }
            Err(_) => {
                *file = None;
                return None;
            }
        }
    }
    if got == 0 {
        return None;
    }
    out.truncate(got);
    Some(out)
}

/// Handle for the streaming body's reader state.
type LiveState = (
    PathBuf,
    Option<tokio::fs::File>,
    u64,
    Option<u64>,
    Arc<AtomicBool>,
    Arc<AtomicU64>,
);

async fn next_live_chunk(state: &mut LiveState) -> Option<Vec<u8>> {
    loop {
        let (path, file, pos, stop_at, done, served) = state;
        let chunk = read_growing(file, path, pos, *stop_at, done).await?;
        if chunk.is_empty() {
            continue;
        }
        served.fetch_add(chunk.len() as u64, Ordering::SeqCst);
        return Some(chunk);
    }
}

/// `GET /live.ts` — two shapes, because the renderer's behaviour under each
/// is exactly what this probe exists to discover.
///
/// * **stream** (default) — `200` + chunked, no `Content-Length`. Reads the
///   growing file from byte `--live-edge` (0 = the start) until the producer
///   exits. This is the plain "open the URL and keep reading" model.
/// * **range** (`--range`) — `206` + `Content-Range` over the bytes that exist
///   * now, from `--live-edge` behind the head. The connection ends at the
///   declared end; if the renderer re-requests with the next offset, the join
///   is live. `live_requests` counts how often it does.
async fn serve_live(State(state): State<ProbeState>, headers: HeaderMap) -> Response {
    let path = state.dir.join("live.ts");
    state.live_requests.fetch_add(1, Ordering::SeqCst);

    let head = tokio::fs::metadata(&path)
        .await
        .map(|m| m.len())
        .unwrap_or(0);
    if head == 0 {
        return StatusCode::SERVICE_UNAVAILABLE.into_response();
    }

    let requested = parse_range(&headers, head);
    let start = match requested {
        Some((s, _)) => s,
        // No `Range`: read from the beginning — unless the operator asked to
        // join `--live-edge` bytes behind the head, which is how the join
        // offset is traded for picture age.
        None if state.live_edge > 0 => head.saturating_sub(state.live_edge),
        None => 0,
    };

    let stop_at = if state.range_mode {
        if start > head {
            return StatusCode::SERVICE_UNAVAILABLE.into_response();
        }
        // A renderer asking for exactly today's tail is the normal near-live
        // request: declare one byte and let the reader wait for it to exist.
        Some(head.max(start + 1))
    } else {
        None
    };

    let served = state.live_bytes_served.clone();
    let done = state.done.clone();
    let init: LiveState = (path, None, start, stop_at, done, served);
    let body =
        axum::body::Body::from_stream(futures_util::stream::unfold(init, |mut st| async move {
            let chunk = next_live_chunk(&mut st).await?;
            Some((Ok::<_, std::io::Error>(axum::body::Bytes::from(chunk)), st))
        }));

    if state.range_mode {
        let end = stop_at.expect("range mode sets stop_at");
        return (
            StatusCode::PARTIAL_CONTENT,
            [
                (header::CONTENT_TYPE, state.ts_mime.clone()),
                (header::ACCEPT_RANGES, "bytes".to_string()),
                (
                    header::CONTENT_RANGE,
                    format!("bytes {start}-{}/{}", end - 1, end),
                ),
                (header::CACHE_CONTROL, "no-store".to_string()),
            ],
            body,
        )
            .into_response();
    }

    (
        StatusCode::OK,
        [
            (header::CONTENT_TYPE, state.ts_mime.clone()),
            (header::CACHE_CONTROL, "no-store".to_string()),
        ],
        body,
    )
        .into_response()
}

// ── realtime producers (ffmpeg, diagnostic only) ────────────────────────────

/// Address the TV dials back to: the interface that routes to it.
fn local_ip_for(renderer_host: &str) -> std::io::Result<String> {
    let sock = std::net::UdpSocket::bind("0.0.0.0:0")?;
    sock.connect((renderer_host, 80))?;
    Ok(sock.local_addr()?.ip().to_string())
}

fn ffmpeg() -> &'static str {
    if cfg!(windows) {
        "ffmpeg.exe"
    } else {
        "ffmpeg"
    }
}

struct Producer {
    child: Child,
    /// ffmpeg stderr (a file, not a pipe — an unread pipe deadlocks).
    log: PathBuf,
}

/// Realtime test source → `path`. `-re` is what makes `lag` mean anything:
/// one wall-clock second produces one second of content starting at PTS 0.
///
/// **Argument order matters and is not cosmetic.** ffmpeg treats *any* option
/// that precedes an `-i` as an option for that input, so encoder settings
/// written before the second input are looked up as **decoders** (`Unknown
/// decoder 'libx264'`) and the producer dies silently. Every input is
/// therefore declared first, and all encoder/muxer options come after.
///
/// ffmpeg's stderr goes to a file rather than a pipe: an unread pipe fills up
/// and deadlocks the producer, which would look exactly like "the TV never
/// played it".
fn spawn_realtime(
    label: &'static str,
    path: &Path,
    seconds: u64,
    audio: bool,
) -> std::io::Result<Producer> {
    let log = path.with_extension("ffmpeg.log");
    let log_file = std::fs::File::create(&log)?;
    let err = log_file.try_clone()?;

    let mut cmd = Command::new(ffmpeg());
    cmd.args(["-hide_banner", "-loglevel", "error", "-nostdin"]);
    // `-re` on each input: pace reading, not just the first stream.
    cmd.args(["-re", "-f", "lavfi", "-i", "testsrc=size=640x360:rate=30"]);
    if audio {
        cmd.args([
            "-re",
            "-f",
            "lavfi",
            "-i",
            "sine=frequency=440:sample_rate=48000",
        ]);
    }
    // ── encoder options: only after every `-i` ───────────────────────────
    cmd.args([
        "-c:v",
        "libx264",
        "-preset",
        "ultrafast",
        "-tune",
        "zerolatency",
        // No B-frames and a short GOP: the picture the TV shows must be
        // cheap to decode the moment it arrives.
        "-bf",
        "0",
        "-g",
        "30",
        "-sc_threshold",
        "0",
        "-pix_fmt",
        "yuv420p",
    ]);
    if audio {
        cmd.args(["-c:a", "aac", "-b:a", "64k"]);
    }
    cmd.args(["-t", &seconds.to_string()]);
    // ── muxer options: last, immediately before the output path ──────────
    if label == "hls" {
        let seg = path.parent().unwrap().join("seg_%04d.ts");
        cmd.args([
            "-f",
            "hls",
            "-hls_time",
            "1",
            "-hls_list_size",
            "6",
            // Old segments stay on disk so a slow join can never turn into a
            // spurious 404 (that would be a false negative for requirement 5).
            "-hls_flags",
            "independent_segments",
            "-hls_segment_filename",
        ])
        .arg(seg.to_string_lossy().to_string());
    } else {
        cmd.args(["-f", "mpegts"]);
    }
    cmd.arg(path.to_string_lossy().to_string());
    cmd.stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::from(err));
    let child = cmd.spawn()?;
    Ok(Producer { child, log })
}

/// Producer died? Its own stderr says why — print it instead of guessing.
fn producer_log(producer: &Producer) -> String {
    std::fs::read_to_string(&producer.log)
        .unwrap_or_default()
        .lines()
        .take(8)
        .collect::<Vec<_>>()
        .join("\n  ")
}

/// Block until the artifact the renderer will be pointed at actually exists.
async fn wait_ready(kind: &str, dir: &Path, seconds: u64) -> Result<(), String> {
    let deadline = Instant::now() + Duration::from_secs(seconds + 15);
    loop {
        if Instant::now() > deadline {
            return Err(format!("{kind} never became ready"));
        }
        let ready = match kind {
            "vod" => dir.join("vod.mp4").exists(),
            "hls" => match tokio::fs::read_to_string(dir.join("hls/index.m3u8")).await {
                Ok(pl) => pl.matches("#EXTINF").count() >= 3,
                Err(_) => false,
            },
            _ => tokio::fs::metadata(dir.join("live.ts"))
                .await
                .map(|m| m.len() >= 188 * 100)
                .unwrap_or(false),
        };
        if ready {
            return Ok(());
        }
        tokio::time::sleep(Duration::from_millis(120)).await;
    }
}

/// The static control case: a complete progressive MP4, `faststart` so `moov`
/// is at the front and the TV can start without a second request.
fn make_vod(dir: &Path) -> Result<(), String> {
    let out = dir.join("vod.mp4");
    let status = std::process::Command::new(ffmpeg())
        .args(["-hide_banner", "-loglevel", "error", "-y"])
        .args(["-f", "lavfi", "-i", "testsrc=size=640x360:rate=30"])
        .args(["-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000"])
        .args(["-t", "10"])
        .args([
            "-c:v",
            "libx264",
            "-preset",
            "veryfast",
            "-g",
            "30",
            "-pix_fmt",
            "yuv420p",
            "-c:a",
            "aac",
            "-b:a",
            "64k",
            "-movflags",
            "+faststart",
        ])
        .arg(&out)
        .status()
        .map_err(|e| format!("ffmpeg not runnable: {e}"))?;
    if !status.success() {
        return Err(format!("ffmpeg exited {status}"));
    }
    Ok(())
}

// ── measurement ─────────────────────────────────────────────────────────────

struct Outcome {
    name: &'static str,
    mime: String,
    url: String,
    error: Option<String>,
    start_ms: Option<u128>,
    join_ms: Option<u128>,
    lag_ms: Option<i64>,
    readings: usize,
    seek_ms: Option<u128>,
    seek_err: Option<String>,
    pause_ms: Option<u128>,
    resume_ms: Option<u128>,
}

impl Outcome {
    fn accepted(&self) -> bool {
        self.error.is_none() && self.start_ms.is_some()
    }
}

/// Poll `GetPositionInfo` for the whole window.
///
/// * `start_ms` — `Play` → first non-zero position: how long the TV took to
///   react to the push at all.
/// * `lag_ms`  — `(now − stream_start) − position`: how old the picture on the
///   TV is, measured against the wall clock of the realtime producer.
async fn watch_position(
    transport: &AvTransport,
    play_at: Instant,
    stream_start: Option<Instant>,
    watch_secs: u64,
) -> (Option<u128>, Option<i64>, usize) {
    let mut start_ms: Option<u128> = None;
    let mut last: Option<(Instant, i64)> = None;
    let mut readings = 0usize;
    let deadline = Instant::now() + Duration::from_secs(watch_secs);

    while Instant::now() < deadline {
        if let Ok(info) = transport.get_position_info().await {
            if info.rel_time_ms > 0 {
                let now = Instant::now();
                readings += 1;
                if start_ms.is_none() {
                    start_ms = Some(now.duration_since(play_at).as_millis());
                }
                last = Some((now, info.rel_time_ms));
            }
        }
        tokio::time::sleep(Duration::from_millis(100)).await;
    }

    let lag = match (stream_start, last) {
        (Some(ss), Some((when, pos))) => Some(when.duration_since(ss).as_millis() as i64 - pos),
        _ => None,
    };
    (start_ms, lag, readings)
}

/// Seek / pause / resume round-trips — the other half of requirement 5's list
/// of "any in-app action".
async fn probe_transport(transport: &AvTransport, outcome: &mut Outcome) {
    match transport.seek(3_000).await {
        Err(e) => outcome.seek_err = Some(e),
        Ok(()) => {
            let t0 = Instant::now();
            let deadline = t0 + Duration::from_secs(5);
            while Instant::now() < deadline {
                match transport.get_position_info().await {
                    Ok(info) if info.rel_time_ms >= 2_800 => {
                        outcome.seek_ms = Some(t0.elapsed().as_millis());
                        break;
                    }
                    Ok(_) => {}
                    Err(e) => {
                        outcome.seek_err = Some(e);
                        break;
                    }
                }
                tokio::time::sleep(Duration::from_millis(80)).await;
            }
        }
    }

    let t0 = Instant::now();
    if transport.pause().await.is_err() {
        return;
    }
    // One `GetPositionInfo` per sample: two would double the SOAP traffic and
    // compare readings taken at different moments.
    let mut prev: Option<i64> = None;
    let mut frozen = 0usize;
    let deadline = t0 + Duration::from_secs(5);
    while Instant::now() < deadline && frozen < 2 {
        if let Ok(info) = transport.get_position_info().await {
            match prev {
                Some(p) if p == info.rel_time_ms => frozen += 1,
                _ => frozen = 0,
            }
            prev = Some(info.rel_time_ms);
        }
        tokio::time::sleep(Duration::from_millis(120)).await;
    }
    if frozen >= 2 {
        outcome.pause_ms = Some(t0.elapsed().as_millis());
    }

    let t1 = Instant::now();
    if transport.play().await.is_err() {
        return;
    }
    let mut before = prev.unwrap_or(-1);
    let deadline = t1 + Duration::from_secs(5);
    while Instant::now() < deadline {
        if let Ok(info) = transport.get_position_info().await {
            if info.rel_time_ms > before {
                outcome.resume_ms = Some(t1.elapsed().as_millis());
                break;
            }
            before = info.rel_time_ms;
        }
        tokio::time::sleep(Duration::from_millis(80)).await;
    }
}

// ── main ────────────────────────────────────────────────────────────────────

#[tokio::main]
async fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    if has_flag(&args, "--help") || has_flag(&args, "-h") {
        usage();
        return;
    }

    let watch_secs = arg_num::<u64>(&args, "--watch", 20);
    let n_ms = arg_num::<i64>(&args, "--n", 1000);
    let live_edge = arg_num::<u64>(&args, "--live-edge", 0);
    let range_mode = has_flag(&args, "--range");
    let audio = !has_flag(&args, "--no-audio");
    let hls_mime =
        arg_value(&args, "--hls-mime").unwrap_or_else(|| "application/vnd.apple.mpegurl".into());
    let ts_mime = arg_value(&args, "--ts-mime").unwrap_or_else(|| "video/mp2t".into());
    let which = arg_value(&args, "--probe").unwrap_or_else(|| "all".into());

    // ── target renderer ───────────────────────────────────────────────────
    let control_url = match arg_value(&args, "--control-url") {
        Some(u) => u,
        None => {
            let secs = arg_num::<u64>(&args, "--timeout", 4);
            match discover_devices(Duration::from_secs(secs)).await {
                Ok(list) if list.is_empty() => {
                    eprintln!(
                        "no DLNA renderer answered in {secs}s.\n\
                         Is the TV on the same LAN, with casting/投屏 enabled?"
                    );
                    return;
                }
                Ok(list) => {
                    println!("{} renderer(s) found:\n", list.len());
                    for d in &list {
                        println!("  {}\n    control  {}\n", d.friendly_name, d.control_url);
                    }
                    println!("re-run with --control-url <control_url>");
                    return;
                }
                Err(e) => {
                    eprintln!("SSDP discovery failed: {e}");
                    return;
                }
            }
        }
    };

    let renderer_host = host_of(&control_url);
    let local_ip = match arg_value(&args, "--local-ip") {
        Some(ip) => ip,
        None => {
            match local_ip_for(&renderer_host) {
                Ok(ip) => ip,
                Err(e) => {
                    eprintln!("cannot work out the address the TV should dial back to ({e}); pass --local-ip");
                    return;
                }
            }
        }
    };

    println!("=== container_probe — diagnostic only — not a deliverable ===");
    println!("renderer   {control_url}");
    println!("latency budget N = {n_ms} ms\n");

    // ── workspace + artifacts ─────────────────────────────────────────────
    let dir = std::env::temp_dir().join(format!("beadline-container-probe-{}", std::process::id()));
    let hls_dir = dir.join("hls");
    if let Err(e) = std::fs::create_dir_all(&hls_dir) {
        eprintln!("cannot create {}: {e}", dir.display());
        return;
    }

    let state = ProbeState {
        dir: dir.clone(),
        hls_mime,
        ts_mime,
        live_edge,
        range_mode,
        done: Arc::new(AtomicBool::new(false)),
        live_bytes_served: Arc::new(AtomicU64::new(0)),
        live_requests: Arc::new(AtomicU64::new(0)),
    };

    let app = Router::new()
        .route("/vod.mp4", get(serve_vod))
        .route("/hls/index.m3u8", get(serve_playlist))
        .route("/hls/{file}", get(serve_segment))
        .route("/live.ts", get(serve_live))
        .with_state(state.clone());

    let listener = match tokio::net::TcpListener::bind(("0.0.0.0", 0)).await {
        Ok(l) => l,
        Err(e) => {
            eprintln!("cannot bind the probe HTTP server: {e}");
            return;
        }
    };
    let port = listener.local_addr().expect("listener address").port();
    let base = format!("http://{local_ip}:{port}");
    tokio::spawn(async move {
        let _ = axum::serve(listener, app).await;
    });
    println!("serving on {base}   (bound 0.0.0.0:{port})");

    // ── candidates, in the order they are worth learning about ────────────
    let want = |name: &str| which == "all" || which == name;
    let mut outcomes: Vec<Outcome> = Vec::new();

    if want("vod") {
        println!("[1/3] progressive MP4 (control case — whole file available at Play)");
        match make_vod(&dir) {
            Err(e) => outcomes.push(failed("vod", "video/mp4", &base, e)),
            Ok(()) => match wait_ready("vod", &dir, 10).await {
                Err(e) => outcomes.push(failed("vod", "video/mp4", &base, e)),
                Ok(()) => outcomes.push(
                    play_and_watch(
                        &control_url,
                        "vod",
                        "video/mp4",
                        &format!("{base}/vod.mp4"),
                        None,
                        watch_secs,
                    )
                    .await,
                ),
            },
        }
        println!();
    }

    let mut producers: Vec<Producer> = Vec::new();
    let seconds = watch_secs + 5;

    if want("hls") {
        println!("[2/3] HLS — sliding playlist, ffmpeg -re (buffer ≈ 3 segments)");
        match spawn_realtime("hls", &hls_dir.join("index.m3u8"), seconds, audio) {
            Err(e) => outcomes.push(failed(
                "hls",
                "application/vnd.apple.mpegurl",
                &base,
                e.to_string(),
            )),
            Ok(p) => {
                producers.push(p);
                let log = producer_log(producers.last().expect("just pushed"));
                match wait_ready("hls", &dir, seconds).await {
                    Err(e) => outcomes.push(failed(
                        "hls",
                        "application/vnd.apple.mpegurl",
                        &base,
                        if log.is_empty() {
                            e
                        } else {
                            format!("{e}\n  ffmpeg: {log}")
                        },
                    )),
                    Ok(()) => {
                        let stream_start = Instant::now();
                        outcomes.push(
                            play_and_watch(
                                &control_url,
                                "hls",
                                "application/vnd.apple.mpegurl",
                                &format!("{base}/hls/index.m3u8"),
                                Some(stream_start),
                                watch_secs,
                            )
                            .await,
                        );
                    }
                }
            }
        }
        println!();
    }

    if want("ts") {
        println!(
            "[3/3] growing MPEG-TS — ffmpeg -re, served {} from {} byte(s) behind the head",
            if range_mode {
                "206 Range"
            } else {
                "chunked 200"
            },
            live_edge
        );
        match spawn_realtime("ts", &dir.join("live.ts"), seconds, audio) {
            Err(e) => outcomes.push(failed("ts", &state.ts_mime.clone(), &base, e.to_string())),
            Ok(p) => {
                producers.push(p);
                let log = producer_log(producers.last().expect("just pushed"));
                match wait_ready("ts", &dir, seconds).await {
                    Err(e) => outcomes.push(failed(
                        "ts",
                        "video/mp2t",
                        &base,
                        if log.is_empty() {
                            e
                        } else {
                            format!("{e}\n  ffmpeg: {log}")
                        },
                    )),
                    Ok(()) => {
                        let stream_start = Instant::now();
                        let outcome = play_and_watch(
                            &control_url,
                            "ts",
                            &state.ts_mime.clone(),
                            &format!("{base}/live.ts"),
                            Some(stream_start),
                            watch_secs,
                        )
                        .await;
                        if has_flag(&args, "--seek") || has_flag(&args, "--pause") {
                            if outcome.accepted() {
                                let transport = AvTransport::new(&control_url);
                                let mut o = outcome;
                                probe_transport(&transport, &mut o).await;
                                outcomes.push(o);
                            } else {
                                outcomes.push(outcome);
                            }
                        } else {
                            outcomes.push(outcome);
                        }
                    }
                }
            }
        }
        println!();
    }

    // ── verdict ───────────────────────────────────────────────────────────
    for o in &outcomes {
        report(o, n_ms);
    }
    if which == "ts" || which == "all" {
        println!(
            "live.ts: {} bytes streamed across {} request(s)\n",
            state.live_bytes_served.load(Ordering::SeqCst),
            state.live_requests.load(Ordering::SeqCst)
        );
    }

    println!(
        "req 5 verdict (N = {n_ms} ms) — M0b decides whether requirement 5 is reachable at all"
    );
    println!("  accept the transport only if `accepted` AND (live) `lag` ≤ N.");

    for p in &mut producers {
        let _ = p.child.kill().await;
        let _ = p.child.wait().await;
    }
    state.done.store(true, Ordering::SeqCst);
    std::thread::sleep(Duration::from_millis(300));
    let _ = std::fs::remove_dir_all(&dir);
}

// ── small helpers ───────────────────────────────────────────────────────────

fn host_of(url: &str) -> String {
    let rest = url.split_once("://").map(|(_, r)| r).unwrap_or(url);
    let authority = rest.split(['/', '?', '#']).next().unwrap_or(rest);
    match authority.rsplit_once(':') {
        Some((h, port)) if port.chars().all(|c| c.is_ascii_digit()) => h.to_string(),
        _ => authority.to_string(),
    }
}

fn failed(name: &'static str, mime: &str, base: &str, reason: String) -> Outcome {
    eprintln!("  rejected: {reason}");
    Outcome {
        name,
        mime: mime.to_string(),
        url: format!("{base}/…"),
        error: Some(reason),
        start_ms: None,
        join_ms: None,
        lag_ms: None,
        readings: 0,
        seek_ms: None,
        seek_err: None,
        pause_ms: None,
        resume_ms: None,
    }
}

/// `SetAVTransportURI` → `Play` → watch the reported position for the window.
async fn play_and_watch(
    control_url: &str,
    name: &'static str,
    mime: &str,
    url: &str,
    stream_start: Option<Instant>,
    watch_secs: u64,
) -> Outcome {
    let transport = AvTransport::new(control_url.to_string());
    let didl = build_didl_lite(
        "Beadline container probe",
        url,
        mime,
        upnp_class_for(mime),
        None,
    );
    let mut outcome = Outcome {
        name,
        mime: mime.to_string(),
        url: url.to_string(),
        error: None,
        start_ms: None,
        join_ms: stream_start.map(|s| s.elapsed().as_millis()),
        lag_ms: None,
        readings: 0,
        seek_ms: None,
        seek_err: None,
        pause_ms: None,
        resume_ms: None,
    };

    if let Err(e) = transport.set_uri(url, &didl).await {
        outcome.error = Some(format!("SetAVTransportURI failed: {e}"));
        eprintln!(
            "  rejected: {}",
            outcome.error.as_deref().unwrap_or_default()
        );
        return outcome;
    }
    let play_at = Instant::now();
    if let Err(e) = transport.play().await {
        outcome.error = Some(format!("Play failed: {e}"));
        eprintln!(
            "  rejected: {}",
            outcome.error.as_deref().unwrap_or_default()
        );
        return outcome;
    }

    let (start_ms, lag_ms, readings) =
        watch_position(&transport, play_at, stream_start, watch_secs).await;
    outcome.start_ms = start_ms;
    outcome.lag_ms = lag_ms;
    outcome.readings = readings;
    if outcome.start_ms.is_none() {
        outcome.error = Some("position never advanced (renderer never started the stream)".into());
        eprintln!(
            "  rejected: {}",
            outcome.error.as_deref().unwrap_or_default()
        );
    }
    let _ = transport.stop().await;
    outcome
}

fn report(o: &Outcome, n_ms: i64) {
    println!("──────── {}", o.name);
    println!("  url        {}", o.url);
    println!("  mime       {}", o.mime);
    match &o.error {
        Some(e) => println!("  accepted   NO — {e}"),
        None => {
            println!("  accepted   yes ({} position readings)", o.readings);
            println!(
                "  start_ms   {}",
                o.start_ms
                    .map(|v| format!("{v} ms"))
                    .unwrap_or_else(|| "—".into())
            );
            if let Some(j) = o.join_ms {
                println!("  join       {j} ms of stream already produced at Play");
            }
            match o.lag_ms {
                Some(l) => {
                    let mark = if l <= n_ms { "WITHIN" } else { "OVER" };
                    println!("  lag        {l} ms   [{mark} N={n_ms}]");
                }
                None => println!("  lag        n/a (not a realtime stream)"),
            }
        }
    }
    if let Some(e) = &o.seek_err {
        println!("  seek       failed — {e}");
    } else if let Some(s) = o.seek_ms {
        println!("  seek       {s} ms");
    } else {
        println!("  seek       not measured");
    }
    match (o.pause_ms, o.resume_ms) {
        (Some(p), Some(r)) => println!("  pause/resume  pause {p} ms, resume {r} ms"),
        (Some(p), None) => println!("  pause/resume  pause {p} ms, resume not confirmed"),
        _ => println!("  pause/resume  not measured"),
    }
    println!();
}
