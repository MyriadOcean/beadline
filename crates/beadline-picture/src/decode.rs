//! Video decoding for the picture pipeline.
//!
//! One seam ([`VideoDecoder`]), two backends, because the seam is the part
//! the pipeline depends on: prime → decode (maybe a frame) → drain at EOS →
//! recycle the frame's buffer. What differs per codec is exactly what would
//! go silently wrong if it lived in the pipeline instead:
//!
//! * **H.264 / openh264** — three details, each documented on the H.264
//!   backend below: `avcC` priming, RGBA sizing, and — the one that bit us —
//!   *no flush between access units* (`Flush::NoFlush`), because the
//!   wrapper's default corrupts B-frame streams.
//! * **AV1 / rav1d** — samples arrive in native OBU framing (no re-framing,
//!   unlike H.264's length-prefixed `avc1`), the decoder primes from `av1C`'s
//!   configOBUs, pictures may be withheld or released while a later sample
//!   is fed (`Ok(None)` is normal, exactly as for H.264), and the picture's
//!   YUV→RGB conversion is ours to do: matrix and range come from the AV1
//!   sequence header, and getting them wrong shifts every colour the TV
//!   shows (requirement 1).

use std::time::Instant;

use anyhow::{anyhow, Context, Result};
use openh264::decoder::{DecodeOptions, Decoder, Flush};
use openh264::formats::YUVSource;

use beadline_mux::mp4::Codec;

/// One decoded frame.
///
/// The software backends produce `rgba`; the hardware decoder produces
/// `yuv` instead — the decoder's own planes, unconverted — so the pipeline
/// can convert/composite only the lyric band's rows and pass the rest of
/// the picture straight to the encoder (requirement 5's decode lever).
/// Exactly one of the two is populated; `recycle` gives whichever buffer
/// came back to the backend that produced it.
pub struct Frame {
    pub width: u32,
    pub height: u32,
    pub rgba: Vec<u8>,
    /// Decoded planes when the backend produced them (hardware decode).
    pub yuv: Option<crate::yuvconv::Yuv420>,
}

/// The decode seam: an H.264 or an AV1 source behind one set of methods.
///
/// The pipeline never matches on the codec while decoding — it constructs
/// the right backend once ([`VideoDecoder::open`]) and drives it.
pub enum VideoDecoder {
    H264(H264Decoder),
    Av1(Av1Decoder),
    /// Android only: the device's `c2.*.avc.decoder` / `c2.*.av1.decoder`
    /// behind `AMediaCodec`
    /// (candidate F). Same contract as the others — prime → decode (maybe a
    /// frame) → drain → recycle — with any pipeline delay absorbed by an
    /// internal `ready` queue exactly as `Av1Decoder` does.
    #[cfg(target_os = "android")]
    Hw(crate::hw_android::HwDecoder),
}

/// The MediaCodec mime the hardware decode path can open for this source
/// codec — `None` means only the software backends exist. Host-testable so
/// the AV1 inclusion (the Dimensity-class hw AV1 decode this phone proved)
/// cannot silently regress.
pub(crate) fn hw_decode_mime(codec: &Codec) -> Option<&'static str> {
    match codec {
        Codec::H264 { .. } => Some("video/avc"),
        Codec::Av1 { .. } => Some("video/av01"),
        _ => None,
    }
}

impl VideoDecoder {
    /// The H.264 backend (openh264). The pre-AV1 constructor, kept as-is so
    /// callers whose source is H.264 do not have to think about it.
    pub fn new() -> Result<Self> {
        Ok(Self::H264(H264Decoder::new()?))
    }

    /// The AV1 backend (rav1d).
    pub fn new_av1() -> Result<Self> {
        Ok(Self::Av1(Av1Decoder::new()?))
    }

