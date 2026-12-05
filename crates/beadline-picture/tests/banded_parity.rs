//! The renderer's lazy clear (band-limited, dirty-row tracked) must be
//! byte-identical to the old full-frame clear, frame after frame — even
//! when the dirty band *moves* between frames (layout switch, position
//! jump, countdown/empty states). A stale row a missed clear would leave
//! is a requirement-1 defect: it would burn visible garbage into the stream
//! the TV plays.
//!
//! Two independent pins, per frame of a band-migrating script:
//! 1. the reused renderer's layer bytes equal a *fresh* renderer's
//!    (never-reused, all-zero buffer) for the same frame;
//! 2. compositing that layer through the banded path equals the full-frame
//!    path (the pipeline's hot path vs its own oracle).

mod common;

use beadline_capture::renderer::{Layout, LyricRenderer, RenderConfig, StyleConfig};
use beadline_picture::composite;

fn config(w: u32, h: u32, font: &[u8], layout: Layout) -> RenderConfig {
    RenderConfig {
        width: w,
        height: h,
        font_data: font.to_vec(),
        font_size: common::font_size_for(h),
        vertical_padding: 16.0,
        horizontal_padding: 24.0,
        style: StyleConfig {
            layout,
            ..StyleConfig::default()
        },
    }
}

#[test]
fn sequential_banded_renders_match_fresh_renders() {
    let font = common::font();
    let (w, h) = (320u32, 180u32);
    // Band-migrating sequence: screen (bottom block), rolling (centred
    // column), floating (top-left box), off (nowhere), then back again —
    // plus a pre-first-line position, where countdown/empty states draw.
    let script = [
        (Layout::Screen, 4_000i64),
        (Layout::Rolling, 12_000),
        (Layout::Floating, 20_000),
        (Layout::Off, 28_000),
        (Layout::Screen, 36_000),
        (Layout::Rolling, 1_000),
        (Layout::Floating, 44_000),
        (Layout::Screen, 8_000),
    ];
    let doc = common::doc();
    let mut shared = LyricRenderer::new(config(w, h, &font, Layout::Screen)).expect("renderer");
    // Patterned base frame so the composite comparison is not vacuous.
    let base: Vec<u8> = (0..(w * h * 4) as usize).map(|i| (i % 251) as u8).collect();

    for &(layout, t) in &script {
        shared.set_style(StyleConfig {
            layout,
            ..StyleConfig::default()
        });
        let (layer, rows) = shared
            .with_layer(&doc, t, true, |l, rows| (l.to_vec(), rows.to_vec()))
            .expect("render");

        // 1. Fresh renderer, same single frame — the full-clear reference.
        let fresh = LyricRenderer::new(config(w, h, &font, layout)).expect("renderer");
        let expected = fresh.render_frame(&doc, t, true).expect("render");
        assert_eq!(
            layer, expected,
            "layer != fresh render: layout={layout:?} t={t}"
        );

        // Rows outside the reported set must be all-zero (the invariant the
        // lazy clear and the banded composite both rely on).
        let stride = (w * 4) as usize;
        let mut outside_dirty = vec![true; h as usize];
        for &(y0, y1) in &rows {
            for m in outside_dirty.iter_mut().take(y1 as usize).skip(y0 as usize) {
                *m = false;
            }
        }
        for (y, clean) in outside_dirty.iter().enumerate() {
            if *clean {
                assert!(
                    layer[y * stride..(y + 1) * stride].iter().all(|&b| b == 0),
                    "row {y} outside the dirty set is non-zero: layout={layout:?} t={t}"
                );
            }
        }

        // 2. Banded composite == full-frame composite on this exact layer.
        let mut full = base.clone();
        let mut band = base.clone();
        composite::over_straight(&mut full, &layer);
        composite::over_straight_banded(&mut band, &layer, w as usize, &rows);
        assert_eq!(
            full, band,
            "banded composite != full: layout={layout:?} t={t}"
        );
    }
}
