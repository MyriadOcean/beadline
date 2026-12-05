//! F — the device hardware codecs (`AMediaCodec`) behind the picture
//! pipeline's decode and encode seams, Android only.
//!
//! **Why this exists (requirement 5).** The software chain measured
//! 12.7 ms decode + 11.3 ms encode per frame on the target phone: 82% of a
//! 1080p30 frame's compute in two stages whose hardware counterparts run at
//! a few ms each (both measured by the in-app survey: `c2.mtk.avc.decoder`
//! 2.7–4.5 ms/frame, `c2.mtk.avc.encoder` producing AUs in under 0.1 s for
//! six frames). F moves exactly those two stages onto the SoC — same
//! resolution, same fps, same 4 Mbps, same renderer, same compositor — so
//! throughput rises without touching anything a viewer can perceive
//! (requirement 5's "never buy throughput with lower bitrate/res/fps") and
//! nothing about *what* is composited changes (requirement 1).
//!
//! **The five-requirement mapping for this module:**
//!
//! 1. **Identical display** — the lyric composite still happens on RGBA in
//!    the same renderer; the decoder hands its **planes** over and the
//!    pipeline converts/composites only the lyric band's rows, writing the
//!    band back before the encoder copies the planes onward. Both
//!    conversions are reimplemented **bit-for-bit on openh264's scalar
//!    formulas** (limited-range BT.601, 2×2-averaged chroma encoding —
//!    copied coefficient-for-coefficient from the openh264 crate), because
//!    openh264 *is* the requirement-1 reference: the software path's
//!    pixels are what the app was validated against, so matching its math
//!    matches its output. Outside the band the decoder's own bytes reach
//!    the encoder untouched — closer to the source than a full-frame
//!    round-trip would be, and where the lyric layer is empty either way.
//! 2. **No waiting after startup** — opening a codec is a configure+start
//!    in the millisecond range; failure falls back to software *before*
//!    the first frame exists (selection lives in the seams' constructors).
//! 3. **Live propagation** — a settings change rebuilds decoder and
//!    encoder through the same seam constructors, so the hardware
//!    preference (and its fallback) applies on every rewrite identically.
//! 4. **Black box** — entirely phone-side; the stream stays HLS
//!    H.264+AAC.
//! 5. **N = 4000 ms / RTF > 1** — the purpose of the module; measured by
//!    the device A/B, attributed via the `tracing` lines emitted here.
//!
//! **Device findings this code is built on** (in-app survey, target phone;
//! shell runs are a harness artifact — no binder threadpool there):
//!
//! * Decoder: `csd-0` at configure produces frames (variant D1); requesting
//!   `color-format=21` is honoured; output discloses `color-format`
//!   (19 default / 21 requested), `stride`, `slice-height` per buffer.
//! * Encoder: CCodec hard-requires the hyphen-less `bitrate` key —
//!   MIUI's VQ layer (`shapeMediaFormat`) drops `bit-rate` before CCodec
//!   sees the format, and configure dies with `BAD_VALUE`/`-10000`.
//!   Both spellings are set here. `createInputSurface`/byte input both
//!   configure with that key; this module uses **byte input** (the
//!   renderer already owns the picture — no GPU producer needed).
//! * The NDK has no `AMediaCodec_getOutputImage`/`AMediaImage_*` exports,
//!   so frame parsing is disclosure-driven: only plain `color-format`
//!   19/21 outputs are converted; anything else is an error, which the
//!   seams turn into a software fallback at construction time.

use std::collections::VecDeque;
use std::ffi::CString;
use std::ptr;
use std::time::{Duration, Instant};

use anyhow::{anyhow, Result};
use ndk_sys as ffi;

use crate::decode::Frame;
use crate::encode::EncodedAu;
use crate::yuvconv::{copy_yuv420_into, rgba_to_yuv, OwnedChroma, Yuv420};
use beadline_mux::nal;

// ── ABI-frozen constants (NDK media) ────────────────────────────────────────
const INFO_TRY_AGAIN_LATER: isize = -1;
const INFO_OUTPUT_FORMAT_CHANGED: isize = -2;
const INFO_OUTPUT_BUFFERS_CHANGED: isize = -3;

const BUFFER_FLAG_KEY_FRAME: u32 = 1;
const BUFFER_FLAG_CODEC_CONFIG: u32 = 2;
const BUFFER_FLAG_END_OF_STREAM: u32 = 4;
const CONFIGURE_FLAG_ENCODE: u32 = 1;

/// `COLOR_FormatYUV420Planar` — I420.
const COLOR_FORMAT_I420: i32 = 19;
/// `COLOR_FormatYUV420SemiPlanar` — NV12.
const COLOR_FORMAT_NV12: i32 = 21;

/// 4 Mbps — identical to the software encoder's configured bitrate, so
/// switching backends never changes picture quality (requirement 5).
const BIT_RATE: i32 = 4_000_000;
/// One keyframe per second, identical to `IDR_PERIOD_SECONDS` in the
/// software encoder: a renderer joining a growing stream (or a settings
/// rewrite landing) must find an entry point within one second.
const I_FRAME_INTERVAL_S: i32 = 1;

/// How long any single codec interaction may block before it is an error.
/// Generous next to the millisecond-scale healthy path: this only trips
/// when a device has wedged, and a wedged hardware path must fail loudly
/// into the seam's fallback rather than hang a cast (requirement 2/3).
const IO_DEADLINE: Duration = Duration::from_secs(5);

