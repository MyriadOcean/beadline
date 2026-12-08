//! Content identity for a rendered rendition.

use std::path::Path;
use std::time::UNIX_EPOCH;

use serde::{Deserialize, Serialize};

use crate::hash::stable_hash;

/// The output codec of a rendition. H.264 is the only one produced today; AV1
/// is a seam so the store, metadata and UI can carry the choice without a
/// second cache format.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[repr(u8)]
pub enum CodecTag {
    Avc = 1,
    Av1 = 2,
}

impl CodecTag {
    pub fn from_code(code: u8) -> Option<Self> {
        match code {
            1 => Some(Self::Avc),
            2 => Some(Self::Av1),
            _ => None,
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Avc => "avc",
            Self::Av1 => "av1",
        }
    }
}

/// Enough of a file's identity to notice it was replaced or edited without
/// hashing the whole (possibly gigabyte-sized) source.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SourceFingerprint {
    pub path: String,
    pub size: u64,
    /// Modification time since the Unix epoch, milliseconds. Negative before
    /// 1970 (never for real media, but the type stays honest).
    pub mtime_ms: i64,
}

impl SourceFingerprint {
    pub fn of(path: impl AsRef<Path>) -> Self {
        let path = path.as_ref();
        let (size, mtime_ms) = match std::fs::metadata(path) {
            Ok(meta) => {
                let mtime_ms = meta
                    .modified()
                    .ok()
                    .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
                    .map(|d| d.as_millis() as i64)
                    .unwrap_or(0);
                (meta.len(), mtime_ms)
            }
            // A missing file still yields a stable key (path only); callers
            // validate existence before rendering.
            Err(_) => (0, 0),
        };
        Self {
            path: path.to_string_lossy().into_owned(),
            size,
            mtime_ms,
        }
    }
}

/// Which audio a rendition carries.
///
/// Three-way rather than `Option`, because "the video's own track" and "an
/// audio source this pipeline cannot reproduce" are different requests that
/// must never share a cache key.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum AudioIdentity {
    /// The video file's own audio track.
    VideoTrack,
    /// A local file muxed in place of the video's track.
    Local(SourceFingerprint),
    /// A URL the app plays but the pipeline cannot demux. Recorded so it
    /// cannot collide with [`AudioIdentity::VideoTrack`].
    Remote(String),
}

impl AudioIdentity {
    /// Classify an accompaniment path.
    pub fn classify(path: Option<&str>) -> Self {
        match path {
            None | Some("") => AudioIdentity::VideoTrack,
            Some(url) if url.starts_with("http://") || url.starts_with("https://") => {
                AudioIdentity::Remote(url.to_string())
            }
            Some(local) => AudioIdentity::Local(SourceFingerprint::of(local)),
        }
    }
}

/// Everything that changes the rendered pixels/audio except the output height.
///
/// `style_hash` and the lyric/font hashes are computed by the caller, which is
/// where the concrete style struct lives (the FFI layer).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ContentKey {
    pub source: SourceFingerprint,
    pub lyrics_hash: u64,
    pub font_hash: u64,
    pub style_hash: u64,
    pub video_offset_ms: i64,
    pub audio_offset_ms: i64,
    pub lyric_offset_ms: i64,
    pub accompaniment: AudioIdentity,
    pub codec: CodecTag,
    pub schema: u32,
}