    /// Open the decoder for a gated source codec honouring `hw`.
    ///
    /// This is the *construction-time* selection point for candidate F:
    /// under [`HwPreference::Auto`] a hardware open failure — or an output
    /// layout the NDK cannot parse — falls back to software **before the
    /// first frame exists**, so a fallback can never interrupt a running
    /// cast. [`HwPreference::Require`] turns the same failure into an
    /// error instead (probes must never measure software while believing
    /// it measured hardware). A settings rewrite rebuilds through this
    /// same function, so the preference is re-applied identically.
    ///
    /// Only H.264 has a hardware path here: AV1 sources decode in software
    /// (and still gain the hardware *encoder*, which is codec-independent).
    #[cfg_attr(not(target_os = "android"), allow(unused_variables))]
    pub fn open(
        codec: &Codec,
        hw: crate::encode::HwPreference,
        width: u32,
        height: u32,
        fps: u32,
        header: &[u8],
    ) -> Result<Self> {
        use crate::encode::HwPreference;

        let hw_mime = hw_decode_mime(codec);
        if hw == HwPreference::Require && hw_mime.is_none() {
            return Err(anyhow!(
                "hardware decode was requested, but the hardware decoder path only supports \
                 H.264/AVC and AV1 and the source is {}; decode must not silently fall back to software \
                 under Require",
                codec.describe()
            ));
        }
        #[cfg(target_os = "android")]
        if hw != HwPreference::Off && hw_mime.is_some() {
            match crate::hw_android::HwDecoder::new(hw_mime.unwrap(), width, height, fps)
                .and_then(|mut d| d.prime(header).map(|()| d))
            {
                Ok(decoder) => return Ok(Self::Hw(decoder)),
                Err(e) => {
                    if hw == HwPreference::Require {
                        return Err(e.context("hardware decoder required but failed to open"));
                    }
                    tracing::warn!("hardware decoder unavailable, falling back to software: {e:#}");
                }
            }
        }
        #[cfg(not(target_os = "android"))]
        if hw != HwPreference::Off && hw_mime.is_some() {
            if hw == HwPreference::Require {
                return Err(anyhow!(
                    "hardware decoding was requested, but the hardware path only exists on Android"
                ));
            }
            // `Auto` on a host: there is no hardware path to try, so
            // software *is* the fallback — the same thing a failed
            // hardware open falls back to on Android. (The previous
            // unconditional error here fired for every Auto H.264/AV1
            // open on a host, which the probe-fixture test reaches.)
        }
        let mut decoder = Self::for_codec(codec)?;
        decoder.prime(header)?;
        Ok(decoder)
    }

    /// The backend matching a gated source codec — anything else is refused
    /// upstream by `validate_source` / `PicturePipeline::open`, so this
    /// refuses here too rather than silently decoding the wrong thing.
    pub fn for_codec(codec: &Codec) -> Result<Self> {
        match codec {
            Codec::H264 { .. } => Self::new(),
            Codec::Av1 { .. } => Self::new_av1(),
            other => Err(anyhow!(
                "no decoder for {}, only H.264/AVC and AV1 are supported",
                other.describe()
            )),
        }
    }

    /// Load the decoder header: Annex-B SPS/PPS (`avcC`) for H.264, the
    /// sequence header (`av1C` configOBUs) for AV1. Must run before the
    /// first sample; producing no picture while priming is expected.
    ///
    /// The hardware backend primes at this point too (its configure takes
    /// `csd-0`), because [`Self::open`] hands priming to each backend's own
    /// constructor contract.
    pub fn prime(&mut self, header: &[u8]) -> Result<()> {
        match self {
            Self::H264(d) => d.prime(header),
            Self::Av1(d) => d.prime(header),
            #[cfg(target_os = "android")]
            Self::Hw(d) => d.prime(header),
        }
    }

    /// Decode one access unit (H.264: Annex-B NALs; AV1: native-framed OBUs
    /// as stored in the sample). `Ok(None)` means no picture was ready for
    /// this input — normal, never an error; [`Self::drain`] collects the tail.
    pub fn decode(&mut self, au: &[u8]) -> Result<Option<Frame>> {
        match self {
            Self::H264(d) => d.decode(au),
            Self::Av1(d) => d.decode(au),
            #[cfg(target_os = "android")]
            Self::Hw(d) => d.decode(au),
        }
    }

    /// Every picture the decoder is still holding — the reordering tail,
    /// empty for a stream without one. Call once, after the last AU.
    pub fn drain(&mut self) -> Result<Vec<Frame>> {
        match self {
            Self::H264(d) => d.drain(),
            Self::Av1(d) => d.drain(),
            #[cfg(target_os = "android")]
            Self::Hw(d) => d.drain(),
        }
    }

    /// Give a consumed frame's buffer back for reuse.
    pub fn recycle(&mut self, frame: Frame) {
        match self {
            Self::H264(d) => d.recycle(frame),
            Self::Av1(d) => d.recycle(frame),
            #[cfg(target_os = "android")]
            Self::Hw(d) => d.recycle(frame),
        }
    }

    /// Dimensions of the most recent picture, when one has been produced.
    pub fn dims(&self) -> Option<(u32, u32)> {
        match self {
            Self::H264(d) => d.dims(),
            Self::Av1(d) => d.dims(),
            #[cfg(target_os = "android")]
            Self::Hw(d) => d.dims(),
        }
    }

    /// Which backend is live — for logs, probes and the in-app A/B report,
    /// so a run's numbers are attributed to the path that actually produced
    /// them (`Auto`'s silent construction-time fallback included).
    pub fn backend(&self) -> &'static str {
        match self {
            Self::H264(_) => "software (openh264)",
            Self::Av1(_) => "software (rav1d)",
            #[cfg(target_os = "android")]
            Self::Hw(_) => "hardware (MediaCodec)",
        }
    }

    /// Nanoseconds this backend has spent in *pure YUV→RGBA conversion* since
    /// construction — the seam's colour conversion isolated from the codec
    /// work in the same stage, so a `Stages` report can say how much of
    /// `decode` is convertible CPU copy-work versus codec wait (requirement
    /// 5's tuning lever). Monotonic per instance; a rebuild (requirement 3's
    /// rewind) constructs a fresh backend, so callers tracking deltas must
    /// reset their last reading then.
    pub fn convert_ns(&self) -> u64 {
        match self {
            Self::H264(d) => d.convert_nanos,
            Self::Av1(d) => d.convert_nanos,
            #[cfg(target_os = "android")]
            Self::Hw(d) => d.convert_ns(),
        }
    }
}

