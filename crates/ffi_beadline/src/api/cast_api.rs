//! FRB API: cast hand-off — DLNA renderers (乐播投屏 / Bilibili TV / generic
//! DMRs).
//!
//! All logic lives in `beadline-cast` (SSDP discovery, AVTransport control,
//! media serving). This module is a thin adapter:
//!
//! - `discover_cast_devices` — SSDP + mDNS + automatic subnet browse; this is
//!   the only discovery entry point and runs only when the picker opens
//! - `cast_stop_discovery` — tears the listeners down when the picker closes
//! - `cast_start` — ensure the media server is running, register media, then
//!   hand off playback to the TV with `SetAVTransportURI` + `Play`
//! - `cast_play/pause/seek/set_volume/stop` — remote-control commands
//! - `watch_cast_status` — JSON snapshots (`CastStatusSnapshot`) pushed as an
//!   FRB stream; a DLNA renderer has no status channel, so we poll
//!   `GetPositionInfo`/`GetTransportInfo` once a second
//!
//! Google Cast (Chromecast / Google TV) was removed by user decision: DLNA is
//! the transport for the devices this app is used with, and a Cast receiver
//! needs internet to load its page while DLNA is pure LAN. See the crate docs
//! of `beadline-cast`.
//!
//! Dart stays a thin shell: widgets view `CastStatusSnapshot` and send simple
//! commands, mirroring the all-in-Rust strategy (a future Dioxus UI would talk
//! to the same crate unchanged).

use std::collections::HashMap;
use std::path::Path;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use beadline_capture::renderer::{Layout, StyleConfig};
use beadline_cast::cast_plan::{
    CachedRendition, CastFacts, CastGeometry, CastSource, SelectedAudio, SourceShape, plan_cast,
};
use beadline_cast::dlna::{AvTransport, build_didl_lite, query_max_video_height, upnp_class_for};
use beadline_cast::server::{CastMediaServer, MediaEntry};
use beadline_picture::encode::HwOptions;
use beadline_picture::pipeline::{
    LEAD_SECONDS, LiveStyle, Options, PicturePipeline, STYLE_REWIND_MARGIN_SECONDS, SharedLive,
    SourceSwap, SwapReport, validate_cast_source_for_output,
};
use tokio::sync::broadcast;

use beadline_cache::{CacheSelection, PrefixHit};

use crate::api::{cache_api, cache_key};
use crate::frb_generated::StreamSink;

// Re-export the cast crate's types so FRB mirrors them.
pub use beadline_cast::state::{
    CastDevice, CastMedia, CastPhase, CastPlayerState, CastStatusSnapshot, LyricStyle,
};

use crate::api::sharing_api::resolve_local_ip;

// ---------------------------------------------------------------------------
// FRB mirrors for cast types
// ---------------------------------------------------------------------------

#[flutter_rust_bridge::frb(mirror(CastDevice))]
#[frb(unignore)]
pub struct _CastDevice {
    pub friendly_name: String,
    pub uuid: String,
    pub model: String,
    pub host: String,
    pub port: u16,
    /// Always `"dlna"`. Kept because the picker shows it and it is part of
    /// the wire shape across the bridge.
    pub protocol: String,
    /// Absolute `AVTransport` control URL.
    pub control_url: Option<String>,
    /// Absolute `ConnectionManager` control URL, when advertised.
    pub connection_manager_url: Option<String>,
}

#[flutter_rust_bridge::frb(mirror(CastMedia))]
#[frb(unignore)]
pub struct _CastMedia {
    pub kind: String,
    pub path_or_url: String,
    pub title: String,
    pub duration_ms: Option<i64>,
    pub video_offset_ms: i64,
    pub audio_path_or_url: Option<String>,
    pub lyrics_blrc: Option<String>,
    pub style: Option<LyricStyle>,
    /// See [`beadline_cast::state::CastMedia::font_data`].
    pub font_data: Vec<u8>,
    /// See [`beadline_cast::state::CastMedia::media_id`].
    pub media_id: String,
    /// See [`beadline_cast::state::CastMedia::smooth_source_switch`].
    pub smooth_source_switch: bool,
    /// See [`beadline_cast::state::CastMedia::smooth_song_switch`].
    pub smooth_song_switch: bool,
    /// See [`beadline_cast::state::CastMedia::audio_offset_ms`].
    pub audio_offset_ms: i64,
    /// See [`beadline_cast::state::CastMedia::lyric_offset_ms`].
    pub lyric_offset_ms: i64,
    /// Encoder choice: 0 = auto, 1 = software, 2 = hardware or fail.
    pub hw_encode: u8,
}

/// Lyric-layer style for the compositor (see
/// [`beadline_cast::state::LyricStyle`]).
#[flutter_rust_bridge::frb(mirror(LyricStyle))]
#[frb(unignore)]
pub struct _LyricStyle {
    pub lyrics_mode: String,
    pub enable_progress: bool,
    pub fade_delay_s: i64,
    pub preview_threshold_s: i64,
    pub countdown_threshold_s: i64,
    pub countdown_display_s: i64,
    pub countdown_dot_size: f32,
}

#[flutter_rust_bridge::frb(mirror(CastPhase))]
#[frb(unignore)]
pub enum _CastPhase {
    Idle,
    Connecting,
    Connected,
    Loading,
    Playing,
    Paused,
    Buffering,
    Error,
}

#[flutter_rust_bridge::frb(mirror(CastPlayerState))]
#[frb(unignore)]
pub enum _CastPlayerState {
    Idle,
    Playing,
    Paused,
    Buffering,
}

#[flutter_rust_bridge::frb(mirror(CastStatusSnapshot))]
#[frb(unignore)]
pub struct _CastStatusSnapshot {
    pub phase: CastPhase,
    pub device_name: Option<String>,
    pub player_state: Option<CastPlayerState>,
    pub position_ms: i64,
    pub duration_ms: i64,
    pub volume: f64,
    pub muted: bool,
    pub message: Option<String>,
}

// ---------------------------------------------------------------------------
// Global cast core
// ---------------------------------------------------------------------------

/// One in-process cast core: a media server plus at most one active DLNA
/// renderer.
///
/// What was last handed to a renderer with `SetAVTransportURI`.
#[derive(Debug, Clone, PartialEq, Eq)]
struct PushedUri {
    content_url: String,
    path_or_url: String,
    audio_path_or_url: Option<String>,
    title: String,
}

/// Whether `SetAVTransportURI` has to be issued again.
///
/// Re-pushing an *identical* URI makes a renderer drop its buffer and
/// re-buffer from zero — a visible wait, and exactly what requirement 3
/// forbids for an in-app settings change. The media identity is part of the
/// key because the content URL is session-scoped: a song change swaps the
/// bytes behind an address that does not move, and the renderer does need to
/// be told to re-read them.
fn needs_uri_push(previous: Option<&PushedUri>, content_url: &str, media: &CastMedia) -> bool {
    let Some(prev) = previous else {
        return true;
    };
    prev.content_url != content_url
        || prev.path_or_url != media.path_or_url
        || prev.audio_path_or_url != media.audio_path_or_url
        || prev.title != media.title
}

/// Whether the current target has to be torn down before starting.
///
/// Stopping the renderer is a disconnect: it costs a re-buffer even when the
/// URL does not move. Re-entering `cast_start` for a playback-settings change
/// on the *same* DLNA renderer must therefore keep the open AVTransport
/// connection; only a change of target forces a teardown.
fn should_disconnect(
    current: Option<&CastDevice>,
    next: &CastDevice,
    has_live_target: bool,
) -> bool {
    if !has_live_target {
        return true;
    }
    match current {
        None => true,
        // A different renderer, or the same one reached through a different
        // control URL, must be torn down.
        Some(cur) => cur.uuid != next.uuid || cur.control_url != next.control_url,
    }
}

struct CastCore {
    media_server: CastMediaServer,
    /// The active renderer.
    dlna: tokio::sync::RwLock<Option<Arc<DlnaTarget>>>,
    status_tx: broadcast::Sender<String>,
    media_token: tokio::sync::RwLock<Option<String>>,
    /// The renderer we are currently holding, so a re-entering `cast_start`
    /// can tell "same device, new settings" from "different device".
    current_device: tokio::sync::RwLock<Option<CastDevice>>,
    /// What was last handed to the renderer with `SetAVTransportURI`.
    dlna_pushed: tokio::sync::RwLock<Option<PushedUri>>,
    /// The picture pipeline burning lyrics into the served video, if any.
    ///
    /// A standard mutex rather than an async one: it is held only for field
    /// assignment, never across an await, and one of the assignments has to
    /// happen from the thread-spawning side.
    pipeline: Mutex<Option<PipelineHandle>>,
    /// The source timeline of the running picture stream: where the
    /// muxer's zero maps to on the song, and the song's total duration.
    /// Read by `cast_start_dlna` so the app's seek bar can show the song's
    /// timeline instead of the tail's.
    timeline: Mutex<Option<StreamTimeline>>,
    /// The media last handed to the renderer, so a seek can restart the
    /// picture pipeline from a new position without asking Dart for it again.
    active_media: tokio::sync::RwLock<Option<CastMedia>>,
    /// Largest picture height each renderer advertised through
    /// `ConnectionManager`, keyed by UUID. A TV's sink capabilities do not
    /// change mid-session, so this avoids a SOAP round trip on every seek or
    /// settings change.
    target_heights: Mutex<HashMap<String, u32>>,
}

/// An active DLNA session.
///
/// DLNA has no status channel: the renderer only answers when asked. So the
/// snapshot lives here, refreshed by a once-a-second poller, and
/// `cast_status_poll` reads the same struct the poller writes — the Dart side
/// cannot tell the difference from a Cast receiver pushing events.
/// Where a seamless **song** change restarts the app's clock.
struct SongSeam {
    /// Renderer-relative time the new song begins at.
    at_rel_ms: i64,
    /// The new song's duration, ms.
    duration_ms: i64,
}

struct DlnaTarget {
    transport: AvTransport,
    /// Latest snapshot for this renderer.
    status: tokio::sync::RwLock<CastStatusSnapshot>,
    /// Added to the renderer's relative position. The muxer anchors its
    /// first PTS at zero, so a stream started at 3:20 still reports 0 from
    /// the renderer; this restores the song timeline for the app.
    position_offset_ms: i64,
    /// The whole song's duration, overriding the tail's playlist duration.
    duration_override_ms: i64,
    /// True once this load has actually begun playback. A cast started while
    /// the app is paused is only loaded, and the renderer keeps reporting
    /// `STOPPED`; that is a paused session, not an ended one. Only a
    /// `STOPPED` *after* playback began means the media ended.
    ever_started: AtomicBool,
    /// Set when this renderer's AVTransport status is unusable for the
    /// composited stream (observed on 乐播: it reports `STOPPED` and an empty
    /// `TrackURI`/`RelTime` while its internal player is visibly playing our
    /// HLS). The producer clock then owns the app-visible position.
    stream_clock: AtomicBool,
    /// Consecutive `STOPPED`/`NO_MEDIA_PRESENT` polls. Latch `stream_clock`
    /// only after the stream is genuinely live and the renderer has stayed
    /// stopped for a couple of seconds, not during its startup transition.
    idle_polls: AtomicU32,
    /// Producer-clock position and when it was last advanced.
    clock: Mutex<StreamClock>,
    /// Latest song seam, if a seamless song change restarted the song clock.
    song_seam: Mutex<Option<SongSeam>>,
    /// Id of the producer's last swap this target has applied.
    seen_swap_id: AtomicU64,
    /// What the app asked the renderer to do. Needed when a lying transport
    /// reports `STOPPED`: the producer clock must restore `Playing` rather
    /// than freeze the session on the idle snapshot that caused the latch.
    play_intent: AtomicBool,
}

impl DlnaTarget {
    /// App position and duration for a renderer-relative time.
    ///
    /// Before a seamless song change's seam this is the old song's timeline;
    /// after it, the new song's, which restarts at zero at the seam. A
    /// same-song source change never installs a seam, so this is the plain
    /// `offset + rel` mapping it has always been.
    fn song_position(&self, rel_ms: i64, fallback_duration_ms: i64) -> (i64, i64) {
        if let Ok(seam) = self.song_seam.lock() {
            if let Some(seam) = seam.as_ref() {
                if rel_ms >= seam.at_rel_ms {
                    return ((rel_ms - seam.at_rel_ms).max(0), seam.duration_ms);
                }
            }
        }
        let position = rel_ms.saturating_add(self.position_offset_ms).max(0);
        let duration = if self.duration_override_ms > 0 {
            self.duration_override_ms
        } else {
            fallback_duration_ms
        };
        (position, duration)
    }
}

#[derive(Debug, Clone, Copy)]
struct StreamClock {
    position_ms: i64,
    updated_at: Instant,
}

static CAST_CORE: OnceLock<CastCore> = OnceLock::new();

fn cast_core() -> &'static CastCore {
    CAST_CORE.get_or_init(|| {
        let (status_tx, _) = broadcast::channel(64);
        CastCore {
            media_server: CastMediaServer::new(),
            dlna: tokio::sync::RwLock::new(None),
            status_tx,
            media_token: tokio::sync::RwLock::new(None),
            current_device: tokio::sync::RwLock::new(None),
            dlna_pushed: tokio::sync::RwLock::new(None),
            pipeline: Mutex::new(None),
            timeline: Mutex::new(None),
            active_media: tokio::sync::RwLock::new(None),
            target_heights: Mutex::new(HashMap::new()),
        }
    })
}

// ---------------------------------------------------------------------------
// Local preview: the cast pipeline without a renderer
// ---------------------------------------------------------------------------

/// A second core for the export screen's live preview.
///
/// Deliberately not the cast core: entering the export screen must never
/// evict a running cast pipeline, and the two servers must be able to run at
/// the same time. Everything else is identical, because the preview *is* the
/// cast stream — same decoder, compositor, encoder, segmenter and playlist.
static PREVIEW_CORE: OnceLock<CastCore> = OnceLock::new();

fn preview_core() -> &'static CastCore {
    PREVIEW_CORE.get_or_init(|| {
        let (status_tx, _) = broadcast::channel(64);
        CastCore {
            media_server: CastMediaServer::new(),
            dlna: tokio::sync::RwLock::new(None),
            status_tx,
            media_token: tokio::sync::RwLock::new(None),
            current_device: tokio::sync::RwLock::new(None),
            dlna_pushed: tokio::sync::RwLock::new(None),
            pipeline: Mutex::new(None),
            timeline: Mutex::new(None),
            active_media: tokio::sync::RwLock::new(None),
            target_heights: Mutex::new(HashMap::new()),
        }
    })
}

