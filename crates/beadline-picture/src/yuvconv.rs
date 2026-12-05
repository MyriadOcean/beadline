//! The hardware seam's two colour conversions, as pure functions.
//!
//! Moved out of [`crate::hw_android`] deliberately: the *math* has no NDK
//! dependency, only the buffers around it do, and living here means the
//! host test suite pins **byte-identity** of the parallel implementations
//! against serial reference oracles on every `cargo test` (requirement 1: a
//! speedup may not move a single output byte).
//!
//! **Why parallel is safe.** Every loop here is independent across rows:
//! luma rows read their own luma line, chroma rows their own row pair,
//! RGBA→YUV chroma cells their own 2×2 block. Splitting rows across rayon
//! workers runs *the same scalar expression* on disjoint output bytes — no
//! SIMD width changes, no FMA reassociation, no reduction order to drift.
//! Byte-identical by construction; the tests hold the line anyway.
//!
//! **Why NEON is safe (aarch64 only — `mod neon` below).** The public
//! functions dispatch to vector row loops on aarch64; the scalar row loops
//! stay compiled as the reference (`*_scalar` entry points, also what every
//! other architecture runs). The byte-identity argument, instruction by
//! instruction:
//!
//! * `vfmaq_f32(a, b, c)` computes a + b×c with **one** rounding — exactly
//!   what Rust's `f32::mul_add` promises and exactly what LLVM lowers
//!   `mul_add` to on aarch64 (`llvm.fma`); the fused product bits match.
//! * `vmulq_f32` is plain IEEE multiply — commutative, identical bits to
//!   `Y_MUL * y_value` regardless of operand order.
//! * `vminq`/`vmaxq` ≡ `f32::clamp` for the finite values here: inputs are
//!   u8-derived f32s and finite constants, so no NaN/Inf is constructible,
//!   and clamp's min/max comparisons pick the same value.
//! * `fcvtq_u32_f32` (FCVTZU) truncates toward zero and saturates, which is
//!   what Rust's `x as u8` does — and every value the formulas can produce
//!   (decode: clamped to [0,255] first; luma ∈ [16,236]; chroma ∈
//!   [16,242] by the coefficient ranges) stays in range anyway.
//! * the chroma integer average sums u8 lanes in a different associative
//!   order (still plain integer addition — the same integer) and divides
//!   with `vshrq_n_u16(_, 2)`, whose truncation ≡ scalar `/4`.
//!
//! Chroma reads keep the scalar `.get().unwrap_or(128)` contract exactly:
//! the vector path only runs when the *whole* group's byte span is inside
//! the slice (checked once per group); otherwise that group runs through
//! the shared scalar pixel helper. Tails (widths not a multiple of the
//! vector group) always run through the same helpers, so host oracles pin
//! them. The on-device proof is [`conv_parity_selftest`] — run from adb
//! via the `HW_CONV_SELFTEST` broadcast — which byte-compares the vector
//! entry points against `*_scalar` over the same size matrix the host
//! oracles use.
//!
//! **Why it matters (measured on the target phone, requirement 5):** these
//! conversions are ~68 % of the frame loop's wall at 1080p30 and ~75 % at
//! 4K30 (`dec_conv`/`enc_conv` in the in-app probe's `stages:` line) while
//! the codecs' own I/O costs single-digit milliseconds — and LLVM does *not*
//! auto-vectorize the scalar loops (zero `vector<4 x float>` in the release
//! IR), so hand-written NEON is the only way to get SIMD width into this
//! math. More RTF is always better: a phone casting in a KTV room is never
//! otherwise idle.

use rayon::prelude::*;

// ── conversions: openh264's exact scalar math (requirement 1 parity) ───────
//
// The software pipeline decodes with openh264 and encodes through
// openh264's RGBA→YUV writer. Both conversions below are coefficient-for-
// coefficient copies of that crate's scalar implementations (verified
// against openh264 0.9.8 sources): the hardware path may differ in codec,
// but not in colour math, so hardware output equals software output
// modulo the two codecs' own rounding.

/// openh264 `yuv2rgb`: limited-range BT.601, always — no stream-tag
/// switch, because the software path has none either.
const Y_MUL: f32 = 255.0 / 219.0;
const RV_MUL: f32 = 255.0 / 224.0 * 1.402;
const GV_MUL: f32 = -255.0 / 224.0 * 1.402 * 0.299 / 0.587;
const GU_MUL: f32 = -255.0 / 224.0 * 1.772 * 0.114 / 0.587;
const BU_MUL: f32 = 255.0 / 224.0 * 1.772;

/// Chroma planes, either planar (I420: U and V separate) or interleaved
/// (NV12: UVUV…), both with their own row stride.
pub enum Chroma<'a> {
    Planar {
        u: &'a [u8],
        v: &'a [u8],
        stride: usize,
    },
    Semi {
        uv: &'a [u8],
        stride: usize,
    },
}

impl<'a> Chroma<'a> {
    /// `(u, v)` for the chroma cell covering luma pixel `(x, y)`.
    #[inline]
    fn sample(&self, x: usize, y: usize) -> (u8, u8) {
        let (cx, cy) = (x / 2, y / 2);
        match self {
            Self::Planar { u, v, stride } => (
                u.get(cy * stride + cx).copied().unwrap_or(128),
                v.get(cy * stride + cx).copied().unwrap_or(128),
            ),
            Self::Semi { uv, stride } => {
                let o = cy * stride + cx * 2;
                (
                    uv.get(o).copied().unwrap_or(128),
                    uv.get(o + 1).copied().unwrap_or(128),
                )
            }
        }
    }
}

// ── shared scalar pixel helpers ────────────────────────────────────────────
//
// One copy of the per-pixel math, used by the scalar row loops *and* by
// the NEON tails/fallbacks — so a vector path can never drift from the
// scalar reference in the pixels the vector code does not cover (odd
// widths, out-of-range chroma groups). The host oracles pin these helpers
// against the verbatim pre-parallelization loops in `tests`.

/// One decoded RGBA pixel from raw Y, U, V bytes — openh264's
/// `yuv2rgb` (limited-range BT.601), the exact expression the serial
/// oracle carries.
#[inline(always)]
fn decode_px(y: u8, u_raw: u8, v_raw: u8) -> [u8; 4] {
    let y_value = Y_MUL * (f32::from(y) - 16.0);
    let u_value = f32::from(u_raw) - 128.0;
    let v_value = f32::from(v_raw) - 128.0;
    let r = RV_MUL.mul_add(v_value, y_value);
    let g = GV_MUL.mul_add(v_value, GU_MUL.mul_add(u_value, y_value));
    let b = BU_MUL.mul_add(u_value, y_value);
    [
        r.clamp(0.0, 255.0) as u8,
        g.clamp(0.0, 255.0) as u8,
        b.clamp(0.0, 255.0) as u8,
        255,
    ]
}

/// One encoded luma byte from the RGBA bytes at `o` — openh264's `write_y`.
#[inline(always)]
fn luma_px(rgba: &[u8], o: usize) -> u8 {
    let (r, g, b) = (
        f32::from(rgba[o]),
        f32::from(rgba[o + 1]),
        f32::from(rgba[o + 2]),
    );
    let yv = 0.09765625f32.mul_add(b, 0.2578125f32.mul_add(r, 0.50390625 * g)) + 16.0;
    yv as u8
}

/// YUV 4:2:0 → RGBA, stride-aware, coefficient-for-coefficient openh264
/// scalar math (limited-range BT.601). Writes `w*h*4` bytes.
///
/// Row-parallel, and on aarch64 vector per row; both byte-identical to the
/// serial loop (module doc), pinned by `tests::yuv420_*` on the host and
/// [`conv_parity_selftest`] on the target.
pub fn yuv420_to_rgba(
    y: &[u8],
    chroma: &Chroma,
    y_stride: usize,
    width: usize,
    height: usize,
    out: &mut [u8],
) {
    yuv420_impl(
        y,
        chroma,
        y_stride,
        width,
        height,
        out,
        cfg!(target_arch = "aarch64"),
    );
}

/// The scalar reference entry point — same contract as [`yuv420_to_rgba`],
/// never vectorized on any architecture. Kept public for the on-device
/// parity selftest ([`conv_parity_selftest`]).
pub fn yuv420_to_rgba_scalar(
    y: &[u8],
    chroma: &Chroma,
    y_stride: usize,
    width: usize,
    height: usize,
    out: &mut [u8],
) {
    yuv420_impl(y, chroma, y_stride, width, height, out, false);
}

/// One orchestration for both entry points; `vec` only decides which row
/// body runs (the NEON branch is compiled out entirely on non-aarch64).
#[allow(clippy::too_many_arguments)]
fn yuv420_impl(
    y: &[u8],
    chroma: &Chroma,
    y_stride: usize,
    width: usize,
    height: usize,
    out: &mut [u8],
    vec: bool,
) {
    debug_assert!(out.len() >= width * height * 4);
    if width == 0 || height == 0 {
        // The serial reference's loops never run either. (Also unreachable
        // at the real call sites: the decoder rejects a zero dimension at
        // format time — and `par_chunks_mut(0)` would panic.)
        return;
    }
    let row_bytes = width * 4;
    out.par_chunks_mut(row_bytes)
        .zip((0..height).into_par_iter())
        .for_each(|(out_row, row)| decode_row(y, chroma, row, y_stride, width, out_row, vec));
}

/// Row dispatcher: vector on aarch64 when asked, scalar otherwise.
#[inline(always)]
#[allow(clippy::too_many_arguments)]
fn decode_row(
    y: &[u8],
    chroma: &Chroma,
    row: usize,
    y_stride: usize,
    width: usize,
    out_row: &mut [u8],
    vec: bool,
) {
    let _ = vec;
    #[cfg(target_arch = "aarch64")]
    {
        if vec {
            neon::decode_row(y, chroma, row, y_stride, width, out_row);
            return;
        }
    }
    decode_row_scalar(y, chroma, row, y_stride, width, out_row);
}

/// The scalar row body — also what NEON falls back to per group/tail.
#[inline(always)]
#[allow(clippy::too_many_arguments)]
fn decode_row_scalar(
    y: &[u8],
    chroma: &Chroma,
    row: usize,
    y_stride: usize,
    width: usize,
    out_row: &mut [u8],
) {
    let y_row = row * y_stride;
    for x in 0..width {
        let (u_raw, v_raw) = chroma.sample(x, row);
        out_row[x * 4..x * 4 + 4].copy_from_slice(&decode_px(y[y_row + x], u_raw, v_raw));
    }
}

/// RGBA → stride-aware NV12 (or I420), openh264's scalar writer math:
/// per-pixel limited-range BT.601 luma, chroma from the **integer average
/// of the 2×2 block** — identical to what `H264Encoder` feeds its software
/// encoder today, so both backends receive the same YUV for the same
/// composited picture.
///
/// `dst` must be `stride * slice * 3 / 2` bytes (checked by the caller).
///
/// Row-parallel (luma rows, then chroma row pairs), vector per row on
/// aarch64 — byte-identical to the serial loop, pinned by
/// `tests::rgba_to_yuv_*` and [`conv_parity_selftest`].
pub fn rgba_to_yuv(
    rgba: &[u8],
    width: usize,
    height: usize,
    stride: usize,
    slice: usize,
    semi: bool,
    dst: &mut [u8],
) {
    rgba_to_yuv_impl(
        rgba,
        width,
        height,
        stride,
        slice,
        semi,
        dst,
        cfg!(target_arch = "aarch64"),
    );
}

/// The scalar reference entry point — same contract as [`rgba_to_yuv`],
/// never vectorized on any architecture. Kept public for the on-device
/// parity selftest ([`conv_parity_selftest`]).
#[allow(clippy::too_many_arguments)]
pub fn rgba_to_yuv_scalar(
    rgba: &[u8],
    width: usize,
    height: usize,
    stride: usize,
    slice: usize,
    semi: bool,
    dst: &mut [u8],
) {
    rgba_to_yuv_impl(rgba, width, height, stride, slice, semi, dst, false);
}