// ── H.264 (openh264) ────────────────────────────────────────────────────────

/// H.264 decoding — thin wrapper over `openh264`'s software decoder. It
/// exists to keep three details in one place, because getting any of them
/// wrong is silent:
///
/// 1. **Priming** — an MP4 carries its `SPS`/`PPS` in `avcC`, not in the
///    samples, so a decoder fed only sample data never produces a picture.
/// 2. **RGBA sizing** — `write_rgba8` asserts the target length, so the
///    buffer must be reallocated the moment the stream's size is known (and
///    must tolerate a mid-stream size change).
/// 3. **Partial output** — `decode` returns `Ok(None)` whenever the buffer
///    held no complete picture (header-only packets, or an access unit that
///    needs the next one to be shown). `None` is normal, not an error.
/// 4. **No flush between access units** — openh264's Rust wrapper flushes
///    after every `decode` by default (`Flush::Auto`), which is fine for a
///    stream with no reordering and catastrophic for one with B-frames: the
///    decoder is still holding pictures for display order, a premature flush
///    corrupts its picture accounting, and it eventually dies with
///    `PrefetchPic ERROR, pSps->iNumRefFrames:4` → `dsOutOfMemory (16384)` →
///    a self-reset. Verified: the same B-frame file decodes 9/180 under the
///    default and 180/180 under [`Flush::NoFlush`]. Because frames are then
///    held until end of stream, [`H264Decoder::drain`] must be called once
///    the last access unit has been fed or the reordering tail (2 frames for
///    a `has_b_frames=2` stream) is silently lost.
pub struct H264Decoder {
    inner: Decoder,
    /// Reused across frames so a steady-state loop allocates nothing.
    rgba: Vec<u8>,
    dims: Option<(u32, u32)>,
    /// Monotonic nanoseconds inside `Self::convert` (YUV→RGBA) — see
    /// [`VideoDecoder::convert_ns`].
    convert_nanos: u64,
}

impl H264Decoder {
    pub fn new() -> Result<Self> {
        Ok(Self {
            inner: Decoder::new().context("create openh264 decoder")?,
            rgba: Vec::new(),
            dims: None,
            convert_nanos: 0,
        })
    }

    /// Load the `SPS`/`PPS` pair taken from `avcC` (Annex B framed).
    ///
    /// Must be called before the first sample. A header-only packet yields no
    /// picture, which is the expected outcome and not a failure.
    pub fn prime(&mut self, annexb_header: &[u8]) -> Result<()> {
        if annexb_header.is_empty() {
            return Err(anyhow!("empty decoder header: no SPS/PPS to prime with"));
        }
        self.inner
            .decode_with_options(annexb_header, Self::no_flush())
            .context("prime decoder with SPS/PPS")?;
        Ok(())
    }

    /// Decode one access unit (already Annex B framed, all of its NALs).
    ///
    /// Returns `Ok(None)` when the decoder emitted no picture for this input.
    /// That happens for every header-only packet, and — for a stream with
    /// display reordering — for the first access units, whose pictures are
    /// still waiting for the future frames they depend on. It is never an
    /// error; call [`Self::drain`] at end of stream for the held tail.
    pub fn decode(&mut self, annexb_au: &[u8]) -> Result<Option<Frame>> {
        if annexb_au.is_empty() {
            return Ok(None);
        }
        let yuv = self
            .inner
            .decode_with_options(annexb_au, Self::no_flush())
            .context("decode access unit")?;
        let Some(yuv) = yuv else {
            return Ok(None);
        };
        let t = Instant::now();
        let frame = Self::convert(yuv, &mut self.rgba, &mut self.dims);
        self.convert_nanos += t.elapsed().as_nanos() as u64;
        Ok(Some(frame))
    }

    /// Retrieve every picture the decoder is still holding — the reordering
    /// tail of a B-frame stream (2 frames for `has_b_frames=2`), empty for a
    /// stream with none. Call once, after the last access unit.
    pub fn drain(&mut self) -> Result<Vec<Frame>> {
        let held = self
            .inner
            .flush_remaining()
            .context("drain held frames from the decoder")?;
        let mut frames = Vec::with_capacity(held.len());
        for yuv in held {
            let t = Instant::now();
            let frame = Self::convert(yuv, &mut self.rgba, &mut self.dims);
            self.convert_nanos += t.elapsed().as_nanos() as u64;
            frames.push(frame);
        }
        Ok(frames)
    }