/// Start (or restart) the local preview at `start_ms` and return the URL the
/// app should play.
///
/// Seeking is a restart, exactly as it is for a cast: the playlist is live and
/// has no seekable timeline, so a new position means a new producer. The
/// previous one is retired first (`stop_picture_pipeline` names its reason).
pub async fn preview_start(media: CastMedia, start_ms: i64) -> Result<String, String> {
    let core = preview_core();
    stop_picture_pipeline(core, "preview restart");
    if let Some(stale) = core.media_token.write().await.take() {
        core.media_server.remove_media(&stale).await;
    }

    let entry = MediaEntry::new(
        media.kind.clone(),
        media.path_or_url.clone(),
        media.lyrics_blrc.as_deref(),
        media.style.clone(),
        media.video_offset_ms,
    );
    let media_token = core.media_server.register_media(entry).await;
    let base_url = match core.media_server.bound_addr().await {
        Some(_) => core.media_server.public_base_url("127.0.0.1").await,
        None => {
            core.media_server.start().await?;
            core.media_server.public_base_url("127.0.0.1").await
        }
    };

    match prepare_picture_pipeline(
        core,
        &media,
        &media_token,
        &base_url,
        start_ms.max(0),
        None,
        SwapMode::Off,
    )
    .await
    {
        Ok(Prepared::Hls(_)) => {
            let url = hls_playlist_url(&base_url, &media_token);
            tracing::info!("preview: streaming {url}");
            eprintln!("[preview] HLS ready at {url}");
            *core.media_token.write().await = Some(media_token);
            *core.active_media.write().await = Some(media);
            Ok(url)
        }
        Ok(Prepared::Plain) => {
            let url = format!("{base_url}/cast/media/{media_token}");
            *core.media_token.write().await = Some(media_token);
            *core.active_media.write().await = Some(media);
            Ok(url)
        }
        Ok(Prepared::SwappedInPlace) => Err("preview cannot start in place".to_string()),
        Err(PrepareError {
            message,
            session_survived,
        }) => {
            core.media_server.remove_media(&media_token).await;
            if !session_survived {
                stop_picture_pipeline(core, "preview failed");
            }
            Err(message)
        }
    }
}

/// Retire the preview producer and its media route.
pub async fn preview_stop() -> Result<(), String> {
    let core = preview_core();
    stop_picture_pipeline(core, "preview stop");
    if let Some(stale) = core.media_token.write().await.take() {
        core.media_server.remove_media(&stale).await;
    }
    core.media_server.end_session().await;
    Ok(())
}

/// Whether a preview producer is still running.
pub fn preview_is_active() -> bool {
    preview_core()
        .pipeline
        .lock()
        .map(|slot| {
            slot.as_ref()
                .is_some_and(|handle| !handle.done.load(Ordering::Relaxed))
        })
        .unwrap_or(false)
}

// ---------------------------------------------------------------------------
// Discovery
// ---------------------------------------------------------------------------

/// Browse for DLNA renderers for up to `timeout_ms` (default 8000).
///
/// Discovery first checks the cache populated by the passive SSDP/mDNS
/// listeners — which see multicast advertisements and, on KTV/hotel networks,
/// the **unicast** `NOTIFY` the TV sends to the phone after the venue's
/// QR-code authentication. It returns immediately when the cache has a
/// device, and otherwise as soon as a listener or one of the active scans
/// (SSDP, mDNS, automatic `/24` TCP probe) finds one. The timeout only bounds
/// the wait when nothing answers.
pub async fn discover_cast_devices(timeout_ms: Option<u32>) -> Result<Vec<CastDevice>, String> {
    let timeout = Duration::from_millis(timeout_ms.unwrap_or(8000).max(500) as u64);
    beadline_cast::discovery::discover_devices(timeout).await
}

/// Drop the discovery cache so the next browse re-scans the network.
///
/// The picker's "search again" uses this after the user moves to another room
/// (the old TV would otherwise be returned from cache instantly).
#[flutter_rust_bridge::frb(sync)]
pub fn cast_forget_devices() {
    beadline_cast::discovery::clear_cached_devices();
}

/// Stop the passive discovery listeners and any scan in flight.
///
/// Called when the cast picker closes, so SSDP/mDNS are bound only while the
/// user is choosing a device. The cache is kept: the next picker open paints
/// instantly and refreshes in the background.
pub async fn cast_stop_discovery() {
    beadline_cast::discovery::stop_discovery().await;
}

/// Debug-only: probe one host directly for a DLNA renderer, bypassing SSDP.
///
/// This is for local-renderer development and `adb reverse`; it is not the
/// normal cast path and release builds do not expose an address field. On a
/// network where `discover_cast_devices` fails, the correct fix is to restore
/// discovery reachability (AP isolation/host firewall), not to ask the user
/// for the TV's IP.
///
/// `target` may be a bare host (`192.168.1.50`), `host:port`, or a full
/// description URL; the common description paths are tried on the usual
/// renderer ports when no port is given.
pub async fn cast_probe_manual(target: String) -> Result<CastDevice, String> {
    beadline_cast::discovery::probe_device(&target).await
}

/// Pin the cast media server to a fixed TCP port, or `None` for ephemeral.
///
/// A host firewall (e.g. NixOS `networking.firewall`) drops inbound on ports
/// it does not list, and an ephemeral port changes every run — so the renderer
/// silently never fetches the stream. Pin the server to a port the firewall
/// allows and the cast becomes reachable. Read on the first bind of a session,
/// so set it before the first cast. When unset, the `BEADLINE_CAST_PORT`
/// environment variable is consulted, then an ephemeral port is used.
pub fn cast_set_media_port(port: Option<u16>) {
    cast_core().media_server.set_preferred_port(port);
}

/// The port the media server is pinned to, or `None` when ephemeral.
pub fn cast_media_port() -> Option<u16> {
    let pinned = cast_core().media_server.preferred_port();
    (pinned != 0).then_some(pinned)
}

/// Probe the (first) video stream's `(width, height)` of a media file.
/// Uses a pure-Rust container parser — no ffmpeg dependency.
/// Returns `None` when the file cannot be read or has no video stream.
pub async fn probe_video_resolution(path: String) -> Option<(u32, u32)> {
    beadline_cast::probe::probe_video_resolution(&path)
}

/// Whether a media source can be piped to a black-box renderer at all — the
/// same per-file gate `cast_start` runs, exposed so the queue can skip an
/// uncastable song *before* retiring the picture pipeline that is currently
/// serving the TV (the pipeline only stops once the next source is proven
/// good, so a bad file never blanks the stream).
///
/// Remote URLs are always castable — the renderer plays them directly — so
/// only local files are judged, on the conditions a mid-session switch is
/// refused for: missing file, no video track, a codec the compositor cannot
/// decode (anything other than H.264/AV1), more than 60 fps, or an output
/// larger than 1920 px per side after fitting to a 1080p ceiling. A 4K source
/// is therefore queued — the pipeline downscales it to the selected TV's
/// ceiling. Files above the software pixel-rate measurement only log a
/// warning; the hardware decoder is the measured path. Font/lyric and DLNA
/// failures are app-state or network problems, not properties of the song,
/// so they are deliberately not this function's business.
pub async fn check_source_castable(path: String) -> Result<(), String> {
    // The renderer fetches remote sources itself; nothing to composite.
    if path.starts_with("http://") || path.starts_with("https://") {
        return Ok(());
    }
    if !std::path::Path::new(&path).is_file() {
        return Err(format!("media file not found: {path}"));
    }
    // Judge against the current default output, not the source's own size:
    // a 4K file downscaled to 1080p/720p is castable, and skipping it here
    // would defeat the never-refuse downscale path.
    if let Err(message) = validate_cast_source_for_output(&path, Some(1080)) {
        tracing::warn!("cast: skipping uncastable source: {message}");
        return Err(message);
    }
    Ok(())
}

// ---------------------------------------------------------------------------
// Session lifecycle
// ---------------------------------------------------------------------------

// ---------------------------------------------------------------------------
// Picture pipeline — the only way a black-box renderer can show lyrics
// ---------------------------------------------------------------------------

/// A running picture pipeline, plus the shared style handle that lets an
/// in-app change reach it without touching the stream.
struct PipelineHandle {
    key: PipelineKey,
    live: SharedLive,
    /// Raised to ask the producing loop to stop; it is checked between
    /// frames, so a request never interrupts a segment mid-write.
    stop: Arc<AtomicBool>,
    /// Why `stop` was raised, recorded by [`stop_picture_pipeline`] before the
    /// flag so the producer's shutdown line names its cause instead of
    /// leaving "the pipeline finished" to be interpreted from the stats.
    stop_reason: Arc<Mutex<Option<&'static str>>>,
    /// Raised while the renderer is paused. Production freezes so the HLS
    /// live edge — and the renderer's `RelTime` — cannot advance past the
    /// position the user paused at.
    pause: Arc<AtomicBool>,
    /// Set once the producer has returned (normal end or error). The handle
    /// must not be mistaken for a live stream by a later cast or by the
    /// settings-change fast path.
    done: Arc<AtomicBool>,
    /// Source timeline of the stream this pipeline produces.
    start_ms: i64,
    duration_ms: i64,
    /// Picture size and frame rate the encoder was created with. An in-place
    /// source swap must match both; a different shape needs a fresh stream.
    dims: (u32, u32),
    fps: u32,
    /// Shared lead (ms) the look-ahead scheduler gates on.
    headroom: Arc<AtomicI64>,
}

/// How a source change may reach the running stream.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum SwapMode {
    /// Restart the stream at a fresh URL (the behaviour from before the
    /// option existed).
    Off,
    /// Another source of the *same* song, continuing its position.
    SameSong,
    /// The next song, restarting the song clock at the seam.
    SongChange,
}

/// What [`prepare_picture_pipeline`] decided.
#[derive(Debug)]
enum Prepared {
    /// No lyric layer to burn in: the caller pushes the plain file.
    Plain,
    /// A composited stream lives at this URL.
    Hls(String),
    /// The running stream continues on its own URL: the source change was
    /// handed to the live producer. Nothing is pushed and the renderer is
    /// never told anything, so it plays out its buffer and continues into the
    /// new source without a reload.
    SwappedInPlace,
}

/// Where a produced stream's clock zero sits on the song, plus the song's
/// full length. The muxer always starts PTS at zero, so the renderer's
/// `RelTime` alone is not the app's position.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct StreamTimeline {
    start_ms: i64,
    duration_ms: i64,
}

/// What a running pipeline was built from.
///
/// Re-entering `cast_start` with the same key is a *settings* change — mode,
/// source, style — and must be served by pushing the new style into the
/// pipeline that is already running, because the renderer is mid-buffer on
/// the stream it has (requirement 3: no reconnect, no waiting). Any other
/// difference is a song change and needs a new pipeline.
#[derive(Debug, Clone, PartialEq, Eq)]
struct PipelineKey {
    source: String,
    video_offset_ms: i64,
    lyrics_hash: u64,
    font_hash: u64,
    /// The accompaniment audio file, when one is muxed in place of the
    /// video's own track. Part of the identity because it changes *which
    /// audio* the stream carries — switching original↔accompaniment is a
    /// different pipeline, not a style refresh, and treating it as the latter
    /// would leave the TV on the old track while the app moved.
    accompaniment: Option<String>,
    audio_offset_ms: i64,
    lyric_offset_ms: i64,
    /// Largest picture height the renderer advertised, when known. A stream
    /// downscaled for a 720p TV is a different stream from the 1080p one.
    output_height: Option<u32>,
}

fn fingerprint(bytes: &[u8]) -> u64 {
    use std::collections::hash_map::DefaultHasher;
    use std::hash::{Hash, Hasher};
    let mut h = DefaultHasher::new();
    bytes.hash(&mut h);
    h.finish()
}

/// Map the protocol's lyric style onto the renderer's.
///
/// Field for field: these two structs exist to carry the same knobs, and a
/// dropped field here would be a silent divergence between the phone's
/// display and the TV's — requirement 1 exactly.
pub(crate) fn style_config(s: &LyricStyle) -> StyleConfig {
    StyleConfig {
        layout: Layout::parse(&s.lyrics_mode),
        fade_delay_s: s.fade_delay_s,
        preview_threshold_s: s.preview_threshold_s,
        countdown_threshold_s: s.countdown_threshold_s,
        countdown_display_s: s.countdown_display_s,
        countdown_dot_size: s.countdown_dot_size,
    }
}

/// The HLS playlist a renderer should be pointed at for `token`.
fn hls_playlist_url(base_url: &str, token: &str) -> String {
    format!("{base_url}/cast/hls/{token}/index.m3u8")
}

/// Why [`prepare_picture_pipeline`] refused, and what the refusal cost.
///
/// `session_survived` is the difference between a rejection that costs the
/// rejection alone — the running pipeline was never touched, because every
/// check that can refuse (bad codec, missing file, missing face, unparseable
/// lyrics) runs *before* the previous producer is retired — and a failure
/// after that retirement, where the old stream is already gone and
/// [`cast_start`] has to roll the session back. The tests pin the first
/// half: a bad file must never blank a TV that was working.
#[derive(Debug)]
struct PrepareError {
    message: String,
    /// A previously running pipeline is still serving the renderer.
    session_survived: bool,
}

impl PrepareError {
    fn refused(message: String, session_survived: bool) -> Self {
        Self {
            message,
            session_survived,
        }
    }
}

/// True when the media carries a non-empty lyric document.
fn lyrics_present(media: &CastMedia) -> bool {
    media
        .lyrics_blrc
        .as_deref()
        .is_some_and(|b| !b.trim().is_empty())
}

/// True when the source's pictures are larger than the renderer's ceiling.
///
/// A failed probe is treated as "yes": `prepare` will refuse the file with
/// the real error before anything is torn down, and treating it as "no"
/// here could hand a 4K file to a smaller TV unmodified.
fn downscale_needed(media: &CastMedia, output_height: u32) -> bool {
    if media.kind != "local" {
        return false;
    }
    match beadline_picture::pipeline::probe_source(&media.path_or_url) {
        Ok(probe) => {
            beadline_picture::scale::fit_height(probe.width, probe.height, Some(output_height))
                != (probe.width, probe.height)
        }
        Err(_) => true,
    }
}

/// Whether this media must be served through the composited pipeline.
///
/// Lyrics need it to burn the layer in; a source taller than the renderer's
/// ceiling needs it to downscale; selected audio needs it to be muxed. A
/// remote URL is never decoded here.
fn needs_picture_pipeline(media: &CastMedia, output_height: Option<u32>) -> bool {
    lyrics_present(media)
        || selected_audio_needs_mux(media)
        || (media.kind == "local" && output_height.is_some_and(|h| downscale_needed(media, h)))
}

/// Whether the song unit picked audio other than the video's own track.
///
/// A remote accompaniment counts too: `plan_cast` refuses it, and until that
/// refusal the cast must not be treated as "serve the plain file".
fn selected_audio_needs_mux(media: &CastMedia) -> bool {
    media
        .audio_path_or_url
        .as_deref()
        .is_some_and(|path| !path.is_empty())
}

/// Conservative height used when the renderer will not tell us its ceiling.
///
/// The requirement is that a cast never fails because the TV is smaller than
/// the source. 1080p is the current default: it is the highest height the
/// measured 4K60 background path sustains on four CPUs, and it is the height
/// the user asked to ship first. A TV that hides `ConnectionManager` therefore
/// gets 1080p, not a failed cast.
const FALLBACK_TARGET_HEIGHT: u32 = 1080;

/// Current ceiling for the automatically chosen output.
///
/// 4K TVs are deliberately capped at 1080p until 4K/1440p background RTF is
/// above 1 on four CPUs. Capping here — before `fit_height` and
/// `validate_cast_source_for_output` — is what turns “4K source on a 4K TV
/// with lyrics” from a refusal into a 1080p cast. Explicitly 720p TVs still
/// get 720p because the cap is a `min`.
const MAX_CAST_OUTPUT_HEIGHT: u32 = 1080;

/// The renderer's ceiling and the height the live pipeline encodes at.
///
/// These are deliberately different values. The cache is queried at the
/// renderer's *advertised* height so a cached 2160 rendition can be served to
/// a 4K panel byte for byte; anything this phone has to encode stays inside
/// [`MAX_CAST_OUTPUT_HEIGHT`].
fn cast_geometry_for(advertised: u32) -> CastGeometry {
    CastGeometry::with_cap(advertised, MAX_CAST_OUTPUT_HEIGHT)
}

