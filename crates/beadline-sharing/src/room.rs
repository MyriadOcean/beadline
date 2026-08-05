use serde::{Deserialize, Serialize};

// ---------------------------------------------------------------------------
// Enums
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum RoomRole {
    Host,
    Participant,
}

impl Default for RoomRole {
    fn default() -> Self {
        Self::Host
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum PlaybackRoutingMode {
    HostOnly,
    All,
    Custom,
}

impl Default for PlaybackRoutingMode {
    fn default() -> Self {
        Self::HostOnly
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum LyricsMode {
    Off,
    Screen,
    Floating,
    Rolling,
}

impl Default for LyricsMode {
    fn default() -> Self {
        Self::Off
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum DisplayMode {
    Enabled,
    ImageOnly,
    Hidden,
    Disabled,
}

impl Default for DisplayMode {
    fn default() -> Self {
        Self::Enabled
    }
}

// ---------------------------------------------------------------------------
// Structs
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ParticipantPermissions {
    #[serde(default = "default_true")]
    pub can_add_to_queue: bool,
    #[serde(default = "default_true")]
    pub can_view_library: bool,
    #[serde(default = "default_true")]
    pub can_view_playlists: bool,
    #[serde(default = "default_true")]
    pub can_control_playback: bool,
    #[serde(default = "default_true")]
    pub can_skip: bool,
    #[serde(default = "default_true")]
    pub can_seek: bool,
    #[serde(default = "default_true")]
    pub can_remove_from_queue: bool,
    #[serde(default = "default_true")]
    pub can_rearrange_queue: bool,
    #[serde(default = "default_true")]
    pub can_shuffle_queue: bool,
    #[serde(default = "default_true")]
    pub can_use_remove_after_play: bool,
}

impl Default for ParticipantPermissions {
    fn default() -> Self {
        Self {
            can_add_to_queue: true,
            can_view_library: true,
            can_view_playlists: true,
            can_control_playback: true,
            can_skip: true,
            can_seek: true,
            can_remove_from_queue: true,
            can_rearrange_queue: true,
            can_shuffle_queue: true,
            can_use_remove_after_play: true,
        }
    }
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PlaybackDeviceRouting {
    #[serde(default)]
    pub mode: PlaybackRoutingMode,
    #[serde(default)]
    pub custom_device_ids: Vec<String>,
}

impl Default for PlaybackDeviceRouting {
    fn default() -> Self {
        Self {
            mode: PlaybackRoutingMode::HostOnly,
            custom_device_ids: Vec::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RoomSettings {
    #[serde(default)]
    pub lyrics_mode: LyricsMode,
    #[serde(default)]
    pub display_mode: DisplayMode,
    #[serde(default)]
    pub enable_lyrics_progress: bool,
    #[serde(default)]
    pub playback_device_routing: PlaybackDeviceRouting,
    #[serde(default)]
    pub default_participant_permissions: ParticipantPermissions,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub active_queue_id: Option<String>,
    #[serde(default = "default_countdown_dot_size")]
    pub countdown_dot_size: f64,
    #[serde(default = "default_countdown_threshold")]
    pub countdown_threshold: i32,
    #[serde(default = "default_countdown_display_seconds")]
    pub countdown_display_seconds: i32,
    #[serde(default = "default_next_lyric_preview_threshold")]
    pub next_lyric_preview_threshold: i32,
    #[serde(default = "default_lyric_fade_delay")]
    pub lyric_fade_delay: i32,
    #[serde(default)]
    pub skip_intro: bool,
    #[serde(default)]
    pub skip_bridge: bool,
    #[serde(default)]
    pub skip_outro: bool,
    #[serde(default = "default_break_keep_beginning")]
    pub break_keep_beginning: i32,
    #[serde(default = "default_break_keep_end")]
    pub break_keep_end: i32,
    #[serde(default = "default_audio_mode")]
    pub audio_mode: String,
    #[serde(default = "default_playback_mode")]
    pub playback_mode: String,
    #[serde(default)]
    pub source_selection: std::collections::HashMap<String, String>,
}

fn default_countdown_dot_size() -> f64 {
    20.0
}
fn default_countdown_threshold() -> i32 {
    5
}
fn default_countdown_display_seconds() -> i32 {
    3
}
fn default_next_lyric_preview_threshold() -> i32 {
    10
}
fn default_lyric_fade_delay() -> i32 {
    3
}
fn default_break_keep_beginning() -> i32 {
    1
}
fn default_break_keep_end() -> i32 {
    5
}
fn default_audio_mode() -> String {
    "original".into()
}
fn default_playback_mode() -> String {
    "sequential".into()
}

impl Default for RoomSettings {
    fn default() -> Self {
        Self {
            lyrics_mode: LyricsMode::default(),
            display_mode: DisplayMode::default(),
            enable_lyrics_progress: false,
            playback_device_routing: PlaybackDeviceRouting::default(),
            default_participant_permissions: ParticipantPermissions::default(),
            active_queue_id: None,
            countdown_dot_size: 20.0,
            countdown_threshold: 5,
            countdown_display_seconds: 3,
            next_lyric_preview_threshold: 10,
            lyric_fade_delay: 3,
            skip_intro: false,
            skip_bridge: false,
            skip_outro: false,
            break_keep_beginning: 1,
            break_keep_end: 5,
            audio_mode: "original".into(),
            playback_mode: "sequential".into(),
            source_selection: std::collections::HashMap::new(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RoomParticipant {
    pub device_id: String,
    pub device_name: String,
    #[serde(default)]
    pub role: RoomRole,
    #[serde(default)]
    pub permissions: ParticipantPermissions,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct Room {
    pub id: String,
    pub name: String,
    #[serde(default)]
    pub is_shared: bool,
    #[serde(default)]
    pub settings: RoomSettings,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub port: Option<u16>,
}

impl Default for Room {
    fn default() -> Self {
        Self {
            id: String::new(),
            name: "My Room".into(),
            is_shared: false,
            settings: RoomSettings::default(),
            port: None,
        }
    }
}

/// Active room state — runtime state of the current room session.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ActiveRoomState {
    #[serde(default)]
    pub room: Room,
    #[serde(default)]
    pub role: RoomRole,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub remote_host_name: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub remote_server_url: Option<String>,
    #[serde(default)]
    pub participants: Vec<RoomParticipant>,
    #[serde(default = "default_disconnected")]
    pub connection_state: String,
}

fn default_disconnected() -> String {
    "disconnected".into()
}

impl Default for ActiveRoomState {
    fn default() -> Self {
        Self {
            room: Room::default(),
            role: RoomRole::default(),
            remote_host_name: None,
            remote_server_url: None,
            participants: Vec::new(),
            connection_state: "disconnected".into(),
        }
    }
}

impl ActiveRoomState {
    pub fn is_local_room(&self) -> bool {
        self.role == RoomRole::Host && !self.room.is_shared
    }

    pub fn is_hosting(&self) -> bool {
        self.role == RoomRole::Host && self.room.is_shared
    }

    pub fn is_guest(&self) -> bool {
        self.role == RoomRole::Participant
    }

    pub fn my_permissions(&self) -> ParticipantPermissions {
        if self.role == RoomRole::Host {
            return ParticipantPermissions::default();
        }
        self.participants
            .iter()
            .find(|p| p.role == RoomRole::Participant)
            .map(|p| p.permissions.clone())
            .unwrap_or_else(|| self.room.settings.default_participant_permissions.clone())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn room_settings_default() {
        let s = RoomSettings::default();
        assert_eq!(s.lyrics_mode, LyricsMode::Off);
        assert_eq!(s.display_mode, DisplayMode::Enabled);
        assert!(!s.enable_lyrics_progress);
        assert_eq!(s.countdown_dot_size, 20.0);
        assert_eq!(s.audio_mode, "original");
        assert_eq!(s.playback_mode, "sequential");
    }

    #[test]
    fn participant_permissions_all_true() {
        let p = ParticipantPermissions::default();
        assert!(p.can_add_to_queue);
        assert!(p.can_view_library);
        assert!(p.can_control_playback);
        assert!(p.can_skip);
        assert!(p.can_seek);
    }

    #[test]
    fn room_roundtrip() {
        let room = Room {
            id: "r1".into(),
            name: "Test Room".into(),
            is_shared: true,
            settings: RoomSettings {
                lyrics_mode: LyricsMode::Screen,
                countdown_dot_size: 30.0,
                ..Default::default()
            },
            port: Some(18520),
        };
        let json = serde_json::to_string(&room).unwrap();
        let back: Room = serde_json::from_str(&json).unwrap();
        assert_eq!(room, back);
    }
}