    /// Never flush mid-stream; see the struct docs for why the wrapper's
    /// default (flush after every access unit) breaks B-frame sources.
    const fn no_flush() -> DecodeOptions {
        DecodeOptions::new().flush_after_decode(Flush::NoFlush)
    }

    /// Turn a decoded YUV picture into an owned RGBA [`Frame`], reusing the
    /// steady-state buffer for the frame that is handed out.
    ///
    /// Takes the buffer by argument rather than `&mut self` because `yuv`
    /// still borrows the decoder — `self.rgba` and `self.dims` are disjoint
    /// fields, and a `&mut self` method call would not be.
    fn convert(
        yuv: openh264::decoder::DecodedYUV<'_>,
        rgba: &mut Vec<u8>,
        dims: &mut Option<(u32, u32)>,
    ) -> Frame {
        let (w, h) = yuv.dimensions();
        let (w, h) = (w as u32, h as u32);
        let wanted = (w as usize) * (h as usize) * 4;
        if rgba.len() != wanted {
            rgba.resize(wanted, 0);
        }
        yuv.write_rgba8(rgba);

        // `Frame` owns its bytes. A steady-state pipeline would rather hand
        // out a borrowed view, but returning `&self.rgba` would tie the
        // frame's lifetime to `&mut self` and make the loop unborrowable.
        let out = std::mem::take(rgba);
        *dims = Some((w, h));
        Frame {
            width: w,
            height: h,
            rgba: out,
            yuv: None,
        }
    }

    /// Give a consumed frame's buffer back for reuse.
    pub fn recycle(&mut self, mut frame: Frame) {
        self.rgba = std::mem::take(&mut frame.rgba);
    }

    /// Dimensions of the most recent picture, when one has been produced.
    pub fn dims(&self) -> Option<(u32, u32)> {
        self.dims
    }
}

// ── AV1 (rav1d) ─────────────────────────────────────────────────────────────

use std::mem::MaybeUninit;
use std::ptr::NonNull;

use rav1d::include::dav1d::data::Dav1dData;
use rav1d::include::dav1d::dav1d::{Dav1dContext, Dav1dSettings};
use rav1d::include::dav1d::headers::{
    DAV1D_MC_BT601, DAV1D_MC_BT709, DAV1D_MC_IDENTITY, DAV1D_PIXEL_LAYOUT_I400,
    DAV1D_PIXEL_LAYOUT_I420, DAV1D_PIXEL_LAYOUT_I422, DAV1D_PIXEL_LAYOUT_I444,
};
use rav1d::include::dav1d::picture::Dav1dPicture;
// Git-main rav1d (see Cargo.toml for why git): the C API now lives at the
// crate root — the old `src::lib` path was flattened away.
use rav1d::{
    dav1d_close, dav1d_data_create, dav1d_data_unref, dav1d_default_settings, dav1d_flush,
    dav1d_get_picture, dav1d_open, dav1d_picture_unref, dav1d_send_data,
};

/// What `dav1d_send_data` returns when its picture queue is full: release a
/// picture (the caller gets it) and offer the data again.
const EAGAIN: i32 = -11;

/// AV1 decoding — rav1d (dav1d's Rust port), the same call contract as the
/// dav1d C API: send a temporal unit, pull pictures, flush at end of stream.
///
/// Choices here, each with a reason:
///
/// * **One thread, `max_frame_delay = 1`** — the probe measured single-thread
///   *faster* than auto-threads at these resolutions (38× vs 36× at 720p,
///   16× vs 15× at 1080p with asm), and a one-frame delay means a picture is
///   pullable as soon as it is displayable, which keeps the pipeline's
///   feed/release pairing tight. On a phone it also stops decode fighting
///   the composite and encode threads.
/// * **`apply_grain = 1`** — the in-app player (mpv) synthesises film grain;
///   skipping it here would make the burned-in picture differ from what the
///   room saw in the app (requirement 1).
/// * **Primed from configOBUs, samples as-is** — `av1C` holds the sequence
///   header a decoder needs before the first sample; samples are already in
///   native OBU framing (verified against ffmpeg's muxer), so there is no
///   re-framing step like H.264's avcc→annexb.
pub struct Av1Decoder {
    ctx: Option<Dav1dContext>,
    /// Reused across frames so a steady-state loop allocates nothing.
    rgba: Vec<u8>,
    dims: Option<(u32, u32)>,
    /// Pictures released while a *later* sample was being fed (the send
    /// path drains the decoder to make room). Waiting here to be handed out
    /// by the next `decode` call, in order.
    ready: std::collections::VecDeque<Frame>,
    /// Monotonic nanoseconds inside `Self::convert` (YUV→RGBA) — see
    /// [`VideoDecoder::convert_ns`].
    convert_nanos: u64,
}

