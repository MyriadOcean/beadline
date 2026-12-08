//! `hw_survey` — **diagnostic only — not a deliverable.**
//!
//! Device-survey for the hardware (MediaCodec) cast path — candidate F —
//! via the NDK (`AMediaCodec` / `AMediaFormat`), answering, per device:
//!
//! 1. *Decoder* — does decoding our MP4 samples on hardware produce frames
//!    from an app process at all, and what does the output format disclose
//!    (`color-format`, `stride`, `slice-height`, colour standard/range)?
//!    The NDK has no Image/plane API (confirmed against `libmediandk.so`
//!    exports), so raw-buffer frame parsing is only possible when a plain
//!    planar/semi-planar layout is disclosed — otherwise F falls back to
//!    the software path.
//! 2. *Encoder* — does `c2.*.avc.encoder` configure for byte input (NV12 /
//!    I420 / flexible, int vs float `frame-rate`) or only for surface
//!    input, and do the access units come out Annex-B with SPS/PPS?
//!
//! Two entry contexts, and the difference matters: a standalone binary run
//! over `adb shell` never starts a binder threadpool (no ART), so Codec2's
//! one-way callbacks never arrive — the decoder wedges after a few inputs
//! and encoder configure dies. Inside the app process ART starts the pool,
//! so the in-app run (via `HwSurveyReceiver` + the JNI entry in
//! `ffi_beadline`) is the authoritative measurement; the shell run of the
//! same code is only a cross-check of the harness itself.
//!
//! Prints stream to stderr *and* are captured into the `String` that
//! [`run_survey`] returns (the in-app entry writes it to a report file).

use std::cell::RefCell;

use beadline_mux::mp4::{Codec, Mp4};
use ndk_sys as ffi;
use std::ffi::{CStr, CString};
use std::ptr;
use std::time::{Duration, Instant};

std::thread_local! {
    static REPORT: RefCell<String> = RefCell::new(String::new());
}

/// All survey output: line-accurate mirror of what goes to stderr.
macro_rules! say {
    ($($t:tt)*) => {{
        let _line = format!($($t)*);
        eprintln!("{_line}");
        REPORT.with(|r| {
            let mut r = r.borrow_mut();
            r.push_str(&_line);
            r.push('\n');
        });
    }};
}

/// Run the full survey and return the complete report. Streaming prints
/// happen on the way (stderr), so callers that only need the text can write
/// the return value to a file.
pub fn run_survey(source: &str, frames: usize, color_request: bool) -> String {
    REPORT.with(|r| r.borrow_mut().clear());
    run(source, frames, color_request);
    REPORT.with(|r| r.borrow_mut().clone())
}

// ABI-frozen NDK constants (see NdkMediaCodec.h's "do not change the
// value of constants" banner).
const INFO_TRY_AGAIN_LATER: isize = -1;
const INFO_OUTPUT_FORMAT_CHANGED: isize = -2;
const INFO_OUTPUT_BUFFERS_CHANGED: isize = -3;
const BUFFER_FLAG_KEY_FRAME: u32 = 1;
const BUFFER_FLAG_CODEC_CONFIG: u32 = 2;
const BUFFER_FLAG_END_OF_STREAM: u32 = 4;
const CONFIGURE_FLAG_ENCODE: u32 = 1;
/// `MediaCodec.COLOR_FormatYUV420SemiPlanar` — NV12.
const COLOR_FORMAT_YUV420_SEMI_PLANAR: i32 = 21;
/// `MediaCodec.COLOR_FormatYUV420Planar` — I420.
const COLOR_FORMAT_YUV420_PLANAR: i32 = 19;
/// `MediaCodec.COLOR_FormatYUV420Flexible`.
const COLOR_FORMAT_YUV420_FLEXIBLE: i32 = 0x7F420888;
/// `MediaCodec.COLOR_FormatSurface` — GPU surface input (what
/// `VirtualWindowPlugin` drives the encoder with).
const COLOR_FORMAT_SURFACE: i32 = 0x7F000789;