// ── small format helpers (local: shipped code must not depend on the
//    quarantined survey module) ─────────────────────────────────────────────

fn cstring(s: &str) -> CString {
    CString::new(s).expect("no NUL in format keys")
}

fn set_i32(f: *mut ffi::AMediaFormat, key: &str, v: i32) {
    unsafe {
        let k = cstring(key);
        ffi::AMediaFormat_setInt32(f, k.as_ptr(), v);
    }
}

fn set_str(f: *mut ffi::AMediaFormat, key: &str, value: &str) {
    unsafe {
        let k = cstring(key);
        let v = cstring(value);
        ffi::AMediaFormat_setString(f, k.as_ptr(), v.as_ptr());
    }
}

fn set_buf(f: *mut ffi::AMediaFormat, key: &str, data: &[u8]) {
    unsafe {
        let k = cstring(key);
        ffi::AMediaFormat_setBuffer(f, k.as_ptr(), data.as_ptr().cast(), data.len());
    }
}

fn get_i32(f: *mut ffi::AMediaFormat, key: &str) -> Option<i32> {
    if f.is_null() {
        return None;
    }
    unsafe {
        let k = cstring(key);
        let mut v: i32 = 0;
        if ffi::AMediaFormat_getInt32(f, k.as_ptr(), &mut v) {
            Some(v)
        } else {
            None
        }
    }
}

/// The concrete component name (`c2.mtk.avc.decoder`, `c2.qti.avc.encoder`,
/// …) — this is what makes an A/B run attributable: the hardware path must
/// log a *hardware* component, or a "hardware" number was really software.
fn codec_name(codec: *mut ffi::AMediaCodec) -> Option<String> {
    unsafe {
        let mut name: *mut std::os::raw::c_char = ptr::null_mut();
        if ffi::AMediaCodec_getName(codec, &mut name).0 == 0 && !name.is_null() {
            let s = std::ffi::CStr::from_ptr(name)
                .to_string_lossy()
                .into_owned();
            ffi::AMediaCodec_releaseName(codec, name);
            Some(s)
        } else {
            None
        }
    }
}

fn status(st: ffi::media_status_t, what: &str) -> Result<()> {
    if st.0 == 0 {
        Ok(())
    } else {
        Err(anyhow!("{what} failed with media status {}", st.0))
    }
}

/// Copy one hardware output buffer's planes into `out` (pooled YUV),
/// reading the geometry the codec disclosed for this very buffer. Returns
/// `(width, height)`.
///
/// Only plain `color-format` 19/21 outputs are usable — the NDK exposes
/// no plane/image API (see module docs), so anything else is an error
/// rather than a guess; the seams' construction-time fallback keeps that
/// a startup decision, never a mid-song one. **No colour conversion
/// happens here**: the planes travel as decoded and the pipeline converts
/// only the lyric band at composite time (requirement 5's decode lever) —
/// the bytes reaching the encoder outside that band are the decoder's
/// own, strictly closer to the source than a full-frame round-trip.
fn copy_output_frame(
    data: &[u8],
    fmt: *mut ffi::AMediaFormat,
    out: &mut Option<Yuv420>,
) -> Result<(u32, u32)> {
    let w = get_i32(fmt, "width")
        .filter(|&v| v > 0)
        .ok_or_else(|| anyhow!("hw output discloses no width"))? as usize;
    let h = get_i32(fmt, "height")
        .filter(|&v| v > 0)
        .ok_or_else(|| anyhow!("hw output discloses no height"))? as usize;
    let stride = get_i32(fmt, "stride")
        .map(|s| s as usize)
        .filter(|&s| s >= w)
        .unwrap_or(w);
    let slice = get_i32(fmt, "slice-height")
        .map(|s| s as usize)
        .filter(|&s| s >= h)
        .unwrap_or(h);
    let cf = get_i32(fmt, "color-format")
        .ok_or_else(|| anyhow!("hw output discloses no color-format"))?;

    let y_bytes = stride * slice;
    let need = y_bytes + y_bytes / 2;
    if data.len() < need {
        return Err(anyhow!(
            "hw output buffer is {} bytes, {need} needed for {cf} {stride}x{slice}",
            data.len()
        ));
    }
    let semi = match cf {
        COLOR_FORMAT_I420 => false,
        COLOR_FORMAT_NV12 => true,
        other => {
            return Err(anyhow!(
                "hw output color-format {other} (0x{other:x}) is not a plain planar/semi-planar \
                 layout the NDK can parse without the missing Image API; refusing to guess pixels"
            ));
        }
    };

    let yuv = out.get_or_insert_with(Yuv420::default);
    yuv.resize_to(w as u32, h as u32, stride, semi);
    // Luma: rows 0..h, stride apart, padding columns included (the codec's
    // own padding travels through untouched).
    let src_y = &data[..y_bytes];
    for row in 0..h {
        let o = row * stride;
        yuv.y[o..o + stride].copy_from_slice(&src_y[o..o + stride]);
    }
    let src_c = &data[y_bytes..];
    // Chroma rows the picture's luma covers — `ceil(h/2)`, clamped to what
    // the codec's buffer holds.
    let c_rows = h.div_ceil(2).min(slice / 2);
    match &mut yuv.chroma {
        OwnedChroma::Semi { uv, stride: cs } => {
            let cs = *cs;
            for row in 0..c_rows {
                let o = row * cs;
                uv[o..o + cs].copy_from_slice(&src_c[o..o + cs]);
            }
        }
        OwnedChroma::Planar { u, v, stride: cs } => {
            let cs = *cs;
            let c_bytes = (stride / 2) * (slice / 2);
            let (u_src, v_src) = (&src_c[..c_bytes], &src_c[c_bytes..c_bytes * 2]);
            for row in 0..c_rows {
                let o = row * cs;
                u[o..o + cs].copy_from_slice(&u_src[o..o + cs]);
                v[o..o + cs].copy_from_slice(&v_src[o..o + cs]);
            }
        }
    }
    Ok((w as u32, h as u32))
}

