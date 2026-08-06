//! Shared state types for the beadline-cast module.
//!
//! These are plain serde types: the FRB layer mirrors them (or serializes
//! them to JSON strings for streams), keeping the Flutter UI as a thin shell.

use serde::{Deserialize, Serialize};

/// A discovered Google Cast device (Chromecast / Google TV / Android TV).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CastDevice {
    /// Friendly name shown on the TV (e.g. "Living Room TV").
    pub friendly_name: String,
    /// Device UUID (without hyphens), as advertised via mDNS TXT `id`.
    pub uuid: String,
    /// Model name (e.g. "Chromecast", "Google TV"), mDNS TXT `md`.
    pub model: String,
    /// Host (IP address) for the Cast v2 TLS connection.
    pub host: String,
    /// Port for the Cast v2 TLS connection (usually 8009).
    pub port: u16,
}

/// Media payload to cast: either a local file path or a remote URL.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CastMedia {
    /// `"local"` → `path_or_url` is a local file path streamed by our HTTP
    /// server with Range support; `"url"` → the TV is redirected to the URL.
    pub kind: String,
    pub path_or_url: String,
    /// Title shown on the TV ("Now playing" info).
    pub title: String,
    /// Optional media duration in milliseconds.
    pub duration_ms: Option<i64>,
    /// Raw lyrics text (LRC or BLRC) — converted to WebVTT in Rust and
    /// attached to the cast media as a text track.
    pub lyrics_text: Option<String>,
    /// Display source offset in milliseconds (video timeline relative to the
    /// audio timeline). Lyrics cues are shifted so they align on the TV.
    pub video_offset_ms: i64,
    /// Local file path of the audio track to play instead of the video's own
    /// audio (accompaniment mode, or a separate audio source). When set and
    /// different from `path_or_url`, the HLS transcode maps
    /// `-map 1:a:0?` from a second ffmpeg input; the receiver only ever sees
    /// the transcoded stream, so the remapped file is not served directly.
    /// None → the video file's native audio track.
    pub audio_path_or_url: Option<String>,
}

/// Player state reported by the Cast media receiver.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "SCREAMING_SNAKE_CASE")]
pub enum CastPlayerState {
    Idle,
    Playing,
    Paused,
    Buffering,
}

/// Lifecycle phase of the cast session.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum CastPhase {
    /// No session and no server running.
    Idle,
    /// Establishing the TLS connection / launching the receiver.
    Connecting,
    /// Receiver launched, no media loaded yet.
    Connected,
    /// Media load in flight.
    Loading,
    Playing,
    Paused,
    Buffering,
    /// Terminal error state; `message` carries the reason.
    Error,
}

/// Full cast status snapshot, serialized to JSON for the FRB status stream.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CastStatusSnapshot {
    pub phase: CastPhase,
    /// Friendly name of the connected device (None while idle).
    pub device_name: Option<String>,
    pub player_state: Option<CastPlayerState>,
    /// Current position in milliseconds (from the receiver, ~1s polling).
    pub position_ms: i64,
    /// Media duration in milliseconds (0 when unknown).
    pub duration_ms: i64,
    /// Master (receiver) volume in 0.0..=1.0.
    pub volume: f64,
    pub muted: bool,
    /// Error detail when `phase == Error`, otherwise None.
    pub message: Option<String>,
}

impl CastStatusSnapshot {
    pub fn idle() -> Self {
        Self {
            phase: CastPhase::Idle,
            device_name: None,
            player_state: None,
            position_ms: 0,
            duration_ms: 0,
            volume: 1.0,
            muted: false,
            message: None,
        }
    }

    pub fn with_phase(mut self, phase: CastPhase) -> Self {
        self.phase = phase;
        self
    }

    pub fn with_message(mut self, message: impl Into<String>) -> Self {
        self.message = Some(message.into());
        self
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn snapshot_roundtrip_json() {
        let snap = CastStatusSnapshot {
            phase: CastPhase::Playing,
            device_name: Some("Living Room".into()),
            player_state: Some(CastPlayerState::Playing),
            position_ms: 12345,
            duration_ms: 240000,
            volume: 0.8,
            muted: false,
            message: None,
        };
        let json = serde_json::to_string(&snap).unwrap();
        let back: CastStatusSnapshot = serde_json::from_str(&json).unwrap();
        assert_eq!(back, snap);
    }
}
