use crate::error::LyricError;
use crate::model::*;
use crate::traits::LyricParser;
use chrono::Duration;
use nom::{
    branch::alt,
    bytes::complete::{tag, take_while1},
    character::complete::{char, digit1, space0},
    combinator::{map, map_res, opt},
    sequence::{delimited, preceded},
    IResult, Parser,
};
use regex::Regex;
use serde::Deserialize;
use std::collections::HashMap;
use std::sync::LazyLock;

/// Regex for inline timing/channel tags: `<[s1,s2] .5>` or `<.14>`.
static WORD_TAG_RE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"<(?:\[[^\]]*\]|[^>]*)>").expect("valid regex"));

pub struct BlrcParser;

impl LyricParser for BlrcParser {
    fn name(&self) -> &'static str {
        "blrc"
    }
    fn can_parse(&self, content: &str) -> bool {
        let trimmed = content.trim();
        if trimmed.starts_with("###") {
            return true;
        }
        // Headerless BLRC: detect lines like [channel | start] text or [start | dur] text
        // Distinguished from LRC by the `|` separator inside brackets
        trimmed.lines().any(|l| {
            let l = l.trim();
            if !l.starts_with('[') || l.starts_with("![") {
                return false;
            }
            // Check if there's a `|` before the closing `]`
            match l.find(']') {
                Some(end) => l[1..end].contains('|'),
                None => false,
            }
        })
    }
    fn parse(&self, content: &str) -> Result<LyricsDocument, LyricError> {
        parse_blrc(content)
    }
}

// ---- TOML header ----

#[derive(Deserialize, Default)]
struct BlrcHeader {
    meta: Option<BlrcMeta>,
    channels: Option<HashMap<String, BlrcChannelRaw>>,
}

#[derive(Deserialize, Default)]
#[allow(dead_code)]
struct BlrcMeta {
    title: Option<BlrcLocalized>,
    artist: Option<BlrcLocalized>,
    lyricist: Option<BlrcLocalized>,
    composer: Option<BlrcLocalized>,
}

#[derive(Deserialize)]
#[allow(dead_code)]
#[serde(untagged)]
enum BlrcLocalized {
    Simple(String),
    Full {
        display: Option<String>,
        content: String,
    },
}

impl BlrcLocalized {
    fn content(&self) -> &str {
        match self {
            Self::Simple(s) => s.as_str(),
            Self::Full { content, .. } => content.as_str(),
        }
    }
}

#[derive(Deserialize, Default)]
#[allow(dead_code)]
struct BlrcChannelRaw {
    name: Option<String>,
    lyrics: Option<LyricsColorRaw>,
}

#[derive(Deserialize, Default)]
#[allow(dead_code)]
struct LyricsColorRaw {
    #[serde(rename = "colorPending")]
    color_pending: Option<String>,
    #[serde(rename = "colorDone")]
    color_done: Option<String>,
}

// ---- Main parse ----

fn parse_blrc(content: &str) -> Result<LyricsDocument, LyricError> {
    let trimmed = content.trim();
    let (toml_str, body) = extract_toml_header(trimmed)?;
    let had_header = !toml_str.is_empty();
    let header: BlrcHeader = if toml_str.is_empty() {
        BlrcHeader::default()
    } else {
        toml::from_str(toml_str).map_err(LyricError::Toml)?
    };
    let metadata = build_blrc_metadata(&header);
    let channel_ids: Vec<String> = metadata.channels.iter().map(|c| c.id.clone()).collect();

    let mut lines = Vec::new();
    let mut breaks = Vec::new();

    for (line_num, raw_line) in body.lines().enumerate() {
        let line = raw_line.trim();
        if line.is_empty() || line.starts_with('#') || line.starts_with("//") {
            continue;
        }

        if line.starts_with("![") {
            let (_, ev) = parse_break_line(line).map_err(|_| LyricError::Syntax {
                line: line_num + 1,
                msg: "invalid break".into(),
            })?;
            breaks.push(ev);
            continue;
        }

        if line.starts_with('[') {
            let (_, l) =
                parse_lyric_line(line, &metadata, &channel_ids, !had_header).map_err(|_| {
                    LyricError::Syntax {
                        line: line_num + 1,
                        msg: "invalid lyric line".into(),
                    }
                })?;
            lines.push(l);
            continue;
        }

        return Err(LyricError::Syntax {
            line: line_num + 1,
            msg: format!("unexpected: {line}"),
        });
    }

    Ok(LyricsDocument {
        metadata,
        lines,
        breaks,
    })
}

