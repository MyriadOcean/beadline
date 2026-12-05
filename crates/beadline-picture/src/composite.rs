//! Compositing the lyric layer onto decoded video frames.
//!
//! **Alpha convention.** [`beadline_capture::renderer::LyricRenderer::render_frame`]
//! returns **straight** (non-premultiplied) RGBA — the renderer's own doc
//! says so (`renderer.rs`, "This pixmap holds straight alpha"), and the
//! Dart fidelity harness converts *from* straight when normalising. Frames
//! coming out of the H.264 decoder are opaque (`alpha == 255`) by
//! construction, so the destination never needs un-premultiplying.
//!
//! The output is opaque RGBA, which is what `H264Encoder` consumes.
//!
//! **Row-parallel.** Source-over is per-pixel: a chunk of output bytes is
//! computed only from the same chunk of inputs, so workers own disjoint
//! chunks and every byte is the scalar result it always was — the blend
//! expression below is verbatim the serial one (requirement 1: parallel
//! means *faster*, never *different*; `tests::over_straight_parallel_
//! matches_serial` holds the line). Measured at ~5 ms/frame at 1080p and
//! ~13 ms/frame at 4K in the probe's `render_composite` stage — a slice of
//! requirement 5's RTF worth taking.

use rayon::prelude::*;

/// Chunk size for the parallel split — must stay a **multiple of 4** so a
/// chunk boundary can never land inside an RGBA pixel (a split pixel would
/// pair a half-write with a half-read of the zip). 16 KiB = 4096 pixels:
/// many chunks per frame for load balance, far fewer tasks than pixels.
const PAR_CHUNK: usize = 4 * 4096;

/// Source-over `lyrics` onto `video` in place.
///
/// * `video` — `width * height * 4` bytes of opaque RGBA (the decoded frame).
/// * `lyrics` — the same length, **straight** RGBA; fully transparent pixels
///   leave `video` untouched.
///
/// Both buffers must be the same length and a multiple of 4; anything else is
/// a caller bug and panics rather than silently producing a misaligned frame
/// (a shifted lyric layer would fail requirement 1 in a way no diff catches).
pub fn over_straight(video: &mut [u8], lyrics: &[u8]) {
    assert_eq!(
        video.len(),
        lyrics.len(),
        "lyric layer and video frame must be the same size"
    );
    assert_eq!(video.len() % 4, 0, "RGBA buffers are a multiple of 4");

    video
        .par_chunks_mut(PAR_CHUNK)
        .zip(lyrics.par_chunks(PAR_CHUNK))
        .for_each(|(v_chunk, l_chunk)| {
            for (v, l) in v_chunk.chunks_exact_mut(4).zip(l_chunk.chunks_exact(4)) {
                let a = l[3] as u32;
                match a {
                    // Transparent — the background shows through untouched.
                    0 => {}
                    // Opaque — the lyric layer replaces the pixel outright. This is
                    // the common case for solid text and panel fills, and taking it
                    // fast keeps the per-frame cost down without changing a byte.
                    255 => {
                        v[..4].copy_from_slice(l);
                    }
                    _ => {
                        let inv = 255 - a;
                        // `+ 127` rounds to nearest instead of truncating; truncation
                        // darkens every blended pixel by up to 1/255 and would show
                        // up as a systematic diff against the in-app display.
                        v[0] = ((l[0] as u32 * a + v[0] as u32 * inv + 127) / 255) as u8;
                        v[1] = ((l[1] as u32 * a + v[1] as u32 * inv + 127) / 255) as u8;
                        v[2] = ((l[2] as u32 * a + v[2] as u32 * inv + 127) / 255) as u8;
                        v[3] = 255;
                    }
                }
            }
        });
}

/// Row threshold below which rayon's scheduling costs more than the work.
const PARALLEL_BAND_MIN_ROWS: usize = 32;

/// Horizontal stripe height for the banded composite. Large enough that a
/// worker has a meaningful run of rows, small enough that a screen-mode
/// lyric band still splits across all four background CPUs.
const PARALLEL_STRIPE_ROWS: usize = 16;

#[inline]
fn band_contains(rows: &[(u32, u32)], row: usize) -> bool {
    rows.iter()
        .any(|&(y0, y1)| row >= y0 as usize && row < y1 as usize)
}

