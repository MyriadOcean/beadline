//! Pure playback policy: who plays, on which clock, with which offsets.
//!
//! media_kit owns the I/O (libmpv: decode, render, audio, notifications). This
//! module owns the *decisions*: who is authoritative, which external audio
//! track the video player hosts, the `audio-delay` that aligns it, and how a
//! player position maps to the song timeline. No player handle ever crosses
//! this boundary, so every frontend shares one implementation and the rules are
//! testable without a media stack.

/// Which player is authoritative for position/status/duration.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RouteOwner {
    /// The video player (it hosts either its embedded audio or an external
    /// audio file on the same clock).
    Video,
    /// The separate audio player (no video, or the external track could not be
    /// hosted).
    AudioPlayer,
}

/// The selected audio source as the policy needs to see it.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AudioSourceRef {
    /// The file to attach when the video owns the audio. `None` when the origin
    /// cannot be opened as a local path/URL.
    pub uri: Option<String>,
    /// True when this source *is* the video's own (embedded) track.
    pub linked: bool,
    /// Alignment offset (`source_media = song_content - offset`).
    pub offset_ms: i64,
}

/// What the engine knows before deciding the routing.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RouteInput {
    pub has_video: bool,
    /// The display source's alignment offset (`video_media = song - offset`).
    pub video_offset_ms: i64,
    pub audio: Option<AudioSourceRef>,
}

/// The routing decision the engine applies to the players.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RouteDecision {
    pub owner: RouteOwner,
    /// When the video owns a *different* audio file: the track to attach.
    pub external_audio_uri: Option<String>,
    /// mpv `audio-delay`: positive means the audio plays later.
    pub audio_delay_ms: i64,
    /// Song position = the owner's player position + this offset.
    pub timeline_offset_ms: i64,
    /// Whether the song duration comes from the video (embedded audio) rather
    /// than the authoritative audio source.
    pub duration_from_video: bool,
}

fn audio_owner(audio: Option<&AudioSourceRef>) -> RouteDecision {
    RouteDecision {
        owner: RouteOwner::AudioPlayer,
        external_audio_uri: None,
        audio_delay_ms: 0,
        timeline_offset_ms: audio.map(|a| a.offset_ms).unwrap_or(0),
        duration_from_video: false,
    }
}

/// The video's own audio *is* the song timeline, so nothing shifts it: the
/// display offset only aligns an external picture to an authoritative audio
/// source.
fn video_embedded() -> RouteDecision {
    RouteDecision {
        owner: RouteOwner::Video,
        external_audio_uri: None,
        audio_delay_ms: 0,
        timeline_offset_ms: 0,
        duration_from_video: true,
    }
}

/// Decide who owns playback.
///
/// * no video → the audio player owns it;
/// * video + embedded/linked audio (or no audio source) → the video owns its
///   own audio and the clock;
/// * video + a different audio file → the video hosts that file as an external
///   track, delayed by `audio_offset - video_offset`, and the song duration
///   stays the audio source's;
/// * video + a different audio file without a usable local path/URL → the
///   two-player fallback (audio player owns playback, video is muted).
pub fn route(input: &RouteInput) -> RouteDecision {
    if !input.has_video {
        return audio_owner(input.audio.as_ref());
    }
    match input.audio.as_ref() {
        None => video_embedded(),
        Some(audio) if audio.linked => video_embedded(),
        Some(audio) => match &audio.uri {
            Some(uri) => RouteDecision {
                owner: RouteOwner::Video,
                external_audio_uri: Some(uri.clone()),
                audio_delay_ms: audio.offset_ms - input.video_offset_ms,
                timeline_offset_ms: input.video_offset_ms,
                duration_from_video: false,
            },
            None => audio_owner(Some(audio)),
        },
    }
}

/// Song position for the owning player's position, clamped at zero.
pub fn song_position(player_position_ms: i64, timeline_offset_ms: i64) -> i64 {
    player_position_ms.saturating_add(timeline_offset_ms).max(0)
}

/// Per-player seek targets for a song position. `None` means "do not seek that
/// player" (no video source).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SeekTargets {
    pub video_ms: Option<i64>,
    pub audio_ms: Option<i64>,
}

