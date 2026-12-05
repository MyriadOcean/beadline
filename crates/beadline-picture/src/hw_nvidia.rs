//! NVIDIA NVENC H.264 encoder — Linux, opt-in behind the `nvenc` feature.
//!
//! Contract is the same as the Android backend: RGBA in, Annex-B access units
//! out, one picture per call, and the pipeline is free to rebuild the encoder
//! on a rewrite. The stream is opened with CBR at the requested bitrate, no
//! B-frames (`frameIntervalP = 1`) and a one-second GOP, so neither muxer ever
//! sees reordering and every second is an entry point.
//!
//! The feature exists because the crate links `libnvidia-encode`, `libnvcuvid`
//! and CUDA: an unconditional dependency would make every Linux build require
//! an NVIDIA driver (and panic in its build script on machines without one).
//! With the feature off, nothing here is compiled and the software encoder is
//! the only path — same as before this module existed.
//!
//! Runtime cost of the chosen path: NVENC's host input buffer is allocated per
//! frame rather than borrowed from the session, because the safe wrapper hands
//! out buffers that borrow the `Session`, and the pipeline owns the encoder
//! across rewrites — a self-referential struct here would be worse than the
//! allocation. If profiling ever shows the allocation, the fix is a small
//! owned wrapper around the session with a pinned buffer, not a redesign.

use std::sync::{Arc, OnceLock};

use anyhow::{anyhow, Context, Result};
use cudarc::driver::CudaContext;
use nvidia_video_codec_sdk::{
    sys::nvEncodeAPI::{
        NV_ENC_BUFFER_FORMAT, NV_ENC_CODEC_H264_GUID, NV_ENC_PARAMS_RC_MODE, NV_ENC_PIC_TYPE,
        NV_ENC_PRESET_P3_GUID, NV_ENC_TUNING_INFO,
    },
    Bitstream, Buffer, EncodePictureParams, Encoder, EncoderInitParams, Session,
};

use crate::encode::EncodedAu;

pub struct HwEncoder {
    // Field order is the drop order: these borrow `session` (see `with_bitrate`
    // for the lifetime argument), so they must be dropped before it.
    input: Buffer<'static>,
    bitstream: Bitstream<'static>,
    session: Box<Session>,
    width: u32,
    height: u32,
    /// NVENC's `ARGB` is a little-endian word: the bytes are B, G, R, A. The
    /// compositor hands over R, G, B, A, so the channels are swapped into this
    /// reusable buffer once per frame (missing this ships colour-swapped
    /// video — grey test patterns look perfect, real footage does not).
    bgra: Vec<u8>,
}

/// One CUDA context for the whole process: creating it is the slow part, and
/// every encoder instance shares it.
fn cuda_context() -> Result<Arc<CudaContext>> {
    static CTX: OnceLock<Arc<CudaContext>> = OnceLock::new();
    if let Some(ctx) = CTX.get() {
        return Ok(Arc::clone(ctx));
    }
    let ctx = CudaContext::new(0).map_err(|e| anyhow!("no CUDA device for NVENC: {e}"))?;
    Ok(Arc::clone(CTX.get_or_init(|| ctx)))
}

// A session is single-threaded by contract: the pipeline moves the encoder to
// its worker thread and nothing else ever touches it. The safe wrapper's raw
// pointers make the automatic `Send` check fail, hence the assertion — the
// same one the Android backend makes for its `AMediaCodec`.
unsafe impl Send for HwEncoder {}

