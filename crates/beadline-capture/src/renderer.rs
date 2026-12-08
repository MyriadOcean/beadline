//! Lyrics frame renderer using ab_glyph + tiny-skia.
//!
//! Renders BLRC-parsed lyrics into RGBA pixel buffers at each timestamp.
//!
//! The renderer mirrors the Flutter widgets used by the in-app display
//! (`ScreenLyricsWidget` / `RollingLyricsWidget` / `FloatingLyricsWindow`) so
//! a captured frame matches what the device shows for the current lyrics mode
//! and playback settings. `StyleConfig` carries those settings across the
//! bridge; see `LyricRenderer::set_style`.

use ab_glyph::{Font, FontArc, Glyph, PxScale, ScaleFont};
use anyhow::{Context, Result};
use beadline_lyrics::model::{LyricLine, LyricsDocument};
use beadline_lyrics::scene::{CountdownPlace, SceneStyle, ScreenScene};
use beadline_lyrics::timeline::{current_line_index, line_stop};
use std::cell::RefCell;
use std::collections::{HashMap, HashSet};
use std::sync::Arc;
use tiny_skia::{Color, Pixmap};

/// One half-open row range `[start, end)` of the lyric layer that a draw
/// touched. Sorted, disjoint, merged; the pipeline's composite blends
/// exactly these rows and the next frame's clear zeroes exactly the
/// previous frame's set.
pub type RowRange = (u32, u32);

// The in-flight dirty set for the frame being drawn. The pixel writers are
// free functions (they take `&mut Pixmap`), so the set lives in a
// thread-local rather than on `LyricRenderer`; `with_layer` arms it for the
// draw and disarms it before handing the layer to the caller. Keyed by the
// main pixmap's dimensions: `draw_text_glow` rasterises into a private tmp
// pixmap of a different size and must not pollute the frame's set — and
// cannot, because the dimension check skips it.
//
// Marking happens *inside* the writers, from the same bounds that drive the
// writes, so the set cannot drift from the paint: a row is marked iff some
// op wrote (or could have written) it. That makes the lazy clear exact —
// see `LyricRenderer::with_layer`.
thread_local! {
    static DIRTY: RefCell<DirtySet> = const { RefCell::new(DirtySet::EMPTY) };
}

struct DirtySet {
    /// Main-pixmap width; 0 = disarmed (no frame draw in flight).
    w: u32,
    h: u32,
    ranges: Vec<RowRange>,
}

impl DirtySet {
    const EMPTY: Self = Self {
        w: 0,
        h: 0,
        ranges: Vec::new(),
    };
}

/// Mark rows `[y0, y1)` of the frame pixmap dirty. Called by the pixel
/// writers once per glyph / rect / circle / mask. A no-op when no draw is
/// in flight or `(pw, ph)` is not the main pixmap (the glow path's private
/// tmp buffer).
fn mark_rows(pw: u32, ph: u32, y0: i32, y1: i32) {
    if y1 <= y0 {
        return;
    }
    DIRTY.with(|d| {
        let mut d = d.borrow_mut();
        if d.w == 0 || d.w != pw || d.h != ph {
            return;
        }
        let y0 = y0.clamp(0, ph as i32) as u32;
        let y1 = y1.clamp(0, ph as i32) as u32;
        if y0 >= y1 {
            return;
        }
        // Absorb every existing range that overlaps or touches [y0, y1);
        // the set stays sorted and disjoint. The merged range starts at the
        // earliest absorbed start, not at y0 — a new mark whose rows sit
        // *inside* an earlier range must not clip that range's top.
        let idx = d.ranges.partition_point(|&(_, e)| e < y0);
        let mut start = y0;
        let mut end = y1;
        let j = idx;
        while j < d.ranges.len() && d.ranges[j].0 <= end {
            start = start.min(d.ranges[j].0);
            end = end.max(d.ranges[j].1);
            d.ranges.remove(j);
        }
        d.ranges.insert(idx, (start, end));
    });
}

/// A glyph rasterisation is a pure function of the font, glyph id, scale and
/// sub-pixel position. Screen and rolling lyrics repeat the same glyphs at the
/// same positions for many frames while only the karaoke colour/clip changes,
/// so caching the coverage mask removes the expensive outline work from the
/// steady state. The key includes the exact f32 bits — a cached mask may not
/// shift a sub-pixel and still claim requirement 1.
#[derive(Clone, Copy, PartialEq, Eq, Hash)]
struct GlyphKey {
    gid: u16,
    scale: u32,
    x: u32,
    y: u32,
    bold: bool,
}

struct GlyphMask {
    x: i32,
    y: i32,
    w: i32,
    h: i32,
    /// Straight coverage converted exactly as the old per-pixel writer did.
    alpha: Vec<u8>,
}

#[derive(Default)]
struct GlyphCache {
    masks: HashMap<GlyphKey, Arc<GlyphMask>>,
}

impl GlyphCache {
    const MAX_MASKS: usize = 4096;

    fn get(&mut self, font: &FontArc, glyph: Glyph, bold: bool) -> Option<Arc<GlyphMask>> {
        let key = GlyphKey {
            gid: glyph.id.0,
            scale: glyph.scale.x.to_bits(),
            x: glyph.position.x.to_bits(),
            y: glyph.position.y.to_bits(),
            bold,
        };
        if let Some(mask) = self.masks.get(&key) {
            return Some(Arc::clone(mask));
        }
        let mask = Arc::new(rasterize_glyph(font, glyph, bold)?);
        if self.masks.len() >= Self::MAX_MASKS {
            self.masks.clear();
        }
        self.masks.insert(key, Arc::clone(&mask));
        Some(mask)
    }
}

fn rasterize_glyph(font: &FontArc, glyph: Glyph, bold: bool) -> Option<GlyphMask> {
    let outlined = font.outline_glyph(glyph.clone())?;
    let bounds = outlined.px_bounds();
    let bx = bounds.min.x as i32;
    let by = bounds.min.y as i32;

    if !bold {
        let w = bounds.width().ceil() as i32;
        let h = bounds.height().ceil() as i32;
        if w <= 0 || h <= 0 {
            return None;
        }
        let mut alpha = vec![0u8; (w * h) as usize];
        outlined.draw(|px, py, coverage| {
            let a = (coverage * 255.0).min(255.0) as u8;
            if a > 0 && px < w as u32 && py < h as u32 {
                alpha[(py as i32 * w + px as i32) as usize] = a;
            }
        });
        return Some(GlyphMask {
            x: bx,
            y: by,
            w,
            h,
            alpha,
        });
    }

    let grow = SYNTHETIC_BOLD_GROWTH;
    let pad = grow.ceil() as i32;
    let w = bounds.width().ceil() as i32 + 2 * pad;
    let h = bounds.height().ceil() as i32 + 2 * pad;
    if w <= 0 || h <= 0 {
        return None;
    }
    let min_x = bx - pad;
    let min_y = by - pad;
    let mut acc = vec![0f32; (w * h) as usize];
    for off_y in [-grow, 0.0, grow] {
        for off_x in [-grow, 0.0, grow] {
            let shifted = Glyph {
                id: glyph.id,
                scale: glyph.scale,
                position: ab_glyph::point(glyph.position.x + off_x, glyph.position.y + off_y),
            };
            if let Some(o) = font.outline_glyph(shifted) {
                let sb = o.px_bounds();
                let sbx = sb.min.x as i32;
                let sby = sb.min.y as i32;
                o.draw(|px, py, coverage| {
                    let sx = sbx + px as i32 - min_x;
                    let sy = sby + py as i32 - min_y;
                    if sx >= 0 && sy >= 0 && sx < w && sy < h {
                        let i = (sy * w + sx) as usize;
                        if coverage > acc[i] {
                            acc[i] = coverage;
                        }
                    }
                });
            }
        }
    }
    let alpha = acc
        .into_iter()
        .map(|coverage| (coverage * 255.0).min(255.0) as u8)
        .collect();
    Some(GlyphMask {
        x: min_x,
        y: min_y,
        w,
        h,
        alpha,
    })
}

/// Blit a cached coverage mask with the current colour and karaoke clip.
/// The widget cuts at `stop * textWidth` through a `ShaderMask` with
/// `stops: [stop, stop]`, i.e. a hard pixel boundary; applying the same
/// `fx >= clip_x` test here keeps the sweep smooth instead of word-stepped.
fn blit_glyph_mask(
    pixmap: &mut Pixmap,
    mask: &GlyphMask,
    r: u8,
    g: u8,
    b: u8,
    a: u8,
    clip_x: Option<f32>,
) {
    mark_rows(pixmap.width(), pixmap.height(), mask.y, mask.y + mask.h);
    let pw = pixmap.width() as i32;
    let ph = pixmap.height() as i32;
    let data = pixmap.data_mut();
    for (i, &alpha) in mask.alpha.iter().enumerate() {
        if alpha == 0 {
            continue;
        }
        let fx = mask.x + (i as i32 % mask.w);
        let fy = mask.y + (i as i32 / mask.w);
        if let Some(cx) = clip_x {
            if fx as f32 >= cx {
                continue;
            }
        }
        if fx >= 0 && fy >= 0 && fx < pw && fy < ph {
            let idx = (fy as usize * pw as usize + fx as usize) * 4;
            data[idx] = r;
            data[idx + 1] = g;
            data[idx + 2] = b;
            data[idx + 3] = a.min(alpha);
        }
    }
}

