use crate::model::*;
use chrono::Duration;

/// Serialize a LyricsDocument to BLRC format text.
pub fn serialize(document: &LyricsDocument) -> String {
    let mut out = String::new();

    // Header
    out.push_str("###\n");

    // Metadata
    if document.metadata.title.is_some()
        || document.metadata.artist.is_some()
        || document.metadata.lyricist.is_some()
        || document.metadata.composer.is_some()
    {
        out.push_str("[meta]\n");
        if let Some(ref t) = document.metadata.title {
            out.push_str(&format!("title = \"{}\"\n", t));
        }
        if let Some(ref a) = document.metadata.artist {
            out.push_str(&format!("artist = \"{}\"\n", a));
        }
        if let Some(ref l) = document.metadata.lyricist {
            out.push_str(&format!("lyricist = \"{}\"\n", l));
        }
        if let Some(ref c) = document.metadata.composer {
            out.push_str(&format!("composer = \"{}\"\n", c));
        }
    }

    // Channels
    for ch in &document.metadata.channels {
        out.push_str(&format!("[channels.{}]\n", ch.id));
        if let Some(ref name) = ch.name {
            out.push_str(&format!("name = \"{}\"\n", name));
        }
        if ch.color_pending.is_some() || ch.color_done.is_some() {
            if let Some(ref cp) = ch.color_pending {
                out.push_str(&format!("lyrics.colorPending = \"{}\"\n", cp));
            }
            if let Some(ref cd) = ch.color_done {
                out.push_str(&format!("lyrics.colorDone = \"{}\"\n", cd));
            }
        }
    }

    out.push_str("###\n");

    // Lines
    for line in &document.lines {
        let start = fmt_duration(line.start);
        let channel_str = if line.channels.is_empty() {
            String::new()
        } else {
            line.channels.join(", ")
        };
        let prefix = if channel_str.is_empty() {
            format!("[{}]", start)
        } else {
            format!("[{} | {}]", channel_str, start)
        };

        if line.words.is_empty() {
            // Plain line — no per-word timing
            out.push_str(&format!("{} {}\n", prefix, line.text));
        } else {
            // Per-word timing — emit <duration>word tags
            let mut body = String::new();
            for w in &line.words {
                if w.text.is_empty() {
                    continue;
                }
                let dur_ms = w.duration.num_milliseconds();
                if dur_ms > 0 {
                    // Format as fractional seconds: .368, .012, 1.200
                    let frac = fmt_duration_tag(w.duration);
                    body.push_str(&format!("<{}>{}", frac, w.text));
                } else {
                    // Zero-duration word — just emit text without tag
                    body.push_str(&w.text);
                }
            }
            out.push_str(&format!("{} {}\n", prefix, body));
        }
    }

    // Breaks
    for break_event in &document.breaks {
        let start = fmt_duration(break_event.start);
        let end = fmt_duration(break_event.end);
        let bt = match break_event.break_type {
            BreakType::Intro => "intro",
            BreakType::Bridge => "bridge",
            BreakType::Outro => "outro",
        };
        out.push_str(&format!("![{} | {} | {}]\n", start, end, bt));
    }

    out
}

/// Format a Duration as a BLRC inline timing tag value.
/// Uses fractional seconds when < 1s, otherwise mm:ss.xxx.
fn fmt_duration_tag(d: Duration) -> String {
    let total_ms = d.num_milliseconds();
    if total_ms < 1000 {
        // Fractional seconds: .368, .012, .500
        format!(".{:03}", total_ms)
    } else {
        // Full format: 1.200, 2:10.500
        fmt_duration(d)
    }
}

