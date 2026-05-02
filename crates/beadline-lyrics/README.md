# beadline-lyrics

Lyric parser crate for the Beadline music player. Provides a unified interface for parsing LRC and BLRC lyric formats with a common output model.

## Supported Formats

| Format | Extension | Description |
|--------|-----------|-------------|
| LRC | `.lrc` | Standard LRC lyrics format |
| BLRC | `.blrc` | Beadline Lyric Resource -- object-oriented lyric format with channels, breaks, and per-word karaoke timings |

## Usage

```rust
use beadline_lyrics;

// Auto-detect format and parse
let doc = beadline_lyrics::parse_lyrics("[00:12.34]Hello\n[00:15.00]World").unwrap();

// Explicit format
let doc = beadline_lyrics::parse_lyrics_with_format("...", "lrc").unwrap();

// Detect format only
let fmt = beadline_lyrics::detect_format("###\n###");
assert_eq!(fmt, Some("blrc".to_string()));
```

## Output Model

### LyricsDocument

```rust
pub struct LyricsDocument {
    pub metadata: LyricsMetadata,
    pub lines: Vec<LyricLine>,
    pub breaks: Vec<BreakEvent>,
}
```

### LyricLine

```rust
pub struct LyricLine {
    pub channels: Vec<String>,       // multiple channels per line (empty = default)
    pub start: Duration,             // absolute start time
    pub duration: Option<Duration>,  // computed duration
    pub text: String,                // display text (timing tags removed)
    pub words: Vec<LyricWord>,       // per-word segments
}

pub struct LyricWord {
    pub text: String,
    pub rel_start: Duration,         // relative start within the line
    pub duration: Duration,          // word duration
    pub channels: Vec<String>,       // per-word channel override
}
```

### BreakEvent

```rust
pub struct BreakEvent {
    pub start: Duration,
    pub end: Duration,
    pub break_type: BreakType,  // Intro | Bridge | Outro
}
```

### LyricsMetadata

```rust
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
    pub color_pending: Option<String>,  // pending (future) color
    pub color_done: Option<String>,     // done (active) color
}
```

---

# BLRC Specification (Beadline Lyric Resource)

BLRC is an object-oriented lyric format. Every lyric entry is an independent object with an explicit timeline, allowing for overlaps and complex metadata.

## 1. The Header

The file must start with a TOML block delimited by `###` markers.

```toml
###
[meta]
title = { display = "歌名", content = "Alcohol Makes People Crazy" }
artist = { display = "歌手", content = "Nalan Qingjing" }
lyricist = "青天纤云·纳兰清婧"
composer = "砖厂浪人"

[channels.default]

[channels.s1]
name = "Luo Tianyi"
lyrics.colorPending = "#6666CCFF"
lyrics.colorDone = "#FF66CCFF"

[channels.s2]
name = "Yue Zhengling"
lyrics.colorPending = "#66EE0000"
lyrics.colorDone = "#EE0000"

[channels."s1,s2"]
name = "Duet"
lyrics.colorDone = "#FF8800"
###
```

### Meta Fields

| Field | Type | Description |
|-------|------|-------------|
| `title` | String or `{ display, content }` | Song title |
| `artist` | String or `{ display, content }` | Artist name |
| `lyricist` | String or `{ display, content }` | Lyrics author |
| `composer` | String or `{ display, content }` | Composer |

For simple string values, the display label is determined by the application.

### Channels

Channels define text styling for different singers/voices. The `default` channel is used when no channel is specified.

| Field | Description |
|-------|-------------|
| `name` | Display name for the channel |
| `lyrics.colorPending` | Color for lyrics not yet reached (future/upcoming text) |
| `lyrics.colorDone` | Color for lyrics already sung (current/active text) |

**Compound channels**: A channel named `"s1,s2"` (comma-separated IDs) provides a single color override for lines assigned to both channels simultaneously. When a line has `[s1, s2 | ...]`, the parser first checks for a compound channel `"s1,s2"`, then falls back to blending individual channel colors.