/// One orchestration for both entry points: size math, padding fill, then
/// the parallel luma and chroma row loops. `vec` only decides which row
/// body runs.
#[allow(clippy::too_many_arguments)]
fn rgba_to_yuv_impl(
    rgba: &[u8],
    width: usize,
    height: usize,
    stride: usize,
    slice: usize,
    semi: bool,
    dst: &mut [u8],
    vec: bool,
) {
    let y_bytes = stride * slice;
    let c_stride = if semi { stride } else { stride / 2 };
    let c_bytes = c_stride * (slice / 2);
    // NV12's chroma *is* `c_bytes` (one interleaved plane); I420 needs two
    // planes of `c_bytes`. The pre-existing assert used `c_bytes * 2`
    // unconditionally — over-counting NV12 by a whole chroma plane — which
    // never fired: release builds compile `debug_assert!` out and the
    // module was Android-only (no host test ran it until these parity
    // oracles). The math below is untouched by the fix.
    debug_assert!(dst.len() >= y_bytes + if semi { c_bytes } else { c_bytes * 2 });

    // Padding = black in limited range: luma 16, chroma neutral.
    for b in dst.iter_mut() {
        *b = 0x10;
    }
    let (u_off, v_off) = if semi {
        dst[y_bytes..].fill(0x80);
        (0, 0) // planar offsets unused
    } else {
        (y_bytes, y_bytes + c_bytes)
    };
    if width == 0 || height == 0 {
        // Serial parity: the fill above has happened, the pixel loops below
        // would not have run. (Width 0 would also make `par_chunks_mut(0)`
        // panic — unreachable at the call sites, which reject zero dims.)
        return;
    }

    // Luma: per pixel, exactly openh264's write_y — rows independent, and
    // rgba row `y` is the same row number as the dst row being written.
    dst[..y_bytes]
        .par_chunks_mut(stride)
        .zip((0..height).into_par_iter())
        .for_each(|(dst_row, y)| luma_row(rgba, width, y, dst_row, vec));

    // Chroma: 2×2 integer-averaged RGB, then the same formulas — one
    // chroma row per two rgba rows.
    let c_w = width / 2;
    let c_h = height / 2;
    if c_w == 0 || c_h == 0 {
        return; // serial parity: the chroma loop would not have run
    }
    if semi {
        let chroma_stride = stride;
        dst[y_bytes..]
            .par_chunks_mut(chroma_stride)
            .zip((0..c_h).into_par_iter())
            .for_each(|(chroma_row, cy)| chroma_semi_row(rgba, width, cy, chroma_row, vec));
    } else {
        let (u_part, v_part) = dst[y_bytes..].split_at_mut(c_bytes);
        u_part
            .par_chunks_mut(c_stride)
            .zip(v_part.par_chunks_mut(c_stride))
            .zip((0..c_h).into_par_iter())
            .for_each(|((u_row, v_row), cy)| chroma_planar_row(rgba, width, cy, u_row, v_row, vec));
        // `u_off`/`v_off` describe the same layout this split just wrote;
        // referenced so the planar offsets stay load-bearing for readers.
        debug_assert_eq!(u_off, y_bytes);
        debug_assert_eq!(v_off, y_bytes + c_bytes);
    }
}

/// Luma row dispatcher (see [`decode_row`]).
#[inline(always)]
fn luma_row(rgba: &[u8], width: usize, y: usize, dst_row: &mut [u8], vec: bool) {
    let _ = vec;
    #[cfg(target_arch = "aarch64")]
    {
        if vec {
            neon::luma_row(rgba, width, y, dst_row);
            return;
        }
    }
    luma_row_scalar(rgba, width, y, dst_row);
}

/// The scalar luma row body — also NEON's tail.
#[inline(always)]
fn luma_row_scalar(rgba: &[u8], width: usize, y: usize, dst_row: &mut [u8]) {
    let rgba_row = y * width * 4;
    for x in 0..width {
        dst_row[x] = luma_px(rgba, rgba_row + x * 4);
    }
}

/// NV12 chroma row dispatcher (see [`decode_row`]).
#[inline(always)]
#[allow(clippy::too_many_arguments)]
fn chroma_semi_row(rgba: &[u8], width: usize, cy: usize, row: &mut [u8], vec: bool) {
    let _ = vec;
    #[cfg(target_arch = "aarch64")]
    {
        if vec {
            neon::chroma_semi_row(rgba, width, cy, row);
            return;
        }
    }
    chroma_semi_row_scalar(rgba, width, cy, row);
}

/// The scalar NV12 chroma row body — also NEON's tail.
#[inline(always)]
fn chroma_semi_row_scalar(rgba: &[u8], width: usize, cy: usize, row: &mut [u8]) {
    let py = cy * 2;
    for cx in 0..width / 2 {
        let (u, v) = chroma_of_block(rgba, width, cx * 2, py);
        row[cx * 2] = u;
        row[cx * 2 + 1] = v;
    }
}

/// I420 chroma row dispatcher (see [`decode_row`]).
#[inline(always)]
#[allow(clippy::too_many_arguments)]
fn chroma_planar_row(
    rgba: &[u8],
    width: usize,
    cy: usize,
    u_row: &mut [u8],
    v_row: &mut [u8],
    vec: bool,
) {
    let _ = vec;
    #[cfg(target_arch = "aarch64")]
    {
        if vec {
            neon::chroma_planar_row(rgba, width, cy, u_row, v_row);
            return;
        }
    }
    chroma_planar_row_scalar(rgba, width, cy, u_row, v_row);
}

/// The scalar I420 chroma row body — also NEON's tail.
#[inline(always)]
#[allow(clippy::too_many_arguments)]
fn chroma_planar_row_scalar(
    rgba: &[u8],
    width: usize,
    cy: usize,
    u_row: &mut [u8],
    v_row: &mut [u8],
) {
    let py = cy * 2;
    for cx in 0..width / 2 {
        let (u, v) = chroma_of_block(rgba, width, cx * 2, py);
        u_row[cx] = u;
        v_row[cx] = v;
    }
}

/// `(u, v)` for the 2×2 rgba block at `(px, py)` — the integer average of
/// the block, then openh264's chroma formulas. Shared by both planar and
/// semi-planar writers (scalar bodies and NEON tails) so there is one copy
/// of the math.
#[inline]
fn chroma_of_block(rgba: &[u8], width: usize, px: usize, py: usize) -> (u8, u8) {
    let mut sr = 0u32;
    let mut sg = 0u32;
    let mut sb = 0u32;
    for (dx, dy) in [(0usize, 0usize), (0, 1), (1, 0), (1, 1)] {
        let o = ((py + dy) * width + (px + dx)) * 4;
        sr += u32::from(rgba[o]);
        sg += u32::from(rgba[o + 1]);
        sb += u32::from(rgba[o + 2]);
    }
    let (r, g, b) = ((sr / 4) as f32, (sg / 4) as f32, (sb / 4) as f32);
    let u = 0.4375f32.mul_add(b, (-0.1484375f32).mul_add(r, -0.2890625 * g)) + 128.0;
    let v = (-0.0703125f32).mul_add(b, 0.4375f32.mul_add(r, -0.3671875 * g)) + 128.0;
    (u as u8, v as u8)
}

// ── band-restricted conversion over owned planes ────────────────────────────
//
// The hardware decoder hands frames over as decoded planes; the lyric layer
// only touches a band of rows. These entry points convert/composite/write
// back exactly that band — reusing the per-row kernels above, so every row
// they touch is byte-identical to the full-frame entry points — and leave
// the rest of the frame as the decoder produced it (a passthrough closer to
// the source than a full-frame round-trip would be).

/// Owned chroma planes of a [`Yuv420`] — the buffer form of [`Chroma`].
#[derive(Debug)]
pub enum OwnedChroma {
    Planar {
        u: Vec<u8>,
        v: Vec<u8>,
        stride: usize,
    },
    Semi {
        uv: Vec<u8>,
        stride: usize,
    },
}

impl Default for OwnedChroma {
    fn default() -> Self {
        Self::Semi {
            uv: Vec::new(),
            stride: 0,
        }
    }
}

impl OwnedChroma {
    /// The borrowed view the per-row kernels take.
    pub fn view(&self) -> Chroma<'_> {
        match self {
            Self::Planar { u, v, stride } => Chroma::Planar {
                u,
                v,
                stride: *stride,
            },
            Self::Semi { uv, stride } => Chroma::Semi {
                uv,
                stride: *stride,
            },
        }
    }
}

/// One decoded frame in its YUV 4:2:0 form — the hardware decoder's native
/// output, carried through the pipeline so the compositor can touch only
/// the lyric band's rows. Luma rows live `y_stride` apart (≥ width — codecs
/// pad); the buffer holds exactly `height` rows, the chroma plane
/// `height / 2`.
#[derive(Default, Debug)]
pub struct Yuv420 {
    pub width: u32,
    pub height: u32,
    pub y_stride: usize,
    pub y: Vec<u8>,
    pub chroma: OwnedChroma,
}

impl Yuv420 {
    /// Resize the planes to this geometry, reusing buffers when the layout
    /// already matches (steady state allocates nothing). New bytes take the
    /// writer's neutral fill so padding is well-defined. The chroma plane
    /// holds `ceil(height / 2)` rows: a 4:2:0 cell covering the last luma
    /// row of an odd-height picture is real data the codec produced, and
    /// the passthrough must not drop it.
    pub fn resize_to(&mut self, width: u32, height: u32, y_stride: usize, semi: bool) {
        let chroma_stride = if semi { y_stride } else { y_stride / 2 };
        let y_len = y_stride * height as usize;
        let c_len = chroma_stride * (height as usize).div_ceil(2);
        if self.y.len() != y_len {
            self.y.resize(y_len, 0x10);
        }
        self.width = width;
        self.height = height;
        self.y_stride = y_stride;
        match (&mut self.chroma, semi) {
            (OwnedChroma::Semi { uv, stride }, true) => {
                *stride = chroma_stride;
                if uv.len() != c_len {
                    uv.resize(c_len, 0x80);
                }
            }
            (OwnedChroma::Planar { u, v, stride }, false) => {
                *stride = chroma_stride;
                if u.len() != c_len {
                    u.resize(c_len, 0x80);
                }
                if v.len() != c_len {
                    v.resize(c_len, 0x80);
                }
            }
            (slot, _) => {
                *slot = if semi {
                    OwnedChroma::Semi {
                        uv: vec![0x80; c_len],
                        stride: chroma_stride,
                    }
                } else {
                    OwnedChroma::Planar {
                        u: vec![0x80; c_len],
                        v: vec![0x80; c_len],
                        stride: chroma_stride,
                    }
                };
            }
        }
    }

    /// The borrowed chroma view the conversion kernels take.
    pub fn chroma_view(&self) -> Chroma<'_> {
        self.chroma.view()
    }
}

/// Precomputed box-filter ranges for downscaling a [`Yuv420`].
///
/// The same integer box filter as [`crate::scale::scale_rgba`]: every source
/// sample contributes exactly once, so flat areas stay flat and no ringing
/// is introduced. Ranges are computed once per source/output geometry and
/// reused for every frame of the stream.
#[derive(Debug, Clone)]
pub struct YuvScalePlan {
    sw: u32,
    sh: u32,
    dw: u32,
    dh: u32,
    /// Destination luma column `x` covers source columns `x0[x]..x0[x+1]`.
    x0: Vec<usize>,
    /// Destination luma row `y` covers source rows `y0[y]..y0[y+1]`.
    y0: Vec<usize>,
    /// Destination chroma column/row ranges, in the 4:2:0 chroma grid.
    cx0: Vec<usize>,
    cy0: Vec<usize>,
    cw: usize,
    ch: usize,
}

impl YuvScalePlan {
    pub fn new(sw: u32, sh: u32, dw: u32, dh: u32) -> Self {
        let (sw, sh, dw, dh) = (sw.max(2), sh.max(2), dw.max(2), dh.max(2));
        let x0 = box_ranges(sw as usize, dw as usize);
        let y0 = box_ranges(sh as usize, dh as usize);
        // The output is even (H.264 4:2:0); the destination chroma plane is
        // `dw/2` columns and `ceil(dh/2)` rows, matching `resize_to`.
        let cw = (dw as usize / 2).max(1);
        let ch = (dh as usize).div_ceil(2).max(1);
        let scw = (sw as usize / 2).max(1);
        let sch = (sh as usize).div_ceil(2).max(1);
        let cx0 = box_ranges(scw, cw);
        let cy0 = box_ranges(sch, ch);
        Self {
            sw,
            sh,
            dw,
            dh,
            x0,
            y0,
            cx0,
            cy0,
            cw,
            ch,
        }
    }

    /// Whether this plan already describes `sw × sh → dw × dh`.
    pub fn matches(&self, sw: u32, sh: u32, dw: u32, dh: u32) -> bool {
        self.sw == sw && self.sh == sh && self.dw == dw && self.dh == dh
    }
}

/// `ranges[i]..ranges[i+1]` covers destination cell `i`; the last entry is
/// `src`. Every range is at least one sample, so a source narrower than the
/// destination cannot produce an empty box (the caller never upscales, but
/// an odd/even rounding difference must still be safe).
fn box_ranges(src: usize, dst: usize) -> Vec<usize> {
    let mut ranges = vec![0usize; dst + 1];
    for (i, slot) in ranges.iter_mut().enumerate().take(dst) {
        *slot = i * src / dst.max(1);
    }
    ranges[dst] = src;
    ranges
}

