//! BLRC/LRC → WebVTT / ASS conversion for cast lyrics.
//!
//! Two rendering modes ship lyrics to the TV:
//!
//! - **WebVTT text track** (`lyrics_to_webvtt`): line-level cues rendered by
//!   the Default Media Receiver as subtitles. Used when the video cannot be
//!   transcoded locally (remote URLs, audio-only sources) —the receiver's
//!   text-track renderer cannot do karaoke effects, so this mode is a plain
//!   "current line" display.
//! - **ASS burn-in** (`lyrics_to_ass`): karaoke subtitles that ffmpeg's
//!   `ass` filter renders directly into the video during the HLS transcode.
//!   Matches the app's KTV "screen" lyric mode: the current line (word-level
//!   fill for BLRC, line fill for LRC) in yellow over white70, alternating
//!   left/right per line index, with the next line previewed dimmed on the
//!   opposite side when it starts within 10s. This is the primary path for
//!   local video: the TV receives ordinary video frames, so any receiver
//!   renders them.
//!
//! Timestamps are shifted by the LRC/BLRC metadata offset (same semantics the
//! in-app lyrics widgets use: `display_time = line.start - metadata.offset`)
//! and by the display source's offset so cues align on the video timeline the
//! TV plays (`video time = audio time - video_offset`).

use std::fmt::Write as _;

use beadline_lyrics::model::{LyricLine, LyricsDocument};
use beadline_lyrics::parse_lyrics;
use chrono::Duration;

/// Fallback duration for the last line when neither the line nor the next
/// line provides an end boundary.
const DEFAULT_LINE_DURATION_MS: i64 = 5_000;

/// The next line is previewed dimmed on the opposite side only when it starts
/// within this window (matches `ScreenLyricsWidget.nextLyricPreviewThreshold`).
const NEXT_LINE_PREVIEW_THRESHOLD_MS: i64 = 10_000;

/// A finished line stays visible for this long after its duration, then hides
/// instantly (matches `ScreenLyricsWidget.lyricFadeDelay`).
const LYRIC_FADE_DELAY_MS: i64 = 3_000;

/// Base font size for the burn-in, in PlayRes 720p pixels. The app derives
/// `(screenHeight/480)*28` = 42 at 720p; the cast deliberately uses 48 —
/// slightly enlarged for TV viewing distance. Long lines are down-scaled
/// per event to fit the width (`scaled_font_size`), mirroring the widget's
/// `FittedBox(fit: BoxFit.scaleDown)`, so this is the *maximum* size.
const ASS_FONT_SIZE: i64 = 48;

/// Minimum size after down-scaling (the app clamps its base font the same
/// way: `fontSize.clamp(24.0, 96.0)`).
const ASS_MIN_FONT_SIZE: i64 = 24;

/// Bottom margin of the lower slot (bottom-anchored). The widget is
/// `Positioned(bottom: 0)` with 16px container padding; 45 leaves a little
/// TV-overscan headroom while keeping the same relative geometry.
const BOTTOM_SLOT_MARGIN_V: i64 = 45;

/// Margin of the upper slot = lower slot + font size + the widget's 4px
/// column gap. Both lines therefore stack at the bottom of the screen,
/// exactly like the widget's Column.
const TOP_SLOT_MARGIN_V: i64 = BOTTOM_SLOT_MARGIN_V + ASS_FONT_SIZE + 4;

/// Horizontal margins of a slot (PlayRes 1280px): matches the widget's 24px
/// container padding. A line may not exceed the width between them — the
/// budget for the `FittedBox` down-scale.
const SLOT_MARGIN_H: i64 = 24;

/// Estimate how wide `text` renders at `font_size` (PlayRes pixels) and
/// return the `\fs` override that fits it into the slot width like the
/// widget's `FittedBox(fit: BoxFit.scaleDown)`. Returns `None` when no
/// down-scale is needed.
///
/// Rough per-glyph metrics: CJK/fullwidth ≈ 1.0em, Latin ≈ 0.55em, space ≈
/// 0.35em. The CJK estimate deliberately overshoots (measured ~0.76em in
/// Microsoft YaHei via libass) so a down-scaled line is guaranteed to fit
/// on one line — a wrap would collide with the other slot — even on hosts
/// whose CJK font really is 1.0em (e.g. Noto on Android). The trade-off is
/// that 26–33-char CJK lines render up to ~15% smaller than the widget.
fn scaled_font_size(text: &str, font_size: i64) -> Option<i64> {
    let mut em: f64 = 0.0;
    for c in text.chars() {
        em += match c {
            ' ' => 0.35,
            c if (0x3000..=0x9FFF).contains(&(c as u32))
                || (0xF900..=0xFAFF).contains(&(c as u32))
                || (0xFF00..=0xFFEF).contains(&(c as u32)) =>
            {
                1.0
            }
            _ => 0.55,
        };
    }
    let est_width = em * font_size as f64;
    let budget = (1280 - 2 * SLOT_MARGIN_H) as f64;
    if est_width <= budget {
        return None;
    }
    let scaled = ((font_size as f64 * budget / est_width).round() as i64)
        .clamp(ASS_MIN_FONT_SIZE, font_size);
    (scaled < font_size).then_some(scaled)
}

/// The `{\fsN}` override for a line, if it needs down-scaling.
fn scale_override(text: &str) -> String {
    match scaled_font_size(text, ASS_FONT_SIZE) {
        Some(n) => format!("{{\\fs{n}}}"),
        None => String::new(),
    }
}

/// Default pending color (ARGB), mirroring `LyricLineWidget`'s
/// `Colors.white70`. Used to detect "no channel colors" so the style
/// defaults render; the style line carries the same value in ASS
/// `AABBGGRR` encoding. (The default done color, `Colors.yellow`, is only
/// ever referenced by the style line itself.)
const DEFAULT_PENDING_ARGB: u32 = 0xB3FF_FFFF;

