//! FRB surface for the rendered-video cache.
//!
//! Configuration is pushed from Dart whenever settings change (and once at
//! startup with the real directory). Timings and lookups live in
//! [`beadline_cache`]; this module only mirrors the store for the UI and holds
//! the process-wide configuration the cast/export paths read.

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock, RwLock};

use beadline_cast::state::CastMedia;
use beadline_picture::encode::{HwOptions, HwPreference};
use beadline_picture::pipeline::{
    LiveStyle, Options, PicturePipeline, SharedLive, LEAD_SECONDS, STYLE_REWIND_MARGIN_SECONDS,
};

use beadline_cache::{
    CacheEntry as StoreEntry, CacheSelection, CacheStore, CodecTag, ContentKey, PrefixHit,
};

use crate::api::cast_api::style_config;

#[derive(Debug, Clone)]
struct Runtime {
    store: Option<CacheStore>,
    codec: CodecTag,
    enabled: bool,
    max_bytes: u64,
    dir: Option<PathBuf>,
}

fn runtime() -> &'static RwLock<Runtime> {
    static RUNTIME: OnceLock<RwLock<Runtime>> = OnceLock::new();
    RUNTIME.get_or_init(|| {
        RwLock::new(Runtime {
            store: None,
            codec: CodecTag::Avc,
            enabled: false,
            max_bytes: 0,
            dir: None,
        })
    })
}

/// Mirrored by FRB for the management UI.
pub struct CacheStatsInfo {
    pub total_bytes: u64,
    pub file_count: u64,
    pub max_bytes: u64,
}

/// Mirrored by FRB for the management UI.
pub struct CacheEntryInfo {
    pub key_id: String,
    pub title: String,
    pub song_id: String,
    pub source_path: String,
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub bitrate_bps: u32,
    pub codec: String,
    pub duration_ms: i64,
    pub has_lyrics: bool,
    pub style_summary: String,
    pub created_ms: i64,
    pub last_access_ms: i64,
    pub size_bytes: u64,
    pub prefix: bool,
    pub partial: bool,
}

impl From<StoreEntry> for CacheEntryInfo {
    fn from(entry: StoreEntry) -> Self {
        Self {
            key_id: entry.key_id,
            title: entry.title,
            song_id: entry.song_id,
            source_path: entry.source_path,
            width: entry.width,
            height: entry.height,
            fps: entry.fps,
            bitrate_bps: entry.bitrate_bps,
            codec: entry.codec.label().to_string(),
            duration_ms: entry.duration_ms,
            has_lyrics: entry.has_lyrics,
            style_summary: entry.style_summary,
            created_ms: entry.created_ms,
            last_access_ms: entry.last_access_ms,
            size_bytes: entry.size_bytes,
            prefix: entry.prefix,
            partial: entry.partial,
        }
    }
}

/// Configure the cache.
///
/// `dir == None` keeps the previously configured directory and only updates
/// the limits (which is what a settings change sends). `codec` is 1 = AVC,
/// 2 = AV1. AV1 is accepted as a preference but producers reject it for now.
pub fn cache_set_config(
    dir: Option<String>,
    enabled: bool,
    max_bytes: u64,
    codec: u8,
) -> Result<(), String> {
    let codec = CodecTag::from_code(codec).unwrap_or(CodecTag::Avc);
    let mut runtime = runtime()
        .write()
        .map_err(|_| "video cache runtime poisoned".to_string())?;
    if let Some(dir) = dir {
        runtime.dir = Some(PathBuf::from(dir));
    }
    runtime.enabled = enabled;
    runtime.max_bytes = max_bytes;
    runtime.codec = codec;
    runtime.store = match runtime.dir.clone() {
        Some(dir) => Some(
            CacheStore::configure(dir, max_bytes, enabled).map_err(|e| e.to_string())?,
        ),
        None => None,
    };
    Ok(())
}

pub fn cache_stats() -> CacheStatsInfo {
    match store() {
        Some(store) => {
            let stats = store.stats();
            CacheStatsInfo {
                total_bytes: stats.total_bytes,
                file_count: stats.file_count,
                max_bytes: stats.max_bytes,
            }
        }
        None => CacheStatsInfo {
            total_bytes: 0,
            file_count: 0,
            max_bytes: 0,
        },
    }
}

pub fn cache_list() -> Vec<CacheEntryInfo> {
    store()
        .map(|store| store.list().into_iter().map(Into::into).collect())
        .unwrap_or_default()
}