impl ContentKey {
    /// Stable, filesystem-safe id (16 lowercase hex digits).
    ///
    /// Every field is length-prefixed and little-endian so two different keys
    /// cannot produce the same byte stream by concatenation.
    pub fn id(&self) -> String {
        let mut buf = Vec::new();
        push_str(&mut buf, &self.source.path);
        push_u64(&mut buf, self.source.size);
        push_i64(&mut buf, self.source.mtime_ms);
        push_u64(&mut buf, self.lyrics_hash);
        push_u64(&mut buf, self.font_hash);
        push_u64(&mut buf, self.style_hash);
        push_i64(&mut buf, self.video_offset_ms);
        push_i64(&mut buf, self.audio_offset_ms);
        push_i64(&mut buf, self.lyric_offset_ms);
        match &self.accompaniment {
            AudioIdentity::VideoTrack => buf.push(0),
            AudioIdentity::Local(a) => {
                buf.push(1);
                push_str(&mut buf, &a.path);
                push_u64(&mut buf, a.size);
                push_i64(&mut buf, a.mtime_ms);
            }
            // A remote URL is not a rendition input, but it must still be
            // distinguishable from "no accompaniment": collapsing the two let
            // a rendition rendered with the video's own track be served to a
            // song unit that selected a remote accompaniment.
            AudioIdentity::Remote(url) => {
                buf.push(2);
                push_str(&mut buf, url);
            }
        }
        buf.push(self.codec as u8);
        push_u64(&mut buf, u64::from(self.schema));
        format!("{:016x}", stable_hash(&buf))
    }
}

fn push_str(buf: &mut Vec<u8>, value: &str) {
    push_u64(buf, value.len() as u64);
    buf.extend_from_slice(value.as_bytes());
}

fn push_u64(buf: &mut Vec<u8>, value: u64) {
    buf.extend_from_slice(&value.to_le_bytes());
}

fn push_i64(buf: &mut Vec<u8>, value: i64) {
    buf.extend_from_slice(&value.to_le_bytes());
}

#[cfg(test)]
mod tests {
    use super::*;

    fn key() -> ContentKey {
        ContentKey {
            source: SourceFingerprint {
                path: "/music/a.mp4".into(),
                size: 10,
                mtime_ms: 20,
            },
            lyrics_hash: 1,
            font_hash: 2,
            style_hash: 3,
            video_offset_ms: 4,
            audio_offset_ms: 5,
            lyric_offset_ms: 6,
            accompaniment: AudioIdentity::VideoTrack,
            codec: CodecTag::Avc,
            schema: crate::CACHE_SCHEMA_VERSION,
        }
    }

    #[test]
    fn id_is_stable_and_field_sensitive() {
        let a = key();
        assert_eq!(a.id(), a.id());
        assert_eq!(a.id().len(), 16);

        let mut b = key();
        b.style_hash += 1;
        assert_ne!(a.id(), b.id());

        let mut c = key();
        c.accompaniment = AudioIdentity::Local(SourceFingerprint {
            path: "/music/b.aac".into(),
            size: 1,
            mtime_ms: 2,
        });
        assert_ne!(a.id(), c.id());

        let mut d = key();
        d.codec = CodecTag::Av1;
        assert_ne!(a.id(), d.id());
    }

    #[test]
    fn codec_round_trips() {
        assert_eq!(CodecTag::from_code(1), Some(CodecTag::Avc));
        assert_eq!(CodecTag::from_code(2), Some(CodecTag::Av1));
        assert_eq!(CodecTag::from_code(0), None);
    }
    #[test]
    fn a_remote_accompaniment_never_shares_a_key_with_no_accompaniment() {
        // Regression: both used to collapse to `None` in the key, so a
        // rendition rendered with the video's own track could be served to a
        // song unit that had selected a remote accompaniment.
        let mut video_track = key();
        video_track.accompaniment = AudioIdentity::VideoTrack;

        let mut remote = key();
        remote.accompaniment = AudioIdentity::Remote("https://x/a.m4a".into());

        assert_ne!(video_track.id(), remote.id());

        // Two different URLs are different requests too.
        let mut other = key();
        other.accompaniment = AudioIdentity::Remote("https://x/b.m4a".into());
        assert_ne!(remote.id(), other.id());
    }

    #[test]
    fn classifying_audio_maps_each_kind() {
        assert_eq!(AudioIdentity::classify(None), AudioIdentity::VideoTrack);
        assert_eq!(AudioIdentity::classify(Some("")), AudioIdentity::VideoTrack);
        assert!(matches!(
            AudioIdentity::classify(Some("https://x/a.m4a")),
            AudioIdentity::Remote(_)
        ));
        assert!(matches!(
            AudioIdentity::classify(Some("/music/a.m4a")),
            AudioIdentity::Local(_)
        ));
    }
}
