use crate::error::LyricError;
use crate::model::*;
use crate::traits::LyricParser;
use chrono::Duration;
use regex::Regex;

pub struct LrcParser;

impl LyricParser for LrcParser {
    fn name(&self) -> &'static str { "lrc" }
    fn can_parse(&self, content: &str) -> bool {
        let re = Regex::new(r"\[\d{1,2}:\d{2}[\.:]\d{1,3}\]").unwrap();
        re.is_match(content)
    }
    fn parse(&self, content: &str) -> Result<LyricsDocument, LyricError> { parse_lrc(content) }
}

fn timestamp_regex() -> Regex { Regex::new(r"\[(\d{1,2}):(\d{2})[\.:]([\d]{1,3})\]").unwrap() }
fn metadata_regex() -> Regex { Regex::new(r"\[([a-zA-Z]+):([^\]]*)\]").unwrap() }

fn parse_lrc(content: &str) -> Result<LyricsDocument, LyricError> {
    let ts_re = timestamp_regex();
    let meta_re = metadata_regex();
    let mut lyrics_lines: Vec<LyricLine> = Vec::new();
    let mut metadata_map: std::collections::HashMap<String, String> = std::collections::HashMap::new();

    for raw_line in content.lines() {
        let line = raw_line.trim();
        if line.is_empty() { continue; }

        if let Some(caps) = meta_re.captures(line) {
            if !ts_re.is_match(line) {
                let key = caps.get(1).unwrap().as_str().to_lowercase();
                let value = caps.get(2).unwrap().as_str().trim().to_string();
                metadata_map.insert(key, value);
                continue;
            }
        }

        let timestamps: Vec<Duration> = ts_re
            .captures_iter(line)
            .map(|caps| {
                let m: i64 = caps.get(1).unwrap().as_str().parse().unwrap();
                let s: i64 = caps.get(2).unwrap().as_str().parse().unwrap();
                let cs: i64 = parse_centiseconds(caps.get(3).unwrap().as_str());
                Duration::milliseconds(m * 60_000 + s * 1000 + cs * 10)
            })
            .collect();

        if timestamps.is_empty() { continue; }

        let text = ts_re.replace_all(line, "").trim().to_string();
        for ts in timestamps {
            lyrics_lines.push(LyricLine { channels: vec![], start: ts, duration: None, text: text.clone(), words: Vec::new() });
        }
    }

    lyrics_lines.sort_by_key(|l| l.start);
    let metadata = build_metadata(&metadata_map);
    Ok(LyricsDocument { metadata, lines: lyrics_lines, breaks: Vec::new() })
}

fn parse_centiseconds(value: &str) -> i64 {
    let p: i64 = value.parse().unwrap_or(0);
    if value.len() == 3 { p / 10 } else { p }
}

fn build_metadata(map: &std::collections::HashMap<String, String>) -> LyricsMetadata {
    let offset: Duration = map.get("offset")
        .and_then(|v| v.parse::<i64>().ok())
        .map(Duration::milliseconds)
        .unwrap_or(Duration::zero());
    let length: Option<Duration> = map.get("length").and_then(|v| {
        let parts: Vec<&str> = v.split(':').collect();
        if parts.len() == 2 {
            let mins: i64 = parts[0].parse().ok()?;
            let secs: i64 = parts[1].parse().ok()?;
            Some(Duration::seconds(mins * 60 + secs))
        } else { None }
    });
    LyricsMetadata {
        title: map.get("ti").cloned(), artist: map.get("ar").cloned(),
        album: map.get("al").cloned(), lyricist: None, composer: None,
        offset, length, channels: Vec::new(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_simple_lrc() {
        let doc = parse_lrc("[00:12.34]Line one\n[00:15.00]Line two").unwrap();
        assert_eq!(doc.lines.len(), 2);
        assert_eq!(doc.lines[0].text, "Line one");
        assert_eq!(doc.lines[0].start, Duration::milliseconds(12340));
    }

    #[test]
    fn parse_lrc_with_metadata() {
        let doc = parse_lrc("[ti:Title]\n[ar:Artist]\n[offset:500]\n[00:10.00]First line").unwrap();
        assert_eq!(doc.metadata.title.as_deref(), Some("Title"));
        assert_eq!(doc.metadata.artist.as_deref(), Some("Artist"));
        assert_eq!(doc.metadata.offset, Duration::milliseconds(500));
        assert_eq!(doc.lines.len(), 1);
    }

    #[test]
    fn parse_multi_timestamp_line() {
        let doc = parse_lrc("[00:01.00][00:02.00]Repeated text").unwrap();
        assert_eq!(doc.lines.len(), 2);
        assert_eq!(doc.lines[0].start, Duration::milliseconds(1000));
        assert_eq!(doc.lines[1].start, Duration::milliseconds(2000));
    }
}