fn run(source: &str, frames: usize, color_request: bool) {
    // Never `process::exit` here: the in-app JNI entry runs inside the app
    // process — an exit would kill the app. Failures report and return.
    let mp4 = match Mp4::open(source) {
        Ok(m) => m,
        Err(e) => {
            say!("open {source}: {e}");
            return;
        }
    };
    let track = match mp4.video_track() {
        Some(t) => t,
        None => {
            say!("no video track in {source}");
            return;
        }
    };
    let mime = match mp4.video_codec() {
        Some(Codec::H264 { .. }) => "video/avc",
        Some(Codec::Av1 { .. }) => "video/av01",
        other => {
            say!(
                "video track is encoded with {}, which cannot be composited; only H.264/AVC \
                 and AV1 sources can be decoded, composited with the lyric layer and \
                 re-encoded for the TV, so this file cannot be cast",
                other
                    .map(|c| c.describe())
                    .unwrap_or_else(|| "nothing".into())
            );
            return;
        }
    };
    let header = mp4
        .video_header()
        .expect("gated codec carries a header")
        .to_vec();
    let (w, h, fps, pts_us) = {
        let t = &mp4.tracks[track];
        let fps = if t.fps > 1.0 && t.fps < 240.0 {
            t.fps.round() as u32
        } else {
            30
        };
        let pts: Vec<i64> = t
            .samples
            .iter()
            .map(|s| s.pts_us(t.timescale, t.pts_shift))
            .collect();
        (t.width, t.height, fps, pts)
    };
    let mut samples: Vec<Vec<u8>> = Vec::with_capacity(pts_us.len());
    for i in 0..pts_us.len() {
        match mp4.read_sample(track, i) {
            Ok(s) => samples.push(s),
            Err(e) => {
                say!("read sample {i}: {e:#}");
                return;
            }
        }
    }

    say!(
        "survey source: {source} ({mime}, {w}x{h} @{fps}fps, {} samples, header {} bytes)",
        samples.len(),
        header.len()
    );

    // D1: classic configure-csd (the shell run wedged here — binder
    // threadpool absent in a standalone process). D2: header as a
    // CODEC_CONFIG input buffer instead — if D1 works in-app this is just a
    // cross-check of the CSD delivery route. D3: request color-format=21 to
    // force plain NV12 output, which is what frame parsing needs.
    survey_decoder(
        mime,
        w,
        h,
        fps,
        &header,
        &samples,
        &pts_us,
        frames,
        None,
        CsdMode::Configure,
    );
    survey_decoder(
        mime,
        w,
        h,
        fps,
        &header,
        &samples,
        &pts_us,
        frames,
        None,
        CsdMode::InputFirst,
    );
    if color_request {
        survey_decoder(
            mime,
            w,
            h,
            fps,
            &header,
            &samples,
            &pts_us,
            frames,
            Some(COLOR_FORMAT_YUV420_SEMI_PLANAR),
            CsdMode::Configure,
        );
    }
    survey_encoder(w, h, fps);
    say!("hw_survey: done");
}

fn cstring(s: &str) -> CString {
    CString::new(s).expect("no NUL in format keys")
}

