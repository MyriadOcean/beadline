//! FRB surface for video export.
//!
//! One job at a time, same shape as `capture_api`: a producer thread, atomic
//! progress, an atomic cancel. The app polls [`export_progress`] — the export
//! can take minutes, so a poll keeps the UI independent of how the work is
//! scheduled.
//!
//! This is also the producer for the rendered-video cache: `cache = true`
//! copies a finished render into the store (with a faststart rewrite), and
//! `prefer_cache = true` returns an existing exact-height rendition without
//! rendering at all.

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};

use beadline_cache::{CacheEntry, CodecTag};
use beadline_picture::export::{ExportRequest, Exporter};
use beadline_picture::pipeline::probe_source;
use beadline_picture::scale::fit_height;

use beadline_cast::state::LyricStyle;

use crate::api::cache_api;
use crate::api::cache_key;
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
    /// Store the finished file in the rendered-video cache.
    pub cache: bool,
    /// If an exact-height rendition is already cached, return it without
    /// rendering. (Never a taller or shorter one: the caller asked for this
    /// height.)
    pub prefer_cache: bool,
    pub cache_title: String,
    pub cache_song_id: String,
    /// Cache rendition height cap; 0 = the request height / source height.
    pub cache_max_height: u32,
    /// 1 = AVC, 2 = AV1. AV1 encoding is not implemented yet and is refused.
    pub cache_codec: u8,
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
    /// Freezes the producer between frames. Used by the cooperative look-ahead
    /// scheduler so a background render cannot starve the live cast.
    pause: Arc<AtomicBool>,
    /// Shared because a cached render ends at the store path, not the temp
    /// path the producer was opened with.
    out_path: Arc<Mutex<String>>,
}

impl Job {
    fn completed(out_path: String) -> Self {
        Self {
            progress: Arc::new(AtomicU64::new(0)),
            total: 0,
            done: Arc::new(AtomicBool::new(true)),
            error: Arc::new(Mutex::new(None)),
            cancel: Arc::new(AtomicBool::new(false)),
            pause: Arc::new(AtomicBool::new(false)),
            out_path: Arc::new(Mutex::new(out_path)),
        }
    }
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

    // AV1 output is a seam only: the UI disables it and a direct API call is
    // refused here rather than silently producing H.264 under an AV1 label.
    if request.cache_codec == CodecTag::Av1 as u8 {
        return Err("AV1 encoding is not available yet".to_string());
    }

    // A preview or a seek clip is never a cache source or a cache hit: the
    // cache holds whole songs only.
    let full_song = request.duration_ms <= 0 && request.start_ms <= 0;
    let cache = request.cache && full_song;
    let prefer_cache = request.prefer_cache && full_song;

    let key = cache_key::content_key_for_export(&request);

    // Probe once: the cache height and the software-4K guard both need the
    // source's real dimensions.
    let probe = probe_source(&request.source).ok();
    let cache_height = probe.map(|probe| {
        let requested = (request.height > 0).then_some(request.height);
        let (_, mut height) = fit_height(probe.width, probe.height, requested);
        if request.cache_max_height > 0 {
            height = height.min(request.cache_max_height & !1).max(2);
        }
        (probe, height)
    });

    // Instant path: an exact-height rendition already exists.
    if prefer_cache {
        if let Some((_, height)) = cache_height {
            if let Some(path) = cache_api::lookup_exact(&key, height) {
                let out = path.display().to_string();
                tracing::info!("export: serving cached rendition {out}");
                *slot = Some(Job::completed(out.clone()));
                return Ok(ExportInfo {
                    frames_total: 0,
                    out_path: out,
                });
            }
        }
    }

    let doc = beadline_lyrics::parse_lyrics(&request.lyrics_blrc)
        .map_err(|e| format!("lyric layer: {e}"))?;
    if doc.lines.is_empty() {
        return Err("this song has no lyrics to burn in".to_string());
    }

    // When caching, render at the resolved cache height (capped); otherwise
    // preserve the caller's requested height.
    let export_height = match (cache, probe, cache_height) {
        (true, Some(probe), Some((_, height))) if height < probe.height => Some(height),
        _ => (request.height > 0).then_some(request.height),
    };

    // Software 4K encode is an effectively endless render on a phone, and
    // openh264 at that size is not a supported path. Refuse it before opening
    // the encoder; for `auto` above 1080p, demand hardware rather than silently
    // falling back to software.
    let out_height = match (probe, export_height) {
        (Some(probe), Some(height)) => fit_height(probe.width, probe.height, Some(height)).1,
        (Some(probe), None) => fit_height(probe.width, probe.height, None).1,
        _ => 0,
    };
    if out_height > 1080 && request.hw_encode == 1 {
        return Err(
            "4K software export is not supported on a phone; choose 1080p or \
             hardware encoding."
                .to_string(),
        );
    }
    let effective_hw_encode =
        if out_height > 1080 && request.hw_encode == 0 { 2 } else { request.hw_encode };

