use crate::error::LyricError;
use crate::model::*;
use crate::traits::LyricParser;
use crate::util::{parse_timestamp, parse_word_timing};
use chrono::Duration;
use regex::Regex;
use serde::Deserialize;
use std::collections::HashMap;

pub struct BlrcParser;

impl LyricParser for BlrcParser {
    fn name(&self) -> &'static str { "blrc" }
    fn can_parse(&self, content: &str) -> bool { content.trim().starts_with("###") }
    fn parse(&self, content: &str) -> Result<LyricsDocument, LyricError> { parse_blrc(content) }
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
    Full { display: Option<String>, content: String },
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
    let header: BlrcHeader = toml::from_str(toml_str).map_err(LyricError::Toml)?;
    let metadata = build_blrc_metadata(&header);
    let channel_ids: Vec<String> = metadata.channels.iter().map(|c| c.id.clone()).collect();

    let mut lines: Vec<LyricLine> = Vec::new();
    let mut breaks: Vec<BreakEvent> = Vec::new();

    for (line_num, raw_line) in body.lines().enumerate() {
        let line = raw_line.trim();
        if line.is_empty() || line.starts_with('#') || line.starts_with("//") {
            continue;
        }
        if line.starts_with("![") {
            breaks.push(parse_break(line, line_num)?);
            continue;
        }
        if line.starts_with('[') {
            lines.push(parse_lyric_line(line, line_num, &metadata, &channel_ids)?);
            continue;
        }
        return Err(LyricError::Syntax { line: line_num + 1, msg: format!("unexpected: {line}") });
    }
    Ok(LyricsDocument { metadata, lines, breaks })
}

fn extract_toml_header(content: &str) -> Result<(&str, &str), LyricError> {
    let marker = "###";
    let first = content.find(marker).ok_or(LyricError::MissingField("opening ###"))?;
    let after = &content[first + marker.len()..];
    let second = after.find(marker).ok_or(LyricError::MissingField("closing ###"))?;
    Ok((after[..second].trim(), after[second + marker.len()..].trim()))
}

// ---- Break ----

fn parse_break(line: &str, line_num: usize) -> Result<BreakEvent, LyricError> {
    let inner = line.trim_start_matches("![").trim_end_matches(']').trim();
    let parts: Vec<&str> = inner.split('|').map(|s| s.trim()).collect();
    if parts.len() < 3 {
        return Err(LyricError::Syntax { line: line_num + 1, msg: "break needs Start | End | Type".into() });
    }
    let start = parse_timestamp(parts[0]).map_err(|e| LyricError::Syntax { line: line_num + 1, msg: format!("break start: {e}") })?;
    let end = parse_timestamp(parts[1]).map_err(|e| LyricError::Syntax { line: line_num + 1, msg: format!("break end: {e}") })?;
    let bt = match parts[2].to_lowercase().as_str() {
        "intro" => BreakType::Intro, "bridge" => BreakType::Bridge, "outro" => BreakType::Outro,
        other => return Err(LyricError::Syntax { line: line_num + 1, msg: format!("unknown break type: {other}") }),
    };
    Ok(BreakEvent { start, end, break_type: bt })
}

// ---- Lyric line ----