fn extract_toml_header(content: &str) -> Result<(&str, &str), LyricError> {
    let marker = "###";
    let first = match content.find(marker) {
        Some(pos) => pos,
        None => {
            // No header — treat entire content as body with empty metadata
            return Ok(("", content.trim()));
        }
    };
    let after = &content[first + marker.len()..];
    let second = match after.find(marker) {
        Some(pos) => pos,
        None => {
            // Opening ### but no closing — treat as body with empty metadata
            return Ok(("", after.trim()));
        }
    };
    Ok((
        after[..second].trim(),
        after[second + marker.len()..].trim(),
    ))
}

// ---- Nom parsers ----

/// Parse a "raw" timestamp string to Duration
fn parse_timestamp(input: &str) -> IResult<&str, Duration> {
    alt((
        // .500 fractional seconds
        map_res(
            preceded(char('.'), digit1),
            |s: &str| -> Result<Duration, ()> {
                let d: i64 = s.parse().map_err(|_| ())?;
                let factor = 10_i64.pow(s.len() as u32);
                Ok(Duration::milliseconds(d * 1000 / factor))
            },
        ),
        // mm:ss.xxx or mm:ss
        map_res(
            (digit1, char(':'), parse_seconds_ms),
            |(mins, _, (secs, ms)): (&str, _, (i64, i64))| -> Result<Duration, ()> {
                let m: i64 = mins.parse().map_err(|_| ())?;
                Ok(Duration::milliseconds(m * 60_000 + secs * 1000 + ms))
            },
        ),
        // seconds (plain or with .ms)
        map_res(
            parse_seconds_ms,
            |(secs, ms): (i64, i64)| -> Result<Duration, ()> {
                Ok(Duration::milliseconds(secs * 1000 + ms))
            },
        ),
    ))
    .parse(input)
}

fn parse_seconds_ms(input: &str) -> IResult<&str, (i64, i64)> {
    let (input, secs_str) = digit1.parse(input)?;
    let secs: i64 = secs_str.parse().map_err(|_| {
        nom::Err::Error(nom::error::Error::new(input, nom::error::ErrorKind::Digit))
    })?;
    let (input, ms) = opt(preceded(char('.'), digit1)).parse(input)?;
    let ms: i64 = match ms {
        Some(s) => {
            let v: i64 = s.parse().unwrap_or(0);
            match s.len() {
                1 => v * 100,
                2 => v * 10,
                _ => v,
            }
        }
        None => 0,
    };
    Ok((input, (secs, ms)))
}

/// Parse a break line: ![start | end | type]
fn parse_break_line(input: &str) -> IResult<&str, BreakEvent> {
    let (input, _) = tag("![").parse(input)?;
    let (input, (start, _, end, _, break_type)) = (
        parse_timestamp,
        delimited(space0, tag("|"), space0),
        parse_timestamp,
        delimited(space0, tag("|"), space0),
        map(
            alt((tag("intro"), tag("bridge"), tag("outro"))),
            |s: &str| match s {
                "intro" => BreakType::Intro,
                "bridge" => BreakType::Bridge,
                _ => BreakType::Outro,
            },
        ),
    )
        .parse(input)?;
    let (input, _) = char(']').parse(input)?;
    Ok((
        input,
        BreakEvent {
            start,
            end,
            break_type,
        },
    ))
}