// ── decoder ────────────────────────────────────────────────────────────────

/// Hardware H.264/AV1 decoding behind the pipeline's decode contract: prime →
/// decode (maybe a frame) → drain at EOS → recycle.
///
/// Latency is handled the way `Av1Decoder` already handles it: whatever a
/// call releases may belong to an *earlier* input, so pictures land in a
/// `ready` queue and `decode` pops one — `Ok(None)` stays normal (header,
/// warm-up, source reordering), and the pipeline's display-order pts
/// pairing is unaffected because MediaCodec releases video pictures in
/// presentation order, exactly like openh264's `flush_remaining`.
///
/// Each access unit is queued exactly once, before anything else: `decode`
/// *is* the consumption point (the caller has already read the sample from
/// the container), so an input buffer that never accepts the AU would drop
/// the frame outright. When the input pool is full the call polls outputs —
/// which is also what frees inputs — until the deadline.
pub struct HwDecoder {
    codec: *mut ffi::AMediaCodec,
    /// The codec mime this decoder was created for (`video/avc`,
    /// `video/av01`) — configure must repeat the same mime and the
    /// component we got was chosen by it.
    mime: &'static str,
    width: u32,
    height: u32,
    /// Monotonic input clock (µs) — the pipeline pairs released pictures
    /// with its own pts list, so MediaCodec's input timestamps exist only
    /// to keep the vendor's internals consistent.
    next_pts_us: i64,
    pts_step_us: i64,
    started: bool,
    eos_sent: bool,
    eos_seen: bool,
    /// Pictures decoded but not yet handed to the pipeline.
    ready: VecDeque<Frame>,
    /// Recycled from the frame the pipeline gives back — steady state
    /// allocates nothing, same as the software backends. Holds the
    /// decoder's *planes* (the pipeline converted only the lyric band's
    /// rows and handed the rest through untouched).
    yuv: Option<Yuv420>,
    dims: Option<(u32, u32)>,
}

// SAFETY: one thread at a time, same contract as `Av1Decoder` — the
// pipeline owns the decoder exclusively and only moves it between threads.
unsafe impl Send for HwDecoder {}

impl HwDecoder {
    /// Create an unconfigured decoder for `mime` (`video/avc` or
    /// `video/av01` — the seam's [`hw_decode_mime`](crate::decode)
    /// mapping). Priming happens in
    /// [`Self::prime`] so both backends open through the same seam shape
    /// (construct → prime), and a priming failure is an ordinary
    /// construction error the seam can fall back from. The vendor hw
    /// decoder accepts the raw `av1C` configOBUs as `csd-0` for AV1
    /// exactly as it accepts Annex-B SPS/PPS for AVC — surveyed on the
    /// target phone (60 frames at 3.79 ms/frame), so prime needs no
    /// per-codec csd shaping.
    pub fn new(mime: &'static str, width: u32, height: u32, fps: u32) -> Result<Self> {
        let mime_c = cstring(mime);
        let codec = unsafe { ffi::AMediaCodec_createDecoderByType(mime_c.as_ptr()) };
        if codec.is_null() {
            return Err(anyhow!(
                "AMediaCodec_createDecoderByType({mime}) returned null"
            ));
        }
        Ok(Self {
            codec,
            mime,
            width,
            height,
            next_pts_us: 0,
            pts_step_us: (1_000_000 / fps.max(1) as i64).max(1),
            started: false,
            eos_sent: false,
            eos_seen: false,
            ready: VecDeque::new(),
            yuv: None,
            dims: None,
        })
    }

    /// Load the decoder header as `csd-0` at configure — Annex-B SPS/PPS
    /// for AVC, raw configOBUs for AV1, both proven as D1 on the target
    /// phone's survey — then start.
    pub fn prime(&mut self, header: &[u8]) -> Result<()> {
        if header.is_empty() {
            return Err(anyhow!(
                "empty decoder header: no SPS/PPS/av1C to prime with"
            ));
        }
        unsafe {
            let fmt = ffi::AMediaFormat_new();
            set_str(fmt, "mime", self.mime);
            set_i32(fmt, "width", self.width as i32);
            set_i32(fmt, "height", self.height as i32);
            set_buf(fmt, "csd-0", header);
            let cfg =
                ffi::AMediaCodec_configure(self.codec, fmt, ptr::null_mut(), ptr::null_mut(), 0);
            ffi::AMediaFormat_delete(fmt);
            status(cfg, "decoder configure")?;
            status(ffi::AMediaCodec_start(self.codec), "decoder start")?;
            self.started = true;
        }
        tracing::info!(
            component = codec_name(self.codec).unwrap_or_else(|| "<unknown>".into()),
            mime = self.mime,
            width = self.width,
            height = self.height,
            "hardware decoder opened (MediaCodec)"
        );
        Ok(())
    }

