//! Channel colour resolution for a [`LyricsDocument`].
//!
//! Every renderer of a lyric document — the Flutter display widgets, the
//! capture pipeline's pixel renderer and the Cast receiver's lyric layer —
//! resolves channel colours the same way: look the line's channel ids up in
//! `metadata.channels`, prefer a compound `id` (`"left,right"`) over
//! blending the individual ones, and fall back to `done ? colorDone :
//! colorPending`.
//!
//! Keeping one implementation here stops those renderers drifting apart. The
//! renderers apply their own widget-level defaults when this returns `None`.

use crate::model::{LyricLine, LyricsDocument};

/// An RGBA quadruple, `0..=255` per component.
pub type Rgba = [u8; 4];

/// Parse `#RRGGBB`, `RRGGBB` or `#AARRGGBB` (Dart's `parseHexColor`).
///
/// Three-digit shorthand and anything unparsable yields `None`, matching the
/// Dart reference implementation.
pub fn parse_hex_color(hex: &str) -> Option<Rgba> {
    let h = hex.trim().trim_start_matches('#');
    match h.len() {
        6 => {
            let v = u32::from_str_radix(h, 16).ok()?;
            Some([
                ((v >> 16) & 0xFF) as u8,
                ((v >> 8) & 0xFF) as u8,
                (v & 0xFF) as u8,
                255,
            ])
        }
        8 => {
            let v = u32::from_str_radix(h, 16).ok()?;
            Some([
                ((v >> 16) & 0xFF) as u8,
                ((v >> 8) & 0xFF) as u8,
                (v & 0xFF) as u8,
                ((v >> 24) & 0xFF) as u8,
            ])
        }
        _ => None,
    }
}

/// Format an [`Rgba`] back to `#RRGGBB` / `#RRGGBBAA` for the wire.
pub fn rgba_to_hex(c: Rgba) -> String {
    if c[3] == 255 {
        format!("#{:02X}{:02X}{:02X}", c[0], c[1], c[2])
    } else {
        format!("#{:02X}{:02X}{:02X}{:02X}", c[0], c[1], c[2], c[3])
    }
}

/// Average RGBA components — mirror of Dart's `blendColors`.
pub fn blend_colors(colors: &[Rgba]) -> Option<Rgba> {
    match colors.len() {
        0 => None,
        1 => Some(colors[0]),
        _ => {
            let mut acc = [0u32; 4];
            for c in colors {
                for (a, v) in acc.iter_mut().zip(c) {
                    *a += *v as u32;
                }
            }
            let n = colors.len() as u32;
            Some([
                (acc[0] / n) as u8,
                (acc[1] / n) as u8,
                (acc[2] / n) as u8,
                (acc[3] / n) as u8,
            ])
        }
    }
}

/// Resolve the channel override for `ids`, or `None` when no channel applies
/// (the caller then falls back to its widget default).
///
/// `done` selects `colorDone` for a finished line / `colorPending` otherwise.
/// `colorDone` falls back to `colorPending` when a channel declares only one.
pub fn channel_color(doc: &LyricsDocument, ids: &[String], done: bool) -> Option<Rgba> {
    if ids.is_empty() {
        return None;
    }
    let compound = ids.join(",");
    for c in &doc.metadata.channels {
        if c.id == compound {
            return resolve(c.color_done.as_deref(), c.color_pending.as_deref(), done);
        }
    }
    let mut found = Vec::new();
    for id in ids {
        for c in &doc.metadata.channels {
            if c.id == *id {
                if let Some(v) = resolve(c.color_done.as_deref(), c.color_pending.as_deref(), done)
                {
                    found.push(v);
                }
                break;
            }
        }
    }
    blend_colors(&found)
}

/// Line-level colour resolution (lines carry no per-word channel info in the
/// wire format; word channels inherit from the line).
pub fn line_color(line: &LyricLine, doc: &LyricsDocument, done: bool) -> Option<Rgba> {
    channel_color(doc, &line.channels, done)
}

fn resolve(color_done: Option<&str>, color_pending: Option<&str>, done: bool) -> Option<Rgba> {
    if done {
        parse_hex_color(color_done.unwrap_or_default())
            .or_else(|| parse_hex_color(color_pending.unwrap_or_default()))
    } else {
        parse_hex_color(color_pending.unwrap_or_default())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::model::{ChannelConfig, LyricsMetadata};

    fn mk_doc(channels: Vec<ChannelConfig>) -> LyricsDocument {
        LyricsDocument {
            metadata: LyricsMetadata {
                title: None,
                artist: None,
                album: None,
                lyricist: None,
                composer: None,
                offset: chrono::Duration::zero(),
                length: None,
                channels,
            },
            lines: Vec::new(),
            breaks: Vec::new(),
        }
    }

    #[test]
    fn parse_hex_color_matches_dart_forms() {
        assert_eq!(parse_hex_color("#FF0000"), Some([255, 0, 0, 255]));
        assert_eq!(parse_hex_color("00FF00"), Some([0, 255, 0, 255]));
        // #AARRGGBB carries alpha.
        assert_eq!(parse_hex_color("#800000FF"), Some([0, 0, 255, 128]));
        assert_eq!(parse_hex_color("#FFF"), None);
        assert_eq!(parse_hex_color("nonsense"), None);
        assert_eq!(parse_hex_color(""), None);
    }

    #[test]
    fn rgba_to_hex_round_trips_opaque_and_translucent() {
        assert_eq!(rgba_to_hex([255, 0, 0, 255]), "#FF0000");
        assert_eq!(rgba_to_hex([0, 0, 255, 128]), "#0000FF80");
    }

    #[test]
    fn blend_colors_averages_components() {
        let a = [0, 0, 0, 255];
        let b = [100, 200, 40, 255];
        assert_eq!(blend_colors(&[]), None);
        assert_eq!(blend_colors(&[a]), Some(a));
        assert_eq!(blend_colors(&[a, b]), Some([50, 100, 20, 255]));
    }

    #[test]
    fn channel_colors_prefer_compound_id_then_blend() {
        let doc = mk_doc(vec![
            ChannelConfig {
                id: "right".into(),
                name: None,
                color_pending: Some("#0000FF".into()),
                color_done: Some("#FFFF00".into()),
            },
            ChannelConfig {
                id: "left".into(),
                name: None,
                color_pending: Some("#000000".into()),
                color_done: Some("#FF0000".into()),
            },
        ]);

        // Unknown channel → no override, the widget default applies.
        assert_eq!(channel_color(&doc, &[], true), None);
        assert_eq!(channel_color(&doc, &["missing".into()], true), None);

        // Single channel resolves directly.
        assert_eq!(
            channel_color(&doc, &["right".into()], true),
            Some([255, 255, 0, 255])
        );
        assert_eq!(
            channel_color(&doc, &["right".into()], false),
            Some([0, 0, 255, 255])
        );

        // A compound id wins when present.
        let doc = mk_doc(vec![ChannelConfig {
            id: "left,right".into(),
            name: None,
            color_pending: Some("#111111".into()),
            color_done: Some("#EEEEEE".into()),
        }]);
        assert_eq!(
            channel_color(&doc, &["left".into(), "right".into()], true),
            Some([238, 238, 238, 255])
        );
    }

    #[test]
    fn color_done_falls_back_to_color_pending() {
        let doc = mk_doc(vec![ChannelConfig {
            id: "solo".into(),
            name: None,
            color_pending: Some("#123456".into()),
            color_done: None,
        }]);
        assert_eq!(
            channel_color(&doc, &["solo".into()], true),
            Some([0x12, 0x34, 0x56, 255])
        );
    }
}