fn set_i32(f: *mut ffi::AMediaFormat, key: &str, v: i32) {
    unsafe {
        let k = cstring(key);
        ffi::AMediaFormat_setInt32(f, k.as_ptr(), v);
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

fn set_f32(f: *mut ffi::AMediaFormat, key: &str, v: f32) {
    unsafe {
        let k = cstring(key);
        ffi::AMediaFormat_setFloat(f, k.as_ptr(), v);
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

/// Print every key of `f` — `AMediaFormat_toString` is the full dump.
fn dump(f: *mut ffi::AMediaFormat, tag: &str) {
    unsafe {
        if f.is_null() {
            say!("  {tag}: <null format>");
            return;
        }
        let s = ffi::AMediaFormat_toString(f);
        if s.is_null() {
            say!("  {tag}: <toString null>");
        } else {
            say!("  {tag}: {}", CStr::from_ptr(s).to_string_lossy());
        }
    }
}

fn check(st: ffi::media_status_t, what: &str) {
    say!("  {what} -> status {}", st.0);
}

/// The concrete component (`c2.qti.avc.decoder`, `c2.android.avc.decoder`,
/// …) — decides whether a stall or odd format is hardware or the
/// software fallback codec.
unsafe fn print_name(codec: *mut ffi::AMediaCodec, tag: &str) {
    let mut name: *mut std::os::raw::c_char = std::ptr::null_mut();
    // SAFETY: the caller guarantees `codec` is a live AMediaCodec; `name` is
    // only read after a success status and a non-null check, and released
    // through the same codec.
    unsafe {
        if ffi::AMediaCodec_getName(codec, &mut name).0 == 0 && !name.is_null() {
            say!(
                "  {tag} component: {}",
                CStr::from_ptr(name).to_string_lossy()
            );
            ffi::AMediaCodec_releaseName(codec, name);
        }
    }
}

/// How the decoder is primed with SPS/PPS — both are legal MediaCodec.
#[derive(Debug, Clone, Copy)]
enum CsdMode {
    /// `csd-0` on the configure format (the classic path).
    Configure,
    /// Header queued as a `CODEC_CONFIG` input buffer before samples.
    InputFirst,
}

#[allow(clippy::too_many_arguments)]
fn survey_decoder(
    mime: &str,
    w: u32,
    h: u32,
    fps: u32,
    header: &[u8],
    samples: &[Vec<u8>],
    pts_us: &[i64],
    frames: usize,
    color_format: Option<i32>,
    csd: CsdMode,
) {
    let label = match (csd, color_format) {
        (CsdMode::Configure, None) => "decoder D1: csd via configure".to_string(),
        (CsdMode::InputFirst, None) => "decoder D2: csd via CODEC_CONFIG input".to_string(),
        (CsdMode::Configure, Some(cf)) => {
            format!("decoder D3: configure + request color-format={cf}")
        }
        (CsdMode::InputFirst, Some(cf)) => {
            format!("decoder D2': CODEC_CONFIG input + request color-format={cf}")
        }
    };
    say!("== {label} ==");
    let mime_c = cstring(mime);
    unsafe {
        let codec = ffi::AMediaCodec_createDecoderByType(mime_c.as_ptr());
        if codec.is_null() {
            say!("  create {mime} failed (no such decoder on this device)");
            return;
        }
        print_name(codec, "decoder");
        let fmt = ffi::AMediaFormat_new();
        set_str(fmt, "mime", mime);
        set_i32(fmt, "width", w as i32);
        set_i32(fmt, "height", h as i32);
        set_f32(fmt, "frame-rate", fps as f32);
        if matches!(csd, CsdMode::Configure) {
            set_buf(fmt, "csd-0", header);
        }
        if let Some(cf) = color_format {
            set_i32(fmt, "color-format", cf);
        }
        check(
            ffi::AMediaCodec_configure(codec, fmt, ptr::null_mut(), ptr::null_mut(), 0),
            "configure",
        );
        ffi::AMediaFormat_delete(fmt);
        check(ffi::AMediaCodec_start(codec), "start");

        let mut fed = 0usize;
        let mut got = 0usize;
        let mut inputs_done = false;
        let mut format_dumped = false;
        let t0 = Instant::now();
        let deadline = t0 + Duration::from_secs(10);
        let mut spins = 0usize;
        let mut last_beat = Instant::now();
        let mut input_errs = 0u32;
        let mut header_queued = matches!(csd, CsdMode::Configure);

        'outer: while Instant::now() < deadline && got < frames {
            spins += 1;
            if spins > 2_000_000 {
                say!("  ! spin budget exhausted");
                break;
            }
            if last_beat.elapsed() > Duration::from_secs(5) {
                say!(
                    "  ... t={:.1}s fed={fed} got={got}",
                    t0.elapsed().as_secs_f64()
                );
                last_beat = Instant::now();
            }
            // Fill every offered input buffer.
            while !inputs_done {
                let idx = ffi::AMediaCodec_dequeueInputBuffer(codec, 0);
                if idx == -1 {
                    break;
                }
                if idx < -1 {
                    if input_errs < 3 {
                        say!("  ! dequeueInputBuffer -> {idx}");
                        input_errs += 1;
                    }
                    break;
                }
                if !header_queued {
                    let mut cap: usize = 0;
                    let buf = ffi::AMediaCodec_getInputBuffer(codec, idx as usize, &mut cap);
                    if buf.is_null() || header.len() > cap {
                        say!("  ! header {} > cap {cap} or null buffer", header.len());
                        break 'outer;
                    }
                    std::ptr::copy_nonoverlapping(header.as_ptr(), buf, header.len());
                    let st = ffi::AMediaCodec_queueInputBuffer(
                        codec,
                        idx as usize,
                        0,
                        header.len(),
                        0,
                        BUFFER_FLAG_CODEC_CONFIG,
                    );
                    say!(
                        "  queued CODEC_CONFIG header ({} bytes) -> status {}",
                        header.len(),
                        st.0
                    );
                    header_queued = true;
                    continue;
                }
                if fed < samples.len() {
                    let mut cap: usize = 0;
                    let buf = ffi::AMediaCodec_getInputBuffer(codec, idx as usize, &mut cap);
                    if buf.is_null() {
                        say!("  ! input buffer {idx} null");
                        break 'outer;
                    }
                    let s = &samples[fed];
                    if s.len() > cap {
                        say!("  ! sample {fed} {} > input cap {cap}", s.len());
                        break 'outer;
                    }
                    std::ptr::copy_nonoverlapping(s.as_ptr(), buf, s.len());
                    let pts = pts_us[fed].max(0) as u64;
                    check(
                        ffi::AMediaCodec_queueInputBuffer(codec, idx as usize, 0, s.len(), pts, 0),
                        "queue input",
                    );
                    fed += 1;
                } else {
                    check(
                        ffi::AMediaCodec_queueInputBuffer(
                            codec,
                            idx as usize,
                            0,
                            0,
                            0,
                            BUFFER_FLAG_END_OF_STREAM,
                        ),
                        "queue EOS",
                    );
                    inputs_done = true;
                }
            }

            // Drain whatever is ready.
            loop {
                let mut info = ffi::AMediaCodecBufferInfo {
                    offset: 0,
                    size: 0,
                    presentationTimeUs: 0,
                    flags: 0,
                };
                let oi = ffi::AMediaCodec_dequeueOutputBuffer(codec, &mut info, 0);
                match oi {
                    INFO_OUTPUT_FORMAT_CHANGED => {
                        if !format_dumped {
                            dump(ffi::AMediaCodec_getOutputFormat(codec), "output-format");
                            format_dumped = true;
                        }
                    }
                    INFO_OUTPUT_BUFFERS_CHANGED => {}
                    INFO_TRY_AGAIN_LATER => break,
                    idx if idx >= 0 => {
                        if got == 0 {
                            dump(
                                ffi::AMediaCodec_getBufferFormat(codec, idx as usize),
                                "first-frame-buffer-format",
                            );
                            say!(
                                "  first frame: offset={} size={} pts_us={} flags={} (key={}, codec_config={}, eos={})",
                                info.offset,
                                info.size,
                                info.presentationTimeUs,
                                info.flags,
                                info.flags & BUFFER_FLAG_KEY_FRAME != 0,
                                info.flags & BUFFER_FLAG_CODEC_CONFIG != 0,
                                info.flags & BUFFER_FLAG_END_OF_STREAM != 0,
                            );
                        }
                        got += 1;
                        ffi::AMediaCodec_releaseOutputBuffer(codec, idx as usize, false);
                        if info.flags & BUFFER_FLAG_END_OF_STREAM != 0 {
                            break 'outer;
                        }
                        if got >= frames {
                            break 'outer;
                        }
                    }
                    other => {
                        say!("  ! dequeueOutput -> {other}");
                        break 'outer;
                    }
                }
            }
        }

        let wall = t0.elapsed().as_secs_f64();
        say!(
            "  decoded {} frames ({} samples fed) in {:.3}s -> {:.2} ms/frame",
            got,
            fed,
            wall,
            if got > 0 {
                wall * 1000.0 / got as f64
            } else {
                0.0
            }
        );
        ffi::AMediaCodec_stop(codec);
        ffi::AMediaCodec_delete(codec);
    }
}

fn survey_encoder(w: u32, h: u32, fps: u32) {
    // E0: configure-only probe with SURFACE input (no frames fed — nothing
    // would ever consume them without a GPU producer). It answers the exact
    // step every byte-input variant died at in the shell run: does this
    // process get `c2.*.avc.encoder` past CONFIGURING at all, the way
    // VirtualWindowPlugin's Kotlin path drives it?
    say!("== encoder variant E0: surface input (configure-only probe) ==");
    let surface_ok = survey_encoder_surface(w, h, fps, false, false);
    say!(
        "E0 surface configure: {}",
        if surface_ok { "OK" } else { "FAILED" }
    );
    // E0q: same probe with the MIUI VQ pre-seed (see E6 rationale). If the
    // plain probe fails and this passes, the surface path is usable too.
    say!("== encoder variant E0q: surface input + encoding-quality-level=1 ==");
    let surface_ql_ok = survey_encoder_surface(w, h, fps, true, false);
    say!(
        "E0q surface configure: {}",
        if surface_ql_ok { "OK" } else { "FAILED" }
    );
    // E0b: surface probe + hyphen-less `bitrate` key — the key that made the
    // byte path configure on the phone (MIUI's VQ shaping drops `bit-rate`
    // before CCodec, which hard-requires `bitrate` for video encoders). This
    // answers whether VirtualWindowPlugin's Kotlin encoder (sets only
    // KEY_BIT_RATE="bit-rate") would hit the same wall on this device.
    say!("== encoder variant E0b: surface input + bitrate(no-hyphen) ==");
    let surface_bp_ok = survey_encoder_surface(w, h, fps, false, true);
    say!(
        "E0b surface configure: {}",
        if surface_bp_ok { "OK" } else { "FAILED" }
    );

    // logcat root cause for every variant above/below failing with -22:
    //   CCodec: bitrate is missing, which is required for video encoders.
    // Our format carries `bit-rate=4000000` (visible in NdkMediaCodec's
    // failed-format dump), but MIUI's VQ layer reshapes the format before
    // CCodec (`shapeMediaFormat: deltas(1): android._encoding-quality-level
    // = 1`, CodecSeeding `vq-*` tuning, MiMediaCodec) and the bitrate
    // translation is lost → C2 rejects with BAD_VALUE. The emulator has no
    // such shaping and configures fine. Two independent pre-seed knobs:
    //   ql  — set `android._encoding-quality-level = 1` ourselves so MIUI's
    //         delta becomes a no-op (shaping may skip its strip path).
    //   bpk — additionally set a hyphen-less `bitrate` key in case CCodec's
    //         check reads that spelling directly.
    // E1 keeps the old baseline order so each run confirms reproducibility.
    let variants: [(i32, bool, bool, bool, &str); 7] = [
        (
            COLOR_FORMAT_YUV420_SEMI_PLANAR,
            true,
            true,
            false,
            "NV12 + int fr + VQ quality-level=1 pre-seed",
        ),
        (
            COLOR_FORMAT_YUV420_SEMI_PLANAR,
            true,
            false,
            true,
            "NV12 + int fr + hyphen-less bitrate key",
        ),
        (
            COLOR_FORMAT_YUV420_SEMI_PLANAR,
            true,
            true,
            true,
            "NV12 + int fr + both pre-seeds",
        ),
        (
            COLOR_FORMAT_YUV420_SEMI_PLANAR,
            true,
            false,
            false,
            "NV12 + int frame-rate (baseline)",
        ),
        (
            COLOR_FORMAT_YUV420_FLEXIBLE,
            true,
            false,
            false,
            "flexible + int frame-rate",
        ),
        (
            COLOR_FORMAT_YUV420_SEMI_PLANAR,
            false,
            false,
            false,
            "NV12 + float frame-rate (known-bad reference)",
        ),
        (
            COLOR_FORMAT_YUV420_PLANAR,
            true,
            false,
            false,
            "I420 + int frame-rate",
        ),
    ];
    for (cf, int_fr, ql, bpk, name) in variants {
        say!("== encoder variant {name} (color-format={cf}, 0x{cf:x}) ==");
        if encoder_attempt(cf, int_fr, ql, bpk, w, h, fps) {
            break;
        }
    }
}

/// E0/E0q/E0b — configure + `createInputSurface` + start, no frames fed,
/// then stop. Success here with byte-input failure below would isolate the
/// problem to the byte-input parameter path rather than the component or
/// the process. `ql` adds the MIUI VQ pre-seed, `bpk` the hyphen-less
/// `bitrate` key (both rationales in survey_encoder).
fn survey_encoder_surface(w: u32, h: u32, fps: u32, ql: bool, bpk: bool) -> bool {
    let mime_c = cstring("video/avc");
    unsafe {
        let codec = ffi::AMediaCodec_createEncoderByType(mime_c.as_ptr());
        if codec.is_null() {
            say!("  surface probe: create video/avc encoder failed");
            return false;
        }
        print_name(codec, "surface-probe encoder");
        let fmt = ffi::AMediaFormat_new();
        set_str(fmt, "mime", "video/avc");
        set_i32(fmt, "width", w as i32);
        set_i32(fmt, "height", h as i32);
        set_i32(fmt, "bit-rate", 4_000_000);
        if bpk {
            set_i32(fmt, "bitrate", 4_000_000);
        }
        set_i32(fmt, "i-frame-interval", 1);
        set_i32(fmt, "frame-rate", fps as i32);
        set_i32(fmt, "color-format", COLOR_FORMAT_SURFACE);
        if ql {
            set_i32(fmt, "android._encoding-quality-level", 1);
        }
        let st_cfg = ffi::AMediaCodec_configure(
            codec,
            fmt,
            ptr::null_mut(),
            ptr::null_mut(),
            CONFIGURE_FLAG_ENCODE,
        );
        ffi::AMediaFormat_delete(fmt);
        say!("  surface probe: configure -> status {}", st_cfg.0);
        if st_cfg.0 != 0 {
            ffi::AMediaCodec_delete(codec);
            return false;
        }
        let mut win: *mut ffi::ANativeWindow = ptr::null_mut();
        let st_surf = ffi::AMediaCodec_createInputSurface(codec, &mut win);
        say!(
            "  surface probe: createInputSurface -> status {}",
            st_surf.0
        );
        let st_start = ffi::AMediaCodec_start(codec);
        say!("  surface probe: start -> status {}", st_start.0);
        ffi::AMediaCodec_stop(codec);
        if !win.is_null() {
            ffi::ANativeWindow_release(win);
        }
        ffi::AMediaCodec_delete(codec);
        st_cfg.0 == 0 && st_surf.0 == 0 && st_start.0 == 0
    }
}

/// One configure → start → feed → collect cycle for one input layout.
/// Returns true when the variant configured and produced access units.
/// `ql` pre-seeds MIUI's `android._encoding-quality-level`, `bpk` adds a
/// hyphen-less `bitrate` key — both target the "bitrate is missing" BAD_VALUE
/// caused by MIUI's VQ format shaping (rationale in survey_encoder).
fn encoder_attempt(cf: i32, int_fr: bool, ql: bool, bpk: bool, w: u32, h: u32, fps: u32) -> bool {
    let mime_c = cstring("video/avc");
    unsafe {
        let codec = ffi::AMediaCodec_createEncoderByType(mime_c.as_ptr());
        if codec.is_null() {
            say!("  create video/avc encoder failed");
            return false;
        }
        print_name(codec, "encoder");
        let fmt = ffi::AMediaFormat_new();
        set_str(fmt, "mime", "video/avc");
        set_i32(fmt, "width", w as i32);
        set_i32(fmt, "height", h as i32);
        set_i32(fmt, "bit-rate", 4_000_000);
        if bpk {
            set_i32(fmt, "bitrate", 4_000_000);
        }
        set_i32(fmt, "i-frame-interval", 1);
        if int_fr {
            set_i32(fmt, "frame-rate", fps as i32);
        } else {
            set_f32(fmt, "frame-rate", fps as f32);
        }
        set_i32(fmt, "color-format", cf);
        if ql {
            set_i32(fmt, "android._encoding-quality-level", 1);
        }
        let st = ffi::AMediaCodec_configure(
            codec,
            fmt,
            ptr::null_mut(),
            ptr::null_mut(),
            CONFIGURE_FLAG_ENCODE,
        );
        ffi::AMediaFormat_delete(fmt);
        if st.0 != 0 {
            say!("  configure -> status {} (variant unsupported)", st.0);
            ffi::AMediaCodec_delete(codec);
            return false;
        }
        say!("  configure -> status 0");
        let st = ffi::AMediaCodec_start(codec);
        if st.0 != 0 {
            say!("  start -> status {}", st.0);
            ffi::AMediaCodec_delete(codec);
            return false;
        }
        say!("  start -> status 0");

        let in_fmt = ffi::AMediaCodec_getInputFormat(codec);
        dump(in_fmt, "input-format");
        say!(
            "    explicit keys: stride={:?} slice-height={:?} color-format={:?} max-input-size={:?}",
            get_i32(in_fmt, "stride"),
            get_i32(in_fmt, "slice-height"),
            get_i32(in_fmt, "color-format"),
            get_i32(in_fmt, "max-input-size"),
        );

        // Input geometry: prefer what the format discloses, else packed.
        let stride = get_i32(in_fmt, "stride")
            .filter(|&s| s >= w as i32)
            .map(|s| s as u32)
            .unwrap_or(w);
        let slice = get_i32(in_fmt, "slice-height")
            .filter(|&s| s >= h as i32)
            .map(|s| s as u32)
            .unwrap_or(h);
        let y_size = (stride * slice) as usize;
        let frame_bytes = y_size + y_size / 2;
        let grey = vec![0x80u8; frame_bytes];

        let mut fed = 0usize;
        let mut got = 0usize;
        let mut inputs_done = false;
        let mut format_dumped = false;
        let target_in = 6usize;
        let t0 = Instant::now();
        let deadline = t0 + Duration::from_secs(10);

        'outer: while Instant::now() < deadline && got < 3 {
            while fed < target_in && !inputs_done {
                let idx = ffi::AMediaCodec_dequeueInputBuffer(codec, 0);
                if idx == -1 {
                    break;
                }
                if idx < -1 {
                    say!("  ! dequeueInputBuffer -> {idx}");
                    break;
                }
                let mut cap: usize = 0;
                let buf = ffi::AMediaCodec_getInputBuffer(codec, idx as usize, &mut cap);
                if buf.is_null() || cap < frame_bytes {
                    say!("  ! input cap {cap} < frame {frame_bytes} fed={fed}");
                    break 'outer;
                }
                std::ptr::copy_nonoverlapping(grey.as_ptr(), buf, frame_bytes);
                let pts = (fed as f64 * 1_000_000.0 / fps as f64) as u64;
                let st =
                    ffi::AMediaCodec_queueInputBuffer(codec, idx as usize, 0, frame_bytes, pts, 0);
                if st.0 != 0 {
                    say!("  ! queue input -> status {}", st.0);
                    break 'outer;
                }
                fed += 1;
                if fed >= target_in {
                    inputs_done = true;
                }
            }

            loop {
                let mut info = ffi::AMediaCodecBufferInfo {
                    offset: 0,
                    size: 0,
                    presentationTimeUs: 0,
                    flags: 0,
                };
                let oi = ffi::AMediaCodec_dequeueOutputBuffer(codec, &mut info, 0);
                match oi {
                    INFO_OUTPUT_FORMAT_CHANGED => {
                        if !format_dumped {
                            dump(ffi::AMediaCodec_getOutputFormat(codec), "output-format");
                            format_dumped = true;
                        }
                    }
                    INFO_OUTPUT_BUFFERS_CHANGED => {}
                    INFO_TRY_AGAIN_LATER => break,
                    idx if idx >= 0 => {
                        let mut cap: usize = 0;
                        let buf = ffi::AMediaCodec_getOutputBuffer(codec, idx as usize, &mut cap);
                        let start = info.offset.max(0) as usize;
                        let size = info.size.max(0) as usize;
                        let slice = if buf.is_null() || start + size > cap {
                            say!("  ! output out of range offset={start} size={size} cap={cap}");
                            &[][..]
                        } else {
                            &std::slice::from_raw_parts(buf.add(start), size)[..]
                        };
                        let annexb = slice.windows(4).any(|w| w == [0, 0, 0, 1])
                            || slice.windows(3).any(|w| w == [0, 0, 1]);
                        // 5/4-byte windows: a 4-byte window can never
                        // equal the 5-byte [0,0,0,1,0x67] pattern.
                        let sps = slice.windows(5).any(|w| w == [0, 0, 0, 1, 0x67])
                            || slice.windows(4).any(|w| w == [0, 0, 1, 0x67]);
                        let preview: String = slice
                            .iter()
                            .take(32)
                            .map(|b| format!("{b:02x}"))
                            .collect::<Vec<_>>()
                            .join(" ");
                        say!(
                            "  AU[{got}]: size={} pts_us={} flags={} (key={}, codec_config={}) annexb={annexb} sps_0x67={sps} first32: {preview}",
                            size,
                            info.presentationTimeUs,
                            info.flags,
                            info.flags & BUFFER_FLAG_KEY_FRAME != 0,
                            info.flags & BUFFER_FLAG_CODEC_CONFIG != 0,
                        );
                        got += 1;
                        ffi::AMediaCodec_releaseOutputBuffer(codec, idx as usize, false);
                        if got >= 3 {
                            break 'outer;
                        }
                    }
                    other => {
                        say!("  ! dequeueOutput -> {other}");
                        break 'outer;
                    }
                }
            }
        }
        say!(
            "  variant 0x{cf:x}: fed {fed} frames, got {got} AUs in {:.3}s (stride {stride}, slice {slice})",
            t0.elapsed().as_secs_f64()
        );
        ffi::AMediaCodec_stop(codec);
        ffi::AMediaCodec_delete(codec);
        fed > 0 && got > 0
    }
}