/// Debug/tests only: any non-zero pixel outside the marked set means a
/// writer forgot to mark its rows — a stale-pixel requirement-1 bug the
/// lazy clear would otherwise carry into the next frame. Release builds
/// skip the full scan; the invariant still holds there because marking
/// happens inside the writers themselves.
fn debug_assert_no_unmarked_rows(pixmap: &Pixmap, ranges: &[RowRange]) {
    if cfg!(debug_assertions) {
        let h = pixmap.height() as usize;
        let stride = pixmap.width() as usize * 4;
        let data = pixmap.data();
        let mut marked = vec![false; h];
        for &(y0, y1) in ranges {
            for m in marked.iter_mut().take(y1 as usize).skip(y0 as usize) {
                *m = true;
            }
        }
        for y in 0..h {
            if !marked[y] {
                assert!(
                    data[y * stride..(y + 1) * stride].iter().all(|&b| b == 0),
                    "row {y} was written but not marked dirty (ranges: {ranges:?})"
                );
            }
        }
    }
}

/// Lyric-layer layout to render — mirrors the in-app `LyricsMode`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Layout {
    /// `LyricsMode.off` — render nothing (transparent frame).
    Off,
    /// `LyricsMode.screen` — two-line KTV block anchored to the bottom.
    Screen,
    /// `LyricsMode.rolling` — centered window around the current line.
    Rolling,
    /// `LyricsMode.floating` — compact rounded window, top-left.
    Floating,
}

impl Layout {
    /// Parse a wire value (`RoomSettings.lyricsMode.name`).
    pub fn parse(s: &str) -> Self {
        match s {
            "screen" => Layout::Screen,
            "rolling" => Layout::Rolling,
            "floating" => Layout::Floating,
            _ => Layout::Off,
        }
    }
}

impl Default for Layout {
    fn default() -> Self {
        Layout::Screen
    }
}

/// The playback settings that govern how the lyric layer is drawn.
///
/// Every field mirrors a `RoomSettings` / `DisplayScreen` value so the cast
/// frames follow the same knobs as the on-device overlay. Defaults match
/// `DisplayScreen`'s constructor defaults.
#[derive(Debug, Clone)]
pub struct StyleConfig {
    pub layout: Layout,
    /// `lyricFadeDelay` — hide a finished line after N seconds.
    pub fade_delay_s: i64,
    /// `nextLyricPreviewThreshold` — show the next line as preview within N s.
    pub preview_threshold_s: i64,
    /// `countdownThreshold` — only count down across long (>N s) intervals.
    pub countdown_threshold_s: i64,
    /// `countdownDisplaySeconds` — number of countdown dots.
    pub countdown_display_s: i64,
    /// `countdownDotSize` — dot diameter in pixels.
    pub countdown_dot_size: f32,
}

impl Default for StyleConfig {
    fn default() -> Self {
        Self {
            layout: Layout::Screen,
            fade_delay_s: 3,
            preview_threshold_s: 10,
            countdown_threshold_s: 5,
            countdown_display_s: 3,
            countdown_dot_size: 20.0,
        }
    }
}

/// Configuration for the lyrics renderer.
#[derive(Debug, Clone)]
pub struct RenderConfig {
    pub width: u32,
    pub height: u32,
    pub font_data: Vec<u8>,
    pub font_size: f32,
    pub vertical_padding: f32,
    pub horizontal_padding: f32,
    pub style: StyleConfig,
}

impl Default for RenderConfig {
    fn default() -> Self {
        Self {
            width: 1280,
            height: 720,
            font_data: Vec::new(),
            font_size: 40.0,
            // Mirrors `Container(padding: EdgeInsets.symmetric(horizontal: 24,
            // vertical: 16))` in `ScreenLyricsWidget`.
            vertical_padding: 16.0,
            horizontal_padding: 24.0,
            style: StyleConfig::default(),
        }
    }
}

pub struct LyricRenderer {
    config: RenderConfig,
    font: FontArc,
    /// The layer's pixel buffer, reused across frames.
    ///
    /// The layer is `width * height * 4` bytes (8.3 MB at 1080p). The old
    /// code allocated a fresh `Pixmap` *and* copied its data to a `Vec` on
    /// every frame — an 8 MB page-fault churn plus an 8 MB copy that made
    /// render the largest stage of the encode pipeline (~15 ms/frame at
    /// 1080p). The buffer is now allocated once (on construction, so a
    /// renderer never silently reallocates mid-stream) and round-tripped
    /// through [`LyricRenderer::with_layer`]: taken out, wrapped zero-copy
    /// with `Pixmap::from_vec`, drawn into, and put back with
    /// `Pixmap::take`.
    ///
    /// `RefCell` (not `&mut self` on the draw path) keeps every internal
    /// helper at `&self` and every external call site — tests, the legacy
    /// desktop recorder, the pipeline — compiling unchanged, while the
    /// pipeline hot path additionally skips the final copy via `with_layer`.
    layer: RefCell<Vec<u8>>,
    /// The row ranges the previous frame's draw wrote — exactly what the
    /// next frame's lazy clear zeroes ([`LyricRenderer::with_layer`]).
    /// Empty for a freshly built renderer, whose buffer starts all-zero.
    prev_dirty: RefCell<Vec<RowRange>>,
    /// Cached glyph coverage masks, keyed by exact scale/position bits.
    glyph_cache: RefCell<GlyphCache>,
}

impl LyricRenderer {
    pub fn new(mut config: RenderConfig) -> Result<Self> {
        // The parsed face owns its bytes: no `Box::leak`, so a renderer can be
        // rebuilt on resize (the in-app lyric layer does exactly that) without
        // leaking one copy of the font per rebuild. `font_data` is taken out of
        // the config so the bytes exist once.
        let font = FontArc::try_from_vec(std::mem::take(&mut config.font_data))
            .context("Failed to parse font data")?;
        let expected = (config.width as usize)
            .saturating_mul(config.height as usize)
            .saturating_mul(4);
        Ok(Self {
            config,
            font,
            layer: RefCell::new(vec![0; expected]),
            prev_dirty: RefCell::new(Vec::new()),
            glyph_cache: RefCell::new(GlyphCache::default()),
        })
    }

    /// A renderer at new pixel dimensions that reuses this one's parsed face.
    ///
    /// The in-app lyric layer rescales with the window; re-parsing (or
    /// leaking) the font on every resize would be wrong, so the face is
    /// cloned (an `Arc`) and only the geometry buffer is rebuilt. The style is
    /// carried over; callers rescale it after if needed.
    pub fn with_geometry(
        &self,
        width: u32,
        height: u32,
        font_size: f32,
        vertical_padding: f32,
        horizontal_padding: f32,
    ) -> Self {
        let expected = (width as usize)
            .saturating_mul(height as usize)
            .saturating_mul(4);
        Self {
            config: RenderConfig {
                width,
                height,
                font_data: Vec::new(),
                font_size,
                vertical_padding,
                horizontal_padding,
                style: self.config.style.clone(),
            },
            font: self.font.clone(),
            layer: RefCell::new(vec![0; expected]),
            prev_dirty: RefCell::new(Vec::new()),
            glyph_cache: RefCell::new(GlyphCache::default()),
        }
    }

    /// Replace the lyric-layer style (mirrors the in-app playback settings).
    pub fn set_style(&mut self, style: StyleConfig) {
        self.config.style = style;
    }

    pub fn style(&self) -> &StyleConfig {
        &self.config.style
    }

    /// Distinct characters in [doc] that the loaded font cannot draw — glyph
    /// id 0 (`.notdef`), i.e. the hollow boxes a fallback-less renderer prints.
    ///
    /// A non-empty result means the recorded lyric layer would *not* match the
    /// in-app display, failing requirement 1 (identical lyrics). Callers log
    /// this on the first frame so that a font which cannot cover the lyric
    /// corpus — a Latin-only face under Chinese lyrics, for instance — is loud
    /// rather than silently baked into the picture.
    pub fn missing_glyphs(&self, doc: &LyricsDocument) -> Vec<char> {
        missing_glyphs(&self.font, &document_text(doc))
    }

    /// The `PxScale` that makes ab_glyph's em equal Flutter's `fontSize`.
    ///
    /// ab_glyph measures `PxScale` as the font's *height* (ascent − descent),
    /// not its em, so handing it `fontSize` directly draws every glyph small by
    /// `height/upem` — **1.184 (≈16%) for LXGW WenKai**, the face fontconfig
    /// resolves here. `TextStyle(fontSize: n)` is the em, so the two must be
    /// converted before they can match.
    ///
    /// Because `PxScale` *is* the height, this value doubles as Flutter's
    /// line-box height for a one-line `Text`.
    fn px_scale(&self, font_size: f32) -> PxScale {
        PxScale::from(font_size * self.font.height_unscaled() / self.em_divisor())
    }

    fn em_divisor(&self) -> f32 {
        self.font
            .units_per_em()
            .filter(|u| u.is_finite() && *u > 0.0)
            .unwrap_or(1000.0)
    }

