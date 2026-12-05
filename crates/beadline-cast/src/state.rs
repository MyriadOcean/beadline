//! Shared state types for the beadline-cast module.
//!
//! These are plain serde types: the FRB layer mirrors them (or serializes
//! them to JSON strings for streams), keeping the Flutter UI as a thin shell.

use serde::{Deserialize, Serialize};

/// A discovered cast device: a Google Cast target **or** a DLNA renderer.
///
/// The two families share this type because the UI only ever shows a list of
/// screens to pick from; everything protocol-specific lives behind
/// [`CastDevice::protocol`] (`"google-cast"` → Cast v2 over TLS on
/// `host:port`, `"dlna"` → the `control_url` we were discovered through).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CastDevice {
    /// Friendly name shown in the picker (e.g. "Living Room TV").
    pub friendly_name: String,
    /// Device UUID without hyphens: mDNS TXT `id`, or the UPnP `UDN`.
    pub uuid: String,
    /// Model name (mDNS `md`, or `modelName`/`manufacturer` from UPnP).
    pub model: String,
    /// Host (IP address). For `"dlna"` this is informational only — the
    /// control URL is what we talk to.
    pub host: String,
    /// Port — the UPnP description port. Informational: a DLNA target is
    /// addressed through `control_url`, never through `host:port`.
    pub port: u16,
    /// Protocol family. Always [`PROTOCOL_DLNA`]; kept because the picker
    /// shows it and it is part of the wire shape across the bridge.
    pub protocol: String,
    /// Absolute `AVTransport` control URL when `protocol == "dlna"`.
    pub control_url: Option<String>,
    /// Absolute `ConnectionManager` control URL when the renderer advertises
    /// one. Used to ask the TV which video profiles it accepts.
    pub connection_manager_url: Option<String>,
}

/// SSDP + UPnP AVTransport (乐播投屏, Bilibili TV, generic DMRs).
///
/// The only protocol family in the app: Google Cast was removed by user
/// decision (see `beadline-cast`'s crate docs).
pub const PROTOCOL_DLNA: &str = "dlna";

impl CastDevice {
    /// A device found by SSDP + UPnP device description.
    ///
    /// `port` is the description port, kept for display only: a DLNA target
    /// is addressed through `control_url`, never through `host:port`.
    pub fn dlna(
        friendly_name: impl Into<String>,
        uuid: impl Into<String>,
        model: impl Into<String>,
        host: impl Into<String>,
        port: u16,
        control_url: Option<&str>,
    ) -> Self {
        Self {
            friendly_name: friendly_name.into(),
            uuid: uuid.into(),
            model: model.into(),
            host: host.into(),
            port,
            protocol: PROTOCOL_DLNA.to_string(),
            control_url: control_url.map(str::to_owned),
            connection_manager_url: None,
        }
    }

    /// True when this target speaks DLNA instead of Cast v2.
    pub fn is_dlna(&self) -> bool {
        self.protocol == PROTOCOL_DLNA
    }
}

impl From<crate::dlna::DlnaDevice> for CastDevice {
    fn from(device: crate::dlna::DlnaDevice) -> Self {
        let mut cast = Self::dlna(
            device.friendly_name,
            device.udn,
            device.model,
            device.host,
            device.port,
            Some(&device.control_url),
        );
        cast.connection_manager_url = device.connection_manager_url;
        cast
    }
}

/// Lyric-layer style for the compositor (the layer burned into the picture).
///
/// This is the subset of `RoomSettings` that controls how the receiver draws
/// the lyrics overlay. Kept as its own type (instead of a JSON blob) so both
/// sides are typed and the Dart layer stays a thin shell.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LyricStyle {
    /// `RoomSettings.lyricsMode.name` — `off` | `screen` | `floating` |
    /// `rolling`. The receiver draws nothing for `off`.
    pub lyrics_mode: String,
    /// `enableLyricsProgress` — sweep plain LRC lines as they play.
    pub enable_progress: bool,
    /// `lyricFadeDelay` — hide a finished line after N seconds.
    pub fade_delay_s: i64,
    /// `nextLyricPreviewThreshold` — show the next line within N seconds.
    pub preview_threshold_s: i64,
    /// `countdownThreshold` — only count down across intervals longer than N s.
    pub countdown_threshold_s: i64,
    /// `countdownDisplaySeconds` — number of countdown dots.
    pub countdown_display_s: i64,
    /// `countdownDotSize` — dot diameter in logical pixels.
    pub countdown_dot_size: f32,
}