/// Parse a lyric line: [channel? | start | dur?] text
fn parse_lyric_line<'a>(
    input: &'a str,
    metadata: &'a LyricsMetadata,
    channel_ids: &'a [String],
    headerless: bool,
) -> IResult<&'a str, LyricLine> {
    let (remaining, _) = char('[').parse(input)?;

    // Parse first token: everything until ] or |
    let first_field = take_while1(|c: char| c != ']' && c != '|')
        .parse(remaining)?
        .1
        .trim();
    let input_after = &remaining[first_field.len()..];

    // Check if any comma-separated part is a known channel
    let chan_parts: Vec<&str> = first_field
        .split(',')
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .collect();
    let is_channel = if chan_parts.is_empty() {
        false
    } else if headerless {
        // Headerless mode: no channel definitions in file. Treat first field as
        // channel if it does NOT look like a timestamp.
        chan_parts.iter().all(|c| parse_timestamp(c).is_err())
    } else {
        chan_parts
            .iter()
            .all(|c| channel_ids.contains(&c.to_string()) || c == &"default")
    };

    let (channels, start, prescribed, text_input) = if is_channel {
        // Parse as: [channel | start | duration?] text
        let (input, _) = delimited(space0, char('|'), space0).parse(input_after)?;
        let (input, start) = parse_timestamp(input)?;
        let (input, prescribed) = opt(preceded(
            delimited(space0, char('|'), space0),
            alt((
                map(preceded(char('+'), parse_timestamp), |d| (true, d)),
                map(parse_timestamp, |d| (false, d)),
            )),
        ))
        .parse(input)?;
        let (input, _) = char(']').parse(input)?;
        let (input, _) = opt(char(' ')).parse(input)?;
        (
            chan_parts.iter().map(|s| s.to_string()).collect(),
            start,
            prescribed,
            input,
        )
    } else {
        // Parse as: [timestamp | duration?] text
        let (input, start) = parse_timestamp(remaining)?;
        let (input, prescribed) = opt(preceded(
            delimited(space0, char('|'), space0),
            alt((
                map(preceded(char('+'), parse_timestamp), |d| (true, d)),
                map(parse_timestamp, |d| (false, d)),
            )),
        ))
        .parse(input)?;
        let (input, _) = char(']').parse(input)?;
        let (input, _) = opt(char(' ')).parse(input)?;
        (vec![], start, prescribed, input)
    };

    let text = text_input.trim().to_string();
    let prescribed = prescribed.map(|(is_rel, d)| if is_rel { d } else { d - start });

    let (plain, words) = parse_word_timings(&text, metadata, channel_ids)
        .map_err(|_| nom::Err::Error(nom::error::Error::new("", nom::error::ErrorKind::Fail)))?;

    let words = distribute_remaining_time(words, prescribed);

    LyricLineResult {
        channels,
        start,
        prescribed,
        text: plain,
        words,
    }
    .into_lyric_line()
    .map(|l| ("", l))
    .map_err(|_| nom::Err::Error(nom::error::Error::new(input, nom::error::ErrorKind::Fail)))
}

struct LyricLineResult {
    channels: Vec<String>,
    start: Duration,
    prescribed: Option<Duration>,
    text: String,
    words: Vec<LyricWord>,
}

impl LyricLineResult {
    fn into_lyric_line(self) -> Result<LyricLine, ()> {
        let word_total: Duration = self.words.iter().map(|w| w.duration).sum();
        let has_zero_dur_words = self.words.iter().any(|w| w.duration <= Duration::zero());
        let duration = match self.prescribed {
            Some(pd) if word_total > pd => return Err(()), // conflict: words exceed prescribed
            Some(pd) => Some(pd),
            None if has_zero_dur_words => None, // zero-dur words → let renderer use gap to next line
            None if word_total > Duration::zero() => Some(word_total),
            None => None,
        };
        Ok(LyricLine {
            channels: self.channels,
            start: self.start,
            duration,
            text: self.text,
            words: self.words,
        })
    }
}