/// Cooperative look-ahead switch, pushed from the app settings. When a queue
/// pre-render is allowed, the live producer keeps a larger lead so the 3 s
/// headroom gate has room to run a background render without starving the TV.
static PRE_RENDER_ENABLED: AtomicBool = AtomicBool::new(false);
const PRE_RENDER_LEAD_SECONDS: f64 = 4.0;

fn cast_lead_seconds() -> f64 {
    if PRE_RENDER_ENABLED.load(Ordering::Relaxed) {
        PRE_RENDER_LEAD_SECONDS
    } else {
        LEAD_SECONDS
    }
}

/// Enable/disable the larger live lead used by queued pre-render.
pub fn cast_set_pre_render(enabled: bool) {
    PRE_RENDER_ENABLED.store(enabled, Ordering::Relaxed);
}

/// Live-cast headroom for the cooperative look-ahead scheduler.
pub struct CastHeadroom {
    pub active: bool,
    pub paused: bool,
    pub done: bool,
    pub lead_ms: i64,
    /// Output height the live pipeline was built for (0 when inactive).
    pub height: u32,
}

/// How far the live producer is ahead of the renderer, in ms.
///
/// `active` is false when no pipeline is running. The scheduler only renders a
/// background prefix while `active && !paused && !done && lead_ms >= 3000`.
pub fn cast_pipeline_headroom() -> CastHeadroom {
    let core = cast_core();
    let Ok(slot) = core.pipeline.lock() else {
        return CastHeadroom {
            active: false,
            paused: false,
            done: true,
            lead_ms: 0,
            height: 0,
        };
    };
    match slot.as_ref() {
        Some(handle) => CastHeadroom {
            active: !handle.done.load(Ordering::Relaxed),
            paused: handle.pause.load(Ordering::Relaxed),
            done: handle.done.load(Ordering::Relaxed),
            lead_ms: handle.headroom.load(Ordering::Relaxed),
            height: handle.dims.1,
        },
        None => CastHeadroom {
            active: false,
            paused: false,
            done: true,
            lead_ms: 0,
            height: 0,
        },
    }
}

/// Ask the renderer for its largest video height, caching the answer.
///
/// A missing or unhelpful `ConnectionManager` is not an error for the cast:
/// it falls back to [`FALLBACK_TARGET_HEIGHT`]. A SOAP failure is logged and
/// treated the same way — the TV still gets a playable stream.
async fn resolve_output_height(core: &CastCore, device: &CastDevice) -> Option<u32> {
    resolve_cast_geometry(core, device)
        .await
        .map(|geometry| geometry.pipeline_height)
}

/// Resolve the renderer's ceiling once per renderer (cached by UUID).
///
/// Unlike [`resolve_output_height`], this keeps the *advertised* height: the
/// cache is queried at that height, so a cached 2160 rendition can be served to
/// a 4K panel untouched. The pipeline cap lives in the returned geometry.
async fn resolve_cast_geometry(core: &CastCore, device: &CastDevice) -> Option<CastGeometry> {
    if let Ok(cache) = core.target_heights.lock() {
        if let Some(advertised) = cache.get(&device.uuid) {
            return Some(cast_geometry_for(*advertised));
        }
    }
    let advertised = match device.connection_manager_url.as_deref() {
        Some(url) => match query_max_video_height(url).await {
            Ok(Some(height)) => height,
            Ok(None) => {
                tracing::info!(
                    "cast: '{}' advertised no usable video profile; assuming {}p",
                    device.friendly_name,
                    FALLBACK_TARGET_HEIGHT
                );
                FALLBACK_TARGET_HEIGHT
            }
            Err(error) => {
                tracing::info!(
                    "cast: capability query for '{}' failed ({error}); assuming {}p",
                    device.friendly_name,
                    FALLBACK_TARGET_HEIGHT
                );
                FALLBACK_TARGET_HEIGHT
            }
        },
        None => {
            tracing::info!(
                "cast: '{}' has no ConnectionManager; assuming {}p",
                device.friendly_name,
                FALLBACK_TARGET_HEIGHT
            );
            FALLBACK_TARGET_HEIGHT
        }
    };
    let advertised = advertised.max(2) & !1;
    if let Ok(mut cache) = core.target_heights.lock() {
        cache.insert(device.uuid.clone(), advertised);
    }
    Some(cast_geometry_for(advertised))
}

/// The source's picture size, probed once per cast.
fn probe_shape(media: &CastMedia) -> SourceShape {
    if media.kind != "local" {
        return SourceShape::Unknown;
    }
    match beadline_picture::pipeline::probe_source(&media.path_or_url) {
        Ok(probe) => SourceShape::Probed {
            width: probe.width,
            height: probe.height,
        },
        Err(_) => SourceShape::Unknown,
    }
}

/// Build or refresh the picture pipeline for this cast.
///
/// Returns the URL to push to the renderer, or `None` when there is no lyric
/// layer to burn in. `None` is not a degraded mode: with the lyric mode off
/// the app draws no lyrics either, so the plain file *is* requirement 1's
/// identical display.
///
/// `base_url` is only used when a pipeline actually runs, so the playlist
/// route can be handed out only after it has been registered.
async fn prepare_picture_pipeline(
    core: &CastCore,
    media: &CastMedia,
    token: &str,
    base_url: &str,
    start_at_ms: i64,
    output_height: Option<u32>,
    swap_mode: SwapMode,
) -> Result<Prepared, PrepareError> {
    prepare_picture_pipeline_with(
        core,
        media,
        token,
        base_url,
        start_at_ms,
        output_height,
        swap_mode,
        None,
    )
    .await
}

async fn prepare_picture_pipeline_with(
    core: &CastCore,
    media: &CastMedia,
    token: &str,
    base_url: &str,
    start_at_ms: i64,
    output_height: Option<u32>,
    // How this change may reach the running stream, decided (and validated)
    // by `can_swap_in_place` before any teardown.
    swap_mode: SwapMode,
    // A warm look-ahead prefix to serve as the stream's first seconds.
    warm_prefix: Option<&PrefixHit>,
) -> Result<Prepared, PrepareError> {
    if media.kind != "local" {
        // A remote URL is not ours to decode, so the TV gets it directly.
        return Ok(Prepared::Plain);
    }
    let wants_lyrics = lyrics_present(media);
    let wants_downscale = output_height.is_some_and(|h| downscale_needed(media, h));
    // Selected audio that is not the video's own track has to be muxed, and
    // only the pipeline can mux. Without this the plain file would be served
    // and the TV would play the video's track while the app played the
    // accompaniment. A remote URL is refused by `plan_cast` before we get
    // here; a local one is validated below.
    let wants_mux = selected_audio_needs_mux(media);
    if !wants_lyrics && !wants_downscale && !wants_mux {
        // The app draws no lyrics and the TV can take the source as-is: the
        // plain file is the identical display.
        return Ok(Prepared::Plain);
    }

    // The running pipeline, read before any check that can refuse, so every
    // refusal can report whether it left that pipeline alone. The guard is
    // never held across an await (a `std::sync::MutexGuard` is not `Send`),
    // so the read below drops it immediately.
    let existing: Option<(PipelineKey, SharedLive, i64, i64)> = core
        .pipeline
        .lock()
        .map_err(|_| PrepareError::refused("picture pipeline handle poisoned".to_string(), false))?
        .as_ref()
        .filter(|h| !h.done.load(Ordering::Relaxed))
        .map(|h| {
            (
                h.key.clone(),
                Arc::clone(&h.live),
                h.start_ms,
                h.duration_ms,
            )
        });

    let doc = match media
        .lyrics_blrc
        .as_deref()
        .filter(|b| !b.trim().is_empty())
    {
        Some(blrc) => beadline_lyrics::parse_lyrics(blrc)
            .map_err(|e| PrepareError::refused(format!("lyric layer: {e}"), existing.is_some()))?,
        // A downscale-only stream has no lyric rows. `Layout::Off` makes the
        // renderer draw nothing even though the pipeline still composites.
        None => super::display_api::empty_document(),
    };
    if doc.lines.is_empty() && !wants_downscale && !wants_mux {
        return Ok(Prepared::Plain);
    }

    let style = media.style.clone().unwrap_or_else(|| {
        if wants_lyrics {
            LyricStyle::default()
        } else {
            LyricStyle {
                lyrics_mode: "off".to_string(),
                ..LyricStyle::default()
            }
        }
    });

    // Accompaniment audio: the pipeline muxes a *local* AAC file in place of
    // the video's own track. A remote accompaniment URL cannot be demuxed here
    // (the pipeline reads samples straight from an MP4), so it is refused up
    // front rather than silently falling back to the video's audio — a quiet
    // fallback would leave the TV singing over the wrong track, which is
    // exactly the divergence requirement 1 forbids.
    let accompaniment = match media.audio_path_or_url.as_deref() {
        None => None,
        Some(url) if url.starts_with("http://") || url.starts_with("https://") => {
            return Err(PrepareError::refused(
                format!(
                    "accompaniment audio is a remote URL ({url}); only a local file can \
                     be muxed into the picture stream"
                ),
                existing.is_some(),
            ));
        }
        Some(path) => {
            if !Path::new(path).is_file() {
                return Err(PrepareError::refused(
                    format!("accompaniment audio not found: {path}"),
                    existing.is_some(),
                ));
            }
            Some(path.to_string())
        }
    };

    let lyrics_hash = media
        .lyrics_blrc
        .as_deref()
        .filter(|b| !b.trim().is_empty())
        .map(|blrc| fingerprint(blrc.as_bytes()))
        .unwrap_or(0);
    let key = PipelineKey {
        source: media.path_or_url.clone(),
        video_offset_ms: media.video_offset_ms,
        lyrics_hash,
        font_hash: fingerprint(&media.font_data),
        accompaniment: accompaniment.clone(),
        audio_offset_ms: media.audio_offset_ms,
        lyric_offset_ms: media.lyric_offset_ms,
        output_height,
    };

    // Validate before anything is torn down: a rejected start must leave the
    // running pipeline alone rather than blanking the TV — hence every check
    // below carries `existing.is_some()` as its survival bit.
    if media.font_data.is_empty() {
        return Err(PrepareError::refused(
            "no lyric face supplied: the burned-in layer would not match the app".to_string(),
            existing.is_some(),
        ));
    }
    if !Path::new(&media.path_or_url).exists() {
        return Err(PrepareError::refused(
            format!("media file not found: {}", media.path_or_url),
            existing.is_some(),
        ));
    }
    // A source we cannot composite, or one outside the measured real-time
    // cast envelope, is refused here — not at `open`. `open` only runs once
    // the previous producer has already been stopped, so a check any later
    // would turn a bad file into a blanked TV. The message names the codec
    // and the profile, because a user with an HEVC or 1080p60 file should
    // not have to guess why it was refused.
    validate_cast_source_for_output(&media.path_or_url, output_height)
        .map_err(|message| PrepareError::refused(message, existing.is_some()))?;

    // Same source → settings change. Hand the new style over and keep the
    // stream the renderer is already playing; the pipeline re-produces the
    // tail from the next segment boundary (requirement 3).
    if let Some((existing_key, live, existing_start_ms, existing_duration_ms)) = existing {
        if existing_key == key {
            let generation = {
                let mut live = live.lock().map_err(|_| {
                    PrepareError::refused(
                        "live style handle poisoned".to_string(),
                        // The pipeline is still serving; only the style
                        // handover failed.
                        true,
                    )
                })?;
                live.style = style_config(&style);
                live.enable_progress = style.enable_progress;
                live.font_data = Arc::new(media.font_data.clone());
                live.generation += 1;
                live.generation
            };
            if let Ok(mut timeline) = core.timeline.lock() {
                *timeline = Some(StreamTimeline {
                    start_ms: existing_start_ms,
                    duration_ms: media.duration_ms.unwrap_or(existing_duration_ms),
                });
            }
            tracing::info!(
                "cast: settings change pushed into the running pipeline (generation {generation})"
            );
            return Ok(Prepared::Hls(hls_playlist_url(base_url, token)));
        }

        // A different source **inside the same song** continues the very
        // stream the renderer is reading: hand the new file to the running
        // producer, which switches at its write head. The seconds already
        // produced (and buffered on the renderer) stay the old source, so
        // there is no reload, no gap and no URL change.
        if swap_mode != SwapMode::Off {
            let swap = SourceSwap {
                source: media.path_or_url.clone(),
                video_offset_ms: media.video_offset_ms,
                accompaniment: accompaniment.clone(),
                audio_offset_ms: media.audio_offset_ms,
                lyric_offset_ms: media.lyric_offset_ms,
                doc: Arc::new(doc),
                // A song change restarts the song clock; a source change
                // continues it (the pipeline derives the position itself).
                restart_display: swap_mode == SwapMode::SongChange,
                duration_ms: media.duration_ms.unwrap_or(0),
            };
            {
                let mut live = live.lock().map_err(|_| {
                    PrepareError::refused(
                        "live style handle poisoned".to_string(),
                        // The pipeline is still serving.
                        true,
                    )
                })?;
                // No generation bump: that means "re-produce the tail", and
                // the tail of this stream is deliberately the old source.
                // Style and face still travel, so the new source's first
                // frame is drawn with them.
                live.style = style_config(&style);
                live.enable_progress = style.enable_progress;
                live.font_data = Arc::new(media.font_data.clone());
                live.swap = Some(Arc::new(swap));
                live.swap_id += 1;
            }
            if let Ok(mut timeline) = core.timeline.lock() {
                *timeline = Some(StreamTimeline {
                    start_ms: existing_start_ms,
                    duration_ms: media.duration_ms.unwrap_or(existing_duration_ms),
                });
            }
            // The handle must describe the source now being produced, or the
            // next settings change would look like another source change and
            // hand over the same file a second time.
            if let Ok(mut slot) = core.pipeline.lock() {
                if let Some(handle) = slot.as_mut() {
                    handle.key = key;
                    handle.duration_ms = media.duration_ms.unwrap_or(existing_duration_ms);
                }
            }
            tracing::info!(
                "cast: source change handed to the running pipeline (seamless, same URL)"
            );
            return Ok(Prepared::SwappedInPlace);
        }

        // A different song, or a seamless switch the stream cannot continue:
        // retire the old producer before its output directory is reused.
        stop_picture_pipeline(core, "different song");
        tracing::info!("cast: retiring the previous picture pipeline");
    }

    // Past this point the previous producer (if any) is retired: every
    // failure below reports `session_survived: false` so the caller rolls
    // the session back instead of pretending the old stream still lives.
    let dir = std::env::temp_dir().join("beadline-cast-hls").join(token);
    let _ = std::fs::remove_dir_all(&dir);
    std::fs::create_dir_all(&dir)
        .map_err(|e| PrepareError::refused(format!("create {}: {e}", dir.display()), false))?;

    let live: SharedLive = Arc::new(Mutex::new(LiveStyle {
        style: style_config(&style),
        enable_progress: style.enable_progress,
        generation: 0,
        font_data: Arc::new(media.font_data.clone()),
        swap: None,
        swap_id: 0,
        swap_report: None,
    }));

    // A warm prefix is only usable from the very start of the song. It makes
    // the live producer begin at the prefix's end, with an output-PTS shift so
    // the playlist stays one continuous timeline on the same URL.
    let warm = warm_prefix.filter(|_| start_at_ms == 0);
    let start_at_ms = match warm {
        Some(hit) => hit.entry.duration_ms.max(0),
        None => start_at_ms,
    };

    let mut pipeline = PicturePipeline::open(
        &media.path_or_url,
        doc,
        Options {
            font_data: media.font_data.clone(),
            video_offset_ms: media.video_offset_ms,
            // The picture pipeline starts the stream at the requested
            // position instead of asking the renderer to seek into a growing
            // playlist. `start_at_ms` is the song/display timeline (what the
            // app's seek bar shows); the pipeline maps it onto the source
            // video timeline with `video_offset_ms`, including aligning
            // hardware starts forward to the next source entry point.
            start_at_ms,
            out_dir: dir,
            segment_target_s: 1.0,
            lead_seconds: cast_lead_seconds(),
            style_rewind_margin_s: STYLE_REWIND_MARGIN_SECONDS,
            // Auto after the on-device A/B went green: hardware decode+encode
            // everywhere the box takes it (measured on the reference phone:
            // both backends hardware, rtf 1.119 > 1, open 199 ms, segments
            // colour-matched against software — PSNR 39.5 dB / SSIM 0.989
            // across two *different* encoders, karaoke fill pixel-identical
            // at t=1.0/2.5/4.0 s), construction-time fallback to software
            // everywhere else — which is exactly how the cast behaved before.
            hw: HwOptions {
                decode: HwOptions::AUTO.decode,
                encode: beadline_picture::encode::HwPreference::from_code(media.hw_encode),
            },
            overlap: true,
            // A local accompaniment track is muxed in place of the video's
            // own audio; `None` keeps the video's embedded track. `offset`
            // is the app's own alignment of that track (`song = file + off`).
            accompaniment,
            audio_offset_ms: media.audio_offset_ms,
            lyric_offset_ms: media.lyric_offset_ms,
            output_height,
        },
        Arc::clone(&live),
    )
    .map_err(|e| PrepareError::refused(format!("picture pipeline: {e}"), false))?;

    if let Some(hit) = warm {
        pipeline
            .preload_prefix(&hit.dir, hit.entry.duration_ms.max(0))
            .map_err(|e| {
                PrepareError::refused(format!("preload look-ahead prefix: {e:#}"), false)
            })?;
    }

    // The muxer anchors PTS at zero, so remember where this stream's zero
    // sits on the song and how long the song is; `cast_start_dlna` uses both
    // for the app's seek bar. `CastMedia.duration_ms` is the unit's own
    // duration (audio-authoritative), not the display source's container
    // duration — those differ by the video offset on some songs.
    // A warm prefix means stream time zero is song time zero, not the live
    // producer's start (which is the prefix's end).
    let start_ms = if warm.is_some() {
        0
    } else {
        pipeline.start_position_ms()
    };
    let duration_ms = media
        .duration_ms
        .filter(|d| *d > 0)
        .unwrap_or_else(|| pipeline.end_position_ms());
    if let Ok(mut timeline) = core.timeline.lock() {
        *timeline = Some(StreamTimeline {
            start_ms,
            duration_ms,
        });
    }

    // Register the route *before* producing starts, so the URL exists the
    // moment the renderer is given it (requirement 2). `open` publishes an
    // empty playlist, but the HTTP route holds the first `index.m3u8`
    // request until the producer has a segment: a strict HLS client rejects
    // an empty manifest (see `serve_hls_file`), so this is the difference
    // between a playable first fetch and `hlsdemux: Invalid playlist`.
    core.media_server
        .register_hls(token, {
            // `open` created the directory; re-derive it so the handle and the
            // route agree even if `dir` moved on.
            std::env::temp_dir().join("beadline-cast-hls").join(token)
        })
        .await;

    // The stream's shape, captured before the pipeline moves to its thread —
    // an in-place source swap must match it.
    let dims = pipeline.dims();
    let fps = pipeline.frame_rate();
    let headroom = Arc::new(AtomicI64::new(0));
    pipeline.set_headroom_signal(Arc::clone(&headroom));
    let stop = Arc::new(AtomicBool::new(false));
    let stop_reason: Arc<Mutex<Option<&'static str>>> = Arc::new(Mutex::new(None));
    let pause = Arc::new(AtomicBool::new(false));
    let done = Arc::new(AtomicBool::new(false));
    let stop_for_thread = Arc::clone(&stop);
    let reason_for_thread = Arc::clone(&stop_reason);
    let pause_for_thread = Arc::clone(&pause);
    let done_for_thread = Arc::clone(&done);
    std::thread::Builder::new()
        .name("beadline-picture".into())
        .spawn(move || {
            let result = pipeline.run_paced(&stop_for_thread, &pause_for_thread);
            done_for_thread.store(true, Ordering::Relaxed);
            // Name the exit, not just its numbers: the same "finished" line
            // covers a stream that played the whole song and one a teardown
            // retired three seconds in, and the two used to be
            // indistinguishable in the log.
            let exit = reason_for_thread
                .lock()
                .ok()
                .and_then(|reason| *reason)
                .unwrap_or("source exhausted");
            match result {
                Ok(stats) => tracing::info!(
                    "cast: picture pipeline finished — {} frames, {} segments, {:.1}s produced (exit: {exit})",
                    stats.frames,
                    stats.segments,
                    stats.media_seconds
                ),
                Err(e) => tracing::error!("cast: picture pipeline stopped (exit: {exit}): {e:#}"),
            }
        })
        .map_err(|e| PrepareError::refused(format!("spawn picture pipeline: {e}"), false))?;

    *core.pipeline.lock().map_err(|_| {
        PrepareError::refused("picture pipeline handle poisoned".to_string(), false)
    })? = Some(PipelineHandle {
        key,
        live,
        stop,
        stop_reason,
        pause,
        done,
        start_ms,
        duration_ms,
        dims,
        fps,
        headroom,
    });
    Ok(Prepared::Hls(hls_playlist_url(base_url, token)))
}

