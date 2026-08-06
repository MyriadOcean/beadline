//! FRB API: Google Cast (Chromecast / Google TV) hand-off.
//!
//! All logic lives in `beadline-cast` (connection, mDNS discovery, media
//! serving, WebVTT conversion). This module is a thin adapter:
//!
//! - `discover_cast_devices` — mDNS browse (~2.5s) for `_googlecast._tcp.local.`
//! - `cast_start` — ensure the media server is running, register media +
//!   lyrics (karaoke ASS burned into the transcoded video, or a WebVTT text
//!   track when the video cannot be transcoded), connect to the device
//!   receiver, and hand off playback to the TV preserving the local
//!   play/pause state and position.
//! - `cast_play/pause/seek/set_volume/stop` — remote-control commands.
//! - `watch_cast_status` — JSON snapshots (`CastStatusSnapshot`) pushed as an
//!   FRB stream; the receiver is the source of truth for state/position/volume.
//!
//! Dart stays a thin shell: widgets view `CastStatusSnapshot` and send simple
//! commands, mirroring the all-in-Rust strategy (a future Dioxus UI would talk
//! to the same crate unchanged).

use std::path::PathBuf;
use std::sync::Arc;
use std::sync::OnceLock;
use std::time::Duration;

use beadline_cast::server::{CastMediaServer, MediaEntry};
use beadline_cast::session::{CastEvent, CastSession};
use beadline_cast::transcode::{find_ffmpeg, needs_transcode, probe_video_codec, HlsTranscoder};
use tokio::sync::broadcast;
use tokio::sync::Mutex;

use crate::frb_generated::StreamSink;

// Re-export the cast crate's types so FRB mirrors them.
pub use beadline_cast::state::{
    CastDevice, CastMedia, CastPhase, CastPlayerState, CastStatusSnapshot,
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
}

#[flutter_rust_bridge::frb(mirror(CastMedia))]
#[frb(unignore)]
pub struct _CastMedia {
    pub kind: String,
    pub path_or_url: String,
    pub title: String,
    pub duration_ms: Option<i64>,
    pub lyrics_text: Option<String>,
    pub video_offset_ms: i64,
    pub audio_path_or_url: Option<String>,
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

/// One in-process cast core: a media server plus an optional active session.
struct CastCore {
    media_server: CastMediaServer,
    session: tokio::sync::RwLock<Option<Arc<CastSession>>>,
    status_tx: broadcast::Sender<String>,
    media_token: tokio::sync::RwLock<Option<String>>,
    /// Active HLS transcoder, when the source codec needs converting for the
    /// receiver (e.g. AV1). None for passthrough media.
    transcoder: Mutex<Option<HlsTranscoder>>,
    /// HLS dir produced by an external pipeline (Android FFmpegKit sessions
    /// in Dart). Unlike [`Self::transcoder`], no in-process ffmpeg runs: the
    /// dir is registered with the media server and removed on teardown.
    external_hls_dir: tokio::sync::RwLock<Option<PathBuf>>,
    /// Target position of the last HLS transcode restart; suppresses repeated
    /// restarts while the new segment window is being rebuilt.
    hls_restart_target: tokio::sync::RwLock<Option<f64>>,
}

static CAST_CORE: OnceLock<CastCore> = OnceLock::new();

fn cast_core() -> &'static CastCore {
    CAST_CORE.get_or_init(|| {
        let (status_tx, _) = broadcast::channel(64);
        CastCore {
            media_server: CastMediaServer::new(),
            session: tokio::sync::RwLock::new(None),
            status_tx,
            media_token: tokio::sync::RwLock::new(None),
            transcoder: Mutex::new(None),
            external_hls_dir: tokio::sync::RwLock::new(None),
            hls_restart_target: tokio::sync::RwLock::new(None),
        }
    })
}

// ---------------------------------------------------------------------------
// Discovery
// ---------------------------------------------------------------------------