    /// Draw the lyric layer at `position_ms` and hand the pixels — plus the
    /// row ranges the draw touched — to `f`.
    ///
    /// The layer buffer is taken out of the renderer (leaving an empty `Vec`
    /// in the cell), wrapped as the drawing target with `Pixmap::from_vec` —
    /// no allocation, no copy — drawn into, passed to `f` by reference, then
    /// returned to the renderer with `Pixmap::take` — again no copy. This is
    /// the pipeline's hot path: it composites the layer over the video frame
    /// *inside* the closure, so neither an allocation nor an 8 MB `to_vec`
    /// copy happens per frame.
    ///
    /// **Lazy clear / dirty rows.** Instead of wiping the whole frame
    /// (`pixmap.fill`, 33 MB of writes at 4K — the render stage's floor),
    /// only the rows the *previous* frame wrote are zeroed. Correctness is
    /// an invariant, not an estimate: the buffer starts all-zero, every
    /// pixel write marks its rows through [`mark_rows`] (inside the writers
    /// themselves, from the same bounds that drive the writes), and those
    /// rows are zeroed here on the next frame — so any row outside the set
    /// is still all-zero, and skipping it is byte-identical to the full
    /// fill. The same ranges go to `f` so the composite blends only the
    /// rows that can be non-transparent; the rest would no-op anyway.
    /// Debug builds scan for unmarked non-zero rows before calling `f`, so
    /// a writer that ever forgets to mark fails every render test instead
    /// of leaking a stale pixel onto the TV.
    ///
    /// Re-entrancy: a nested call would find an empty cell, (re)allocate a
    /// correctly-sized zeroed buffer and render independently — degraded but
    /// correct, never a panic; put-back of the outer buffer then replaces the
    /// inner one, which is fine because each call owns its pixels while out
    /// of the cell. A failed put-back means the next entry starts from a
    /// fresh zeroed buffer, so the pending clear set is dropped with it.
    ///
    /// The draw itself is infallible (as before); errors only come from the
    /// size bookkeeping, which cannot trigger after construction because the
    /// cell buffer is validated against `width * height * 4` on entry.
    pub fn with_layer<R>(
        &self,
        doc: &LyricsDocument,
        position_ms: i64,
        enable_progress: bool,
        f: impl FnOnce(&[u8], &[RowRange]) -> R,
    ) -> Result<R> {
        let w = self.config.width;
        let h = self.config.height;
        let expected = (w as usize).saturating_mul(h as usize).saturating_mul(4);

        let mut buffer = {
            let mut cell = self
                .layer
                .try_borrow_mut()
                .map_err(|_| anyhow::anyhow!("lyric layer re-entered"))?;
            if cell.len() != expected {
                // Only reachable if the renderer was built with a size whose
                // product overflowed saturatingly — restore the invariant.
                *cell = vec![0; expected];
            }
            std::mem::take(&mut *cell)
        };

        // Zero only the rows the previous frame wrote (see the doc above).
        let stride = (w as usize) * 4;
        for &(y0, y1) in self.prev_dirty.borrow().iter() {
            let from = (y0 as usize) * stride;
            let to = (y1 as usize) * stride;
            if to <= buffer.len() && from < to {
                buffer[from..to].fill(0);
            }
        }

        let size =
            tiny_skia::IntSize::from_wh(w, h).context("lyric layer dimensions out of range")?;
        let mut pixmap =
            Pixmap::from_vec(buffer, size).context("lyric layer buffer size mismatch")?;

        // Arm the dirty-row collector for this draw.
        DIRTY.with(|d| {
            let mut d = d.borrow_mut();
            d.w = w;
            d.h = h;
            d.ranges.clear();
        });

        if !(doc.lines.is_empty() || self.config.style.layout == Layout::Off) {
            match self.config.style.layout {
                Layout::Off => {}
                Layout::Screen => {
                    self.render_screen(&mut pixmap, doc, position_ms, enable_progress)
                }
                Layout::Rolling => {
                    self.render_rolling(&mut pixmap, doc, position_ms, enable_progress)
                }
                Layout::Floating => self.render_floating(&mut pixmap, doc, position_ms),
            }
        }

        // Disarm and take the set this draw marked.
        let ranges: Vec<RowRange> = DIRTY.with(|d| {
            let mut d = d.borrow_mut();
            d.w = 0;
            d.h = 0;
            std::mem::take(&mut d.ranges)
        });

        debug_assert_no_unmarked_rows(&pixmap, &ranges);

        let out = f(pixmap.data(), &ranges);
        let buffer = pixmap.take();
        if let Ok(mut cell) = self.layer.try_borrow_mut() {
            *cell = buffer;
            *self.prev_dirty.borrow_mut() = ranges;
        } else {
            // Buffer didn't come home — the next entry will allocate a
            // fresh zeroed one, which has no stale rows to clear.
            self.prev_dirty.borrow_mut().clear();
        }
        Ok(out)
    }

    /// Render the lyric layer and return an owned copy of its pixels.
    ///
    /// Rows outside the draw's dirty set are all-zero, exactly as the old
    /// full-frame fill produced them — the returned buffer is byte-identical
    /// to the pre-lazy-clear renderer's.
    pub fn render_frame(
        &self,
        doc: &LyricsDocument,
        position_ms: i64,
        enable_progress: bool,
    ) -> Result<Vec<u8>> {
        self.with_layer(doc, position_ms, enable_progress, |layer, _rows| {
            layer.to_vec()
        })
        .context("Failed to render lyric layer")
    }

    // ── screen mode ────────────────────────────────────────────────────────

    /// Two-line KTV block anchored to the bottom — mirrors
    /// `ScreenLyricsWidget` (positioned `bottom: 0` by `DisplayScreen`).
    fn render_screen(
        &self,
        pixmap: &mut Pixmap,
        doc: &LyricsDocument,
        position_ms: i64,
        enable_progress: bool,
    ) {
        let style = &self.config.style;

        // Every per-frame *decision* — which line is current, which slot it
        // sits in, whether the preview shows, whether the line has faded,
        // where the countdown goes, and what stop the active slot carries —
        // is made once in `beadline_lyrics::scene` and shared with the in-app
        // widget tree. This method only lays out and paints the result.
        let scene = ScreenScene::build(
            &doc.lines,
            doc.metadata.offset.num_milliseconds(),
            position_ms,
            &scene_style(style),
            enable_progress,
        );
        let current_is_left = scene.current_is_left;
        let (left_line, right_line) = (scene.left_line, scene.right_line);
        let time_until_next = scene.time_until_next;

        let font_size = self.config.font_size;
        // A `PxScale` **is** Flutter's line-box height, so the same value both
        // scales the glyphs and sizes the slot they sit in.
        let text_h = self.px_scale(font_size).x;
        // Same em-matched scale for every slot; see `draw_line`.
        let scale = self.px_scale(font_size);
        let gap = 4.0; // SizedBox(height: 4) between the two slots
        let empty_h = 36.0; // LyricLineWidget for empty text
        let pad = self.config.vertical_padding; // Container vertical padding
        let slot_h = |line: Option<&LyricLine>| match line {
            Some(l) if !l.text.is_empty() => text_h,
            _ => empty_h,
        };

        // Countdown dots. Without a preview the widget appends them as a row
        // below both slots; with one they sit inside the preview slot, above
        // its text, on the preview's side.
        let dot = style.countdown_dot_size.max(4.0);
        let countdown_place = scene.countdown;
        let dots_below = countdown_place == CountdownPlace::Below;
        let dots_in_left = countdown_place == CountdownPlace::InLeft;
        let dots_in_right = countdown_place == CountdownPlace::InRight;
        let dot_row = dot + gap;

        // Measured against `ScreenLyricsWidget` on a 1280x720 surface (see
        // `test/player/screen_lyrics_geometry_test.dart`): text bottoms at
        // 704 = height − 16, tops at 616 / 662 with a 4 px gap, and 24 px
        // outer insets — i.e. the block hugs the bottom, it is not centred.
        let bottom = self.config.height as f32 - pad - if dots_below { dot } else { 0.0 };
        let right_slot_h = slot_h(right_line) + if dots_in_right { dot_row } else { 0.0 };
        let left_slot_h = slot_h(left_line) + if dots_in_left { dot_row } else { 0.0 };
        let right_slot_top = bottom - right_slot_h;
        let left_slot_top = right_slot_top - gap - left_slot_h;
        let left_top = left_slot_top + if dots_in_left { dot_row } else { 0.0 };
        let right_top = right_slot_top + if dots_in_right { dot_row } else { 0.0 };

        // `LyricLineWidget` caps its text at `maxWidth` (800 by default) inside
        // the container's 24 px padding plus the slot's 48 px inner inset.
        let max_text_width = (self.config.width as f32 - 96.0).min(800.0);

        // --- left slot (always the upper child) ------------------------------
        // The other slot is what the widget passes as `activeNext`, so progress
        // falls back to a 5 s interval when no preview is showing.
        if let Some(line) = left_line.filter(|l| !l.text.is_empty()) {
            let (x, align_left) = self.side_x(true);
            let pending = line_color(line, doc, false).unwrap_or_else(white70);
            if current_is_left {
                let done = line_color(line, doc, true).unwrap_or_else(yellow);
                let stop = scene.left_stop();
                self.draw_line(
                    pixmap,
                    scale,
                    &line.text,
                    x,
                    left_top,
                    align_left,
                    max_text_width,
                    pending,
                    done,
                    stop,
                    true, // `_buildPerWordTimed` / gradient: FontWeight.bold
                );
            } else {
                // Preview slot: `position: null`, so it takes the plain `Text`
                // branch — `FontWeight.w500` (unstyled: no face above 400 is
                // bundled, and Skia only synthesises at 600+) plus the drop
                // shadow every fallback line carries. Without it the preview
                // contributes almost nothing to the comparison: its silhouette
                // is what the reference has and this renderer does not.
                self.draw_preview_shadow(
                    pixmap,
                    scale,
                    &line.text,
                    x,
                    left_top,
                    align_left,
                    max_text_width,
                    black54(),
                );
                self.draw_line(
                    pixmap,
                    scale,
                    &line.text,
                    x,
                    left_top,
                    align_left,
                    max_text_width,
                    pending,
                    pending,
                    1.0,
                    false, // fallback `Text`: FontWeight.w500, below synthesis
                );
            }
        }

        // --- right slot (always the lower child) -----------------------------
        if let Some(line) = right_line.filter(|l| !l.text.is_empty()) {
            let (x, align_left) = self.side_x(false);
            let pending = line_color(line, doc, false).unwrap_or_else(white70);
            if !current_is_left {
                let done = line_color(line, doc, true).unwrap_or_else(yellow);
                let stop = scene.right_stop();
                self.draw_line(
                    pixmap,
                    scale,
                    &line.text,
                    x,
                    right_top,
                    align_left,
                    max_text_width,
                    pending,
                    done,
                    stop,
                    true, // `_buildPerWordTimed` / gradient: FontWeight.bold
                );
            } else {
                self.draw_preview_shadow(
                    pixmap,
                    scale,
                    &line.text,
                    x,
                    right_top,
                    align_left,
                    max_text_width,
                    black54(),
                );
                self.draw_line(
                    pixmap,
                    scale,
                    &line.text,
                    x,
                    right_top,
                    align_left,
                    max_text_width,
                    pending,
                    pending,
                    1.0,
                    false, // fallback `Text`: FontWeight.w500, below synthesis
                );
            }
        }

        // --- countdown dots ---------------------------------------------------
        if countdown_place != CountdownPlace::None {
            let r = dot / 2.0;
            let (cx, cy, align_left) = if dots_below {
                let (x, align_left) = self.side_x(current_is_left);
                (
                    if align_left { x + r } else { x - r },
                    bottom + r,
                    align_left,
                )
            } else {
                let (x, align_left) = self.side_x(!current_is_left);
                let slot_top = if !current_is_left {
                    left_slot_top
                } else {
                    right_slot_top
                };
                (
                    if align_left { x + r } else { x - r },
                    slot_top + r,
                    align_left,
                )
            };
            draw_countdown(
                pixmap,
                cx,
                cy,
                r,
                style.countdown_display_s.max(1),
                time_until_next,
                align_left,
            );
        }
    }