fn parse_lyric_line(
    line: &str, line_num: usize, metadata: &LyricsMetadata, channel_ids: &[String],
) -> Result<LyricLine, LyricError> {
    let close = line.find(']').ok_or(LyricError::Syntax { line: line_num + 1, msg: "missing ']'".into() })?;
    let header = &line[1..close];
    let text_start = close + 1 + if line.as_bytes().get(close + 1) == Some(&b' ') { 1 } else { 0 };
    let text = line[text_start..].trim().to_string();
    let fields: Vec<&str> = header.split('|').map(|s| s.trim()).collect();
    if fields.is_empty() {
        return Err(LyricError::Syntax { line: line_num + 1, msg: "empty header".into() });
    }

    let (channels, start, prescribed, end_time) = parse_header_fields(&fields, metadata, channel_ids, line_num)?;
    let (plain_text, words_raw) = parse_word_timings(&text, line_num, metadata, channel_ids)?;

    let word_total: Duration = words_raw.iter().map(|w| w.duration).sum();
    let duration = if let Some(end) = end_time {
        Some(end - start)
    } else {
        match prescribed {
            Some(pd) => Some(if word_total > pd { word_total } else { pd }),
            None if word_total > Duration::zero() => Some(word_total),
            None => None,
        }
    };

    let mut words = Vec::with_capacity(words_raw.len());
    let mut rel = Duration::zero();
    for w in words_raw {
        words.push(LyricWord { rel_start: rel, duration: w.duration, text: w.text, channels: w.channels });
        rel = rel + w.duration;
    }

    Ok(LyricLine { channels, start, duration, text: plain_text, words })
}

// Parse channels from a comma-separated string, verifying against known IDs.
fn parse_channels(raw: &str, channel_ids: &[String], metadata: &LyricsMetadata) -> Vec<String> {
    raw.split(',')
        .map(|s| s.trim().to_string())
        .filter(|c| !c.is_empty() && (channel_ids.contains(c) || metadata.channel_id_exists(c)))
        .collect()
}

fn parse_header_fields(
    fields: &[&str], metadata: &LyricsMetadata, channel_ids: &[String], line_num: usize,
) -> Result<(Vec<String>, Duration, Option<Duration>, Option<Duration>), LyricError> {
    let err = |msg: &str| LyricError::Syntax { line: line_num + 1, msg: msg.to_string() };
    match fields.len() {
        1 => {
            let ch = parse_channels(fields[0], channel_ids, metadata);
            if !ch.is_empty() {
                Err(err("channel-only header requires at least a timestamp"))
            } else {
                let start = parse_timestamp(fields[0]).map_err(|e| LyricError::Syntax { line: line_num + 1, msg: format!("timestamp: {e}") })?;
                Ok((vec![], start, None, None))
            }
        }
        2 => {
            let first = fields[0]; let second = fields[1];
            let ch = parse_channels(first, channel_ids, metadata);
            if !ch.is_empty() {
                let start = parse_timestamp(second).map_err(|e| LyricError::Syntax { line: line_num + 1, msg: format!("timestamp: {e}") })?;
                Ok((ch, start, None, None))
            } else {
                let start = parse_timestamp(first).map_err(|e| LyricError::Syntax { line: line_num + 1, msg: format!("timestamp: {e}") })?;
                let (prescribed, end_time) = parse_duration_or_end(second, line_num)?;
                Ok((vec![], start, prescribed, end_time))
            }
        }
        3 => {
            let first = fields[0]; let second = fields[1]; let third = fields[2];
            let ch = parse_channels(first, channel_ids, metadata);
            if !ch.is_empty() {
                let start = parse_timestamp(second).map_err(|e| LyricError::Syntax { line: line_num + 1, msg: format!("timestamp: {e}") })?;
                let (prescribed, end_time) = parse_duration_or_end(third, line_num)?;
                Ok((ch, start, prescribed, end_time))
            } else {
                Err(err("unrecognized first field"))
            }
        }
        _ => Err(err("too many fields in header")),
    }
}

fn parse_duration_or_end(field: &str, line_num: usize) -> Result<(Option<Duration>, Option<Duration>), LyricError> {
    if field.starts_with('+') {
        let d = parse_timestamp(&field[1..]).map_err(|e| LyricError::Syntax { line: line_num + 1, msg: format!("relative duration: {e}") })?;
        Ok((Some(d), None))
    } else {
        let end = parse_timestamp(field).map_err(|e| LyricError::Syntax { line: line_num + 1, msg: format!("end time: {e}") })?;
        Ok((None, Some(end)))
    }
}