impl HwEncoder {
    /// Open an H.264 NVENC session. Fails — it never degrades silently — so
    /// [`crate::encode::FrameEncoder`] can decide between a warning and an
    /// error based on the caller's preference.
    pub fn with_bitrate(width: u32, height: u32, fps: u32, bitrate_bps: u32) -> Result<Self> {
        let ctx = cuda_context()?;
        let encoder = Encoder::initialize_with_cuda(ctx)
            .map_err(|e| anyhow!("NVENC is not usable on this GPU: {e}"))?;
        let guids = encoder
            .get_encode_guids()
            .map_err(|e| anyhow!("NVENC: cannot list codecs: {e}"))?;
        if !guids.contains(&NV_ENC_CODEC_H264_GUID) {
            return Err(anyhow!(
                "this GPU exposes no H.264 NVENC encoder (supported: {guids:?})"
            ));
        }

        let mut preset = encoder
            .get_preset_config(
                NV_ENC_CODEC_H264_GUID,
                NV_ENC_PRESET_P3_GUID,
                NV_ENC_TUNING_INFO::NV_ENC_TUNING_INFO_ULTRA_LOW_LATENCY,
            )
            .map_err(|e| anyhow!("NVENC: cannot read the P3 preset: {e}"))?;
        {
            let cfg = &mut preset.presetCfg;
            // IPPP only: the MP4 writer and the TS segmenter both assume
            // decode order == display order.
            cfg.frameIntervalP = 1;
            cfg.gopLength = fps.max(1);
            // `gopLength` alone left the encoder emitting a single IDR for
            // the whole run (measured: 1 keyframe in 90 frames), and the
            // segmenter only cuts on keyframes — so the playlist stayed empty
            // and the player polled forever. The IDR period is the field the
            // encoder actually honours.
            cfg.encodeCodecConfig.h264Config.idrPeriod = fps.max(1);
            cfg.rcParams.rateControlMode = NV_ENC_PARAMS_RC_MODE::NV_ENC_PARAMS_RC_CBR;
            cfg.rcParams.averageBitRate = bitrate_bps.max(1);
            cfg.rcParams.maxBitRate = bitrate_bps.max(1);
            cfg.rcParams.lookaheadDepth = 0;
        }

        let mut init = EncoderInitParams::new(NV_ENC_CODEC_H264_GUID, width, height);
        init.preset_guid(NV_ENC_PRESET_P3_GUID)
            .tuning_info(NV_ENC_TUNING_INFO::NV_ENC_TUNING_INFO_ULTRA_LOW_LATENCY)
            .framerate(fps.max(1), 1)
            .enable_picture_type_decision()
            .encode_config(&mut preset.presetCfg);

        let session = encoder
            .start_session(NV_ENC_BUFFER_FORMAT::NV_ENC_BUFFER_FORMAT_ARGB, init)
            .map_err(|e| anyhow!("NVENC: cannot start the session: {e}"))?;
        tracing::info!(
            width,
            height,
            fps,
            bitrate_bps,
            "H.264 encoder created (NVENC)"
        );
        // The safe wrapper hands out buffers that borrow the session. Keeping
        // them for the encoder's lifetime removes a per-frame allocation that
        // measured 36.6 ms at 1080p on an RTX 4070 — the whole reason the
        // preview crawled while a phone kept up. `Session` is boxed, so its
        // address is stable and the borrows stay valid; the fields above are
        // declared before it so the buffers are dropped first.
        let session = Box::new(session);
        let input = unsafe {
            std::mem::transmute::<Buffer<'_>, Buffer<'static>>(
                session
                    .create_input_buffer()
                    .map_err(|e| anyhow!("NVENC: cannot allocate an input buffer: {e}"))?,
            )
        };
        let bitstream = unsafe {
            std::mem::transmute::<Bitstream<'_>, Bitstream<'static>>(
                session
                    .create_output_bitstream()
                    .map_err(|e| anyhow!("NVENC: cannot allocate a bitstream: {e}"))?,
            )
        };
        Ok(Self {
            input,
            bitstream,
            session,
            width,
            height,
            bgra: vec![0; (width as usize) * (height as usize) * 4],
        })
    }

    /// Encode one composited RGBA frame. NVENC's host path is synchronous
    /// (`frameIntervalP = 1`, no lookahead), so one call produces at most one
    /// access unit.
    pub fn encode(&mut self, rgba: &[u8], pts_us: i64) -> Result<Vec<EncodedAu>> {
        let need = (self.width as usize) * (self.height as usize) * 4;
        if rgba.len() < need {
            return Err(anyhow!(
                "frame is {} bytes, NVENC expects {need}",
                rgba.len()
            ));
        }

        swap_rb(&rgba[..need], &mut self.bgra);

        {
            let mut lock = self
                .input
                .lock()
                .map_err(|e| anyhow!("NVENC: cannot map the input buffer: {e}"))?;
            unsafe { lock.write(&self.bgra) };
        }

        self.session
            .encode_picture(
                &mut self.input,
                &mut self.bitstream,
                EncodePictureParams {
                    input_timestamp: pts_us.max(0) as u64,
                    ..Default::default()
                },
            )
            .map_err(|e| anyhow!("NVENC: encode failed: {e}"))
            .context("NVENC picture")?;

        let lock = self
            .bitstream
            .lock()
            .map_err(|e| anyhow!("NVENC: cannot lock the bitstream: {e}"))?;
        // Trust the bitstream, not the encoder's metadata: the segmenter cuts
        // only on `is_keyframe`, and a frame the encoder *says* is an IDR but
        // that carries no IDR NAL would publish a segment no client can enter
        // (observed symptom: an empty playlist forever, because no cut ever
        // happened).
        let data = lock.data().to_vec();
        let is_keyframe = beadline_mux::nal::split_annexb(&data)
            .iter()
            .any(|nal| beadline_mux::nal::is_idr(nal));
        drop(lock);
        if data.is_empty() {
            return Ok(Vec::new());
        }
        Ok(vec![EncodedAu {
            data,
            is_keyframe,
            pts_us,
        }])
    }
}