    /// The `Shadow(blurRadius: 4, color: Colors.black54, offset: Offset(1, 1))`
    /// that `LyricLineWidget`'s fallback `Text` always carries — which is every
    /// line drawn without word timing, i.e. exactly the preview slot (it has
    /// `position == null`, so it never reaches `_buildPerWordTimed`).
    ///
    /// The offset is applied by rasterising the glyph mask one pixel right and
    /// one down *before* blurring, which is what a text `Shadow` does: the
    /// silhouette moves, then the blur is taken of the moved silhouette.
    fn draw_preview_shadow(
        &self,
        pixmap: &mut Pixmap,
        scale: PxScale,
        text: &str,
        x: f32,
        y: f32,
        align_left: bool,
        max_width: f32,
        color: Color,
    ) {
        if text.is_empty() {
            return;
        }
        draw_text_glow(
            pixmap,
            &self.font,
            &self.glyph_cache,
            scale,
            text,
            x + 1.0,
            y + 1.0,
            align_left,
            max_width,
            4.0,
            color,
            false,
        );
    }

    fn side_x(&self, left: bool) -> (f32, bool) {
        if left {
            (self.config.horizontal_padding, true)
        } else {
            (
                self.config.width as f32 - self.config.horizontal_padding,
                false,
            )
        }
    }

    // ── rolling mode ───────────────────────────────────────────────────────

    /// Centered window of lines around the current one — mirrors the
    /// `staticView` variant of `RollingLyricsWidget`.
    fn render_rolling(
        &self,
        pixmap: &mut Pixmap,
        doc: &LyricsDocument,
        position_ms: i64,
        enable_progress: bool,
    ) {
        const LINES_ABOVE: i64 = 4;
        const LINES_BELOW: i64 = 4;
        const LINE_HEIGHT: f32 = 48.0;

        let adj_ms = position_ms + doc.metadata.offset.num_milliseconds();
        let current_idx = current_line_index(&doc.lines, adj_ms);
        let font_size = (self.config.height as f32 / 480.0 * 28.0).clamp(18.0, 288.0);

        let start = current_idx
            .map(|i| i as i64 - LINES_ABOVE)
            .unwrap_or(-LINES_ABOVE);
        let end = current_idx
            .map(|i| i as i64 + LINES_BELOW)
            .unwrap_or(LINES_BELOW);
        let rows = (end - start + 1).max(1);
        let column_top = (self.config.height as f32 - rows as f32 * LINE_HEIGHT) / 2.0;

        let max_text_width = self.config.width as f32 - 48.0;

        for (row, idx) in (start..=end).enumerate() {
            let line = if idx >= 0 && (idx as usize) < doc.lines.len() {
                Some(&doc.lines[idx as usize])
            } else {
                None
            };
            let y = column_top + row as f32 * LINE_HEIGHT;
            let Some(line) = line else { continue };

            let is_current = current_idx == Some(idx as usize);
            let distance = match current_idx {
                Some(c) => (idx as i64 - c as i64).unsigned_abs() as f32,
                // Dart uses `currentIndex = -1` before the first line starts.
                None => (idx as i64 - -1).unsigned_abs() as f32,
            };
            let opacity = if is_current {
                1.0
            } else {
                (1.0 - distance * 0.15).clamp(0.3, 0.7)
            };

            // The widget defaults its `done` colour to cyan (unlike screen
            // mode, whose widget default is yellow).
            let done =
                line_color(line, doc, true).unwrap_or_else(|| Color::from_rgba8(0, 255, 255, 255));
            // With no channel metadata the widget's pending colour is not plain
            // white: it is `Colors.white.withValues(alpha: opacity)`. It then
            // also wraps the whole row in `Opacity(opacity)`, so the default is
            // dimmed **twice** — `opacity²`. Only the fallback default carries
            // the first factor; an explicit channel colour keeps its own alpha
            // and is multiplied once, below.
            let pending = line_color(line, doc, false).unwrap_or_else(|| {
                Color::from_rgba8(255, 255, 255, (opacity * 255.0).round() as u8)
            });

            let stop = if is_current {
                line_stop(
                    line,
                    adj_ms,
                    enable_progress,
                    doc.lines.get(idx as usize + 1),
                )
            } else {
                1.0
            };

            // Non-current rows carry no `position`, so the widget renders them
            // entirely in the pending colour; `Opacity` multiplies alpha.
            let (done, pending) = if is_current {
                (done, pending)
            } else {
                let c = scale_alpha(pending, opacity);
                (c, c)
            };

            // The row is `Container(height: 48, alignment: center)` around a
            // `FittedBox(fit: BoxFit.scaleDown)`, so the text box is *scaled
            // down* whenever its natural line box is taller than the slot —
            // and for this face (1.184 em) that happens above font_size 40.5,
            // which is exactly where a 720p row sits (42). The scaled box is
            // then centred, so it starts at the slot's own top; drawing the
            // unscaled 42 px line centred instead put it 5.4 px above where
            // Flutter puts it.
            let mut scale = self.px_scale(font_size);
            let natural_w = raw_width(&self.font, scale, &line.text);
            let mut shrink = 1.0;
            if scale.x > LINE_HEIGHT {
                shrink = LINE_HEIGHT / scale.x;
            }
            if natural_w > max_text_width && natural_w > 0.0 {
                shrink = shrink.min(max_text_width / natural_w);
            }
            if shrink < 1.0 {
                scale = self.px_scale(font_size * shrink);
            }
            let text_w = measure_width(&self.font, scale, &line.text, max_text_width);
            let x = (self.config.width as f32 - text_w) / 2.0;
            let text_top = y + (LINE_HEIGHT - scale.x) / 2.0;
            if !is_current {
                // Rows without `position` take the widget's fallback `Text`,
                // so they carry the drop shadow too. `Opacity(opacity)` wraps
                // the whole row — shadow included — so it scales with the same
                // factor the text colour already picked up.
                self.draw_preview_shadow(
                    pixmap,
                    scale,
                    &line.text,
                    x,
                    text_top,
                    true,
                    max_text_width,
                    scale_alpha(black54(), opacity),
                );
            }
            self.draw_line(
                pixmap,
                scale,
                &line.text,
                x,
                text_top,
                true,
                max_text_width,
                pending,
                done,
                stop,
                is_current, // only the active row reaches `_buildPerWordTimed`
            );
        }
    }

    // ── floating mode ──────────────────────────────────────────────────────