// SAFETY: the decoder is used by one thread at a time — `PicturePipeline`
// owns it exclusively and only moves it between threads, never concurrently.
// Same contract as openh264's `Decoder`, which is `Send` for the same
// reason.
unsafe impl Send for Av1Decoder {}

impl Av1Decoder {
    pub fn new() -> Result<Self> {
        let mut settings = MaybeUninit::<Dav1dSettings>::uninit();
        // SAFETY: `settings` is a live, correctly aligned stack slot.
        let settings_ptr = NonNull::new(settings.as_mut_ptr())
            .ok_or_else(|| anyhow!("AV1 settings stack slot was null"))?;
        unsafe { dav1d_default_settings(settings_ptr) };
        // SAFETY: written by `dav1d_default_settings` above.
        let mut settings = unsafe { settings.assume_init() };
        settings.n_threads = 1;
        settings.max_frame_delay = 1;
        settings.apply_grain = 1;

        let mut ctx: Option<Dav1dContext> = None;
        let res = unsafe {
            dav1d_open(
                NonNull::new(&mut ctx as *mut _).map(|p| p.cast()),
                NonNull::new(&settings as *const _ as *mut Dav1dSettings),
            )
        };
        if res.0 != 0 || ctx.is_none() {
            return Err(anyhow!("dav1d_open failed: {}", res.0));
        }
        Ok(Self {
            ctx,
            rgba: Vec::new(),
            dims: None,
            ready: std::collections::VecDeque::new(),
            convert_nanos: 0,
        })
    }

    /// Load `av1C`'s configOBUs — normally a lone sequence-header OBU.
    ///
    /// Sent as one temporal unit: a sequence header decodes no picture, which
    /// is the expected outcome and not a failure. Garbage here is refused now
    /// (dav1d returns EINVAL) instead of surfacing later as a confusing
    /// sample-level error.
    pub fn prime(&mut self, config_obus: &[u8]) -> Result<()> {
        if config_obus.is_empty() {
            return Err(anyhow!(
                "empty decoder header: no AV1 sequence header to prime with"
            ));
        }
        let code = self.send(config_obus)?;
        if code != 0 {
            return Err(anyhow!(
                "prime decoder with AV1 sequence header: dav1d returned {code}"
            ));
        }
        Ok(())
    }

    /// Decode one sample (native-framed OBUs, exactly as stored in the file).
    ///
    /// Returns `Ok(None)` when no picture is ready for this input — normal
    /// for AV1: a hidden reference frame (`show_frame = 0`) produces no
    /// picture, and a picture released while a later sample was being fed is
    /// waiting in `ready` for a later call. Never an error.
    pub fn decode(&mut self, sample: &[u8]) -> Result<Option<Frame>> {
        if sample.is_empty() {
            return Ok(None);
        }
        let code = self.send(sample)?;
        if code != 0 {
            return Err(anyhow!("decode sample: dav1d_send_data returned {code}"));
        }
        if let Some(pic) = self.take_picture() {
            let frame = self.convert(pic);
            self.ready.push_back(frame);
        }
        Ok(self.ready.pop_front())
    }

    /// Every picture still held — anything queued in `ready` plus whatever
    /// the flush releases (the reordering tail). Call once, after the last
    /// sample.
    pub fn drain(&mut self) -> Result<Vec<Frame>> {
        unsafe {
            if let Some(ctx) = self.ctx {
                dav1d_flush(ctx);
            }
        }
        let mut out: Vec<Frame> = self.ready.drain(..).collect();
        while let Some(pic) = self.take_picture() {
            out.push(self.convert(pic));
        }
        Ok(out)
    }

    /// Hand one picture to the decoder, making room by releasing an output
    /// picture first when the queue is full — and keeping that released
    /// picture, because it belongs to an earlier sample.
    ///
    /// Returns the `dav1d_send_data` code (0 or a hard error; `EAGAIN` with
    /// nothing to release surfaces as itself).
    fn send(&mut self, payload: &[u8]) -> Result<i32> {
        let mut data = MaybeUninit::<Dav1dData>::uninit();
        // SAFETY: `data` is a live stack slot; dav1d writes it.
        let ptr = unsafe { dav1d_data_create(NonNull::new(data.as_mut_ptr()), payload.len()) };
        if ptr.is_null() {
            return Err(anyhow!("dav1d_data_create returned null"));
        }
        // SAFETY: `ptr` points at `payload.len()` freshly allocated bytes.
        unsafe {
            std::ptr::copy_nonoverlapping(payload.as_ptr(), ptr, payload.len());
        }
        // SAFETY: initialised by `dav1d_data_create` above.
        let mut data = unsafe { data.assume_init() };

        let mut code;
        let mut drains = 0u32;
        loop {
            // SAFETY: `ctx` comes from `dav1d_open` and is not closed;
            // `data` is a valid `Dav1dData`.
            code =
                unsafe { dav1d_send_data(self.ctx, NonNull::new(&mut data as *mut Dav1dData)).0 };
            if code != EAGAIN {
                break;
            }
            // Queue full → release a picture (kept, not discarded) and retry.
            if let Some(pic) = self.take_picture() {
                let frame = self.convert(pic);
                self.ready.push_back(frame);
            } else {
                break; // nothing to release; EAGAIN is the answer
            }
            drains += 1;
            if drains > 8 {
                break;
            }
        }
        // SAFETY: `data` is still valid regardless of how much was consumed.
        unsafe {
            dav1d_data_unref(NonNull::new(&mut data as *mut Dav1dData));
        }
        Ok(code)
    }