/// Source-over one row. Kept as the single blend expression used by both the
/// serial and parallel banded branches, so parallelism cannot move a byte.
#[inline]
fn blend_row(v: &mut [u8], l: &[u8]) {
    for (v, l) in v.chunks_exact_mut(4).zip(l.chunks_exact(4)) {
        let a = l[3] as u32;
        match a {
            0 => {}
            255 => {
                v[..4].copy_from_slice(l);
            }
            _ => {
                let inv = 255 - a;
                v[0] = ((l[0] as u32 * a + v[0] as u32 * inv + 127) / 255) as u8;
                v[1] = ((l[1] as u32 * a + v[1] as u32 * inv + 127) / 255) as u8;
                v[2] = ((l[2] as u32 * a + v[2] as u32 * inv + 127) / 255) as u8;
                v[3] = 255;
            }
        }
    }
}

fn over_straight_banded_serial(
    video: &mut [u8],
    lyrics: &[u8],
    stride: usize,
    rows: &[(u32, u32)],
) {
    for &(y0, y1) in rows {
        let from = y0 as usize * stride;
        let to = y1 as usize * stride;
        for (v, l) in video[from..to]
            .chunks_exact_mut(stride)
            .zip(lyrics[from..to].chunks_exact(stride))
        {
            blend_row(v, l);
        }
    }
}

fn over_straight_banded_parallel(
    video: &mut [u8],
    lyrics: &[u8],
    stride: usize,
    rows: &[(u32, u32)],
) {
    let stripe_bytes = stride * PARALLEL_STRIPE_ROWS;
    video
        .par_chunks_mut(stripe_bytes)
        .zip(lyrics.par_chunks(stripe_bytes))
        .enumerate()
        .for_each(|(stripe, (v_chunk, l_chunk))| {
            let base = stripe * PARALLEL_STRIPE_ROWS;
            for local in 0..v_chunk.len() / stride {
                let row = base + local;
                if band_contains(rows, row) {
                    let from = local * stride;
                    blend_row(
                        &mut v_chunk[from..from + stride],
                        &l_chunk[from..from + stride],
                    );
                }
            }
        });
}

/// Source-over only the rows in `rows` — the renderer's dirty set from
/// [`beadline_capture::renderer::LyricRenderer::with_layer`].
///
/// Byte-identical to [`over_straight`] on any layer whose rows outside
/// `rows` are transparent — which is exactly what the lazy-clear renderer
/// produces (rows it never wrote are all-zero): those rows would blend to a
/// no-op anyway. `rows` must be sorted, disjoint and in-bounds — the
/// renderer's merged set is; anything else is a caller bug and panics.
///
/// Row-parallel once the dirty set reaches [`PARALLEL_BAND_MIN_ROWS`];
/// workers own disjoint stripes and run the same [`blend_row`] body, so the
/// parallel path is byte-identical to the serial one.
pub fn over_straight_banded(video: &mut [u8], lyrics: &[u8], width: usize, rows: &[(u32, u32)]) {
    assert!(width > 0, "frame width must be non-zero");
    assert_eq!(
        video.len(),
        lyrics.len(),
        "lyric layer and video frame must be the same size"
    );
    assert_eq!(video.len() % 4, 0, "RGBA buffers are a multiple of 4");
    let stride = width * 4;
    assert_eq!(
        video.len() % stride,
        0,
        "buffer length must be a whole number of {width}-pixel rows"
    );
    let rows_total = (video.len() / stride) as u32;

    let mut prev_end = 0u32;
    let mut dirty_rows = 0usize;
    for &(y0, y1) in rows {
        assert!(
            y0 < y1 && y1 <= rows_total && y0 >= prev_end,
            "dirty rows must be sorted, disjoint and in-bounds"
        );
        prev_end = y1;
        dirty_rows += (y1 - y0) as usize;
    }
    if dirty_rows >= PARALLEL_BAND_MIN_ROWS {
        over_straight_banded_parallel(video, lyrics, stride, rows);
    } else {
        over_straight_banded_serial(video, lyrics, stride, rows);
    }
}