    /// Compact rounded window with the current and next line — mirrors
    /// `FloatingLyricsWindow` (capture variant: no drag/controls chrome).
    /// `FloatingLyricsWindow`, which is a different animal from the other two:
    /// it takes its geometry from its own fields, not from the lyric style.
    fn render_floating(&self, pixmap: &mut Pixmap, doc: &LyricsDocument, position_ms: i64) {
        let adj_ms = position_ms + doc.metadata.offset.num_milliseconds();
        let current_idx = current_line_index(&doc.lines, adj_ms);
        let current = current_idx.and_then(|i| doc.lines.get(i));
        let next = match current_idx {
            Some(i) => doc.lines.get(i + 1),
            None => doc.lines.first(),
        };

        let w = self.config.width as f32;
        let h = self.config.height as f32;
        let text = current.map(|l| l.text.as_str()).unwrap_or("");
        let next_text = next.map(|l| l.text.as_str()).unwrap_or("");

        // `_fontSize` starts at 20 and only moves under the in-window +/-
        // buttons (16..40); `initialPosition` is `Offset(100, 100)`. Neither
        // scales with the screen, so neither may this renderer's copy of them
        // — the old `(h/480*28).clamp(24,96)` was the lyric size and put 42px
        // type where the widget draws 20px.
        const FONT_SIZE: f32 = 20.0;
        let scale = self.px_scale(FONT_SIZE);
        let next_scale = self.px_scale(FONT_SIZE * 0.85);
        // `PxScale.x` *is* this face's Flutter line box (1184/1000 em here).
        let line_h = scale.x;
        let next_line_h = next_scale.x;

        // `contentWidth = textPainter.width + 120`, unclamped at measure time,
        // then `windowWidth = contentWidth.clamp(400, (w - 32).clamp(400,1000))`.
        let measure_text = if text.is_empty() { "\u{266A}" } else { text };
        let text_w = measure_width(&self.font, scale, measure_text, w);
        let width_cap = (w - 32.0).clamp(400.0, 1000.0);
        let box_w = (text_w + 120.0).clamp(400.0, width_cap);
        // Fixed, not font-scaled: 100 with a preview, 70 without.
        let box_h = if next_text.is_empty() { 70.0 } else { 100.0 };
        let box_x = 100.0_f32.min((w - box_w).max(0.0));
        let box_y = 100.0_f32.min((h - box_h).max(0.0));

        // The panel's decoration, in Flutter's paint order. `blurRadius` never
        // reaches this rasteriser — measured: `BoxShadow(blurRadius: 40)` put
        // zero pixels outside the shape — so both shadows are *hard* dilations
        // of it, not halos. Guessing a Gaussian instead put the ink 60px past
        // the panel, and because the reference is a strict subset of that the
        // error was scored in full.
        //
        // 1. `Material(elevation: 16)` paints the shape dilated by the
        //    elevation, minus the same shape eroded by it: an opaque black band
        //    whose outer edge is `panel + 16` and inner edge `panel - 16`.
        fill_round_rect_between(
            pixmap,
            box_x - 16.0,
            box_y - 16.0,
            box_w + 32.0,
            box_h + 32.0,
            12.0 + 16.0,
            Some((
                box_x + 16.0,
                box_y + 16.0,
                box_w - 32.0,
                box_h - 32.0,
                (12.0_f32 - 16.0).max(0.0),
            )),
            Color::from_rgba8(0, 0, 0, 255),
        );
        // 2. The container's `BoxShadow(cyan @0.3, spreadRadius: 2)`, likewise
        //    undiluted by blur: a solid cyan rect grown by the spread, painted
        //    over the elevation band and then under the fill.
        fill_round_rect(
            pixmap,
            box_x - 2.0,
            box_y - 2.0,
            box_w + 4.0,
            box_h + 4.0,
            12.0 + 2.0,
            Color::from_rgba8(0, 255, 255, 77),
        );
        // 3. `Colors.black.withValues(alpha: 0.85)`.
        fill_round_rect(
            pixmap,
            box_x,
            box_y,
            box_w,
            box_h,
            12.0,
            Color::from_rgba8(0, 0, 0, 217),
        );
        // 4. `Border.all(cyan @0.5, width: 2)` — inset, so a 2px band on the
        //    panel's own edge.
        fill_round_rect_between(
            pixmap,
            box_x,
            box_y,
            box_w,
            box_h,
            12.0,
            Some((box_x + 2.0, box_y + 2.0, box_w - 4.0, box_h - 4.0, 10.0)),
            Color::from_rgba8(0, 255, 255, 128),
        );

        // `Padding(fromLTRB(16,12,60,12)) > Center > Column(center)`: the stack
        // is centred in what the asymmetric padding leaves, so the text sits
        // 22px left of the panel's own centre, not on it.
        let cx = box_x + (box_w - 44.0) / 2.0;
        let col_h = if next_text.is_empty() {
            line_h
        } else {
            line_h + 8.0 + next_line_h
        };
        let mut y = box_y + 12.0 + ((box_h - 24.0 - col_h) / 2.0).max(0.0);
        let content_w = (box_w - 76.0).max(1.0);

        if text.is_empty() {
            // `_lyricsText`'s empty-state quaver at `white38`.
            let t = "\u{266A}";
            let tw = measure_width(&self.font, scale, t, content_w);
            self.draw_text_at(
                pixmap,
                scale,
                t,
                cx - tw / 2.0,
                y,
                true,
                content_w,
                Color::from_rgba8(255, 255, 255, 98),
                false,
            );
        } else {
            // Two cyan `Shadow` layers behind solid white — and **no** karaoke
            // sweep: floating mode paints a plain `Text`, so the current line
            // stays white for its whole duration.
            let tw = measure_width(&self.font, scale, text, content_w);
            let tx = cx - tw / 2.0;
            let cyan = Color::from_rgba8(0, 255, 255, 255);
            draw_text_glow(
                pixmap,
                &self.font,
                &self.glyph_cache,
                scale,
                text,
                tx,
                y,
                true,
                content_w,
                16.0,
                cyan,
                true,
            );
            draw_text_glow(
                pixmap,
                &self.font,
                &self.glyph_cache,
                scale,
                text,
                tx,
                y,
                true,
                content_w,
                8.0,
                cyan,
                true,
            );
            draw_text(
                pixmap,
                &self.font,
                &self.glyph_cache,
                scale,
                text,
                tx,
                y,
                true,
                content_w,
                Color::from_rgba8(255, 255, 255, 255),
                true,
            );
            y += line_h + 8.0;
        }
        if !next_text.is_empty() {
            let tw = measure_width(&self.font, next_scale, next_text, content_w);
            draw_text(
                pixmap,
                &self.font,
                &self.glyph_cache,
                next_scale,
                next_text,
                cx - tw / 2.0,
                y,
                true,
                content_w,
                Color::from_rgba8(255, 255, 255, 138), // white54
                false, // `_lyricsText`'s next line is FontWeight.normal
            );
        }
    }

    // ── shared drawing helpers ─────────────────────────────────────────────

    /// Draw a line: full text in `pending`, then the `stop` fraction of the
    /// line redrawn in `done` (the hard-cutoff karaoke sweep of
    /// `LyricLineWidget`'s uniform gradient).
    fn draw_line(
        &self,
        pixmap: &mut Pixmap,
        // The caller's scale, not `self.config.font_size`. ab_glyph's `PxScale`
        // is `font_size * height_unscaled / units_per_em` (see `Self::px_scale`);
        // passing a raw `PxScale::from(font_size)` here used to make this draw
        // 1.184x wider than the width its caller measured with, which is what
        // pushed centred rolling rows ~27px off centre on LXGW WenKai
        // (units_per_em 1000, height_unscaled 1184).
        scale: PxScale,
        text: &str,
        x: f32,
        y: f32,
        align_left: bool,
        max_width: f32,
        pending: Color,
        done: Color,
        stop: f32,
        bold: bool,
    ) {
        if text.is_empty() {
            return;
        }
        if stop < 1.0 {
            self.draw_text_at(
                pixmap, scale, text, x, y, align_left, max_width, pending, bold,
            );
        }
        if stop > 0.0 {
            self.draw_text_progress_at(
                pixmap, scale, text, x, y, align_left, max_width, done, stop, bold,
            );
        }
    }

    fn draw_text_at(
        &self,
        pixmap: &mut Pixmap,
        scale: PxScale,
        text: &str,
        x: f32,
        y: f32,
        align_left: bool,
        max_width: f32,
        color: Color,
        bold: bool,
    ) {
        draw_text(
            pixmap,
            &self.font,
            &self.glyph_cache,
            scale,
            text,
            x,
            y,
            align_left,
            max_width,
            color,
            bold,
        );
    }

    fn draw_text_progress_at(
        &self,
        pixmap: &mut Pixmap,
        scale: PxScale,
        text: &str,
        x: f32,
        y: f32,
        align_left: bool,
        max_width: f32,
        color: Color,
        progress: f32,
        bold: bool,
    ) {
        draw_text_progress(
            pixmap,
            &self.font,
            &self.glyph_cache,
            scale,
            text,
            x,
            y,
            align_left,
            max_width,
            color,
            progress,
            bold,
        );
    }

    pub fn destroy(&mut self) {}
}

// ---------------------------------------------------------------------------
// Line / word state
// ---------------------------------------------------------------------------