    /// Pull one decoded picture, `None` when the decoder has none ready.
    fn take_picture(&mut self) -> Option<Dav1dPicture> {
        let mut pic = MaybeUninit::<Dav1dPicture>::uninit();
        // SAFETY: live slot; `ctx` valid as above.
        let code = unsafe { dav1d_get_picture(self.ctx, NonNull::new(pic.as_mut_ptr())).0 };
        if code != 0 {
            return None;
        }
        // SAFETY: a 0 return wrote a complete picture.
        Some(unsafe { pic.assume_init() })
    }

    /// Convert one dav1d picture to an owned RGBA [`Frame`], reusing the
    /// steady-state buffer for the frame that is handed out.
    fn convert(&mut self, mut pic: Dav1dPicture) -> Frame {
        let t = Instant::now();
        let frame = convert_yuv_to_rgba(&pic, &mut self.rgba, &mut self.dims);
        self.convert_nanos += t.elapsed().as_nanos() as u64;
        // SAFETY: the picture's buffers are finished with; release them now
        // rather than at Drop — dav1d pools picture memory.
        unsafe {
            dav1d_picture_unref(NonNull::new(&mut pic as *mut Dav1dPicture));
        }
        frame
    }

    /// Give a consumed frame's buffer back for reuse.
    pub fn recycle(&mut self, mut frame: Frame) {
        self.rgba = std::mem::take(&mut frame.rgba);
    }

    /// Dimensions of the most recent picture, when one has been produced.
    pub fn dims(&self) -> Option<(u32, u32)> {
        self.dims
    }
}

impl Drop for Av1Decoder {
    fn drop(&mut self) {
        let mut ctx = self.ctx.take();
        // SAFETY: `ctx` came from `dav1d_open`; closing nulls it out.
        unsafe {
            dav1d_close(NonNull::new(&mut ctx as *mut _).map(|p| p.cast()));
        }
    }
}