/// Can this source change continue the running stream?
///
/// Only when the app asked for it (`smooth_source_switch`), the media is the
/// same song unit, a producer is live, and the new file has the shape the
/// running encoder was created with — a different picture size or frame rate
/// needs a fresh encoder and therefore a fresh stream. Everything else takes
/// the immediate path, which is the behaviour from before the option existed.
async fn can_swap_in_place(
    core: &CastCore,
    media: &CastMedia,
    output_height: Option<u32>,
) -> SwapMode {
    if media.kind != "local" || media.media_id.is_empty() || media.font_data.is_empty() {
        return SwapMode::Off;
    }
    // `prepare` must produce a pipeline for this media, or the caller would
    // skip the teardown for a stream that is about to become `Plain`.
    if !needs_picture_pipeline(media, output_height) {
        return SwapMode::Off;
    }
    // A different song has its own timeline; the status would have no way to
    // describe one stream that changes song half-way through.
    let active = core.active_media.read().await.clone();
    let Some(active) = active else {
        return SwapMode::Off;
    };
    let same_song = !active.media_id.is_empty() && active.media_id == media.media_id;
    // A source change of the current song and a change of song are separate
    // opt-ins: the second one keeps the TV on the old song's metadata.
    let allowed = if same_song {
        media.smooth_source_switch
    } else {
        media.smooth_song_switch
    };
    if !allowed {
        return SwapMode::Off;
    }
    let shape = core.pipeline.lock().ok().and_then(|slot| {
        slot.as_ref()
            .filter(|h| !h.done.load(Ordering::Relaxed))
            .map(|h| (h.dims, h.fps))
    });
    let Some((dims, fps)) = shape else {
        return SwapMode::Off;
    };
    match beadline_picture::pipeline::probe_source(&media.path_or_url) {
        Ok(probe)
            if beadline_picture::scale::fit_height(probe.width, probe.height, output_height)
                == dims
                && probe.fps == fps =>
        {
            if same_song {
                SwapMode::SameSong
            } else {
                SwapMode::SongChange
            }
        }
        Ok(probe) => {
            let fitted =
                beadline_picture::scale::fit_height(probe.width, probe.height, output_height);
            tracing::info!(
                "cast: seamless switch needs {}x{}@{} but the new source is {}x{}@{} \
                 ({}x{} after fitting); restarting the stream",
                dims.0,
                dims.1,
                fps,
                probe.width,
                probe.height,
                probe.fps,
                fitted.0,
                fitted.1
            );
            SwapMode::Off
        }
        Err(e) => {
            tracing::warn!("cast: cannot probe the new source for a seamless switch: {e}");
            SwapMode::Off
        }
    }
}

/// Freeze or resume the running producer.
///
/// A paused HLS renderer keeps its own live clock, so continuing to produce
/// would move the stream past the frame the user paused on. The producer
/// freezes instead; on resume the pacing clock subtracts the paused stretch
/// and continues from the same media time, with no catch-up burst.
fn set_pipeline_paused(core: &CastCore, paused: bool) {
    if let Ok(slot) = core.pipeline.lock() {
        if let Some(pipeline) = slot.as_ref() {
            pipeline.pause.store(paused, Ordering::Relaxed);
        }
    }
}

/// Freeze a paused cast only once its playlist has a small buffer.
///
/// Stopping production before the first segment exists makes the manifest
/// empty, and a strict HLS client rejects it (`hlsdemux: Invalid playlist`) —
/// the renderer then keeps its *previous* track's position. Three one-second
/// segments are enough for a standard three-segment client to start at the
/// beginning of the stream instead of somewhere inside it. Only then may the
/// live edge be frozen at the requested position.
async fn freeze_when_playable(core: &CastCore, token: &str) {
    wait_for_segments(core, token, 3).await;
    set_pipeline_paused(core, true);
}

/// Wait until the producer has published `segments` one-second segments.
///
/// A renderer's first `index.m3u8` fetch is held by the HTTP server until the
/// playlist has a segment; the hold is deliberately shorter than a strict
/// client's own timeout. Handing the URL over only once a small buffer exists
/// removes that race entirely, so the client never sees a request that is
/// still being held when its update timer fires.
///
/// A seek near the end cannot produce the requested number of segments. Do
/// not spend the renderer's whole latency budget waiting for segments that
/// will never exist: once the producer says it is done, hand over whatever
/// tail it published. (The first segment is still awaited normally — a
/// still-empty playlist is not playable.)
async fn wait_for_segments(core: &CastCore, token: &str, segments: usize) {
    let dir = std::env::temp_dir().join("beadline-cast-hls").join(token);
    let last = format!("seg{:05}.ts", segments.saturating_sub(1));
    for _ in 0..50 {
        if dir.join(&last).is_file() {
            return;
        }
        let done = core
            .pipeline
            .lock()
            .ok()
            .and_then(|slot| {
                slot.as_ref()
                    .map(|handle| handle.done.load(Ordering::Relaxed))
            })
            .unwrap_or(false);
        if done && dir.join("seg00000.ts").is_file() {
            return;
        }
        tokio::time::sleep(Duration::from_millis(100)).await;
    }
}

/// Raise the stop flag on whatever pipeline is running.
///
/// `reason` is recorded on the handle first, so the producer thread's
/// shutdown line says *why* it ended instead of only how much it produced.
///
/// Detached rather than joined: the loop checks the flag between frames and
/// stops on its own, and joining here would stall the async runtime for up to
/// a frame time.
fn stop_picture_pipeline(core: &CastCore, reason: &'static str) {
    if let Ok(mut slot) = core.pipeline.lock() {
        if let Some(previous) = slot.take() {
            if let Ok(mut recorded) = previous.stop_reason.lock() {
                *recorded = Some(reason);
            }
            previous.stop.store(true, Ordering::Relaxed);
        }
    }
    if let Ok(mut timeline) = core.timeline.lock() {
        *timeline = None;
    }
}

/// Hand the currently-playing media off to a cast device.
///
/// 1. Starts (or reuses) the HTTP media server on the phone.
/// 2. Registers the media under an opaque token.
/// 3. Connects to the renderer and loads the media while preserving the local
///    playback state: it autoplays only when `start_playing` is set, and seeks
///    to `start_position_ms` instead of starting at 0. The phone becomes a
///    remote; the TV is the display.
///
/// When a lyric layer is present the renderer is given the **composited HLS
/// playlist** (`prepare_picture_pipeline`), not the raw file: the lyrics are
/// burned into the picture on the phone, because a DLNA renderer has no code
/// path that could draw them. With no lyric layer the plain served file URL is
/// pushed — which *is* requirement 1's identical display, since the app draws
/// no lyrics either. Accompaniment-mode audio is muxed into the composited
/// stream in place of the video's own track (see [`Options::accompaniment`]).
/// The identity of the composited stream a media request would produce.
///
/// Style is deliberately absent: changing the lyric mode or progress setting
/// must reuse the running producer and the URL the renderer already holds.
/// Everything that changes the *bits being produced from the source* is here,
/// so a song/source/lyric/audio change is recognized as a new stream.
fn media_pipeline_key(media: &CastMedia, output_height: Option<u32>) -> Option<PipelineKey> {
    if !needs_picture_pipeline(media, output_height) {
        return None;
    }
    let lyrics_hash = media
        .lyrics_blrc
        .as_deref()
        .filter(|b| !b.trim().is_empty())
        .map(|blrc| fingerprint(blrc.as_bytes()))
        .unwrap_or(0);
    Some(PipelineKey {
        source: media.path_or_url.clone(),
        video_offset_ms: media.video_offset_ms,
        lyrics_hash,
        font_hash: fingerprint(&media.font_data),
        accompaniment: media
            .audio_path_or_url
            .as_ref()
            .filter(|url| !url.starts_with("http://") && !url.starts_with("https://"))
            .cloned(),
        audio_offset_ms: media.audio_offset_ms,
        lyric_offset_ms: media.lyric_offset_ms,
        output_height,
    })
}

fn has_live_pipeline(core: &CastCore) -> bool {
    core.pipeline
        .lock()
        .map(|slot| {
            slot.as_ref()
                .is_some_and(|h| !h.done.load(Ordering::Relaxed))
        })
        .unwrap_or(false)
}