/// Box-filter `src` into `dst` at the geometry described by `plan`.
///
/// Only downscaling is expected (`plan.dw <= plan.sw`, `plan.dh <= plan.sh`);
/// a 1:1 plan is a plane copy. `dst` is resized to planar I420 at the output
/// geometry, reusing its buffers when the layout already matches.
pub fn scale_yuv420(src: &Yuv420, plan: &YuvScalePlan, dst: &mut Yuv420) {
    scale_yuv420_impl(src, plan, dst, true, true);
}

/// The same box filter, always serial — the private oracle the parallel
/// entry point is byte-compared against in this module's tests.
#[cfg(test)]
fn scale_yuv420_serial(src: &Yuv420, plan: &YuvScalePlan, dst: &mut Yuv420) {
    scale_yuv420_impl(src, plan, dst, false, false);
}

/// Row threshold below which rayon's scheduling costs more than the work;
/// both branches call the same row bodies, so the output is byte-identical.
const PARALLEL_SCALE_MIN_ROWS: usize = 32;

fn scale_yuv420_impl(
    src: &Yuv420,
    plan: &YuvScalePlan,
    dst: &mut Yuv420,
    parallel: bool,
    fast_integer: bool,
) {
    debug_assert_eq!(src.width, plan.sw);
    debug_assert_eq!(src.height, plan.sh);
    let dw = plan.dw as usize;
    let dh = plan.dh as usize;
    dst.resize_to(plan.dw, plan.dh, dw, false);

    // Luma: every destination pixel is the mean of its source box. Rows are
    // independent (the module doc's parallel-safety argument); each worker
    // writes its own row of the output plane.
    let luma_fast = fast_integer
        .then(|| integer_scale(plan.sw as usize, dw).zip(integer_scale(plan.sh as usize, dh)));
    let luma_fast = luma_fast.flatten();
    let luma = |y: usize, row: &mut [u8]| {
        if let Some((kx, ky)) = luma_fast {
            scale_luma_integer(src, y, kx, ky, row);
            return;
        }
        let ya = plan.y0[y];
        let yb = plan.y0[y + 1].max(ya + 1);
        for (x, out) in row.iter_mut().enumerate().take(dw) {
            let xa = plan.x0[x];
            let xb = plan.x0[x + 1].max(xa + 1);
            let mut acc = 0u64;
            let mut n = 0u64;
            for sy in ya..yb {
                let srow = sy * src.y_stride;
                for sx in xa..xb {
                    acc += u64::from(src.y[srow + sx]);
                    n += 1;
                }
            }
            *out = (acc / n.max(1)) as u8;
        }
    };
    if parallel && dh >= PARALLEL_SCALE_MIN_ROWS {
        dst.y
            .par_chunks_mut(dw)
            .enumerate()
            .for_each(|(y, row)| luma(y, row));
    } else {
        for (y, row) in dst.y.chunks_mut(dw).enumerate() {
            luma(y, row);
        }
    }

    // Chroma: one box per output 4:2:0 cell, in the source chroma grid.
    let (du, dv) = match &mut dst.chroma {
        OwnedChroma::Planar { u, v, .. } => (u, v),
        // `resize_to(..., false)` above guarantees planar.
        _ => unreachable!("scale_yuv420 destination must be planar"),
    };
    let cw = plan.cw;
    let scw = (plan.sw as usize / 2).max(1);
    let sch = (plan.sh as usize).div_ceil(2).max(1);
    let chroma_fast = fast_integer.then(|| integer_scale(scw, cw).zip(integer_scale(sch, plan.ch)));
    let chroma_fast = chroma_fast.flatten();
    let chroma = |cy: usize, du_row: &mut [u8], dv_row: &mut [u8]| {
        if let Some((kx, ky)) = chroma_fast {
            scale_chroma_integer(src, cy, kx, ky, du_row, dv_row);
            return;
        }
        let ya = plan.cy0[cy];
        let yb = plan.cy0[cy + 1].max(ya + 1);
        for (cx, (ou, ov)) in du_row.iter_mut().zip(dv_row).enumerate().take(cw) {
            let xa = plan.cx0[cx];
            let xb = plan.cx0[cx + 1].max(xa + 1);
            let mut au = 0u64;
            let mut av = 0u64;
            let mut n = 0u64;
            for sy in ya..yb {
                for sx in xa..xb {
                    let (u, v) = chroma_sample(&src.chroma, sx, sy);
                    au += u64::from(u);
                    av += u64::from(v);
                    n += 1;
                }
            }
            *ou = (au / n.max(1)) as u8;
            *ov = (av / n.max(1)) as u8;
        }
    };
    if parallel && plan.ch >= PARALLEL_SCALE_MIN_ROWS {
        du.par_chunks_mut(cw)
            .zip(dv.par_chunks_mut(cw))
            .enumerate()
            .for_each(|(cy, (du_row, dv_row))| chroma(cy, du_row, dv_row));
    } else {
        for (cy, (du_row, dv_row)) in du.chunks_mut(cw).zip(dv.chunks_mut(cw)).enumerate() {
            chroma(cy, du_row, dv_row);
        }
    }
}

/// Exact integer reduction factor for a dimension, if the fast 2×/3× box
/// kernels handle it. A `None` keeps the general fractional box path.
fn integer_scale(src: usize, dst: usize) -> Option<usize> {
    if dst == 0 || src % dst != 0 {
        return None;
    }
    match src / dst {
        2 | 3 => Some(src / dst),
        _ => None,
    }
}

/// Integer-box row for a single plane. The fast path is on contiguous rows,
/// so the source is sliced once per row and every chunk has a known width;
/// that removes the per-sample stride arithmetic and bounds-check churn.
#[inline]
fn integer_plane_row(
    plane: &[u8],
    stride: usize,
    sy0: usize,
    kx: usize,
    ky: usize,
    out: &mut [u8],
) {
    let row_len = out.len() * kx;
    let base = sy0 * stride;
    match (kx, ky) {
        (2, 2) => {
            let r0 = &plane[base..base + row_len];
            let r1 = &plane[base + stride..base + stride + row_len];
            for ((out, a), b) in out
                .iter_mut()
                .zip(r0.chunks_exact(2))
                .zip(r1.chunks_exact(2))
            {
                let sum = u32::from(a[0]) + u32::from(a[1]) + u32::from(b[0]) + u32::from(b[1]);
                *out = (sum / 4) as u8;
            }
        }
        (3, 3) => {
            let r0 = &plane[base..base + row_len];
            let r1 = &plane[base + stride..base + stride + row_len];
            let r2 = &plane[base + 2 * stride..base + 2 * stride + row_len];
            for (((out, a), b), c) in out
                .iter_mut()
                .zip(r0.chunks_exact(3))
                .zip(r1.chunks_exact(3))
                .zip(r2.chunks_exact(3))
            {
                let sum = u32::from(a[0])
                    + u32::from(a[1])
                    + u32::from(a[2])
                    + u32::from(b[0])
                    + u32::from(b[1])
                    + u32::from(b[2])
                    + u32::from(c[0])
                    + u32::from(c[1])
                    + u32::from(c[2]);
                *out = (sum / 9) as u8;
            }
        }
        _ => unreachable!("fast plane path only handles 2× and 3×"),
    }
}

/// Integer-box luma row. The sum is over `kx × ky` u8 samples; the maximum is
/// 3×3×255, well inside u16, but u32 keeps the arithmetic boring.
#[inline]
fn scale_luma_integer(src: &Yuv420, y: usize, kx: usize, ky: usize, row: &mut [u8]) {
    integer_plane_row(&src.y, src.y_stride, y * ky, kx, ky, row);
}

/// Integer-box chroma row, planar or semi-planar. Same means as
/// [`chroma_sample`], just without the per-sample match and bounds churn.
fn scale_chroma_integer(
    src: &Yuv420,
    cy: usize,
    kx: usize,
    ky: usize,
    du_row: &mut [u8],
    dv_row: &mut [u8],
) {
    let sy0 = cy * ky;
    match &src.chroma {
        OwnedChroma::Planar { u, v, stride } => {
            integer_plane_row(u, *stride, sy0, kx, ky, du_row);
            integer_plane_row(v, *stride, sy0, kx, ky, dv_row);
        }
        OwnedChroma::Semi { uv, stride } => {
            let row_len = du_row.len() * kx * 2;
            let base = sy0 * *stride;
            match (kx, ky) {
                (2, 2) => {
                    let r0 = &uv[base..base + row_len];
                    let r1 = &uv[base + stride..base + stride + row_len];
                    for (((ou, ov), a), b) in du_row
                        .iter_mut()
                        .zip(dv_row)
                        .zip(r0.chunks_exact(4))
                        .zip(r1.chunks_exact(4))
                    {
                        let su =
                            u32::from(a[0]) + u32::from(a[2]) + u32::from(b[0]) + u32::from(b[2]);
                        let sv =
                            u32::from(a[1]) + u32::from(a[3]) + u32::from(b[1]) + u32::from(b[3]);
                        *ou = (su / 4) as u8;
                        *ov = (sv / 4) as u8;
                    }
                }
                (3, 3) => {
                    let r0 = &uv[base..base + row_len];
                    let r1 = &uv[base + stride..base + stride + row_len];
                    let r2 = &uv[base + 2 * stride..base + 2 * stride + row_len];
                    for ((((ou, ov), a), b), c) in du_row
                        .iter_mut()
                        .zip(dv_row)
                        .zip(r0.chunks_exact(6))
                        .zip(r1.chunks_exact(6))
                        .zip(r2.chunks_exact(6))
                    {
                        let su = u32::from(a[0])
                            + u32::from(a[2])
                            + u32::from(a[4])
                            + u32::from(b[0])
                            + u32::from(b[2])
                            + u32::from(b[4])
                            + u32::from(c[0])
                            + u32::from(c[2])
                            + u32::from(c[4]);
                        let sv = u32::from(a[1])
                            + u32::from(a[3])
                            + u32::from(a[5])
                            + u32::from(b[1])
                            + u32::from(b[3])
                            + u32::from(b[5])
                            + u32::from(c[1])
                            + u32::from(c[3])
                            + u32::from(c[5]);
                        *ou = (su / 9) as u8;
                        *ov = (sv / 9) as u8;
                    }
                }
                _ => unreachable!("fast chroma path only handles 2× and 3×"),
            }
        }
    }
}

fn chroma_sample(chroma: &OwnedChroma, x: usize, y: usize) -> (u8, u8) {
    match chroma {
        OwnedChroma::Planar { u, v, stride } => (u[y * stride + x], v[y * stride + x]),
        OwnedChroma::Semi { uv, stride } => {
            let o = y * stride + x * 2;
            (uv[o], uv[o + 1])
        }
    }
}

/// Row threshold below which rayon's scheduling costs more than the work;
/// the banded conversions call the same row bodies either way, so the
/// parallel and serial branches are byte-identical.
const PARALLEL_BAND_MIN_ROWS: usize = 32;

/// Stripe height for the banded row-parallel branches. A stripe keeps the
/// task count proportional to the dirty area instead of the frame height,
/// while still giving each worker several rows of contiguous work.
const PARALLEL_BAND_STRIPE_ROWS: usize = 16;

#[inline]
fn band_contains(rows: &[(u32, u32)], row: usize) -> bool {
    rows.iter()
        .any(|&(y0, y1)| row >= y0 as usize && row < y1 as usize)
}

#[inline]
fn chroma_band_contains(rows: &[(u32, u32)], cy: usize, c_h: usize) -> bool {
    rows.iter().any(|&(y0, y1)| {
        let cy0 = (y0 as usize / 2).min(c_h);
        let cy1 = ((y1 as usize).saturating_add(1) / 2).min(c_h);
        cy >= cy0 && cy < cy1
    })
}

/// YUV 4:2:0 → RGBA for **only the rows in `rows`** (half-open `(y0, y1)`,
/// clamped to the frame) — the band-restricted twin of [`yuv420_to_rgba`].
/// The same per-row kernels, so every converted row is byte-identical to
/// the full-frame entry point's; no other row of `out` is touched.
/// `out` must be `width * height * 4` bytes.
///
/// Row-parallel once the dirty set reaches [`PARALLEL_BAND_MIN_ROWS`];
/// workers own disjoint output rows and run the same scalar/NEON row body,
/// so parallelism cannot move a byte.
pub fn yuv420_to_rgba_rows(src: &Yuv420, out: &mut [u8], rows: &[(u32, u32)]) {
    let (width, height) = (src.width as usize, src.height as usize);
    debug_assert!(out.len() >= width * height * 4);
    if width == 0 || height == 0 {
        return;
    }
    for &(y0, y1) in rows {
        debug_assert!(
            y0 <= y1 && y1 as usize <= height,
            "band {y0}..{y1} outside {height}"
        );
    }
    let row_bytes = width * 4;
    let chroma = src.chroma_view();
    let vec = cfg!(target_arch = "aarch64");
    let dirty_rows: usize = rows.iter().map(|&(y0, y1)| (y1 - y0) as usize).sum();
    if dirty_rows >= PARALLEL_BAND_MIN_ROWS {
        let stripe_bytes = row_bytes * PARALLEL_BAND_STRIPE_ROWS;
        out[..width * height * 4]
            .par_chunks_mut(stripe_bytes)
            .enumerate()
            .for_each(|(stripe, out_chunk)| {
                let base = stripe * PARALLEL_BAND_STRIPE_ROWS;
                for local in 0..out_chunk.len() / row_bytes {
                    let row = base + local;
                    if band_contains(rows, row) {
                        let from = local * row_bytes;
                        decode_row(
                            &src.y,
                            &chroma,
                            row,
                            src.y_stride,
                            width,
                            &mut out_chunk[from..from + row_bytes],
                            vec,
                        );
                    }
                }
            });
    } else {
        for &(y0, y1) in rows {
            for row in y0 as usize..y1 as usize {
                let o = row * row_bytes;
                decode_row(
                    &src.y,
                    &chroma,
                    row,
                    src.y_stride,
                    width,
                    &mut out[o..o + row_bytes],
                    vec,
                );
            }
        }
    }
}

