//! On-disk metadata for cache entries.

use serde::{Deserialize, Serialize};

use crate::key::CodecTag;

/// One cached rendition (whole video) or prefix (HLS warm buffer).
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CacheEntry {
    pub key_id: String,
    pub title: String,
    pub song_id: String,
    pub source_path: String,
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub bitrate_bps: u32,
    pub codec: CodecTag,
    pub duration_ms: i64,
    pub has_lyrics: bool,
    pub style_summary: String,
    pub created_ms: i64,
    pub last_access_ms: i64,
    pub size_bytes: u64,
    /// `true` for an HLS look-ahead prefix; `false` for a whole-video MP4.
    pub prefix: bool,
    /// `true` when the file is a partial prefix rather than a whole song.
    pub partial: bool,
    /// Whole-video file name (`1080p.mp4`); empty for prefixes.
    pub file_name: String,
}

/// Aggregate usage shown by the settings/management UI.
#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
pub struct CacheStats {
    pub total_bytes: u64,
    pub file_count: u64,
    pub max_bytes: u64,
}

pub(crate) fn now_ms() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}