pub async fn cast_start(
    device: CastDevice,
    media: CastMedia,
    start_playing: bool,
    start_position_ms: Option<i64>,
) -> Result<(), String> {
    let core = cast_core();
    tracing::info!(
        "cast: start to '{}' ({})",
        device.friendly_name,
        device.host
    );

    // Free any stale session first — unless this is a re-entry for the same
    // renderer. Stopping it would make the TV drop its buffer and re-buffer,
    // which is a visible wait; requirement 3 wants an in-app settings change
    // on the TV with no manual reconnect and no waiting.
    {
        let has_live = core.dlna.read().await.is_some();
        let current = core.current_device.read().await.clone();
        if should_disconnect(current.as_ref(), &device, has_live) {
            disconnect_session(core, "replaced by a new renderer").await;
        } else {
            tracing::info!(
                "cast: reusing the open session with '{}' (no stop, no re-push)",
                device.friendly_name
            );
        }
    }

    // What to serve is a pure decision (`beadline_cast::cast_plan`); this
    // function only gathers the facts it needs. A remote URL is never decoded
    // here, so it takes the direct path without a probe or a capability query.
    let geometry = if media.kind == "local" {
        resolve_cast_geometry(core, &device)
            .await
            .unwrap_or_else(|| cast_geometry_for(FALLBACK_TARGET_HEIGHT))
    } else {
        cast_geometry_for(FALLBACK_TARGET_HEIGHT)
    };

    let mut cached_height: Option<u32> = None;
    let cached = if media.kind == "local" {
        // The lookup uses the renderer's ceiling, not the pipeline cap: an
        // exact 2160 rendition is servable untouched to a 4K panel.
        cache_key::content_key_for_cast(&media).and_then(|key| {
            match cache_api::lookup_for_cast(&key, geometry.renderer_height) {
                CacheSelection::Exact(hit) => Some(CachedRendition::Exact { path: hit.path }),
                CacheSelection::Taller(hit) => {
                    cached_height = Some(hit.entry.height);
                    Some(CachedRendition::Taller {
                        path: hit.path,
                        height: hit.entry.height,
                    })
                }
                CacheSelection::None => None,
            }
        })
    } else {
        None
    };

    let plan = plan_cast(&CastFacts {
        geometry,
        // One probe for the whole cast. `Unknown` (a file we cannot open)
        // asks for the pipeline, whose `open` reports the real error.
        shape: probe_shape(&media),
        has_lyrics: lyrics_present(&media),
        audio: SelectedAudio::from_media_path(media.audio_path_or_url.as_deref()),
        cached,
        is_local: media.kind == "local",
    });

    // Audio the song unit selected and this cast cannot honour is refused
    // before anything is torn down: a quiet fallback to the video's own
    // track would leave the TV playing different audio from the app.
    if let Some(reason) = plan.audio_refusal() {
        return Err(reason.to_string());
    }

    let output_height = plan.encode_height();

    let (cached_exact, pipeline_media) = match &plan.source {
        CastSource::CachedExact { path } => {
            tracing::info!("cast: serving cached rendition {}", path.display());
            stop_picture_pipeline(core, "serving cached rendition");
            (Some(path.clone()), None)
        }
        CastSource::CachedTaller { path } => {
            tracing::info!(
                "cast: downscaling cached rendition {}p -> {}p",
                cached_height.unwrap_or(0),
                output_height.unwrap_or(0)
            );
            let mut derived = media.clone();
            derived.path_or_url = path.display().to_string();
            derived.lyrics_blrc = None;
            derived.style = None;
            derived.audio_path_or_url = None;
            derived.video_offset_ms = 0;
            derived.audio_offset_ms = 0;
            derived.lyric_offset_ms = 0;
            derived.smooth_source_switch = false;
            derived.smooth_song_switch = false;
            derived.media_id = String::new();
            (None, Some(derived))
        }
        CastSource::Direct | CastSource::Live => (None, None),
    };

    // A warm look-ahead prefix is usable only when the song starts at zero and
    // no whole-video rendition already answers the request. It supplies the
    // first seconds on the same URL; the live producer continues from there.
    let warm_prefix = if start_position_ms.unwrap_or(0) == 0
        && cached_exact.is_none()
        && pipeline_media.is_none()
    {
        output_height
            .filter(|height| *height > 0)
            .and_then(|target| {
                let song_ms = media.duration_ms.unwrap_or(0);
                cache_key::content_key_for_cast(&media)
                    .and_then(|key| cache_api::lookup_prefix(&key, target))
                    // A prefix that reaches the end would leave the live
                    // producer nothing to continue with; use the normal
                    // stream instead.
                    .filter(|hit| song_ms <= 0 || hit.entry.duration_ms + 1000 < song_ms)
            })
    } else {
        None
    };

    // A settings change reuses the live producer and therefore the URL the
    // renderer is already reading (requirement 3). Anything else — first
    // cast, song change, or a restart after the producer finished — must get
    // a URL the renderer has never fetched, or `needs_uri_push` cannot tell
    // the new stream from the old one.
    // A seamless source change reuses the live URL and token, so it must be
    // known before any teardown or token renewal below.
    let swap_mode = if pipeline_media.is_some() {
        // A cache-derived source already has lyrics burned in; handing it to
        // the running producer would composite them a second time.
        SwapMode::Off
    } else {
        can_swap_in_place(core, &media, output_height).await
    };
    let swap_in_place = swap_mode != SwapMode::Off;
    let same_live_stream = cached_exact.is_none()
        && media_pipeline_key(&media, output_height)
            .zip(core.pipeline.lock().ok().and_then(|slot| {
                slot.as_ref()
                    .map(|h| (h.key.clone(), !h.done.load(Ordering::Relaxed)))
            }))
            .is_some_and(|(key, (live_key, live))| live && key == live_key);
    if same_live_stream {
        tracing::info!("cast: settings change reusing the live stream URL");
    } else if !swap_in_place {
        if let Some(stale) = core.media_token.write().await.take() {
            core.media_server.remove_media(&stale).await;
        }
        core.media_server.end_session().await;
    }

    let served_path = cached_exact
        .as_ref()
        .map(|path| path.display().to_string())
        .unwrap_or_else(|| media.path_or_url.clone());
    let entry = MediaEntry::new(
        media.kind.clone(),
        served_path,
        media.lyrics_blrc.as_deref(),
        media.style.clone(),
        media.video_offset_ms,
    );
    let media_token = core.media_server.register_media(entry).await;

    // Bind the server on first use; reuse thereafter.
    let _addr = match core.media_server.bound_addr().await {
        Some(addr) => addr,
        None => core.media_server.start().await?,
    };
    let base_url = core.media_server.public_base_url(&resolve_local_ip()).await;

    // With a lyric layer the TV must be given the *composited* stream: a
    // DLNA renderer has no code path that could draw text, so requirement 1
    // can only be met by the pixels arriving already burned in.
    let start_at_ms = start_position_ms.unwrap_or(0).max(0);
    let prepare_media = pipeline_media.as_ref().unwrap_or(&media);
    let hls = if cached_exact.is_some() {
        // Exact-height rendition: the registered media entry already points at
        // the cached MP4, so the plain file URL is the whole answer.
        Prepared::Plain
    } else {
        match prepare_picture_pipeline_with(
            core,
            prepare_media,
            &media_token,
            &base_url,
            start_at_ms,
            output_height,
            swap_mode,
            warm_prefix.as_ref(),
        )
        .await
        {
            Ok(hls) => hls,
            Err(PrepareError {
                message,
                session_survived,
            }) => {
                tracing::error!(
                    "cast: cannot build the picture stream: {message} \
                     (session_survived={session_survived})"
                );
                // The refused media's own registration always goes. A surviving
                // session keeps its pipeline, its route and its token — a
                // rejection costs the rejection alone, and the old cleanup undid
                // exactly that from one layer up: it stopped the pipeline that
                // was still serving the renderer and removed the media it was
                // playing.
                core.media_server.remove_media(&media_token).await;
                if !session_survived {
                    // The previous producer was already retired inside `prepare`
                    // (or there was nothing to survive): stop anything
                    // half-started and drop the stale token so the next start
                    // re-registers cleanly.
                    stop_picture_pipeline(core, "failed start");
                    if let Some(stale) = core.media_token.write().await.take() {
                        core.media_server.remove_media(&stale).await;
                    }
                }
                return Err(message);
            }
        }
    };
    // Seamless source change: the running stream is already the answer. The
    // renderer was never told anything — it is still playing the same URL and
    // will continue straight into the new source's frames.
    if let Prepared::SwappedInPlace = hls {
        *core.media_token.write().await = Some(media_token);
        *core.active_media.write().await = Some(media);
        return Ok(());
    }
    let has_hls = matches!(hls, Prepared::Hls(_));
    // A cast started from a paused app must not advance the live edge while
    // the TV sits stopped, but the manifest needs a first segment before it
    // can be frozen (an empty playlist is rejected by the renderer).
    if has_hls && !start_playing {
        freeze_when_playable(core, &media_token).await;
    }
    let stream_timeline = if has_hls {
        core.timeline.lock().ok().and_then(|t| *t)
    } else {
        None
    };
    let (content_url, content_type) = match hls {
        Prepared::Hls(url) => (url, "application/vnd.apple.mpegurl".to_string()),
        _ => (
            format!("{base_url}/cast/media/{media_token}"),
            if cached_exact.is_some() {
                "video/mp4".to_string()
            } else {
                content_type_for(&media).to_string()
            },
        ),
    };
    tracing::info!("cast: media URL {content_url} (type {content_type})");

    // Register the token early so a failed start still cleans up cleanly.
    *core.media_token.write().await = Some(media_token.clone());

    if let Err(e) = cast_start_dlna(
        core,
        &device,
        &media,
        content_url.as_str(),
        content_type.as_str(),
        start_playing,
        start_position_ms,
        stream_timeline,
        (has_hls && !start_playing).then(|| Duration::from_millis(700)),
    )
    .await
    {
        cleanup_failed_start(core, "failed start").await;
        return Err(e);
    }
    *core.active_media.write().await = Some(media);
    Ok(())
}

/// Stop the cast session, release the media token and local server resources.
pub async fn cast_stop() -> Result<(), String> {
    tracing::info!("cast: stop requested");
    disconnect_session(cast_core(), "cast stop").await;
    // Retire the session URL itself. A renderer may have cached it or still
    // hold it open, so the *next* cast must start from one it has never seen;
    // that is the only place a fresh token is wanted.
    cast_core().media_server.end_session().await;
    Ok(())
}

// ---------------------------------------------------------------------------
// DLNA (乐播投屏 / Bilibili TV / generic DMR) hand-off
// ---------------------------------------------------------------------------

/// Push a media URL to a DLNA renderer and start playback.
///
/// `content_url` is either the composited HLS playlist (when a lyric layer is
/// burned in) or the plain served file (when there is none) — chosen by
/// `cast_start`, which is where the picture pipeline lives. This function only
/// drives the renderer's AVTransport; it never draws anything itself.
async fn cast_start_dlna(
    core: &'static CastCore,
    device: &CastDevice,
    media: &CastMedia,
    content_url: &str,
    content_type: &str,
    start_playing: bool,
    start_position_ms: Option<i64>,
    stream_timeline: Option<StreamTimeline>,
    pause_after_play: Option<Duration>,
) -> Result<(), String> {
    let control_url = device
        .control_url
        .clone()
        .filter(|url| !url.is_empty())
        .ok_or_else(|| {
            format!(
                "DLNA device '{}' has no AVTransport control URL",
                device.friendly_name
            )
        })?;
    let transport = AvTransport::new(control_url);

    tracing::info!(
        "dlna: renderer '{}' ({}) control={}",
        device.friendly_name,
        device.model,
        device.control_url.as_deref().unwrap_or("?"),
    );
    if media.lyrics_blrc.is_some() {
        // `content_url` is the composited HLS playlist here — the lyric layer
        // is already burned into the picture the renderer will fetch, which is
        // the only way a black-box DLNA renderer can show it (requirement 1).
        tracing::info!("dlna: lyric layer is burned into the composited stream at {content_url}");
    }

    let previous = core.dlna_pushed.read().await.clone();
    if needs_uri_push(previous.as_ref(), content_url, media) {
        // A renderer can carry its old transport position across a new URI
        // (observed: paused at 31 s, new stream started at 31 s into a stream
        // whose zero was 2:52, i.e. 3:23). Stop first so the new stream's
        // position clock starts at zero and the app's timeline offset is the
        // source of truth. Best effort: a first-time cast has nothing to stop.
        if let Err(e) = transport.stop().await {
            tracing::debug!("dlna: pre-URI stop returned {e}");
        }
        let didl = build_didl_lite(
            &media.title,
            content_url,
            content_type,
            upnp_class_for(content_type),
            None,
        );
        tracing::info!("dlna: SetAVTransportURI → {content_url} ({content_type})");
        transport.set_uri(content_url, &didl).await?;
        *core.dlna_pushed.write().await = Some(PushedUri {
            content_url: content_url.to_string(),
            path_or_url: media.path_or_url.clone(),
            audio_path_or_url: media.audio_path_or_url.clone(),
            title: media.title.clone(),
        });
    } else {
        tracing::info!(
            "dlna: identical URI and media already pushed — \
             skipping SetAVTransportURI (no re-buffer)"
        );
    }

    // A composited stream already begins at the requested position; asking
    // the renderer to seek into a growing playlist is what silently left the
    // TV at 0:00 (gmediarender answers HTTP 200 and ignores the target).
    // Raw files still need the DLNA seek.
    if stream_timeline.is_none() {
        if let Some(position) = start_position_ms.filter(|position| *position > 0) {
            // Best effort: some renderers refuse a seek before the first Play.
            if let Err(e) = transport.seek(position).await {
                tracing::warn!("dlna: initial seek failed ({e}); starting from the beginning");
            }
        }
    }

    // A paused HLS cast still has to start the renderer briefly: a black-box
    // client that is merely given a URI may keep the *previous* track's
    // position (or stay at end-of-stream) until it is told to Play. Play then
    // Pause lands it on the first frame of the new stream with its own
    // position clock reset, so a later resume continues from that frame
    // instead of jumping to the growing live edge.
    if start_playing || pause_after_play.is_some() {
        transport.play().await?;
    }
    if let Some(delay) = pause_after_play {
        tokio::time::sleep(delay).await;
        transport.pause().await?;
    }

    let player_state = if start_playing {
        CastPlayerState::Playing
    } else {
        CastPlayerState::Paused
    };
    let position_offset_ms = stream_timeline.map_or(0, |t| t.start_ms);
    let duration_override_ms = stream_timeline.map_or(0, |t| t.duration_ms);
    // A composited stream starts at the pipeline's actual entry point, which
    // a hardware encoder may have aligned forward to the next source IDR.
    // Report that, not the requested position, so the app and the TV agree
    // from the first frame. Raw files have no offset and use the request.
    let initial_position_ms = (if stream_timeline.is_some() {
        position_offset_ms
    } else {
        start_position_ms.unwrap_or(0)
    })
    .max(0)
    .min(if duration_override_ms > 0 {
        duration_override_ms
    } else {
        i64::MAX
    });
    let snapshot = CastStatusSnapshot {
        phase: if start_playing {
            CastPhase::Playing
        } else {
            CastPhase::Paused
        },
        device_name: Some(device.friendly_name.clone()),
        player_state: Some(player_state),
        position_ms: initial_position_ms,
        duration_ms: duration_override_ms,
        volume: 1.0,
        muted: false,
        message: None,
    };

    let target = Arc::new(DlnaTarget {
        transport,
        status: tokio::sync::RwLock::new(snapshot.clone()),
        position_offset_ms,
        duration_override_ms,
        song_seam: Mutex::new(None),
        seen_swap_id: AtomicU64::new(0),
        ever_started: AtomicBool::new(start_playing || pause_after_play.is_some()),
        stream_clock: AtomicBool::new(false),
        idle_polls: AtomicU32::new(0),
        clock: Mutex::new(StreamClock {
            position_ms: initial_position_ms,
            updated_at: Instant::now(),
        }),
        play_intent: AtomicBool::new(start_playing),
    });
    // Replace any previous target *before* publishing the new one so the old
    // poller sees a different Arc and retires itself.
    *core.dlna.write().await = Some(target.clone());
    *core.current_device.write().await = Some(device.clone());
    push_status(core, &snapshot);
    spawn_dlna_poller(core, target);
    tracing::info!("dlna: playback started on '{}'", device.friendly_name);
    Ok(())
}

/// Broadcast one status snapshot to the FRB stream.
fn push_status(core: &CastCore, snapshot: &CastStatusSnapshot) {
    if let Ok(json) = serde_json::to_string(snapshot) {
        let _ = core.status_tx.send(json);
    }
}

/// Poll a DLNA renderer once a second for transport state and position.
///
/// Retires as soon as the target is no longer the active one (a new cast or
/// a stop), or after three consecutive failures — the renderer went away.
/// Move the app's song clock across a seamless **song** change.
///
/// The producer publishes where the new song took over; both status paths map
/// positions through that seam (see `DlnaTarget::song_position`). The poller
/// is the only writer of app-visible position, so it owns this.
fn sync_song_seam(core: &CastCore, target: &DlnaTarget) {
    let report: Option<SwapReport> = core.pipeline.lock().ok().and_then(|slot| {
        slot.as_ref()
            .and_then(|handle| handle.live.lock().ok().and_then(|live| live.swap_report))
    });
    let Some(report) = report else { return };
    if target.seen_swap_id.load(Ordering::Relaxed) == report.swap_id {
        return;
    }
    target.seen_swap_id.store(report.swap_id, Ordering::Relaxed);
    if !report.restart_display {
        // A same-song source change continues the timeline: nothing to move.
        return;
    }
    if let Ok(mut seam) = target.song_seam.lock() {
        *seam = Some(SongSeam {
            at_rel_ms: (report.at_out_us.max(0) / 1000).min(i64::MAX),
            duration_ms: report.duration_ms,
        });
    }
    tracing::info!(
        "dlna: seamless song change — the app's clock restarts at {:.3}s of the stream",
        report.at_out_us as f64 / 1e6
    );
}