/// Convert LRC/BLRC lyrics to a WebVTT document.
///
/// `video_offset_ms` shifts all cues onto the display (video) timeline:
/// video time = audio time - video_offset. When the content is not
/// recognizable as lyrics (empty, or no format detected), an empty-but-valid
/// `"WEBVTT\n\n"` document is returned so the caller can decide to attach or
/// skip the text track. Genuine parse failures surface as `Err`.
pub fn lyrics_to_webvtt(content: &str, video_offset_ms: i64) -> Result<String, String> {
    if beadline_lyrics::detect_format(content).is_none() {
        return Ok(String::from("WEBVTT\n\n"));
    }

    let doc = parse_lyrics(content).map_err(|e| e.to_string())?;

    let metadata_offset_ms = doc.metadata.offset.num_milliseconds();

    let mut out = String::from("WEBVTT\n\n");

    for (idx, line) in doc.lines.iter().enumerate() {
        // Cue on the video timeline: line start − metadata offset − video offset.
        let start_ms =
            (line.start.num_milliseconds() - metadata_offset_ms - video_offset_ms).max(0);

        let end_ms = line
            .duration
            .map(|d| d.num_milliseconds())
            .or_else(|| {
                doc.lines
                    .get(idx + 1)
                    .map(|next| next.start.num_milliseconds() - line.start.num_milliseconds())
            })
            .unwrap_or(DEFAULT_LINE_DURATION_MS)
            .max(1);

        // Guard against zero/negative durations produced by a bad offset.
        let end_ms = if end_ms <= 0 {
            DEFAULT_LINE_DURATION_MS
        } else {
            end_ms
        };

        let _ = writeln!(
            out,
            "{} --> {}",
            format_ts(start_ms),
            format_ts(start_ms + end_ms)
        );
        let _ = writeln!(out, "{}\n", escape_cue_text(&line.text));
    }

    Ok(out)
}

/// Format milliseconds as `HH:MM:SS.mmm` (WebVTT requires hours).
fn format_ts(ms: i64) -> String {
    let ms = ms.max(0);
    let hours = ms / 3_600_000;
    let minutes = (ms % 3_600_000) / 60_000;
    let seconds = (ms % 60_000) / 1_000;
    let millis = ms % 1_000;
    format!("{hours:02}:{minutes:02}:{seconds:02}.{millis:03}")
}

/// Escape characters that WebVTT treats as markup (`&`, `<`, `>`).
fn escape_cue_text(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for ch in text.chars() {
        match ch {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            _ => out.push(ch),
        }
    }
    out
}

// ---- ASS burn-in ----

/// A cue window on the display (video) timeline, in milliseconds.
///
/// `fill_ms` is how long the karaoke sweep takes — the widget's progress
/// total (`line.duration ?? next.start - line.start ?? 5s`). `end_ms` is when
/// the line *disappears*: the fill total plus `LYRIC_FADE_DELAY_MS`, cut off
/// at the next line's start (once the next line begins it becomes "current"
/// and the old one vanishes).
struct Cue {
    start_ms: i64,
    end_ms: i64,
    fill_ms: i64,
}

/// Compute the cue window for one line on the video timeline: line start −
/// metadata offset − video offset (same shift the WebVTT path applies).
fn cue_times(doc: &LyricsDocument, idx: usize, video_offset_ms: i64) -> Cue {
    let line = &doc.lines[idx];
    let metadata_offset_ms = doc.metadata.offset.num_milliseconds();
    let shifted = |raw_ms: i64| (raw_ms - metadata_offset_ms - video_offset_ms).max(0);
    let start_ms = shifted(line.start.num_milliseconds());
    let next_start_ms = doc
        .lines
        .get(idx + 1)
        .map(|next| shifted(next.start.num_milliseconds()));
    // The widget's progress total: prescribed duration, else the gap to the
    // next line, else the 5s default.
    let fill_ms = line
        .duration
        .map(|d| d.num_milliseconds())
        .or_else(|| next_start_ms.map(|n| n - start_ms).filter(|gap| *gap > 0))
        .unwrap_or(DEFAULT_LINE_DURATION_MS)
        .max(1);
    // The line hides `LYRIC_FADE_DELAY_MS` after its duration — or once the
    // next line starts, whichever comes first. Without a duration the widget
    // uses the 5s default for the hide point too.
    let hide_ms = start_ms
        + line
            .duration
            .map(|d| d.num_milliseconds())
            .unwrap_or(DEFAULT_LINE_DURATION_MS)
        + LYRIC_FADE_DELAY_MS;
    let end_ms = next_start_ms.map(|n| n.min(hide_ms)).unwrap_or(hide_ms);
    Cue {
        start_ms,
        end_ms: end_ms.max(start_ms),
        fill_ms,
    }
}

/// The dimmed preview window for a next line: the last
/// `NEXT_LINE_PREVIEW_THRESHOLD_MS` before its start (the widget shows the
/// preview while `timeUntilNext` is within the threshold and positive).
fn preview_window(cur_start_ms: i64, next_start_ms: i64) -> (i64, i64) {
    (
        cur_start_ms.max(next_start_ms - NEXT_LINE_PREVIEW_THRESHOLD_MS),
        next_start_ms,
    )
}