fn fmt_duration(d: Duration) -> String {
    let total_ms = d.num_milliseconds();
    let neg = total_ms < 0;
    let total_ms = total_ms.abs();

    let mins = total_ms / 60000;
    let secs = (total_ms % 60000) / 1000;
    let ms = total_ms % 1000;

    if neg {
        format!("-{}:{:02}.{:03}", mins, secs, ms)
    } else {
        format!("{}:{:02}.{:03}", mins, secs, ms)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::traits::LyricParser;

    #[test]
    fn serialize_basic() {
        let doc = LyricsDocument {
            metadata: LyricsMetadata {
                title: Some("Test".to_string()),
                artist: Some("Artist".to_string()),
                album: None,
                lyricist: None,
                composer: None,
                offset: Duration::zero(),
                length: None,
                channels: vec![ChannelConfig {
                    id: "default".to_string(),
                    name: None,
                    color_pending: None,
                    color_done: None,
                }],
            },
            lines: vec![LyricLine {
                channels: vec![],
                start: Duration::seconds(10),
                duration: Some(Duration::seconds(5)),
                text: "hello world".to_string(),
                words: vec![],
            }],
            breaks: vec![],
        };
        let blrc = serialize(&doc);
        assert!(blrc.contains("###"));
        assert!(blrc.contains("[meta]"));
        assert!(blrc.contains("title = \"Test\""));
        assert!(blrc.contains("[0:10.000] hello world"));
        // Duration should NOT appear in output
        assert!(!blrc.contains("+0:05.000"));
        // "default" channel should NOT appear in line prefix when channels are empty
        assert!(!blrc.contains("[default |"));
    }

    #[test]
    fn serialize_per_word_timing() {
        let doc = LyricsDocument {
            metadata: LyricsMetadata {
                title: None,
                artist: None,
                album: None,
                lyricist: None,
                composer: None,
                offset: Duration::zero(),
                length: None,
                channels: vec![],
            },
            lines: vec![LyricLine {
                channels: vec![],
                start: Duration::milliseconds(13020),
                duration: Some(Duration::milliseconds(2000)),
                text: "我会告诉你".to_string(),
                words: vec![
                    LyricWord {
                        text: "我".to_string(),
                        rel_start: Duration::zero(),
                        duration: Duration::milliseconds(420),
                        channels: vec![],
                    },
                    LyricWord {
                        text: "会".to_string(),
                        rel_start: Duration::milliseconds(420),
                        duration: Duration::milliseconds(450),
                        channels: vec![],
                    },
                    LyricWord {
                        text: "告".to_string(),
                        rel_start: Duration::milliseconds(870),
                        duration: Duration::milliseconds(240),
                        channels: vec![],
                    },
                    LyricWord {
                        text: "诉".to_string(),
                        rel_start: Duration::milliseconds(1110),
                        duration: Duration::milliseconds(210),
                        channels: vec![],
                    },
                    LyricWord {
                        text: "你".to_string(),
                        rel_start: Duration::milliseconds(1320),
                        duration: Duration::milliseconds(680),
                        channels: vec![],
                    },
                ],
            }],
            breaks: vec![],
        };
        let blrc = serialize(&doc);
        assert!(blrc.contains("<.420>我"));
        assert!(blrc.contains("<.450>会"));
        assert!(blrc.contains("<.240>告"));
        assert!(blrc.contains("<.210>诉"));
        assert!(blrc.contains("<.680>你"));
        assert!(blrc.contains("[0:13.020]"));
        // No line-level duration
        assert!(!blrc.contains("+"));
    }

    #[test]
    fn serialize_roundtrip_per_word() {
        // Parse LRC → serialize to BLRC → parse BLRC → verify words preserved
        let lrc = "[00:13.020]我[00:13.440]会[00:13.890]告[00:14.130]诉[00:14.340]你";
        let doc1 = crate::parser::lrc::LrcParser.parse(lrc).unwrap();
        let blrc = serialize(&doc1);
        let doc2 = crate::parser::blrc::BlrcParser.parse(&blrc).unwrap();

        assert_eq!(doc1.lines.len(), doc2.lines.len());
        let line1 = &doc1.lines[0];
        let line2 = &doc2.lines[0];
        assert_eq!(line1.text, line2.text);
        assert_eq!(line1.words.len(), line2.words.len());
        for (w1, w2) in line1.words.iter().zip(line2.words.iter()) {
            assert_eq!(w1.text, w2.text);
            assert_eq!(w1.duration, w2.duration);
        }
    }
}
