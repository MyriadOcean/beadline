//! FRB API: in-app display through a Flutter external texture.
//!
//! The pipeline composes exactly what a cast burns in, hands each picture to
//! a [`DisplayTexture`] (no encoder, no muxer, no audio) and steps on a paced
//! thread. Dart only gets a texture id and a stop handle.

use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;
use std::time::{Duration, Instant};

use beadline_lyrics::model::{LyricsDocument, LyricsMetadata};
use beadline_picture::pipeline::{
    LiveStyle, Options, PicturePipeline, SharedLive, LEAD_SECONDS, STYLE_REWIND_MARGIN_SECONDS,
};

use beadline_picture::frames::{ComposedFrame, FrameSink};

use crate::api::cast_api::{style_config, LyricStyle};
use crate::texture::DisplayTexture;

static DISPLAY_SEQ: AtomicU64 = AtomicU64::new(0);

/// Feeds the texture and records that a picture landed.
///
/// The producer honours a pause only once this is set: a session that starts
/// paused (restored playback) still has to show the still frame at its
/// position, and Flutter cannot upload a buffer that has never been written.
struct FirstFrameSink {
    texture: DisplayTexture,
    produced: Arc<AtomicBool>,
}

impl FrameSink for FirstFrameSink {
    fn frame(&mut self, frame: ComposedFrame<'_>, width: u32, height: u32, pts_us: i64) {
        self.texture.frame(frame, width, height, pts_us);
        self.produced.store(true, Ordering::Relaxed);
    }
}

/// A running display producer. Dropping it stops the thread.
#[flutter_rust_bridge::frb(opaque)]
pub struct DisplaySession {
    texture_id: i64,
    /// Width / height of the pictures this session produces, so the widget
    /// can letterbox instead of stretching them.
    aspect_ratio: f64,
    /// Kept here, on the thread that registered the texture. The sink owns a
    /// clone and dies with the producer thread; the platform texture must
    /// outlive that and be dropped on the run loop's thread (see
    /// [`DisplayTexture::sendable`]).
    texture: Arc<irondash_texture::SendableTexture<irondash_texture::BoxedPixelData>>,
    stop: Arc<AtomicBool>,
    paused: Arc<AtomicBool>,
    thread: Option<JoinHandle<()>>,
}

/// A document with nothing to draw — what a session starts with before the
/// song's lyrics have loaded. The pipeline still composes the video; the
/// lyric layer simply has no rows.
pub(crate) fn empty_document() -> LyricsDocument {
    LyricsDocument {
        metadata: LyricsMetadata {
            title: None,
            artist: None,
            album: None,
            lyricist: None,
            composer: None,
            offset: Default::default(),
            length: None,
            channels: Vec::new(),
        },
        lines: Vec::new(),
        breaks: Vec::new(),
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn display_start(
    engine_handle: i64,
    source: String,
    doc: Option<LyricsDocument>,
    font_data: Vec<u8>,
    style: Option<LyricStyle>,
    lyric_offset_ms: i64,
    video_offset_ms: i64,
    start_ms: i64,
) -> Result<DisplaySession, String> {
    let texture = DisplayTexture::create(engine_handle)?;
    let texture_id = texture.id();
    let texture_handle = texture.sendable();
    let out_dir = std::env::temp_dir().join(format!(
        "beadline-display-{}-{}",
        std::process::id(),
        DISPLAY_SEQ.fetch_add(1, Ordering::Relaxed)
    ));
    let live: SharedLive = Arc::new(Mutex::new(LiveStyle::default()));
    // The screen burns in what a cast would: the same style knobs, mapped by
    // the same function, read when `open` builds the renderer.
    if let Some(style) = style {
        if let Ok(mut shared) = live.lock() {
            shared.enable_progress = style.enable_progress;
            shared.style = style_config(&style);
        }
    }
    let mut pipeline = PicturePipeline::open(
        &source,
        doc.unwrap_or_else(empty_document),
        Options {
            font_data,
            video_offset_ms,
            start_at_ms: start_ms.max(0),
            out_dir,
            segment_target_s: 2.0,
            lead_seconds: LEAD_SECONDS,
            style_rewind_margin_s: STYLE_REWIND_MARGIN_SECONDS,
            hw: Default::default(),
            overlap: true,
            accompaniment: None,
            audio_offset_ms: 0,
            lyric_offset_ms,
            output_height: None,
        },
        live,
    )
    .map_err(|e| e.to_string())?;
    let (width, height) = pipeline.dims();
    let aspect_ratio = width as f64 / height.max(1) as f64;
    pipeline.set_frames_only(true);
    let produced = Arc::new(AtomicBool::new(false));
    pipeline.set_frame_sink(Box::new(FirstFrameSink {
        texture,
        produced: produced.clone(),
    }));

    let stop = Arc::new(AtomicBool::new(false));
    let stop_flag = stop.clone();
    let paused = Arc::new(AtomicBool::new(false));
    let paused_flag = paused.clone();
    let thread = std::thread::Builder::new()
        .name("beadline-display".into())
        .spawn(move || {
            let dt = Duration::from_secs_f64(1.0 / pipeline.frame_rate().max(1) as f64);
            let mut due = Instant::now();
            loop {
                if stop_flag.load(Ordering::Relaxed) {
                    break;
                }
                // A paused picture stops consuming frames: the compositor is
                // the only clock the texture has, so holding it is a real
                // pause rather than a frozen widget. The one exception is a
                // session paused before its first picture — the still it is
                // meant to hold does not exist yet.
                if paused_flag.load(Ordering::Relaxed) && produced.load(Ordering::Relaxed) {
                    std::thread::sleep(Duration::from_millis(8));
                    due = Instant::now();
                    continue;
                }
                match pipeline.step() {
                    Ok(true) => {}
                    Ok(false) => break,
                    Err(e) => {
                        tracing::warn!("display pipeline stopped: {e}");
                        break;
                    }
                }
                due += dt;
                if let Some(wait) = due.checked_duration_since(Instant::now()) {
                    std::thread::sleep(wait);
                } else {
                    // Fell behind: re-anchor instead of sprinting to catch up.
                    due = Instant::now();
                }
            }
        })
        .map_err(|e| e.to_string())?;

    Ok(DisplaySession {
        texture_id,
        aspect_ratio,
        texture: texture_handle,
        stop,
        paused,
        thread: Some(thread),
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn display_texture_id(session: &DisplaySession) -> i64 {
    session.texture_id
}

/// Width / height of this session's pictures.
#[flutter_rust_bridge::frb(sync)]
pub fn display_aspect_ratio(session: &DisplaySession) -> f64 {
    session.aspect_ratio
}

/// Hold or release the producer. Pausing keeps the last composed picture on
/// screen and stops frame consumption, so audio and picture stay together.
#[flutter_rust_bridge::frb(sync)]
pub fn display_set_paused(session: &DisplaySession, paused: bool) {
    session.paused.store(paused, Ordering::Relaxed);
}

#[flutter_rust_bridge::frb(sync)]
pub fn display_stop(mut session: DisplaySession) {
    session.stop_inner();
}

impl DisplaySession {
    fn stop_inner(&mut self) {
        self.stop.store(true, Ordering::Relaxed);
        if let Some(thread) = self.thread.take() {
            let _ = thread.join();
        }
    }
}

impl Drop for DisplaySession {
    fn drop(&mut self) {
        self.stop_inner();
    }
}