pub fn cache_delete(key_id: String, height: u32) -> Result<(), String> {
    let store = store().ok_or_else(|| "video cache is not configured".to_string())?;
    store
        .delete(&key_id, height)
        .map_err(|e| e.to_string())
}

pub fn cache_clear() -> Result<(), String> {
    let store = store().ok_or_else(|| "video cache is not configured".to_string())?;
    store.clear().map_err(|e| e.to_string())
}

// ---------------------------------------------------------------------------
// Internal API for the cast and export paths
// ---------------------------------------------------------------------------

pub(crate) fn store() -> Option<CacheStore> {
    runtime().read().ok().and_then(|runtime| runtime.store.clone())
}

pub(crate) fn enabled() -> bool {
    runtime()
        .read()
        .map(|runtime| runtime.enabled && runtime.store.is_some())
        .unwrap_or(false)
}

/// Copy a finished render into the store and return its final path.
///
/// The copy is faststart-rewritten before publishing (best effort: a failed
/// rewrite keeps the moov-at-end file, which is still playable but may seek
/// less gracefully). The source file is left untouched — the export flow may
/// still hand it to the user.
pub(crate) fn import_file(
    src: &Path,
    key: &ContentKey,
    entry: StoreEntry,
) -> Result<PathBuf, String> {
    let store = store().ok_or_else(|| "video cache is not configured".to_string())?;
    if !store.enabled() {
        return Err("video cache is disabled".to_string());
    }
    let key_id = key.id();
    let dir = store.dir().join(&key_id);
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    let part = dir.join(format!("{}p.part", entry.height));
    std::fs::copy(src, &part).map_err(|e| format!("copy into cache: {e}"))?;

    if let Err(error) = beadline_mux::mp4_faststart::rewrite(&part) {
        tracing::warn!("video cache: faststart rewrite failed ({error}); keeping moov-at-end");
    }

    let saved = store.put(&part, key, entry).map_err(|e| e.to_string())?;
    Ok(store.dir().join(&saved.key_id).join(&saved.file_name))
}

pub(crate) fn lookup_exact(key: &ContentKey, height: u32) -> Option<PathBuf> {
    store()?
        .lookup_exact(key, height)
        .map(|hit| hit.path)
}

pub(crate) fn lookup_for_cast(
    key: &ContentKey,
    target_height: u32,
) -> CacheSelection {
    match store() {
        Some(store) => store.lookup(key, target_height),
        None => CacheSelection::None,
    }
}

#[allow(dead_code)]
pub(crate) fn lookup_prefix(key: &ContentKey, height: u32) -> Option<PrefixHit> {
    store()?.lookup_prefix(key, height)
}

// ---------------------------------------------------------------------------
// Look-ahead prefix producer
// ---------------------------------------------------------------------------

/// Freezes a background prefix render while the live cast needs the CPU.
static PREFIX_PAUSE: AtomicBool = AtomicBool::new(false);
/// Cancels a prefix render (cast stopped, source/style changed, app leaving).
static PREFIX_CANCEL: AtomicBool = AtomicBool::new(false);

pub fn cache_pre_render_set_paused(paused: bool) {
    PREFIX_PAUSE.store(paused, Ordering::Relaxed);
}

pub fn cache_pre_render_cancel() {
    PREFIX_CANCEL.store(true, Ordering::Relaxed);
}