    /// Queue one access unit and return at most one picture that is ready
    /// now. `Ok(None)` is normal — see the struct docs.
    pub fn decode(&mut self, au: &[u8]) -> Result<Option<Frame>> {
        if au.is_empty() {
            // Header-only packet: nothing to queue, nothing expected back.
            return Ok(None);
        }
        if self.eos_sent {
            // Past end of stream only `drain` should be called; keep the
            // queue moving rather than silently losing a tail picture.
            self.poll_outputs(0)?;
            return Ok(self.ready.pop_front());
        }

        // 1. Queue exactly this AU (consumption contract above).
        let deadline = Instant::now() + IO_DEADLINE;
        loop {
            let idx = unsafe { ffi::AMediaCodec_dequeueInputBuffer(self.codec, 0) };
            if idx >= 0 {
                let mut cap: usize = 0;
                let buf =
                    unsafe { ffi::AMediaCodec_getInputBuffer(self.codec, idx as usize, &mut cap) };
                if buf.is_null() || au.len() > cap {
                    return Err(anyhow!(
                        "hw decoder input buffer {idx}: {} bytes, cap {cap}, null={}",
                        au.len(),
                        buf.is_null()
                    ));
                }
                unsafe {
                    std::ptr::copy_nonoverlapping(au.as_ptr(), buf, au.len());
                    status(
                        ffi::AMediaCodec_queueInputBuffer(
                            self.codec,
                            idx as usize,
                            0,
                            au.len(),
                            self.next_pts_us.max(0) as u64,
                            0,
                        ),
                        "decoder queue input",
                    )?;
                }
                self.next_pts_us += self.pts_step_us;
                break;
            }
            if idx < INFO_TRY_AGAIN_LATER as isize {
                return Err(anyhow!("dequeueInputBuffer failed: {idx}"));
            }
            // Pool full → draining outputs is what makes progress.
            self.poll_outputs(0)?;
            if self.eos_seen {
                return Err(anyhow!("decoder hit end of stream while still being fed"));
            }
            if Instant::now() >= deadline {
                return Err(anyhow!(
                    "hw decoder offered no input buffer within {:?}",
                    IO_DEADLINE
                ));
            }
            std::thread::sleep(Duration::from_micros(200));
        }

        // 2. Move every now-ready picture into `ready`, then hand one back.
        self.poll_outputs(0)?;
        Ok(self.ready.pop_front())
    }

    /// Everything the decoder still holds — send end of stream and collect
    /// the reordering tail. Same meaning as the software `drain`.
    pub fn drain(&mut self) -> Result<Vec<Frame>> {
        if !self.eos_sent {
            let deadline = Instant::now() + IO_DEADLINE;
            loop {
                let idx = unsafe { ffi::AMediaCodec_dequeueInputBuffer(self.codec, 0) };
                if idx >= 0 {
                    unsafe {
                        status(
                            ffi::AMediaCodec_queueInputBuffer(
                                self.codec,
                                idx as usize,
                                0,
                                0,
                                self.next_pts_us.max(0) as u64,
                                BUFFER_FLAG_END_OF_STREAM,
                            ),
                            "decoder queue EOS",
                        )?;
                    }
                    self.eos_sent = true;
                    break;
                }
                self.poll_outputs(0)?;
                if Instant::now() >= deadline {
                    return Err(anyhow!(
                        "hw decoder refused an EOS input buffer within {IO_DEADLINE:?}"
                    ));
                }
                std::thread::sleep(Duration::from_micros(200));
            }
        }
        // Collect until the codec says it is done (or the deadline).
        let deadline = Instant::now() + IO_DEADLINE;
        while !self.eos_seen && Instant::now() < deadline {
            self.poll_outputs(100_000)?;
        }
        if !self.eos_seen {
            return Err(anyhow!(
                "hw decoder did not reach end of stream within {IO_DEADLINE:?}"
            ));
        }
        Ok(self.ready.drain(..).collect())
    }

    /// Give a consumed frame's buffer back for reuse (pool semantics, same
    /// as the software backends). The hardware path's frames carry planes;
    /// the RGBA buffer, when a caller handed one through, is dropped.
    pub fn recycle(&mut self, mut frame: Frame) {
        if let Some(yuv) = frame.yuv.take() {
            self.yuv = Some(yuv);
        }
    }

    /// Dimensions of the most recent picture.
    pub fn dims(&self) -> Option<(u32, u32)> {
        self.dims
    }

    /// Always 0 — the hardware decoder hands frames over as planes and the
    /// pipeline converts only the lyric band at composite time (that cost
    /// is attributed to `Stages::composite`, where it is paid). Kept for
    /// seam interface parity with the software backends, which do convert
    /// inside the decoder.
    pub fn convert_ns(&self) -> u64 {
        0
    }