// Line / word state lives in `beadline_lyrics::timeline` — the single copy
// shared with the Dart widgets and the Cast receiver. Three separate
// implementations of these rules had already drifted apart, so they are no
// longer repeated here.

// ---------------------------------------------------------------------------
// Channel colours (mirror of `LyricLineExt.getActiveColor` / `getPendingColor`)
// ---------------------------------------------------------------------------

/// `Colors.yellow` — Material Yellow 500, `0xFFFFEB3B`.
///
/// NOT `#FFFF00`: Flutter's `Colors.yellow` is a `MaterialColor` whose
/// primary value is `0xFFFFEB3B`, and that is what the widgets paint when no
/// channel overrides the done colour. Requirement 1 asks for identical
/// colours, so this has to be the Material value and not the plain sRGB
/// yellow it looks like at a glance.
fn yellow() -> Color {
    Color::from_rgba8(255, 235, 59, 255)
}

fn white70() -> Color {
    Color::from_rgba8(255, 255, 255, 179)
}

/// `Colors.black54` — the drop shadow on every fallback lyric line.
fn black54() -> Color {
    Color::from_rgba8(0, 0, 0, 138)
}

/// Line-level colour resolution, delegating to the shared implementation in
/// [`beadline_lyrics::color`]. Returns `None` when no channel applies, in
/// which case the caller falls back to its widget default.
/// Adapt the render config to the shared scene's style. Lives here because
/// `beadline-lyrics` cannot name `beadline-capture::StyleConfig` — it is the
/// dependency, not the other way round — and the in-app widget builds a
/// [`SceneStyle`] straight from its own constructor parameters instead.
fn scene_style(style: &StyleConfig) -> SceneStyle {
    SceneStyle {
        fade_delay_s: style.fade_delay_s,
        preview_threshold_s: style.preview_threshold_s,
        countdown_threshold_s: style.countdown_threshold_s,
        countdown_display_s: style.countdown_display_s,
    }
}

fn line_color(line: &LyricLine, doc: &LyricsDocument, done: bool) -> Option<Color> {
    beadline_lyrics::color::line_color(line, doc, done)
        .map(|[r, g, b, a]| Color::from_rgba8(r, g, b, a))
}

fn scale_alpha(c: Color, factor: f32) -> Color {
    Color::from_rgba8(
        (c.red() * 255.0) as u8,
        (c.green() * 255.0) as u8,
        (c.blue() * 255.0) as u8,
        ((c.alpha() * 255.0) * factor.clamp(0.0, 1.0)) as u8,
    )
}

// ---------------------------------------------------------------------------
// Primitive drawing
// ---------------------------------------------------------------------------

/// The unscaled advance of `text` — what a `FittedBox` compares against its
/// constraints before deciding how far to shrink. [`measure_width`] instead
/// reports the width *after* that decision, so it cannot drive it.
fn raw_width(font: &FontArc, scale: PxScale, text: &str) -> f32 {
    let sf = font.as_scaled(scale);
    text.chars().map(|ch| sf.h_advance(font.glyph_id(ch))).sum()
}

fn measure_width(font: &FontArc, scale: PxScale, text: &str, max_width: f32) -> f32 {
    let sf = font.as_scaled(scale);
    let total: f32 = text.chars().map(|ch| sf.h_advance(font.glyph_id(ch))).sum();
    if total > max_width && total > 0.0 {
        total * (max_width / total)
    } else {
        total
    }
}

/// Outline growth, in pixels, applied to a line that asks for a bold weight
/// no bundled face can supply — Skia synthesises the face rather than picking
/// a different one, so this renderer has to grow the outline itself.
///
/// Half a pixel, fitted rather than guessed: the pixels the reference has and
/// an ungrown renderer lacks number 641 in `screen_mid_word`, and the pixels a
/// *one* pixel growth adds beyond the reference number 637. Splitting that ring
/// puts the true growth at 0.50.
const SYNTHETIC_BOLD_GROWTH: f32 = 0.5;

fn put_pixel(pixmap: &mut Pixmap, x: i32, y: i32, color: Color, alpha_mul: f32) {
    if x < 0
        || y < 0
        || x as usize >= pixmap.width() as usize
        || y as usize >= pixmap.height() as usize
    {
        return;
    }
    let idx = (y as usize * pixmap.width() as usize + x as usize) * 4;
    let a = (color.alpha() * 255.0 * alpha_mul.clamp(0.0, 1.0)) as u8;
    if a == 0 {
        return;
    }
    let data = pixmap.data_mut();
    data[idx] = (color.red() * 255.0) as u8;
    data[idx + 1] = (color.green() * 255.0) as u8;
    data[idx + 2] = (color.blue() * 255.0) as u8;
    data[idx + 3] = a;
}

/// Draw text by rasterizing each glyph via ab_glyph's draw callback.
#[allow(clippy::too_many_arguments)]
/// Every character the renderer could draw out of [doc].
fn document_text(doc: &LyricsDocument) -> String {
    let mut out = String::new();
    for line in &doc.lines {
        out.push_str(&line.text);
        out.push(' ');
        for word in &line.words {
            out.push_str(&word.text);
            out.push(' ');
        }
    }
    out
}

/// Distinct characters in `text` that `font` maps to glyph id 0 (`.notdef`).
///
/// Whitespace is skipped: it advances the pen without drawing, so it can never
/// appear as a box. Results are in first-seen order to keep the log line stable.
fn missing_glyphs(font: &FontArc, text: &str) -> Vec<char> {
    let mut seen = HashSet::new();
    text.chars()
        .filter(|ch| !ch.is_whitespace())
        .filter(|&ch| seen.insert(ch))
        .filter(|&ch| font.glyph_id(ch).0 == 0)
        .collect()
}

fn draw_text(
    pixmap: &mut Pixmap,
    font: &FontArc,
    cache: &RefCell<GlyphCache>,
    scale: PxScale,
    text: &str,
    x: f32,
    y: f32,
    align_left: bool,
    max_width: f32,
    color: Color,
    bold: bool,
) {
    draw_text_inner(
        pixmap, font, cache, scale, text, x, y, align_left, max_width, color, None, bold,
    );
}

/// Draw text with horizontal progress clipping (KTV karaoke sweep).
#[allow(clippy::too_many_arguments)]
fn draw_text_progress(
    pixmap: &mut Pixmap,
    font: &FontArc,
    cache: &RefCell<GlyphCache>,
    scale: PxScale,
    text: &str,
    x: f32,
    y: f32,
    align_left: bool,
    max_width: f32,
    color: Color,
    progress: f32,
    bold: bool,
) {
    if text.is_empty() || progress <= 0.0 {
        return;
    }
    draw_text_inner(
        pixmap,
        font,
        cache,
        scale,
        text,
        x,
        y,
        align_left,
        max_width,
        color,
        Some(progress.clamp(0.0, 1.0)),
        bold,
    );
}

#[allow(clippy::too_many_arguments)]
fn draw_text_inner(
    pixmap: &mut Pixmap,
    font: &FontArc,
    cache: &RefCell<GlyphCache>,
    scale: PxScale,
    text: &str,
    x: f32,
    y: f32,
    align_left: bool,
    max_width: f32,
    color: Color,
    clip: Option<f32>,
    bold: bool,
) {
    if text.is_empty() {
        return;
    }

    let sf = font.as_scaled(scale);
    let mut total_width = 0.0f32;
    for ch in text.chars() {
        total_width += sf.h_advance(font.glyph_id(ch));
    }

    let effective_scale = if total_width > max_width && total_width > 0.0 {
        max_width / total_width
    } else {
        1.0
    };

    let adj_scale = PxScale::from(scale.x * effective_scale);
    let adj_sf = font.as_scaled(adj_scale);
    let full_width = total_width * effective_scale;
    let clip_x = clip.map(|p| {
        let start = if align_left { x } else { x - full_width };
        start + full_width * p
    });

    let start_x = if align_left { x } else { x - full_width };
    let mut cursor_x = start_x;
    // The font's real ascent, not a fixed 0.8 em: `y` is Flutter's line-box
    // top and Skia puts the first baseline at `top + ascent`.
    let baseline_y = y + adj_sf.ascent();

    let r = (color.red() * 255.0) as u8;
    let g = (color.green() * 255.0) as u8;
    let b = (color.blue() * 255.0) as u8;
    let a = (color.alpha() * 255.0) as u8;

    for ch in text.chars() {
        let gid = font.glyph_id(ch);
        let advance = adj_sf.h_advance(gid);

        // Whole-glyph skip is only an optimisation now; the real cut happens
        // per pixel below. Without it a glyph straddling the boundary would
        // be drawn in full, which is how the sweep used to light an entire
        // upcoming word at 6% progress.
        let beyond_clip = clip_x.map(|cx| cursor_x >= cx).unwrap_or(false);

        if !beyond_clip {
            let glyph = Glyph {
                id: gid,
                scale: adj_scale,
                position: ab_glyph::point(cursor_x, baseline_y),
            };

            if let Some(mask) = cache.borrow_mut().get(font, glyph, bold) {
                blit_glyph_mask(pixmap, &mask, r, g, b, a, clip_x);
            }
        }

        cursor_x += advance;
    }
}

