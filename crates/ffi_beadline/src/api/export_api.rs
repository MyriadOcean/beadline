//! FRB surface for video export.
//!
//! One job at a time, same shape as `capture_api`: a producer thread, atomic
//! progress, an atomic cancel. The app polls [`export_progress`] — the export
//! can take minutes, so a poll keeps the UI independent of how the work is
//! scheduled.

use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};

use beadline_picture::export::{ExportRequest, Exporter};

use beadline_cast::state::LyricStyle;

use crate::api::cast_api::style_config;

/// What to export. `height == 0` keeps the source height; `duration_ms == 0`
/// runs to the end of the source.
pub struct ExportVideoRequest {
    pub source: String,
    pub lyrics_blrc: String,
    pub font_data: Vec<u8>,
    pub style: LyricStyle,
    pub enable_progress: bool,
    pub video_offset_ms: i64,
    pub accompaniment: Option<String>,
    /// The accompaniment's own alignment (`song = file + offset`), ms.
    pub audio_offset_ms: i64,
    /// The lyric source's own alignment (positive = lyrics delayed), ms.
    pub lyric_offset_ms: i64,
    /// Encoder choice: 0 = auto, 1 = software, 2 = hardware or fail.
    pub hw_encode: u8,
    pub out_path: String,
    pub height: u32,
    pub bitrate_bps: u32,
    pub start_ms: i64,
    pub duration_ms: i64,
}

pub struct ExportInfo {
    pub frames_total: u64,
    pub out_path: String,
}

pub struct ExportProgress {
    pub running: bool,
    pub frames_done: u64,
    pub frames_total: u64,
    pub error: Option<String>,
    pub out_path: String,
}

struct Job {
    progress: Arc<AtomicU64>,
    total: u64,
    done: Arc<AtomicBool>,
    error: Arc<Mutex<Option<String>>>,
    cancel: Arc<AtomicBool>,
    out_path: String,
}

fn slot() -> &'static Mutex<Option<Job>> {
    static JOB: OnceLock<Mutex<Option<Job>>> = OnceLock::new();
    JOB.get_or_init(|| Mutex::new(None))
}

/// Start an export. Returns once the pipeline is open (so a bad source or an
/// unsupported codec is reported here), then produces the file on a thread.
pub fn export_start(request: ExportVideoRequest) -> Result<ExportInfo, String> {
    let mut slot = slot()
        .lock()
        .map_err(|_| "export slot poisoned".to_string())?;
    if let Some(job) = slot.as_ref() {
        if !job.done.load(Ordering::Relaxed) {
            return Err("an export is already running".to_string());
        }
    }
    let doc = beadline_lyrics::parse_lyrics(&request.lyrics_blrc)
        .map_err(|e| format!("lyric layer: {e}"))?;
    if doc.lines.is_empty() {
        return Err("this song has no lyrics to burn in".to_string());
    }
    let out_path = PathBuf::from(&request.out_path);
    let exporter = Exporter::open(ExportRequest {
        source: request.source,
        doc,
        font_data: request.font_data,
        style: style_config(&request.style),
        enable_progress: request.enable_progress,
        video_offset_ms: request.video_offset_ms,
        accompaniment: request.accompaniment,
        audio_offset_ms: request.audio_offset_ms,
        lyric_offset_ms: request.lyric_offset_ms,
        hw_encode: request.hw_encode,
        out_path: out_path.clone(),
        height: (request.height > 0).then_some(request.height),
        bitrate_bps: request.bitrate_bps.max(1),
        start_ms: request.start_ms.max(0),
        duration_ms: (request.duration_ms > 0).then_some(request.duration_ms),
    })
    .map_err(|e| format!("{e:#}"))?;

    let total = exporter.total_frames();
    let progress = Arc::new(AtomicU64::new(0));
    let done = Arc::new(AtomicBool::new(false));
    let cancel = Arc::new(AtomicBool::new(false));
    let error: Arc<Mutex<Option<String>>> = Arc::new(Mutex::new(None));

    let progress_thread = Arc::clone(&progress);
    let done_thread = Arc::clone(&done);
    let cancel_thread = Arc::clone(&cancel);
    let error_thread = Arc::clone(&error);
    let path_for_log = out_path.display().to_string();
    std::thread::Builder::new()
        .name("beadline-export".into())
        .spawn(move || {
            let outcome = exporter.run(&progress_thread, &cancel_thread);
            match outcome {
                Ok(stats) if stats.cancelled => {
                    tracing::info!("export: cancelled after {} frames", stats.frames);
                    // A cancelled export is not a file the caller wants.
                    let _ = std::fs::remove_file(&path_for_log);
                }
                Ok(stats) => {
                    tracing::info!("export: wrote {} frames to {path_for_log}", stats.frames);
                }
                Err(e) => {
                    tracing::error!("export failed: {e:#}");
                    let _ = std::fs::remove_file(&path_for_log);
                    if let Ok(mut slot) = error_thread.lock() {
                        *slot = Some(format!("{e:#}"));
                    }
                }
            }
            done_thread.store(true, Ordering::Relaxed);
        })
        .map_err(|e| format!("spawn export thread: {e}"))?;

    *slot = Some(Job {
        progress,
        total,
        done,
        error,
        cancel,
        out_path: out_path.display().to_string(),
    });
    Ok(ExportInfo {
        frames_total: total,
        out_path: out_path.display().to_string(),
    })
}

/// Current progress. `running` is false once the job has finished or failed;
/// read `error` to tell those apart from success.
pub fn export_progress() -> ExportProgress {
    let Ok(slot) = slot().lock() else {
        return ExportProgress {
            running: false,
            frames_done: 0,
            frames_total: 0,
            error: Some("export slot poisoned".to_string()),
            out_path: String::new(),
        };
    };
    match slot.as_ref() {
        None => ExportProgress {
            running: false,
            frames_done: 0,
            frames_total: 0,
            error: None,
            out_path: String::new(),
        },
        Some(job) => ExportProgress {
            running: !job.done.load(Ordering::Relaxed),
            frames_done: job.progress.load(Ordering::Relaxed),
            frames_total: job.total,
            error: job.error.lock().ok().and_then(|e| e.clone()),
            out_path: job.out_path.clone(),
        },
    }
}

/// Ask the running export to stop. The thread notices between frames.
pub fn export_cancel() {
    if let Ok(slot) = slot().lock() {
        if let Some(job) = slot.as_ref() {
            job.cancel.store(true, Ordering::Relaxed);
        }
    }
}

/// Whether a job is still producing.
pub fn export_is_active() -> bool {
    slot()
        .lock()
        .ok()
        .and_then(|slot| slot.as_ref().map(|j| !j.done.load(Ordering::Relaxed)))
        .unwrap_or(false)
}