/// Defaults mirror `RoomSettings::default()` (and therefore the capture
/// renderer's `StyleConfig`): screen layout, progress off, fade after 3 s.
/// Used when a media entry carries no explicit style — an empty
/// `lyrics_mode` would mean "draw nothing", which is never intended.
impl Default for LyricStyle {
    fn default() -> Self {
        Self {
            lyrics_mode: "screen".to_string(),
            enable_progress: false,
            fade_delay_s: 3,
            preview_threshold_s: 10,
            countdown_threshold_s: 5,
            countdown_display_s: 3,
            countdown_dot_size: 20.0,
        }
    }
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
    /// Display source offset in milliseconds (video timeline relative to the
    /// audio timeline). Lyrics cues are shifted so they align on the TV.
    pub video_offset_ms: i64,
    /// Local file path of the audio track to play instead of the video's own
    /// audio (accompaniment mode, or a separate audio source). When set, the
    /// receiver uses this as the audio stream alongside the video.
    /// None → the video file's native audio track.
    pub audio_path_or_url: Option<String>,
    /// BLRC-encoded lyrics to draw on the TV. `None` (or a style of `off`)
    /// means the receiver shows no lyric layer.
    pub lyrics_blrc: Option<String>,
    /// How the receiver should draw [CastMedia::lyrics_blrc].
    pub style: Option<LyricStyle>,
    /// The lyric face, byte for byte the one the app draws with.
    ///
    /// The TV is a black box (requirement 4) and a KTV room has no font files
    /// on it, so the burned-in layer can only match the screen if it is drawn
    /// from the same bytes the widget used. Sent with the media rather than
    /// read from disk by Rust: on Android the asset lives inside the APK, and
    /// Dart is the layer that already knows how to resolve it.
    #[serde(default)]
    pub font_data: Vec<u8>,
    /// Identity of the song unit this media belongs to (not the file).
    ///
    /// Two sources of the *same* song differ in `path_or_url` but share this
    /// id; that is what lets a mid-cast source change continue the running
    /// stream instead of reloading the renderer. Empty when the caller does
    /// not know it, which disables that path.
    #[serde(default)]
    pub media_id: String,
    /// Ask the cast to change source **inside** the running stream when it
    /// can: the already-produced seconds keep playing from the old source
    /// while the producer composes the new one, with the same URL and no
    /// reload. `false` (or a source the stream cannot continue) takes the
    /// immediate path — a fresh stream at a fresh URL.
    #[serde(default)]
    pub smooth_source_switch: bool,
    /// Allow that in-place switch to also span a **song** change: the old
    /// song's buffered tail plays out, then the next song starts from 0 in the
    /// same stream. Off by default because DLNA carries the title/cover with
    /// the URI push, so the renderer keeps showing the *previous* song's
    /// metadata for the whole new song.
    #[serde(default)]
    pub smooth_song_switch: bool,
    /// The accompaniment's own alignment in milliseconds: the app plays an
    /// audio source shifted by its `offset` (`song = file + offset`), so the
    /// muxed track has to carry the same shift or the TV sings a fixed
    /// distance off the burned-in lyric.
    #[serde(default)]
    pub audio_offset_ms: i64,
    /// The lyric source's own alignment in milliseconds (positive = lyrics
    /// delayed): the app draws the widgets at `song - lyric_offset_ms`, so
    /// the burned-in layer is rendered at the same position.
    #[serde(default)]
    pub lyric_offset_ms: i64,
    /// Encoder choice for the composited stream: 0 = auto (hardware, falling
    /// back), 1 = software, 2 = hardware or fail.
    #[serde(default)]
    pub hw_encode: u8,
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