    /// Drain ready outputs into `ready`. `timeout_us` applies to the first
    /// dequeue only; subsequent ones poll at zero.
    fn poll_outputs(&mut self, timeout_us: i64) -> Result<()> {
        let mut timeout = timeout_us;
        loop {
            let mut info = ffi::AMediaCodecBufferInfo {
                offset: 0,
                size: 0,
                presentationTimeUs: 0,
                flags: 0,
            };
            let oi =
                unsafe { ffi::AMediaCodec_dequeueOutputBuffer(self.codec, &mut info, timeout) };
            timeout = 0;
            match oi {
                INFO_OUTPUT_FORMAT_CHANGED | INFO_OUTPUT_BUFFERS_CHANGED => continue,
                INFO_TRY_AGAIN_LATER => return Ok(()),
                idx if idx >= 0 => {
                    let result = self.take_output(idx as usize, &info);
                    unsafe {
                        ffi::AMediaCodec_releaseOutputBuffer(self.codec, idx as usize, false);
                    }
                    if info.flags & BUFFER_FLAG_END_OF_STREAM != 0 {
                        self.eos_seen = true;
                    }
                    result?;
                }
                other => return Err(anyhow!("decoder dequeueOutputBuffer failed: {other}")),
            }
        }
    }

    /// Copy one output buffer's planes into a `Frame` (before release — the
    /// buffer is only valid until then).
    fn take_output(&mut self, idx: usize, info: &ffi::AMediaCodecBufferInfo) -> Result<()> {
        if info.size <= 0 {
            return Ok(());
        }
        let mut cap: usize = 0;
        let buf = unsafe { ffi::AMediaCodec_getOutputBuffer(self.codec, idx, &mut cap) };
        if buf.is_null() {
            return Err(anyhow!("hw decoder output buffer {idx} is null"));
        }
        let (offset, size) = (info.offset as usize, info.size as usize);
        if offset.saturating_add(size) > cap {
            return Err(anyhow!(
                "hw output range {offset}+{size} exceeds buffer cap {cap}"
            ));
        }
        // SAFETY: bounds checked above; valid until releaseOutputBuffer.
        let data = unsafe { std::slice::from_raw_parts(buf.add(offset), size) };
        let fmt = unsafe { ffi::AMediaCodec_getBufferFormat(self.codec, idx) };
        if fmt.is_null() {
            return Err(anyhow!("hw decoder output buffer {idx} has no format"));
        }
        let copied = copy_output_frame(data, fmt, &mut self.yuv);
        unsafe {
            ffi::AMediaFormat_delete(fmt);
        }
        let (w, h) = copied?;
        self.dims = Some((w, h));
        // The planes travel; the RGBA slot stays empty (the pipeline's
        // banded path composites into its own scratch).
        self.ready.push_back(Frame {
            width: w,
            height: h,
            rgba: Vec::new(),
            yuv: self.yuv.take(),
        });
        Ok(())
    }
}

impl Drop for HwDecoder {
    fn drop(&mut self) {
        unsafe {
            if self.started {
                let _ = ffi::AMediaCodec_stop(self.codec);
            }
            if !self.codec.is_null() {
                let _ = ffi::AMediaCodec_delete(self.codec);
            }
        }
    }
}

// ── encoder ────────────────────────────────────────────────────────────────

/// Hardware H.264 encoding behind the pipeline's encode contract (see
/// [`crate::encode`] for the contract itself): RGBA in, zero or more
/// [`EncodedAu`]s out, each stamped with **its own** pts as the codec
/// echoes it back — the device's input format disclosed `latency: 3`, so
/// outputs lag inputs and a single call can yield the config AU, an
/// older frame, or nothing yet.
///
/// Byte input, not surface input: the renderer already produced the final
/// composited picture in memory, and a surface path would need a GPU
/// producer to present it — nothing to gain, one more moving part.
///
/// Two device quirks are load-bearing here, both measured by the in-app
/// survey on the target phone:
///
/// * **Both bitrate spellings.** `bit-rate` alone dies in CCodec with
///   `bitrate is missing` (MIUI's VQ shaping drops it before CCodec); the
///   hyphen-less `bitrate` satisfies the check, and `bit-rate` keeps every
///   other platform happy. [same text as encode.rs]
/// * **SPS/PPS in-band.** The codec first emits a `CODEC_CONFIG` buffer
///   (not a picture — stashed as `header`, never muxed on its own: a
///   config PES *before* the PAT/PMT is dropped by strict players), and
///   `prepend-sps-pps-to-idr-frames=1` puts parameter sets inside every
///   IDR. Belt for the suspenders: if a keyframe still lacks SPS/PPS, the
///   stashed header is prepended, so every segment — every keyframe — is
///   independently enterable, exactly like a player joining a growing
///   stream needs (requirements 2 and 5).
pub struct HwEncoder {
    codec: *mut ffi::AMediaCodec,
    width: u32,
    height: u32,
    /// Input geometry the codec disclosed at configure — the RGBA→YUV
    /// writer pads into this layout (luma stride may exceed width; slice
    /// may exceed height).
    stride: usize,
    slice: usize,
    semi: bool,
    /// Last `CODEC_CONFIG` bytes (Annex-B SPS/PPS), prepended to keyframes
    /// that lack them.
    header: Vec<u8>,
    started: bool,
    eos_signaled: bool,
    eos_seen: bool,
    /// Pts of the last queued frame — the empty EOS input buffer inherits
    /// it so the tail AUs watermarked after flush stay monotonic.
    last_pts_us: i64,
    /// Monotonic nanoseconds inside `rgba_to_yuv` (RGBA→NV12) — the seam's
    /// colour conversion isolated from codec I/O for `Stages` attribution
    /// (see [`Self::convert_ns`]).
    convert_nanos: u64,
}