fn spawn_dlna_poller(core: &'static CastCore, target: Arc<DlnaTarget>) {
    tracing::info!("dlna: status poller spawning");
    tokio::spawn(async move {
        tracing::info!("dlna: status poller started");
        let mut failures = 0u32;
        // Only a *change* of what the renderer reports is worth a line. This
        // poll runs four times a second, and logging every observation buried
        // the session's real events under thousands of identical lines.
        let mut last_observed: Option<Option<CastPlayerState>> = None;
        loop {
            // The app mirrors the renderer's position; a one-second poll
            // lets the TV run visibly ahead of the app's karaoke fill.
            // Four lightweight SOAP calls per second keep the two displays
            // within a fraction of a segment on a LAN.
            tokio::time::sleep(Duration::from_millis(250)).await;

            let still_active = core
                .dlna
                .read()
                .await
                .as_ref()
                .is_some_and(|current| Arc::ptr_eq(current, &target));
            if !still_active {
                tracing::info!("dlna: position poller retired (target not active)");
                break;
            }
            sync_song_seam(core, &target);

            let live_pipeline = has_live_pipeline(core);
            if target.stream_clock.load(Ordering::Relaxed) {
                let snapshot = advance_stream_clock(&target, live_pipeline).await;
                push_status(core, &snapshot);
                if snapshot.phase == CastPhase::Idle {
                    tracing::debug!("dlna: producer clock reached the end of the stream");
                    break;
                }
                continue;
            }

            let (state, position) = tokio::join!(
                target.transport.get_transport_info(),
                target.transport.get_position_info()
            );
            match (state, position) {
                (Ok(state), Ok(position)) => {
                    failures = 0;
                    let observed = player_state_from_transport(&state);
                    if matches!(
                        observed,
                        Some(
                            CastPlayerState::Playing
                                | CastPlayerState::Paused
                                | CastPlayerState::Buffering
                        )
                    ) {
                        target.ever_started.store(true, Ordering::Relaxed);
                    }
                    if observed == Some(CastPlayerState::Idle) {
                        target.idle_polls.fetch_add(1, Ordering::Relaxed);
                    } else {
                        target.idle_polls.store(0, Ordering::Relaxed);
                    }
                    let ever_started = target.ever_started.load(Ordering::Relaxed);
                    let idle_polls = target.idle_polls.load(Ordering::Relaxed);
                    if last_observed != Some(observed) {
                        tracing::info!(
                            "dlna: renderer reports {observed:?} (live pipeline={live_pipeline}, idle polls={idle_polls})"
                        );
                        last_observed = Some(observed);
                    }
                    if should_use_stream_clock(observed, ever_started, live_pipeline, idle_polls) {
                        target.stream_clock.store(true, Ordering::Relaxed);
                        tracing::info!(
                            "dlna: transport state is unusable for a live composited \
                             stream; using the producer clock"
                        );
                        let snapshot = advance_stream_clock(&target, live_pipeline).await;
                        push_status(core, &snapshot);
                        continue;
                    }
                    // Hold a suspicious `STOPPED` until the stream-clock
                    // decision is made. Publishing it immediately makes the
                    // app hand control back to the local player for one poll,
                    // then seize it again when the stream clock latches —
                    // audible glitch and a flash of the device picker.
                    if should_hold_idle_before_stream_clock(
                        observed,
                        ever_started,
                        live_pipeline,
                        idle_polls,
                    ) {
                        tracing::debug!("dlna: holding stopped poll before status decision");
                        continue;
                    }
                    let snapshot = {
                        let mut status = target.status.write().await;
                        status.player_state =
                            state_for_poll(observed, target.ever_started.load(Ordering::Relaxed));
                        status.phase = phase_from_player_state(status.player_state, status.phase);
                        let (song_pos, song_dur) =
                            target.song_position(position.rel_time_ms.max(0), position.duration_ms);
                        status.position_ms = if song_dur > 0 {
                            song_pos.min(song_dur)
                        } else {
                            song_pos
                        };
                        if song_dur > 0 {
                            status.duration_ms = song_dur;
                        } else if position.duration_ms > 0 {
                            status.duration_ms = position.duration_ms;
                        }
                        status.clone()
                    };
                    push_status(core, &snapshot);
                }
                (Err(e), _) | (_, Err(e)) => {
                    failures += 1;
                    tracing::warn!("dlna: position poll failed ({failures}/3): {e}");
                    if failures >= 3 {
                        let snapshot = {
                            let mut status = target.status.write().await;
                            status.phase = CastPhase::Error;
                            status.message = Some(format!("Lost contact with the renderer: {e}"));
                            status.clone()
                        };
                        push_status(core, &snapshot);
                        break;
                    }
                }
            }
        }
    });
}

/// UPnP `CurrentTransportState` → our player state.
fn player_state_from_transport(state: &str) -> Option<CastPlayerState> {
    match state {
        "PLAYING" => Some(CastPlayerState::Playing),
        "PAUSED_PLAYBACK" => Some(CastPlayerState::Paused),
        "STOPPED" | "NO_MEDIA_PRESENT" => Some(CastPlayerState::Idle),
        "TRANSITIONING" | "STOPPED_PENDING" => Some(CastPlayerState::Buffering),
        _ => None,
    }
}

/// Distinguish a renderer that has merely been loaded from one that has
/// finished playing. Both report `STOPPED`; only the latter follows an
/// actual playback state, so a cast started while the app is paused stays a
/// live paused session instead of being cleared on the next poll.
fn state_for_poll(
    observed: Option<CastPlayerState>,
    ever_started: bool,
) -> Option<CastPlayerState> {
    match observed {
        Some(CastPlayerState::Idle) if !ever_started => Some(CastPlayerState::Paused),
        other => other,
    }
}

/// Whether this renderer's AVTransport state must be ignored for the current
/// composited stream.
///
/// Some renderers (observed on 乐播) start their internal player for an HLS
/// URL but keep their DLNA AVTransport service at `STOPPED` with an empty
/// `TrackURI`/`RelTime`. Treating that as end-of-media clears the session
/// while the TV is visibly playing, so the producer clock becomes the source
/// of truth. The latch requires a live producer and several consecutive
/// stopped polls: a normal renderer may briefly report `STOPPED` while its
/// HLS client is still starting.
const STREAM_CLOCK_IDLE_POLLS: u32 = 8;

fn should_use_stream_clock(
    observed: Option<CastPlayerState>,
    ever_started: bool,
    live_pipeline: bool,
    idle_polls: u32,
) -> bool {
    live_pipeline
        && ever_started
        && observed == Some(CastPlayerState::Idle)
        && idle_polls >= STREAM_CLOCK_IDLE_POLLS
}

fn should_hold_idle_before_stream_clock(
    observed: Option<CastPlayerState>,
    ever_started: bool,
    live_pipeline: bool,
    idle_polls: u32,
) -> bool {
    live_pipeline
        && ever_started
        && observed == Some(CastPlayerState::Idle)
        && idle_polls < STREAM_CLOCK_IDLE_POLLS
}

/// Advance the app-visible position for a renderer whose transport state is
/// unusable. The producer's clock starts at the same source position the
/// renderer is told to play, so the UI remains on the song timeline. The TV's
/// HLS client can still be a few seconds behind; its pixels (including the
/// burned-in lyrics) are produced from the same timeline, so this only
/// affects the remote's readout, never the picture.
async fn advance_stream_clock(target: &DlnaTarget, live_pipeline: bool) -> CastStatusSnapshot {
    let mut status = target.status.write().await;
    let intended = if target.play_intent.load(Ordering::Relaxed) {
        CastPlayerState::Playing
    } else {
        CastPlayerState::Paused
    };
    if live_pipeline {
        // The transport may have already pushed an `Idle` snapshot before
        // the latch; the app's play/pause intent is the truth while the
        // producer is alive.
        status.player_state = Some(intended);
        status.phase = phase_from_player_state(status.player_state, status.phase);
    }
    let now = Instant::now();
    if let Ok(mut clock) = target.clock.lock() {
        if intended == CastPlayerState::Playing {
            let elapsed = now.duration_since(clock.updated_at).as_millis();
            let elapsed = i64::try_from(elapsed).unwrap_or(i64::MAX);
            clock.position_ms = clock.position_ms.saturating_add(elapsed);
        }
        clock.updated_at = now;
        let rel = clock.position_ms.max(0) - target.position_offset_ms;
        let (song_pos, song_dur) = target.song_position(rel, 0);
        status.position_ms = if song_dur > 0 {
            song_pos.min(song_dur)
        } else {
            song_pos
        };
        if song_dur > 0 {
            status.duration_ms = song_dur;
        }
    }
    if target.duration_override_ms > 0 && target.song_seam.lock().map_or(true, |s| s.is_none()) {
        status.duration_ms = target.duration_override_ms;
    }
    if !live_pipeline {
        let at_end = target.duration_override_ms <= 0
            || status.position_ms >= target.duration_override_ms.saturating_sub(500);
        if at_end {
            status.phase = CastPhase::Idle;
            status.player_state = Some(CastPlayerState::Idle);
        }
    }
    status.clone()
}

/// Keep the lifecycle phase in step with the player state, preserving
/// `Error` (which the poller sets itself and must not be overwritten).
fn phase_from_player_state(player_state: Option<CastPlayerState>, current: CastPhase) -> CastPhase {
    if current == CastPhase::Error {
        return current;
    }
    match player_state {
        Some(CastPlayerState::Playing) => CastPhase::Playing,
        Some(CastPlayerState::Paused) => CastPhase::Paused,
        Some(CastPlayerState::Buffering) => CastPhase::Buffering,
        Some(CastPlayerState::Idle) => CastPhase::Idle,
        None => current,
    }
}

/// The active DLNA target, if that is what is connected right now.
async fn active_dlna() -> Option<Arc<DlnaTarget>> {
    cast_core().dlna.read().await.as_ref().map(Arc::clone)
}

/// Publish a player-state change immediately (the poller catches up a second
/// later) so play/pause feels instant in the UI.
async fn publish_dlna_state(target: &DlnaTarget, player_state: CastPlayerState) {
    match player_state {
        CastPlayerState::Playing => target.play_intent.store(true, Ordering::Relaxed),
        CastPlayerState::Paused => target.play_intent.store(false, Ordering::Relaxed),
        CastPlayerState::Buffering | CastPlayerState::Idle => {}
    }
    let snapshot = {
        let mut status = target.status.write().await;
        status.player_state = Some(player_state);
        status.phase = phase_from_player_state(Some(player_state), status.phase);
        if let Ok(mut clock) = target.clock.lock() {
            clock.position_ms = status.position_ms.max(0);
            clock.updated_at = Instant::now();
        }
        status.clone()
    };
    push_status(cast_core(), &snapshot);
}

/// Roll back media registration after a failed cast start.
async fn cleanup_failed_start(core: &CastCore, reason: &'static str) {
    // Nothing is being served any more, so the producer has no reader — and
    // leaving it running would keep burning CPU on a stream nobody fetches.
    stop_picture_pipeline(core, reason);
    if let Some(token) = core.media_token.write().await.take() {
        core.media_server.remove_media(&token).await;
    }
}

/// Tear the session down completely.
///
/// `reason` travels to [`stop_picture_pipeline`]: a teardown is what stops the
/// producer, and the shutdown line should name the caller that asked for it
/// (a stop versus a new renderer replacing the current one).
async fn disconnect_session(core: &CastCore, reason: &'static str) {
    // A real teardown invalidates both reuse keys: the next start must
    // address a fresh target and push its URI again.
    *core.current_device.write().await = None;
    *core.active_media.write().await = None;
    core.dlna_pushed.write().await.take();

    // Dropping the target makes its poller retire on the next tick, before
    // the terminal idle snapshot below is pushed.
    let target = core.dlna.write().await.take();
    if let Some(target) = target {
        if let Err(e) = target.transport.stop().await {
            tracing::warn!("dlna: stop failed ({e}); the renderer may keep playing");
        }
    }

    cleanup_failed_start(core, reason).await;

    // Push a terminal idle snapshot so the UI resets.
    push_status(core, &CastStatusSnapshot::idle());
}

// ---------------------------------------------------------------------------
// Remote-control commands
// ---------------------------------------------------------------------------

pub async fn cast_play() -> Result<(), String> {
    let core = cast_core();
    let target = active_dlna().await.ok_or("no active cast session")?;

    // A paused HLS client re-joins the live edge when it resumes, and the
    // producer must advance for it to have anything to play. Reproduce from
    // the paused position under a fresh, briefly frozen token: the client
    // starts on the new stream's first segments instead of several seconds
    // into the old one, and the burned-in lyrics match the app position.
    let paused = matches!(
        target.status.read().await.player_state,
        Some(CastPlayerState::Paused)
    );
    let pipeline_active = has_live_pipeline(core);
    if paused && pipeline_active {
        let position = target.status.read().await.position_ms.max(0);
        let media = core
            .active_media
            .read()
            .await
            .clone()
            .ok_or("no active cast media")?;
        {
            let mut status = target.status.write().await;
            status.phase = CastPhase::Loading;
            status.player_state = Some(CastPlayerState::Buffering);
            status.position_ms = position;
            let snapshot = status.clone();
            drop(status);
            push_status(core, &snapshot);
        }
        return recast_at(core, media, position, true, "resume from pause").await;
    }

    target.transport.play().await?;
    target.ever_started.store(true, Ordering::Relaxed);
    set_pipeline_paused(core, false);
    publish_dlna_state(&target, CastPlayerState::Playing).await;
    Ok(())
}

pub async fn cast_pause() -> Result<(), String> {
    let core = cast_core();
    let target = active_dlna().await.ok_or("no active cast session")?;
    let pause_result = target.transport.pause().await;
    if target.stream_clock.load(Ordering::Relaxed) {
        // This renderer does not reflect pause in its AVTransport service.
        // Stop producing: its client may drain what it has buffered, but it
        // cannot run past the last produced segment. Resume recasts from the
        // producer clock, so the TV and the burned-in lyrics rejoin together.
        if let Err(e) = pause_result {
            tracing::warn!("dlna: pause command failed on producer-clock renderer: {e}");
        }
        set_pipeline_paused(core, true);
        publish_dlna_state(&target, CastPlayerState::Paused).await;
        return Ok(());
    }
    pause_result?;
    // Freeze only after the renderer reports it actually paused. A renderer
    // that acknowledges Pause but keeps playing would otherwise starve: the
    // producer would stop while the TV ran past the last segment.
    let mut paused = false;
    for _ in 0..10 {
        if target
            .transport
            .get_transport_info()
            .await
            .is_ok_and(|state| state == "PAUSED_PLAYBACK")
        {
            paused = true;
            break;
        }
        tokio::time::sleep(Duration::from_millis(100)).await;
    }
    if !paused {
        return Err("renderer did not pause".to_string());
    }
    set_pipeline_paused(core, true);
    publish_dlna_state(&target, CastPlayerState::Paused).await;
    Ok(())
}