/// Browse mDNS for Google Cast devices for up to `timeout_ms` (default 2500).
pub async fn discover_cast_devices(timeout_ms: Option<u32>) -> Result<Vec<CastDevice>, String> {
    let timeout = Duration::from_millis(timeout_ms.unwrap_or(2500).max(500) as u64);
    beadline_cast::discovery::discover_devices(timeout).await
}

// ---------------------------------------------------------------------------
// Session lifecycle
// ---------------------------------------------------------------------------

/// Hand the currently-playing media off to a cast device.
///
/// 1. Starts (or reuses) the HTTP media server on the phone.
/// 2. Registers the media + lyrics under an opaque token. Local video with
///    lyrics gets a karaoke ASS track burned into the frames during the HLS
///    transcode; other sources get a WebVTT text track.
/// 3. When the source codec cannot be decoded by the receiver (e.g. AV1) or
///    lyrics must be burned in, starts an HLS transcode (`transcode` module)
///    and points the receiver at the generated playlist instead of the raw
///    file. The ffmpeg binary is discovered on PATH etc. — this is the
///    desktop path; Android uses [`cast_start_external_hls`].
/// 4. Connects to the device, launches the Default Media Receiver, and loads
///    the media while preserving the local playback state: the receiver
///    autoplays only when `start_playing` is set, and seeks to
///    `start_position_ms` instead of starting at 0. The phone becomes a
///    remote; the TV is the display.
pub async fn cast_start(
    device: CastDevice,
    media: CastMedia,
    start_playing: bool,
    start_position_ms: Option<i64>,
) -> Result<(), String> {
    start_cast_inner(device, media, start_playing, start_position_ms, None).await
}

/// Start a cast session whose HLS output was produced by an external
/// pipeline (Android FFmpegKit sessions in Dart) rather than by the
/// in-process ffmpeg spawn used on desktop.
///
/// `hls_dir` must already hold a ready `index.m3u8` + segments (the Dart
/// side waits for readiness before calling). Codec probe and transcode
/// decisions are skipped: the media is assumed to be receiver-friendly
/// H.264. Any `media.lyrics_text` is attached as a WebVTT text track —
/// karaoke burn-in must already be baked into the transcoded frames, so
/// pass `None` lyrics when the external pipeline burned an ASS file.
pub async fn cast_start_external_hls(
    device: CastDevice,
    media: CastMedia,
    start_playing: bool,
    start_position_ms: Option<i64>,
    hls_dir: String,
) -> Result<(), String> {
    let dir = PathBuf::from(hls_dir);
    if !dir.is_dir() {
        return Err(format!("external hls dir not found: {}", dir.display()));
    }
    if !HlsTranscoder::has_segments(&dir).await {
        return Err(format!(
            "external hls dir has no ready playlist: {}",
            dir.display()
        ));
    }
    start_cast_inner(device, media, start_playing, start_position_ms, Some(dir)).await
}