fn distribute_remaining_time(
    words: Vec<LyricWord>,
    prescribed: Option<Duration>,
) -> Vec<LyricWord> {
    // Filter out empty words with zero duration (pause-only segments).
    // Keep empty words with non-zero duration — they represent trailing pauses.
    let words: Vec<LyricWord> = words
        .into_iter()
        .filter(|w| !w.text.is_empty() || w.duration > Duration::zero())
        .collect();
    if words.is_empty() {
        return vec![];
    }

    let Some(pd) = prescribed else {
        // No prescribed duration — just compute rel_start from cumulative durations.
        let mut result = Vec::with_capacity(words.len());
        let mut rel = Duration::zero();
        for w in words {
            result.push(LyricWord {
                rel_start: rel,
                duration: w.duration,
                text: w.text,
                channels: w.channels,
            });
            rel = rel + w.duration;
        }
        return result;
    };

    let explicit: Duration = words.iter().map(|w| w.duration).sum();
    let zero_count = words
        .iter()
        .filter(|w| w.duration <= Duration::zero())
        .count();
    if explicit > pd {
        // Don't error — just don't distribute. Duration will be overridden below.
        // The LineResult handles the conflict.
    }
    let remaining = pd - explicit;
    if zero_count == 0 || remaining <= Duration::zero() {
        // No zero-duration words to distribute to; leave remaining as trailing pause
        let mut result = Vec::with_capacity(words.len());
        let mut rel = Duration::zero();
        for w in words {
            result.push(LyricWord {
                rel_start: rel,
                duration: w.duration,
                text: w.text,
                channels: w.channels,
            });
            rel = rel + w.duration;
        }
        return result;
    }
    let share =
        Duration::microseconds(remaining.num_microseconds().unwrap_or(0) / zero_count as i64);
    let mut result = Vec::with_capacity(words.len());
    let mut rel = Duration::zero();
    for w in words {
        let dur = if w.duration <= Duration::zero() {
            share
        } else {
            w.duration
        };
        result.push(LyricWord {
            rel_start: rel,
            duration: dur,
            text: w.text,
            channels: w.channels,
        });
        rel = rel + dur;
    }
    result
}

// ---- Per-word timing (with channel attribution support) ----

fn parse_word_timings(
    text: &str,
    metadata: &LyricsMetadata,
    channel_ids: &[String],
) -> Result<(String, Vec<LyricWord>), ()> {
    let plain = WORD_TAG_RE.replace_all(text, "").to_string();

    let chars: Vec<char> = text.chars().collect();
    let len = chars.len();
    let mut words: Vec<LyricWord> = Vec::new();
    let mut buf = String::new();
    let mut cur_dur = Duration::zero();
    let mut cur_ch: Vec<String> = vec![];
    let mut i = 0;

    while i < len {
        let ch = chars[i];

        // Tag encountered: push accumulated text, then parse tag state
        if ch == '<' {
            let word_text = buf.clone();
            buf.clear();

            let (tag_end, dur, channels) = parse_tag_content(&chars, i, metadata, channel_ids);

            // Push accumulated text as word (with PREVIOUS state)
            if !word_text.is_empty() || cur_dur > Duration::zero() || !cur_ch.is_empty() {
                words.push(LyricWord {
                    text: word_text.clone(),
                    rel_start: Duration::zero(),
                    duration: cur_dur,
                    channels: cur_ch.clone(),
                });
            }

            // Update state from tag
            if dur > Duration::zero() {
                cur_dur = dur;
            } else if !channels.is_empty() {
                // Channel-only switch: reset timing so following text gets remaining time
                cur_dur = Duration::zero();
            }
            if !channels.is_empty() {
                cur_ch = channels;
            }

            i = tag_end;
            continue;
        }

        buf.push(ch);
        i += 1;
    }

    // Trailing text
    if !buf.is_empty() || (!cur_ch.is_empty() && cur_dur > Duration::zero()) {
        words.push(LyricWord {
            text: buf.clone(),
            rel_start: Duration::zero(),
            duration: cur_dur,
            channels: cur_ch.clone(),
        });
    }

    Ok((plain, words))
}