// ---- Per-word timing (with channel attribution support) ----

fn parse_word_timings(
    text: &str, line_num: usize, metadata: &LyricsMetadata, channel_ids: &[String],
) -> Result<(String, Vec<LyricWord>), LyricError> {
    let chars: Vec<char> = text.chars().collect();
    let len = chars.len();
    let mut i = 0;
    let mut current = String::new();
    let mut words: Vec<LyricWord> = Vec::new();
    let mut word_buf = String::new();
    let mut in_tag = false;
    let mut tag = String::new();
    let mut pending_channels: Vec<String> = vec![];

    while i < len {
        let ch = chars[i];

        // Check for channel attribution: <[...]>
        if ch == '<' && i + 1 < len && chars[i + 1] == '[' {
            // Save current word text
            word_buf = current.trim().to_string();
            current.clear();
            // Parse <[ch1, ch2, ...]>
            let mut j = i + 2;
            let mut chan_str = String::new();
            while j < len && chars[j] != ']' {
                chan_str.push(chars[j]);
                j += 1;
            }
            if j < len && chars[j] == ']' {
                j += 1; // skip ]
                // Parse channels
                let chan_ids: Vec<String> = chan_str.split(',')
                    .map(|s| s.trim().to_string())
                    .filter(|c| !c.is_empty() && (channel_ids.contains(c) || metadata.channel_id_exists(c)))
                    .collect();
                // Check for optional timestamp: <.05> or <1.0>
                let mut dur = Duration::zero();
                if j < len && chars[j] != '>' {
                    // Parse timing until '>'
                    let mut time_str = String::new();
                    while j < len && chars[j] != '>' {
                        time_str.push(chars[j]);
                        j += 1;
                    }
                    dur = parse_word_timing(&format!("<{time_str}>")).map_err(|_| LyricError::Syntax {
                        line: line_num + 1, msg: format!("invalid channel timing: {time_str}"),
                    })?;
                }
                if j < len && chars[j] == '>' {
                    j += 1; // skip >
                    i = j;
                    if !word_buf.is_empty() {
                        // Push preceding text with CURRENT channels, then switch
                        words.push(LyricWord {
                            text: word_buf.clone(), rel_start: Duration::zero(),
                            duration: dur, channels: pending_channels.clone(),
                        });
                        word_buf.clear();
                    }
                    pending_channels = chan_ids;
                    continue;
                }
            }
            // Fallback: treat as regular '<' (channel attribution malformed)
            current.push(ch);
            i += 1;
            continue;
        }

        // Check for timing tag: <.14>
        if ch == '<' && i + 1 < len {
            let next = chars[i + 1];
            if next.is_ascii_digit() || next == '.' {
                word_buf = current.trim().to_string();
                current.clear();
                in_tag = true; tag.clear();
                i += 1;
                continue;
            }
        }

        if in_tag {
            if ch == '>' {
                let dur = parse_word_timing(&format!("<{tag}>")).map_err(|_| LyricError::Syntax {
                    line: line_num + 1, msg: format!("invalid word timing: <{tag}>"),
                })?;
                if !word_buf.is_empty() {
                    words.push(LyricWord {
                        text: word_buf.clone(), rel_start: Duration::zero(),
                        duration: dur, channels: pending_channels.clone(),
                    });
                    word_buf.clear();
                    pending_channels.clear();
                }
                in_tag = false; tag.clear();
            } else {
                tag.push(ch);
            }
        } else {
            current.push(ch);
        }
        i += 1;
    }

    // Capture trailing text after last tag
    if !current.trim().is_empty() {
        word_buf = current.trim().to_string();
    }

    // Any trailing word without timing tag
    if !word_buf.is_empty() {
        words.push(LyricWord {
            text: word_buf.clone(), rel_start: Duration::zero(),
            duration: Duration::zero(), channels: pending_channels.clone(),
        });
        pending_channels.clear();
    }

    // Apply pending channels to last word if no word text
    if words.is_empty() && !pending_channels.is_empty() {
        // No words at all — channels will be applied to whatever next word appears
    }

    // Apply pending channels to first word if it has none
    if words.len() == 1 && words[0].channels.is_empty() && !pending_channels.is_empty() {
        words[0].channels = pending_channels;
    }

    let plain = if words.is_empty() {
        text.to_string()
    } else {
        let re = Regex::new(r"<(?:\[[^\]]*\]|[^>]*)>").unwrap();
        re.replace_all(text, "").trim().to_string()
    };

    Ok((plain, words))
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
            id: "default".to_string(), name: None,
            color_pending: None, color_done: None,
        });
    }
    let meta = header.meta.as_ref();
    LyricsMetadata {
        title: meta.and_then(|m| m.title.as_ref()).map(|t| t.content().to_string()),
        artist: meta.and_then(|m| m.artist.as_ref()).map(|a| a.content().to_string()),
        album: None,
        lyricist: meta.and_then(|m| m.lyricist.as_ref()).map(|l| l.content().to_string()),
        composer: meta.and_then(|m| m.composer.as_ref()).map(|c| c.content().to_string()),
        offset: Duration::zero(),
        length: None,
        channels,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn simple_doc(content: &str) -> LyricsDocument { parse_blrc(content).unwrap() }

    #[test]
    fn parse_header() {
        let doc = simple_doc("###
[meta]
title = { display = \"title\", content = \"Test Song\" }
artist = \"Artist Name\"
[channels.default]
[channels.s1]
name = \"Singer\"
###
[s1 | 10] hello");
        assert_eq!(doc.metadata.title.as_deref(), Some("Test Song"));
        assert_eq!(doc.metadata.artist.as_deref(), Some("Artist Name"));
        assert_eq!(doc.metadata.channels.len(), 2);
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
    fn parse_word_timings() {
        let doc = simple_doc("###\n[channels.s1]\n###\n[s1 | 10] or<.14> maybe<.34>");
        let l = &doc.lines[0];
        assert_eq!(l.words.len(), 2);
        assert_eq!(l.words[0].text, "or");
        assert_eq!(l.words[0].duration, Duration::milliseconds(140));
        assert_eq!(l.words[1].text, "maybe");
        assert_eq!(l.words[1].duration, Duration::milliseconds(340));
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
        let doc = simple_doc("###\n[channels.s1]\n###\n[s1 | 18 | +1] a<.5> b<.5> c<.5>");
        assert_eq!(doc.lines[0].duration, Some(Duration::milliseconds(1500)));
    }

    #[test]
    fn parse_multi_channel() {
        let doc = simple_doc("###
[channels.s1]
[channels.s2]
###
[s1, s2 | 10] duet line");
        assert_eq!(doc.lines[0].channels, vec!["s1", "s2"]);
    }

    #[test]
    fn parse_mid_line_channel_attribution() {
        let doc = simple_doc("###
[channels.s1]
[channels.s2]
###
[s1 | 10] hello<[s2]> world<.5>");
        let l = &doc.lines[0];
        assert_eq!(l.words.len(), 2);
        assert_eq!(l.words[0].channels, Vec::<String>::new()); // "hello" — before switch, inherit s1
        assert_eq!(l.words[1].channels, vec!["s2"]); // "world" — after <[s2]>
    }

    #[test]
    fn parse_color_config() {
        let doc = simple_doc("###
[channels.s1]
name = \"Tianyi\"
lyrics.colorPending = \"#6666CCFF\"
lyrics.colorDone = \"#66CCFFFF\"
###
[s1 | 10] test");
        let ch = doc.metadata.channels.iter().find(|c| c.id == "s1").unwrap();
        assert_eq!(ch.color_pending.as_deref(), Some("#6666CCFF"));
        assert_eq!(ch.color_done.as_deref(), Some("#66CCFFFF"));
    }
}