/// Countdown dots — mirror of `_CountdownIndicator`: each dot owns a
/// one-second window and fills left-to-right as it elapses.
fn draw_countdown(
    pixmap: &mut Pixmap,
    cx: f32,
    cy: f32,
    r: f32,
    total_dots: i64,
    remaining_ms: i64,
    align_left: bool,
) {
    for (i, dot_cx) in countdown_centers(cx, total_dots, r, align_left)
        .into_iter()
        .enumerate()
    {
        let i = i as i64;
        let dot_start = (total_dots - 1 - i) * 1000;
        let dot_end = dot_start + 1000;
        let fill = if remaining_ms >= dot_end {
            0.0
        } else if remaining_ms <= dot_start {
            1.0
        } else {
            (dot_end - remaining_ms) as f32 / 1000.0
        }
        .clamp(0.0, 1.0);

        draw_circle(
            pixmap,
            dot_cx,
            cy,
            r,
            Color::from_rgba8(255, 255, 255, 138),
            fill,
        );
        if fill > 0.0 {
            // `Colors.yellow` = Material Yellow 500 = #FFEB3B, not #FFFF00.
            draw_circle(pixmap, dot_cx, cy, r, yellow(), fill);
        }
    }
}

/// Centres of the countdown dot row, in drawing order.
///
/// `cx` is the centre of the dot nearest the row's *own* edge — the first dot
/// when the row is left-aligned, the last when it is right-aligned. The widget
/// is a `Row(mainAxisSize: min)` inside a left- or right-aligned slot, so a
/// right-aligned row grows **leftward** from `cx`. Laying it out rightward
/// regardless put the last three dots past the frame edge, which is why only
/// two appeared in the corner.
fn countdown_centers(cx: f32, total_dots: i64, r: f32, align_left: bool) -> Vec<f32> {
    let step = r * 2.0 + 8.0;
    (0..total_dots)
        .map(|i| {
            if align_left {
                cx + i as f32 * step
            } else {
                cx - (total_dots - 1 - i) as f32 * step
            }
        })
        .collect()
}

fn draw_circle(pixmap: &mut Pixmap, cx: f32, cy: f32, r: f32, color: Color, fill_x: f32) {
    let limit_x = cx - r + (2.0 * r) * fill_x.clamp(0.0, 1.0);
    let y0 = (cy - r).floor() as i32;
    let y1 = (cy + r).ceil() as i32;
    let x0 = (cx - r).floor() as i32;
    let x1 = (cx + r).ceil() as i32;
    mark_rows(pixmap.width(), pixmap.height(), y0, y1 + 1);
    for y in y0..=y1 {
        for x in x0..=x1 {
            let dx = x as f32 + 0.5 - cx;
            let dy = y as f32 + 0.5 - cy;
            if dx * dx + dy * dy <= r * r && x as f32 <= limit_x {
                put_pixel(pixmap, x, y, color, 1.0);
            }
        }
    }
}

/// Rounded rectangle with an optional border — used by the floating layout.
#[allow(clippy::too_many_arguments)]
/// Box radius whose three-pass composite lands on the sigma Flutter's
/// `blurRadius` describes. One pass of width `2r+1` has variance `(r²+r)/3`, so
/// three give `r²+r` — hence the quadratic rather than a plain `blur/2`.
fn blur_radius(blur: f32) -> i32 {
    let sigma = blur / 2.0;
    ((-1.0 + (1.0 + 4.0 * sigma * sigma).sqrt()) / 2.0)
        .round()
        .max(1.0) as i32
}

/// Three box passes over an alpha mask — a Gaussian to within a few percent,
/// and the only practical way to reproduce `Shadow`/`BoxShadow` on a pixmap.
fn blur_alpha(mask: &mut [f32], w: usize, h: usize, radius: i32) {
    if radius <= 0 || w == 0 || h == 0 {
        return;
    }
    let mut buf = mask.to_vec();
    let mut tmp = vec![0f32; w * h];
    for _ in 0..3 {
        for y in 0..h {
            let row = y * w;
            for x in 0..w {
                let mut sum = 0.0f32;
                let mut n = 0.0f32;
                for k in -radius..=radius {
                    let xx = x as i32 + k;
                    if xx >= 0 && (xx as usize) < w {
                        sum += buf[row + xx as usize];
                        n += 1.0;
                    }
                }
                tmp[row + x] = sum / n.max(1.0);
            }
        }
        for x in 0..w {
            for y in 0..h {
                let mut sum = 0.0f32;
                let mut n = 0.0f32;
                for k in -radius..=radius {
                    let yy = y as i32 + k;
                    if yy >= 0 && (yy as usize) < h {
                        sum += tmp[yy as usize * w + x];
                        n += 1.0;
                    }
                }
                buf[y * w + x] = sum / n.max(1.0);
            }
        }
    }
    mask.copy_from_slice(&buf);
}

/// `src-over` a uniform colour through a coverage mask. `pixmap` is
/// premultiplied, so the blend is done in premultiplied space.
#[allow(clippy::too_many_arguments)]
fn composite_mask(
    pixmap: &mut Pixmap,
    mask: &[f32],
    mw: usize,
    mh: usize,
    ox: i32,
    oy: i32,
    color: Color,
) {
    let pw = pixmap.width() as i32;
    let ph = pixmap.height() as i32;
    let (cr, cg, cb, ca) = (color.red(), color.green(), color.blue(), color.alpha());
    mark_rows(pw as u32, ph as u32, oy, oy + mh as i32);
    let data = pixmap.data_mut();
    for my in 0..mh {
        let py = oy + my as i32;
        if py < 0 || py >= ph {
            continue;
        }
        for mx in 0..mw {
            let px = ox + mx as i32;
            if px < 0 || px >= pw {
                continue;
            }
            let m = mask[my * mw + mx];
            if !(m > 0.0) {
                continue;
            }
            let sa = (ca * m).min(1.0);
            let k = 1.0 - sa;
            let idx = (py as usize * pw as usize + px as usize) * 4;
            // Read the destination first: the closure below would otherwise
            // borrow `data` across every assignment through it.
            let (d0, d1, d2, d3) = (
                data[idx] as f32 / 255.0,
                data[idx + 1] as f32 / 255.0,
                data[idx + 2] as f32 / 255.0,
                data[idx + 3] as f32 / 255.0,
            );
            let out = |v: f32| (v * 255.0).round().clamp(0.0, 255.0) as u8;
            data[idx] = out(cr * sa + d0 * k);
            data[idx + 1] = out(cg * sa + d1 * k);
            data[idx + 2] = out(cb * sa + d2 * k);
            data[idx + 3] = out(sa + d3 * k);
        }
    }
}

/// `BoxShadow(cyan, blurRadius, spreadRadius)` behind a rounded rect: the rect
/// grown by `spread`, blurred by `blur`.
#[allow(clippy::too_many_arguments)]
/// Composite `color` over the destination with `coverage` as a multiplier on
/// its alpha, using **straight** (non premultiplied) source-over.
///
/// This pixmap holds straight alpha: `put_pixel` and the glyph rasteriser both
/// write the full colour alongside a partial alpha, and the harness converts
/// the finished buffer to premultiplied before comparing it against Flutter,
/// which hands back premultiplied `rawRgba`. Painting through `put_pixel`
/// instead would *replace* whatever the previous layer of the panel decoration
/// left behind.
fn over_pixel(pixmap: &mut Pixmap, x: i32, y: i32, color: Color, coverage: f32) {
    if !(coverage > 0.0) {
        return;
    }
    let pw = pixmap.width() as i32;
    let ph = pixmap.height() as i32;
    if x < 0 || y < 0 || x >= pw || y >= ph {
        return;
    }
    let sa = (color.alpha() * coverage).clamp(0.0, 1.0);
    if sa <= 0.0 {
        return;
    }
    let idx = ((y as usize) * (pw as usize) + (x as usize)) * 4;
    let data = pixmap.data_mut();
    let da = data[idx + 3] as f32 / 255.0;
    let oa = sa + da * (1.0 - sa);
    if oa <= 0.0 {
        return;
    }
    let src = (color.red(), color.green(), color.blue());
    let dst = (
        data[idx] as f32 / 255.0,
        data[idx + 1] as f32 / 255.0,
        data[idx + 2] as f32 / 255.0,
    );
    let blend = |s: f32, d: f32| -> u8 {
        (((s * sa + d * da * (1.0 - sa)) / oa) * 255.0)
            .round()
            .clamp(0.0, 255.0) as u8
    };
    data[idx] = blend(src.0, dst.0);
    data[idx + 1] = blend(src.1, dst.1);
    data[idx + 2] = blend(src.2, dst.2);
    data[idx + 3] = (oa * 255.0).round().clamp(0.0, 255.0) as u8;
}

/// Fill the inside of a rounded rect with `color`, antialiased through
/// [`round_rect_coverage`].
fn fill_round_rect(pixmap: &mut Pixmap, x: f32, y: f32, w: f32, h: f32, r: f32, color: Color) {
    fill_round_rect_between(pixmap, x, y, w, h, r, None, color);
}