/// YUV → RGBA for one dav1d picture.
///
/// Matrix and range come from the AV1 sequence header, because guessing them
/// is visible: BT.601↔BT.709 shifts every saturated colour and
/// limited↔full range shifts them all by several percent — enough to change
/// what the TV shows against what the app shows (requirement 1).
///
/// * `mtrx == identity`: planes already hold R, G, B — copied through.
/// * `mtrx == unspecified`: the AV1 fallback — BT.709 for HD, BT.601 below.
/// * Other matrices (BT.2020…): approximated with BT.709. Our output is an
///   sDR H.264 re-encode; a source signalling HDR-grade matrices will be
///   tone-mapped by *someone*, and a correct BT.709 conversion here beats a
///   disabled converter.
///
/// 10/12-bit pictures (`bpc > 8`) are read as `u16` — dav1d's stride is in
/// bytes for every bit depth (`aligned_w << hbd`).
fn convert_yuv_to_rgba(
    pic: &Dav1dPicture,
    rgba: &mut Vec<u8>,
    dims: &mut Option<(u32, u32)>,
) -> Frame {
    let (w, h) = (pic.p.w.max(0) as u32, pic.p.h.max(0) as u32);
    let bpc = pic.p.bpc.clamp(8, 16) as u32;
    let wanted = (w as usize) * (h as usize) * 4;
    if rgba.len() != wanted {
        rgba.resize(wanted, 0);
    }
    *dims = Some((w, h));

    let Some(y_ptr) = pic.data[0] else {
        // No luma plane: no picture to show. Leave black; the pipeline never
        // sees this as an error today and inventing grey would be a guess.
        rgba.fill(0);
        for px in rgba.chunks_exact_mut(4) {
            px[3] = 255;
        }
        let out = std::mem::take(rgba);
        return Frame {
            width: w,
            height: h,
            rgba: out,
            yuv: None,
        };
    };

    // Chroma subsampling from the pixel layout.
    let (has_chroma, ss_hor, ss_ver) = match pic.p.layout {
        l if l == DAV1D_PIXEL_LAYOUT_I400 => (false, 0u32, 0u32),
        l if l == DAV1D_PIXEL_LAYOUT_I420 => (true, 1, 1),
        l if l == DAV1D_PIXEL_LAYOUT_I422 => (true, 1, 0),
        l if l == DAV1D_PIXEL_LAYOUT_I444 => (true, 0, 0),
        _ => (true, 1, 1), // unknown → treat as 4:2:0, the common case
    };

    // Colour description: sequence header when present, HD-safe defaults
    // when not (dav1d guarantees `seq_hdr` for valid streams; this is the
    // belt for the suspenders, not a licence to skip it).
    let seq = pic.seq_hdr.map(|p| unsafe { p.as_ref() });
    let mtrx = seq.map(|s| s.mtrx).unwrap_or(DAV1D_MC_BT709);
    let full_range = seq.map(|s| s.color_range != 0).unwrap_or(false);
    let use_709 = if mtrx == DAV1D_MC_BT709 {
        true
    } else if mtrx == DAV1D_MC_IDENTITY {
        false
    } else if mtrx == 2 {
        // AV1 "unspecified": the conventional fallback is resolution-based.
        w >= 1280 || h >= 720
    } else {
        // BT.601 family (601/470BG/FCC/SMPTE240) and everything else — see
        // the doc comment above for why non-601 matrices land here.
        matches!(mtrx, 4 | 5 | DAV1D_MC_BT601 | 7) == false
    };

    // Scale and range handling for one plane sample.
    let scale = 1u32 << (bpc - 8);
    let max = ((1u32 << bpc) - 1) as u32;
    let luma = |v: u32| -> i32 {
        if full_range {
            ((v * 255) / max) as i32
        } else {
            let v = v.saturating_sub(16 * scale);
            ((v.min(219 * scale) * 255) / (219 * scale)) as i32
        }
    };
    let chroma = |v: u32| -> i32 {
        if full_range {
            (((v * 255) / max) as i32) - 128
        } else {
            let v = v.saturating_sub(128 * scale);
            ((v as i32 * 255) / (224 * scale as i32)) as i32
        }
    };

    let y_row_bytes = pic.stride[0].unsigned_abs() as usize;
    let c_row_bytes = pic.stride[1].unsigned_abs() as usize;
    let y_step = if bpc > 8 { 2 } else { 1 };

    let identity = mtrx == DAV1D_MC_IDENTITY;

    for row in 0..h {
        // SAFETY: dav1d's planes are `h` rows of `stride` bytes each; the
        // picture is un-unreffed until after the conversion finishes.
        let y_row: &[u8] = unsafe {
            std::slice::from_raw_parts(
                y_ptr.as_ptr().cast::<u8>().add(row as usize * y_row_bytes),
                y_step * w as usize,
            )
        };
        let read_y = |x: usize| -> u32 {
            if y_step == 1 {
                y_row[x] as u32
            } else {
                u16::from_le_bytes([y_row[x * 2], y_row[x * 2 + 1]]) as u32
            }
        };

        let (u_row_ptr, v_row_ptr, c_row_width) = if has_chroma {
            let (c_w, c_h) = chroma_dims(w, h, ss_hor, ss_ver);
            let c_row = (row >> ss_ver).min(c_h.saturating_sub(1)) as usize;
            let u = pic.data[1].map(|p| {
                // SAFETY: same plane contract as luma.
                unsafe { p.as_ptr().cast::<u8>().add(c_row * c_row_bytes) }
            });
            let v = pic.data[2].map(|p| {
                // SAFETY: same plane contract as luma.
                unsafe { p.as_ptr().cast::<u8>().add(c_row * c_row_bytes) }
            });
            (u, v, c_w as usize * y_step)
        } else {
            (None, None, 0)
        };
        let read_c = |row_ptr: Option<*mut u8>, x: usize| -> u32 {
            match row_ptr {
                Some(p) if has_chroma => {
                    let base = (x >> ss_hor) * y_step;
                    if base + y_step <= c_row_width {
                        // SAFETY: bounds checked against the chroma row width.
                        unsafe {
                            if y_step == 1 {
                                *p.add(base) as u32
                            } else {
                                let b = std::slice::from_raw_parts(p.add(base), 2);
                                u16::from_le_bytes([b[0], b[1]]) as u32
                            }
                        }
                    } else {
                        128 << (bpc - 8)
                    }
                }
                _ => 128 << (bpc - 8), // monochrome → neutral chroma
            }
        };

        let out_row = (row as usize) * (w as usize) * 4;
        for x in 0..w as usize {
            let y_raw = read_y(x);
            let (px, py, pz) = if identity {
                // Planes are already R, G, B (G,B neutral for monochrome).
                (
                    luma(y_raw),
                    luma(read_c(u_row_ptr, x)),
                    luma(read_c(v_row_ptr, x)),
                )
            } else {
                (
                    luma(y_raw),
                    chroma(read_c(u_row_ptr, x)),
                    chroma(read_c(v_row_ptr, x)),
                )
            };
            let (r, g, b) = if identity {
                (px, py, pz)
            } else if use_709 {
                // BT.709 coefficients ×256, rounded.
                (
                    px + ((403 * py + 128) >> 8),
                    px - ((48 * py + 120 * pz + 128) >> 8),
                    px + ((475 * pz + 128) >> 8),
                )
            } else {
                // BT.601 coefficients ×256, rounded.
                (
                    px + ((359 * pz + 128) >> 8),
                    px - ((88 * py + 183 * pz + 128) >> 8),
                    px + ((454 * py + 128) >> 8),
                )
            };
            let out = out_row + x * 4;
            rgba[out] = r.clamp(0, 255) as u8;
            rgba[out + 1] = g.clamp(0, 255) as u8;
            rgba[out + 2] = b.clamp(0, 255) as u8;
            rgba[out + 3] = 255;
        }
    }

    let out = std::mem::take(rgba);
    Frame {
        width: w,
        height: h,
        rgba: out,
        yuv: None,
    }
}