/// Convert LRC/BLRC lyrics to an ASS document for ffmpeg's `ass` burn-in
/// filter, matching the app's KTV "screen" lyric mode.
///
/// Returns `None` when the content is not recognizable as lyrics (caller then
/// skips burn-in). Genuine parse failures surface as `Err`.
///
/// Notes on parity with the app:
/// - Base font size 48 at PlayRes 720p — slightly larger than the app's
///   `(720/480)*28` = 42 for TV viewing distance. Long lines are down-scaled
///   per event (`\fs`), mirroring the widget's `FittedBox(fit:
///   BoxFit.scaleDown)`, so 48 is the maximum size.
/// - Layout: both lines bottom-anchored and stacked 4px apart like the
///   widget's `Positioned(bottom: 0)` Column — odd index on the left/upper
///   slot (`\an1`, MarginV 91), even on the right/lower slot (`\an3`,
///   MarginV 45); the next line previews dimmed on the opposite slot during
///   the last 10s before it starts (and before the first line).
/// - Timing: the current line stays visible until the next line starts, or
///   `line duration + 3s` (`lyricFadeDelay`) afterwards — matching the
///   widget's fade delay.
/// - `\kf` karaoke: text starts in SecondaryColour (white70, the app's
///   pending color) and sweeps into PrimaryColour (yellow, the app's done
///   color) left-to-right over each word's duration. Channel colors from the
///   BLRC header override the defaults per word (`\1c`/`\2c`), resolved from
///   the same document the app widgets render (see `karaoke_text`).
/// - Not reproducible in a burned stream: the countdown dots (they depend on
///   the gap threshold and are pure UI state), the background gradient, the
///   `maxLines: 2` ellipsis of pathologically long lines (ASS wraps them
///   instead; the down-scale prevents most wrapping), and the per-word
///   font-weight switch during the sweep (ASS applies one weight per `\kf`
///   segment).
pub fn lyrics_to_ass(content: &str, video_offset_ms: i64) -> Result<Option<String>, String> {
    if beadline_lyrics::detect_format(content).is_none() {
        return Ok(None);
    }
    let doc = parse_lyrics(content).map_err(|e| e.to_string())?;
    if doc.lines.is_empty() {
        return Ok(None);
    }

    let font = if cfg!(windows) {
        // Covers CJK + Latin on desktop hosts.
        "Microsoft YaHei"
    } else {
        // Mobile hosts: fontconfig maps this to the system font (Roboto /
        // Noto), which includes CJK coverage.
        "sans-serif"
    };

    let mut out = String::with_capacity(1024);
    out.push_str("[Script Info]\n");
    out.push_str("ScriptType: v4.00+\n");
    out.push_str("PlayResX: 1280\nPlayResY: 720\n");
    out.push_str("ScaledBorderAndShadow: yes\n");
    out.push_str("WrapStyle: 0\n\n");

    out.push_str("[V4+ Styles]\n");
    out.push_str("Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n");
    // Main: karaoke fill. With libass `\kf`/`\K`, the text starts in
    // SecondaryColour and sweeps into PrimaryColour as it is sung — so
    // Secondary is the pending color (white70, like the app) and Primary is
    // the done color (yellow, like the app).
    let _ = writeln!(out, "Style: Main,{font},{ASS_FONT_SIZE},&H0000FFFF,&H4CFFFFFF,&H00000000,&H96000000,1,0,0,0,100,100,0,0,1,2,1,2,24,24,45,1");
    // Preview: dimmed next line (white70, regular weight), positioned on the
    // opposite side of the current line via per-event alignment.
    let _ = writeln!(out, "Style: Preview,{font},{ASS_FONT_SIZE},&H4CFFFFFF,&H00404040,&H00000000,&H96000000,0,0,0,0,100,100,0,0,1,2,1,2,24,24,45,1");

    out.push_str("\n[Events]\n");
    out.push_str(
        "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n",
    );

    for (idx, line) in doc.lines.iter().enumerate() {
        let cue = cue_times(&doc, idx, video_offset_ms);
        // Same alternating layout as the app (`currentIndex.isOdd`): odd index
        // = current line on the left/upper slot, even = right/lower slot.
        // Both slots are bottom-anchored — the widget is `Positioned(bottom:
        // 0)` with a Column, so the upper line sits `TOP_SLOT_MARGIN_V` and
        // the lower line `BOTTOM_SLOT_MARGIN_V` above the bottom edge.
        let current_upper = idx % 2 == 1;
        let (cur_align, cur_l, cur_r, cur_v) = if current_upper {
            ("\\an1", SLOT_MARGIN_H, 0, TOP_SLOT_MARGIN_V)
        } else {
            ("\\an3", 0, SLOT_MARGIN_H, BOTTOM_SLOT_MARGIN_V)
        };
        let _ = writeln!(
            out,
            "Dialogue: 0,{},{},Main,,{cur_l},{cur_r},{cur_v},,{{{cur_align}}}{}{}",
            format_ass_ts(cue.start_ms),
            format_ass_ts(cue.end_ms),
            scale_override(&line.text),
            karaoke_text(&doc, line, cue.fill_ms)
        );
        // Preview the next line dimmed on the opposite side during the last
        // `NEXT_LINE_PREVIEW_THRESHOLD_MS` before it starts (the widget shows
        // it while `timeUntilNext` is positive and within the threshold), in
        // the next line's *pending* color (channel `colorPending`, else
        // white70).
        if let Some(next) = doc.lines.get(idx + 1) {
            let metadata_offset_ms = doc.metadata.offset.num_milliseconds();
            let next_start_ms =
                (next.start.num_milliseconds() - metadata_offset_ms - video_offset_ms).max(0);
            if next_start_ms > cue.start_ms {
                let (preview_start_ms, preview_end_ms) =
                    preview_window(cue.start_ms, next_start_ms);
                let (prev_align, prev_l, prev_r, prev_v) = if current_upper {
                    ("\\an3", 0, SLOT_MARGIN_H, BOTTOM_SLOT_MARGIN_V)
                } else {
                    ("\\an1", SLOT_MARGIN_H, 0, TOP_SLOT_MARGIN_V)
                };
                let preview_override = match resolve_colors(&doc, &next.channels).1 {
                    Some(c) if c != DEFAULT_PENDING_ARGB => {
                        // `\1c` alone keeps the style's white70 alpha, so the
                        // inverted alpha is always emitted too.
                        let mut o = String::from("{\\1c&H");
                        let _ = write!(
                            o,
                            "{:02X}{:02X}{:02X}&\\1a&H{:02X}&",
                            c & 0xFF,
                            (c >> 8) & 0xFF,
                            (c >> 16) & 0xFF,
                            0xFF - ((c >> 24) & 0xFF)
                        );
                        o.push('}');
                        o
                    }
                    _ => String::new(),
                };
                let _ = writeln!(
                    out,
                    "Dialogue: 0,{},{},Preview,,{prev_l},{prev_r},{prev_v},,{{{prev_align}}}{}{preview_override}{}",
                    format_ass_ts(preview_start_ms),
                    format_ass_ts(preview_end_ms),
                    scale_override(&next.text),
                    escape_ass_text(&next.text)
                );
            }
        }
    }

    // Before the first line the widget still previews it dimmed (`getLineIndexAt`
    // is -1, `currentIndex.isOdd` is true → preview on the right/lower slot),
    // for up to `NEXT_LINE_PREVIEW_THRESHOLD_MS` before the line starts.
    if let Some(first) = doc.lines.first() {
        let metadata_offset_ms = doc.metadata.offset.num_milliseconds();
        let first_start_ms =
            (first.start.num_milliseconds() - metadata_offset_ms - video_offset_ms).max(0);
        if first_start_ms > 0 {
            let (preview_start_ms, preview_end_ms) = preview_window(0, first_start_ms);
            let preview_override = match resolve_colors(&doc, &first.channels).1 {
                Some(c) if c != DEFAULT_PENDING_ARGB => {
                    let mut o = String::from("{\\1c&H");
                    let _ = write!(
                        o,
                        "{:02X}{:02X}{:02X}&\\1a&H{:02X}&",
                        c & 0xFF,
                        (c >> 8) & 0xFF,
                        (c >> 16) & 0xFF,
                        0xFF - ((c >> 24) & 0xFF)
                    );
                    o.push('}');
                    o
                }
                _ => String::new(),
            };
            let _ = writeln!(
                out,
                "Dialogue: 0,{},{},Preview,,0,{SLOT_MARGIN_H},{},,{{\\an3}}{}{preview_override}{}",
                format_ass_ts(preview_start_ms),
                format_ass_ts(preview_end_ms),
                BOTTOM_SLOT_MARGIN_V,
                scale_override(&first.text),
                escape_ass_text(&first.text)
            );
        }
    }

    Ok(Some(out))
}