/// RGBA → YUV 4:2:0 for **only the rows in `rows`** — the band-restricted
/// twin of [`rgba_to_yuv`]. Luma rows in the band are written (display
/// columns only — stride padding keeps the decoder's bytes); the chroma
/// rows the band's rows participate in are recomputed from the RGBA rows
/// above and below, exactly the full writer's math for those rows, so the
/// 4:2:0 cells straddling the band edges average real neighbours. Adjacent
/// bands may re-touch a shared edge row — the same bytes land twice, which
/// is idempotent. `rgba` is a dense `width * height * 4` buffer; `dst`'s
/// planes must already be sized ([`Yuv420::resize_to`]).
///
/// Row-parallel once the dirty set reaches [`PARALLEL_BAND_MIN_ROWS`]. Luma
/// rows and chroma rows are disjoint output rows; each chroma row is
/// written once even when adjacent bands share it, which is byte-identical
/// to the serial branch's idempotent double write.
pub fn rgba_to_yuv_rows(rgba: &[u8], dst: &mut Yuv420, rows: &[(u32, u32)]) {
    let (width, height) = (dst.width as usize, dst.height as usize);
    debug_assert!(rgba.len() >= width * height * 4);
    if width == 0 || height == 0 {
        return;
    }
    let y_stride = dst.y_stride;
    for &(y0, y1) in rows {
        debug_assert!(
            y0 <= y1 && y1 as usize <= height,
            "band {y0}..{y1} outside {height}"
        );
    }
    let vec = cfg!(target_arch = "aarch64");
    let dirty_rows: usize = rows.iter().map(|&(y0, y1)| (y1 - y0) as usize).sum();
    let (c_w, c_h) = (width / 2, height / 2);

    if dirty_rows >= PARALLEL_BAND_MIN_ROWS {
        let stripe_bytes = y_stride * PARALLEL_BAND_STRIPE_ROWS;
        dst.y[..y_stride * height]
            .par_chunks_mut(stripe_bytes)
            .enumerate()
            .for_each(|(stripe, chunk)| {
                let base = stripe * PARALLEL_BAND_STRIPE_ROWS;
                for local in 0..chunk.len() / y_stride {
                    let row = base + local;
                    if band_contains(rows, row) {
                        let from = local * y_stride;
                        luma_row(rgba, width, row, &mut chunk[from..from + width], vec);
                    }
                }
            });
        if c_w == 0 || c_h == 0 {
            return;
        }
        let chroma_stripe = PARALLEL_BAND_STRIPE_ROWS;
        match &mut dst.chroma {
            OwnedChroma::Semi { uv, stride } => {
                let stripe_bytes = *stride * chroma_stripe;
                uv[..*stride * c_h]
                    .par_chunks_mut(stripe_bytes)
                    .enumerate()
                    .for_each(|(stripe, chunk)| {
                        let base = stripe * chroma_stripe;
                        for local in 0..chunk.len() / *stride {
                            let cy = base + local;
                            if chroma_band_contains(rows, cy, c_h) {
                                let from = local * *stride;
                                chroma_semi_row(
                                    rgba,
                                    width,
                                    cy,
                                    &mut chunk[from..from + c_w * 2],
                                    vec,
                                );
                            }
                        }
                    });
            }
            OwnedChroma::Planar { u, v, stride } => {
                let stripe_bytes = *stride * chroma_stripe;
                u[..*stride * c_h]
                    .par_chunks_mut(stripe_bytes)
                    .zip(v[..*stride * c_h].par_chunks_mut(stripe_bytes))
                    .enumerate()
                    .for_each(|(stripe, (u_chunk, v_chunk))| {
                        let base = stripe * chroma_stripe;
                        for local in 0..u_chunk.len() / *stride {
                            let cy = base + local;
                            if chroma_band_contains(rows, cy, c_h) {
                                let from = local * *stride;
                                chroma_planar_row(
                                    rgba,
                                    width,
                                    cy,
                                    &mut u_chunk[from..from + c_w],
                                    &mut v_chunk[from..from + c_w],
                                    vec,
                                );
                            }
                        }
                    });
            }
        }
    } else {
        for &(y0, y1) in rows {
            for row in y0 as usize..y1 as usize {
                let o = row * y_stride;
                luma_row(rgba, width, row, &mut dst.y[o..o + width], vec);
            }
            if c_w == 0 || c_h == 0 {
                continue;
            }
            let cy0 = (y0 as usize / 2).min(c_h);
            let cy1 = ((y1 as usize).saturating_add(1) / 2).min(c_h);
            match &mut dst.chroma {
                OwnedChroma::Semi { uv, stride } => {
                    for cy in cy0..cy1 {
                        let o = cy * *stride;
                        chroma_semi_row(rgba, width, cy, &mut uv[o..o + c_w * 2], vec);
                    }
                }
                OwnedChroma::Planar { u, v, stride } => {
                    for cy in cy0..cy1 {
                        let o = cy * *stride;
                        chroma_planar_row(
                            rgba,
                            width,
                            cy,
                            &mut u[o..o + c_w],
                            &mut v[o..o + c_w],
                            vec,
                        );
                    }
                }
            }
        }
    }
}

/// Copy a [`Yuv420`] into an encoder input buffer laid out as
/// `dst_stride × dst_slice` NV12 (`dst_semi`) or I420 — pure row copies, no
/// colour math; the pixels are already in the encoder's input format
/// family. Padding rows and columns take the same neutral fill
/// [`rgba_to_yuv`] uses (luma 0x10, chroma 0x80). A source/destination
/// layout-family mismatch is repacked cell-exactly — a byte shuffle, not a
/// conversion.
pub fn copy_yuv420_into(
    src: &Yuv420,
    dst_width: usize,
    dst_height: usize,
    dst_stride: usize,
    dst_slice: usize,
    dst_semi: bool,
    dst: &mut [u8],
) {
    let y_bytes = dst_stride * dst_slice;
    let c_bytes = dst_stride * (dst_slice / 2);
    debug_assert!(dst.len() >= y_bytes + c_bytes);
    debug_assert_eq!(src.width as usize, dst_width);
    debug_assert_eq!(src.height as usize, dst_height);
    dst[..y_bytes].fill(0x10);
    dst[y_bytes..].fill(0x80);
    if dst_width == 0 || dst_height == 0 {
        return;
    }
    for row in 0..dst_height {
        let s = row * src.y_stride;
        let d = row * dst_stride;
        dst[d..d + dst_width].copy_from_slice(&src.y[s..s + dst_width]);
    }
    let (c_w, c_h) = (dst_width / 2, dst_height.div_ceil(2).min(dst_slice / 2));
    match (&src.chroma, dst_semi) {
        (OwnedChroma::Semi { uv, stride }, true) => {
            for cy in 0..c_h {
                let s = cy * *stride;
                let d = y_bytes + cy * dst_stride;
                dst[d..d + c_w * 2].copy_from_slice(&uv[s..s + c_w * 2]);
            }
        }
        (OwnedChroma::Planar { u, v, stride }, false) => {
            let c_stride = dst_stride / 2;
            let v_off = y_bytes + c_stride * (dst_slice / 2);
            for cy in 0..c_h {
                let s = cy * *stride;
                dst[y_bytes + cy * c_stride..y_bytes + cy * c_stride + c_w]
                    .copy_from_slice(&u[s..s + c_w]);
                dst[v_off + cy * c_stride..v_off + cy * c_stride + c_w]
                    .copy_from_slice(&v[s..s + c_w]);
            }
        }
        (OwnedChroma::Semi { uv, stride }, false) => {
            let c_stride = dst_stride / 2;
            let v_off = y_bytes + c_stride * (dst_slice / 2);
            for cy in 0..c_h {
                let s = cy * *stride;
                for cx in 0..c_w {
                    dst[y_bytes + cy * c_stride + cx] = uv[s + cx * 2];
                    dst[v_off + cy * c_stride + cx] = uv[s + cx * 2 + 1];
                }
            }
        }
        (OwnedChroma::Planar { u, v, stride }, true) => {
            for cy in 0..c_h {
                let s = cy * *stride;
                let d = y_bytes + cy * dst_stride;
                for cx in 0..c_w {
                    dst[d + cx * 2] = u[s + cx];
                    dst[d + cx * 2 + 1] = v[s + cx];
                }
            }
        }
    }
}

// ── NEON row bodies (aarch64 only) ─────────────────────────────────────────
//
// See the module doc for the byte-identity argument. Everything below is
// pure `core::arch::aarch64` intrinsics over 8-pixel (or 8-cell) groups;
// all remainder pixels run through the shared scalar helpers above.

#[cfg(target_arch = "aarch64")]
mod neon {
    use super::*;
    use core::arch::aarch64::*;

    /// Widen 8 u8 lanes to two f32x4 halves (NEON has no f32x8 — every
    /// vector path here processes the group as two 4-lane f32 chunks that
    /// are recombined at the store). aarch64's `vmovl` takes the *narrow*
    /// vector's 64-bit form: u8x8 → u16x8 once, then split before the
    /// second widening (there is no u16x8 → u32x8 — that would be 256-bit).
    #[inline(always)]
    fn widen8(v: uint8x8_t) -> (float32x4_t, float32x4_t) {
        unsafe {
            let w16 = vmovl_u8(v); // lanes 0..7 → u16
            let lo = vmovl_u16(vget_low_u16(w16)); // lanes 0..3
            let hi = vmovl_u16(vget_high_u16(w16)); // lanes 4..7
            (vcvtq_f32_u32(lo), vcvtq_f32_u32(hi))
        }
    }

    /// Clamp to [0, 255], FCVTZU-truncate, saturating-narrow: bit-exact
    /// `x as u8` for every finite f32 (Rust's cast saturates the same way
    /// and truncates toward zero the same way). The clamp mirrors the
    /// decode path's explicit `f32::clamp` and is a no-op for the encode
    /// formulas' provable [16, 242] range — never a behaviour change.
    #[inline(always)]
    fn narrow_pair(lo: float32x4_t, hi: float32x4_t) -> uint8x8_t {
        unsafe {
            let clamp =
                |v: float32x4_t| vminq_f32(vmaxq_f32(v, vdupq_n_f32(0.0)), vdupq_n_f32(255.0));
            let a = vqmovn_u32(vcvtq_u32_f32(clamp(lo)));
            let b = vqmovn_u32(vcvtq_u32_f32(clamp(hi)));
            vqmovn_u16(vcombine_u16(a, b))
        }
    }

    /// `(u, v)` chroma bytes for the 8 luma pixels at `(x, row)` as two
    /// u8x8 vectors with each cell's sample doubled (lanes `2i, 2i+1` = cell
    /// `x/2 + i`). `None` exactly when the scalar `.get()` would fall back
    /// to 128 for any pixel of the group — then the caller runs the scalar
    /// group, preserving `.unwrap_or(128)` to the byte.
    #[inline(always)]
    fn chroma_group(chroma: &Chroma, x: usize, row: usize) -> Option<(uint8x8_t, uint8x8_t)> {
        let cx = x / 2; // x advances in groups of 8 → cx is a multiple of 4
        let cy = row / 2;
        unsafe {
            match chroma {
                Chroma::Planar { u, v, stride } => {
                    let base = cy * stride + cx;
                    let us = u.get(base..base + 4)?;
                    let vs = v.get(base..base + 4)?;
                    let ub = [us[0], us[0], us[1], us[1], us[2], us[2], us[3], us[3]];
                    let vb = [vs[0], vs[0], vs[1], vs[1], vs[2], vs[2], vs[3], vs[3]];
                    Some((vld1_u8(ub.as_ptr()), vld1_u8(vb.as_ptr())))
                }
                Chroma::Semi { uv, stride } => {
                    let o = cy * stride + cx * 2;
                    let b = uv.get(o..o + 8)?;
                    let ub = [b[0], b[0], b[2], b[2], b[4], b[4], b[6], b[6]];
                    let vb = [b[1], b[1], b[3], b[3], b[5], b[5], b[7], b[7]];
                    Some((vld1_u8(ub.as_ptr()), vld1_u8(vb.as_ptr())))
                }
            }
        }
    }