/// Render the first `seconds` of `media` into the look-ahead prefix store.
///
/// Returns `true` when a new prefix was stored, `false` when there was nothing
/// to do (already cached, no lyrics, disabled). The scheduler calls this from a
/// worker thread; it pauses between frames when [`cache_pre_render_set_paused`]
/// is set, so it cannot starve the live cast.
pub fn cache_render_prefix(
    media: CastMedia,
    height: u32,
    seconds: u32,
) -> Result<bool, String> {
    if !enabled() || media.kind != "local" {
        return Ok(false);
    }
    let Some(key) = crate::api::cache_key::content_key_for_cast(&media) else {
        return Ok(false);
    };
    let store = store().ok_or_else(|| "video cache is not configured".to_string())?;
    if store.lookup_prefix(&key, height).is_some() {
        return Ok(false);
    }
    let doc = beadline_lyrics::parse_lyrics(media.lyrics_blrc.as_deref().unwrap_or(""))
        .map_err(|e| format!("lyric layer: {e}"))?;
    if doc.lines.is_empty() || media.font_data.is_empty() {
        return Ok(false);
    }
    let style = media.style.clone().unwrap_or_default();
    let probe = beadline_picture::pipeline::probe_source(&media.path_or_url)
        .map_err(|e| format!("{e:#}"))?;
    let seconds = seconds.clamp(5, 60);
    let temp = std::env::temp_dir().join(format!(
        "beadline-prefix-{}-{height}-{}",
        key.id(),
        std::process::id()
    ));
    let _ = std::fs::remove_dir_all(&temp);
    std::fs::create_dir_all(&temp).map_err(|e| e.to_string())?;
    PREFIX_CANCEL.store(false, Ordering::Relaxed);
    PREFIX_PAUSE.store(false, Ordering::Relaxed);

    let live: SharedLive = Arc::new(Mutex::new(LiveStyle {
        style: style_config(&style),
        enable_progress: style.enable_progress,
        generation: 0,
        font_data: Arc::new(media.font_data.clone()),
        swap: None,
        swap_id: 0,
        swap_report: None,
    }));
    let options = Options {
        font_data: media.font_data.clone(),
        video_offset_ms: media.video_offset_ms,
        start_at_ms: 0,
        out_dir: temp.clone(),
        segment_target_s: 1.0,
        lead_seconds: LEAD_SECONDS,
        style_rewind_margin_s: STYLE_REWIND_MARGIN_SECONDS,
        hw: HwOptions {
            decode: HwOptions::AUTO.decode,
            encode: HwPreference::from_code(media.hw_encode),
        },
        overlap: true,
        accompaniment: media
            .audio_path_or_url
            .clone()
            .filter(|path| !path.starts_with("http://") && !path.starts_with("https://")),
        audio_offset_ms: media.audio_offset_ms,
        lyric_offset_ms: media.lyric_offset_ms,
        output_height: Some(height),
    };

    let outcome = (|| -> Result<bool, String> {
        let mut pipeline = PicturePipeline::open(&media.path_or_url, doc, options, live)
            .map_err(|e| format!("{e:#}"))?;
        loop {
            if PREFIX_CANCEL.load(Ordering::Relaxed) {
                return Ok(false);
            }
            while PREFIX_PAUSE.load(Ordering::Relaxed) {
                if PREFIX_CANCEL.load(Ordering::Relaxed) {
                    return Ok(false);
                }
                std::thread::sleep(std::time::Duration::from_millis(20));
            }
            if pipeline.produced_seconds() >= f64::from(seconds) {
                break;
            }
            if !pipeline.step().map_err(|e| format!("{e:#}"))? {
                break;
            }
        }
        pipeline.finish().map_err(|e| format!("{e:#}"))?;

        // The prefix ends where its last published segment ends, not at the
        // requested bound: the live continuation must start exactly there.
        let actual_seconds = pipeline.segmenter().total_duration_s();
        let duration_ms = (actual_seconds * 1000.0).round() as i64;

        let (width, _) = beadline_picture::scale::fit_height(
            probe.width,
            probe.height,
            Some(height),
        );
        let entry = StoreEntry {
            key_id: String::new(),
            title: media.title.clone(),
            song_id: media.media_id.clone(),
            source_path: media.path_or_url.clone(),
            width,
            height,
            fps: probe.fps,
            bitrate_bps: canonical_bitrate(height),
            codec: CodecTag::Avc,
            duration_ms,
            has_lyrics: true,
            style_summary: format!(
                "{}{}",
                style.lyrics_mode,
                if style.enable_progress { ";progress" } else { "" }
            ),
            created_ms: 0,
            last_access_ms: 0,
            size_bytes: 0,
            prefix: true,
            partial: true,
            file_name: String::new(),
        };
        store
            .put_prefix(&temp, &key, entry)
            .map_err(|e| e.to_string())?;
        tracing::info!("video cache: rendered {}s look-ahead prefix {height}p", seconds);
        Ok(true)
    })();

    if outcome.is_err() || !matches!(outcome, Ok(true)) {
        let _ = std::fs::remove_dir_all(&temp);
    }
    outcome
}

fn canonical_bitrate(height: u32) -> u32 {
    match height {
        h if h >= 2160 => 28_000_000,
        h if h >= 1440 => 16_000_000,
        h if h >= 1080 => 8_000_000,
        h if h >= 720 => 4_000_000,
        _ => 2_000_000,
    }
}