## 2. Line Syntax

```
[Channel? | Start | Duration/End?] Text
```

### Multi-Channel Support

Multiple channels may be assigned to a single line using comma separation:

```
[s1, s2 | 10.0] Duet lyric line
```

Channels are commutative (order independent). Lines without channel specification default to the `default` channel.

### Channel Inference

If the first field is not a recognized channel ID, the parser treats it as the **Start Timestamp** and assigns the line to the default channel.

### Timestamp Formats

| Format | Example | Value |
|--------|---------|-------|
| Fractional seconds | `.500` | 500ms |
| Whole seconds | `10` | 10s |
| Minutes:Seconds | `2:10` | 130s |
| Minutes:Seconds.Milliseconds | `2:10.5` | 130.5s |

### Duration / End Time

| Form | Example | Meaning |
|------|---------|---------|
| Relative | `+5.5` | Line duration of 5.5 seconds |
| Absolute end | `15.5` | Line ends at 15.5 seconds |
| Omitted | _(none)_ | Duration from per-word timings or next line |

### Duration Conflict

If the sum of explicit per-word durations exceeds the prescribed line duration, it is a **parse error**. The parser does not silently override.

### Examples

```blrc
# Implicit end (no duration set)
[s1 | 10.0] Hello World

# Relative duration
[s1 | 12.0 | +5.0] This line lasts 5 seconds

# Multi-channel duet
[s1, s2 | 24.5] Both singers together

# Absolute end time
[s1 | 10 | 15.5] Ends at 15.5 seconds
```

## 3. Break Indicator

For long instrumentals or intros, BLRC introduces the **Break Object**:

```
![Start | End | Type]
```

| Type | Description |
|------|-------------|
| `intro` | Beginning of track -- allows skipping to first lyric |
| `bridge` | Middle instrumental -- used for solo sections |
| `outro` | End of track -- allows skipping to next song |

**Example:**

```blrc
![00:00 | 00:20 | intro]
![01:30 | 01:50 | bridge]
```

## 4. Per-Word Timing & Channel Attribution

Tags are **forward-looking** -- they apply to the text that FOLLOWS the tag until the next tag or end of line.

### Timing Tags

`<duration>` sets the timing for the following text segment.

```blrc
[s1 | 10.0] <.5>Hello<.3> World
```
- `Hello` lasts 0.5 seconds (from `<.5>`)
- ` World` lasts 0.3 seconds (from `<.3>`)

Text before the first tag (or after a channel-only switch) gets the **remaining**
line duration distributed to it:
```blrc
[s1 | 0:00 | +5] <.5>Hello World
```
- `Hello World` lasts 0.5 seconds (from `<.5>`)
- Remaining 4.5 seconds are trailing pause

### Channel Switch Tags

`<[channel]>` switches the channel for the following text. **Timing resets** across
channel-only switches -- the following text gets the remaining line duration.

```blrc
[s2 | 10.0] Hello <[s1]> World
```
- `Hello ` is in s2 channel
- `World` is in s1 channel (gets remaining time)

### Combined Tags

Channel and timing may be combined: `<[channel] timing>`

```blrc
[s2 | 10.0 | +3] Hello <[s1] .5> World
```
- `Hello ` is in s2 channel (gets remaining time: 3 - 0.5 = 2.5s)
- `World` is in s1 channel, lasts 0.5 seconds

### Consecutive Tags

Empty text between consecutive tags creates a pause:

```blrc
<2><.5>Hello World
```
- Empty pause lasts 2 seconds (from `<2>`)
- `Hello World` lasts 0.5 seconds (from `<.5>`)

### Examples

```blrc
# Per-word fill with channel switch
[s2 | 0:59.280 | +5.650] <1>first segment<.2> <[s1]>second segment

# Multiple per-word timings
<.5>one character<.2>next<.2>next<.2> <[s1]>.5>now in s1 channel

# Channel switch with timing
Hello <[s2] .5> World    -- World is s2 and lasts .5s
```
