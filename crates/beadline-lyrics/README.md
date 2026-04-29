# beadline-lyrics

Lyric parser crate for the Beadline music player. Provides a unified interface for parsing multiple lyric formats with a common output model.

## Supported Formats

| Format | Extension | Description |
|--------|-----------|-------------|
| LRC | .lrc | Standard LRC lyrics format |
| BLRC | .blrc | Beadline Lyric Resource — object-oriented lyric format with channels, breaks, and per-word karaoke timings |

## Usage

`
ust
use beadline_lyrics;

// Auto-detect format and parse
let doc = beadline_lyrics::parse_lyrics("[00:12.34]Hello
[00:15.00]World").unwrap();

// Explicit format
let doc = beadline_lyrics::parse_lyrics_with_format("...", "lrc").unwrap();

// Detect format only
let fmt = beadline_lyrics::detect_format("###\n###");
assert_eq!(fmt, Some("blrc".to_string()));
`

## Output Model

### LyricsDocument

The top-level result of parsing.

`
ust
pub struct LyricsDocument {
    pub metadata: LyricsMetadata,
    pub events: Vec<LyricEvent>,  // lines and breaks, in temporal order
}
`

### LyricEvent

`
ust
pub enum LyricEvent {
    Line(LyricLine),
    Break(BreakEvent),
}
`

### LyricLine

`
ust
pub struct LyricLine {
    pub channel: Option<String>,     // None = default channel
    pub start: Duration,             // absolute start time
    pub duration: Option<Duration>,  // computed duration
    pub text: String,                // display text (no timing markers)
    pub words: Vec<LyricWord>,       // per-word karaoke data
}

pub struct LyricWord {
    pub text: String,
    pub rel_start: Duration,    // relative start within the line
    pub duration: Duration,     // word duration
}
`

### BreakEvent (BLRC only)

`
ust
pub struct BreakEvent {
    pub start: Duration,
    pub end: Duration,
    pub break_type: BreakType,  // Intro | Bridge | Outro
}
`

### LyricsMetadata

`
ust
pub struct LyricsMetadata {
    pub title: Option<String>,
    pub artist: Option<String>,
    pub album: Option<String>,
    pub lyricist: Option<String>,
    pub composer: Option<String>,
    pub offset_ms: i64,
    pub duration_sec: Option<f64>,
    pub channels: Vec<ChannelConfig>,
}

pub struct ChannelConfig {
    pub id: String,
    pub name: Option<String>,
    pub color: String,
    pub color_pending: Option<String>,
    pub color_done: Option<String>,
}
`

---

# BLRC Specification (Beadline Lyric Resource)

BLRC is an object-oriented lyric format. Every lyric entry is an independent object with an explicit timeline, allowing for overlaps and complex metadata.

## 1. The Header (Metadata & Config)

The file must start with a TOML block delimited by ### markers.

```toml
###
[meta]
title = { display = "歌名", content = "Alcohol Makes People Crazy"}
artist = { display = "歌手", content = "Nalan Qingjing" }
lyricist = "青天纤云·纳兰清婧"
composer = "砖厂浪人"

[channels.default]
color = "#FFFFFF"

[channels.singer1]
name = "Luo Tianyi"
colorPending = "#66CCFF66"
colorDone = "#66CCFFFF"

[channels.bg]
name = "Backing"
color = "#AAAAAA"
###
```

### Meta fields

| Field | Type | Description |
|-------|------|-------------|
| 	itle | { display, content } or String | Song title |
| rtist | { display, content } or String | Artist name |
| lyricist | { display, content } or String | Lyrics author |
| composer | { display, content } or String | Composer |

For simple string values (no display/content object), the display label is determined by the application.

### Channels

Channels define text styling for different singers/voices. The default channel is used when no channel is specified.

| Field | Description |
|-------|-------------|
| 
ame | Display name for the channel |
| color | Base color. If set, colorPending and colorDone are ignored |
| colorPending | Color for lyrics not yet reached |
| colorDone | Color for lyrics already sung |

## 2. Line Syntax

`
[Channel? | Start | Duration/End?] Text
`

### Channel Inference

If the first field is not a recognized channel ID from the TOML header, the parser treats it as the **Start Timestamp** and assigns the line to the default channel.

### Timestamp Formats

| Format | Example | Value |
|--------|---------|-------|
| Partial (fractional seconds) | .500 | 500ms |
| Whole seconds | 10 | 10s |
| Minutes:Seconds | 2:10 | 130s |
| Minutes:Seconds.Fraction | 2:10.5 | 130.5s |
| Minutes:Seconds.Centiseconds | 2:10.50 | 130.5s |

### Duration / End Time

| Form | Example | Meaning |
|------|---------|---------|
| Relative | +5.5 | Line persists for 5.5 seconds from start |
| Absolute end | 15.5 | Line ends at 15.5 seconds |
| Omitted | _(none)_ | Line persists until own per-word timestamps finish, or until next lyric in same channel |

### Safety Override

If both a prescribed duration and per-word timestamps exist, the longer one wins:

`
[s1 | 18.0 | +1.0] extend<.5> logic<.5> system<.5>
`
Here the words total 1.5s, which overrides the prescribed +1.0s.

### Examples

`
# Implicit End (Duration is computed from words: 0.8s)
[s1 | 10.0] this<.2> is<.2> a<.2> test<.2>

# Relative Duration (5.0s, with optional word fill)
[s1 | 12.0 | +5.0] leave<.2> padding<.8>

# Absolute End Time (ends at 15.5s → duration 5.5s)
[s1 | 10 | 15.5] ends at 15.5
`

## 3. Break Indicator

For long instrumentals or intros, BLRC introduces the **Break Object**:

`
![Start | End | Type]
`

| Type | Description |
|------|-------------|
| intro | Beginning of track — allows skipping to first lyric |
| ridge | Middle instrumental — used for solo sections |
| outro | End of track — allows skipping to next song |

**Example:**

`
![00:00 | 00:20 | intro]
![01:30 | 01:50 | bridge]
`

## 4. Per-Word (Karaoke) Timing

Inside the text block, use < > to define the **relative duration** of the preceding word:

`
[s1 | 44.63 | +2.5] or<.14> maybe<.34> alcohol<.15> makes<.15>
`

- or starts at 44.63s, takes 140ms to fill
- maybe starts immediately after or, takes 340ms
- Per-word timings use the same timestamp format as line timestamps