async fn start_cast_inner(
    device: CastDevice,
    media: CastMedia,
    start_playing: bool,
    start_position_ms: Option<i64>,
    external_hls_dir: Option<PathBuf>,
) -> Result<(), String> {
    let core = cast_core();
    tracing::info!(
        "cast: start to '{}' ({})",
        device.friendly_name,
        device.host
    );

    // Free any stale session (also stops any running transcode) first.
    disconnect_session(core).await;

    // --- Probe the source codec (local only, in-process transcode only) ----
    // `ffmpeg_path` is Some when a binary is available; `probed_codec` is the
    // first video codec of the source, None when it has no video stream.
    // External-HLS sessions (Android) were already probed/transcoded in Dart,
    // so no probe runs here.
    let (ffmpeg_path, probed_codec) = if external_hls_dir.is_none() && media.kind == "local" {
        match find_ffmpeg() {
            Some(ffmpeg) => (
                Some(ffmpeg.clone()),
                probe_video_codec(&ffmpeg, &media.path_or_url).await,
            ),
            None => (None, None),
        }
    } else {
        (None, None)
    };
    let has_video = probed_codec.is_some();
    let must_transcode = probed_codec.as_deref().is_some_and(needs_transcode);
    // Playback settings such as accompaniment mode replace the video's own
    // audio with a separate file. Only local video can be remapped (remote
    // URLs cannot be reliably re-encoded on the phone): the HLS transcode
    // then takes a second input. When no ffmpeg exists the remap is dropped
    // (fall back to the video's native audio) and logged.
    let separate_audio = media.audio_path_or_url.as_deref().is_some_and(|a| a != media.path_or_url);
    let want_audio_remap = media.kind == "local" && has_video && separate_audio;
    let must_transcode = must_transcode || want_audio_remap;

    // --- Decide how lyrics reach the TV --------------------------------------
    // Local video (in-process transcode): burn a karaoke ASS track into the
    // transcoded frames (the receiver's text-track renderer cannot do karaoke
    // effects). Otherwise — remote URL, audio-only, no ffmpeg for the burn, or
    // an external-HLS session whose burn already happened in Dart — attach the
    // WebVTT text track.
    let mut burn_in_ass: Option<String> = None;
    let lyrics_vtt = if external_hls_dir.is_none() && has_video && ffmpeg_path.is_some() {
        match media.lyrics_text.as_deref().map(str::trim).filter(|t| !t.is_empty()) {
            Some(text) => match beadline_cast::lyrics::lyrics_to_ass(text, media.video_offset_ms) {
                Ok(Some(ass)) => {
                    burn_in_ass = Some(ass);
                    None
                }
                Ok(None) => {
                    Some(beadline_cast::lyrics::lyrics_to_webvtt(text, media.video_offset_ms)?)
                }
                Err(e) => return Err(e),
            },
            None => None,
        }
    } else {
        media
            .lyrics_text
            .as_deref()
            .map(|text| beadline_cast::lyrics::lyrics_to_webvtt(text, media.video_offset_ms))
            .transpose()?
    };
    tracing::info!(
        "cast: lyrics path: {}",
        if burn_in_ass.is_some() {
            "ass karaoke burn-in"
        } else if lyrics_vtt.is_some() {
            "webvtt text track"
        } else {
            "none"
        }
    );

    let entry = MediaEntry {
        kind: media.kind.clone(),
        path_or_url: media.path_or_url.clone(),
        lyrics_vtt,
    };
    let media_token = core.media_server.register_media(entry).await;

    // Bind the server on first use; reuse thereafter.
    let _addr = match core.media_server.bound_addr().await {
        Some(addr) => addr,
        None => core.media_server.start().await?,
    };
    let base_url = core.media_server.public_base_url(&resolve_local_ip()).await;

    // --- Point the receiver at an HLS stream when the source codec cannot
    //     be decoded, when lyrics must be burned into the video, or when the
    //     audio track must be remapped (accompaniment / separate audio) ------
    // External-HLS sessions (Android FFmpegKit in Dart) skip the in-process
    // transcoder: the already-populated dir is registered with the media
    // server and window advance is driven from Dart.
    let hls_transcode = if let Some(dir) = external_hls_dir {
        core.media_server.register_hls(&media_token, dir.clone()).await;
        *core.external_hls_dir.write().await = Some(dir);
        None
    } else if must_transcode || burn_in_ass.is_some() {
        if let Some(ffmpeg) = ffmpeg_path {
            let dir = std::env::temp_dir()
                .join("beadline_cast")
                .join("hls")
                .join(&media_token);
            let mut ass_path: Option<PathBuf> = None;
            if let Some(ass_content) = burn_in_ass.take() {
                // The ASS must exist before ffmpeg starts; the transcode
                // itself also creates this dir, so just ensure it here.
                let ass = dir.join("lyrics.ass");
                if let Err(e) = tokio::fs::create_dir_all(&dir).await {
                    core.media_server.remove_media(&media_token).await;
                    return Err(format!("hls dir create failed: {e}"));
                }
                if let Err(e) = tokio::fs::write(&ass, ass_content).await {
                    core.media_server.remove_media(&media_token).await;
                    return Err(format!("lyrics ass write failed: {e}"));
                }
                ass_path = Some(ass);
            }
            let audio_source = if want_audio_remap {
                media.audio_path_or_url.as_deref().map(PathBuf::from)
            } else {
                None
            };
            if want_audio_remap && audio_source.is_none() {
                tracing::warn!(
                    "cast: audio remap requested but no audio path resolved; using video audio"
                );
            }
            match HlsTranscoder::start(
                &ffmpeg,
                &media.path_or_url,
                &dir,
                ass_path.as_deref(),
                audio_source.as_deref(),
            )
            .await
            {
                Ok(mut tx) => match tx.wait_ready(Duration::from_secs(30)).await {
                    Ok(()) => {
                        tracing::info!("cast: hls transcode ready at {}", dir.display());
                        core.media_server.register_hls(&media_token, dir).await;
                        Some(tx)
                    }
                    Err(e) => {
                        tx.stop().await;
                        let _ = tokio::fs::remove_dir_all(&dir).await;
                        core.media_server.remove_media(&media_token).await;
                        return Err(format!("transcode failed: {e}"));
                    }
                },
                Err(e) => {
                    core.media_server.remove_media(&media_token).await;
                    return Err(e);
                }
            }
        } else {
            // Unreachable: the burn-in decision above required ffmpeg, and
            // `must_transcode` implies a probe which required it too.
            None
        }
    } else {
        None
    };
    *core.transcoder.lock().await = hls_transcode;

    let is_hls = core.transcoder.lock().await.is_some()
        || core.external_hls_dir.read().await.is_some();
    let content_type = if is_hls {
        "application/vnd.apple.mpegurl"
    } else {
        content_type_for(&media)
    };
    let content_url = if is_hls {
        format!("{base_url}/cast/hls/{media_token}/index.m3u8")
    } else {
        format!("{base_url}/cast/media/{media_token}")
    };
    let lyrics_url = if core.media_server.has_lyrics(&media_token).await {
        Some(format!("{base_url}/cast/lyrics/{media_token}"))
    } else {
        None
    };
    tracing::info!(
        "cast: media URL {content_url} (type {content_type}), lyrics URL: {}",
        lyrics_url.as_deref().unwrap_or("(none)")
    );

    // Register the token early so a failed connect still cleans up cleanly.
    *core.media_token.write().await = Some(media_token.clone());

    // --- Connect to the device ----------------------------------------------
    let (session, mut event_rx) =
        match CastSession::connect(&device.host, device.port, device.friendly_name.clone()).await {
            Ok(conn) => conn,
            Err(e) => {
                tracing::error!("cast: connect to {} failed: {e}", device.host);
                cleanup_failed_start(core).await;
                return Err(e);
            }
        };
    tracing::info!("cast: session established with '{}'", device.friendly_name);

    *core.session.write().await = Some(session.clone());

    // Forward status events to the FRB stream as JSON strings, keeping the
    // HLS transcode window ahead of the receiver position in the process.
    let status_tx = core.status_tx.clone();
    tokio::spawn(async move {
        while let Some(event) = event_rx.recv().await {
            let CastEvent::StatusChanged(snapshot) = event;
            maybe_advance_hls_window(core, &snapshot).await;
            if let Ok(json) = serde_json::to_string(&snapshot) {
                let _ = status_tx.send(json);
            }
        }
    });

    // --- Load media on the receiver, preserving the local playback state ---
    // `autoplay` mirrors whether the phone was playing when the cast was
    // started — a paused song must not force-play on the TV — and
    // `current_time` resumes from the local position instead of 0.
    let load = build_load_request(
        &content_url,
        content_type,
        &media,
        lyrics_url.as_deref(),
        start_playing,
        start_position_ms,
    );
    session.load(load).await
}
/// Stop the cast session, release the media token and local server resources.
pub async fn cast_stop() -> Result<(), String> {
    tracing::info!("cast: stop requested");
    disconnect_session(cast_core()).await;
    Ok(())
}

