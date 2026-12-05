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

/// Host policy for guest-contributed library content.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum GuestContentPolicy {
    /// No guest content is accepted.
    Disabled,
    /// Every participant may contribute (subject to their local consent).
    Enabled,
    /// Only participants with the per-device grant may contribute.
    Custom,
}

impl Default for GuestContentPolicy {
    fn default() -> Self {
        Self::Disabled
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
#[serde(rename_all = "lowercase")]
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
#[serde(rename_all = "camelCase")]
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
    /// May this guest contribute its local library/playlists to the room?
    /// Unlike the queue/playback grants this defaults to `false`.
    #[serde(default)]
    pub can_provide_library: bool,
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
            can_provide_library: false,
        }
    }
}

fn default_true() -> bool {
    true
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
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
#[serde(rename_all = "camelCase")]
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
    /// Shared room volume (0..1). The room owns a single volume so both the
    /// host and guests see and change the same value.
    #[serde(default = "default_volume")]
    pub volume: f64,
    /// Shared room mute flag, applied on top of [volume].
    #[serde(default)]
    pub muted: bool,
    /// Typeface the lyric layer draws with.
    ///
    /// Requirement 1 demands the cast picture be *identical* to the in-app
    /// display, which is only well defined if both sides draw with the same
    /// face. Falling back to the platform default silently breaks it: the
    /// phone shows Noto Sans CJK while the Rust renderer picks whatever
    /// `fc-match` answers with, and the two diverge per device and host
    /// independently. So this defaults to the bundled face.
    ///
    /// This is the same value the Dart side passes as the font bytes to the
    /// renderer, so the wire name and the bytes always agree.
    #[serde(default = "default_lyric_font_family")]
    pub lyric_font_family: String,
    /// Whether guests may contribute their local library/playlists.
    #[serde(default)]
    pub guest_content_policy: GuestContentPolicy,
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

/// The lyric layer's bundled typeface — LXGW WenKai, SIL OFL 1.1, shipped in
/// the app under `assets/fonts/`.
///
/// Must stay equal to `kBundledLyricFontFamily` on the Dart side and to the
/// `family` declared under `fonts:` in `pubspec.yaml`. All three have to
/// agree or the phone and the cast picture split onto different faces, which
/// is exactly the mismatch requirement 1 forbids.
pub const DEFAULT_LYRIC_FONT_FAMILY: &str = "LXGW WenKai";

fn default_lyric_font_family() -> String {
    DEFAULT_LYRIC_FONT_FAMILY.to_string()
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
fn default_volume() -> f64 {
    1.0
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
            volume: 1.0,
            muted: false,
            lyric_font_family: default_lyric_font_family(),
            guest_content_policy: GuestContentPolicy::default(),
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

/// Persistent collection of all rooms known on this device.
///
/// The app currently operates on a single "current" room (the host shares
/// the current room, guests join a remote one), but this structure is
/// designed to hold any number of rooms keyed by id. A future multi-room
/// experience (create/switch/delete UI) only needs new commands on top of
/// this store — no data migration.
///
/// Persisted as `rooms.json` next to the persist directory.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, Default)]
pub struct RoomRegistry {
    /// All rooms ever created on this device, keyed by room id.
    #[serde(default)]
    pub rooms: std::collections::HashMap<String, Room>,
    /// The room the app currently operates on, if any.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub current_room_id: Option<String>,
}

impl RoomRegistry {
    pub fn current_room(&self) -> Option<&Room> {
        self.current_room_id
            .as_ref()
            .and_then(|id| self.rooms.get(id))
    }

    pub fn current_room_mut(&mut self) -> Option<&mut Room> {
        let id = self.current_room_id.clone()?;
        self.rooms.get_mut(&id)
    }

    /// Make `id` the current room, creating it with `name` (and default
    /// settings) when it does not exist yet. Existing entries keep their
    /// stored settings **and name** — user renames survive restarts.
    pub fn activate(&mut self, id: String, name: String) -> &mut Room {
        if !self.rooms.contains_key(&id) {
            self.rooms.insert(
                id.clone(),
                Room {
                    id: id.clone(),
                    name,
                    ..Default::default()
                },
            );
        }
        self.current_room_id = Some(id);
        self.current_room_mut()
            .expect("activated room was just inserted")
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
        assert_eq!(s.volume, 1.0);
        assert!(!s.muted);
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
    fn room_registry_activate_creates_and_switches_current() {
        let mut reg = RoomRegistry::default();
        reg.activate("a".into(), "Alpha".into());
        assert_eq!(reg.current_room().map(|r| r.id.as_str()), Some("a"));
        assert_eq!(reg.current_room().unwrap().name, "Alpha");

        // The store holds any number of rooms; activating switches current.
        reg.activate("b".into(), "Beta".into());
        assert_eq!(reg.rooms.len(), 2);
        assert_eq!(reg.current_room().unwrap().name, "Beta");

        // Re-activating an existing room keeps its stored name.
        reg.activate("a".into(), "Ignored".into());
        assert_eq!(reg.rooms.len(), 2);
        assert_eq!(
            reg.current_room().unwrap().name,
            "Alpha",
            "existing room name preserved"
        );
    }

    #[test]
    fn room_registry_activate_preserves_settings() {
        let mut reg = RoomRegistry::default();
        reg.activate("a".into(), "Alpha".into());
        reg.current_room_mut().unwrap().settings.lyrics_mode = LyricsMode::Screen;
        // Restart-equivalent: same id reactivated with a fresh name arg.
        reg.activate("a".into(), "Other".into());
        let room = reg.current_room().unwrap();
        assert_eq!(room.name, "Alpha", "rename survives restarts");
        assert_eq!(
            room.settings.lyrics_mode,
            LyricsMode::Screen,
            "settings survive restarts"
        );
    }

    #[test]
    fn room_registry_serde_roundtrip() {
        let mut reg = RoomRegistry::default();
        reg.activate("a".into(), "Alpha".into());
        reg.activate("b".into(), "Beta".into());
        let json = serde_json::to_string(&reg).unwrap();
        let back: RoomRegistry = serde_json::from_str(&json).unwrap();
        assert_eq!(reg, back);
        assert_eq!(back.rooms.len(), 2);
        assert_eq!(back.current_room().unwrap().name, "Beta");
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

    /// The `room_settings` wire contract shared with the Dart client: camelCase
    /// field keys and Dart `enum.name`-compatible values. The Dart
    /// `RoomSettingsJson.fromJson` mirrors this exactly — a mismatch silently
    /// defaults every field on the receiving side.
    #[test]
    fn room_settings_wire_shape() {
        let s = RoomSettings {
            lyrics_mode: LyricsMode::Screen,
            display_mode: DisplayMode::ImageOnly,
            playback_device_routing: PlaybackDeviceRouting {
                mode: PlaybackRoutingMode::Custom,
                custom_device_ids: vec!["d1".into()],
            },
            default_participant_permissions: ParticipantPermissions {
                can_seek: false,
                ..Default::default()
            },
            active_queue_id: Some("q1".into()),
            source_selection: [("audio".to_string(), "a1".to_string())]
                .into_iter()
                .collect(),
            volume: 0.65,
            muted: true,
            ..Default::default()
        };
        let json = serde_json::to_value(&s).unwrap();
        assert_eq!(json["lyricsMode"], "screen");
        assert_eq!(json["displayMode"], "imageOnly");
        assert_eq!(json["sourceSelection"]["audio"], "a1");
        assert_eq!(json["activeQueueId"], "q1");
        assert_eq!(json["playbackDeviceRouting"]["mode"], "custom");
        assert_eq!(json["playbackDeviceRouting"]["customDeviceIds"][0], "d1");
        assert_eq!(json["defaultParticipantPermissions"]["canSeek"], false);
        assert_eq!(json["defaultParticipantPermissions"]["canAddToQueue"], true);
        assert_eq!(json["volume"], 0.65);
        assert_eq!(json["muted"], true);
        // Roundtrip: a Dart `settings_change` payload must parse back losslessly.
        let back: RoomSettings = serde_json::from_value(json).unwrap();
        assert_eq!(back, s);
    }

    /// The lyric layer's font must default to the bundled face, because the
    /// phone and the cast picture only agree while both draw with the same
    /// typeface — falling through to the platform default diverges per device.
    #[test]
    fn room_settings_default_lyric_font_is_the_bundled_face() {
        assert_eq!(
            RoomSettings::default().lyric_font_family,
            DEFAULT_LYRIC_FONT_FAMILY
        );
        // The bundled face is what Dart calls `kBundledLyricFontFamily` and
        // what `pubspec.yaml` declares under `fonts:`. If this moves, all
        // three have to move together.
        assert_eq!(DEFAULT_LYRIC_FONT_FAMILY, "LXGW WenKai");
    }

    /// A room persisted before the field existed must gain the bundled face,
    /// not an empty string that would render as `.notdef` boxes.
    #[test]
    fn legacy_room_settings_gain_the_bundled_font() {
        let legacy = serde_json::json!({
            "lyricsMode": "screen",
            "enableLyricsProgress": true,
            "muted": false,
        });
        let s: RoomSettings = serde_json::from_value(legacy).unwrap();
        assert_eq!(s.lyric_font_family, DEFAULT_LYRIC_FONT_FAMILY);
    }

    /// `lyricFontFamily` is part of the wire contract with Dart, so it has to
    /// serialize under its camelCase key and roundtrip losslessly.
    #[test]
    fn room_settings_wire_shape_carries_the_lyric_font() {
        let s = RoomSettings::default();
        let json = serde_json::to_value(&s).unwrap();
        assert_eq!(json["lyricFontFamily"], DEFAULT_LYRIC_FONT_FAMILY);
        let back: RoomSettings = serde_json::from_value(json).unwrap();
        assert_eq!(back, s);
    }
}
