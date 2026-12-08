use crate::error::LyricError;
use crate::model::*;
use crate::traits::LyricParser;
use chrono::Duration;
use regex::Regex;
use std::sync::LazyLock;

/// Regex matching a single LRC timestamp: `[mm:ss.cs]` or `[mm:ss.ms]`.
static CAN_PARSE_RE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"\[\d{1,2}:\d{2}[\.:]\d{1,3}\]").expect("valid regex"));

/// Regex capturing timestamp components: `[mm:ss.cs]` → (mm, ss, cs).
static TIMESTAMP_RE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"\[(\d{1,2}):(\d{2})[\.:]([\d]{1,3})\]").expect("valid regex"));

/// Regex for metadata lines: `[key:value]`.
static METADATA_RE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"\[([a-zA-Z]+):([^\]]*)\]").expect("valid regex"));

pub struct LrcParser;

impl LyricParser for LrcParser {
    fn name(&self) -> &'static str {
        "lrc"
    }
    fn can_parse(&self, content: &str) -> bool {
        CAN_PARSE_RE.is_match(content)
    }
    fn parse(&self, content: &str) -> Result<LyricsDocument, LyricError> {
        parse_lrc(content)
    }
}

fn parse_lrc(content: &str) -> Result<LyricsDocument, LyricError> {
    let mut lyrics_lines: Vec<LyricLine> = Vec::new();
    let mut metadata_map: std::collections::HashMap<String, String> =
        std::collections::HashMap::new();

    for raw_line in content.lines() {
        let line = raw_line.trim();
        if line.is_empty() {
            continue;
        }

        if let Some(caps) = METADATA_RE.captures(line) {
            if !TIMESTAMP_RE.is_match(line) {
                let key = caps.get(1).unwrap().as_str().to_lowercase();
                let value = caps.get(2).unwrap().as_str().trim().to_string();
                metadata_map.insert(key, value);
                continue;
            }
        }

        // Collect timestamps with their byte positions in the line.
        let matches: Vec<(Duration, usize, usize)> = TIMESTAMP_RE
            .captures_iter(line)
            .map(|caps| {
                let m: i64 = caps.get(1).unwrap().as_str().parse().unwrap();
                let s: i64 = caps.get(2).unwrap().as_str().parse().unwrap();
                let cs: i64 = parse_centiseconds(caps.get(3).unwrap().as_str());
                let ts = Duration::milliseconds(m * 60_000 + s * 1000 + cs * 10);
                let full = caps.get(0).unwrap();
                (ts, full.start(), full.end())
            })
            .collect();

        if matches.is_empty() {
            continue;
        }

        // Check whether text segments appear between timestamps
        // (interleaved karaoke) or all timestamps precede a shared text
        // (prefix-style repeated line).
        let has_text_between = matches.first().map_or(false, |m| m.1 > 0)
            || matches
                .windows(2)
                .any(|w| line[w[0].2..w[1].1].trim().len() > 0);

        if !has_text_between {
            // Prefix-style: [ts1][ts2] Shared text  →  one LyricLine per timestamp
            let text = TIMESTAMP_RE.replace_all(line, "").trim().to_string();
            for (ts, _, _) in &matches {
                lyrics_lines.push(LyricLine {
                    channels: vec![],
                    start: *ts,
                    duration: None,
                    text: text.clone(),
                    words: Vec::new(),
                });
            }
        } else {
            // Interleaved-style: [ts1]word1[ts2]word2…  →  one LyricLine with per-word timings
            let first_ts = matches[0].0;
            let mut segments: Vec<(Duration, String)> = Vec::new();

            for i in 0..matches.len() {
                let (ts, _, end) = matches[i];
                let next_start = if i + 1 < matches.len() {
                    matches[i + 1].1
                } else {
                    line.len()
                };
                let segment = line[end..next_start].trim().to_string();
                segments.push((ts, segment)); // keep empty segments for timing
            }

            // Build words only for non-empty segments, using all segments for duration
            let mut words: Vec<LyricWord> = Vec::with_capacity(segments.len());
            for i in 0..segments.len() {
                if segments[i].1.is_empty() {
                    continue; // skip empty — only serves as timing boundary
                }
                let (ts, ref text) = segments[i];
                let rel_start = ts - first_ts;
                // Duration to next segment (even if empty) or placeholder for last
                let duration = if i + 1 < segments.len() {
                    segments[i + 1].0 - ts
                } else {
                    Duration::zero() // placeholder — filled in post-processing if still zero
                };
                words.push(LyricWord {
                    text: text.clone(),
                    rel_start,
                    duration,
                    channels: vec![],
                });
            }

            if words.is_empty() {
                continue;
            }

            let concatenated_text: String = words.iter().map(|w| w.text.as_str()).collect();
            // Compute total word duration; last word placeholder may still be zero.
            let total_word_duration: Duration = words.iter().map(|w| w.duration).sum();

            lyrics_lines.push(LyricLine {
                channels: vec![],
                start: first_ts,
                duration: if total_word_duration > Duration::zero() {
                    Some(total_word_duration)
                } else {
                    None
                },
                text: concatenated_text,
                words,
            });
        }
    }

    lyrics_lines.sort_by_key(|l| l.start);

    // --- Post-processing: fill in durations ---
    for i in 0..lyrics_lines.len() {
        let line_end = if i + 1 < lyrics_lines.len() {
            lyrics_lines[i + 1].start
        } else {
            lyrics_lines[i].start + Duration::seconds(5)
        };
        let line_duration = line_end - lyrics_lines[i].start;

        let line = &mut lyrics_lines[i];

        if !line.words.is_empty() {
            // For interleaved lines: if last word still has a placeholder duration,
            // fill it from the line end boundary (next line start or default).
            let last_word = line.words.last_mut().unwrap();
            if last_word.duration <= Duration::zero() {
                let remaining = line_duration - last_word.rel_start;
                if remaining > Duration::zero() {
                    last_word.duration = remaining;
                }
            }
            // Recompute line duration from word total
            let word_total: Duration = line.words.iter().map(|w| w.duration).sum();
            line.duration = Some(word_total);
        } else if line.duration.is_none() {
            // Prefix-style lines: fill from next line's start
            line.duration = Some(line_duration);
        }
    }

    let metadata = build_metadata(&metadata_map);
    Ok(LyricsDocument {
        metadata,
        lines: lyrics_lines,
        breaks: Vec::new(),
    })
}