// SAFETY: one thread at a time — `FrameEncoder` is owned exclusively by
// the pipeline loop.
unsafe impl Send for HwEncoder {}

impl HwEncoder {
    /// Open `c2.*.avc.encoder` for byte input at the software encoder's
    /// exact quality settings (4 Mbps, 1 s IDR period, native resolution
    /// and fps given by the caller).
    pub fn new(width: u32, height: u32, fps: u32) -> Result<Self> {
        Self::with_bitrate(width, height, fps, BIT_RATE as u32)
    }

    /// Same encoder, at an explicit bitrate (the export's quality preset).
    pub fn with_bitrate(width: u32, height: u32, fps: u32, bitrate_bps: u32) -> Result<Self> {
        let mime = cstring("video/avc");
        let codec = unsafe { ffi::AMediaCodec_createEncoderByType(mime.as_ptr()) };
        if codec.is_null() {
            return Err(anyhow!(
                "AMediaCodec_createEncoderByType(video/avc) returned null"
            ));
        }
        // Anything that fails past this point must not leak the codec.
        let cleanup = |codec: *mut ffi::AMediaCodec| unsafe {
            let _ = ffi::AMediaCodec_delete(codec);
        };

        unsafe {
            let fmt = ffi::AMediaFormat_new();
            set_str(fmt, "mime", "video/avc");
            set_i32(fmt, "width", width as i32);
            set_i32(fmt, "height", height as i32);
            let bps = bitrate_bps.min(i32::MAX as u32) as i32;
            set_i32(fmt, "bit-rate", bps);
            set_i32(fmt, "bitrate", bps); // CCodec's required spelling — see docs.
            set_i32(fmt, "i-frame-interval", I_FRAME_INTERVAL_S);
            set_i32(fmt, "frame-rate", fps as i32);
            set_i32(fmt, "color-format", COLOR_FORMAT_NV12);
            set_i32(fmt, "prepend-sps-pps-to-idr-frames", 1);
            let cfg = ffi::AMediaCodec_configure(
                codec,
                fmt,
                ptr::null_mut(),
                ptr::null_mut(),
                CONFIGURE_FLAG_ENCODE,
            );
            ffi::AMediaFormat_delete(fmt);
            if let Err(e) = status(cfg, "encoder configure") {
                cleanup(codec);
                return Err(e);
            }
            if let Err(e) = status(ffi::AMediaCodec_start(codec), "encoder start") {
                cleanup(codec);
                return Err(e);
            }
        }

        // Input geometry: what the codec will actually accept. Only plain
        // 19/21 layouts are writable by this module; anything else is an
        // open failure so `Auto` can fall back to software *now*.
        let mut this = Self {
            codec,
            width,
            height,
            stride: width as usize,
            slice: height as usize,
            semi: true,
            header: Vec::new(),
            started: true,
            eos_signaled: false,
            eos_seen: false,
            last_pts_us: 0,
            convert_nanos: 0,
        };
        unsafe {
            let in_fmt = ffi::AMediaCodec_getInputFormat(codec);
            let cf = get_i32(in_fmt, "color-format");
            let stride = get_i32(in_fmt, "stride").map(|s| s as usize);
            let slice = get_i32(in_fmt, "slice-height").map(|s| s as usize);
            if !in_fmt.is_null() {
                ffi::AMediaFormat_delete(in_fmt);
            }
            match cf {
                Some(COLOR_FORMAT_NV12) => this.semi = true,
                Some(COLOR_FORMAT_I420) => this.semi = false,
                other => {
                    // `this` owns the codec now — its Drop cleans up; a
                    // manual delete here would double-free.
                    return Err(anyhow!(
                        "hw encoder input color-format {other:?} is not NV12/I420 this module \
                         can write; refusing rather than feeding wrong-layout pixels"
                    ));
                }
            }
            if let Some(s) = stride.filter(|&s| s >= width as usize) {
                this.stride = s;
            }
            if let Some(s) = slice.filter(|&s| s >= height as usize) {
                this.slice = s;
            }
        }
        // The struct owns the codec from here; Drop cleans it up.
        tracing::info!(
            component = codec_name(codec).unwrap_or_else(|| "<unknown>".into()),
            width,
            height,
            fps,
            stride = this.stride,
            slice = this.slice,
            "hardware encoder opened (MediaCodec)"
        );
        Ok(this)
    }

    /// Queue one composited RGBA frame and collect every access unit the
    /// codec produced along the way (zero or more — see `crate::encode`).
    pub fn encode(&mut self, rgba: &[u8], pts_us: i64) -> Result<Vec<EncodedAu>> {
        if self.eos_signaled {
            return Err(anyhow!(
                "hw encoder is past end of stream; flush() already called"
            ));
        }
        let expected = self.width * self.height * 4;
        if rgba.len() < expected as usize {
            return Err(anyhow!(
                "RGBA buffer too small: expected {expected}, got {}",
                rgba.len()
            ));
        }
        let mut outs = Vec::new();

        // Anything already produced before this input.
        self.poll_outputs(&mut outs, 0)?;

        let (w, h, stride, slice, semi) = (
            self.width as usize,
            self.height as usize,
            self.stride,
            self.slice,
            self.semi,
        );
        self.queue_input(&mut outs, pts_us, |dst| {
            let t = Instant::now();
            rgba_to_yuv(rgba, w, h, stride, slice, semi, dst);
            t.elapsed()
        })?;

        self.poll_outputs(&mut outs, 0)?;
        Ok(outs)
    }

