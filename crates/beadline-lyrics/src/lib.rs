pub mod color;
pub mod error;
pub mod model;
pub mod parser;
pub mod scene;
pub mod serialize;
pub mod timeline;
pub mod traits;
pub mod util;

use error::LyricError;
use model::LyricsDocument;
use parser::{blrc::BlrcParser, lrc::LrcParser};
use traits::LyricParser;

/// Detect the format of lyrics content.
/// Returns "lrc", "blrc", or None if unrecognized.
pub fn detect_format(content: &str) -> Option<String> {
    let trimmed = content.trim();
    if trimmed.starts_with("###") {
        return Some("blrc".to_string());
    }
    // Check for headerless BLRC: lines with [channel | start] or [start | dur] syntax
    if BlrcParser.can_parse(trimmed) {
        return Some("blrc".to_string());
    }
    let lrc_parser = LrcParser;
    if lrc_parser.can_parse(trimmed) {
        return Some("lrc".to_string());
    }
    None
}

/// Parse lyrics content, auto-detecting the format.
pub fn parse_lyrics(content: &str) -> Result<LyricsDocument, LyricError> {
    let format = detect_format(content)
        .ok_or_else(|| LyricError::Other("unable to detect lyrics format".to_string()))?;
    match format.as_str() {
        "lrc" => LrcParser.parse(content),
        "blrc" => BlrcParser.parse(content),
        other => Err(LyricError::Other(format!("unknown format: {other}"))),
    }
}

/// Parse with explicit format hint.
pub fn parse_lyrics_with_format(content: &str, format: &str) -> Result<LyricsDocument, LyricError> {
    match format {
        "lrc" => LrcParser.parse(content),
        "blrc" => BlrcParser.parse(content),
        other => Err(LyricError::Other(format!("unknown format: {other}"))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detect_lrc() {
        let s = "[00:12.34]Hello\n[00:15.00]World";
        assert_eq!(detect_format(s), Some("lrc".to_string()));
    }

    #[test]
    fn detect_blrc() {
        let s = "###\n[meta]\ntitle = { display = \"title\", content = \"Test\" }\n###";
        assert_eq!(detect_format(s), Some("blrc".to_string()));
    }

    #[test]
    fn detect_none() {
        assert_eq!(detect_format("just some text"), None);
    }
}