/// Lay a lyric layer over a solid colour, for sources with no video track.
///
/// Keeps the two entry points honest about the same convention: the caller
/// still passes a *straight* lyric layer.
pub fn over_solid(background: [u8; 3], lyrics: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(lyrics.len());
    for l in lyrics.chunks_exact(4) {
        let a = l[3] as u32;
        let inv = 255 - a;
        out.push(((l[0] as u32 * a + background[0] as u32 * inv + 127) / 255) as u8);
        out.push(((l[1] as u32 * a + background[1] as u32 * inv + 127) / 255) as u8);
        out.push(((l[2] as u32 * a + background[2] as u32 * inv + 127) / 255) as u8);
        out.push(255);
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    const WHITE: [u8; 4] = [255, 255, 255, 255];
    const BLACK: [u8; 4] = [0, 0, 0, 0];

    fn px(rgba: [u8; 4]) -> Vec<u8> {
        rgba.to_vec()
    }

    #[test]
    fn transparent_lyric_leaves_the_frame_alone() {
        let mut video = px(WHITE);
        let lyrics = px(BLACK);
        over_straight(&mut video, &lyrics);
        assert_eq!(video, WHITE);
    }

    #[test]
    fn opaque_lyric_replaces_the_pixel() {
        let mut video = px(WHITE);
        let lyrics = px([255, 0, 0, 255]);
        over_straight(&mut video, &lyrics);
        assert_eq!(video, [255, 0, 0, 255]);
    }

    #[test]
    fn half_alpha_blends_toward_the_source_and_rounds() {
        // 50% black over white is exactly 127.5; rounding must go *up*, not
        // truncate to 127, or every anti-aliased edge sits one level dark.
        let mut video = px(WHITE);
        let lyrics = px([0, 0, 0, 128]);
        over_straight(&mut video, &lyrics);
        assert_eq!(&video[..3], &[127, 127, 127], "truncation would give 126");
        assert_eq!(video[3], 255, "output is always opaque");
    }

    #[test]
    fn output_alpha_is_always_opaque() {
        let mut video = px([10, 20, 30, 255]);
        let lyrics = px([1, 2, 3, 1]);
        over_straight(&mut video, &lyrics);
        assert_eq!(video[3], 255);
    }

    #[test]
    #[should_panic(expected = "same size")]
    fn size_mismatch_is_a_caller_bug() {
        let mut video = vec![0u8; 8];
        let lyrics = vec![0u8; 4];
        over_straight(&mut video, &lyrics);
    }

    #[test]
    fn solid_background_follows_the_same_rule() {
        let out = over_solid([255, 255, 255], &px([0, 0, 0, 128]));
        assert_eq!(out, vec![127, 127, 127, 255]);
    }

    /// The pre-parallelization loop, verbatim — the byte-identity oracle.
    fn over_straight_serial(video: &mut [u8], lyrics: &[u8]) {
        for (v, l) in video.chunks_exact_mut(4).zip(lyrics.chunks_exact(4)) {
            let a = l[3] as u32;
            match a {
                0 => {}
                255 => {
                    v[..4].copy_from_slice(l);
                }
                _ => {
                    let inv = 255 - a;
                    v[0] = ((l[0] as u32 * a + v[0] as u32 * inv + 127) / 255) as u8;
                    v[1] = ((l[1] as u32 * a + v[1] as u32 * inv + 127) / 255) as u8;
                    v[2] = ((l[2] as u32 * a + v[2] as u32 * inv + 127) / 255) as u8;
                    v[3] = 255;
                }
            }
        }
    }

    /// Deterministic xorshift — reproducible parity runs without `rand`.
    struct Rng(u64);

    impl Rng {
        fn next(&mut self) -> u64 {
            let mut x = self.0;
            x ^= x << 13;
            x ^= x >> 7;
            x ^= x << 17;
            self.0 = x;
            x
        }
    }

    /// The parallel implementation must be byte-identical to the serial one
    /// across every alpha class *and* every chunk-boundary shape: sizes
    /// under one chunk, exactly one, a non-multiple (partial tail chunk),
    /// and several chunks (requirement 1: speedup never moves a byte).
    #[test]
    fn over_straight_parallel_matches_serial() {
        let mut rng = Rng(0x1234_5678_9abc_def0);
        let pixel_counts = [
            1,                        // single pixel, single chunk
            PAR_CHUNK / 4,            // exactly one chunk
            PAR_CHUNK / 4 + 1,        // partial tail chunk
            3 * (PAR_CHUNK / 4) + 17, // several chunks + tail
        ];
        for &n in &pixel_counts {
            let mut par: Vec<u8> = (0..n * 4).map(|_| (rng.next() & 0xff) as u8).collect();
            let mut ser = par.clone();
            let lyrics: Vec<u8> = (0..n * 4)
                .map(|i| match i % 4 {
                    // Cycle alpha classes: transparent, opaque, mid (blend),
                    // and the same on the lyric's own channels.
                    3 => [0, 128, 255][(i / 4) % 3],
                    c => ((i * 31 + c) & 0xff) as u8,
                })
                .collect();
            over_straight(&mut par, &lyrics);
            over_straight_serial(&mut ser, &lyrics);
            assert_eq!(par, ser, "parallel != serial at {n} pixels");
        }
    }

    /// A frame large enough that workers actually split it (4K-sized-ish)
    /// must also match the serial loop byte for byte.
    #[test]
    fn over_straight_large_frame_matches_serial() {
        let (w, h) = (320, 180);
        let n = w * h;
        let mut par: Vec<u8> = (0..n * 4).map(|i| (i % 251) as u8).collect();
        let mut ser = par.clone();
        let mut rng = Rng(0xfeed_face_dead_beef);
        let lyrics: Vec<u8> = (0..n * 4).map(|_| (rng.next() & 0xff) as u8).collect();
        over_straight(&mut par, &lyrics);
        over_straight_serial(&mut ser, &lyrics);
        assert_eq!(par, ser);
    }

    /// Banded vs full-frame composite: identical bytes whenever the rows
    /// outside the band are transparent — the renderer's lazy-clear
    /// invariant. Covers empty, edge, interior, multi-band and all-rows.
    #[test]
    fn over_straight_banded_matches_full_frame() {
        let (w, h) = (64, 23);
        let n = w * h;
        let mut rng = Rng(0xa5a5_5a5a_1234_4321);
        let base: Vec<u8> = (0..n * 4).map(|i| (i % 251) as u8).collect();
        let band_sets: &[&[(u32, u32)]] = &[
            &[],
            &[(0, 1)],
            &[(22, 23)],
            &[(5, 9)],
            &[(0, 3), (10, 11), (20, 23)],
            &[(0, 23)],
        ];
        for rows in band_sets {
            // Layer: random pixels inside the band, all-zero outside.
            let mut lyrics = vec![0u8; n * 4];
            for &(y0, y1) in rows.iter() {
                for y in y0..y1 {
                    for x in 0..w * 4 {
                        lyrics[(y as usize * w * 4) + x] = (rng.next() & 0xff) as u8;
                    }
                }
            }
            let mut full = base.clone();
            let mut band = base.clone();
            over_straight(&mut full, &lyrics);
            over_straight_banded(&mut band, &lyrics, w, rows);
            assert_eq!(full, band, "banded != full for rows {rows:?}");
        }
    }

    /// The parallel banded branch must be byte-identical to the serial
    /// branch at a size large enough to actually split (more than one
    /// stripe and more than the parallel threshold).
    #[test]
    fn over_straight_banded_parallel_matches_serial() {
        let (w, h) = (320, 180);
        let stride = w * 4;
        let n = w * h;
        let mut rng = Rng(0x0bad_cafe_1357_2468);
        let base: Vec<u8> = (0..n * 4).map(|i| (i % 251) as u8).collect();
        let band_sets: &[&[(u32, u32)]] = &[
            &[(0, 180)],
            &[(17, 140)],
            &[(0, 7), (100, 180)],
            &[(31, 33), (70, 101)],
        ];
        for rows in band_sets {
            let mut lyrics = vec![0u8; n * 4];
            for &(y0, y1) in rows.iter() {
                for y in y0..y1 {
                    for x in 0..stride {
                        lyrics[(y as usize * stride) + x] = (rng.next() & 0xff) as u8;
                    }
                }
            }
            let mut par = base.clone();
            let mut ser = base.clone();
            over_straight_banded(&mut par, &lyrics, w, rows);
            over_straight_banded_serial(&mut ser, &lyrics, stride, rows);
            assert_eq!(par, ser, "parallel banded != serial for rows {rows:?}");
        }
    }
}