/// Build the `\kf`-tagged karaoke text for a line: word-level fill when the
/// line carries word timing (BLRC), otherwise a whole-line fill sweep (LRC).
///
/// `\kf` (identical to `\K`) produces the smooth left-to-right sweep from
/// SecondaryColour (white70, pending) to PrimaryColour (yellow, done) over
/// each syllable's duration — the same visual as the app's per-word fill.
/// (`\k` would switch colors instantly, which does not match.)
///
/// Word texts already include their surrounding whitespace (the parser keeps
/// literal character runs), so concatenation preserves spacing for both
/// spaced (Latin) and unspaced (CJK) lyrics.
///
/// Channel colors are resolved from the *same* `LyricsDocument` the app's
/// widgets render from (single source of truth): words with channel
/// assignments get inline `\1c`/`\2c` overrides in the done/pending colors
/// resolved by `resolve_colors`, and words without a channel reset to the
/// style defaults with `\r`. This mirrors `LyricLineWidget._resolveWordColors`
/// in `lib/models/lyrics_extensions.dart`.
fn karaoke_text(doc: &LyricsDocument, line: &LyricLine, line_dur_ms: i64) -> String {
    let has_word_timing = line.words.iter().any(|w| w.duration > Duration::zero());
    if !has_word_timing {
        let cs = (line_dur_ms / 10).max(1);
        let mut out = String::new();
        let cur = resolve_colors(doc, &line.channels);
        if cur != (None, None) {
            out.push_str(&color_override(cur.0, cur.1));
        }
        let _ = write!(out, "{{\\kf{cs}}}{}", escape_ass_text(&line.text));
        return out;
    }

    let mut out = String::new();
    let mut filled_cs: i64 = 0;
    // The override tags of the previous word; `\r` resets to the style
    // defaults (yellow/white70) when a channel-less word follows.
    let mut last_colors = (None, None);
    for w in &line.words {
        if w.text.is_empty() && w.duration.is_zero() {
            continue;
        }
        let ch_ids = if w.channels.is_empty() {
            &line.channels
        } else {
            &w.channels
        };
        let cur = resolve_colors(doc, ch_ids);
        if cur != last_colors {
            out.push_str(&color_override(cur.0, cur.1));
            last_colors = cur;
        }
        let start_cs = (w.rel_start.num_milliseconds() / 10).max(0);
        // Pause the fill across gaps between words (incl. before the first).
        if start_cs > filled_cs {
            let _ = write!(out, "{{\\kf{}}}", start_cs - filled_cs);
            filled_cs = start_cs;
        }
        let dur_cs = (w.duration.num_milliseconds() / 10).max(1);
        let _ = write!(out, "{{\\kf{dur_cs}}}{}", escape_ass_text(&w.text));
        filled_cs += dur_cs;
    }
    if out.is_empty() {
        // Words existed but all were empty (channel switches only) —fall
        // back to a whole-line fill.
        let cs = (line_dur_ms / 10).max(1);
        let mut fallback = String::new();
        let cur = resolve_colors(doc, &line.channels);
        if cur != (None, None) {
            fallback.push_str(&color_override(cur.0, cur.1));
        }
        let _ = write!(fallback, "{{\\kf{cs}}}{}", escape_ass_text(&line.text));
        return fallback;
    }
    out
}