    /// The decode formulas over one f32x4 — operation-for-operation the
    /// scalar expression (module doc).
    #[inline(always)]
    fn decode_vec(
        y: float32x4_t,
        u: float32x4_t,
        v: float32x4_t,
    ) -> (float32x4_t, float32x4_t, float32x4_t) {
        unsafe {
            let yv = vmulq_f32(vdupq_n_f32(Y_MUL), vsubq_f32(y, vdupq_n_f32(16.0)));
            let um = vsubq_f32(u, vdupq_n_f32(128.0));
            let vm = vsubq_f32(v, vdupq_n_f32(128.0));
            let r = vfmaq_f32(yv, vdupq_n_f32(RV_MUL), vm);
            let gu = vfmaq_f32(yv, vdupq_n_f32(GU_MUL), um);
            let g = vfmaq_f32(gu, vdupq_n_f32(GV_MUL), vm);
            let b = vfmaq_f32(yv, vdupq_n_f32(BU_MUL), um);
            (r, g, b)
        }
    }

    /// One 8-pixel decode row: vector groups while every input span (luma
    /// bytes, chroma bytes, output bytes) is in range, then the shared
    /// scalar tail — which also handles out-of-range chroma groups with the
    /// scalar `.unwrap_or(128)` fallback and panics on short luma exactly
    /// as the scalar body would.
    pub(super) fn decode_row(
        y: &[u8],
        chroma: &Chroma,
        row: usize,
        y_stride: usize,
        width: usize,
        out_row: &mut [u8],
    ) {
        let y_row = row * y_stride;
        let mut x = 0;
        while x + 8 <= width {
            let Some(y8s) = y.get(y_row + x..y_row + x + 8) else {
                break;
            };
            let Some((ug, vg)) = chroma_group(chroma, x, row) else {
                break;
            };
            let Some(out) = out_row.get_mut(x * 4..x * 4 + 32) else {
                break;
            };
            unsafe {
                let y8 = vld1_u8(y8s.as_ptr());
                let (yl, yh) = widen8(y8);
                let (ul, uh) = widen8(ug);
                let (vl, vh) = widen8(vg);
                let (rl, gl, bl) = decode_vec(yl, ul, vl);
                let (rh, gh, bh) = decode_vec(yh, uh, vh);
                vst4_u8(
                    out.as_mut_ptr(),
                    uint8x8x4_t(
                        narrow_pair(rl, rh),
                        narrow_pair(gl, gh),
                        narrow_pair(bl, bh),
                        vdup_n_u8(255),
                    ),
                );
            }
            x += 8;
        }
        // Scalar tail through the shared helpers (same rows the scalar
        // body would run for x..width — `decode_px` + `chroma.sample`, so
        // the `.unwrap_or(128)` fallback and panic behaviour are exact).
        for i in x..width {
            let (u_raw, v_raw) = chroma.sample(i, row);
            out_row[i * 4..i * 4 + 4].copy_from_slice(&decode_px(y[y_row + i], u_raw, v_raw));
        }
    }

    /// The encode luma formulas over one f32x4 — scalar order preserved.
    #[inline(always)]
    fn luma_vec(r: float32x4_t, g: float32x4_t, b: float32x4_t) -> float32x4_t {
        unsafe {
            let gt = vmulq_f32(vdupq_n_f32(0.50390625), g);
            let mid = vfmaq_f32(gt, vdupq_n_f32(0.2578125), r);
            vaddq_f32(
                vfmaq_f32(mid, vdupq_n_f32(0.09765625), b),
                vdupq_n_f32(16.0),
            )
        }
    }

    /// One luma row: vector groups of 8 pixels (vld4 deinterleaves RGBA),
    /// scalar tail; the vector loop's `x + 8 <= dst_row.len()` keeps a
    /// stride-smaller-than-width caller on the scalar path where it panics
    /// exactly like the scalar body instead of writing past the row.
    pub(super) fn luma_row(rgba: &[u8], width: usize, y: usize, dst_row: &mut [u8]) {
        let rgba_row = y * width * 4;
        let mut x = 0;
        while x + 8 <= width && x + 8 <= dst_row.len() {
            let Some(seg) = rgba.get(rgba_row + x * 4..rgba_row + (x + 8) * 4) else {
                break;
            };
            unsafe {
                let px = vld4_u8(seg.as_ptr());
                let (rl, rh) = widen8(px.0);
                let (gl, gh) = widen8(px.1);
                let (bl, bh) = widen8(px.2);
                vst1_u8(
                    dst_row.as_mut_ptr().add(x),
                    narrow_pair(luma_vec(rl, gl, bl), luma_vec(rh, gh, bh)),
                );
            }
            x += 8;
        }
        for x in x..width {
            dst_row[x] = luma_px(rgba, rgba_row + x * 4);
        }
    }

    /// Per-channel cell averages for 4 chroma cells (8 px on each of the
    /// two rgba rows): widen row sums, adjacent-pair sum (the 2×2 block's
    /// two columns), `/4` via truncating shift — the same integer as scalar
    /// `sr / 4` — then exact f32 conversion.
    #[inline(always)]
    #[allow(clippy::too_many_arguments)]
    fn chroma_avg4(
        r0: uint8x8_t,
        g0: uint8x8_t,
        b0: uint8x8_t,
        r1: uint8x8_t,
        g1: uint8x8_t,
        b1: uint8x8_t,
    ) -> (float32x4_t, float32x4_t, float32x4_t) {
        unsafe {
            let cell_avg = |a: uint8x8_t, b: uint8x8_t| {
                let t = vaddq_u16(vmovl_u8(a), vmovl_u8(b)); // row0 + row1, per lane
                let uz = vuzpq_u16(t, t); // [t0,t2,t4,t6, …] / [t1,t3,t5,t7, …]
                let cells = vget_low_u16(vshrq_n_u16(vaddq_u16(uz.0, uz.1), 2));
                // cells: u16x4, each = one 2×2 block sum / 4 (≤ 255, exact).
                vcvtq_f32_u32(vmovl_u16(cells))
            };
            (cell_avg(r0, r1), cell_avg(g0, g1), cell_avg(b0, b1))
        }
    }

    /// The encode chroma formulas over one f32x4 — scalar order preserved.
    #[inline(always)]
    fn chroma_uv_vec(r: float32x4_t, g: float32x4_t, b: float32x4_t) -> (float32x4_t, float32x4_t) {
        unsafe {
            let gu = vmulq_f32(vdupq_n_f32(-0.2890625), g);
            let u = vaddq_f32(
                vfmaq_f32(
                    vfmaq_f32(gu, vdupq_n_f32(-0.1484375), r),
                    vdupq_n_f32(0.4375),
                    b,
                ),
                vdupq_n_f32(128.0),
            );
            let gv = vmulq_f32(vdupq_n_f32(-0.3671875), g);
            let v = vaddq_f32(
                vfmaq_f32(
                    vfmaq_f32(gv, vdupq_n_f32(0.4375), r),
                    vdupq_n_f32(-0.0703125),
                    b,
                ),
                vdupq_n_f32(128.0),
            );
            (u, v)
        }
    }

    /// `(u, v)` for 8 chroma cells at column `cx` of row pair `py` —
    /// `None` when either rgba row segment is out of bounds (caller falls
    /// back to the scalar `chroma_of_block` group, which panics like the
    /// scalar body on a short buffer).
    #[inline(always)]
    fn chroma_cells8(
        rgba: &[u8],
        width: usize,
        cx: usize,
        py: usize,
    ) -> Option<(uint8x8_t, uint8x8_t)> {
        let px = cx * 2;
        let b0 = (py * width + px) * 4;
        let b1 = ((py + 1) * width + px) * 4;
        let s0 = rgba.get(b0..b0 + 64)?; // 16 px × 4 B — cells cx..cx+8
        let s1 = rgba.get(b1..b1 + 64)?;
        unsafe {
            let p0 = vld4q_u8(s0.as_ptr()); // uint8x16x4_t — 16 px, the whole 8-cell group
            let p1 = vld4q_u8(s1.as_ptr());
            // Low half: lanes 0..7 of each load = cells cx..cx+4.
            let (rl, gl, bl) = chroma_avg4(
                vget_low_u8(p0.0),
                vget_low_u8(p0.1),
                vget_low_u8(p0.2),
                vget_low_u8(p1.0),
                vget_low_u8(p1.1),
                vget_low_u8(p1.2),
            );
            // High half: lanes 8..15 = cells cx+4..cx+8.
            let (rh, gh, bh) = chroma_avg4(
                vget_high_u8(p0.0),
                vget_high_u8(p0.1),
                vget_high_u8(p0.2),
                vget_high_u8(p1.0),
                vget_high_u8(p1.1),
                vget_high_u8(p1.2),
            );
            let (ul, vl) = chroma_uv_vec(rl, gl, bl);
            let (uh, vh) = chroma_uv_vec(rh, gh, bh);
            Some((narrow_pair(ul, uh), narrow_pair(vl, vh)))
        }
    }

    /// One NV12 chroma row: vector groups of 8 cells, scalar tail.
    pub(super) fn chroma_semi_row(rgba: &[u8], width: usize, cy: usize, row: &mut [u8]) {
        let c_w = width / 2;
        let py = cy * 2;
        let mut cx = 0;
        while cx + 8 <= c_w && cx * 2 + 16 <= row.len() {
            let Some((u, v)) = chroma_cells8(rgba, width, cx, py) else {
                break;
            };
            unsafe {
                vst2_u8(row.as_mut_ptr().add(cx * 2), uint8x8x2_t(u, v));
            }
            cx += 8;
        }
        for cx in cx..c_w {
            let (u, v) = chroma_of_block(rgba, width, cx * 2, py);
            row[cx * 2] = u;
            row[cx * 2 + 1] = v;
        }
    }

    /// One I420 chroma row: same cells as [`chroma_semi_row`], split stores.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn chroma_planar_row(
        rgba: &[u8],
        width: usize,
        cy: usize,
        u_row: &mut [u8],
        v_row: &mut [u8],
    ) {
        let c_w = width / 2;
        let py = cy * 2;
        let mut cx = 0;
        while cx + 8 <= c_w && cx + 8 <= u_row.len() && cx + 8 <= v_row.len() {
            let Some((u, v)) = chroma_cells8(rgba, width, cx, py) else {
                break;
            };
            unsafe {
                vst1_u8(u_row.as_mut_ptr().add(cx), u);
                vst1_u8(v_row.as_mut_ptr().add(cx), v);
            }
            cx += 8;
        }
        for cx in cx..c_w {
            let (u, v) = chroma_of_block(rgba, width, cx * 2, py);
            u_row[cx] = u;
            v_row[cx] = v;
        }
    }
}

// ── deterministic buffers shared by tests and the selftest ────────────────

/// Deterministic xorshift so parity runs are reproducible without a
/// `rand` dependency.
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
    fn bytes(&mut self, len: usize) -> Vec<u8> {
        (0..len).map(|_| (self.next() & 0xff) as u8).collect()
    }
}

/// Sizes chosen for what breaks row math: 1 px (single row), odd
/// widths/heights (chroma cell on the edge), a prime-ish size (no
/// factor structure), a realistic frame, and strides padded past width.
/// `SIZES` drives the host oracles; the selftest iterates the same list
/// plus two real frame sizes.
const SIZES: &[(usize, usize, usize, usize)] = &[
    // (w, h, y stride pad, slice pad) — pad is *added* to w/h.
    (1, 1, 0, 0),
    (2, 2, 0, 0),
    (3, 3, 0, 0),
    (17, 15, 0, 0),
    (17, 15, 7, 3), // stride > width, slice > height
    (65, 33, 3, 5),
    (640, 360, 0, 0),
    (640, 360, 48, 16),
];

/// Extra sizes only the on-device selftest runs (real frames — enough to
/// prove the vector path at production dimensions without slowing the
/// host suite).
const SELFTEST_EXTRA: &[(usize, usize, usize, usize)] =
    &[(1920, 1080, 0, 0), (3840, 2160, 128, 64)];

/// First byte where `a` and `b` differ, with both values.
fn first_diff(a: &[u8], b: &[u8]) -> Option<(usize, u8, u8)> {
    a.iter()
        .zip(b)
        .position(|(x, y)| x != y)
        .map(|i| (i, a[i], b[i]))
}

