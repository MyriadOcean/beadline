use beadline_lyrics::model::LyricsDocument;

/// Parse lyrics content. Auto-detects format if `format_hint` is None.
pub fn parse_lyrics(
    content: String,
    format_hint: Option<String>,
) -> Result<LyricsDocument, String> {
    let doc = if let Some(ref fmt) = format_hint {
        beadline_lyrics::parse_lyrics_with_format(&content, fmt)
    } else {
        beadline_lyrics::parse_lyrics(&content)
    };
    doc.map_err(|e| e.to_string())
}

/// Detect the format of lyrics content.
/// Returns "lrc" or "blrc", or None if unrecognized.
pub fn detect_lyrics_format(content: String) -> Option<String> {
    beadline_lyrics::detect_format(&content)
}

/// Convert a parsed LyricsDocument to BLRC format text.
pub fn serialize_to_blrc(doc: LyricsDocument) -> String {
    beadline_lyrics::serialize::serialize(&doc)
}

/// Convert lyrics text (LRC/BLRC auto-detected) to an ASS karaoke script
/// with `video_offset_ms` applied to the cue timings, for burning into
/// transcoded video frames (Android FFmpegKit path). Returns `None` when
/// the lyrics contain no timed lines.
pub fn lyrics_to_ass(content: String, video_offset_ms: i64) -> Result<Option<String>, String> {
    beadline_cast::lyrics::lyrics_to_ass(&content, video_offset_ms).map_err(|e| e.to_string())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parse_lrc_via_ffi() {
        let content = "[00:01.00]Hello\n[00:03.00]World";
        let result = parse_lyrics(content.to_string(), Some("lrc".to_string()));
        assert!(result.is_ok());
        let doc = result.unwrap();
        assert_eq!(doc.lines.len(), 2);
    }

    #[test]
    fn parse_blrc_via_ffi() {
        let content = "###\n[channels.s1]\n###\n[s1 | 10] Test";
        let result = parse_lyrics(content.to_string(), Some("blrc".to_string()));
        assert!(result.is_ok());
        let doc = result.unwrap();
        assert_eq!(doc.lines.len(), 1);
    }

    #[test]
    fn detect_format_test() {
        assert_eq!(
            detect_lyrics_format("[00:01.00]Line".to_string()),
            Some("lrc".to_string())
        );
        assert_eq!(
            detect_lyrics_format("###\n[meta]\n###".to_string()),
            Some("blrc".to_string())
        );
    }
}