/// Stop the active HLS transcoder (if any) and remove its temp dir.
async fn stop_transcoder(core: &CastCore) {
    let mut guard = core.transcoder.lock().await;
    if let Some(mut tx) = guard.take() {
        let dir = tx.dir.clone();
        tx.stop().await;
        let _ = tokio::fs::remove_dir_all(&dir).await;
        tracing::debug!("cast: removed hls temp dir {}", dir.display());
    }
}

/// Roll back media registration + transcode after a failed cast start.
async fn cleanup_failed_start(core: &CastCore) {
    stop_transcoder(core).await;
    remove_external_hls_dir(core).await;
    if let Some(token) = core.media_token.write().await.take() {
        core.media_server.remove_media(&token).await;
    }
}

/// Remove the external (Dart FFmpegKit) HLS dir, if any.
async fn remove_external_hls_dir(core: &CastCore) {
    if let Some(dir) = core.external_hls_dir.write().await.take() {
        let _ = tokio::fs::remove_dir_all(&dir).await;
        tracing::debug!("cast: removed external hls dir {}", dir.display());
    }
}

/// Keep the HLS transcode window ahead of the receiver's playback position.
///
/// ffmpeg normally encodes far ahead of realtime, but a forward seek (phone
/// or TV remote) can land beyond the generated window; the receiver then
/// stalls at the last segment. Whenever the position approaches the generated
/// edge, restart the transcode at that position (fast input seek).
async fn maybe_advance_hls_window(core: &CastCore, snapshot: &CastStatusSnapshot) {
    let position = snapshot.position_ms.max(0) as f64 / 1000.0;
    if position <= 0.0 {
        return;
    }
    let mut guard = core.transcoder.lock().await;
    let Some(tx) = guard.as_mut() else {
        return;
    };
    let generated = HlsTranscoder::generated_seconds(&tx.dir).await;

    // A restart rebuilds the window from 0; suppress follow-up restarts until
    // the new window covers the target position again.
    let target = *core.hls_restart_target.read().await;
    if let Some(t) = target {
        if (t - position).abs() < 10.0 && generated < position + 8.0 {
            return;
        }
        if generated >= position + 8.0 {
            *core.hls_restart_target.write().await = None;
        }
    }

    if position + 8.0 > generated {
        let target_pos = position.max(1.0);
        match tx.seek_to(target_pos).await {
            Ok(true) => {
                *core.hls_restart_target.write().await = Some(target_pos);
                tracing::info!("cast: hls window advanced to {target_pos:.0}s");
            }
            Ok(false) => {}
            Err(e) => tracing::warn!("cast: hls window advance failed: {e}"),
        }
    }
}