pub async fn cast_seek(position_ms: i64) -> Result<(), String> {
    let core = cast_core();
    let target = active_dlna().await.ok_or("no active cast session")?;
    let media = core.active_media.read().await.clone();

    // A plain file is served directly: the renderer's own seek is the right
    // control. A composited HLS stream is different — it is being produced
    // from the source on our side, and a black-box renderer will accept a
    // seek target that does not exist yet (HTTP 200, position unchanged).
    // Restart the producer at the new position and hand the renderer a fresh
    // playlist whose zero maps to that position.
    let pipeline_active = has_live_pipeline(core);
    let Some(media) = media.filter(|_| pipeline_active) else {
        target.transport.seek(position_ms).await?;
        let snapshot = {
            let mut status = target.status.write().await;
            status.position_ms = position_ms.max(0);
            status.clone()
        };
        push_status(core, &snapshot);
        return Ok(());
    };
    let playing = matches!(
        target.status.read().await.player_state,
        Some(CastPlayerState::Playing | CastPlayerState::Buffering)
    );
    recast_at(core, media, position_ms, playing, "seek").await
}

/// Re-produce the cast stream from `position_ms` under a fresh token.
///
/// Used by seek and by resume-from-pause. Both need the renderer to start on
/// the first segment of a stream whose zero is the requested position; a
/// paused HLS client otherwise jumps to the live edge, and a seek into a
/// growing playlist is silently ignored by many renderers.
async fn recast_at(
    core: &'static CastCore,
    media: CastMedia,
    position_ms: i64,
    playing: bool,
    reason: &'static str,
) -> Result<(), String> {
    let device = core
        .current_device
        .read()
        .await
        .clone()
        .ok_or("no active cast device")?;
    let old_timeline = core.timeline.lock().ok().and_then(|t| *t);
    let song_duration = media
        .duration_ms
        .or(old_timeline.map(|t| t.duration_ms))
        .unwrap_or(0);
    let position_ms = if song_duration > 0 {
        position_ms.clamp(0, (song_duration - 1).max(0))
    } else {
        position_ms.max(0)
    };
    let output_height = if media.kind == "local" {
        resolve_output_height(core, &device).await
    } else {
        None
    };

    // Retire the old producer and its route *before* registering the new
    // token: the renderer will be pointed at a URL it has never fetched, so
    // stale segments cannot be mistaken for the new position.
    stop_picture_pipeline(core, reason);
    if let Some(stale) = core.media_token.write().await.take() {
        core.media_server.remove_media(&stale).await;
    }
    // A new stream starts at a new zero, so it must live at a URL the
    // renderer has never fetched; otherwise `needs_uri_push` correctly
    // refuses to re-push and the old HLS client keeps its old position.
    core.media_server.end_session().await;

    let entry = MediaEntry::new(
        media.kind.clone(),
        media.path_or_url.clone(),
        media.lyrics_blrc.as_deref(),
        media.style.clone(),
        media.video_offset_ms,
    );
    let token = core.media_server.register_media(entry).await;
    let base_url = core.media_server.public_base_url(&resolve_local_ip()).await;
    let hls = match prepare_picture_pipeline(
        core,
        &media,
        &token,
        &base_url,
        position_ms,
        output_height,
        SwapMode::Off,
    )
    .await
    {
        Ok(hls) => hls,
        Err(PrepareError { message, .. }) => {
            core.media_server.remove_media(&token).await;
            return Err(message);
        }
    };
    let has_hls = match hls {
        Prepared::Hls(_) => true,
        Prepared::Plain => false,
        Prepared::SwappedInPlace => {
            core.media_server.remove_media(&token).await;
            return Err("a seek cannot continue the running stream in place".to_string());
        }
    };
    // Have a small buffer on disk before the renderer fetches the playlist:
    // a strict HLS client treats a still-held first request as a failed
    // playlist update. Freeze at three segments for a playing recast too:
    // a live client enters at live-edge-minus-three, and with exactly three
    // segments that is segment 0 — the requested picture. Production resumes
    // below once the renderer has started, so the live edge cannot run away
    // before its first fetch.
    if has_hls {
        wait_for_segments(core, &token, if playing { 2 } else { 3 }).await;
        set_pipeline_paused(core, true);
    }
    let stream_timeline = if has_hls {
        core.timeline.lock().ok().and_then(|t| *t)
    } else {
        None
    };
    let (content_url, content_type) = match hls {
        Prepared::Hls(url) => (url, "application/vnd.apple.mpegurl".to_string()),
        _ => (
            format!("{base_url}/cast/media/{token}"),
            content_type_for(&media).to_string(),
        ),
    };
    *core.media_token.write().await = Some(token.clone());

    let result = cast_start_dlna(
        core,
        &device,
        &media,
        &content_url,
        &content_type,
        playing,
        Some(position_ms),
        stream_timeline,
        (has_hls && !playing).then(|| Duration::from_millis(700)),
    )
    .await;
    if result.is_err() {
        cleanup_failed_start(core, "failed recast").await;
        return result;
    }
    // Let the renderer fetch the three-segment playlist and enter at segment
    // 0 before the producer advances the live edge. Without this a live HLS
    // client joins at live-edge-minus-three after the producer has already
    // added several seconds, which is exactly the extra offset seen on the
    // reference renderer.
    if has_hls && playing {
        tokio::time::sleep(Duration::from_millis(900)).await;
        set_pipeline_paused(core, false);
    }
    result
}

pub async fn cast_set_volume(_level: f64) -> Result<(), String> {
    // Volume lives on RenderingControl, not AVTransport; we only discover the
    // latter today. Say so instead of pretending it was applied.
    if active_dlna().await.is_none() {
        return Err("no active cast session".to_string());
    }
    Err("volume control is not available for DLNA devices yet".to_string())
}

/// Current status snapshot serialized as JSON, for one-shot polling (page
/// load / widget init) when the status stream missed earlier events.
pub async fn cast_status_poll() -> String {
    match active_dlna().await {
        Some(target) => {
            let status = target.status.read().await;
            serde_json::to_string(&*status).unwrap_or_default()
        }
        None => serde_json::to_string(&CastStatusSnapshot::idle()).unwrap_or_default(),
    }
}

/// Watch cast status snapshots (JSON) pushed by the receiver.
pub async fn watch_cast_status(sink: StreamSink<String>) {
    let mut rx = cast_core().status_tx.subscribe();
    tokio::spawn(async move {
        loop {
            match rx.recv().await {
                Ok(msg) => {
                    let _ = sink.add(msg);
                }
                Err(broadcast::error::RecvError::Lagged(_)) => continue,
                Err(broadcast::error::RecvError::Closed) => break,
            }
        }
    });
}

/// Choose the Cast `contentType` for a media source.
fn content_type_for(media: &CastMedia) -> &'static str {
    if media.kind == "url" {
        return "video/mp4";
    }
    beadline_sharing::source_proxy::SourceProxy::content_type_for_file(&media.path_or_url)
}

