use chrono::Duration;

// ---- Top-level document ----

#[derive(Debug)]
pub struct LyricsDocument {
    pub metadata: LyricsMetadata,
    pub lines: Vec<LyricLine>,
    pub breaks: Vec<BreakEvent>,
}

// ---- Lyric line ----

#[derive(Debug)]
pub struct LyricLine {
    /// Channel IDs for this line. Empty = default channel.
    pub channels: Vec<String>,
    pub start: Duration,
    pub duration: Option<Duration>,
    pub text: String,
    pub words: Vec<LyricWord>,
}

#[derive(Debug)]
pub struct LyricWord {
    pub text: String,
    pub rel_start: Duration,
    pub duration: Duration,
    /// Channels for this word (mid-line attribution). Empty = inherit from line.
    pub channels: Vec<String>,
}

// ---- Break event ----

#[derive(Debug)]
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

#[derive(Debug)]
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

#[derive(Debug)]
pub struct ChannelConfig {
    pub id: String,
    pub name: Option<String>,
    /// Pending (future) color.
    pub color_pending: Option<String>,
    /// Done (past/active) color.
    pub color_done: Option<String>,
}

impl LyricsMetadata {
    pub fn channel_id_exists(&self, id: &str) -> bool {
        id == "default" || self.channels.iter().any(|c| c.id == id)
    }
}

#[cfg(not(frb_expand))]
impl LyricsMetadata {
    pub fn get_channel(&self, id: &str) -> Option<&ChannelConfig> {
        self.channels.iter().find(|c| c.id == id)
    }
}

#[cfg(not(frb_expand))]
impl ChannelConfig {
    pub fn resolve_color_pending(&self) -> &str {
        self.color_pending.as_deref().unwrap_or("#FFFFFF")
    }

    pub fn resolve_color_done(&self) -> &str {
        self.color_done.as_deref().unwrap_or("#FFFFFF")
    }
}
