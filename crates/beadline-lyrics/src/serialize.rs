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
        if ch.id == "default" && ch.name.is_none() {
            out.push_str("[channels.default]\n");
            out.push_str(&format!("color = \"{}\"\n", ch.color));
        } else {
            out.push_str(&format!("[channels.{}]\n", ch.id));
            if let Some(ref name) = ch.name {
                out.push_str(&format!("name = \"{}\"\n", name));
            }
            out.push_str(&format!("color = \"{}\"\n", ch.color));
            if let Some(ref cp) = ch.color_pending {
                out.push_str(&format!("colorPending = \"{}\"\n", cp));
            }
            if let Some(ref cd) = ch.color_done {
                out.push_str(&format!("colorDone = \"{}\"\n", cd));
            }
        }
    }

    out.push_str("###\n");

    // Lines
    for line in &document.lines {
        let start = fmt_duration(line.start);
        let channel = line.channel.as_deref().unwrap_or("default");
        if let Some(dur) = line.duration {
            let dur_str = fmt_duration(dur);
            out.push_str(&format!("[{} | {} | +{}] {}\n", channel, start, dur_str, line.text));
        } else {
            out.push_str(&format!("[{} | {}] {}\n", channel, start, line.text));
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
                    color: "#FFFFFF".to_string(),
                    color_pending: None,
                    color_done: None,
                }],
            },
            lines: vec![
                LyricLine {
                    channel: None,
                    start: Duration::seconds(10),
                    duration: Some(Duration::seconds(5)),
                    text: "hello world".to_string(),
                    words: vec![],
                },
            ],
            breaks: vec![],
        };
        let blrc = serialize(&doc);
        assert!(blrc.contains("###"));
        assert!(blrc.contains("[meta]"));
        assert!(blrc.contains("title = \"Test\""));
        assert!(blrc.contains("[default | 0:10.000 | +0:05.000] hello world"));
    }
}