pub fn seek_targets(
    song_ms: i64,
    has_video: bool,
    video_offset_ms: i64,
    audio_offset_ms: i64,
) -> SeekTargets {
    SeekTargets {
        video_ms: has_video.then(|| song_ms.saturating_sub(video_offset_ms).max(0)),
        audio_ms: Some(song_ms.saturating_sub(audio_offset_ms).max(0)),
    }
}

// ---------------------------------------------------------------------------
// Source selection
// ---------------------------------------------------------------------------

/// The audio mode the user prefers. It is a priority, not a hard switch.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum AudioMode {
    Original,
    Accompaniment,
}

impl AudioMode {
    pub fn other(self) -> Self {
        match self {
            AudioMode::Original => AudioMode::Accompaniment,
            AudioMode::Accompaniment => AudioMode::Original,
        }
    }
}

/// A source descriptor needed to order playback/lyric candidates.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SourceCandidate {
    pub id: String,
    /// Lower is higher priority.
    pub priority: i64,
    pub duration_ms: Option<i64>,
}

/// Display filtering, matching the UI's display mode. Named `DisplayFilter`
/// because the sharing crate already owns a `DisplayFilter` (the persisted room
/// setting), and the bridge generates both into Dart.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DisplayFilter {
    Enabled,
    ImageOnly,
    Disabled,
    Hidden,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DisplayKind {
    Video,
    Image,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DisplayCandidate {
    pub id: String,
    pub priority: i64,
    pub duration_ms: Option<i64>,
    pub kind: DisplayKind,
}

fn ordered_ids(sources: &[SourceCandidate], preferred: Option<&String>) -> Vec<String> {
    let mut sorted: Vec<&SourceCandidate> = sources.iter().collect();
    sorted.sort_by_key(|source| source.priority);
    if let Some(id) = preferred {
        if let Some(index) = sorted.iter().position(|source| &source.id == id) {
            let preferred = sorted.remove(index);
            sorted.insert(0, preferred);
        }
    }
    sorted.into_iter().map(|source| source.id.clone()).collect()
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AudioSelectionInput {
    pub preferred_mode: AudioMode,
    pub preferred_audio_source_id: Option<String>,
    pub preferred_accompaniment_source_id: Option<String>,
    pub audio: Vec<SourceCandidate>,
    pub accompaniment: Vec<SourceCandidate>,
    /// `play` and explicit mode switches fall back to the other mode when the
    /// preferred one has no playable source; a cast/restore load does not.
    pub cross_mode_fallback: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AudioSelection {
    pub primary_mode: AudioMode,
    /// Candidate IDs in try-order (preferred first, then priority).
    pub primary: Vec<String>,
    pub fallback_mode: AudioMode,
    /// Empty unless `cross_mode_fallback` was requested.
    pub fallback: Vec<String>,
}

/// Order the audio candidates: the preferred mode first, then (optionally) the
/// other mode. The engine loads them in order and reports the mode that won.
pub fn select_audio(input: &AudioSelectionInput) -> AudioSelection {
    let ordered = |mode: AudioMode| match mode {
        AudioMode::Original => ordered_ids(&input.audio, input.preferred_audio_source_id.as_ref()),
        AudioMode::Accompaniment => ordered_ids(
            &input.accompaniment,
            input.preferred_accompaniment_source_id.as_ref(),
        ),
    };

    let fallback_mode = input.preferred_mode.other();
    AudioSelection {
        primary_mode: input.preferred_mode,
        primary: ordered(input.preferred_mode),
        fallback_mode,
        fallback: if input.cross_mode_fallback {
            ordered(fallback_mode)
        } else {
            Vec::new()
        },
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DisplaySelectionInput {
    pub mode: DisplayFilter,
    pub preferred_id: Option<String>,
    pub sources: Vec<DisplayCandidate>,
}

/// Ordered display candidates for the current display mode. Empty means "show
/// nothing" (disabled/hidden, or image-only with no images).
pub fn select_display(input: &DisplaySelectionInput) -> Vec<String> {
    if matches!(input.mode, DisplayFilter::Disabled | DisplayFilter::Hidden) {
        return Vec::new();
    }
    let mut sorted: Vec<&DisplayCandidate> = input
        .sources
        .iter()
        .filter(|source| {
            input.mode != DisplayFilter::ImageOnly || source.kind == DisplayKind::Image
        })
        .collect();
    sorted.sort_by_key(|source| source.priority);
    if let Some(id) = &input.preferred_id {
        if let Some(index) = sorted.iter().position(|source| &source.id == id) {
            let preferred = sorted.remove(index);
            sorted.insert(0, preferred);
        }
    }
    sorted.into_iter().map(|source| source.id.clone()).collect()
}

/// The hover (lyrics) source: the preferred one if present, else the highest
/// priority.
pub fn select_hover(preferred_id: Option<&str>, sources: &[SourceCandidate]) -> Option<String> {
    let preferred = preferred_id.map(str::to_owned);
    ordered_ids(sources, preferred.as_ref()).into_iter().next()
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DurationInput {
    /// Duration of the audio source that actually loaded, if any.
    pub selected_audio_duration_ms: Option<i64>,
    pub accompaniment: Vec<SourceCandidate>,
    pub display: Vec<DisplayCandidate>,
    pub display_mode: DisplayFilter,
}

pub const DEFAULT_DURATION_MS: i64 = 3 * 60 * 1_000;

/// The authoritative duration: the selected audio source, then the first
/// accompaniment by priority, then the display selected under the current
/// mode, then three minutes.
pub fn resolve_duration(input: &DurationInput) -> i64 {
    if let Some(duration) = input.selected_audio_duration_ms {
        return duration;
    }
    let accompaniment = input
        .accompaniment
        .iter()
        .min_by_key(|source| source.priority)
        .and_then(|source| source.duration_ms);
    if let Some(duration) = accompaniment {
        return duration;
    }
    let display = match input.display_mode {
        DisplayFilter::Disabled | DisplayFilter::Hidden => None,
        mode => input
            .display
            .iter()
            .filter(|source| mode != DisplayFilter::ImageOnly || source.kind == DisplayKind::Image)
            .min_by_key(|source| source.priority)
            .and_then(|source| source.duration_ms),
    };
    display.unwrap_or(DEFAULT_DURATION_MS)
}

/// True when the audio source is the displayed video's own track.
pub fn is_linked_audio(linked_video_source_id: Option<&str>, display_id: Option<&str>) -> bool {
    match (linked_video_source_id, display_id) {
        (Some(linked), Some(display)) => linked == display,
        _ => false,
    }
}

// ---------------------------------------------------------------------------
// Session: completion / advance
// ---------------------------------------------------------------------------

/// Queue playback mode (the app's `PlaybackMode`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PlaybackMode {
    Sequential,
    RepeatAll,
    RepeatOne,
    Random,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AdvanceInput {
    pub mode: PlaybackMode,
    /// `-1` (or out of range) means there is no current item.
    pub current_index: i64,
    pub queue_len: i64,
    /// Uniform roll in `[0, queue_len - 2]` for random mode. The policy maps it
    /// to an index that is never the current one.
    pub random_roll: Option<i64>,
}

/// The queue index to play after the current song completes, or `None` to
/// stop (sequential end, empty queue, or a missing random roll).
pub fn advance(input: &AdvanceInput) -> Option<i64> {
    let len = input.queue_len;
    if len <= 0 {
        return None;
    }
    let current = input.current_index;
    let has_current = current >= 0 && current < len;

    match input.mode {
        PlaybackMode::Sequential => {
            let next = if has_current { current + 1 } else { 0 };
            (next < len).then_some(next)
        }
        PlaybackMode::RepeatAll => Some(if has_current { (current + 1) % len } else { 0 }),
        PlaybackMode::RepeatOne => Some(if has_current { current } else { 0 }),
        PlaybackMode::Random => {
            if len == 1 {
                return Some(0);
            }
            let roll = input.random_roll?.clamp(0, len - 2);
            if !has_current {
                return Some(roll);
            }
            Some(if roll >= current { roll + 1 } else { roll })
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn audio(uri: Option<&str>, linked: bool, offset_ms: i64) -> AudioSourceRef {
        AudioSourceRef {
            uri: uri.map(str::to_owned),
            linked,
            offset_ms,
        }
    }

    #[test]
    fn no_video_gives_the_audio_player_the_clock() {
        let decision = route(&RouteInput {
            has_video: false,
            video_offset_ms: 0,
            audio: Some(audio(Some("/song.flac"), false, 2_000)),
        });
        assert_eq!(decision.owner, RouteOwner::AudioPlayer);
        assert_eq!(decision.external_audio_uri, None);
        assert_eq!(decision.audio_delay_ms, 0);
        assert_eq!(decision.timeline_offset_ms, 2_000);
        assert!(!decision.duration_from_video);
    }

    #[test]
    fn a_video_with_no_audio_source_uses_its_own_track() {
        let decision = route(&RouteInput {
            has_video: true,
            video_offset_ms: -7_000,
            audio: None,
        });
        assert_eq!(decision.owner, RouteOwner::Video);
        assert_eq!(decision.external_audio_uri, None);
        assert_eq!(decision.audio_delay_ms, 0);
        assert_eq!(decision.timeline_offset_ms, 0);
        assert!(decision.duration_from_video);
    }

    #[test]
    fn linked_audio_is_the_video_s_embedded_track() {
        let decision = route(&RouteInput {
            has_video: true,
            video_offset_ms: -7_000,
            audio: Some(audio(Some("/movie.mp4"), true, 0)),
        });
        assert_eq!(decision.owner, RouteOwner::Video);
        assert_eq!(decision.external_audio_uri, None);
        assert_eq!(decision.audio_delay_ms, 0);
        assert_eq!(decision.timeline_offset_ms, 0);
        assert!(decision.duration_from_video);
    }

    #[test]
    fn a_separate_audio_file_is_hosted_with_the_alignment_delay() {
        // Video skipped 7 s of intro; the audio variant is 500 ms ahead of the
        // authoritative timeline. delay = audio_offset - video_offset.
        let decision = route(&RouteInput {
            has_video: true,
            video_offset_ms: -7_000,
            audio: Some(audio(Some("/song.flac"), false, 500)),
        });
        assert_eq!(decision.owner, RouteOwner::Video);
        assert_eq!(decision.external_audio_uri.as_deref(), Some("/song.flac"));
        assert_eq!(decision.audio_delay_ms, 7_500);
        assert_eq!(decision.timeline_offset_ms, -7_000);
        assert!(!decision.duration_from_video);
    }

    #[test]
    fn an_unusable_audio_origin_falls_back_to_the_audio_player() {
        let decision = route(&RouteInput {
            has_video: true,
            video_offset_ms: -7_000,
            audio: Some(audio(None, false, 1_000)),
        });
        assert_eq!(decision.owner, RouteOwner::AudioPlayer);
        assert_eq!(decision.audio_delay_ms, 0);
        assert_eq!(decision.timeline_offset_ms, 1_000);
        assert!(!decision.duration_from_video);
    }

    #[test]
    fn song_position_maps_the_owner_clock_and_clamps_at_zero() {
        assert_eq!(song_position(10_000, -7_000), 3_000);
        assert_eq!(song_position(1_000, -7_000), 0);
        assert_eq!(song_position(10_000, 0), 10_000);
    }

    #[test]
    fn seek_targets_apply_each_source_offset() {
        let targets = seek_targets(10_000, true, -7_000, 500);
        assert_eq!(targets.video_ms, Some(17_000));
        assert_eq!(targets.audio_ms, Some(9_500));

        let no_video = seek_targets(10_000, false, 0, 500);
        assert_eq!(no_video.video_ms, None);
        assert_eq!(no_video.audio_ms, Some(9_500));

        let clamped = seek_targets(1_000, true, 5_000, 5_000);
        assert_eq!(clamped.video_ms, Some(0));
        assert_eq!(clamped.audio_ms, Some(0));
    }

    fn candidate(id: &str, priority: i64, duration_ms: Option<i64>) -> SourceCandidate {
        SourceCandidate {
            id: id.to_owned(),
            priority,
            duration_ms,
        }
    }

    fn display_candidate(
        id: &str,
        priority: i64,
        kind: DisplayKind,
        duration_ms: Option<i64>,
    ) -> DisplayCandidate {
        DisplayCandidate {
            id: id.to_owned(),
            priority,
            duration_ms,
            kind,
        }
    }

    fn audio_input(primary: AudioMode, cross_mode_fallback: bool) -> AudioSelectionInput {
        AudioSelectionInput {
            preferred_mode: primary,
            preferred_audio_source_id: None,
            preferred_accompaniment_source_id: None,
            audio: vec![
                candidate("a2", 2, None),
                candidate("a1", 1, None),
                candidate("a3", 3, None),
            ],
            accompaniment: vec![candidate("k2", 2, None), candidate("k1", 1, None)],
            cross_mode_fallback,
        }
    }

    #[test]
    fn audio_prefers_the_users_source_then_priority() {
        let mut input = audio_input(AudioMode::Original, true);
        input.preferred_audio_source_id = Some("a3".to_owned());
        let selection = select_audio(&input);
        assert_eq!(selection.primary_mode, AudioMode::Original);
        assert_eq!(selection.primary, vec!["a3", "a1", "a2"]);
        assert_eq!(selection.fallback_mode, AudioMode::Accompaniment);
        assert_eq!(selection.fallback, vec!["k1", "k2"]);
    }

    #[test]
    fn audio_falls_back_to_the_other_mode_as_ordered_candidates() {
        let input = audio_input(AudioMode::Accompaniment, true);
        let selection = select_audio(&input);
        assert_eq!(selection.primary, vec!["k1", "k2"]);
        assert_eq!(selection.fallback, vec!["a1", "a2", "a3"]);
    }

    #[test]
    fn audio_fallback_is_off_when_not_requested() {
        let selection = select_audio(&audio_input(AudioMode::Accompaniment, false));
        assert_eq!(selection.primary, vec!["k1", "k2"]);
        assert!(selection.fallback.is_empty());
    }

    #[test]
    fn an_unknown_preferred_audio_id_is_ignored() {
        let mut input = audio_input(AudioMode::Original, true);
        input.preferred_audio_source_id = Some("missing".to_owned());
        assert_eq!(select_audio(&input).primary, vec!["a1", "a2", "a3"]);
    }

    #[test]
    fn display_filters_by_mode_and_puts_the_preferred_source_first() {
        let input = DisplaySelectionInput {
            mode: DisplayFilter::Enabled,
            preferred_id: Some("v2".to_owned()),
            sources: vec![
                display_candidate("v1", 1, DisplayKind::Video, None),
                display_candidate("v2", 2, DisplayKind::Video, None),
                display_candidate("p1", 3, DisplayKind::Image, None),
            ],
        };
        assert_eq!(select_display(&input), vec!["v2", "v1", "p1"]);

        let image_only = DisplaySelectionInput {
            mode: DisplayFilter::ImageOnly,
            preferred_id: Some("v2".to_owned()),
            ..input.clone()
        };
        assert_eq!(select_display(&image_only), vec!["p1"]);

        for mode in [DisplayFilter::Disabled, DisplayFilter::Hidden] {
            let hidden = DisplaySelectionInput {
                mode,
                ..input.clone()
            };
            assert!(select_display(&hidden).is_empty());
        }
    }

    #[test]
    fn hover_prefers_the_users_lyrics_else_priority() {
        let sources = vec![candidate("h2", 2, None), candidate("h1", 1, None)];
        assert_eq!(select_hover(Some("h2"), &sources), Some("h2".to_owned()));
        assert_eq!(
            select_hover(Some("missing"), &sources),
            Some("h1".to_owned())
        );
        assert_eq!(select_hover(None, &sources), Some("h1".to_owned()));
        assert_eq!(select_hover(None, &[]), None);
    }

    #[test]
    fn duration_prefers_the_loaded_audio_then_accompaniment_then_display() {
        let accompaniment = vec![
            candidate("k2", 2, Some(222_000)),
            candidate("k1", 1, Some(111_000)),
        ];
        let display = vec![display_candidate(
            "v1",
            1,
            DisplayKind::Video,
            Some(333_000),
        )];
        let base = DurationInput {
            selected_audio_duration_ms: Some(99_000),
            accompaniment: accompaniment.clone(),
            display: display.clone(),
            display_mode: DisplayFilter::Enabled,
        };
        assert_eq!(resolve_duration(&base), 99_000);

        let no_audio = DurationInput {
            selected_audio_duration_ms: None,
            ..base.clone()
        };
        assert_eq!(resolve_duration(&no_audio), 111_000);

        let no_accompaniment = DurationInput {
            selected_audio_duration_ms: None,
            accompaniment: vec![],
            ..base.clone()
        };
        assert_eq!(resolve_duration(&no_accompaniment), 333_000);

        let image_only = DurationInput {
            selected_audio_duration_ms: None,
            accompaniment: vec![],
            display_mode: DisplayFilter::ImageOnly,
            ..base.clone()
        };
        assert_eq!(resolve_duration(&image_only), DEFAULT_DURATION_MS);

        let disabled = DurationInput {
            selected_audio_duration_ms: None,
            accompaniment: vec![],
            display_mode: DisplayFilter::Disabled,
            ..base
        };
        assert_eq!(resolve_duration(&disabled), DEFAULT_DURATION_MS);
    }

    #[test]
    fn linked_audio_matches_only_the_displayed_video() {
        assert!(is_linked_audio(Some("v1"), Some("v1")));
        assert!(!is_linked_audio(Some("v1"), Some("v2")));
        assert!(!is_linked_audio(Some("v1"), None));
        assert!(!is_linked_audio(None, Some("v1")));
    }

    fn advance_input(
        mode: PlaybackMode,
        current_index: i64,
        queue_len: i64,
        random_roll: Option<i64>,
    ) -> AdvanceInput {
        AdvanceInput {
            mode,
            current_index,
            queue_len,
            random_roll,
        }
    }

    #[test]
    fn sequential_advances_then_stops_at_the_end() {
        assert_eq!(
            advance(&advance_input(PlaybackMode::Sequential, 1, 3, None)),
            Some(2)
        );
        assert_eq!(
            advance(&advance_input(PlaybackMode::Sequential, 2, 3, None)),
            None
        );
        assert_eq!(
            advance(&advance_input(PlaybackMode::Sequential, -1, 3, None)),
            Some(0)
        );
        assert_eq!(
            advance(&advance_input(PlaybackMode::Sequential, 0, 0, None)),
            None
        );
    }

    #[test]
    fn repeat_all_wraps_and_repeat_one_holds_the_index() {
        assert_eq!(
            advance(&advance_input(PlaybackMode::RepeatAll, 2, 3, None)),
            Some(0)
        );
        assert_eq!(
            advance(&advance_input(PlaybackMode::RepeatAll, -1, 3, None)),
            Some(0)
        );
        assert_eq!(
            advance(&advance_input(PlaybackMode::RepeatOne, 1, 3, None)),
            Some(1)
        );
    }

    #[test]
    fn random_never_returns_the_current_index() {
        // len 4: rolls run 0..=2; current 1 maps 0→0, 1→2, 2→3.
        assert_eq!(
            advance(&advance_input(PlaybackMode::Random, 1, 4, Some(0))),
            Some(0)
        );
        assert_eq!(
            advance(&advance_input(PlaybackMode::Random, 1, 4, Some(1))),
            Some(2)
        );
        assert_eq!(
            advance(&advance_input(PlaybackMode::Random, 1, 4, Some(2))),
            Some(3)
        );
        // A single-item queue can only replay itself.
        assert_eq!(
            advance(&advance_input(PlaybackMode::Random, 0, 1, None)),
            Some(0)
        );
        // Missing roll is a defensive stop, not a wrong pick.
        assert_eq!(
            advance(&advance_input(PlaybackMode::Random, 0, 3, None)),
            None
        );
    }

    #[test]
    fn advance_clamps_an_out_of_range_current_index() {
        assert_eq!(
            advance(&advance_input(PlaybackMode::Sequential, 9, 3, None)),
            Some(0)
        );
        assert_eq!(
            advance(&advance_input(PlaybackMode::RepeatOne, 9, 3, None)),
            Some(0)
        );
    }
}
