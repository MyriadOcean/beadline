//! FRB: the pure playback policy (routing, offsets, position mapping).
//!
//! The Dart side feeds source descriptors and applies the returned decision to
//! media_kit; no player handle crosses this boundary.

use beadline_core::playback::{
    is_linked_audio, resolve_duration, route, seek_targets, select_audio, select_display,
    select_hover, song_position,
};

// Public so the generated bridge code can name the mirrored types.
pub use beadline_core::playback::{
    AdvanceInput, AudioMode, AudioSelection, AudioSelectionInput, AudioSourceRef, DisplayCandidate,
    DisplayFilter, DisplayKind, DisplaySelectionInput, DurationInput, PlaybackMode, RouteDecision,
    RouteInput, RouteOwner, SeekTargets, SourceCandidate,
};

#[flutter_rust_bridge::frb(mirror(RouteOwner))]
#[frb(unignore)]
pub enum _RouteOwner {
    Video,
    AudioPlayer,
}

#[flutter_rust_bridge::frb(mirror(AudioSourceRef))]
#[frb(unignore)]
pub struct _AudioSourceRef {
    pub uri: Option<String>,
    pub linked: bool,
    pub offset_ms: i64,
}

#[flutter_rust_bridge::frb(mirror(RouteInput))]
#[frb(unignore)]
pub struct _RouteInput {
    pub has_video: bool,
    pub video_offset_ms: i64,
    pub audio: Option<AudioSourceRef>,
}

#[flutter_rust_bridge::frb(mirror(RouteDecision))]
#[frb(unignore)]
pub struct _RouteDecision {
    pub owner: RouteOwner,
    pub external_audio_uri: Option<String>,
    pub audio_delay_ms: i64,
    pub timeline_offset_ms: i64,
    pub duration_from_video: bool,
}

#[flutter_rust_bridge::frb(mirror(SeekTargets))]
#[frb(unignore)]
pub struct _SeekTargets {
    pub video_ms: Option<i64>,
    pub audio_ms: Option<i64>,
}

#[flutter_rust_bridge::frb(sync)]
pub fn playback_route(input: RouteInput) -> RouteDecision {
    route(&input)
}

#[flutter_rust_bridge::frb(sync)]
pub fn playback_song_position(player_position_ms: i64, timeline_offset_ms: i64) -> i64 {
    song_position(player_position_ms, timeline_offset_ms)
}

#[flutter_rust_bridge::frb(sync)]
pub fn playback_seek_targets(
    song_ms: i64,
    has_video: bool,
    video_offset_ms: i64,
    audio_offset_ms: i64,
) -> SeekTargets {
    seek_targets(song_ms, has_video, video_offset_ms, audio_offset_ms)
}

#[flutter_rust_bridge::frb(mirror(AudioMode))]
#[frb(unignore)]
pub enum _AudioMode {
    Original,
    Accompaniment,
}

#[flutter_rust_bridge::frb(mirror(DisplayFilter))]
#[frb(unignore)]
pub enum _DisplayFilter {
    Enabled,
    ImageOnly,
    Disabled,
    Hidden,
}

#[flutter_rust_bridge::frb(mirror(DisplayKind))]
#[frb(unignore)]
pub enum _DisplayKind {
    Video,
    Image,
}

#[flutter_rust_bridge::frb(mirror(SourceCandidate))]
#[frb(unignore)]
pub struct _SourceCandidate {
    pub id: String,
    pub priority: i64,
    pub duration_ms: Option<i64>,
}

#[flutter_rust_bridge::frb(mirror(DisplayCandidate))]
#[frb(unignore)]
pub struct _DisplayCandidate {
    pub id: String,
    pub priority: i64,
    pub duration_ms: Option<i64>,
    pub kind: DisplayKind,
}

#[flutter_rust_bridge::frb(mirror(AudioSelectionInput))]
#[frb(unignore)]
pub struct _AudioSelectionInput {
    pub preferred_mode: AudioMode,
    pub preferred_audio_source_id: Option<String>,
    pub preferred_accompaniment_source_id: Option<String>,
    pub audio: Vec<SourceCandidate>,
    pub accompaniment: Vec<SourceCandidate>,
    pub cross_mode_fallback: bool,
}

#[flutter_rust_bridge::frb(mirror(AudioSelection))]
#[frb(unignore)]
pub struct _AudioSelection {
    pub primary_mode: AudioMode,
    pub primary: Vec<String>,
    pub fallback_mode: AudioMode,
    pub fallback: Vec<String>,
}

#[flutter_rust_bridge::frb(mirror(DisplaySelectionInput))]
#[frb(unignore)]
pub struct _DisplaySelectionInput {
    pub mode: DisplayFilter,
    pub preferred_id: Option<String>,
    pub sources: Vec<DisplayCandidate>,
}

#[flutter_rust_bridge::frb(mirror(DurationInput))]
#[frb(unignore)]
pub struct _DurationInput {
    pub selected_audio_duration_ms: Option<i64>,
    pub accompaniment: Vec<SourceCandidate>,
    pub display: Vec<DisplayCandidate>,
    pub display_mode: DisplayFilter,
}

#[flutter_rust_bridge::frb(sync)]
pub fn playback_select_audio(input: AudioSelectionInput) -> AudioSelection {
    select_audio(&input)
}

#[flutter_rust_bridge::frb(sync)]
pub fn playback_select_display(input: DisplaySelectionInput) -> Vec<String> {
    select_display(&input)
}

#[flutter_rust_bridge::frb(sync)]
pub fn playback_select_hover(
    preferred_id: Option<String>,
    sources: Vec<SourceCandidate>,
) -> Option<String> {
    select_hover(preferred_id.as_deref(), &sources)
}

#[flutter_rust_bridge::frb(sync)]
pub fn playback_resolve_duration(input: DurationInput) -> i64 {
    resolve_duration(&input)
}

#[flutter_rust_bridge::frb(sync)]
pub fn playback_is_linked_audio(
    linked_video_source_id: Option<String>,
    display_id: Option<String>,
) -> bool {
    is_linked_audio(linked_video_source_id.as_deref(), display_id.as_deref())
}

#[flutter_rust_bridge::frb(mirror(PlaybackMode))]
#[frb(unignore)]
pub enum _PlaybackMode {
    Sequential,
    RepeatAll,
    RepeatOne,
    Random,
}

#[flutter_rust_bridge::frb(mirror(AdvanceInput))]
#[frb(unignore)]
pub struct _AdvanceInput {
    pub mode: PlaybackMode,
    pub current_index: i64,
    pub queue_len: i64,
    pub random_roll: Option<i64>,
}

#[flutter_rust_bridge::frb(sync)]
pub fn playback_advance(input: AdvanceInput) -> Option<i64> {
    beadline_core::playback::advance(&input)
}