/// Parse the content inside a <tag>: channel switch and/or timing.
/// Returns (position after tag>, timing_duration, channel_ids)
fn parse_tag_content(
    chars: &[char],
    start: usize,
    metadata: &LyricsMetadata,
    channel_ids: &[String],
) -> (usize, Duration, Vec<String>) {
    let len = chars.len();
    let mut i = start + 1; // skip '<'
    let mut channels: Vec<String> = vec![];
    let mut dur = Duration::zero();

    // Check for channel attribution: <[s1,s2]> or <[s1,s2] .5>
    if i < len && chars[i] == '[' {
        i += 1; // skip '['
        let mut chan_str = String::new();
        while i < len && chars[i] != ']' {
            chan_str.push(chars[i]);
            i += 1;
        }
        if i < len && chars[i] == ']' {
            i += 1;
        }
        channels = chan_str
            .split(',')
            .map(|s| s.trim().to_string())
            .filter(|c| !c.is_empty() && (channel_ids.contains(c) || metadata.channel_id_exists(c)))
            .collect();

        // Optional timing after channel: <[s1,s2] .5>
        if i < len && chars[i] != '>' {
            let mut time_str = String::new();
            while i < len && chars[i] != '>' {
                time_str.push(chars[i]);
                i += 1;
            }
            dur = crate::util::parse_timestamp(time_str.trim()).unwrap_or(Duration::zero());
        }
        if i < len && chars[i] == '>' {
            i += 1;
        }
        return (i, dur, channels);
    }

    // Plain timing tag: <2> or <.5>
    let mut tag_content = String::new();
    while i < len && chars[i] != '>' {
        tag_content.push(chars[i]);
        i += 1;
    }
    if i < len && chars[i] == '>' {
        i += 1;
    }
    dur = crate::util::parse_timestamp(tag_content.trim()).unwrap_or(Duration::zero());
    if dur <= Duration::zero() {
        dur = crate::util::parse_word_timing(&format!("<{}>", tag_content.trim()))
            .unwrap_or(Duration::zero());
    }
    (i, dur, vec![])
}

// ---- Metadata ----