/// Resolve the done/pending karaoke colors (ARGB) for a set of channel ids,
/// mirroring `LyricLineExt._resolveWordColors` in the app:
///
/// - Empty channels —`(None, None)` (use the style defaults).
/// - A channel whose id equals `ids.join(",")` is a *compound* override:
///   done = its `colorDone` ?? `colorPending`, pending = its `colorPending`.
/// - Otherwise each id is looked up separately and the per-channel colors are
///   blended (per-component average, floor) —`blendColors` in the app.
fn resolve_colors(doc: &LyricsDocument, ch_ids: &[String]) -> (Option<u32>, Option<u32>) {
    if ch_ids.is_empty() {
        return (None, None);
    }
    let compound = ch_ids.join(",");
    if let Some(cfg) = doc.metadata.channels.iter().find(|c| c.id == compound) {
        let done = parse_hex_color(cfg.color_done.as_deref().unwrap_or(""))
            .or_else(|| parse_hex_color(cfg.color_pending.as_deref().unwrap_or("")));
        let pending = parse_hex_color(cfg.color_pending.as_deref().unwrap_or(""));
        return (done, pending);
    }
    let mut done_colors = Vec::new();
    let mut pending_colors = Vec::new();
    for id in ch_ids {
        if let Some(cfg) = doc.metadata.channels.iter().find(|c| &c.id == id) {
            if let Some(c) = parse_hex_color(cfg.color_done.as_deref().unwrap_or(""))
                .or_else(|| parse_hex_color(cfg.color_pending.as_deref().unwrap_or("")))
            {
                done_colors.push(c);
            }
            if let Some(c) = parse_hex_color(cfg.color_pending.as_deref().unwrap_or("")) {
                pending_colors.push(c);
            }
        }
    }
    (blend_argb(&done_colors), blend_argb(&pending_colors))
}

/// `#RRGGBB` or `#AARRGGBB` —ARGB. 6-digit hex gets fully opaque alpha.
fn parse_hex_color(hex: &str) -> Option<u32> {
    let h = hex.strip_prefix('#').unwrap_or(hex);
    match h.len() {
        6 => u32::from_str_radix(h, 16).ok().map(|v| 0xFF00_0000 | v),
        8 => u32::from_str_radix(h, 16).ok(),
        _ => None,
    }
}

/// Per-component average (floor) of ARGB colors; `None` when empty.
fn blend_argb(colors: &[u32]) -> Option<u32> {
    if colors.is_empty() {
        return None;
    }
    if colors.len() == 1 {
        return Some(colors[0]);
    }
    let mut r = 0u32;
    let mut g = 0u32;
    let mut b = 0u32;
    let mut a = 0u32;
    for &c in colors {
        r += (c >> 16) & 0xFF;
        g += (c >> 8) & 0xFF;
        b += c & 0xFF;
        a += (c >> 24) & 0xFF;
    }
    let n = colors.len() as u32;
    Some((a / n) << 24 | (r / n) << 16 | (g / n) << 8 | (b / n))
}

/// Inline color override for one karaoke segment: `\1c`/`\2c` set the done /
/// pending fill colors in BBGGRR (the same encoding `\c` uses in ASS, as
/// probased against libass). ASS alpha is inverted vs ARGB (`&H00&` =
/// opaque), and `\c` alone leaves the style's alpha in place —so `\1a`/`\2a`
/// are *always* emitted as `0xFF - argb_alpha`. `(None, None)` resets to the
/// style's defaults with `\r`.
fn color_override(done: Option<u32>, pending: Option<u32>) -> String {
    let (Some(d), Some(p)) = (done, pending) else {
        return String::from("{\\r}");
    };
    let mut out = String::from("{\\1c&H");
    let _ = write!(
        out,
        "{:02X}{:02X}{:02X}&\\1a&H{:02X}&\\2c&H",
        d & 0xFF,
        (d >> 8) & 0xFF,
        (d >> 16) & 0xFF,
        0xFF - ((d >> 24) & 0xFF)
    );
    let _ = write!(
        out,
        "{:02X}{:02X}{:02X}&\\2a&H{:02X}&",
        p & 0xFF,
        (p >> 8) & 0xFF,
        (p >> 16) & 0xFF,
        0xFF - ((p >> 24) & 0xFF)
    );
    out.push('}');
    out
}

/// Format milliseconds as `H:MM:SS.cc` (ASS centisecond timestamps).
fn format_ass_ts(ms: i64) -> String {
    let ms = ms.max(0);
    let hours = ms / 3_600_000;
    let minutes = (ms % 3_600_000) / 60_000;
    let seconds = (ms % 60_000) / 1_000;
    let centis = (ms % 1_000) / 10;
    format!("{hours}:{minutes:02}:{seconds:02}.{centis:02}")
}