/// RGBA → BGRA, one 32-bit word at a time.
///
/// NVENC's `ARGB` input is BGRA in memory. The byte-wise version this
/// replaced wrote four lanes per pixel and measured 3.6–3.9 ms per 1080p
/// frame — more than ffmpeg's entire NVENC encode on the same GPU. Word-sized
/// swaps give the compiler a loop it can vectorise, and the order is pinned by
/// a unit test rather than by "flat frames still look right".
fn swap_rb(src: &[u8], dst: &mut [u8]) {
    let words = src.len().min(dst.len()) / 4;
    let sp = src.as_ptr();
    let dp = dst.as_mut_ptr();
    // The buffers are byte slices, so alignment is not guaranteed by the
    // type. They come from `Vec<u8>`/frame buffers that are word-aligned in
    // practice; fall back rather than assume.
    if (sp as usize) % 4 == 0 && (dp as usize) % 4 == 0 {
        // SAFETY: `words` is derived from both lengths, and both pointers are
        // word-aligned, so the `u32` views cover exactly that region.
        let s = unsafe { std::slice::from_raw_parts(sp as *const u32, words) };
        let d = unsafe { std::slice::from_raw_parts_mut(dp as *mut u32, words) };
        for (di, si) in d.iter_mut().zip(s) {
            // Little-endian: byte0 is the red lane, byte2 the blue one.
            *di = (si & 0xFF00_FF00) | ((si & 0x00FF_0000) >> 16) | ((si & 0x0000_00FF) << 16);
        }
    } else {
        for (d, s) in dst.chunks_exact_mut(4).zip(src.chunks_exact(4)) {
            d[0] = s[2];
            d[1] = s[1];
            d[2] = s[0];
            d[3] = s[3];
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// NVENC's `ARGB` buffer format is BGRA in memory (see `hw_nvidia`'s
    /// module docs — getting this wrong swaps colour footage while flat
    /// frames still look right). Keep the order pinned independently of the
    /// GPU.
    #[test]
    fn swap_rb_matches_nvencs_bgra_memory_order() {
        let src = [1u8, 2, 3, 255, 10, 20, 30, 40];
        let mut dst = [0u8; 8];
        swap_rb(&src, &mut dst);
        assert_eq!(dst, [3, 2, 1, 255, 30, 20, 10, 40]);
    }

    /// Timing probe, not a gate: how much of a frame's wall clock is NVENC?
    #[test]
    fn nvenc_throughput_probe() {
        let Ok(mut encoder) = HwEncoder::with_bitrate(1920, 1080, 30, 4_000_000) else {
            eprintln!("SKIP: NVENC unavailable");
            return;
        };
        let mut frame = vec![0u8; 1920 * 1080 * 4];
        for (i, px) in frame.chunks_exact_mut(4).enumerate() {
            px[0] = (i & 0xff) as u8;
            px[2] = ((i >> 8) & 0xff) as u8;
            px[3] = 255;
        }
        let start = std::time::Instant::now();
        let frames = 90;
        let mut keyframes = 0;
        for i in 0..frames {
            for au in encoder.encode(&frame, i * 16_666).expect("encode") {
                if au.is_keyframe {
                    keyframes += 1;
                }
            }
        }
        eprintln!("NVENC keyframes: {keyframes} in {frames} frames");
        let elapsed = start.elapsed();
        eprintln!(
            "NVENC 1080p: {:.2} ms/frame over {frames} frames",
            elapsed.as_secs_f64() * 1000.0 / frames as f64
        );
    }
}
