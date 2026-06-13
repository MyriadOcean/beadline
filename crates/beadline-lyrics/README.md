# beadline-lyrics

Lyric parser crate for the [Beadline](https://github.com/beadline/beadline) music player.
Provides a unified interface for parsing **LRC** and **BLRC** lyric formats into a common
output model, plus round-trip serialization to BLRC.

## Key Features

- **Auto-detect** format from content (`detect_format`)
- **Unified parsing** of LRC and BLRC into a shared `LyricsDocument` model
- **Per-word karaoke timing** with channel attribution (BLRC and interleaved LRC)
- **Break events** (intro, bridge, outro) for instrumental sections (BLRC)
- **Multi-channel** lyric lines with configurable styling metadata
- **Round-trip BLRC serialization** (`serialize`)
- **Extensible** via the `LyricParser` trait for custom formats

## Installation

Add to `Cargo.toml`:

```toml
[dependencies]
beadline-lyrics = { path = "../beadline-lyrics" }
```

**Dependencies:** `chrono`, `serde`, `thiserror`, `toml`, `regex`, `nom`

## Supported Formats

| Format  | Extension | Description                                                          |
|---------|-----------|----------------------------------------------------------------------|
| LRC     | `.lrc`    | Standard LRC lyrics format with timestamp-tagged lines; supports interleaved per-word (karaoke) timestamps via `[ts]word[ts]word...` syntax |
| BLRC    | `.blrc`   | Beadline Lyric Resource — structured format with channels, breaks, and per-word karaoke timings |

## Core API

All public items are re-exported from the crate root.

### Parsing Functions

```rust
use beadline_lyrics::{parse_lyrics, parse_lyrics_with_format, detect_format};

// Auto-detect format and parse
let doc = parse_lyrics("[00:12.34]Hello\n[00:15.00]World")?;

// Parse with explicit format hint ("lrc" or "blrc")
let doc = parse_lyrics_with_format(lrc_content, "lrc")?;

// Detect format without parsing — returns Some("lrc"), Some("blrc"), or None
let fmt = detect_format("###\n[meta]\ntitle = \"Song\"\n###");
assert_eq!(fmt, Some("blrc".to_string()));
```

### Serialization

```rust
use beadline_lyrics::serialize;

// Round-trip to BLRC format text
let blrc_output: String = serialize(&document);
```

Serialization produces a valid BLRC file with `###`-delimited TOML header, channel
configs, lyric lines, and break events. It does **not** support LRC output — only BLRC.

### LRC Multi-Timestamp Modes

LRC supports two styles of multi-timestamp lines:

**Prefix-style** (all timestamps before shared text) — produces multiple `LyricLine`
entries with the same text:

```rust
let doc = parse_lyrics("[00:01.00][00:02.00]Repeated text").unwrap();
assert_eq!(doc.lines.len(), 2); // two lines, same text
```

**Interleaved-style** (per-word/character karaoke timestamps) — produces one `LyricLine`
with populated `words`:

```rust
let doc = parse_lyrics("[00:13.02]我[00:13.44]会[00:13.89]告").unwrap();
assert_eq!(doc.lines.len(), 1);
assert_eq!(doc.lines[0].words.len(), 3); // per-character timing
```

Trailing empty timestamps (`[ts]word[ts]word[ts]`) provide an end boundary for the last
word — its duration is computed from the next segment's timestamp, not the next line.

### Error Handling

```rust
use beadline_lyrics::LyricError;

match parse_lyrics(content) {
    Ok(doc) => { /* use document */ }
    Err(LyricError::Toml(e))     => eprintln!("TOML header error: {e}"),
    Err(LyricError::InvalidTimestamp { ts, msg }) =>
        eprintln!("bad timestamp '{ts}': {msg}"),
    Err(LyricError::MissingField(field)) =>
        eprintln!("required field missing: {field}"),
    Err(LyricError::Syntax { line, msg }) =>
        eprintln!("syntax error at line {line}: {msg}"),
    Err(LyricError::Other(msg))  => eprintln!("{msg}"),
}
```

All errors are typed via the `LyricError` enum (derives `thiserror::Error` + `Debug`):

| Variant              | Description                                                       |
|----------------------|-------------------------------------------------------------------|
| `Toml`               | BLRC header block is not valid TOML                               |
| `InvalidTimestamp`   | A timestamp string could not be parsed (with context message)     |
| `MissingField`       | A required structural element is missing (e.g. `###` delimiters)  |
| `Syntax`             | Line-level parse error with line number                           |
| `Other`              | Unrecognized format or generic error                              |

## Output Model

All types are in `beadline_lyrics::model` (re-exported from crate root).

### LyricsDocument

```rust
pub struct LyricsDocument {
    pub metadata: LyricsMetadata,
    pub lines: Vec<LyricLine>,
    pub breaks: Vec<BreakEvent>,
}
```

Top-level parsed result. Aggregates metadata, timed lyric lines, and break/instrumental
events.

### LyricLine

```rust
pub struct LyricLine {
    pub channels: Vec<String>,       // channel IDs (empty = default channel)
    pub start: Duration,             // absolute start time
    pub duration: Option<Duration>,  // computed or prescribed duration
    pub text: String,                // display text (timing/channel tags stripped)
    pub words: Vec<LyricWord>,       // per-word karaoke segments
}

pub struct LyricWord {
    pub text: String,
    pub rel_start: Duration,         // relative start within the parent line
    pub duration: Duration,          // word duration
    pub channels: Vec<String>,       // per-word channel override (empty = inherit from line)
}
```

- `text` contains the plain lyric text. All timing tags (`<duration>`) and channel
  switch tags (`<[channel]>`) are stripped (BLRC). For interleaved LRC, each character
  or word segment is joined into the full line text.
- `words` is populated for BLRC content with per-word timing tags, and for
  interleaved LRC lines (`[ts]word[ts]word...`). Standard prefix-style LRC
  (`[ts1][ts2] Shared text`) produces empty words with multiple line entries.
- `duration` is computed from per-word timings or the next line's start time when not
  explicitly specified in the source format.

### BreakEvent

```rust
pub struct BreakEvent {
    pub start: Duration,
    pub end: Duration,
    pub break_type: BreakType,
}

pub enum BreakType {
    Intro,
    Bridge,
    Outro,
}
```

Represents instrumental-only sections of the track. `BreakType` derives `Debug`, `Clone`,
`Copy`, `PartialEq`, `Eq`.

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
    pub color_pending: Option<String>,  // future/upcoming text color
    pub color_done: Option<String>,     // current/past text color
}
```

#### Metadata Methods

```rust
impl LyricsMetadata {
    /// Check if a channel ID is recognized (including "default").
    /// Always available — not behind any cfg gate.
    pub fn channel_id_exists(&self, id: &str) -> bool;