fn build_blrc_metadata(header: &BlrcHeader) -> LyricsMetadata {
    let mut channels = Vec::new();
    if let Some(ref chans) = header.channels {
        for (id, raw) in chans {
            let cp = raw.lyrics.as_ref().and_then(|l| l.color_pending.clone());
            let cd = raw.lyrics.as_ref().and_then(|l| l.color_done.clone());
            channels.push(ChannelConfig {
                id: id.clone(),
                name: raw.name.clone(),
                color_pending: cp,
                color_done: cd,
            });
        }
    }
    if !channels.iter().any(|c| c.id == "default") {
        channels.push(ChannelConfig {
            id: "default".to_string(),
            name: None,
            color_pending: None,
            color_done: None,
        });
    }
    let meta = header.meta.as_ref();
    LyricsMetadata {
        title: meta
            .and_then(|m| m.title.as_ref())
            .map(|t| t.content().to_string()),
        artist: meta
            .and_then(|m| m.artist.as_ref())
            .map(|a| a.content().to_string()),
        album: None,
        lyricist: meta
            .and_then(|m| m.lyricist.as_ref())
            .map(|l| l.content().to_string()),
        composer: meta
            .and_then(|m| m.composer.as_ref())
            .map(|c| c.content().to_string()),
        offset: Duration::zero(),
        length: None,
        channels,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn simple_doc(content: &str) -> LyricsDocument {
        parse_blrc(content).unwrap()
    }

    #[test]
    fn parse_header() {
        let doc = simple_doc(
            "###
[meta]
title = { display = \"title\", content = \"Test Song\" }
artist = \"Artist Name\"
[channels.default]
[channels.s1]
name = \"Singer\"
###
[s1 | 10] hello",
        );
        assert_eq!(doc.metadata.title.as_deref(), Some("Test Song"));
        assert_eq!(doc.metadata.artist.as_deref(), Some("Artist Name"));
        assert_eq!(doc.metadata.channels.len(), 2);
    }

    #[test]
    fn parse_nom_timestamp() {
        assert_eq!(
            parse_timestamp(".500").unwrap().1,
            Duration::milliseconds(500)
        );
        assert_eq!(parse_timestamp("10").unwrap().1, Duration::seconds(10));
        assert_eq!(
            parse_timestamp("2:10").unwrap().1,
            Duration::milliseconds(130_000)
        );
        assert_eq!(
            parse_timestamp("2:10.5").unwrap().1,
            Duration::milliseconds(130_500)
        );
    }

    #[test]
    fn parse_implicit_end() {
        let doc = simple_doc("###\n[channels.s1]\n###\n[s1 | 10.0] Hello");
        let l = &doc.lines[0];
        assert_eq!(l.text, "Hello");
        assert_eq!(l.start, Duration::seconds(10));
        assert_eq!(l.channels, vec!["s1"]);
        assert_eq!(l.duration, None);
    }

    #[test]
    fn parse_relative_duration() {
        let doc = simple_doc("###\n[channels.s1]\n###\n[s1 | 12 | +5] Pad");
        assert_eq!(doc.lines[0].duration, Some(Duration::seconds(5)));
    }

    #[test]
    fn parse_end_time() {
        let doc = simple_doc("###\n[channels.s1]\n###\n[s1 | 10 | 15.5] End");
        assert_eq!(doc.lines[0].duration, Some(Duration::milliseconds(5500)));
    }

    #[test]
    fn parse_word_timings_forward() {
        let doc = simple_doc("###\n[channels.s1]\n###\n[s1 | 10 | +1] <.14> or<.34> maybe");
        let l = &doc.lines[0];
        assert!(l.words.iter().any(|w| w.text.trim() == "or"));
        assert!(l.words.iter().any(|w| w.text.trim() == "maybe"));
        assert_eq!(l.duration.unwrap().num_milliseconds(), 1000);
    }

    #[test]
    fn parse_fwd_tags() {
        let doc = simple_doc("###\n###\n[10 | +2] <.5> Hello World");
        let l = &doc.lines[0];
        assert!(l.words.len() >= 1);
        assert_eq!(l.duration.unwrap().num_milliseconds(), 2000);
    }

    #[test]
    fn parse_channel_fwd() {
        let doc =
            simple_doc("###\n[channels.s1]\n[channels.s2]\n###\n[s1 | 10] Hello <[s2]> World");
        let l = &doc.lines[0];
        assert!(l.words.len() >= 2);
        // Last word is " World" with s2 channel
        let last = l.words.last().unwrap();
        assert_eq!(last.channels, vec!["s2"]);
    }

    #[test]
    fn parse_channel_timing_fwd() {
        let doc = simple_doc(
            "###\n[channels.s1]\n[channels.s2]\n###\n[s1 | 10 | +3] Hello <[s2] .5> World",
        );
        let l = &doc.lines[0];
        assert!(l.words.len() >= 2);
        let last = l.words.last().unwrap();
        assert_eq!(last.channels, vec!["s2"]);
        assert_eq!(last.duration, Duration::milliseconds(500));
    }

    #[test]
    fn parse_break() {
        let doc = simple_doc("###\n[channels.s1]\n###\n![00:00 | 00:20 | intro]\n[s1 | 25] lyric");
        assert_eq!(doc.lines.len(), 1);
        assert_eq!(doc.breaks.len(), 1);
        assert_eq!(doc.breaks[0].break_type, BreakType::Intro);
    }

    #[test]
    fn parse_partial_timestamps() {
        let doc = simple_doc("###\n###\n[.500] ms\n[10] sec\n[2:10] minsec");
        assert_eq!(doc.lines[0].start, Duration::milliseconds(500));
        assert_eq!(doc.lines[1].start, Duration::seconds(10));
        assert_eq!(doc.lines[2].start, Duration::milliseconds(130_000));
    }

    #[test]
    fn parse_safety_override() {
        // Word total (1.5s) > prescribed (1.0s) → parse error
        let doc = parse_blrc("###\n[channels.s1]\n###\n[s1 | 18 | +1] <.5> a<.5> b<.5> c");
        assert!(doc.is_err());
    }

    #[test]
    fn parse_remaining_time_distribution() {
        let doc = simple_doc(
            "###
[channels.s1]
[channels.s2]
###
[s2 | 10 | +5.650] 是想对秋香说的情话，<.2><[s1]>是唐寅挥笔时的潇洒，",
        );
        let l = &doc.lines[0];
        assert!(l.words.len() >= 2);
        assert_eq!(l.duration, Some(Duration::milliseconds(5650)));
    }

    #[test]
    fn parse_mid_line_channel_attribution() {
        let doc = simple_doc(
            "###
[channels.s1]
[channels.s2]
###
[s1 | 10] Hello <[s2]> World<.5>",
        );
        let l = &doc.lines[0];
        assert!(l.words.len() >= 2);
        let last = l.words.last().unwrap();
        assert_eq!(last.channels, vec!["s2"]);
    }

    #[test]
    fn parse_multi_channel() {
        let doc = simple_doc(
            "###
[channels.s1]
[channels.s2]
###
[s1, s2 | 10] duet line",
        );
        assert_eq!(doc.lines[0].channels, vec!["s1", "s2"]);
    }

    #[test]
    fn parse_color_config() {
        let doc = simple_doc(
            "###
[channels.s1]
name = \"Tianyi\"
lyrics.colorPending = \"#6666CCFF\"
lyrics.colorDone = \"#66CCFFFF\"
###
[s1 | 10] test",
        );
        let ch = doc.metadata.channels.iter().find(|c| c.id == "s1").unwrap();
        assert_eq!(ch.color_pending.as_deref(), Some("#6666CCFF"));
        assert_eq!(ch.color_done.as_deref(), Some("#66CCFFFF"));
    }

    #[test]
    fn parse_headerless_with_channel() {
        let doc = simple_doc("[s1 | 10] Hello World");
        assert_eq!(doc.lines.len(), 1);
        assert_eq!(doc.lines[0].text, "Hello World");
        assert_eq!(doc.lines[0].start, Duration::seconds(10));
        assert_eq!(doc.lines[0].channels, vec!["s1"]);
    }

    #[test]
    fn parse_headerless_timestamp_only() {
        let doc = simple_doc("[10 | +2] Hello");
        assert_eq!(doc.lines.len(), 1);
        assert_eq!(doc.lines[0].text, "Hello");
        assert_eq!(doc.lines[0].start, Duration::seconds(10));
        assert_eq!(doc.lines[0].duration, Some(Duration::seconds(2)));
    }

    #[test]
    fn parse_headerless_with_word_timing() {
        let doc = simple_doc("[10] <.368>我<.450>会");
        assert_eq!(doc.lines.len(), 1);
        let l = &doc.lines[0];
        assert_eq!(l.words.len(), 2);
        assert_eq!(l.words[0].text, "我");
        assert_eq!(l.words[0].duration, Duration::milliseconds(368));
        assert_eq!(l.words[1].text, "会");
        assert_eq!(l.words[1].duration, Duration::milliseconds(450));
    }

    #[test]
    fn headerless_detect_format() {
        assert_eq!(
            crate::detect_format("[10 | +2] Hello"),
            Some("blrc".to_string())
        );
        assert_eq!(
            crate::detect_format("[s1 | 10] Hello"),
            Some("blrc".to_string())
        );
        // LRC should still be detected as lrc, not blrc
        assert_eq!(
            crate::detect_format("[00:10.00]Hello"),
            Some("lrc".to_string())
        );
    }
}