    /// Queue one frame still in its decoded YUV form and collect every
    /// access unit the codec produced along the way — the hardware
    /// decoder's native pairing: the pipeline composited the lyric band in
    /// place, the rest of the picture is the decoder's own bytes, and this
    /// copies the planes into the codec's input buffer **without any
    /// colour conversion** (a row-wise copy in [`copy_yuv420_into`]; a
    /// layout-family flip between decoder and encoder is repacked
    /// cell-exactly).
    pub fn encode_yuv(&mut self, frame: &Yuv420, pts_us: i64) -> Result<Vec<EncodedAu>> {
        if self.eos_signaled {
            return Err(anyhow!(
                "hw encoder is past end of stream; flush() already called"
            ));
        }
        if frame.width != self.width || frame.height != self.height {
            return Err(anyhow!(
                "YUV frame is {}x{} but the encoder is {}x{}",
                frame.width,
                frame.height,
                self.width,
                self.height
            ));
        }
        let mut outs = Vec::new();
        self.poll_outputs(&mut outs, 0)?;
        let (w, h, stride, slice, semi) = (
            self.width as usize,
            self.height as usize,
            self.stride,
            self.slice,
            self.semi,
        );
        self.queue_input(&mut outs, pts_us, |dst| {
            let t = Instant::now();
            copy_yuv420_into(frame, w, h, stride, slice, semi, dst);
            t.elapsed()
        })?;
        self.poll_outputs(&mut outs, 0)?;
        Ok(outs)
    }

    /// The input half of one `encode`/`encode_yuv` call: dequeue an input
    /// buffer (draining outputs when the pool is full — that is what frees
    /// inputs), hand it to `fill`, queue it. `fill` returns how long it
    /// spent preparing the bytes, attributed to `convert_nanos` (the
    /// encoder half of the seam's colour-preparation split). Runs at most
    /// once — the iteration that obtains a buffer queues and breaks.
    fn queue_input(
        &mut self,
        outs: &mut Vec<EncodedAu>,
        pts_us: i64,
        fill: impl FnOnce(&mut [u8]) -> Duration,
    ) -> Result<()> {
        let mut fill = Some(fill);
        let frame_bytes = self.stride * self.slice * 3 / 2;
        let deadline = Instant::now() + IO_DEADLINE;
        loop {
            let idx = unsafe { ffi::AMediaCodec_dequeueInputBuffer(self.codec, 0) };
            if idx >= 0 {
                let mut cap: usize = 0;
                let buf =
                    unsafe { ffi::AMediaCodec_getInputBuffer(self.codec, idx as usize, &mut cap) };
                if buf.is_null() || frame_bytes > cap {
                    return Err(anyhow!(
                        "hw encoder input buffer {idx}: needs {frame_bytes}, cap {cap}, null={}",
                        buf.is_null()
                    ));
                }
                // SAFETY: cap checked; fill writes directly into the codec's
                // buffer (zero-copy write), released at queueInputBuffer.
                let dst = unsafe { std::slice::from_raw_parts_mut(buf, frame_bytes) };
                let fill = fill.take().expect("queue_input fills at most once");
                self.convert_nanos += fill(dst).as_nanos() as u64;
                unsafe {
                    status(
                        ffi::AMediaCodec_queueInputBuffer(
                            self.codec,
                            idx as usize,
                            0,
                            frame_bytes,
                            pts_us.max(0) as u64,
                            0,
                        ),
                        "encoder queue input",
                    )?;
                }
                self.last_pts_us = pts_us;
                break;
            }
            if idx < INFO_TRY_AGAIN_LATER as isize {
                return Err(anyhow!("dequeueInputBuffer failed: {idx}"));
            }
            self.poll_outputs(outs, 10_000)?;
            if Instant::now() >= deadline {
                return Err(anyhow!(
                    "hw encoder offered no input buffer within {IO_DEADLINE:?}"
                ));
            }
        }
        Ok(())
    }

    /// Monotonic nanoseconds spent in pure RGBA→NV12 conversion since
    /// construction — the encoder half of the seam's colour-conversion split
    /// ([`HwDecoder::convert_ns`] documents why, for requirement 5's tuning
    /// lever). Callers tracking deltas reset on a rebuild.
    pub fn convert_ns(&self) -> u64 {
        self.convert_nanos
    }