async fn disconnect_session(core: &CastCore) {
    {
        let mut guard = core.session.write().await;
        if let Some(session) = guard.take() {
            let _ = session.stop().await;
        }
    }
    cleanup_failed_start(core).await;

    // Push a terminal idle snapshot so the UI resets.
    let json = serde_json::to_string(&CastStatusSnapshot::idle()).unwrap_or_default();
    let _ = core.status_tx.send(json);
}

// ---------------------------------------------------------------------------
// Remote-control commands
// ---------------------------------------------------------------------------

/// Clone the active session handle if any (drops the read guard immediately).
async fn active_session() -> Option<Arc<CastSession>> {
    cast_core().session.read().await.as_ref().map(|a| a.clone())
}

pub async fn cast_play() -> Result<(), String> {
    let session = active_session().await.ok_or("no active cast session")?;
    session.play().await
}

pub async fn cast_pause() -> Result<(), String> {
    let session = active_session().await.ok_or("no active cast session")?;
    session.pause().await
}

pub async fn cast_seek(position_ms: i64) -> Result<(), String> {
    let core = cast_core();
    // For an HLS session, a forward seek beyond the generated window must
    // restart the transcode at the target first; otherwise the receiver
    // stalls at the last generated segment (it cannot play past the window
    // and therefore cannot report the requested position back).
    let pos_secs = position_ms.max(0) as f64 / 1000.0;
    {
        let mut guard = core.transcoder.lock().await;
        if let Some(tx) = guard.as_mut() {
            let generated = HlsTranscoder::generated_seconds(&tx.dir).await;
            if pos_secs > generated + 8.0 {
                match tx.seek_to(pos_secs).await {
                    Ok(true) => {
                        *core.hls_restart_target.write().await = Some(pos_secs);
                        tracing::info!("cast: hls seek restarted transcode at {pos_secs:.0}s");
                    }
                    Ok(false) => {}
                    Err(e) => tracing::warn!("cast: hls seek transcode restart failed: {e}"),
                }
            }
        }
    }
    let session = active_session().await.ok_or("no active cast session")?;
    session.seek(position_ms).await
}