fn parse_centiseconds(value: &str) -> i64 {
    let p: i64 = value.parse().unwrap_or(0);
    if value.len() == 3 {
        p / 10
    } else {
        p
    }
}

fn build_metadata(map: &std::collections::HashMap<String, String>) -> LyricsMetadata {
    let offset: Duration = map
        .get("offset")
        .and_then(|v| v.parse::<i64>().ok())
        .map(Duration::milliseconds)
        .unwrap_or(Duration::zero());
    let length: Option<Duration> = map.get("length").and_then(|v| {
        let parts: Vec<&str> = v.split(':').collect();
        if parts.len() == 2 {
            let mins: i64 = parts[0].parse().ok()?;
            let secs: i64 = parts[1].parse().ok()?;
            Some(Duration::seconds(mins * 60 + secs))
        } else {
            None
        }
    });
    LyricsMetadata {
        title: map.get("ti").cloned(),
        artist: map.get("ar").cloned(),
        album: map.get("al").cloned(),
        lyricist: None,
        composer: None,
        offset,
        length,
        channels: Vec::new(),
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
        // Prefix-style: all timestamps before shared text → multiple lines
        let doc = parse_lrc("[00:01.00][00:02.00]Repeated text").unwrap();
        assert_eq!(doc.lines.len(), 2);
        assert_eq!(doc.lines[0].start, Duration::milliseconds(1000));
        assert_eq!(doc.lines[0].text, "Repeated text");
        assert!(doc.lines[0].words.is_empty());
        assert_eq!(doc.lines[1].start, Duration::milliseconds(2000));
        assert_eq!(doc.lines[1].text, "Repeated text");
        assert!(doc.lines[1].words.is_empty());
    }

    #[test]
    fn parse_interleaved_per_word_lrc() {
        // Interleaved-style: [ts]char[ts]char… → one line with per-word timings
        let doc =
            parse_lrc("[00:13.020]我[00:13.440]会[00:13.890]告[00:14.130]诉[00:14.340]你").unwrap();
        assert_eq!(doc.lines.len(), 1);
        let line = &doc.lines[0];
        assert_eq!(line.text, "我会告诉你");
        assert_eq!(line.start, Duration::milliseconds(13020));
        assert_eq!(line.words.len(), 5);

        assert_eq!(line.words[0].text, "我");
        assert_eq!(line.words[0].rel_start, Duration::zero());
        assert_eq!(line.words[0].duration, Duration::milliseconds(420)); // 13.440 - 13.020

        assert_eq!(line.words[1].text, "会");
        assert_eq!(line.words[1].rel_start, Duration::milliseconds(420));
        assert_eq!(line.words[1].duration, Duration::milliseconds(450)); // 13.890 - 13.440

        assert_eq!(line.words[2].text, "告");
        assert_eq!(line.words[2].rel_start, Duration::milliseconds(870));
        assert_eq!(line.words[2].duration, Duration::milliseconds(240)); // 14.130 - 13.890

        assert_eq!(line.words[3].text, "诉");
        assert_eq!(line.words[3].rel_start, Duration::milliseconds(1110));
        assert_eq!(line.words[3].duration, Duration::milliseconds(210)); // 14.340 - 14.130

        assert_eq!(line.words[4].text, "你");
        assert_eq!(line.words[4].rel_start, Duration::milliseconds(1320));
        // Last word has placeholder initially; filled by post-processing to line duration
        assert!(line.words[4].duration > Duration::zero());
    }

    #[test]
    fn parse_interleaved_across_lines() {
        // Two interleaved lines: each should be its own LyricLine with words
        let lrc = "\
            [00:01.000]A[00:01.500]B[00:02.000]C\n\
            [00:03.000]D[00:03.400]E[00:03.800]F\
        ";
        let doc = parse_lrc(lrc).unwrap();
        assert_eq!(doc.lines.len(), 2);

        // First line
        assert_eq!(doc.lines[0].text, "ABC");
        assert_eq!(doc.lines[0].words.len(), 3);
        assert_eq!(doc.lines[0].start, Duration::milliseconds(1000));
        // duration should extend to next line start (3000ms)
        assert_eq!(doc.lines[0].duration, Some(Duration::milliseconds(2000)));

        // Last word of first line should fill to line end
        let last_word_line0 = doc.lines[0].words.last().unwrap();
        assert_eq!(last_word_line0.text, "C");
        assert_eq!(last_word_line0.rel_start, Duration::milliseconds(1000)); // 2000 - 1000
        assert_eq!(last_word_line0.duration, Duration::milliseconds(1000)); // 3000 - 2000

        // Second line
        assert_eq!(doc.lines[1].text, "DEF");
        assert_eq!(doc.lines[1].words.len(), 3);
        assert_eq!(doc.lines[1].start, Duration::milliseconds(3000));
        // Last line: default 5s after start
        assert_eq!(doc.lines[1].duration, Some(Duration::milliseconds(5000)));
    }

    #[test]
    fn parse_interleaved_single_timestamp() {
        // Single timestamp with text after → still prefix-style (1 line, no words)
        let doc = parse_lrc("[00:05.00]Single line").unwrap();
        assert_eq!(doc.lines.len(), 1);
        assert_eq!(doc.lines[0].text, "Single line");
        assert!(doc.lines[0].words.is_empty());
    }

    #[test]
    fn parse_interleaved_trailing_empty_timestamp() {
        // Trailing timestamp with no text provides end boundary for last word.
        // e.g. [ts]text1[ts]text2[ts] — last [ts] has no text; duration = 16980 - 16650 = 330ms
        let doc = parse_lrc("[00:16.410]秘[00:16.650]密[00:16.980]").unwrap();
        assert_eq!(doc.lines.len(), 1);
        let line = &doc.lines[0];
        assert_eq!(line.text, "秘密");
        assert_eq!(line.words.len(), 2);

        assert_eq!(line.words[0].text, "秘");
        assert_eq!(line.words[0].rel_start, Duration::zero());
        assert_eq!(line.words[0].duration, Duration::milliseconds(240)); // 16650 - 16410

        assert_eq!(line.words[1].text, "密");
        assert_eq!(line.words[1].rel_start, Duration::milliseconds(240));
        // Duration comes from trailing empty timestamp, NOT overwritten by post-processing
        assert_eq!(line.words[1].duration, Duration::milliseconds(330)); // 16980 - 16650
    }
}