    let out_path = PathBuf::from(&request.out_path);
    let exporter = Exporter::open(ExportRequest {
        source: request.source.clone(),
        doc,
        font_data: request.font_data.clone(),
        style: style_config(&request.style),
        enable_progress: request.enable_progress,
        video_offset_ms: request.video_offset_ms,
        accompaniment: request.accompaniment.clone(),
        audio_offset_ms: request.audio_offset_ms,
        lyric_offset_ms: request.lyric_offset_ms,
        hw_encode: effective_hw_encode,
        out_path: out_path.clone(),
        height: export_height,
        bitrate_bps: request.bitrate_bps.max(1),
        start_ms: request.start_ms.max(0),
        duration_ms: (request.duration_ms > 0).then_some(request.duration_ms),
    })
    .map_err(|e| format!("{e:#}"))?;

    let total = exporter.total_frames();
    let (decode_backend, encode_backend) = exporter.backends();
    let (source_w, source_h) = exporter.source_size();
    let (out_w, out_h) = exporter.output_size();
    tracing::info!(
        "export: {source_w}x{source_h} -> {out_w}x{out_h} (decode={decode_backend}, encode={encode_backend})"
    );
    // A software 4K transcode is not a crash, but on a phone it is an
    // effectively endless render that starves the UI. Refuse it up front with
    // a message the export page can show, instead of freezing the app.
    let software_decode = decode_backend.starts_with("software");
    let software_encode = encode_backend.starts_with("software");
    if (source_h > 1080 && software_decode) || (out_h > 1080 && software_encode) {
        let _ = std::fs::remove_file(&out_path);
        return Err(format!(
            "4K export needs hardware decode and encode; this device fell back to \
             {decode_backend} decode / {encode_backend} encode. Choose 1080p or lower."
        ));
    }

    let cache_entry = if cache && cache_api::enabled() {
        cache_height.map(|(probe, height)| {
            let (width, _) = fit_height(probe.width, probe.height, Some(height));
            let duration_ms = if probe.fps > 0 {
                (total.saturating_mul(1000) / u64::from(probe.fps)) as i64
            } else {
                0
            };
            CacheEntry {
                key_id: String::new(),
                title: request.cache_title.clone(),
                song_id: request.cache_song_id.clone(),
                source_path: request.source.clone(),
                width,
                height,
                fps: probe.fps,
                bitrate_bps: request.bitrate_bps,
                codec: CodecTag::Avc,
                duration_ms,
                has_lyrics: true,
                style_summary: format!(
                    "{}{}",
                    request.style.lyrics_mode,
                    if request.enable_progress {
                        ";progress"
                    } else {
                        ""
                    }
                ),
                created_ms: 0,
                last_access_ms: 0,
                size_bytes: 0,
                prefix: false,
                partial: false,
                file_name: String::new(),
            }
        })
    } else {
        None
    };

    let progress = Arc::new(AtomicU64::new(0));
    let done = Arc::new(AtomicBool::new(false));
    let cancel = Arc::new(AtomicBool::new(false));
    let pause = Arc::new(AtomicBool::new(false));
    let error: Arc<Mutex<Option<String>>> = Arc::new(Mutex::new(None));
    let out_path_shared = Arc::new(Mutex::new(out_path.display().to_string()));

    let progress_thread = Arc::clone(&progress);
    let done_thread = Arc::clone(&done);
    let cancel_thread = Arc::clone(&cancel);
    let pause_thread = Arc::clone(&pause);
    let error_thread = Arc::clone(&error);
    let out_path_thread = Arc::clone(&out_path_shared);
    let path_for_log = out_path.display().to_string();
    let key_for_thread = cache_entry.as_ref().map(|_| key.clone());
    let entry_for_thread = cache_entry.clone();
    std::thread::Builder::new()
        .name("beadline-export".into())
        .spawn(move || {
            let outcome = exporter.run_with_pause(&progress_thread, &cancel_thread, &pause_thread);
            match outcome {
                Ok(stats) if stats.cancelled => {
                    tracing::info!("export: cancelled after {} frames", stats.frames);
                    // A cancelled export is not a file the caller wants.
                    let _ = std::fs::remove_file(&path_for_log);
                }
                Ok(stats) => {
                    tracing::info!("export: wrote {} frames to {path_for_log}", stats.frames);
                    if let (Some(key), Some(entry)) = (key_for_thread, entry_for_thread) {
                        match cache_api::import_file(Path::new(&path_for_log), &key, entry) {
                            Ok(final_path) => {
                                if let Ok(mut path) = out_path_thread.lock() {
                                    *path = final_path.display().to_string();
                                }
                                // The temp render has been copied into the
                                // store; do not leave a second copy in temp.
                                if Path::new(&path_for_log).starts_with(std::env::temp_dir()) {
                                    let _ = std::fs::remove_file(&path_for_log);
                                }
                            }
                            Err(e) => {
                                tracing::warn!(
                                    "export: cache import failed ({e}); keeping {path_for_log}"
                                );
                            }
                        }
                    }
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
        pause,
        out_path: out_path_shared,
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
            out_path: job
                .out_path
                .lock()
                .map(|path| path.clone())
                .unwrap_or_default(),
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

/// Freeze or resume the running export between frames.
///
/// The look-ahead scheduler pauses a background render whenever the live cast
/// needs the CPU; pausing is a no-op when nothing is running.
pub fn export_set_paused(paused: bool) {
    if let Ok(slot) = slot().lock() {
        if let Some(job) = slot.as_ref() {
            job.pause.store(paused, Ordering::Relaxed);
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