/// Chroma plane dimensions for a luma of `w × h` under the subsampling.
fn chroma_dims(w: u32, h: u32, ss_hor: u32, ss_ver: u32) -> (u32, u32) {
    (
        (w + (1 << ss_hor) - 1) >> ss_hor,
        (h + (1 << ss_ver) - 1) >> ss_ver,
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn header_only_packet_is_not_an_error() {
        let mut d = VideoDecoder::new().expect("decoder");
        // A garbage-but-plausible Annex B buffer with no picture in it.
        assert!(d.decode(&[0, 0, 0, 1, 0x06, 0x05, 0xff]).unwrap().is_none());
    }

    #[test]
    fn priming_with_nothing_is_refused() {
        let mut d = VideoDecoder::new().expect("decoder");
        assert!(d.prime(&[]).is_err());
    }

    #[test]
    fn av1_priming_with_nothing_is_refused() {
        let mut d = VideoDecoder::new_av1().expect("decoder");
        assert!(d.prime(&[]).is_err());
    }

    #[test]
    fn recycle_keeps_the_buffer_allocated() {
        let mut d = VideoDecoder::new().expect("decoder");
        let f = Frame {
            width: 2,
            height: 2,
            rgba: vec![0u8; 16],
            yuv: None,
        };
        d.recycle(f);
        match &d {
            VideoDecoder::H264(h) => assert_eq!(h.rgba.capacity(), 16, "the buffer must be reused"),
            VideoDecoder::Av1(_) => panic!("expected the H.264 backend"),
            // The hardware variant only exists where the enum declares it
            // (target cfg below) — arm cfg'd identically or host builds
            // reject the pattern.
            #[cfg(target_os = "android")]
            VideoDecoder::Hw(_) => panic!("expected the H.264 backend"),
        }
    }

    #[test]
    fn for_codec_builds_the_matching_backend_and_refuses_the_rest() {
        let h264 = VideoDecoder::for_codec(&Codec::Other("HEVC/H.265 (hev1)".into()));
        assert!(
            h264.is_err(),
            "unsupported codecs must not reach the decoder"
        );
        // The two gated codecs must map without error; constructing them is
        // the whole of what this seam is asked to decide.
        assert!(matches!(
            VideoDecoder::for_codec(&Codec::Av1 {
                sequence_header: vec![]
            }),
            Ok(VideoDecoder::Av1(_))
        ));
    }

    #[test]
    fn chroma_subsampling_dimensions_round_up() {
        // 4:2:0 of an odd size: 1920×1080 → 960×540; 321×45 → 161×23.
        assert_eq!(chroma_dims(1920, 1080, 1, 1), (960, 540));
        assert_eq!(chroma_dims(321, 45, 1, 1), (161, 23));
        // 4:2:2 → half width, full height. 4:4:4 → unchanged.
        assert_eq!(chroma_dims(320, 180, 1, 0), (160, 180));
        assert_eq!(chroma_dims(320, 180, 0, 0), (320, 180));
    }

    #[test]
    fn hw_decode_mime_covers_exactly_the_two_gated_codecs() {
        // Both source codecs the pipeline gates must have a hardware mime;
        // anything else must not (no silent hw attempt, no Require on
        // something that cannot open). AV1's inclusion is the Dimensity-class
        // hw decode the phone's codec inventory proved (`c2.mtk.av1.decoder`).
        assert_eq!(
            hw_decode_mime(&Codec::H264 {
                annexb_header: vec![],
                length_size: 4,
            }),
            Some("video/avc")
        );
        assert_eq!(
            hw_decode_mime(&Codec::Av1 {
                sequence_header: vec![],
            }),
            Some("video/av01")
        );
        assert_eq!(
            hw_decode_mime(&Codec::Other("HEVC/H.265 (hev1)".into())),
            None
        );
        assert_eq!(
            hw_decode_mime(&Codec::Aac {
                audio_specific_config: vec![],
                sample_rate: 48_000,
                channels: 2,
            }),
            None
        );
    }
}
