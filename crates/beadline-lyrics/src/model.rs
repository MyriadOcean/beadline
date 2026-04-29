use chrono::Duration;

// ---- Top-level document ----

pub struct LyricsDocument {
    pub metadata: LyricsMetadata,
    pub lines: Vec<LyricLine>,
    pub breaks: Vec<BreakEvent>,
}

// ---- Lyric line ----

pub struct LyricLine {
    pub channel: Option<String>,
    pub start: Duration,
    pub duration: Option<Duration>,
    pub text: String,
    pub words: Vec<LyricWord>,
}

pub struct LyricWord {
    pub text: String,
    pub rel_start: Duration,
    pub duration: Duration,
}

// ---- Break event ----

pub struct BreakEvent {
    pub start: Duration,
    pub end: Duration,
    pub break_type: BreakType,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum BreakType {
    Intro,
    Bridge,
    Outro,
}

// ---- Metadata ----

pub struct LyricsMetadata {
    pub title: Option<String>,
    pub artist: Option<String>,
    pub album: Option<String>,
    pub lyricist: Option<String>,
    pub composer: Option<String>,
    pub offset: Duration,
    pub length: Option<Duration>,
    pub channels: Vec<ChannelConfig>,
}

pub struct ChannelConfig {
    pub id: String,
    pub name: Option<String>,
    pub color: String,
    pub color_pending: Option<String>,
    pub color_done: Option<String>,
}

impl LyricsMetadata {
    pub fn channel_id_exists(&self, id: &str) -> bool {
        id == "default" || self.channels.iter().any(|c| c.id == id)
    }
}

// Reference-returning methods hidden during FRB codegen to prevent
// FRB from treating ChannelConfig/LyricsMetadata as opaque types.
#[cfg(not(frb_expand))]
impl LyricsMetadata {
    pub fn default_channel_color() -> &'static str {
        "#FFFFFF"
    }

    pub fn get_channel(&self, id: &str) -> Option<&ChannelConfig> {
        self.channels.iter().find(|c| c.id == id)
    }
}