pub async fn cast_set_volume(level: f64) -> Result<(), String> {
    let session = active_session().await.ok_or("no active cast session")?;
    session.set_receiver_volume(level.clamp(0.0, 1.0)).await
}

/// Current status snapshot serialized as JSON, for one-shot polling (page
/// load / widget init) when the status stream missed earlier events.
pub async fn cast_status_poll() -> String {
    let snapshot = match active_session().await {
        Some(session) => session.status_snapshot().await,
        None => CastStatusSnapshot::idle(),
    };
    serde_json::to_string(&snapshot).unwrap_or_default()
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

// ---------------------------------------------------------------------------
// Load request construction
// ---------------------------------------------------------------------------

use cast_sender::namespace::media::{
    CaptionMimeType, GenericMediaMetadata, LoadRequestData, MediaInformation, MediaMetadata,
    MetadataType, StreamType, TextTrackType, Track, TrackType,
};

/// Build a Cast `LOAD` request that auto-activates the WebVTT lyrics track.
///
/// `autoplay` preserves the local play/pause state on the TV (a paused song
/// must not force-play when the cast session starts), and `start_position_ms`
/// resumes at the local position instead of 0.
fn build_load_request(
    content_url: &str,
    content_type: &str,
    media: &CastMedia,
    lyrics_url: Option<&str>,
    start_playing: bool,
    start_position_ms: Option<i64>,
) -> LoadRequestData {
    let mut tracks = Vec::new();
    if let Some(lyrics_url) = lyrics_url {
        tracks.push(Track {
            track_id: 1,
            type_: TrackType::Text,
            track_content_id: Some(lyrics_url.to_string()),
            track_content_type: Some(CaptionMimeType::Vtt),
            subtype: Some(TextTrackType::Subtitles),
            name: Some("Lyrics".to_string()),
            language: Some("und".to_string()),
            ..Default::default()
        });
    }

    let info = MediaInformation {
        content_id: content_url.to_string(),
        content_type: content_type.to_string(),
        duration: media.duration_ms.map(|ms| ms as f64 / 1000.0),
        metadata: Some(MediaMetadata {
            metadata_type: MetadataType::Generic(GenericMediaMetadata {
                title: if media.title.is_empty() {
                    None
                } else {
                    Some(media.title.clone())
                },
                ..Default::default()
            }),
            ..Default::default()
        }),
        stream_type: StreamType::Buffered,
        tracks: if tracks.is_empty() {
            None
        } else {
            Some(tracks)
        },
        ..Default::default()
    };

    LoadRequestData {
        autoplay: Some(start_playing),
        current_time: start_position_ms.map(|ms| ms.max(0) as f64 / 1000.0),
        active_track_ids: info.tracks.as_ref().map(|t| vec![t[0].track_id]),
        media: info,
        ..Default::default()
    }
}

/// Choose the Cast `contentType` for a media source.
fn content_type_for(media: &CastMedia) -> &'static str {
    if media.kind == "url" {
        return "video/mp4";
    }
    beadline_sharing::source_proxy::SourceProxy::content_type_for_file(&media.path_or_url)
}
