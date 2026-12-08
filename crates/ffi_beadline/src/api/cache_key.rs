//! Cache-key construction shared by the cast and export paths.
//!
//! Both paths must derive the *same* key for the same pixels. Keeping the
//! hashing here (rather than duplicating it) is what makes a video exported in
//! the export page reusable by a later cast, and vice versa.

use beadline_cache::hash::stable_hash;
use beadline_cache::{
    AudioIdentity, CACHE_SCHEMA_VERSION, CodecTag, ContentKey, SourceFingerprint,
};

use crate::api::cast_api::{CastMedia, LyricStyle};
use crate::api::export_api::ExportVideoRequest;

pub(crate) fn source_fingerprint(path: &str) -> SourceFingerprint {
    SourceFingerprint::of(path)
}

/// Hash every lyric-layer knob that changes the burned-in pixels.
///
/// `enable_progress` is passed separately because the two call sites carry it
/// in different places (`LyricStyle` on cast media, the request field on
/// export). Hashing the effective value keeps the keys aligned.
pub(crate) fn style_hash(style: &LyricStyle, enable_progress: bool) -> u64 {
    let mut buf = Vec::new();
    push_str(&mut buf, &style.lyrics_mode);
    buf.push(u8::from(enable_progress));
    push_i64(&mut buf, style.fade_delay_s);
    push_i64(&mut buf, style.preview_threshold_s);
    push_i64(&mut buf, style.countdown_threshold_s);
    push_i64(&mut buf, style.countdown_display_s);
    buf.extend_from_slice(&style.countdown_dot_size.to_bits().to_le_bytes());
    stable_hash(&buf)
}

pub(crate) fn content_key_for_cast(media: &CastMedia) -> Option<ContentKey> {
    if media.kind != "local" {
        return None;
    }
    let style = media.style.clone().unwrap_or_default();
    Some(ContentKey {
        source: source_fingerprint(&media.path_or_url),
        lyrics_hash: stable_hash(media.lyrics_blrc.as_deref().unwrap_or("").as_bytes()),
        font_hash: stable_hash(&media.font_data),
        style_hash: style_hash(&style, style.enable_progress),
        video_offset_ms: media.video_offset_ms,
        audio_offset_ms: media.audio_offset_ms,
        lyric_offset_ms: media.lyric_offset_ms,
        accompaniment: AudioIdentity::classify(media.audio_path_or_url.as_deref()),
        codec: CodecTag::Avc,
        schema: CACHE_SCHEMA_VERSION,
    })
}

pub(crate) fn content_key_for_export(request: &ExportVideoRequest) -> ContentKey {
    ContentKey {
        source: source_fingerprint(&request.source),
        lyrics_hash: stable_hash(request.lyrics_blrc.as_bytes()),
        font_hash: stable_hash(&request.font_data),
        style_hash: style_hash(&request.style, request.enable_progress),
        video_offset_ms: request.video_offset_ms,
        audio_offset_ms: request.audio_offset_ms,
        lyric_offset_ms: request.lyric_offset_ms,
        accompaniment: AudioIdentity::classify(request.accompaniment.as_deref()),
        codec: CodecTag::from_code(request.cache_codec).unwrap_or(CodecTag::Avc),
        schema: CACHE_SCHEMA_VERSION,
    }
}

fn push_str(buf: &mut Vec<u8>, value: &str) {
    buf.extend_from_slice(&(value.len() as u64).to_le_bytes());
    buf.extend_from_slice(value.as_bytes());
}

fn push_i64(buf: &mut Vec<u8>, value: i64) {
    buf.extend_from_slice(&value.to_le_bytes());
}