// ---------------------------------------------------------------------------
// Session reuse decisions (requirements 2 and 3)
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;

    fn media(path: &str, title: &str) -> CastMedia {
        CastMedia {
            kind: "local".into(),
            path_or_url: path.into(),
            title: title.into(),
            duration_ms: Some(1_000),
            video_offset_ms: 0,
            audio_path_or_url: None,
            lyrics_blrc: None,
            style: None,
            font_data: Vec::new(),
            media_id: String::new(),
            smooth_source_switch: false,
            smooth_song_switch: false,
            hw_encode: 0,
            audio_offset_ms: 0,
            lyric_offset_ms: 0,
        }
    }

    #[test]
    fn selected_audio_is_detected_as_needing_a_mux() {
        // Without this, a 1080p source on a 1080p renderer with no lyrics is
        // "serve the plain file" — and the TV plays the video's own track
        // while the app plays the chosen accompaniment.
        let mut m = media("/v/a.mp4", "a");
        assert!(!selected_audio_needs_mux(&m));

        m.audio_path_or_url = Some("/a/accompaniment.m4a".into());
        assert!(selected_audio_needs_mux(&m));
    }

    #[test]
    fn a_remote_accompaniment_also_counts_as_needing_a_mux() {
        // It is refused by the planner before any pipeline opens, but the
        // guard must not classify it as "nothing to do" in the meantime.
        let mut m = media("/v/a.mp4", "a");
        m.audio_path_or_url = Some("https://x/a.m4a".into());
        assert!(selected_audio_needs_mux(&m));
    }

    #[test]
    fn an_empty_audio_path_means_the_video_track() {
        let mut m = media("/v/a.mp4", "a");
        m.audio_path_or_url = Some(String::new());
        assert!(!selected_audio_needs_mux(&m));
    }

    fn pushed(content_url: &str, path: &str, title: &str) -> PushedUri {
        PushedUri {
            content_url: content_url.into(),
            path_or_url: path.into(),
            audio_path_or_url: None,
            title: title.into(),
        }
    }

    fn dlna(uuid: &str, control_url: Option<&str>) -> CastDevice {
        CastDevice::dlna("TV", uuid, "model", "192.168.1.10", 0, control_url)
    }

    #[test]
    fn a_lyricless_file_needs_a_pipeline_only_when_it_must_shrink() {
        let Some((fixture, _blrc, font)) = picture_inputs() else {
            eprintln!("SKIP: pipeline fixture/font not present");
            return;
        };
        let mut m = media(&fixture, "A");
        m.font_data = font;
        // No lyrics and the TV can take the source as-is: the plain file is
        // the identical display, and no HLS token is needed.
        assert!(media_pipeline_key(&m, None).is_none());
        assert!(media_pipeline_key(&m, Some(720)).is_none());
        // A lower ceiling makes it a picture stream even without lyrics.
        let key = media_pipeline_key(&m, Some(180)).expect("downscale is a pipeline");
        assert_eq!(key.lyrics_hash, 0);
        assert_eq!(key.output_height, Some(180));
    }

    // --- SetAVTransportURI ------------------------------------------------

    #[test]
    fn first_start_always_pushes() {
        let m = media("/a.mp4", "A");
        assert!(needs_uri_push(None, "http://p:1/cast/media/tok", &m));
    }

    #[test]
    fn settings_change_with_the_same_media_does_not_push() {
        // The exact shape of an in-app settings recast: same device, same
        // file, only the lyric style moved. Re-pushing would make the TV
        // re-buffer for a change it could pick up from the same URL.
        let first = pushed("http://p:1/cast/media/tok", "/a.mp4", "A");
        let m = media("/a.mp4", "A");
        assert!(!needs_uri_push(
            Some(&first),
            "http://p:1/cast/media/tok",
            &m
        ));
    }

    #[test]
    fn a_song_change_pushes_despite_the_stable_url() {
        // The URL is session-scoped on purpose, so it alone cannot decide.
        let first = pushed("http://p:1/cast/media/tok", "/a.mp4", "A");
        let m = media("/b.mp4", "B");
        assert!(needs_uri_push(
            Some(&first),
            "http://p:1/cast/media/tok",
            &m
        ));
    }

    #[test]
    fn changing_the_accompaniment_audio_pushes() {
        let first = pushed("http://p:1/cast/media/tok", "/a.mp4", "A");
        let mut m = media("/a.mp4", "A");
        m.audio_path_or_url = Some("/a.accompaniment.m4a".into());
        assert!(needs_uri_push(
            Some(&first),
            "http://p:1/cast/media/tok",
            &m
        ));
    }

    #[test]
    fn a_moved_server_pushes() {
        // A new port means a different content URL entirely.
        let first = pushed("http://p:1/cast/media/tok", "/a.mp4", "A");
        let m = media("/a.mp4", "A");
        assert!(needs_uri_push(
            Some(&first),
            "http://p:2/cast/media/tok",
            &m
        ));
    }

    #[test]
    fn a_renamed_title_pushes() {
        let first = pushed("http://p:1/cast/media/tok", "/a.mp4", "A");
        let m = media("/a.mp4", "A (Remastered)");
        assert!(needs_uri_push(
            Some(&first),
            "http://p:1/cast/media/tok",
            &m
        ));
    }

    // --- teardown ---------------------------------------------------------

    #[test]
    fn a_different_renderer_is_disconnected() {
        let current = dlna("tv-a", Some("http://tv-a/ctrl"));
        let next = dlna("tv-b", Some("http://tv-b/ctrl"));
        assert!(should_disconnect(Some(&current), &next, true));
    }

    #[test]
    fn the_same_renderer_is_reused() {
        let current = dlna("tv-a", Some("http://tv-a/ctrl"));
        let next = dlna("tv-a", Some("http://tv-a/ctrl"));
        assert!(!should_disconnect(Some(&current), &next, true));
    }

    #[test]
    fn the_same_uuid_on_a_new_control_url_is_disconnected() {
        // Reachable through a fresh description fetch, so the control URL
        // moved; the old AVTransport is talking to a stale endpoint.
        let current = dlna("tv-a", Some("http://tv-a/ctrl"));
        let next = dlna("tv-a", Some("http://tv-a/ctrl2"));
        assert!(should_disconnect(Some(&current), &next, true));
    }

    // --- picture pipeline wiring (requirements 2, 3 and 4) ----------------

    /// Workspace paths the picture-pipeline tests need.
    ///
    /// The media fixture is generated by the harness rather than committed,
    /// so everything here skips without it instead of failing a checkout that
    /// has never run one.
    fn picture_inputs() -> Option<(String, String, Vec<u8>)> {
        let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
        let fixture = "/tmp/opencode/pipeline/src.mp4";
        if !std::path::Path::new(fixture).exists() {
            return None;
        }
        let font = root.join("assets/fonts/LXGWWenKai-Regular.ttf");
        let lyrics = root.join("test/fixtures/lyric_fidelity.blrc");
        if !font.exists() || !lyrics.exists() {
            return None;
        }
        Some((
            fixture.to_string(),
            std::fs::read_to_string(&lyrics).ok()?,
            std::fs::read(&font).ok()?,
        ))
    }

    fn composited_media(source: &str, blrc: &str, font: &[u8], offset: i64) -> CastMedia {
        let mut m = media(source, "song");
        m.lyrics_blrc = Some(blrc.to_string());
        m.font_data = font.to_vec();
        m.video_offset_ms = offset;
        m.style = Some(LyricStyle::default());
        m
    }

    fn live_of(core: &CastCore) -> Option<SharedLive> {
        core.pipeline
            .lock()
            .ok()?
            .as_ref()
            .map(|h| Arc::clone(&h.live))
    }

    /// Retire a test producer and wait for its thread to observe the stop.
    /// A detached encoder still shutting down at process exit segfaults.
    fn stop_and_wait(core: &CastCore, reason: &'static str) {
        let done = core
            .pipeline
            .lock()
            .ok()
            .and_then(|slot| slot.as_ref().map(|h| Arc::clone(&h.done)));
        stop_picture_pipeline(core, reason);
        if let Some(done) = done {
            for _ in 0..300 {
                if done.load(Ordering::Relaxed) {
                    break;
                }
                std::thread::sleep(Duration::from_millis(10));
            }
            assert!(done.load(Ordering::Relaxed), "producer did not stop");
        }
    }

    /// Whether `tool` answers `-version`. Local to this module so the cast
    /// tests do not reach into another crate's test harness for it.
    fn have(tool: &str) -> bool {
        std::process::Command::new(tool)
            .arg("-version")
            .output()
            .map(|o| o.status.success())
            .unwrap_or(false)
    }

    /// The AV1 twin of `beadline-picture/tests/common`'s `build_av1_source`
    /// (test harnesses do not cross crate boundaries): 6 s `testsrc2` + tone,
    /// libsvtav1 preset 12, AAC. The parsing guarantee belongs to
    /// `av1_container`; what this needs is a file `validate_source` and the
    /// pipeline both accept, so the settings contract can be replayed over a
    /// source that actually decodes — the byte-surgery fixture above can only
    /// fake AV1's *refusal*.
    fn build_av1_media(dst: &Path) -> bool {
        std::process::Command::new("ffmpeg")
            .args([
                "-y",
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "testsrc2=size=640x360:rate=30:duration=6",
                "-f",
                "lavfi",
                "-i",
                "sine=frequency=440:duration=6",
                "-c:v",
                "libsvtav1",
                "-preset",
                "12",
                "-crf",
                "40",
                "-pix_fmt",
                "yuv420p",
                "-c:a",
                "aac",
                "-b:a",
                "128k",
            ])
            .arg(dst)
            .status()
            .map(|s| s.success())
            .unwrap_or(false)
    }

    /// The H.264 fixture relabelled as AV1: a complete, parseable MP4 whose
    /// video sample entry now claims `av01`.
    ///
    /// Byte surgery rather than an encoder, so this runs with no `ffmpeg` in
    /// the shell. That is not a shortcut around the check: a decoder is only
    /// ever told what a file *claims* to contain, so a claim it cannot honour
    /// is exactly the situation `validate_source` exists to catch. Returns
    /// `None` if the fixture is absent or tagged in a way this test does not
    /// expect, and the caller skips rather than failing a clean checkout.
    fn av1_labelled_fixture(fixture: &str) -> Option<String> {
        let mut bytes = std::fs::read(fixture).ok()?;
        let mut hits = 0usize;
        for fourcc in [b"avc1".as_slice(), b"avc3".as_slice()] {
            for i in 0..=bytes.len().saturating_sub(4) {
                if &bytes[i..i + 4] == fourcc {
                    bytes[i..i + 4].copy_from_slice(b"av01");
                    hits += 1;
                }
            }
        }
        if hits == 0 {
            return None;
        }
        let path =
            std::env::temp_dir().join(format!("beadline-av1-labelled-{}.mp4", std::process::id()));
        std::fs::write(&path, &bytes).ok()?;
        Some(path.to_str()?.to_string())
    }

    /// The URL a prepared stream is addressed at, panicking otherwise.
    fn hls_url(prepared: Prepared, why: &str) -> String {
        match prepared {
            Prepared::Hls(url) => url,
            other => panic!("{why}: got {other:?}"),
        }
    }

    fn hls_url_opt(prepared: Prepared) -> Option<String> {
        match prepared {
            Prepared::Hls(url) => Some(url),
            _ => None,
        }
    }

    #[tokio::test]
    async fn a_source_without_lyrics_is_downscaled_when_the_tv_is_smaller() {
        let Some((fixture, _blrc, font)) = picture_inputs() else {
            eprintln!("SKIP: pipeline fixture/font not present");
            return;
        };
        let core = preview_core();
        let token = "test-downscale-only";
        let base = "http://127.0.0.1:1";
        let mut media = media(&fixture, "song");
        media.font_data = font;
        // No lyrics: the only reason this runs through the pipeline is the
        // renderer's 360p ceiling.
        let prepared =
            prepare_picture_pipeline(core, &media, token, base, 0, Some(180), SwapMode::Off)
                .await
                .expect("a downscale-only stream must build");
        hls_url(prepared, "a downscaled source must still be a playlist");

        let (width, height) = core
            .pipeline
            .lock()
            .expect("pipeline lock")
            .as_ref()
            .expect("pipeline handle")
            .dims;
        assert_eq!(height, 180, "the TV ceiling must size the output");
        assert!(width < 640, "the source must not stay at full width");
        stop_and_wait(core, "test done");
    }

    #[tokio::test]
    async fn a_lyric_layer_is_served_as_hls_and_a_settings_change_stays_in_place() {
        let Some((fixture, blrc, font)) = picture_inputs() else {
            eprintln!("SKIP: pipeline fixture/font/lyrics not present");
            return;
        };
        let core = cast_core();
        let token = "test-hls-session";
        let base = "http://127.0.0.1:1";
        let dir = std::env::temp_dir().join("beadline-cast-hls").join(token);

        // --- built once, addressed by a playlist URL -----------------------
        let first = prepare_picture_pipeline(
            core,
            &composited_media(&fixture, &blrc, &font, 0),
            token,
            base,
            0,
            None,
            SwapMode::Off,
        )
        .await
        .expect("pipeline should build");
        let first = hls_url(first, "a lyric layer must yield a picture stream");
        assert_eq!(
            first,
            format!("{base}/cast/hls/{token}/index.m3u8"),
            "the renderer has to be given the playlist, and relative segment \
             URLs only resolve under its own directory"
        );
        let playlist = dir.join("index.m3u8");
        assert!(
            playlist.exists() && playlist.metadata().map(|m| m.len() > 0).unwrap_or(false),
            "an empty-but-valid playlist must exist before the renderer is told \
             about it (requirement 2): {}",
            playlist.display()
        );
        let handle_after_build = live_of(core).expect("pipeline handle published");

        // --- a settings change refreshes, never rebuilds -------------------
        let mut changed = composited_media(&fixture, &blrc, &font, 0);
        changed.style = Some(LyricStyle {
            lyrics_mode: "floating".into(),
            ..LyricStyle::default()
        });
        let second = prepare_picture_pipeline(core, &changed, token, base, 0, None, SwapMode::Off)
            .await
            .expect("settings change should not fail");
        assert_eq!(
            hls_url_opt(second).as_deref(),
            Some(first.as_str()),
            "requirement 3 forbids moving the address out from under a renderer \
             that is already playing it"
        );
        let handle_after_change =
            live_of(core).expect("pipeline handle survives a settings change");
        assert!(
            Arc::ptr_eq(&handle_after_build, &handle_after_change),
            "the pipeline was rebuilt instead of refreshed — the renderer would \
             re-buffer for a settings change"
        );
        let (generation, mode) = {
            let live = handle_after_change.lock().expect("live lock");
            (live.generation, live.style.layout)
        };
        assert!(
            generation > 0,
            "a change must be observable by the producer"
        );
        assert_eq!(
            mode,
            beadline_capture::renderer::Layout::Floating,
            "the new style must actually reach the renderer's shared state"
        );

        // --- a rejected start must not blank the TV ------------------------
        let before_reject = live_of(core);
        let mut bad = composited_media(&fixture, &blrc, &font, 0);
        bad.font_data.clear();
        let rejected =
            prepare_picture_pipeline(core, &bad, token, base, 0, None, SwapMode::Off).await;
        let rejected = rejected.expect_err(
            "a missing face has to be an error, not a \
            silent fallback to some other typeface",
        );
        assert!(
            rejected.session_survived,
            "a missing face is refused before teardown — the caller must know \
             the running session is intact, or its cleanup will blank the TV \
             from one layer up"
        );
        assert!(
            Arc::ptr_eq(
                &before_reject.expect("handle existed before the rejection"),
                &live_of(core).expect("handle still exists after the rejection")
            ),
            "a failed start tore down the pipeline that was serving the renderer"
        );

        // --- a wrong codec is refused before it can cost us the TV ---------
        // Same rule as the missing face above, but for the refusal this
        // feature exists for: only H.264/AV1 sources can be composited, so
        // every other codec is a hard error — and a hard error must cost the
        // rejection alone, never the stream that is already playing. This
        // fixture is an AV1-*labelled* track with no usable `av1C` (the
        // fourcc was patched on an H.264 file), so it parses as an opaque
        // AV1 entry: named, refused, and still not worth the TV.
        if let Some(av1) = av1_labelled_fixture(&fixture) {
            let before_codec = live_of(core);
            let refused = prepare_picture_pipeline(
                core,
                &composited_media(&av1, &blrc, &font, 0),
                token,
                base,
                0,
                None,
                SwapMode::Off,
            )
            .await;
            let err = refused.expect_err("a source that is not H.264 must be refused");
            assert!(
                err.message.contains("AV1") && err.message.contains("H.264"),
                "the refusal must name the codec the file claims and the one that \
                 would have worked: {}",
                err.message
            );
            assert!(
                err.session_survived,
                "a wrong codec is refused before teardown — the caller must know the \
                 running session is intact"
            );
            assert!(
                Arc::ptr_eq(
                    &before_codec.expect("handle existed before the refusal"),
                    &live_of(core).expect("handle still exists after the refusal")
                ),
                "a file with the wrong codec retired the pipeline that was serving the renderer"
            );
        } else {
            eprintln!("SKIP: codec-refusal section (fixture absent or not avc-tagged)");
        }

        // --- a different source is a different pipeline --------------------
        let other = composited_media(&fixture, &blrc, &font, 250);
        prepare_picture_pipeline(core, &other, token, base, 0, None, SwapMode::Off)
            .await
            .expect("a new source should build");
        let after_swap = live_of(core).expect("handle after swap");
        assert!(
            !Arc::ptr_eq(&handle_after_change, &after_swap),
            "a different source must not be served by the old pipeline"
        );

        // --- an AV1 source carries the same settings path -------------------
        // Requirement 3 holds for every source shape we accept, so the
        // settings-change contract is replayed over a real `av01` track:
        // built once, addressed by the playlist URL, then a style-only
        // re-entry keeps that URL and that pipeline handle and bumps the
        // generation. Needs a file that actually decodes (the byte-surgery
        // fixture above can only fake AV1's refusal), hence ffmpeg — dev
        // shell only, skipped like every other verification-tooling path.
        let av1 =
            std::env::temp_dir().join(format!("beadline-av1-style-{}.mp4", std::process::id()));
        if !have("ffmpeg") {
            eprintln!("SKIP: AV1 settings phase — ffmpeg not on PATH (dev shell only)");
        } else if !build_av1_media(&av1) {
            eprintln!("SKIP: AV1 settings phase — ffmpeg could not build an AV1 source");
        } else {
            let av1 = av1.to_str().expect("utf8 path").to_string();
            let first_av1 = prepare_picture_pipeline(
                core,
                &composited_media(&av1, &blrc, &font, 0),
                token,
                base,
                0,
                None,
                SwapMode::Off,
            )
            .await
            .expect("an AV1 source must build a picture stream");
            let first_av1 = hls_url(first_av1, "AV1 with a lyric layer must yield a playlist");
            assert_eq!(
                first_av1,
                format!("{base}/cast/hls/{token}/index.m3u8"),
                "the AV1 session has to be addressed the same way"
            );

            let av1_handle = live_of(core).expect("AV1 pipeline handle published");
            let mut av1_changed = composited_media(&av1, &blrc, &font, 0);
            av1_changed.style = Some(LyricStyle {
                lyrics_mode: "floating".into(),
                ..LyricStyle::default()
            });
            let second_av1 =
                prepare_picture_pipeline(core, &av1_changed, token, base, 0, None, SwapMode::Off)
                    .await
                    .expect("an AV1 settings change should not fail");
            assert_eq!(
                hls_url_opt(second_av1).as_deref(),
                Some(first_av1.as_str()),
                "an AV1 settings change must not move the renderer's URL either"
            );
            let av1_after = live_of(core).expect("AV1 handle survives a settings change");
            assert!(
                Arc::ptr_eq(&av1_handle, &av1_after),
                "the AV1 pipeline was rebuilt instead of refreshed — the renderer \
                 would re-buffer for a settings change over an AV1 source"
            );
            let (generation, mode) = {
                let live = av1_after.lock().expect("live lock");
                (live.generation, live.style.layout)
            };
            assert!(
                generation > 0,
                "an AV1 settings change must be observable by the producer"
            );
            assert_eq!(
                mode,
                beadline_capture::renderer::Layout::Floating,
                "the new style must reach the shared state over an AV1 source too"
            );
            let _ = std::fs::remove_file(&av1);
        }

        stop_and_wait(core, "test");
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn nothing_to_reuse_disconnects() {
        let next = dlna("tv-a", Some("http://tv-a/ctrl"));
        assert!(should_disconnect(None, &next, true));
        // Target gone even though we still remember the device.
        assert!(should_disconnect(Some(&next), &next, false));
    }

    // --- check_source_castable ---------------------------------------------
    #[tokio::test]
    async fn remote_sources_are_always_castable() {
        // The renderer fetches URLs itself; the compositor never sees them.
        assert!(
            check_source_castable("http://192.168.1.9/x.mp4".into())
                .await
                .is_ok()
        );
        assert!(
            check_source_castable("https://example.com/x.mp4".into())
                .await
                .is_ok()
        );
    }

    #[tokio::test]
    async fn missing_local_file_is_rejected_by_name() {
        let err = check_source_castable("/nonexistent/beadline-skip-test.mp4".into())
            .await
            .expect_err("a path that does not exist cannot be cast");
        assert!(
            err.contains("media file not found"),
            "the skip loop needs a recognisable source failure, got: {err}"
        );
    }

    // --- paused-session polling --------------------------------------------

    #[test]
    fn a_loaded_but_never_played_renderer_stays_paused() {
        // SetAVTransportURI without Play leaves gmediarender in STOPPED; that
        // is a paused cast, not an ended one, so the UI must keep the session.
        assert_eq!(
            state_for_poll(Some(CastPlayerState::Idle), false),
            Some(CastPlayerState::Paused)
        );
    }

    #[test]
    fn a_stopped_renderer_after_playback_ends_the_session() {
        assert_eq!(
            state_for_poll(Some(CastPlayerState::Idle), true),
            Some(CastPlayerState::Idle)
        );
        assert_eq!(
            state_for_poll(Some(CastPlayerState::Playing), false),
            Some(CastPlayerState::Playing),
            "a renderer that autoplayed is live even before our first Play"
        );
    }

    // --- producers whose AVTransport lies ---------------------------------

    #[test]
    fn a_live_stream_with_a_stopped_transport_switches_to_the_producer_clock() {
        // 乐播 reports STOPPED with no TrackURI while its internal player is
        // visibly playing the HLS we sent it. Once the producer is live and
        // the renderer has been stopped for ~2 s, its status cannot be the
        // source of truth.
        assert!(should_use_stream_clock(
            Some(CastPlayerState::Idle),
            true,
            true,
            8
        ));
    }

    #[test]
    fn stream_clock_waits_for_startup_before_latching() {
        assert!(
            !should_use_stream_clock(Some(CastPlayerState::Idle), true, true, 7),
            "a normal renderer can be briefly STOPPED while its HLS client starts"
        );
        assert!(
            !should_use_stream_clock(Some(CastPlayerState::Idle), false, true, 8),
            "never latch before this load has begun"
        );
        assert!(
            !should_use_stream_clock(Some(CastPlayerState::Idle), true, false, 8),
            "without a live producer there is no clock to follow"
        );
        assert!(
            !should_use_stream_clock(Some(CastPlayerState::Playing), true, true, 8),
            "a working transport must continue to drive the app"
        );
    }

    #[test]
    fn suspicious_idle_is_withheld_until_the_latch_decision() {
        // An idle snapshot must not reach Dart during the observation window:
        // CastViewModel treats one as "session over" and briefly hands the
        // audio back to the local player.
        assert!(should_hold_idle_before_stream_clock(
            Some(CastPlayerState::Idle),
            true,
            true,
            0
        ));
        assert!(should_hold_idle_before_stream_clock(
            Some(CastPlayerState::Idle),
            true,
            true,
            7
        ));
        assert!(
            !should_hold_idle_before_stream_clock(Some(CastPlayerState::Idle), true, true, 8),
            "at the threshold the stream clock must be selected instead"
        );
        assert!(
            !should_hold_idle_before_stream_clock(Some(CastPlayerState::Idle), true, false, 7),
            "a genuinely finished producer must end the session immediately"
        );
    }
}