    /// Look up a channel by ID. Excluded during flutter_rust_bridge codegen
    /// (guarded by `#[cfg(not(frb_expand))]`).
    pub fn get_channel(&self, id: &str) -> Option<&ChannelConfig>;
}

impl ChannelConfig {
    /// Resolve pending color, falling back to "#FFFFFF".
    /// Excluded during flutter_rust_bridge codegen.
    pub fn resolve_color_pending(&self) -> &str;

    /// Resolve done color, falling back to "#FFFFFF".
    /// Excluded during flutter_rust_bridge codegen.
    pub fn resolve_color_done(&self) -> &str;
}
```

**Note on `frb_expand`:** The `get_channel`, `resolve_color_pending`, and
`resolve_color_done` methods are excluded when the `frb_expand` cfg flag is set
(used by `flutter_rust_bridge` code generation). These methods are available in
Rust-only and test contexts.

## Extensibility

The `LyricParser` trait allows implementing custom format parsers:

```rust
pub trait LyricParser: Send + Sync {
    fn name(&self) -> &'static str;
    fn can_parse(&self, content: &str) -> bool;
    fn parse(&self, content: &str) -> Result<LyricsDocument, LyricError>;
}
```

Built-in implementations: `LrcParser` and `BlrcParser` (both in `beadline_lyrics::parser`).

## Workspace Context

This crate is a core component of the Beadline workspace. It is consumed by:

- **`crates/ffi_beadline`** — the Flutter Rust Bridge FFI wrapper that exposes the
  parsing API to the Dart/Flutter frontend layer

It has no dependency on Flutter or any frontend code.

---

# BLRC Specification (Beadline Lyric Resource)

BLRC is an object-oriented lyric format. Every lyric entry is an independent object
with an explicit timeline, allowing for overlapping lines and per-word metadata.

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

| Field      | Type                             | Description  |
|------------|----------------------------------|--------------|
| `title`    | String or `{ display, content }` | Song title   |
| `artist`   | String or `{ display, content }` | Artist name  |
| `lyricist` | String or `{ display, content }` | Lyrics author|
| `composer` | String or `{ display, content }` | Composer     |

For simple string values, the display label is determined by the application.

### Channels

Channels define text styling for different singers/voices. The `default` channel is used
when no channel is specified.

| Field                     | Description                                         |
|---------------------------|-----------------------------------------------------|
| `name`                    | Display name for the channel                        |
| `lyrics.colorPending`     | Color for lyrics not yet reached (future/upcoming)  |
| `lyrics.colorDone`        | Color for lyrics already sung (current/active)      |

**Compound channels**: A channel named `"s1,s2"` (comma-separated IDs) provides a single
color override for lines assigned to both channels simultaneously. When a line has
`[s1, s2 | ...]`, the parser first checks for a compound channel `"s1,s2"`, then falls
back to blending individual channel colors.

## 2. Line Syntax

```
[Channel? | Start | Duration/End?] Text
```

### Multi-Channel Support

Multiple channels may be assigned to a single line using comma separation:

```
[s1, s2 | 10.0] Duet lyric line
```

Channels are commutative (order independent). Lines without channel specification
default to the `default` channel.

### Channel Inference

If the first field is not a recognized channel ID, the parser treats it as the
**Start Timestamp** and assigns the line to the default channel.

### Timestamp Formats

| Format                       | Example   | Value |
|------------------------------|-----------|-------|
| Fractional seconds           | `.500`    | 500ms |
| Whole seconds                | `10`      | 10s   |
| Minutes:Seconds              | `2:10`    | 130s  |
| Minutes:Seconds.Milliseconds | `2:10.5`  | 130.5s|

### Duration / End Time

| Form       | Example | Meaning                                |
|------------|---------|----------------------------------------|
| Relative   | `+5.5`  | Line duration of 5.5 seconds           |
| Abs. end   | `15.5`  | Line ends at 15.5 seconds              |
| Omitted    | _(none)_| Inferred from per-word timings or next line |

### Duration Conflict

If the sum of explicit per-word durations exceeds the prescribed line duration, it is
a **parse error**. The parser does not silently override.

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

| Type     | Description                                                   |
|----------|---------------------------------------------------------------|
| `intro`  | Beginning of track — allows skipping to first lyric           |
| `bridge` | Middle instrumental — used for solo sections                  |
| `outro`  | End of track — allows skipping to next song                   |

**Example:**

```blrc
![00:00 | 00:20 | intro]
![01:30 | 01:50 | bridge]
```

## 4. Per-Word Timing & Channel Attribution

Tags are **forward-looking** — they apply to the text that FOLLOWS the tag until the
next tag or end of line.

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
channel-only switches — the following text gets the remaining line duration.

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