    /// Signal end of input and collect the encoder's buffered frames —
    /// its `latency` frames plus any straggler. The last segment is
    /// missing them otherwise (requirement 1's final display).
    ///
    /// This encoder takes **byte input** (`queueInputBuffer`), so EOS is a
    /// zero-size input buffer with the EOS flag — the same idiom as the
    /// decoder's `drain`. `AMediaCodec_signalEndOfInputStream` is the
    /// *surface*-input API; calling it in buffer mode returns
    /// `AMEDIA_ERROR_INVALID_OPERATION` (measured on the phone: −10005).
    pub fn flush(&mut self) -> Result<Vec<EncodedAu>> {
        let mut outs = Vec::new();
        if !self.eos_signaled {
            let deadline = Instant::now() + IO_DEADLINE;
            loop {
                let idx = unsafe { ffi::AMediaCodec_dequeueInputBuffer(self.codec, 0) };
                if idx >= 0 {
                    unsafe {
                        status(
                            ffi::AMediaCodec_queueInputBuffer(
                                self.codec,
                                idx as usize,
                                0,
                                0,
                                self.last_pts_us.max(0) as u64,
                                BUFFER_FLAG_END_OF_STREAM,
                            ),
                            "encoder queue EOS",
                        )?;
                    }
                    self.eos_signaled = true;
                    break;
                }
                if idx < INFO_TRY_AGAIN_LATER as isize {
                    return Err(anyhow!("dequeueInputBuffer for EOS failed: {idx}"));
                }
                self.poll_outputs(&mut outs, 10_000)?;
                if Instant::now() >= deadline {
                    return Err(anyhow!(
                        "hw encoder refused an EOS input buffer within {IO_DEADLINE:?}"
                    ));
                }
            }
        }
        let deadline = Instant::now() + IO_DEADLINE;
        while !self.eos_seen && Instant::now() < deadline {
            self.poll_outputs(&mut outs, 100_000)?;
        }
        if !self.eos_seen {
            return Err(anyhow!(
                "hw encoder did not reach end of stream within {IO_DEADLINE:?}"
            ));
        }
        Ok(outs)
    }

    /// Drain ready outputs into `outs`, honoring `timeout_us` on the first
    /// dequeue only.
    fn poll_outputs(&mut self, outs: &mut Vec<EncodedAu>, timeout_us: i64) -> Result<()> {
        let mut timeout = timeout_us;
        loop {
            let mut info = ffi::AMediaCodecBufferInfo {
                offset: 0,
                size: 0,
                presentationTimeUs: 0,
                flags: 0,
            };
            let oi =
                unsafe { ffi::AMediaCodec_dequeueOutputBuffer(self.codec, &mut info, timeout) };
            timeout = 0;
            match oi {
                INFO_OUTPUT_FORMAT_CHANGED | INFO_OUTPUT_BUFFERS_CHANGED => continue,
                INFO_TRY_AGAIN_LATER => return Ok(()),
                idx if idx >= 0 => {
                    let result = self.take_output(idx as usize, &info, outs);
                    unsafe {
                        ffi::AMediaCodec_releaseOutputBuffer(self.codec, idx as usize, false);
                    }
                    if info.flags & BUFFER_FLAG_END_OF_STREAM != 0 {
                        self.eos_seen = true;
                    }
                    result?;
                }
                other => return Err(anyhow!("encoder dequeueOutputBuffer failed: {other}")),
            }
        }
    }

    /// Copy one output AU out (before release) and classify it:
    /// config → stash, key → ensure SPS/PPS in-band, else → plain AU.
    fn take_output(
        &mut self,
        idx: usize,
        info: &ffi::AMediaCodecBufferInfo,
        outs: &mut Vec<EncodedAu>,
    ) -> Result<()> {
        if info.size <= 0 {
            return Ok(());
        }
        let mut cap: usize = 0;
        let buf = unsafe { ffi::AMediaCodec_getOutputBuffer(self.codec, idx, &mut cap) };
        if buf.is_null() {
            return Err(anyhow!("hw encoder output buffer {idx} is null"));
        }
        let (offset, size) = (info.offset as usize, info.size as usize);
        if offset.saturating_add(size) > cap {
            return Err(anyhow!(
                "hw output range {offset}+{size} exceeds buffer cap {cap}"
            ));
        }
        // SAFETY: bounds checked; valid until releaseOutputBuffer below.
        let data = unsafe { std::slice::from_raw_parts(buf.add(offset), size) };

        let key = info.flags & BUFFER_FLAG_KEY_FRAME != 0;
        let config = info.flags & BUFFER_FLAG_CODEC_CONFIG != 0;
        if config && !key {
            // Parameter sets on their own: stash for later, never mux —
            // a config PES ahead of the PAT/PMT is dropped by strict
            // players (see struct docs).
            self.header.clear();
            self.header.extend_from_slice(data);
            return Ok(());
        }

        let has_sps = nal::split_annexb(data).iter().any(|n| nal::is_sps(n));
        let data = if key && !has_sps {
            if self.header.is_empty() {
                return Err(anyhow!(
                    "hw encoder emitted a keyframe with no SPS/PPS and sent no config buffer; \
                     the stream would be undecodable"
                ));
            }
            // Guarantee: every keyframe carries the parameter sets, so any
            // segment (any join point) is independently enterable.
            let mut merged = self.header.clone();
            merged.extend_from_slice(data);
            merged
        } else {
            data.to_vec()
        };
        outs.push(EncodedAu {
            data,
            is_keyframe: key,
            pts_us: info.presentationTimeUs,
        });
        Ok(())
    }
}

impl Drop for HwEncoder {
    fn drop(&mut self) {
        unsafe {
            if self.started {
                let _ = ffi::AMediaCodec_stop(self.codec);
            }
            if !self.codec.is_null() {
                let _ = ffi::AMediaCodec_delete(self.codec);
            }
        }
    }
}