/// **Diagnostic only — not a deliverable.**
///
/// On-target byte-parity proof for the NEON dispatch: runs the public
/// entry points (vector on aarch64) against `*_scalar` over [`SIZES`] plus
/// [`SELFTEST_EXTRA`] — planar and semi chroma for decode, NV12 and I420
/// for encode — plus deliberately truncated chroma slices (the
/// `.unwrap_or(128)` fallback the vector path must reproduce byte-for-
/// byte) and the zero-dimension contracts. Reports the first differing
/// byte per case; the last line is `PASS` only if every case is
/// identical. On non-aarch64 targets both sides are the scalar path and
/// the report says so (the real oracles there are the host tests).
///
/// Trigger: `am broadcast -a com.example.beadline.action.HW_CONV_SELFTEST
/// -f 0x20` → `filesDir/conv_selftest.log` (see `HwSurveyReceiver.kt`).
pub fn conv_parity_selftest() -> String {
    let mode = if cfg!(target_arch = "aarch64") {
        "neon-vs-scalar"
    } else {
        "scalar-vs-scalar (target not aarch64 — NEON dispatch not compiled)"
    };
    let mut report = format!("conv parity selftest — {mode}\n");
    let mut rng = Rng(0xfeed_5678_1234_9abc);
    let mut cases = 0usize;
    let mut mismatches = 0usize;

    let check = |report: &mut String,
                 cases: &mut usize,
                 mismatches: &mut usize,
                 name: &str,
                 a: &[u8],
                 b: &[u8]| {
        *cases += 1;
        if a != b {
            *mismatches += 1;
            let at = first_diff(a, b)
                .map(|(i, x, y)| format!("first diff @{i}: public=0x{x:02x} scalar=0x{y:02x}"))
                .unwrap_or_else(|| "lengths differ".into());
            report.push_str(&format!("MISMATCH {name} — {at}\n"));
        }
    };

    for &(w, h, s_pad, sl_pad) in SIZES.iter().chain(SELFTEST_EXTRA) {
        let stride = w + s_pad;
        let slice = h + sl_pad;
        // decode buffers — same shape as the host oracle test.
        let y = rng.bytes(stride * slice.max(h) + 16);
        let c_stride = stride;
        let c_rows = slice / 2 + 2;
        let chroma_bytes = rng.bytes(c_stride * c_rows + 16);
        let (u, v) = chroma_bytes.split_at(c_stride * c_rows);
        let uv_all = rng.bytes(c_stride * c_rows + 16);
        for (tag, chroma) in [
            (
                "decode planar",
                Chroma::Planar {
                    u,
                    v,
                    stride: c_stride,
                },
            ),
            (
                "decode semi",
                Chroma::Semi {
                    uv: &uv_all,
                    stride: c_stride,
                },
            ),
        ] {
            let mut pub_out = vec![0u8; w * h * 4];
            let mut scalar_out = vec![0u8; w * h * 4];
            yuv420_to_rgba(&y, &chroma, stride, w, h, &mut pub_out);
            yuv420_to_rgba_scalar(&y, &chroma, stride, w, h, &mut scalar_out);
            check(
                &mut report,
                &mut cases,
                &mut mismatches,
                &format!("{tag} {w}x{h} stride {stride} pad {s_pad}/{sl_pad}"),
                &pub_out,
                &scalar_out,
            );
        }
        // encode buffers.
        let rgba = rng.bytes(w * h * 4 + 8);
        let dst_len = stride * slice * 3 / 2;
        for semi in [true, false] {
            let mut pub_out = vec![0u8; dst_len];
            let mut scalar_out = vec![0u8; dst_len];
            rgba_to_yuv(&rgba, w, h, stride, slice, semi, &mut pub_out);
            rgba_to_yuv_scalar(&rgba, w, h, stride, slice, semi, &mut scalar_out);
            check(
                &mut report,
                &mut cases,
                &mut mismatches,
                &format!("encode semi={semi} {w}x{h} stride {stride} slice {slice}"),
                &pub_out,
                &scalar_out,
            );
        }
    }

    // Truncated chroma: every `.get()` misses → scalar `.unwrap_or(128)`
    // everywhere. The vector group check must fail the same way (it can
    // never read out of bounds or invent a sample).
    let (w, h) = (17usize, 15usize);
    let y = rng.bytes(w * h + 16);
    let tiny = [0u8; 3];
    for chroma in [
        Chroma::Planar {
            u: &tiny,
            v: &tiny,
            stride: 9999,
        },
        Chroma::Semi {
            uv: &tiny,
            stride: 9999,
        },
    ] {
        let mut pub_out = vec![0u8; w * h * 4];
        let mut scalar_out = vec![0u8; w * h * 4];
        yuv420_to_rgba(&y, &chroma, w, w, h, &mut pub_out);
        yuv420_to_rgba_scalar(&y, &chroma, w, w, h, &mut scalar_out);
        let tag = match chroma {
            Chroma::Planar { .. } => "decode short planar chroma",
            Chroma::Semi { .. } => "decode short semi chroma",
        };
        check(
            &mut report,
            &mut cases,
            &mut mismatches,
            &format!("{tag} {w}x{h}"),
            &pub_out,
            &scalar_out,
        );
    }

    // Zero-dimension contracts: fill happens, pixels don't, both paths.
    {
        let rgba = [7u8; 16];
        let mut pub_out = vec![0xAAu8; 48];
        let mut scalar_out = vec![0xAAu8; 48];
        rgba_to_yuv(&rgba, 0, 4, 8, 4, true, &mut pub_out);
        rgba_to_yuv_scalar(&rgba, 0, 4, 8, 4, true, &mut scalar_out);
        check(
            &mut report,
            &mut cases,
            &mut mismatches,
            "encode zero width fill",
            &pub_out,
            &scalar_out,
        );
        let y = [0x40u8; 64];
        let uv = [0x80u8; 32];
        let chroma = Chroma::Semi { uv: &uv, stride: 8 };
        let mut pub_out = vec![0xAAu8; 64];
        let mut scalar_out = vec![0xAAu8; 64];
        yuv420_to_rgba(&y, &chroma, 8, 0, 4, &mut pub_out);
        yuv420_to_rgba_scalar(&y, &chroma, 8, 0, 4, &mut scalar_out);
        check(
            &mut report,
            &mut cases,
            &mut mismatches,
            "decode zero width untouched",
            &pub_out,
            &scalar_out,
        );
    }

    if mismatches == 0 {
        report.push_str(&format!("PASS: {cases}/{cases} cases byte-identical\n"));
    } else {
        report.push_str(&format!("FAIL: {mismatches}/{cases} cases mismatched\n"));
    }
    report
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::composite;

    // ── YUV box downscale ─────────────────────────────────────────────────

    fn make_yuv(
        w: u32,
        h: u32,
        luma: impl Fn(u32, u32) -> u8,
        chroma: impl Fn(u32, u32) -> (u8, u8),
        semi: bool,
    ) -> Yuv420 {
        let mut yuv = Yuv420::default();
        yuv.resize_to(w, h, w as usize, semi);
        for y in 0..h {
            for x in 0..w {
                yuv.y[y as usize * yuv.y_stride + x as usize] = luma(x, y);
            }
        }
        let (cw, ch) = (w as usize / 2, (h as usize).div_ceil(2));
        match &mut yuv.chroma {
            OwnedChroma::Planar { u, v, stride } => {
                for y in 0..ch {
                    for x in 0..cw {
                        let (su, sv) = chroma(x as u32, y as u32);
                        u[y * *stride + x] = su;
                        v[y * *stride + x] = sv;
                    }
                }
            }
            OwnedChroma::Semi { uv, stride } => {
                for y in 0..ch {
                    for x in 0..cw {
                        let (su, sv) = chroma(x as u32, y as u32);
                        let o = y * *stride + x * 2;
                        uv[o] = su;
                        uv[o + 1] = sv;
                    }
                }
            }
        }
        yuv
    }

    /// Copy a compact test frame to a wider stride without changing pixels.
    fn pad_yuv(src: &Yuv420, pad: usize) -> Yuv420 {
        let semi = matches!(src.chroma, OwnedChroma::Semi { .. });
        let mut out = Yuv420::default();
        out.resize_to(src.width, src.height, src.y_stride + pad, semi);
        let w = src.width as usize;
        for y in 0..src.height as usize {
            let s = &src.y[y * src.y_stride..y * src.y_stride + w];
            let d = &mut out.y[y * out.y_stride..y * out.y_stride + w];
            d.copy_from_slice(s);
        }
        let (cw, ch) = (src.width as usize / 2, (src.height as usize).div_ceil(2));
        match (&src.chroma, &mut out.chroma) {
            (
                OwnedChroma::Planar {
                    u: su,
                    v: sv,
                    stride: ss,
                },
                OwnedChroma::Planar {
                    u: du,
                    v: dv,
                    stride: ds,
                },
            ) => {
                for y in 0..ch {
                    du[y * *ds..y * *ds + cw].copy_from_slice(&su[y * *ss..y * *ss + cw]);
                    dv[y * *ds..y * *ds + cw].copy_from_slice(&sv[y * *ss..y * *ss + cw]);
                }
            }
            (
                OwnedChroma::Semi { uv: su, stride: ss },
                OwnedChroma::Semi { uv: du, stride: ds },
            ) => {
                for y in 0..ch {
                    du[y * *ds..y * *ds + cw * 2].copy_from_slice(&su[y * *ss..y * *ss + cw * 2]);
                }
            }
            _ => panic!("same chroma layout"),
        }
        out
    }

    #[test]
    fn scale_yuv420_averages_boxes_in_both_chroma_layouts() {
        for semi in [false, true] {
            let src = make_yuv(
                4,
                4,
                |x, _| if x < 2 { 10 } else { 200 },
                |x, _| if x == 0 { (20, 30) } else { (220, 230) },
                semi,
            );
            let plan = YuvScalePlan::new(4, 4, 2, 2);
            let mut dst = Yuv420::default();
            scale_yuv420(&src, &plan, &mut dst);
            assert_eq!((dst.width, dst.height), (2, 2));
            assert_eq!(&dst.y[0..2], &[10, 200], "left/right luma box");
            assert_eq!(&dst.y[2..4], &[10, 200], "second luma row");
            let (u, v) = match &dst.chroma {
                OwnedChroma::Planar { u, v, .. } => (&u[..], &v[..]),
                _ => panic!("destination must be planar"),
            };
            // 2x2 luma is a single 4:2:0 cell; its box covers all four
            // source chroma samples.
            assert_eq!(u.len(), 1);
            assert_eq!(v.len(), 1);
            assert_eq!(u[0], 120, "U box mean");
            assert_eq!(v[0], 130, "V box mean");
        }
    }

    #[test]
    fn scale_yuv420_one_to_one_is_a_plane_copy() {
        let src = make_yuv(
            4,
            2,
            |x, y| (x * 10 + y) as u8,
            |x, y| (x as u8, y as u8),
            false,
        );
        let plan = YuvScalePlan::new(4, 2, 4, 2);
        let mut dst = Yuv420::default();
        scale_yuv420(&src, &plan, &mut dst);
        assert_eq!(&dst.y[..4], &src.y[..4]);
        assert_eq!(&dst.y[4..8], &src.y[4..8]);
    }

    #[test]
    fn scale_yuv420_integer_fast_path_matches_general_box() {
        for semi in [false, true] {
            for (sw, sh, dw, dh) in [(12, 6, 4, 2), (8, 4, 4, 2), (12, 9, 4, 3)] {
                let src = make_yuv(
                    sw,
                    sh,
                    |x, y| ((x * 7 + y * 3) % 256) as u8,
                    |x, y| (((x * 5 + y) % 256) as u8, ((x + y * 11) % 256) as u8),
                    semi,
                );
                let plan = YuvScalePlan::new(sw, sh, dw, dh);
                let mut fast = Yuv420::default();
                let mut general = Yuv420::default();
                scale_yuv420(&src, &plan, &mut fast);
                scale_yuv420_serial(&src, &plan, &mut general);
                assert_eq!(fast.y, general.y, "luma {sw}x{sh}->{dw}x{dh}");
                match (&fast.chroma, &general.chroma) {
                    (
                        OwnedChroma::Planar { u: fu, v: fv, .. },
                        OwnedChroma::Planar { u: gu, v: gv, .. },
                    ) => {
                        assert_eq!(fu, gu, "U");
                        assert_eq!(fv, gv, "V");
                    }
                    _ => panic!("both destinations must be planar"),
                }
            }
        }
    }

    #[test]
    fn scale_yuv420_integer_fast_path_ignores_source_stride_padding() {
        for semi in [false, true] {
            let src = make_yuv(
                12,
                9,
                |x, y| ((x * 7 + y * 3) % 256) as u8,
                |x, y| (((x * 5 + y) % 256) as u8, ((x + y * 11) % 256) as u8),
                semi,
            );
            let padded = pad_yuv(&src, 16);
            let plan = YuvScalePlan::new(12, 9, 4, 3);
            let mut fast = Yuv420::default();
            let mut general = Yuv420::default();
            scale_yuv420(&padded, &plan, &mut fast);
            scale_yuv420_serial(&src, &plan, &mut general);
            assert_eq!(fast.y, general.y, "luma with stride padding");
            match (&fast.chroma, &general.chroma) {
                (
                    OwnedChroma::Planar { u: fu, v: fv, .. },
                    OwnedChroma::Planar { u: gu, v: gv, .. },
                ) => {
                    assert_eq!(fu, gu, "U with stride padding");
                    assert_eq!(fv, gv, "V with stride padding");
                }
                _ => panic!("both destinations must be planar"),
            }
        }
    }

    #[test]
    fn scale_yuv420_parallel_matches_serial_on_fractional_boxes() {
        for semi in [false, true] {
            let src = make_yuv(
                320,
                180,
                |x, y| ((x * 7 + y * 3) % 256) as u8,
                |x, y| (((x * 5 + y) % 256) as u8, ((x + y * 11) % 256) as u8),
                semi,
            );
            let plan = YuvScalePlan::new(320, 180, 180, 101);
            let mut par = Yuv420::default();
            let mut ser = Yuv420::default();
            scale_yuv420(&src, &plan, &mut par);
            scale_yuv420_serial(&src, &plan, &mut ser);
            assert_eq!(par.y, ser.y, "luma");
            match (&par.chroma, &ser.chroma) {
                (
                    OwnedChroma::Planar { u: pu, v: pv, .. },
                    OwnedChroma::Planar { u: su, v: sv, .. },
                ) => {
                    assert_eq!(pu, su, "U");
                    assert_eq!(pv, sv, "V");
                }
                _ => panic!("both destinations must be planar"),
            }
        }
    }

    // ── serial oracles ────────────────────────────────────────────────────
    //
    // Verbatim copies of the pre-parallelization loops (the code that
    // shipped and measured PSNR 39.5 dB against the software path). The
    // parity tests assert the parallel output is *byte-identical* to these
    // — the requirement-1 guarantee that no speedup moved a pixel.

    fn yuv420_to_rgba_serial(
        y: &[u8],
        chroma: &Chroma,
        y_stride: usize,
        width: usize,
        height: usize,
        out: &mut [u8],
    ) {
        for row in 0..height {
            let y_row = row * y_stride;
            for x in 0..width {
                let y_value = f32::from(y[y_row + x]) - 16.0;
                let (u_raw, v_raw) = chroma.sample(x, row);
                let u_value = f32::from(u_raw) - 128.0;
                let v_value = f32::from(v_raw) - 128.0;
                let y_value = Y_MUL * y_value;
                let r = RV_MUL.mul_add(v_value, y_value);
                let g = GV_MUL.mul_add(v_value, GU_MUL.mul_add(u_value, y_value));
                let b = BU_MUL.mul_add(u_value, y_value);
                let o = (row * width + x) * 4;
                out[o] = r.clamp(0.0, 255.0) as u8;
                out[o + 1] = g.clamp(0.0, 255.0) as u8;
                out[o + 2] = b.clamp(0.0, 255.0) as u8;
                out[o + 3] = 255;
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn rgba_to_yuv_serial(
        rgba: &[u8],
        width: usize,
        height: usize,
        stride: usize,
        slice: usize,
        semi: bool,
        dst: &mut [u8],
    ) {
        let y_bytes = stride * slice;
        let c_stride = if semi { stride } else { stride / 2 };
        let c_bytes = c_stride * (slice / 2);
        // Same corrected size assert as the parallel fn (see its comment:
        // the original `c_bytes * 2` over-counted NV12).
        debug_assert!(dst.len() >= y_bytes + if semi { c_bytes } else { c_bytes * 2 });
        for b in dst.iter_mut() {
            *b = 0x10;
        }
        let (u_off, v_off) = if semi {
            dst[y_bytes..].fill(0x80);
            (0, 0)
        } else {
            (y_bytes, y_bytes + c_bytes)
        };
        for y in 0..height {
            let y_row = y * stride;
            let x_row = y * width * 4;
            for x in 0..width {
                let o = x_row + x * 4;
                let (r, g, b) = (
                    f32::from(rgba[o]),
                    f32::from(rgba[o + 1]),
                    f32::from(rgba[o + 2]),
                );
                let yv = 0.09765625f32.mul_add(b, 0.2578125f32.mul_add(r, 0.50390625 * g)) + 16.0;
                dst[y_row + x] = yv as u8;
            }
        }
        let c_w = width / 2;
        let c_h = height / 2;
        for cy in 0..c_h {
            for cx in 0..c_w {
                let (u, v) = chroma_of_block(rgba, width, cx * 2, cy * 2);
                if semi {
                    let o = y_bytes + cy * stride + cx * 2;
                    dst[o] = u;
                    dst[o + 1] = v;
                } else {
                    dst[u_off + cy * c_stride + cx] = u;
                    dst[v_off + cy * c_stride + cx] = v;
                }
            }
        }
    }

    #[test]
    fn yuv420_to_rgba_parallel_matches_serial_planar_and_semi() {
        let mut rng = Rng(0x5eed_1234_9876_4321);
        for &(w, h, s_pad, sl_pad) in SIZES {
            let stride = w + s_pad;
            let slice = h + sl_pad;
            let y = rng.bytes(stride * slice.max(h) + 16);
            let c_stride = stride;
            let c_rows = slice / 2 + 2;
            let chroma_bytes = rng.bytes(c_stride * c_rows + 16);
            let (u, v) = chroma_bytes.split_at(c_stride * c_rows);
            // uv/2 is the second half — split at half instead for Semi.
            let uv_all = rng.bytes(c_stride * c_rows + 16);

            let out_len = w * h * 4;
            for chroma in [
                Chroma::Planar {
                    u,
                    v,
                    stride: c_stride,
                },
                Chroma::Semi {
                    uv: &uv_all,
                    stride: c_stride,
                },
            ] {
                let mut par = vec![0u8; out_len];
                let mut ser = vec![0u8; out_len];
                yuv420_to_rgba(&y, &chroma, stride, w, h, &mut par);
                yuv420_to_rgba_serial(&y, &chroma, stride, w, h, &mut ser);
                assert_eq!(
                    par, ser,
                    "yuv420 {w}x{h} stride {stride} pad {s_pad}/{sl_pad}"
                );
            }
        }
    }

    #[test]
    fn yuv420_to_rgba_zero_dimensions_write_nothing() {
        let y = vec![0x40u8; 64];
        let chroma = Chroma::Semi {
            uv: &vec![0x80u8; 32],
            stride: 8,
        };
        let mut par = vec![0xAAu8; 64];
        yuv420_to_rgba(&y, &chroma, 8, 0, 4, &mut par);
        assert_eq!(par, vec![0xAAu8; 64], "width 0 must not touch out");
        let mut par = vec![0xAAu8; 64];
        yuv420_to_rgba(&y, &chroma, 8, 4, 0, &mut par);
        assert_eq!(par, vec![0xAAu8; 64], "height 0 must not touch out");
    }

    #[test]
    fn rgba_to_yuv_parallel_matches_serial_nv12_and_i420() {
        let mut rng = Rng(0xdead_beef_c0ffee_01);
        for &(w, h, s_pad, sl_pad) in SIZES {
            let stride = w + s_pad;
            let slice = h + sl_pad;
            let rgba = rng.bytes(w * h * 4 + 8);
            let dst_len = stride * slice * 3 / 2;
            for semi in [true, false] {
                let mut par = vec![0u8; dst_len];
                let mut ser = vec![0u8; dst_len];
                rgba_to_yuv(&rgba, w, h, stride, slice, semi, &mut par);
                rgba_to_yuv_serial(&rgba, w, h, stride, slice, semi, &mut ser);
                assert_eq!(
                    par, ser,
                    "rgba_to_yuv semi={semi} {w}x{h} stride {stride} slice {slice}"
                );
            }
        }
    }

    #[test]
    fn rgba_to_yuv_padding_bytes_stay_at_their_fill_values() {
        // stride > width / slice > height: the padding the serial loop
        // leaves at fill values (luma 0x10, NV12 chroma 0x80) must be
        // untouched by the parallel rows too.
        let (w, h, stride, slice) = (17, 15, 24, 19);
        let rgba: Vec<u8> = (0..w * h * 4).map(|i| (i % 251) as u8).collect();
        let dst_len = stride * slice * 3 / 2;
        let mut dst = vec![0u8; dst_len];
        rgba_to_yuv(&rgba, w, h, stride, slice, true, &mut dst);
        // Luma region: right-edge pad on written rows, all of the bottom pad.
        for y in 0..h {
            for x in w..stride {
                assert_eq!(dst[y * stride + x], 0x10, "luma right pad {x},{y}");
            }
        }
        for y in h..slice {
            for x in 0..stride {
                assert_eq!(dst[y * stride + x], 0x10, "luma bottom pad {x},{y}");
            }
        }
        // NV12 chroma region (region-relative rows): only row < c_h and
        // col < c_w*2 cells are written; every other byte must still be the
        // region's 0x80 fill.
        let y_bytes = stride * slice;
        let (c_w, c_h) = (w / 2, h / 2);
        for i in y_bytes..dst.len() {
            let row = (i - y_bytes) / stride;
            let col = (i - y_bytes) % stride;
            let written = row < c_h && col < c_w * 2;
            if !written {
                assert_eq!(dst[i], 0x80, "chroma pad at region row {row} col {col}");
            }
        }
    }

    #[test]
    fn rgba_to_yuv_zero_width_still_fills_then_writes_nothing() {
        let rgba = [7u8; 16];
        let stride = 0;
        let slice = 4;
        let dst_len = stride * slice * 3 / 2; // 0 — nothing to fill
        let mut par = vec![];
        rgba_to_yuv(&rgba, 0, 4, stride, slice, true, &mut par);
        let mut ser = vec![];
        rgba_to_yuv_serial(&rgba, 0, 4, stride, slice, true, &mut ser);
        assert_eq!(par, ser);
        assert_eq!(dst_len, 0);

        // Non-zero stride with width 0: fill happens, pixel loops don't.
        let stride = 8;
        let dst_len = stride * 4 * 3 / 2;
        let mut par = vec![0xAAu8; dst_len];
        rgba_to_yuv(&rgba, 0, 4, stride, 4, true, &mut par);
        let mut ser = vec![0xAAu8; dst_len];
        rgba_to_yuv_serial(&rgba, 0, 4, stride, 4, true, &mut ser);
        assert_eq!(par, ser);
        assert!(par.iter().all(|&b| b == 0x10 || b == 0x80));
    }

    #[test]
    fn chroma_of_block_is_the_integer_average_then_the_formulas() {
        // All-white and all-black blocks: averages are the extremes, and
        // the formulas must land on their clamped/known values — a smoke
        // check that the shared helper still carries openh264's math.
        let white = [[255u8; 4]; 4].concat();
        let (u, v) = chroma_of_block(&white, 2, 0, 0);
        // 255,255,255 → u ≈ 0.4375*255 -0.1484375*255 -0.2890625*255 +128
        let u_expect =
            0.4375f32.mul_add(255.0, (-0.1484375f32).mul_add(255.0, -0.2890625 * 255.0)) + 128.0;
        assert_eq!(u, u_expect as u8);
        let _ = v;
    }

    #[test]
    fn conv_parity_selftest_passes_on_this_target() {
        // On the host this is scalar-vs-scalar (both dispatch to the same
        // rows — it still exercises both entry points and the buffer
        // matrix); on aarch64 it is the real NEON proof, and the broadcast
        // runner replays it on the phone after every build.
        let report = conv_parity_selftest();
        assert!(
            report.contains("PASS:"),
            "conv parity selftest must pass:\n{report}"
        );
    }

    #[test]
    fn scalar_and_public_entry_points_agree_on_the_matrix() {
        // The host twin of the selftest's core comparison: on non-aarch64
        // this is dispatch identity, on aarch64 test hosts it would be the
        // vector proof. Cheap, deterministic.
        let mut rng = Rng(0xa5a5_5a5a_0f0f_f0f0);
        for &(w, h, s_pad, sl_pad) in SIZES {
            let stride = w + s_pad;
            let slice = h + sl_pad;
            let y = rng.bytes(stride * slice.max(h) + 16);
            let c_rows = slice / 2 + 2;
            let uv = rng.bytes(stride * c_rows + 16);
            let chroma = Chroma::Semi { uv: &uv, stride };
            let mut a = vec![0u8; w * h * 4];
            let mut b = vec![0u8; w * h * 4];
            yuv420_to_rgba(&y, &chroma, stride, w, h, &mut a);
            yuv420_to_rgba_scalar(&y, &chroma, stride, w, h, &mut b);
            assert_eq!(a, b, "decode {w}x{h}");
        }
    }

    // ── band-restricted entry points ──────────────────────────────────────

    /// A `Yuv420` of random bytes at `w × h` with luma stride `stride`.
    fn random_yuv420(rng: &mut Rng, w: usize, h: usize, stride: usize, semi: bool) -> Yuv420 {
        let mut yuv = Yuv420::default();
        yuv.resize_to(w as u32, h as u32, stride, semi);
        let y = rng.bytes(yuv.y.len());
        yuv.y.copy_from_slice(&y);
        match &mut yuv.chroma {
            OwnedChroma::Semi { uv, .. } => {
                let b = rng.bytes(uv.len());
                uv.copy_from_slice(&b);
            }
            OwnedChroma::Planar { u, v, .. } => {
                let b = rng.bytes(u.len() * 2);
                let (uu, vv) = b.split_at(u.len());
                u.copy_from_slice(uu);
                v.copy_from_slice(vv);
            }
        }
        yuv
    }

    /// The band shapes every band test walks: empty, whole frame, top row,
    /// bottom row, an odd-start interior band (chroma-pair edge), and a
    /// single middle row.
    fn band_shapes(h: u32) -> Vec<(u32, u32)> {
        vec![
            (0, 0),
            (0, h),
            (0, 1),
            (h.saturating_sub(1), h),
            (1.min(h), h.saturating_sub(1).max(1.min(h))),
            (h / 2, (h / 2 + 1).min(h)),
        ]
    }

    #[test]
    fn yuv420_to_rgba_rows_matches_full_on_band_rows_only() {
        let mut rng = Rng(0x0bad_1dea_1234_5678);
        for &(w, h, s_pad, _) in SIZES {
            let stride = w + s_pad;
            for semi in [true, false] {
                let src = random_yuv420(&mut rng, w, h, stride, semi);
                let bands = band_shapes(h as u32);
                let mut full = vec![0u8; w * h * 4];
                yuv420_to_rgba(&src.y, &src.chroma_view(), src.y_stride, w, h, &mut full);
                let mut banded = vec![0xAAu8; w * h * 4];
                yuv420_to_rgba_rows(&src, &mut banded, &bands);
                let row_bytes = w * 4;
                for &(y0, y1) in &bands {
                    for row in y0 as usize..y1 as usize {
                        assert_eq!(
                            &banded[row * row_bytes..(row + 1) * row_bytes],
                            &full[row * row_bytes..(row + 1) * row_bytes],
                            "semi={semi} {w}x{h} band {y0}..{y1} row {row}"
                        );
                    }
                }
                // Rows outside every band keep the sentinel.
                if h >= 3 {
                    let mut banded = vec![0xAAu8; w * h * 4];
                    yuv420_to_rgba_rows(&src, &mut banded, &[(1, 2)]);
                    assert!(
                        banded[..row_bytes].iter().all(|&b| b == 0xAA),
                        "row 0 touched"
                    );
                    assert!(
                        banded[2 * row_bytes..].iter().all(|&b| b == 0xAA),
                        "rows ≥ 2 touched"
                    );
                }
            }
        }
    }

    #[test]
    fn rgba_to_yuv_rows_matches_full_on_band_rows_and_leaves_the_rest() {
        let mut rng = Rng(0x600d_c0de_9876_5432);
        for &(w, h, s_pad, sl_pad) in SIZES {
            let stride = w + s_pad;
            let slice = h + sl_pad;
            let rgba = rng.bytes(w * h * 4 + 8);
            for semi in [true, false] {
                let dst_len = stride * slice * 3 / 2;
                let mut full = vec![0u8; dst_len];
                rgba_to_yuv(&rgba, w, h, stride, slice, semi, &mut full);
                let bands = band_shapes(h as u32);
                let mut yuv = Yuv420::default();
                yuv.resize_to(w as u32, h as u32, stride, semi);
                yuv.y.fill(0x55);
                match &mut yuv.chroma {
                    OwnedChroma::Semi { uv, .. } => uv.fill(0x55),
                    OwnedChroma::Planar { u, v, .. } => {
                        u.fill(0x55);
                        v.fill(0x55);
                    }
                }
                rgba_to_yuv_rows(&rgba, &mut yuv, &bands);
                let (c_w, c_h) = (w / 2, h / 2);
                let mut written_luma = vec![false; h];
                let mut written_chroma = vec![false; c_h];
                for &(y0, y1) in &bands {
                    for row in (y0 as usize)..((y1 as usize).min(h)) {
                        written_luma[row] = true;
                    }
                    for cy in (y0 as usize / 2)..(((y1 as usize).min(h) + 1) / 2).min(c_h) {
                        written_chroma[cy] = true;
                    }
                }
                for row in 0..h {
                    for x in 0..w {
                        let got = yuv.y[row * stride + x];
                        if written_luma[row] {
                            assert_eq!(
                                got,
                                full[row * stride + x],
                                "semi={semi} {w}x{h} luma {x},{row}"
                            );
                        } else {
                            assert_eq!(got, 0x55, "semi={semi} {w}x{h} luma passthrough {x},{row}");
                        }
                    }
                }
                let y_bytes = stride * slice;
                let c_stride = if semi { stride } else { stride / 2 };
                let c_bytes = c_stride * (slice / 2);
                let compare_plane = |plane: &[u8], off: usize, cols: usize, name: &str| {
                    for cy in 0..c_h {
                        for i in 0..cols {
                            let got = plane[cy * c_stride + i];
                            if written_chroma[cy] {
                                assert_eq!(
                                    got,
                                    full[off + cy * c_stride + i],
                                    "semi={semi} {w}x{h} {name} {i},{cy}"
                                );
                            } else {
                                assert_eq!(
                                    got, 0x55,
                                    "semi={semi} {w}x{h} {name} passthrough {i},{cy}"
                                );
                            }
                        }
                    }
                };
                match &yuv.chroma {
                    OwnedChroma::Semi { uv, .. } => compare_plane(uv, y_bytes, c_w * 2, "chroma"),
                    OwnedChroma::Planar { u, v, .. } => {
                        compare_plane(u, y_bytes, c_w, "u");
                        compare_plane(v, y_bytes + c_bytes, c_w, "v");
                    }
                }
            }
        }
    }

    #[test]
    fn padded_band_recipe_matches_full_chain_including_chroma_edges() {
        // The pipeline converts/writes back `[y0−1, y1+1)` and blends only
        // `[y0, y1)` so the 4:2:0 cells straddling the band edges average
        // converted (not stale) neighbours. Pin the whole recipe against
        // the full-frame chain the pipeline replaced: within the band and
        // its edge chroma rows the bytes must be identical; outside, the
        // banded result keeps the decoder's own bytes (strictly closer to
        // the source — the documented oracle redefinition).
        let (w, h, stride) = (16usize, 8usize, 16usize);
        let mut rng = Rng(0x1234_abcd_5678_ef01);
        let src = random_yuv420(&mut rng, w, h, stride, true);
        // A fake lyric layer: opaque red over band rows 3..5 only.
        let mut lyrics = vec![0u8; w * h * 4];
        for row in 3..5 {
            for x in 0..w {
                let o = (row * w + x) * 4;
                lyrics[o] = 255;
                lyrics[o + 3] = 255;
            }
        }
        // Full chain (what the pipeline did before band-limiting).
        let mut full_rgba = vec![0u8; w * h * 4];
        yuv420_to_rgba(
            &src.y,
            &src.chroma_view(),
            src.y_stride,
            w,
            h,
            &mut full_rgba,
        );
        composite::over_straight(&mut full_rgba, &lyrics);
        let mut expected = vec![0u8; stride * h * 3 / 2];
        rgba_to_yuv(&full_rgba, w, h, stride, h, true, &mut expected);
        // Banded recipe (what `emit_frame` now does).
        let band: &[(u32, u32)] = &[(3, 5)];
        let padded: &[(u32, u32)] = &[(2, 6)];
        let mut scratch = vec![0u8; w * h * 4];
        // Snapshot the rows the passthrough assertion needs before `src`
        // moves into the recipe.
        let untouched: Vec<u8> = [0usize, 7]
            .iter()
            .flat_map(|&row| src.y[row * stride..row * stride + w].to_vec())
            .collect();
        let mut got_yuv = src; // same planes, band rows overwritten
        yuv420_to_rgba_rows(&got_yuv, &mut scratch, padded);
        composite::over_straight_banded(&mut scratch, &lyrics, w, band);
        rgba_to_yuv_rows(&scratch, &mut got_yuv, padded);
        let mut got = vec![0u8; stride * h * 3 / 2];
        copy_yuv420_into(&got_yuv, w, h, stride, h, true, &mut got);
        // Compare: luma band rows (blend region) byte-identical, the
        // margin row above/below byte-identical (converted round-trip =
        // full chain's passthrough there), chroma rows 1..3 (the cells
        // touching the band) byte-identical.
        for row in 2..6 {
            assert_eq!(
                &got[row * stride..row * stride + w],
                &expected[row * stride..row * stride + w],
                "luma row {row}"
            );
        }
        let y_bytes = stride * h;
        for cy in 1..3 {
            assert_eq!(
                &got[y_bytes + cy * stride..y_bytes + cy * stride + w],
                &expected[y_bytes + cy * stride..y_bytes + cy * stride + w],
                "chroma row {cy}"
            );
        }
        // Rows far from the band keep the decoder's own luma bytes.
        for (i, row) in [0usize, 7].into_iter().enumerate() {
            assert_eq!(
                &got[row * stride..row * stride + w],
                &untouched[i * w..(i + 1) * w],
                "row {row} must be decoder passthrough"
            );
        }
    }

    #[test]
    fn copy_yuv420_into_fills_padding_and_repacks_families() {
        let (w, h, stride) = (6usize, 4usize, 8usize);
        let mut rng = Rng(0xf00d_face_0bad_cafe);
        for src_semi in [true, false] {
            let src = random_yuv420(&mut rng, w, h, stride, src_semi);
            for dst_semi in [true, false] {
                let dst_stride = 10usize;
                let dst_slice = 6usize;
                let mut dst = vec![0u8; dst_stride * dst_slice * 3 / 2];
                copy_yuv420_into(&src, w, h, dst_stride, dst_slice, dst_semi, &mut dst);
                // The repacked destination must decode to the same RGBA as
                // the source — the only property a family flip must keep.
                let as_rgba = |y: &[u8],
                               c: &OwnedChroma,
                               y_stride: usize,
                               width: usize,
                               height: usize|
                 -> Vec<u8> {
                    let mut out = vec![0u8; width * height * 4];
                    let view = c.view();
                    yuv420_to_rgba(y, &view, y_stride, width, height, &mut out);
                    out
                };
                let mut rebuilt = Yuv420::default();
                rebuilt.resize_to(w as u32, h as u32, dst_stride, dst_semi);
                let y_bytes = dst_stride * dst_slice;
                let c_stride = if dst_semi { dst_stride } else { dst_stride / 2 };
                let c_len = c_stride * (dst_slice / 2);
                for row in 0..h {
                    let o = row * dst_stride;
                    rebuilt.y[o..o + w].copy_from_slice(&dst[o..o + w]);
                }
                match &mut rebuilt.chroma {
                    OwnedChroma::Semi { uv, .. } => {
                        let n = uv.len();
                        uv.copy_from_slice(&dst[y_bytes..y_bytes + n]);
                    }
                    OwnedChroma::Planar { u, v, .. } => {
                        let (nu, nv) = (u.len(), v.len());
                        u.copy_from_slice(&dst[y_bytes..y_bytes + nu]);
                        v.copy_from_slice(&dst[y_bytes + c_len..y_bytes + c_len + nv]);
                    }
                }
                let a = as_rgba(&src.y, &src.chroma, src.y_stride, w, h);
                let b = as_rgba(&rebuilt.y, &rebuilt.chroma, rebuilt.y_stride, w, h);
                assert_eq!(
                    a, b,
                    "src_semi={src_semi} dst_semi={dst_semi} pixels changed"
                );
                // Padding takes the writer's neutral fill. The two families
                // lay chroma out differently: semi keeps dst_stride-wide
                // rows in one plane; planar splits at c_len into two planes
                // of c_stride-wide rows.
                for row in 0..h {
                    for x in w..dst_stride {
                        assert_eq!(dst[row * dst_stride + x], 0x10, "luma pad {x},{row}");
                    }
                }
                for row in h..dst_slice {
                    for x in 0..dst_stride {
                        assert_eq!(dst[row * dst_stride + x], 0x10, "luma bottom pad {x},{row}");
                    }
                }
                let c_h = dst_slice / 2;
                if dst_semi {
                    for row in 0..c_h {
                        for x in (w / 2) * 2..dst_stride {
                            assert_eq!(
                                dst[y_bytes + row * dst_stride + x],
                                0x80,
                                "chroma pad {x},{row}"
                            );
                        }
                    }
                } else {
                    for base in [y_bytes, y_bytes + c_len] {
                        for row in 0..c_h {
                            for x in w / 2..c_stride {
                                assert_eq!(
                                    dst[base + row * c_stride + x],
                                    0x80,
                                    "chroma pad {x},{row}"
                                );
                            }
                        }
                    }
                }
            }
        }
    }
}