/// Escape ASS markup characters and normalize newlines (`\N`).
fn escape_ass_text(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for ch in text.chars() {
        match ch {
            '\\' => out.push_str("\\\\"),
            '{' => out.push_str("\\{"),
            '}' => out.push_str("\\}"),
            '\n' => out.push_str("\\N"),
            '\r' => {}
            _ => out.push(ch),
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    const BLRC_SAMPLE: &str = r#"###
[meta]
title = "Test Song"
artist = "Test Artist"
[channels.default]
###
[default | 0:00.500 | +0:02] Hello <0.500>world
[default | 0:02.700 | +0:02] Second line
"#;

    // --- WebVTT -------------------------------------------------------------

    #[test]
    fn blrc_to_vtt_basic() {
        let vtt = lyrics_to_webvtt(BLRC_SAMPLE, 0).unwrap();
        assert!(vtt.starts_with("WEBVTT\n"));
        // No metadata offset in BLRC: first line at 500ms, duration 2s.
        assert!(vtt.contains("00:00:00.500 --> 00:00:02.500"));
        // Second line: 2700ms, duration 2s.
        assert!(vtt.contains("00:00:02.700 --> 00:00:04.700"));
        assert!(vtt.contains("Hello world"));
        assert!(vtt.contains("Second line"));
    }

    #[test]
    fn vtt_respects_video_offset() {
        let vtt = lyrics_to_webvtt(BLRC_SAMPLE, 500).unwrap();
        // 2700ms - 500ms(video) = 2200ms.
        assert!(vtt.contains("00:00:02.200 --> 00:00:04.200"));
    }

    #[test]
    fn vtt_applies_lrc_metadata_offset() {
        // LRC offset semantics match the in-app widgets:
        // display_time = line.start - metadata.offset.
        let content = "[offset:1000]\n[00:02.700]Second line";
        let vtt = lyrics_to_webvtt(content, 0).unwrap();
        // 2700ms - 1000ms = 1700ms.
        assert!(vtt.contains("00:00:01.700 -->"));
    }

    #[test]
    fn vtt_clamps_negative_cues() {
        let content = "[offset:5000]\n[00:02.700]Second line";
        let vtt = lyrics_to_webvtt(content, 0).unwrap();
        // 2700 - 5000 < 0 -> clamped to 00:00:00.000.
        assert!(vtt.contains("00:00:00.000 -->"));
    }

    #[test]
    fn vtt_escapes_markup() {
        let content = "[00:01.00]A <b>bold</b> & more";
        let vtt = lyrics_to_webvtt(content, 0).unwrap();
        assert!(vtt.contains("A &lt;b&gt;bold&lt;/b&gt; &amp; more"));
    }

    #[test]
    fn vtt_empty_document() {
        let vtt = lyrics_to_webvtt("", 0).unwrap();
        assert_eq!(vtt, "WEBVTT\n\n");
    }

    #[test]
    fn vtt_none_format_strings_are_accepted() {
        // A doc with no lines content (e.g. metadata only) still yields valid VTT.
        let vtt = lyrics_to_webvtt("[ti:Blank]\n", 0).unwrap();
        assert_eq!(vtt, "WEBVTT\n\n");
    }

    #[test]
    fn ts_format() {
        assert_eq!(format_ts(0), "00:00:00.000");
        assert_eq!(format_ts(1_234_567), "00:20:34.567");
        assert_eq!(format_ts(3_661_000), "01:01:01.000");
    }

    // --- ASS ----------------------------------------------------------------

    #[test]
    fn blrc_to_ass_karaoke() {
        let ass = lyrics_to_ass(BLRC_SAMPLE, 0).unwrap().unwrap();
        assert!(ass.starts_with("[Script Info]\n"));
        // The line has a prescribed 2s duration: "Hello " (zero-duration word)
        // receives the remaining 1500ms, "world" keeps its 500ms tag.
        // Line 0 is even -> current line on the right/lower slot (\an3).
        assert!(ass.contains("{\\an3}{\\kf150}Hello {\\kf50}world"));
        // Second line (odd) -> left/upper slot (\an1), single word, full 2s.
        assert!(ass.contains("{\\an1}{\\kf200}Second line"));
        // Timestamps in ASS format: line 0 ends when line 1 starts (2700ms,
        // well before its 5500ms fade point); the last line lingers its full
        // 2s + 3s fade delay -> 7700ms. Slots are bottom-anchored (45 lower,
        // 91 upper).
        assert!(ass.contains("Dialogue: 0,0:00:00.50,0:00:02.70,Main,,0,24,45,,{\\an3}"));
        assert!(ass.contains("Dialogue: 0,0:00:02.70,0:00:07.70,Main,,24,0,97,,{\\an1}"));
    }

    #[test]
    fn ass_previews_next_line() {
        let ass = lyrics_to_ass(BLRC_SAMPLE, 0).unwrap().unwrap();
        // Line 1's window previews line 2 (dimmed) on the opposite slot of
        // line 0's even index -> left/upper (\an1), until line 2 starts.
        assert!(
            ass.contains("Dialogue: 0,0:00:00.50,0:00:02.70,Preview,,24,0,97,,{\\an1}Second line")
        );
        // Intro preview: before line 0 (it starts at 500ms > 0) the first
        // line is dimmed on the lower slot until it starts, like the widget.
        assert!(
            ass.contains("Dialogue: 0,0:00:00.00,0:00:00.50,Preview,,0,24,45,,{\\an3}Hello world")
        );
        // 2 Main + 1 next-line preview + 1 intro preview events.
        assert_eq!(ass.matches("Dialogue: 0,").count(), 4);
    }

    #[test]
    fn ass_previews_large_gap_only_in_final_seconds() {
        // A 15s gap between lines: the app previews the next line only while
        // `timeUntilNext` is within 10s, so the Preview event covers the last
        // 10s of the window (6000..16000), not the whole window.
        let content = "[00:01.00]A\n[00:16.00]B";
        let ass = lyrics_to_ass(content, 0).unwrap().unwrap();
        // 2 Main + intro preview (0..1000) + the final-10s preview.
        assert_eq!(ass.matches("Dialogue: 0,").count(), 4);
        assert!(ass.contains("Dialogue: 0,0:00:06.00,0:00:16.00,Preview,"));
        // Line 0's LRC word carries the gap duration (15s), so — exactly like
        // the widget, whose `lineEnd = start + duration` — it stays current
        // until line 1 starts at 16s; the 3s fade delay never applies.
        assert!(ass.contains("Dialogue: 0,0:00:01.00,0:00:16.00,Main"));
        // The last line has no duration: 5s default + 3s fade delay.
        assert!(ass.contains("Dialogue: 0,0:00:16.00,0:00:24.00,Main"));
    }

    #[test]
    fn ass_styles_match_screen_mode() {
        let ass = lyrics_to_ass(BLRC_SAMPLE, 0).unwrap().unwrap();
        // Base font 48 (deliberately larger than the app's 42 for TV viewing
        // distance); yellow primary (done, \k converts into it) + white70
        // secondary (pending); bold current line, regular preview (which
        // stays entirely white70 since it carries no \k).
        assert!(ass.contains("Style: Main,Microsoft YaHei,48,&H0000FFFF,&H4CFFFFFF,"));
        assert!(ass.contains("Style: Preview,Microsoft YaHei,48,&H4CFFFFFF"));
        // No fades: the app switches lines instantly.
        assert!(!ass.contains("\\fad"));
    }

    #[test]
    fn ass_downscales_long_lines() {
        // The widget wraps text in `FittedBox(fit: BoxFit.scaleDown)`, so
        // long lines shrink to fit the slot width instead of wrapping. The
        // burn-in mirrors that with a per-event `\fs` override.
        // 26 CJK chars = 26em x 48 = 1248px > 1232 budget -> \fs47.
        let content = "[00:01.00]这是一句特别长的歌词用来测试自动缩放应该没有任何问题";
        let ass = lyrics_to_ass(content, 0).unwrap().unwrap();
        assert!(ass.contains("{\\an3}{\\fs47}{\\kf500}"));
        // ...and that short lines carry none (BLRC_SAMPLE fits at 48).
        let short = lyrics_to_ass(BLRC_SAMPLE, 0).unwrap().unwrap();
        assert!(!short.contains("\\fs"));
    }

    #[test]
    fn ass_scaled_font_size_math() {
        // Latin-heavy: 57 chars ~= 31.35em -> 39.
        assert_eq!(
            scaled_font_size(
                "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZabcde",
                48
            ),
            Some(39)
        );
        // Short lines fit at 48 -> no override.
        assert_eq!(scaled_font_size("Hello world", 48), None);
        // CJK: 28 chars = 1344px -> 44; 40 chars -> 31; 60 chars -> clamped
        // at the app's minimum of 24.
        assert_eq!(
            scaled_font_size(
                "一二三四五六七八九十一二三四五六七八九十一二三四五六七八",
                48
            ),
            Some(44)
        );
        assert_eq!(
            scaled_font_size(
                "一二三四五六七八九十一二三四五六七八九十一二三四五六七八九十一二三四五六七八九十",
                48
            ),
            Some(31)
        );
        assert_eq!(
            scaled_font_size("一二三四五六七八九十一二三四五六七八九十一二三四五六七八九十一二三四五六七八九十一二三四五六七八九十一二三四五六七八九十", 48),
            Some(24)
        );
    }

    #[test]
    fn ass_applies_channel_colors() {
        // Channel colors live in the BLRC header; the burn-in resolves them
        // from the same document the app widgets render (single source of
        // truth), as inline \1c/\2c overrides in BBGGRR per karaoke segment.
        let content = r##"###
[channels.s1]
lyrics.colorPending = "#FFFFFFFF"
lyrics.colorDone = "#FFFF0000"
[channels.s2]
lyrics.colorPending = "#FF00FFFF"
lyrics.colorDone = "#FFFFFF00"
###
[s1 | 0:00.500 | +0:02] 你好 <[s2] .700>世界
"##;
        let ass = lyrics_to_ass(content, 0).unwrap().unwrap();
        // "你好" on s1: done red (ARGB FFFF0000 -> BBGGRR 0000FF), pending white.
        assert!(ass.contains("{\\an3}{\\1c&H0000FF&\\1a&H00&\\2c&HFFFFFF&\\2a&H00&}{\\kf"));
        // "世界" on s2: done yellow (FFFFFF00 -> BBGGRR 00FFFF), pending cyan.
        assert!(ass.contains("{\\1c&H00FFFF&\\1a&H00&\\2c&HFFFF00&\\2a&H00&}{\\kf"));
    }

    #[test]
    fn ass_blends_channel_colors() {
        // A word on two channels blends their colors (per-component average,
        // floor) —the same `blendColors` the app applies. Both words carry
        // the same channels, so the override tag is emitted once (deduped).
        let content = r##"###
[channels.a]
lyrics.colorDone = "#FFFF0000"
lyrics.colorPending = "#FF000000"
[channels.b]
lyrics.colorDone = "#FF000000"
lyrics.colorPending = "#FF0000FF"
###
[a, b | 0:00.500 | +0:02] 你好 <[a, b] .700>世界
"##;
        let ass = lyrics_to_ass(content, 0).unwrap().unwrap();
        // done: red(FF0000) + black(000000) -> 7F0000 -> BBGGRR 00007F;
        // pending: black + blue(0000FF) -> 00007F -> BBGGRR 7F0000.
        assert!(ass.contains("{\\an3}{\\1c&H00007F&\\1a&H00&\\2c&H7F0000&\\2a&H00&}{\\kf"));
        // Second word shares the colors: no repeated tag, fill continues.
        assert!(ass.contains("{\\kf130}你好 {\\kf70}世界"));
        assert_eq!(ass.matches("\\1c&H00007F&\\1a&H00&").count(), 1);
    }

    #[test]
    fn ass_compound_channel_override() {
        // A channel config whose id is the joined ids ("a,b", no space — matching the app's `channels.join(',')` lookup) overrides the
        // blend for words on both channels.
        let content = r##"###
[channels.a]
lyrics.colorDone = "#FFFF0000"
lyrics.colorPending = "#FF000000"
[channels.b]
lyrics.colorDone = "#FF000000"
lyrics.colorPending = "#FF0000FF"
[channels."a,b"]
lyrics.colorDone = "#FF00FF00"
lyrics.colorPending = "#FFFFFFFF"
###
[a, b | 0:00.500 | +0:02] 你好
"##;
        let ass = lyrics_to_ass(content, 0).unwrap().unwrap();
        // Compound config wins: done green FF00FF00 -> BBGGRR 00FF00, white pending.
        assert!(ass.contains("{\\1c&H00FF00&\\1a&H00&\\2c&HFFFFFF&\\2a&H00&}{\\kf"));
    }

    #[test]
    fn ass_reverts_to_default_colors() {
        // A word whose channel carries no colors after a colored channel word
        // resets to the style defaults (yellow/white70) via \r.
        let content = r##"###
[channels.s1]
lyrics.colorDone = "#FFFF0000"
lyrics.colorPending = "#FFFFFFFF"
[channels.s2]
###
[default | 0:00.500 | +0:01.400] <[s1] .700>世界 <[s2] .700>plain
"##;
        let ass = lyrics_to_ass(content, 0).unwrap().unwrap();
        assert!(
            ass.contains("{\\an3}{\\1c&H0000FF&\\1a&H00&\\2c&HFFFFFF&\\2a&H00&}{\\kf70}世界 {\\r}")
        );
    }

    #[test]
    fn ass_preview_uses_channel_pending_color() {
        // The dimmed next-line preview draws in the next line's channel
        // pending color (like the app), not always white70.
        let content = r##"###
[channels.s1]
lyrics.colorPending = "#FF00FFFF"
lyrics.colorDone = "#FF0000FF"
###
[s1 | 0:00.500 | +0:02] First
[s1 | 0:02.700 | +0:02] Second
"##;
        let ass = lyrics_to_ass(content, 0).unwrap().unwrap();
        // Preview of "Second" (s1 pending cyan FF00FFFF -> BBGGRR FFFF00),
        // on the opposite slot of line 0's even index -> left/upper (\an1),
        // until line 1 starts at 2700ms.
        assert!(ass.contains(
            "Dialogue: 0,0:00:00.50,0:00:02.70,Preview,,24,0,97,,{\\an1}{\\1c&HFFFF00&\\1a&H00&}Second"
        ));
    }

    #[test]
    fn ass_respects_video_offset() {
        let ass = lyrics_to_ass(BLRC_SAMPLE, 500).unwrap().unwrap();
        // Line 0: 500-500 = 0, ends when line 1 starts at 2200ms.
        assert!(ass.contains("Dialogue: 0,0:00:00.00,0:00:02.20,Main"));
        // Last line: 2200 + 2s + 3s fade delay = 7200ms.
        assert!(ass.contains("Dialogue: 0,0:00:02.20,0:00:07.20,Main"));
    }

    #[test]
    fn ass_applies_lrc_metadata_offset() {
        let content = "[offset:1000]\n[00:02.700]Second line";
        let ass = lyrics_to_ass(content, 0).unwrap().unwrap();
        // 2700ms - 1000ms = 1700ms; the last line spans the 5s default plus
        // the 3s fade delay -> 9700ms.
        assert!(ass.contains("Dialogue: 0,0:00:01.70,0:00:09.70,Main"));
    }

    #[test]
    fn ass_lrc_line_fill() {
        let content = "[00:01.00]First line\n[00:03.00]Second line";
        let ass = lyrics_to_ass(content, 0).unwrap().unwrap();
        // Prefix-style LRC lines carry no word timing -> whole-line sweeps:
        // first line fills over 2s, the last over the 5s default.
        assert!(ass.contains("{\\kf200}First line"));
        assert!(ass.contains("{\\kf500}Second line"));
    }

    #[test]
    fn ass_leading_gap_pauses_fill() {
        // LRC word tags with a leading silent segment: the karaoke fill must
        // pause (empty {\kf} segment) before the first word starts.
        let content = "[00:01.00][00:02.00]A[00:03.00]B";
        let ass = lyrics_to_ass(content, 0).unwrap().unwrap();
        assert!(ass.contains("{\\kf100}{\\kf100}A{\\kf300}B"));
    }

    #[test]
    fn ass_escapes_markup() {
        let content = "[00:01.00]{brace} & <tag> \\ slash";
        let ass = lyrics_to_ass(content, 0).unwrap().unwrap();
        // ASS escapes only `{` `}` and `\`; `&`/`<`/`>` are literal there.
        assert!(ass.contains("\\{brace\\} & <tag> \\\\ slash"));
    }

    #[test]
    fn ass_not_lyrics_is_none() {
        assert_eq!(lyrics_to_ass("", 0).unwrap(), None);
        assert_eq!(lyrics_to_ass("just some text", 0).unwrap(), None);
        assert_eq!(lyrics_to_ass("[ti:Blank]\n", 0).unwrap(), None);
    }

    #[test]
    fn ass_ts_format() {
        assert_eq!(format_ass_ts(0), "0:00:00.00");
        assert_eq!(format_ass_ts(1_234_567), "0:20:34.56");
        assert_eq!(format_ass_ts(3_661_000), "1:01:01.00");
        assert_eq!(format_ass_ts(3_661_050), "1:01:01.05");
    }
}