/// Fill the area inside the rounded rect `(x, y, w, h, r)` but outside
/// `inner` — or the whole of it when `inner` is `None`.
///
/// Used for the panel's elevation band and its border: both are "this shape,
/// minus a smaller copy of itself", which is not expressible as a stroke
/// without a second pass, and a second pass would composite twice.
fn fill_round_rect_between(
    pixmap: &mut Pixmap,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    r: f32,
    inner: Option<(f32, f32, f32, f32, f32)>,
    color: Color,
) {
    if w <= 0.0 || h <= 0.0 {
        return;
    }
    let x0 = x.floor() as i32;
    let y0 = y.floor() as i32;
    let x1 = (x + w).ceil() as i32;
    let y1 = (y + h).ceil() as i32;
    mark_rows(pixmap.width(), pixmap.height(), y0, y1 + 1);
    for py in y0..=y1 {
        for px in x0..=x1 {
            let fx = px as f32 + 0.5;
            let fy = py as f32 + 0.5;
            let mut cov = round_rect_coverage(fx, fy, x, y, w, h, r);
            if cov > 0.0 {
                if let Some((ix, iy, iw, ih, ir)) = inner {
                    if iw > 0.0 && ih > 0.0 && round_rect_coverage(fx, fy, ix, iy, iw, ih, ir) > 0.0
                    {
                        cov = 0.0;
                    }
                }
            }
            over_pixel(pixmap, px, py, color, cov);
        }
    }
}

/// One hit or miss — the blur is what makes it a soft edge.
fn round_rect_coverage(px: f32, py: f32, x: f32, y: f32, w: f32, h: f32, r: f32) -> f32 {
    if px < x || py < y || px > x + w || py > y + h {
        return 0.0;
    }
    let r = r.min(w / 2.0).min(h / 2.0);
    let cx = px.clamp(x + r, x + w - r);
    let cy = py.clamp(y + r, y + h - r);
    let dx = px - cx;
    let dy = py - cy;
    if dx * dx + dy * dy <= r * r {
        1.0
    } else {
        0.0
    }
}

/// One `Shadow(blurRadius: ..)` behind a line of text: rasterise it into a
/// private pixmap, blur that, then paint the colour through it. Two of these
/// (blur 16, then blur 8) sit behind floating mode's current line.
#[allow(clippy::too_many_arguments)]
fn draw_text_glow(
    pixmap: &mut Pixmap,
    font: &FontArc,
    cache: &RefCell<GlyphCache>,
    scale: PxScale,
    text: &str,
    x: f32,
    y: f32,
    align_left: bool,
    max_width: f32,
    blur: f32,
    color: Color,
    bold: bool,
) {
    if text.is_empty() {
        return;
    }
    let sf = font.as_scaled(scale);
    let total: f32 = text.chars().map(|c| sf.h_advance(font.glyph_id(c))).sum();
    if total <= 0.0 {
        return;
    }
    let start_x = if align_left { x } else { x - total };
    let sigma = blur / 2.0;
    let ext = (3.0 * sigma + 2.0).ceil();
    let mw = (total + 2.0 * ext).ceil().max(1.0) as usize;
    let mh = (scale.x + 2.0 * ext).ceil().max(1.0) as usize;
    let ox = start_x - ext;
    let oy = y - ext;

    let mut tmp = match Pixmap::new(mw as u32, mh as u32) {
        Some(p) => p,
        None => return,
    };
    draw_text(
        &mut tmp,
        font,
        cache,
        scale,
        text,
        x - ox,
        y - oy,
        align_left,
        max_width,
        Color::from_rgba8(255, 255, 255, 255),
        bold,
    );

    let mut mask = vec![0f32; mw * mh];
    let data = tmp.data();
    for i in 0..mw * mh {
        mask[i] = data[i * 4 + 3] as f32 / 255.0;
    }
    blur_alpha(&mut mask, mw, mh, blur_radius(blur));
    composite_mask(pixmap, &mask, mw, mh, ox as i32, oy as i32, color);
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;
    use beadline_lyrics::model::{ChannelConfig, LyricsMetadata};

    /// The countdown row hugs its own edge: a right-aligned row grows leftward
    /// from the right inset. Laying it out rightward regardless pushed the
    /// last three of five dots past the frame edge — the "only two dots in the
    /// corner" bug a screenshot caught.
    #[test]
    fn countdown_row_stays_inside_the_frame() {
        let width = 1280.0f32;
        let pad = 24.0f32;
        let r = 10.0f32;

        let right = countdown_centers(width - pad - r, 5, r, false);
        assert_eq!(right.len(), 5);
        // The last dot's right edge lands exactly on the inset edge.
        assert!((right[4] + r - (width - pad)).abs() < 0.01);
        for cx in &right {
            assert!(
                cx - r >= 0.0 && cx + r <= width,
                "right-aligned dot at {cx} escapes the frame"
            );
        }

        let left = countdown_centers(pad + r, 5, r, true);
        assert!((left[0] - r - pad).abs() < 0.01);
        for cx in &left {
            assert!(
                cx - r >= 0.0 && cx + r <= width,
                "left-aligned dot at {cx} escapes the frame"
            );
        }
    }

    /// The dirty-set merge: sorted, disjoint, and — crucially — a mark
    /// landing *inside* an earlier range must not clip that range's top
    /// (the erosion bug that once dropped the glow rows and burned stale
    /// pixels into the next frame's clear).
    #[test]
    fn dirty_set_merges_without_eroding() {
        // Setup/teardown borrow the cell only between `mark_rows` calls —
        // each mark takes its own borrow.
        let reset = |w: u32, h: u32| {
            DIRTY.with(|d| {
                let mut d = d.borrow_mut();
                d.w = w;
                d.h = h;
                d.ranges.clear();
            })
        };
        let ranges = || DIRTY.with(|d| d.borrow().ranges.clone());

        reset(320, 180);
        mark_rows(320, 180, 89, 133); // glow mask
        mark_rows(320, 180, 96, 125); // glyph inside it — must not clip
        mark_rows(320, 180, 110, 140); // overlaps the bottom
        mark_rows(320, 180, 150, 160); // disjoint
        mark_rows(320, 180, 160, 170); // touching — merges
        mark_rows(320, 180, 20, 30); // disjoint above
        assert_eq!(ranges(), vec![(20, 30), (89, 140), (150, 170)]);
        // Out-of-bounds marks clamp; empty ones are dropped.
        mark_rows(320, 180, 175, 999);
        mark_rows(320, 180, 50, 50);
        mark_rows(320, 180, -5, 10);
        assert_eq!(
            ranges(),
            vec![(0, 10), (20, 30), (89, 140), (150, 170), (175, 180)]
        );
        // Wrong pixmap dimensions (the glow path's tmp buffer) skip.
        mark_rows(64, 45, 0, 44);
        assert_eq!(
            ranges(),
            vec![(0, 10), (20, 30), (89, 140), (150, 170), (175, 180)]
        );
        // Disarmed: no draw in flight — marks are dropped, set untouched.
        DIRTY.with(|d| {
            let mut d = d.borrow_mut();
            d.w = 0;
            d.h = 0;
        });
        mark_rows(320, 180, 0, 180);
        assert_eq!(
            ranges(),
            vec![(0, 10), (20, 30), (89, 140), (150, 170), (175, 180)]
        );
        reset(0, 0);
    }

    fn ms(v: i64) -> chrono::Duration {
        chrono::Duration::milliseconds(v)
    }

    fn line(start_ms: i64, duration_ms: Option<i64>, text: &str) -> LyricLine {
        LyricLine {
            channels: Vec::new(),
            start: ms(start_ms),
            duration: duration_ms.map(ms),
            text: text.to_string(),
            words: Vec::new(),
        }
    }

    fn doc_with(lines: Vec<LyricLine>, channels: Vec<ChannelConfig>) -> LyricsDocument {
        LyricsDocument {
            metadata: LyricsMetadata {
                title: None,
                artist: None,
                album: None,
                lyricist: None,
                composer: None,
                offset: ms(0),
                length: None,
                channels,
            },
            lines,
            breaks: Vec::new(),
        }
    }

    #[test]
    fn layout_parse_matches_lyrics_mode_names() {
        assert_eq!(Layout::parse("off"), Layout::Off);
        assert_eq!(Layout::parse("screen"), Layout::Screen);
        assert_eq!(Layout::parse("rolling"), Layout::Rolling);
        assert_eq!(Layout::parse("floating"), Layout::Floating);
        // Unknown / legacy values fail safe to "no lyric layer".
        assert_eq!(Layout::parse("karaoke"), Layout::Off);
        assert_eq!(Layout::parse(""), Layout::Off);
    }

    #[test]
    fn style_defaults_match_room_settings_defaults() {
        let s = StyleConfig::default();
        assert_eq!(s.layout, Layout::Screen);
        assert_eq!(s.fade_delay_s, 3);
        assert_eq!(s.preview_threshold_s, 10);
        assert_eq!(s.countdown_threshold_s, 5);
        assert_eq!(s.countdown_display_s, 3);
        assert_eq!(s.countdown_dot_size, 20.0);
    }

    #[test]
    fn line_color_falls_back_to_widget_defaults() {
        let doc = doc_with(vec![line(0, Some(1000), "a")], Vec::new());
        let l = &doc.lines[0];
        assert_eq!(line_color(l, &doc, true), None);
        assert_eq!(line_color(l, &doc, false), None);
        // The defaults the caller applies:
        // `Colors.yellow` in Flutter is Material Yellow 500, not plain #FFFF00.
        assert_eq!(yellow(), Color::from_rgba8(255, 235, 59, 255));
        assert_eq!(white70(), Color::from_rgba8(255, 255, 255, 179));
    }
}
