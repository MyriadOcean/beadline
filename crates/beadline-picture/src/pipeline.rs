//! The frame loop: decode → render lyric layer → composite → encode →
//! mux → cut a segment, once per source frame.
//!
//! **Why the lyric position comes from the picture, not from a clock.** Each
//! burned-in lyric layer is rendered at *that frame's own* presentation
//! time, so picture and lyrics can never drift apart inside the stream — the
//! TV may sit arbitrarily far behind live (requirement 5's budget), but what
//! it shows is always internally consistent. The wall-clock offset is the
//! transport's business, not this loop's.
//!
//! **Requirement 3** is served by [`SharedLive`]: the style is re-read from
//! shared state before *every* frame, so an in-app change is picked up by the
//! next frame the encoder sees — no reconnect, no restart.
//!
//! Reading the style is only half of requirement 3. Burning a new style into
//! the *next* frame is useless if every frame for the rest of the song has
//! already been produced — which it has, because the loop runs at
//! [`LEAD_SECONDS`] times real time. So a generation change also **rewinds**
//! the write head to [`STYLE_REWIND_MARGIN_SECONDS`] behind the wall clock and
//! re-produces from there: everything the renderer has not yet consumed comes
//! back out under the new style, and everything it has already displayed is
//! left exactly as served. That is "the next segment boundary" in
//! requirement 5, and it costs at most `LEAD + MARGIN` seconds of work —
//! 3 s with the shipped constants, ~2.7 s at the slowest guarded RTF
//! (~1.12 for 1080p30), inside the 4000 ms budget.

use std::io::Write;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU64, Ordering};
use std::sync::mpsc::{sync_channel, Receiver, SyncSender, TryRecvError};
use std::sync::{Arc, Mutex};
use std::time::Instant;

use anyhow::{anyhow, Context, Result};
use beadline_capture::renderer::{LyricRenderer, RenderConfig, StyleConfig};
use beadline_lyrics::model::LyricsDocument;
use beadline_mux::adts::{self, AdtsParams};
use beadline_mux::mp4::{Codec, Mp4};
use beadline_mux::nal;
use beadline_mux::TsMuxer;

use crate::composite;
use crate::decode::{Frame, VideoDecoder};
use crate::encode::{EncodedAu, FrameEncoder, HwOptions};
use crate::flac_aac::{self, FlacTranscode};
use crate::scale::scale_rgba;
use crate::segment::Segmenter;
use crate::yuvconv::{
    rgba_to_yuv_rows, scale_yuv420, yuv420_to_rgba, yuv420_to_rgba_rows, Yuv420, YuvScalePlan,
};

/// Everything a frame's lyric layer depends on that the app is allowed to
/// change while a cast session is running.
#[derive(Debug, Clone)]
pub struct LiveStyle {
    pub style: StyleConfig,
    /// Whether the per-word karaoke fill advances smoothly (requirement 1's
    /// "smooth per-word progressing karaoke fill").
    pub enable_progress: bool,
    /// Bumped by the app whenever it writes a change it wants re-produced.
    ///
    /// A monotonically increasing counter rather than a field comparison: the
    /// app may set an *identical* style twice and still mean "draw it again",
    /// and comparing struct fields would silently swallow that.
    pub generation: u64,
    /// The lyric face to draw with. Swapped by pointer identity — the bytes
    /// are large enough that comparing them per frame would cost more than
    /// the frame itself, so callers that change face hand over a fresh `Arc`
    /// and callers that do not keep sharing the old one.
    ///
    /// Empty means "keep the face the pipeline was opened with".
    pub font_data: Arc<Vec<u8>>,
    /// A source change to apply **in place**, at the write head.
    ///
    /// The producer switches which file it composes from; the encoder, muxer,
    /// segmenter, playlist and URL keep running, so the renderer plays out the
    /// seconds it already buffered from the old source and continues into the
    /// new one without a reload. `swap_id` makes a request apply exactly once:
    /// the loop records the id it consumed, and a re-clone of this handle
    /// cannot re-apply it.
    pub swap: Option<Arc<SourceSwap>>,
    pub swap_id: u64,
    /// Set by the producer once a swap has been applied — the cast layer
    /// reads it to restart the app's position at the seam.
    pub swap_report: Option<SwapReport>,
}

/// A request to continue the running stream from a different source.
#[derive(Debug, Clone)]
pub struct SourceSwap {
    /// Local file the new frames come from.
    pub source: String,
    /// Display offset of the new source: `display = source_pts + offset`.
    pub video_offset_ms: i64,
    /// Local accompaniment file to mux instead of the source's own audio.
    pub accompaniment: Option<String>,
    /// The accompaniment's own alignment (`song = file + offset`), ms.
    pub audio_offset_ms: i64,
    /// The lyric source's own alignment (positive = lyrics delayed), ms.
    pub lyric_offset_ms: i64,
    /// Lyrics for the new source. The renderer reads the document every
    /// frame, so this takes effect with the first new picture.
    pub doc: Arc<LyricsDocument>,
    /// The new source begins its own display timeline (a *song* change) rather
    /// than continuing the current song's position (a source change). The
    /// stream clock still runs on; only the song clock restarts.
    pub restart_display: bool,
    /// The new song's duration, for the app's timeline after the seam.
    pub duration_ms: i64,
}

/// What became of a [`SourceSwap`], published on [`LiveStyle`] so the cast
/// layer can move the app's position clock across the seam.
#[derive(Debug, Clone, Copy)]
pub struct SwapReport {
    pub swap_id: u64,
    /// Stream time the new source took over at.
    pub at_out_us: i64,
    /// Song time of the first new picture.
    pub at_display_us: i64,
    /// The song clock restarted at the seam (a song change).
    pub restart_display: bool,
    /// Duration to report after the seam, ms (`0` = unknown).
    pub duration_ms: i64,
}

/// Where a [`SourceSwap`] took over, in both timelines.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SwapOutcome {
    /// Song/display time of the first new picture.
    pub at_display_us: i64,
    /// Stream (output) time of the same picture — what the renderer's clock
    /// reports, and where the old source's frames stop.
    pub at_out_us: i64,
}

impl Default for LiveStyle {
    fn default() -> Self {
        Self {
            style: StyleConfig::default(),
            enable_progress: true,
            generation: 0,
            font_data: Arc::new(Vec::new()),
            swap: None,
            swap_id: 0,
            swap_report: None,
        }
    }
}

/// How far ahead of the wall clock the picture is kept produced.
///
/// The renderer is a black box (requirement 4) and buffers on its own
/// schedule, so we cannot know where it is — only that it cannot be *ahead*
/// of us, and that requirement 5's `N = 4000 ms` is the whole distance it is
/// allowed to lag. Staying 8 s ahead means even the worst compliant renderer
/// still has every frame it could possibly need waiting for it, so nothing
/// after the initial startup ever waits (requirement 2) and a song change is
/// served from a head that is already ahead of live.
/// How far ahead of the wall clock the producer may run. This is also the
/// largest lead a live HLS client can build: a client that enters at the
/// live edge is at most this far ahead of the app. Eight seconds was chosen
/// for initial buffering before segment readiness was explicit; now that the
/// cast path waits for segments itself, that head start only shows up as a
/// TV that skips ahead of the app. Two seconds covers encode jitter while
/// staying inside the cast latency budget.
pub const LEAD_SECONDS: f64 = 2.0;

/// Wall time since production started, excluding paused stretches.
///
/// Shared by the control loop and the decode worker: if only one of them
/// subtracted the pause, the other would treat the paused time as production
/// time and race through the backlog when playback resumes.
fn active_elapsed_us(started: Instant, paused_us: &AtomicU64) -> i64 {
    let paused = paused_us.load(Ordering::Relaxed) as u128;
    started
        .elapsed()
        .as_micros()
        .saturating_sub(paused)
        .min(i64::MAX as u128) as i64
}

/// On a settings change, re-produce from this far *behind* the wall clock.
///
/// The producer normally writes up to [`LEAD_SECONDS`] ahead of the wall
/// clock. A settings change must rewrite those already-produced segments so
/// the renderer fetches the new style instead of the old tail, so the rewind
/// has to reach behind that head. It must also stay smaller than the lead:
/// the producer then has to catch back up over `lead + margin` seconds of
/// content, and at the slowest guarded RTF (~1.12 for 1080p30) a 3 s total
/// still lands inside `N = 4000 ms`. Rewinding a full 3 s behind the wall
/// (5 s of re-production with `lead = 2`) would spend the whole budget before
/// the renderer could fetch a new segment.
pub const STYLE_REWIND_MARGIN_SECONDS: f64 = 1.0;

// A settings change rewrites from `now - margin` back up to `now + lead`.
// Keeping the margin below the lead bounds that catch-up work; the cast
// latency budget assumes the two together stay near 3 s.
const _: () = assert!(STYLE_REWIND_MARGIN_SECONDS < LEAD_SECONDS);

/// Shared handle between the app and the pipeline. Lock, clone, unlock — the
/// lock is never held across a frame, so a settings write cannot stall the
/// encoder and the encoder cannot stall a settings write.
pub type SharedLive = Arc<Mutex<LiveStyle>>;

/// A byte sink that hands its contents back on demand.
#[derive(Default)]
struct Sink(Vec<u8>);

impl Write for Sink {
    fn write(&mut self, buf: &[u8]) -> std::io::Result<usize> {
        self.0.extend_from_slice(buf);
        Ok(buf.len())
    }
    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

impl Sink {
    fn drain(&mut self) -> Vec<u8> {
        std::mem::take(&mut self.0)
    }
}

/// The audio side of a source file, ready to be framed for the muxer.
pub(crate) struct AudioTrack {
    pub(crate) index: usize,
    pub(crate) params: AdtsParams,
    /// Presentation time of each sample, µs, on the source's own timeline.
    pub(crate) dts: Vec<i64>,
}

/// Where the audio access units come from, plus their timeline and read head.
///
/// One contract for both arms: [`Self::read_au`] returns raw AAC access units
/// in strictly sequential order, [`Self::params`] frames them for the muxer,
/// [`Self::dts`] is their presentation timeline. The pipeline never needs to
/// know which arm it has — an MP4 sample and a transcoded FLAC AU differ only
/// in how the bytes were produced.
pub(crate) struct AudioSource {
    pub(crate) kind: AudioKind,
    pub(crate) track: AudioTrack,
    /// Next AU to mux.
    pub(crate) next: usize,
    /// `song = file + offset_us`: the app's audio-source alignment. Zero for
    /// the video's own track, which already shares the song timeline.
    pub(crate) offset_us: i64,
}

pub(crate) enum AudioKind {
    /// AAC samples already inside an MP4/M4A container: the video's own
    /// track, or an accompaniment file that carries AAC.
    Mp4(Arc<Mp4>),
    /// A FLAC accompaniment transcoded to AAC-LC on demand. Reads are
    /// sequential (see `flac_aac`); a rewind re-opens and seeks.
    Flac(FlacTranscode),
}

impl AudioSource {
    pub(crate) fn dts(&self) -> &[i64] {
        &self.track.dts
    }

    pub(crate) fn params(&self) -> AdtsParams {
        self.track.params
    }

    pub(crate) fn read_au(&mut self, j: usize) -> Result<Vec<u8>> {
        match &mut self.kind {
            AudioKind::Mp4(mp4) => mp4
                .read_sample(self.track.index, j)
                .map_err(|e| anyhow!("read audio sample {j}: {e}")),
            AudioKind::Flac(xc) => xc.read_au(j),
        }
    }

    /// Move the read head to AU `j` (the rewind's audio half). The FLAC arm
    /// also re-opens, seeks and rebuilds the encoder's history, because its
    /// cursor cannot be moved by an index alone.
    pub(crate) fn seek_to(&mut self, j: usize) -> Result<()> {
        if let AudioKind::Flac(xc) = &mut self.kind {
            xc.reset_to(j)?;
        }
        self.next = j;
        Ok(())
    }
}

/// Pull the AAC audio track out of `mp4`, ready to ADTS-frame into the muxer.
///
/// Used for the video's own track and for an MP4/M4A accompaniment; both are
/// held to the same contract — AAC or refuse. A non-AAC track is refused by
/// name rather than guessed at, because a wrong decode would silently diverge
/// from what the phone plays (requirement 1's honesty rule applied to audio).
/// A FLAC accompaniment never reaches this function: it is transcoded by
/// [`flac_aac`], the only other shape the cast path accepts.
fn select_aac_audio(mp4: &Mp4) -> anyhow::Result<Option<AudioTrack>> {
    match mp4.audio_track().map(|i| (i, &mp4.tracks[i].codec)) {
        Some((
            i,
            Codec::Aac {
                audio_specific_config,
                sample_rate,
                channels,
            },
        )) => {
            let params = AdtsParams::from_asc(audio_specific_config, *sample_rate, *channels)
                .map_err(|e| anyhow!("audio track cannot be ADTS-framed: {e}"))?;
            let dts: Vec<i64> = mp4.tracks[i]
                .samples
                .iter()
                .map(|s| s.dts_us(mp4.tracks[i].timescale))
                .collect();
            Ok(Some(AudioTrack {
                index: i,
                params,
                dts,
            }))
        }
        Some((_, other)) => {
            // Refusing to guess keeps requirement 1 honest: an unreadable
            // audio track means no burned-in stream, not a wrong one.
            Err(anyhow!(
                "audio track is not AAC/ADTS ({}); cannot put it in the stream",
                other.describe()
            ))
        }
        None => Ok(None),
    }
}

#[derive(Debug, Clone)]
pub struct Options {
    /// The bundled face — the *same bytes* the widgets draw with.
    pub font_data: Vec<u8>,
    /// Video-timeline-vs-audio-timeline skew, in ms. Lyrics are keyed to the
    /// audio timeline, so the cue for a frame at video time `v` is at
    /// `v - video_offset_ms` (see `player_view_model.dart`, which positions
    /// the video at `t + videoOffsetMs` for a cue at `t`).
    pub video_offset_ms: i64,
    /// Start the produced stream at this source position, in ms.
    ///
    /// The decoder is rewound to the last entry point at or before this
    /// position and walks forward, discarding everything before it. Audio
    /// starts at the first sample at or after it, and the first segment is
    /// published with this position as its start. This is what lets a cast
    /// resume mid-song without asking a black-box renderer to seek into a
    /// growing playlist it has not produced yet.
    ///
    /// Position is on the source's video timeline (the same timeline as
    /// [`Self::video_offset_ms`] is applied to). `0` is the normal start.
    pub start_at_ms: i64,
    /// Where segments and the playlist are written.
    pub out_dir: PathBuf,
    /// Nominal segment length in seconds. Cuts happen on keyframes, so this
    /// is a floor, not an exact length.
    pub segment_target_s: f64,
    /// [`LEAD_SECONDS`] — how far ahead of the wall clock to stay. A knob
    /// rather than a bare constant so a test can drive the pacing loop in
    /// real time instead of sleeping through eight seconds of head start.
    pub lead_seconds: f64,
    /// [`STYLE_REWIND_MARGIN_SECONDS`] — how far behind the wall clock a
    /// settings change re-produces from.
    pub style_rewind_margin_s: f64,
    /// Which backends decode and encode — candidate F's per-device
    /// preference. [`HwOptions::OFF`] (software everywhere) until a device
    /// passes the hardware A/B validation; `Auto` is the post-validation
    /// shipped state. Rebuilds (rewind) and the initial open consult this
    /// identically, so requirement 3's rewrite cannot change backends
    /// behind the user's back.
    pub hw: HwOptions,
    /// Cross-frame stage overlap (requirement 5): run decode on a worker
    /// thread concurrently with render→composite→encode→mux, so one frame's
    /// codec wait hides inside another frame's CPU work. The shipped default
    /// is `true`; `false` keeps the strictly serial loop, which is the
    /// byte-parity oracle the overlap engine is checked against — same
    /// frames, same bytes, same segments, only a different schedule.
    pub overlap: bool,
    /// A separate accompaniment audio file, muxed into the stream *instead
    /// of* the video's own audio track.
    ///
    /// This is accompaniment mode (`AudioMode.accompaniment`): the phone plays
    /// a backing track that is not the video's embedded audio, and the TV must
    /// hear that same track — otherwise the burned-in picture is identical but
    /// the room sings over the wrong music. `None` keeps the video's own audio
    /// (the original-vocal case).
    ///
    /// The file is classified by **content**, not extension: an MP4/M4A must
    /// carry AAC (it is passed through, ADTS-framed, exactly as before), and a
    /// FLAC is transcoded to AAC-LC on demand by [`flac_aac`] so the TV hears
    /// the track the room is singing over. Anything else is refused by name
    /// with its magic bytes — guessing a different track would silently
    /// diverge from what the app plays (requirement 1's honesty rule).
    pub accompaniment: Option<String>,
    /// The accompaniment's own alignment, in ms: `song = file + offset`.
    ///
    /// The app plays an audio source shifted by its `offset` (a backing track
    /// that starts before or after the video), so the same shift has to reach
    /// the muxed audio or the TV sings a fixed distance off the picture and
    /// the burned-in lyric. Applies only when [`Self::accompaniment`] is set;
    /// the video's own track is already on the song timeline.
    pub audio_offset_ms: i64,
    /// The lyric source's own alignment, in ms (positive = lyrics delayed).
    ///
    /// The app draws the widgets at `song − lyric_offset`, so the burned-in
    /// layer must be rendered at the same position: `lyric_time = song −
    /// lyric_offset`. Kept separate from [`Self::video_offset_ms`], which is
    /// the video-vs-song skew and must not move the start mapping.
    pub lyric_offset_ms: i64,
    /// Output height ceiling advertised by the renderer, in pixels.
    ///
    /// A black-box TV may only accept a picture at or below its panel size;
    /// a 1080p composited stream sent to a 720p set is refused by the set,
    /// which is the cast failure this option exists to prevent. The source is
    /// scaled down (aspect preserved, even dimensions, never upscaled) before
    /// compositing so the burned-in layer is drawn at the output resolution,
    /// not the source resolution. `None` keeps the source size unchanged.
    pub output_height: Option<u32>,
}

pub struct PipelineStats {
    pub frames: usize,
    pub segments: u64,
    /// Media seconds actually produced (what was muxed), not the source's
    /// total span — the two differ when a run is stopped before the end.
    pub media_seconds: f64,
    pub wall_seconds: f64,
    /// Real-time factor: media seconds produced per wall second. Requirement
    /// 5 requires > 1.
    pub rtf: f64,
}

/// Diagnostic attribution of a run's wall time to the frame-loop stages,
/// read off via [`PicturePipeline::stages`]. Always on — two `Instant::now()`
/// calls per stage per frame is noise against a multi-millisecond stage — so
/// the shipped loop reports where its time went without a separate probe
/// build. `mux` is the residual (TS write + segment cut + drain tail) and is
/// expected to be small: the five compute stages are the ones worth
/// optimising.
#[derive(Default, Debug, Clone, Copy)]
pub struct Stages {
    /// Seconds spent demuxing container samples (video + audio reads).
    pub demux: f64,
    /// Seconds in the decoder seam (`decode` + `drain`, incl. any YUV→RGBA
    /// conversion the backend owns).
    pub decode: f64,
    /// Seconds in the source→renderer YUV/RGBA box scale
    /// ([`Self::decode`] is at source size; the renderer and encoder run at
    /// the TV's ceiling). Zero when no downscale is in use.
    pub scale: f64,
    /// Of [`Self::decode`]: seconds in the backend's *pure* YUV→RGBA colour
    /// conversion, isolated by [`crate::decode::VideoDecoder::convert_ns`]
    /// — the part of decode that is CPU copy-work rather than codec work.
    /// Sub-part of `decode`, never added on top of it (`total()` excludes
    /// it). Software encoders report their conversion where a separable
    /// boundary exists; the rest stays inside `decode`.
    pub decode_convert: f64,
    /// Seconds drawing the lyric layer *and* compositing it over the decoded
    /// picture (`LyricRenderer::with_layer` + `composite::over_straight`).
    /// Always the exact sum of [`Self::render_draw`] + [`Self::composite`];
    /// kept as the single accounted stage so `total()` and the overlap
    /// mux-residual bookkeeping stay on one number.
    pub render_composite: f64,
    /// Of [`Self::render_composite`]: seconds drawing the lyric layer —
    /// everything up to the `with_layer` closure's entry (buffer fill +
    /// tiny-skia raster). Sub-part, never added on top.
    pub render_draw: f64,
    /// Of [`Self::render_composite`]: seconds in `composite::over_straight`
    /// (the blend). Sub-part, never added on top. The split is taken at the
    /// closure boundary — no frame copy; the layer pointer already travels
    /// through the closure.
    pub composite: f64,
    /// Seconds in the encoder seam (incl. the RGBA→NV12 conversion and the
    /// end-of-stream flush).
    pub encode: f64,
    /// Of [`Self::encode`]: seconds in the hardware backend's pure
    /// RGBA→NV12 conversion ([`crate::encode::FrameEncoder::convert_ns`]).
    /// Sub-part of `encode`, never added on top of it; the software encoder
    /// converts inside openh264's call and reports 0.
    pub encode_convert: f64,
    /// Seconds muxing samples and cutting segments — the residual after the
    /// compute stages.
    pub mux: f64,
}

impl Stages {
    /// Seconds across every measured stage.
    pub fn total(&self) -> f64 {
        self.demux + self.decode + self.scale + self.render_composite + self.encode + self.mux
    }
}

/// Per-frame stage times [`PicturePipeline::emit_frame`] reports back so the
/// caller can compute the mux residual against a whole-frame wall it owns.
/// Internal bookkeeping, never part of the public API.
struct Emitted {
    scale_s: f64,
    render_composite_s: f64,
    encode_s: f64,
}

/// What the decode worker sends to the control loop under
/// [`Options::overlap`]: either a decoded picture with its presentation time,
/// or stage times with no picture (a header-only frame, or the decode call
/// itself when the tail drain held nothing) — serial accounting folds both
/// into `mux`, and this keeps that attribution true while the stages overlap.
enum DecMsg {
    Frame(DecodedItem),
    Timed(StageTimes),
}

/// The non-frame half of a worker unit's timing, folded into `Stages::mux`
/// exactly where the serial residual put it.
#[derive(Default, Clone, Copy)]
struct StageTimes {
    demux_s: f64,
    decode_s: f64,
    decode_convert_s: f64,
    /// Serial residual behaviour: whole-frame wall that is not demux/decode
    /// (pts pairing, header-only waits) rides along as mux time.
    misc_s: f64,
}

/// One decoded picture travelling from the worker to the control loop.
struct DecodedItem {
    frame: Frame,
    video_pts_us: i64,
    times: StageTimes,
}

/// The decode-side state that lives on the worker thread while the engine
/// runs and comes home by join before any serial path touches it — so
/// `rewind_to_us`, `drain_tail` and `finish` keep running the *same serial
/// code* on the same state, before and after an overlapped run.
struct DecodePart {
    decoder: VideoDecoder,
    pending_pts: Vec<i64>,
    index: usize,
    last_convert_ns: u64,
}

impl DecodePart {
    /// Take the presentation time of the picture the decoder just released.
    ///
    /// Pictures leave the decoder in display order (measured: a B-frame
    /// source releases exactly `[0..n]` against ffmpeg's reference decode),
    /// so the next one out is the smallest pts still pending among the
    /// frames fed. For a stream without reordering the list holds one entry
    /// and this returns the pts of the sample just fed — the behaviour the
    /// pipeline had before presentation time was tracked separately.
    ///
    /// Lives on the decode state itself so the overlap worker can pop right
    /// after its decode call — the same position in the sequence the serial
    /// step popped at.
    fn pop_output_pts(&mut self) -> Result<i64> {
        let (idx, &pts) = self
            .pending_pts
            .iter()
            .enumerate()
            .min_by_key(|&(_, &p)| p)
            .ok_or_else(|| anyhow!("decoder released a picture for no frame that was fed"))?;
        self.pending_pts.remove(idx);
        Ok(pts)
    }
}

/// Cross-frame stage overlap (requirement 5): decode (demux + codec + the
/// NEON conversion) runs on a worker thread while the control loop does
/// render → composite → encode → mux for the previous frame, with a
/// two-deep queue between them so one frame's codec wait hides inside
/// another frame's CPU work.
///
/// The schedule is the *only* thing that changes: the control loop consumes
/// the worker's frames in FIFO order through the same audio → cut → emit
/// path the serial loop used, so the muxed bytes are identical (pinned by
/// the serial-vs-overlapped parity test). Style changes abort the worker,
/// run the serial rewind on the reassembled pipeline, and restart — rewind
/// logic itself never changes.
struct Engine {
    handle: Option<std::thread::JoinHandle<DecodePart>>,
    items: Receiver<DecMsg>,
    recycle_tx: SyncSender<Frame>,
    abort: Arc<AtomicBool>,
    /// First error the worker hit, if any — the channel only says
    /// "closed", this says *why*.
    err: Arc<Mutex<Option<String>>>,
}

impl Drop for Engine {
    /// Never leak the worker: on any exit path that skips the explicit join
    /// (an error unwinding out of `run`, or a caller dropping the pipeline
    /// mid-cast), stop the feed, drain the queue and join. The part the
    /// worker returns is discarded — the pipeline is going away anyway.
    fn drop(&mut self) {
        self.abort.store(true, std::sync::atomic::Ordering::Relaxed);
        if let Some(handle) = self.handle.take() {
            while !handle.is_finished() {
                while self.items.try_recv().is_ok() {}
                std::thread::sleep(std::time::Duration::from_millis(1));
            }
            let _ = handle.join();
            while self.items.try_recv().is_ok() {}
        }
    }
}

pub struct PicturePipeline {
    /// Shared with the decode worker while the overlap engine runs — sample
    /// reads are `&self` (the file cursor inside is mutex-guarded), so the
    /// worker can demux while this thread muxes audio.
    pub(crate) mp4: Arc<Mp4>,
    pub(crate) video_track: usize,
    sample_count: usize,
    dts_us: Vec<i64>,
    /// Presentation time of every sample, in decode order (`dts + ctts`).
    /// Equal to [`Self::dts_us`] for a stream without reordering, and the
    /// difference for one with B-frames — where decode order and display
    /// order disagree, this is the timeline a viewer actually experiences,
    /// so it is what the lyric burn-in and the muxed timestamps follow.
    pts_us: Vec<i64>,
    pts_offset_us: i64,

    /// Audio is not optional in practice: the phone's own engine is paused
    /// while casting, so a silent stream would leave the room with no music.
    /// Carries where the AU bytes come from, so an MP4 pass-through track and
    /// a transcoded FLAC accompaniment are the same thing to this loop.
    audio: Option<AudioSource>,

    /// Decoder + feed bookkeeping — home between engine runs, moved onto the
    /// worker thread while [`Options::overlap`] production is in flight
    /// (see [`DecodePart`]). Access through [`Self::dec`] / [`Self::dec_mut`].
    dec: Option<DecodePart>,
    encoder: FrameEncoder,
    /// The picture half: renderer, document, style and the reused band
    /// scratch. Everything needed to composite, and nothing needed to stream
    /// — see [`crate::compositor`].
    compositor: crate::compositor::Compositor,
    /// Decoded picture size before the renderer's output ceiling is applied.
    /// The decoder always runs at the source size; a source swap may change
    /// this while the output stays the same.
    source_size: (u32, u32),
    /// Reused output-size YUV planes for a downscaled hardware frame. Taken
    /// for the duration of one frame and returned by [`Self::release_frame`].
    scaled_yuv: Option<Yuv420>,
    /// Reused output-size RGBA buffer for a downscaled software frame.
    scaled_rgba: Vec<u8>,
    /// Precomputed box-filter ranges for the current source→output scale.
    /// Rebuilt when either side changes; `None` means no scaling is in use.
    scale_plan: Option<YuvScalePlan>,
    /// Optional observer of the composed picture, called immediately before
    /// the encoder sees it (see [`crate::frames::FrameSink`]). `None` on the
    /// cast/export path; the display path sets one.
    frame_sink: Option<Box<dyn crate::frames::FrameSink>>,
    /// Produce pictures for display only: no audio, no encode, no segments.
    /// The sink is the whole output. The cast/export path leaves this `false`,
    /// so its behaviour is untouched.
    frames_only: bool,
    /// Kept so a rewind can rebuild the encoder — a fresh encoder opens with
    /// an IDR, and a segment may only begin on a picture a client can enter.
    encoder_fps: u32,
    /// The decoder header, so a rewind can also rebuild the *decoder*:
    /// Annex-B `avcC` parameter sets for H.264, `av1C` configOBUs for AV1.
    decoder_header: Vec<u8>,
    /// Pacing knobs, retained so the loop and the rewind agree on the
    /// timeline they are both anchored to.
    opts: Options,
    /// Face in use, so a live swap can be detected by pointer identity.
    applied_font: Arc<Vec<u8>>,
    mux: TsMuxer<Sink>,
    segmenter: Segmenter,

    /// The live overlap engine, if production is currently overlapped.
    engine: Option<Engine>,
    /// Whether any entry point asked for paced production before the engine
    /// spawned — the worker feeds ahead of the wall clock when true.
    engine_paced: bool,

    /// TS bytes accumulated for the segment currently being built.
    pending: Vec<u8>,
    /// Presentation time, in the **current source**, that maps to output time
    /// zero. Rebased on a source swap so the stream's clock runs on through
    /// the change: `output = source_pts - source_zero_us`.
    source_zero_us: i64,
    /// Song/display time that the produced stream starts at, µs. The muxer
    /// anchors this at zero, so it is also the offset the app's status adds
    /// to the renderer's reported position. Fixed for the life of the stream.
    start_display_us: i64,
    /// Song time of stream time zero for the **current** source:
    /// `display = output + display_offset_us`. Equal to `start_display_us`
    /// until a song change restarts the song clock at the seam, when it
    /// becomes `-at_out_us`.
    display_offset_us: i64,
    /// First audio AU of the current source to hand out, in **display** time
    /// (audio dts lives on the song clock). A seek anchor only — the muxed
    /// audio timestamp is `dts - start_display_us`, so a mid-stream source
    /// swap does not restart the audio clock.
    audio_start_us: i64,
    /// Output time the current segment started at, µs. Zero for the first
    /// segment, so it begins at the requested position rather than inventing
    /// a duration from nothing.
    last_cut_out_us: i64,
    /// Pictures before this output time belong to an earlier source (or an
    /// earlier write-head pass) and are decoded but dropped. A source swap
    /// raises it to the switch point: the new decoder starts at the entry
    /// point before the switch and must not re-emit the old source's tail.
    drop_before_out_us: i64,
    /// Force the first picture this pipeline emits to an IDR. Set when a
    /// mid-song start lands between source entry points and the encoder can
    /// honour the request (software openh264).
    force_first_idr: bool,
    /// Output time of every published segment start, so a rewind can land on
    /// a boundary rather than mid-GOP.
    cut_starts: Vec<i64>,
    /// Generation of [`Self::live`] last applied; a mismatch is a pending
    /// rewind.
    applied_generation: u64,
    /// [`LiveStyle::swap_id`] already applied, so a request lands once.
    applied_swap_id: u64,
    /// Shift added to every muxed PTS. Zero for a normal stream; a warm
    /// look-ahead prefix sets it to the prefix length so the live producer
    /// continues the prefix timeline instead of restarting at zero.
    output_offset_us: i64,
    /// Output time of the last picture handed to the encoder. A source swap
    /// resumes one frame after it, keeping the encoder's input clock monotonic
    /// across the change.
    last_fed_out_us: i64,
    frames: usize,
    /// Output time of the last picture muxed — where the in-progress segment
    /// ends, so it is what a final cut may claim. Codecs emit in display
    /// order, so this only moves forward within one write-head pass; a rewind
    /// moves it back with the head.
    last_published_out_us: i64,
    /// Furthest output time this run ever muxed. Equal to the source's span
    /// when the source ran to its end; the honest "produced" length when the
    /// caller stopped earlier — including after a rewind or a source swap.
    produced_end_out_us: i64,
    started: Instant,
    /// Total time spent paused. Both the control loop and the decode worker
    /// subtract this from `started.elapsed()`, so resuming a paused cast
    /// continues the media clock instead of racing to catch up with wall
    /// time it deliberately did not produce.
    paused_us: Arc<AtomicU64>,
    finished: bool,
    /// Per-stage wall time so far — see [`Stages`]. Diagnostic only; the
    /// shipped loop keeps it updated but the cast path never reads it.
    stages: Stages,
    /// Shared lead (produced media time minus wall time, ms) for the
    /// cooperative look-ahead scheduler. `None` producers never update it.
    headroom_ms: Arc<AtomicI64>,
    /// Last [`crate::encode::FrameEncoder::convert_ns`] reading — same
    /// delta contract for [`Stages::encode_convert`].
    last_enc_convert_ns: u64,
}

/// Refuse a source this pipeline cannot decode, *naming* the codec.
///
/// The cast session calls this **before** retiring whatever is already
/// playing, because `PicturePipeline::open` runs only after the previous
/// producer has been stopped — so without this check a file with the wrong
/// codec would blank a TV that was working, and the user would have to
/// restart the cast to get it back. A rejection should cost the rejection
/// and nothing else.
///
/// Only H.264/AVC and AV1 qualify: those are the codecs the compositor both
/// decodes (`openh264`, `rav1d`) and burns a lyric layer into, so they are
/// the inputs whose pixels we can reproduce exactly (requirement 1). The
/// *output* stays H.264 either way — the re-encode is what every black-box
/// TV understands (requirement 4).
pub fn validate_source(source: &str) -> Result<(), String> {
    let mp4 = Mp4::open(source).map_err(|e| format!("open {source}: {e}"))?;
    match mp4.video_codec() {
        None => Err(format!("{source} has no video track")),
        Some(Codec::H264 { .. } | Codec::Av1 { .. }) => Ok(()),
        Some(codec) => Err(compositor_refusal(source, codec)),
    }
}

/// Shape of the cast stream — an output spec, not a decode budget.
///
/// This used to be a per-codec pixel-rate envelope measured on *software*
/// decoders, and sources outside it were refused ("AV1 above 720p", "H.264
/// above 96 Mpx/s"). That gated on the wrong thing: the reference phone has a
/// hardware AV1 decoder rated 1920x1079 at 240 fps, and the desktop decodes
/// AV1 too, so the old AV1 ceiling refused files those machines play without
/// effort. A source that is genuinely too slow now falls behind at run time —
/// a symptom the caller can see — instead of being rejected before the
/// pipeline is opened.
///
/// What remains is the shape of the output we promise: H.264 up to 1920 px
/// per side, up to 60 fps. A source above the old software envelope is logged,
/// not refused.
const MAX_CAST_DIM: u32 = 1920;
const MAX_CAST_FPS: u32 = 60;
/// The pixel rate the software decoders were measured at (1080p30). Crossing
/// it only warns — a hardware decoder ignores it entirely.
const SOFTWARE_ENVELOPE_PIXEL_RATE: f64 = 1920.0 * 1080.0 * 30.0;

/// Refuse a source the cast pipeline cannot sustain in real time.
///
/// [`validate_source`] answers "can we decode and composite this?" — the
/// answer is yes for any H.264 or AV1 file. This preflight rejects only what
/// the output contract cannot express: an unknown codec, more than 60 fps, or
/// a fitted picture larger than [`MAX_CAST_DIM`]. A source above the software
/// pixel-rate measurement is warned about, not refused; the shipping Android
/// path decodes and encodes with MediaCodec, whose measured envelope is wider.
pub fn validate_cast_source(source: &str) -> Result<(), String> {
    validate_cast_source_for_output(source, None)
}

/// [`validate_cast_source`], judged against the picture that will actually be
/// encoded rather than the source's own size.
///
/// A 4K source feeding a 1080p TV is inside the output spec after
/// `fit_height`, so it must not be refused for the source dimensions alone.
pub fn validate_cast_source_for_output(
    source: &str,
    output_height: Option<u32>,
) -> Result<(), String> {
    let mp4 = Mp4::open(source).map_err(|e| format!("open {source}: {e}"))?;
    let Some(track_index) = mp4.video_track() else {
        return Err(format!("{source} has no video track"));
    };
    let track = &mp4.tracks[track_index];
    validate_cast_profile(
        source,
        &track.codec,
        track.width,
        track.height,
        track.fps,
        output_height,
    )
}

/// The measured-envelope decision, independent of file I/O so it can be
/// tested against the profiles from the on-device A/B without a fixture.
///
/// `fps` is the track's average rate. The pipeline rounds it to an integer
/// and falls back to 30 when the sample table gives none, so the guard uses
/// the same rule: an unrateable file is judged as the stream that will
/// actually be encoded, not rejected for a metadata gap.
fn validate_cast_profile(
    source: &str,
    codec: &Codec,
    width: u32,
    height: u32,
    fps: f64,
    output_height: Option<u32>,
) -> Result<(), String> {
    if width == 0 || height == 0 {
        return Err(format!("video track in {source} reports no dimensions"));
    }
    if !matches!(codec, Codec::H264 { .. } | Codec::Av1 { .. }) {
        return Err(compositor_refusal(source, codec));
    }

    let effective_fps = if fps > 1.0 && fps < 240.0 { fps } else { 30.0 };
    let encoder_fps = effective_fps.round() as u32;
    if encoder_fps > MAX_CAST_FPS {
        return Err(format!(
            "video track in {source} is {width}x{height} at {effective_fps:.2} fps, beyond the \
             cast rate limit of {MAX_CAST_FPS} fps; the TV output is H.264 and the pipeline is \
             specified up to {MAX_CAST_FPS} fps, so this file cannot be cast"
        ));
    }

    let (output_width, output_height) = crate::scale::fit_height(width, height, output_height);
    if output_width > MAX_CAST_DIM || output_height > MAX_CAST_DIM {
        return Err(format!(
            "video track in {source} is {width}x{height} at {effective_fps:.2} fps, beyond the \
             cast output spec (max {MAX_CAST_DIM} px per side after fitting to the renderer). \
             The stream is H.264 up to {MAX_CAST_DIM} px per side at {MAX_CAST_FPS} fps; \
             export it instead."
        ));
    }

    let pixel_rate = width as f64 * height as f64 * effective_fps;
    if pixel_rate > SOFTWARE_ENVELOPE_PIXEL_RATE {
        // Not a refusal: hardware decoders (MediaCodec on Android, NVDEC on
        // desktop) handle profiles well past the software measurement. If the
        // machine really cannot keep up the stream falls behind visibly and
        // the caller stops it, but the file is not rejected sight unseen.
        tracing::warn!(
            source,
            width,
            height,
            fps = effective_fps,
            "cast source is above the software-decode envelope; it needs a hardware decoder to \
             stay ahead of real time"
        );
    }

    Ok(())
}

/// Whether source sample `n` is an entry point a decoder may start cold at.
///
/// H.264 is decided from the NALs themselves (authoritative, and immune to a
/// `stss` table that lags or is missing); AV1 samples are OBU streams with no
/// layer to scan cheaply, so the container's own `stss` bit is the word.
fn sample_is_idr(mp4: &Mp4, track: usize, n: usize) -> bool {
    if matches!(mp4.video_codec(), Some(Codec::Av1 { .. })) {
        return mp4.tracks[track].samples.get(n).is_some_and(|s| s.is_sync);
    }
    match mp4.read_sample(track, n) {
        Ok(au) => nal::split_annexb(&au).iter().any(|n| nal::is_idr(n)),
        Err(_) => false,
    }
}

fn compositor_refusal(source: &str, codec: &Codec) -> String {
    format!(
        "video track in {source} is encoded with {}, which cannot be composited; only \
         H.264/AVC and AV1 sources can be decoded, composited with the lyric layer and \
         re-encoded for the TV, so this file cannot be cast",
        codec.describe()
    )
}

impl crate::compositor::Compositor {
    /// Render the lyric layer for `lyric_pos_ms` and composite it over
    /// `frame`. Returns the render and composite times the pipeline accounts.
    ///
    /// This is the whole picture half of a frame: same renderer, same
    /// document, same band math the cast path uses — so a display producer
    /// calling it draws exactly what would be burned into the stream.
    pub(crate) fn compose(
        &mut self,
        frame: &mut Frame,
        lyric_pos_ms: i64,
        enable_progress: bool,
    ) -> anyhow::Result<(f64, f64)> {
        let t = Instant::now();
        let width = self.renderer_size.0 as usize;
        let height = self.renderer_size.1 as usize;
        if let Some(yuv) = frame.yuv.as_mut() {
            let wanted = width * height * 4;
            if self.band_rgba.len() != wanted {
                self.band_rgba.resize(wanted, 0);
            }
            let (draw_s, composite_s) = self
                .renderer
                .with_layer(&self.doc, lyric_pos_ms, enable_progress, |lyrics, rows| {
                    let draw_s = t.elapsed().as_secs_f64();
                    let tc = Instant::now();
                    self.band_rows.clear();
                    for &(y0, y1) in rows {
                        self.band_rows
                            .push((y0.saturating_sub(1), (y1 + 1).min(height as u32)));
                    }
                    yuv420_to_rgba_rows(yuv, &mut self.band_rgba, &self.band_rows);
                    composite::over_straight_banded(&mut self.band_rgba, lyrics, width, rows);
                    rgba_to_yuv_rows(&self.band_rgba, yuv, &self.band_rows);
                    (draw_s, tc.elapsed().as_secs_f64())
                })
                .context("render lyric layer")?;
            Ok((draw_s, composite_s))
        } else {
            let (draw_s, composite_s) = self
                .renderer
                .with_layer(&self.doc, lyric_pos_ms, enable_progress, |lyrics, rows| {
                    let draw_s = t.elapsed().as_secs_f64();
                    let tc = Instant::now();
                    composite::over_straight_banded(&mut frame.rgba, lyrics, width, rows);
                    (draw_s, tc.elapsed().as_secs_f64())
                })
                .context("render lyric layer")?;
            Ok((draw_s, composite_s))
        }
    }
}

impl PicturePipeline {
    /// Open `source`, wire every stage, and publish an empty-but-valid
    /// playlist immediately so the HTTP route can answer before a single
    /// frame exists (requirement 2).
    pub fn open(
        source: &str,
        doc: LyricsDocument,
        opts: Options,
        live: SharedLive,
    ) -> Result<Self> {
        let offset_us = opts.video_offset_ms.saturating_mul(1000);
        // A mid-song cast must not ask the renderer to seek into a playlist
        // whose future segments do not exist yet. Instead the stream itself
        // begins at the requested position. The first *encoded* frame opens
        // segment 0, so it has to be an IDR:
        //
        // * a fresh encoder emits an IDR for its first input picture, even
        //   when that source picture was a P/B frame in the original GOP —
        //   both hardware and software do this;
        // * software openh264 can additionally force an IDR if the encoder
        //   was already primed, so it keeps the explicit request as a guard.
        //
        // The decoder still starts at the previous source keyframe and drops
        // the pictures before the requested one; that decode-ahead is cheap
        // and keeps the start exact instead of aligning forward to a sparse
        // source GOP (observed up to 21 s on a concert master, far past the
        // 4 s cast budget).
        let loaded = load_source(
            source,
            opts.video_offset_ms,
            opts.accompaniment.as_deref(),
            opts.audio_offset_ms,
            opts.start_at_ms.max(0).saturating_mul(1000),
            format!("start position {}ms", opts.start_at_ms),
        )?;
        let start_display_us = (loaded.start_pts_us + offset_us).max(0);
        let (width, height, fps) = (loaded.width, loaded.height, loaded.fps);
        // The decoder stays at the source size; the encoder, lyric layer and
        // muxed picture use the renderer's ceiling. Downscaling here is what
        // keeps a 1080p source castable to a 720p-only TV.
        let (out_width, out_height) = crate::scale::fit_height(width, height, opts.output_height);
        let mp4 = Arc::clone(&loaded.mp4);
        let video_track = loaded.video_track;

        let encoder = FrameEncoder::new(out_width, out_height, fps, opts.hw.encode)
            .context("create encoder")?;

        // The fresh encoder's first output is already an IDR. Only software
        // needs (and can honour) an explicit request when the source frame
        // was not an entry point; a hardware request would be a no-op.
        let force_first_idr = encoder.supports_forced_keyframe() && !loaded.first_is_idr;

        // Construction-time backend selection (candidate F): under `Auto` a
        // hardware failure falls back to software before the first frame,
        // under `Require` it fails the open — never a mid-song switch.
        let decoder = VideoDecoder::open(
            &loaded.codec,
            opts.hw.decode,
            width,
            height,
            fps,
            &loaded.header,
        )
        .context("create decoder")?;
        let audio = loaded.audio;
        let audio_start_us = loaded.audio_start_us;

        // The lyric layer must be the *same size* as the picture it is
        // burned into, or requirement 1's diff would be measuring a scale
        // factor rather than the renderer. That picture is the output size,
        // so the font scales with the output, not the source.
        let font_size = (out_height as f32 / 480.0 * 28.0).clamp(24.0, 96.0);
        let initial = live
            .lock()
            .map(|l| (l.style.clone(), l.generation, Arc::clone(&l.font_data)))
            .unwrap_or_default();
        let (live_style, first_generation, shared_font) = initial;
        // Prefer the font the caller published on the shared handle so that
        // the Arc stored here is the *same* one `step` will compare against —
        // otherwise the first frame would look like a face change and rebuild
        // the renderer for nothing.
        let applied_font = if shared_font.is_empty() {
            Arc::new(opts.font_data.clone())
        } else {
            shared_font
        };
        let renderer = LyricRenderer::new(RenderConfig {
            width: out_width,
            height: out_height,
            font_data: (*applied_font).clone(),
            font_size,
            vertical_padding: 16.0,
            horizontal_padding: 24.0,
            style: live_style,
        })
        .context("create lyric renderer")?;

        tracing::info!(
            decode = ?opts.hw.decode,
            encode = ?opts.hw.encode,
            encoder_backend = encoder.backend(),
            "pipeline backends selected"
        );
        let segmenter = Segmenter::create(&opts.out_dir, opts.segment_target_s.max(1.0) as u64)?;

        let mux = if audio.is_some() {
            TsMuxer::with_audio(Sink::default())
        } else {
            TsMuxer::new(Sink::default())
        };

        Ok(Self {
            decoder_header: loaded.header.clone(),
            mp4,
            video_track,
            sample_count: loaded.sample_count,
            dts_us: loaded.dts_us,
            pts_us: loaded.pts_us,
            pts_offset_us: offset_us,
            audio,
            dec: Some(DecodePart {
                decoder,
                pending_pts: Vec::new(),
                index: loaded.decode_base,
                last_convert_ns: 0,
            }),
            encoder,
            encoder_fps: fps,
            compositor: crate::compositor::Compositor {
                renderer,
                renderer_size: (out_width, out_height),
                doc: Arc::new(doc),
                live,
                band_rgba: Vec::new(),
                band_rows: Vec::new(),
            },
            source_size: (width, height),
            scaled_yuv: None,
            scaled_rgba: Vec::new(),
            scale_plan: None,
            mux,
            segmenter,
            engine: None,
            engine_paced: false,
            pending: Vec::new(),
            source_zero_us: loaded.start_pts_us,
            start_display_us,
            display_offset_us: start_display_us,
            audio_start_us,
            last_cut_out_us: 0,
            drop_before_out_us: 0,
            cut_starts: Vec::new(),
            force_first_idr,
            applied_generation: first_generation,
            applied_swap_id: 0,
            output_offset_us: 0,
            last_fed_out_us: 0,
            applied_font,
            frames: 0,
            last_published_out_us: 0,
            produced_end_out_us: 0,
            started: Instant::now(),
            paused_us: Arc::new(AtomicU64::new(0)),
            finished: false,
            stages: Stages::default(),
            headroom_ms: Arc::new(AtomicI64::new(0)),
            last_enc_convert_ns: 0,
            frame_sink: None,
            frames_only: false,
            // Last: every field above still reads from `opts`.
            opts,
        })
    }

    /// The decode-side state — home on serial runs and between overlapped
    /// runs; taken by the overlap engine while production is in flight.
    /// Panicking is correct: every serial path that needs it runs only when
    /// the engine is down (`rewind`, `finish`, `drain_tail` tear the engine
    /// down first), so `None` means a routing bug, not user input.
    fn dec(&self) -> &DecodePart {
        self.dec.as_ref().expect("decode state home")
    }

    fn dec_mut(&mut self) -> &mut DecodePart {
        self.dec.as_mut().expect("decode state home")
    }

    /// Per-stage wall time so far — see [`Stages`]. Diagnostic only; the
    /// shipped loop keeps it up to date but the cast path never reads it.
    pub fn stages(&self) -> Stages {
        self.stages
    }

    /// Point the pipeline at the lead signal the look-ahead scheduler reads.
    ///
    /// Called by the cast session before the pipeline moves to its thread.
    pub fn set_headroom_signal(&mut self, signal: Arc<AtomicI64>) {
        self.headroom_ms = signal;
    }

    /// Media seconds produced so far. The look-ahead producer stops once this
    /// reaches the requested prefix length.
    pub fn produced_seconds(&self) -> f64 {
        self.produced_end_out_us as f64 / 1_000_000.0
    }

    /// Continue a warm look-ahead prefix: copy its segments into this session,
    /// move the write head after them, and shift the live PTS so the first new
    /// segment starts where the prefix ended.
    pub fn preload_prefix(&mut self, dir: &std::path::Path, offset_ms: i64) -> Result<u64> {
        let count = self.segmenter.preload(dir)?;
        self.output_offset_us = offset_ms.saturating_mul(1000);
        self.last_cut_out_us = self.output_offset_us;
        // The prefix already covers the first `offset` seconds. Wind the
        // pacing clock back by that much, or `paced_step` would see itself
        // "ahead" and idle for the whole prefix before producing the live
        // continuation.
        if offset_ms > 0 {
            let offset = std::time::Duration::from_millis(offset_ms as u64);
            if let Some(adjusted) = std::time::Instant::now().checked_sub(offset) {
                self.started = adjusted;
            }
        }
        Ok(count)
    }

    /// Publish the current lead: produced media time minus active wall time.
    fn update_headroom(&self) {
        let lead_us = self
            .produced_end_out_us
            .saturating_sub(self.active_elapsed_us());
        self.headroom_ms.store(lead_us / 1000, Ordering::Relaxed);
    }

    /// Which decode/encode backends this pipeline actually opened — the
    /// truth *after* any `Auto` construction-time fallback, for logs and the
    /// in-app A/B report (`hw` requested is not `hw` running).
    pub fn backends(&self) -> (&'static str, &'static str) {
        (self.dec().decoder.backend(), self.encoder.backend())
    }

    /// Fold the decoder's colour-conversion accumulator delta into
    /// [`Stages::decode_convert`]. Called after every seam call (`decode`,
    /// `drain`); `saturating_sub` keeps a rebuilt backend's restarted
    /// counter from running the delta backwards (and `rewind_to_us` zeroes
    /// the tracker when it swaps the instance, so no time is lost either
    /// way).
    fn account_decode_convert(&mut self) {
        let prev = self.dec().last_convert_ns;
        let now = self.dec().decoder.convert_ns();
        self.stages.decode_convert += now.saturating_sub(prev) as f64 / 1e9;
        self.dec_mut().last_convert_ns = now;
    }

    /// Encoder half of [`Self::account_decode_convert`] — reads the
    /// encoder seam's conversion accumulator after `encode`/`flush`.
    fn account_encode_convert(&mut self) {
        let now = self.encoder.convert_ns();
        self.stages.encode_convert += now.saturating_sub(self.last_enc_convert_ns) as f64 / 1e9;
        self.last_enc_convert_ns = now;
    }

    pub fn segmenter(&self) -> &Segmenter {
        &self.segmenter
    }

    /// Observe every composed picture before it is encoded.
    ///
    /// The planes are the encoder's own input — the display path uploads them
    /// as a texture, which is what makes screen and stream identical rather
    /// than merely similar. Replaces any previous sink.
    pub fn set_frame_sink(&mut self, sink: Box<dyn crate::frames::FrameSink>) {
        self.frame_sink = Some(sink);
    }

    /// Stream pictures nowhere: compose, hand them to the sink, drop them.
    ///
    /// This is the in-app display path. Audio is not muxed and the encoder is
    /// not asked for bytes, so nothing accumulates in the muxer and no
    /// segments appear in the output directory. Set it before stepping.
    pub fn set_frames_only(&mut self, on: bool) {
        self.frames_only = on;
    }

    pub fn dims(&self) -> (u32, u32) {
        self.compositor.renderer_size
    }

    /// Frame rate this stream encodes at. A source swap must match it: the
    /// encoder is created with it and cannot change mid-stream.
    pub fn frame_rate(&self) -> u32 {
        self.encoder_fps
    }

    /// Source position, in ms, that the produced stream's clock zero maps to.
    /// `0` for a normal start; the requested (or keyframe-aligned) position
    /// for a mid-song cast. The muxer anchors its first PTS at zero, so the
    /// cast status has to add this offset to the renderer's reported time.
    pub fn start_position_ms(&self) -> i64 {
        self.start_display_us / 1000
    }

    /// End of the source on its own timeline, in ms — the duration shown in
    /// the app's seek bar. This is the whole song, not just the produced
    /// tail, so a resume at 3:20 still shows a 5:14 duration.
    pub fn end_position_ms(&self) -> i64 {
        (self.media_end_us() + self.pts_offset_us).max(0) / 1000
    }

    /// Render, encode and publish exactly one source frame.
    ///
    /// Returns `false` once the source is exhausted. One call = one frame,
    /// so a caller can drive this from a thread and stop it cleanly.
    ///
    /// With [`Options::overlap`] this routes to the two-thread engine —
    /// the only branch in the pipeline between the two schedules; every
    /// other path (audio, cut, emit, rewind, finish) is shared code.
    pub fn step(&mut self) -> Result<bool> {
        if self.opts.overlap {
            self.step_overlap()
        } else {
            self.step_serial()
        }
    }

    /// The strictly serial loop: feed → demux → decode → pop pts → audio →
    /// cut check → render/composite → encode → publish, one frame per call.
    /// Byte-parity oracle for [`Self::step_overlap`] and the body both
    /// schedules ultimately drive.
    fn step_serial(&mut self) -> Result<bool> {
        if self.dec().index >= self.sample_count {
            return Ok(false);
        }
        // A settings change is a request to re-produce, not merely to
        // produce differently from here on: everything already muxed ahead of
        // live carries the old style and would be shown long after the user
        // changed it. Rewind *before* spending work on this frame.
        let live = self
            .compositor
            .live
            .lock()
            .map(|l| l.clone())
            .unwrap_or_default();
        self.apply_pending_swap(&live)?;
        if live.generation != self.applied_generation {
            self.applied_generation = live.generation;
            self.rewind_for_style_change()?;
        }

        let i = self.dec().index;
        self.dec_mut().index += 1;

        // Requirement 3: the style is the one shared state says *now*, not
        // the one the segment was opened with.
        self.apply_style(&live)?;

        // Record which frame went in *before* asking for a picture: with
        // display reordering the picture that comes back belongs to an
        // earlier frame than the one just fed, and this list is what pairs
        // them (see `pop_output_pts`).
        let fed_pts = self.pts_us[i];
        self.dec_mut().pending_pts.push(fed_pts);

        // Diagnostic: attribute this frame's wall time to the stages that
        // spent it. Demux and decode are timed here; the compute path
        // (render, composite, encode) and the residual (mux/segment) are
        // timed inside `emit_frame`, which receives this frame's start.
        let frame_wall = Instant::now();
        let t = Instant::now();
        let au = self
            .mp4
            .read_sample(self.video_track, i)
            .map_err(|e| anyhow!("read sample {i}: {e}"))?;
        let demux_s = t.elapsed().as_secs_f64();
        self.stages.demux += demux_s;

        let t = Instant::now();
        let decoded = self.dec_mut().decoder.decode(&au)?;
        let decode_s = t.elapsed().as_secs_f64();
        self.stages.decode += decode_s;
        self.account_decode_convert();
        let Some(frame) = decoded else {
            // Header-only, or — for a B-frame source — one of the first
            // `has_b_frames` samples whose picture is still being held for
            // display order. Nothing to encode *yet*; the picture arrives
            // from a later call to this same function.
            // No frame left this stage, so the whole-frame wall it spent
            // waiting in the decoder is decoder time.
            self.stages.mux += frame_wall.elapsed().as_secs_f64() - demux_s - decode_s;
            return Ok(true);
        };

        // Which frame is this picture? The decoder releases in display
        // order, so it is the pending frame with the smallest presentation
        // time — exactly the frame just fed when the stream has no
        // reordering, and an earlier one when it does.
        let video_pts_us = self.dec_mut().pop_output_pts()?;

        // Everything due before this picture goes out first, so a renderer
        // reading the stream sequentially never sees a frame land far ahead
        // of its sound.
        if !self.frames_only {
            // Nothing is muxed in display mode, so nothing may be queued:
            // `publish` is what drains this, and display never publishes.
            self.write_audio_up_to(self.to_display_us(video_pts_us))?;
        }

        if self.to_output_us(video_pts_us) < self.stale_floor_out_us() {
            // A picture the current segment already published — a leftover of
            // a rewind's warm-up, or one behind the cut. Its bytes are in the
            // earlier segment; muxing it here would step the timeline
            // backwards and hand the renderer a segment it cannot enter.
            // Not muxed, so the whole-frame wall is audio-up-to + pts pairing.
            self.stages.mux += frame_wall.elapsed().as_secs_f64() - demux_s - decode_s;
            self.recycle_frame(frame);
            return Ok(true);
        }

        let emitted = self.emit_frame(frame, video_pts_us, &live)?;
        // Residual = whole-frame wall minus the four stages this frame spent.
        // Per-frame deltas, not cumulative totals, so prior frames are never
        // double-counted.
        self.stages.mux += frame_wall.elapsed().as_secs_f64()
            - demux_s
            - decode_s
            - emitted.scale_s
            - emitted.render_composite_s
            - emitted.encode_s;
        Ok(true)
    }

    /// Apply a [`LiveStyle::swap`] request this loop has not consumed yet.
    ///
    /// The request lands at the write head: everything already produced — and
    /// everything the encoder still buffers — belongs to the old source and
    /// plays out first. A refusal keeps the old source running; the stream
    /// must not die because a file disappeared between validation and use.
    fn apply_pending_swap(&mut self, live: &LiveStyle) -> Result<bool> {
        if live.swap_id == self.applied_swap_id {
            return Ok(false);
        }
        let Some(req) = live.swap.as_ref() else {
            return Ok(false);
        };
        self.applied_swap_id = live.swap_id;
        match self.swap_source(req) {
            Ok(outcome) => {
                if let Ok(mut shared) = self.compositor.live.lock() {
                    shared.swap_report = Some(SwapReport {
                        swap_id: live.swap_id,
                        at_out_us: outcome.at_out_us,
                        at_display_us: outcome.at_display_us,
                        restart_display: req.restart_display,
                        duration_ms: req.duration_ms,
                    });
                }
                tracing::info!(
                    at_display_s = outcome.at_display_us as f64 / 1e6,
                    at_stream_s = outcome.at_out_us as f64 / 1e6,
                    "picture: source swapped in place"
                );
                Ok(true)
            }
            Err(e) => {
                tracing::error!("picture: source swap refused, keeping the old source: {e:#}");
                Ok(false)
            }
        }
    }

    /// Continue this stream from `req`'s source, in place.
    ///
    /// The renderer sees nothing new: the encoder keeps its reference chain,
    /// the muxer keeps its clock, the segmenter keeps its playlist and the URL
    /// does not change. Only the input side is replaced — container, sample
    /// tables, decoder, audio and lyrics — and the source is rebased so its
    /// first picture lands one frame after the last one fed.
    ///
    /// Refused (leaving the pipeline untouched) when the new source is not a
    /// picture size / frame rate this stream can continue at: those need a
    /// fresh encoder, and therefore a fresh stream.
    pub fn swap_source(&mut self, req: &SourceSwap) -> Result<SwapOutcome> {
        let frame_us = (1_000_000.0 / self.encoder_fps.max(1) as f64).round() as i64;
        let at_out_us = self.last_fed_out_us + frame_us;
        // A source change continues this song's clock; a song change restarts
        // it, so the new song begins at 0 while the stream clock runs on.
        let (at_display_us, display_offset_us) = if req.restart_display {
            (0, -at_out_us)
        } else {
            let display = at_out_us + self.display_offset_us;
            (display, self.display_offset_us)
        };
        let loaded = load_source(
            &req.source,
            req.video_offset_ms,
            req.accompaniment.as_deref(),
            req.audio_offset_ms,
            at_display_us,
            format!("switch at {}ms", at_display_us / 1000),
        )?;
        // The source may differ from the current one in size as long as it
        // fits the *same* output box: the decoder follows the source, the
        // encoder and lyric layer stay at the renderer's ceiling.
        let fitted = crate::scale::fit_height(loaded.width, loaded.height, self.opts.output_height);
        if fitted != self.compositor.renderer_size {
            return Err(anyhow!(
                "the new source is {}x{}, which fits {}x{}, but this stream is {}x{} — a \
                 different output picture size needs a fresh stream",
                loaded.width,
                loaded.height,
                fitted.0,
                fitted.1,
                self.compositor.renderer_size.0,
                self.compositor.renderer_size.1
            ));
        }
        if loaded.fps != self.encoder_fps {
            return Err(anyhow!(
                "the new source is {} fps, but this stream encodes {} fps — a different \
                 frame rate needs a fresh stream",
                loaded.fps,
                self.encoder_fps
            ));
        }
        // Open the new decoder *and* encoder before touching any state, so a
        // failure here leaves the running stream exactly as it was. The
        // encoder is replaced rather than continued: it may hold pictures of
        // the old source behind its pipeline delay, and its first output for
        // the new one is an IDR — which is also the segment a client can
        // enter at the switch. Nothing is lost: the old encoder is flushed
        // under the old clock before it goes.
        let decoder = VideoDecoder::open(
            &loaded.codec,
            self.opts.hw.decode,
            loaded.width,
            loaded.height,
            loaded.fps,
            &loaded.header,
        )
        .context("create decoder for the new source")?;
        let encoder = FrameEncoder::new(fitted.0, fitted.1, loaded.fps, self.opts.hw.encode)
            .context("create encoder for the new source")?;

        // The worker owns the old decoder and its queued frames belong to the
        // old source; bring that state home and drop it.
        self.stop_engine(false, &LiveStyle::default())?;

        // Drain the old encoder through the *old* mapping, then close the
        // segment exactly at the switch, so every access unit is stamped
        // against the source it came from.
        let tail = self.encoder.flush().context("flush the old encoder")?;
        for au in tail {
            self.publish(au)?;
        }
        self.cut(at_out_us)?;

        self.encoder = encoder;
        self.mp4 = loaded.mp4;
        self.video_track = loaded.video_track;
        self.sample_count = loaded.sample_count;
        self.dts_us = loaded.dts_us;
        self.pts_us = loaded.pts_us;
        self.audio = loaded.audio;
        self.decoder_header = loaded.header;
        self.pts_offset_us = req.video_offset_ms.saturating_mul(1000);
        self.audio_start_us = loaded.audio_start_us;
        // Rebase the new source onto the stream clock: its first picture is
        // `at_out_us`, which opens the next segment.
        self.source_zero_us = loaded.start_pts_us - at_out_us;
        self.display_offset_us = display_offset_us;
        self.drop_before_out_us = at_out_us;
        self.dec = Some(DecodePart {
            decoder,
            pending_pts: Vec::new(),
            index: loaded.decode_base,
            last_convert_ns: 0,
        });
        self.source_size = (loaded.width, loaded.height);
        self.scale_plan = None;
        self.compositor.doc = req.doc.clone();
        self.force_first_idr = false;
        self.finished = false;
        Ok(SwapOutcome {
            at_display_us,
            at_out_us,
        })
    }

    /// Rebuild the lyric renderer for a new face if one arrived, and apply
    /// the current style. Split out because the end-of-stream drain has to
    /// do exactly what a normal step does.
    fn apply_style(&mut self, live: &LiveStyle) -> Result<()> {
        if !live.font_data.is_empty() && !Arc::ptr_eq(&live.font_data, &self.applied_font) {
            // A face change is a rebuild, not a mutation: `LyricRenderer`
            // parses the TTF on construction. Rebuild once per change, then
            // carry the Arc so the next frame compares equal.
            let (w, h) = self.compositor.renderer_size;
            let font_size = (h as f32 / 480.0 * 28.0).clamp(24.0, 96.0);
            let current_style = live.style.clone();
            self.compositor.renderer = LyricRenderer::new(RenderConfig {
                width: w,
                height: h,
                font_data: (*live.font_data).clone(),
                font_size,
                vertical_padding: 16.0,
                horizontal_padding: 24.0,
                style: current_style,
            })
            .context("rebuild lyric renderer for a new face")?;
            self.applied_font = Arc::clone(&live.font_data);
        }
        self.compositor.renderer.set_style(live.style.clone());
        Ok(())
    }

    /// Scale one decoded frame to the renderer's output size.
    ///
    /// The returned frame owns reused output-size buffers; the caller must
    /// hand it back through [`Self::release_frame`] after encoding so the
    /// next frame allocates nothing. The source frame stays untouched and is
    /// still the decoder's to recycle.
    fn take_scaled_frame(&mut self, src: &Frame) -> Result<Frame> {
        let (dw, dh) = self.compositor.renderer_size;
        if let Some(yuv) = src.yuv.as_ref() {
            let plan = match self.scale_plan.take() {
                Some(plan) if plan.matches(yuv.width, yuv.height, dw, dh) => plan,
                _ => YuvScalePlan::new(yuv.width, yuv.height, dw, dh),
            };
            let mut dst = self.scaled_yuv.take().unwrap_or_default();
            scale_yuv420(yuv, &plan, &mut dst);
            self.scale_plan = Some(plan);
            Ok(Frame {
                width: dw,
                height: dh,
                rgba: Vec::new(),
                yuv: Some(dst),
            })
        } else {
            let mut dst = std::mem::take(&mut self.scaled_rgba);
            scale_rgba(&src.rgba, src.width, src.height, &mut dst, dw, dh);
            Ok(Frame {
                width: dw,
                height: dh,
                rgba: dst,
                yuv: None,
            })
        }
    }

    /// Return a frame to its owner after encoding.
    ///
    /// `original` is `Some` only when [`Self::take_scaled_frame`] produced a
    /// separate output frame; the decoder's frame goes back to the decoder
    /// and the scaled buffers go back to the pipeline. Without scaling the
    /// frame itself is recycled, exactly as before.
    fn release_frame(&mut self, frame: Frame, original: Option<Frame>) {
        if let Some(original) = original {
            self.recycle_frame(original);
            if let Some(yuv) = frame.yuv {
                self.scaled_yuv = Some(yuv);
            } else {
                self.scaled_rgba = frame.rgba;
            }
        } else {
            self.recycle_frame(frame);
        }
    }

    /// Burn the lyric layer into one decoded picture, encode it and publish
    /// it under its *presentation* time. Shared by the normal feed loop and
    /// the end-of-stream drain so both behave identically.
    fn emit_frame(
        &mut self,
        mut frame: Frame,
        video_pts_us: i64,
        live: &LiveStyle,
    ) -> Result<Emitted> {
        // Lyrics are keyed to the audio/display timeline; the picture is on
        // the source video timeline. The app pairs them with
        // `video_position = display_position - offset`, so the inverse is
        // `display_position = video_position + offset` — a negative offset
        // (video ahead of the song) must move the lyric clock *back*, not
        // forward.
        let lyric_pos_ms = (self.to_display_us(video_pts_us)
            - self.opts.lyric_offset_ms.saturating_mul(1000))
            / 1000;
        // A source swap takes over one frame after this picture, so the
        // encoder never sees a repeated input timestamp.
        self.last_fed_out_us = self.last_fed_out_us.max(self.to_output_us(video_pts_us));

        // A start between source entry points decodes from the previous IDR
        // and drops the pre-start pictures. The first surviving one may be a
        // P/B frame, which cannot open segment 0 for a black-box renderer;
        // openh264 can be told to make *this* output an IDR instead.
        if self.force_first_idr {
            if !self.encoder.force_keyframe() {
                return Err(anyhow!(
                    "mid-song start needs a forced IDR, but this encoder cannot force one"
                ));
            }
            self.force_first_idr = false;
        }

        // The decoder runs at the source size; the lyric layer and encoder
        // run at the renderer's ceiling. Scale once here, before compositing,
        // so the burned-in layer is drawn at the resolution the TV accepts
        // rather than being shrunk after the fact. The original frame still
        // belongs to the decoder and is recycled after the scaled picture has
        // been encoded.
        let (out_w, out_h) = self.compositor.renderer_size;
        let mut original: Option<Frame> = None;
        let mut scale_s = 0.0;
        if (frame.width, frame.height) != (out_w, out_h) {
            if (frame.width, frame.height) != self.source_size {
                return Err(anyhow!(
                    "decoder produced {}x{} but the source is {}x{}",
                    frame.width,
                    frame.height,
                    self.source_size.0,
                    self.source_size.1
                ));
            }
            original = Some(frame);
            let t = Instant::now();
            frame = self.take_scaled_frame(original.as_ref().expect("just stored"))?;
            scale_s = t.elapsed().as_secs_f64();
            self.stages.scale += scale_s;
        }

        // Draw the lyric layer into the renderer's reused buffer and
        // composite it over the video frame — zero copies, zero
        // per-frame allocations on the layer path (the layer buffer lives in
        // `LyricRenderer` and round-trips through `from_vec`/`take`).
        //
        // Split at the closure boundary (zero copies — the layer pointer
        // already travels through it): everything before the closure is
        // render (lazy clear of the previous frame's dirty rows + raster),
        // the closure's own span is composite. `render_composite` stays
        // their exact sum. Both halves operate only on the renderer's dirty
        // rows: the clear zeroes what the last frame wrote and the blend
        // walks only the rows that can be non-transparent — byte-identical
        // to the old full-frame fill+blend (rows outside the set are
        // all-zero by the renderer's invariant; the debug scan and the
        // lyric-fidelity gates pin it).
        //
        // Hardware-decoded frames arrive as planes: the closure converts
        // the band's rows (±1 so the 4:2:0 cells straddling the band edges
        // average converted neighbours), blends the exact dirty rows, and
        // writes the band back into the planes. Everything outside stays
        // the decoder's own bytes — no full-frame round-trip (requirement
        // 5's decode lever; requirement 1's math is untouched inside the
        // band, and outside it the picture is closer to the source).
        let width = out_w as usize;
        let height = out_h as usize;
        if frame.yuv.is_some() {
            let (render_draw_s, composite_s) =
                self.compositor
                    .compose(&mut frame, lyric_pos_ms, live.enable_progress)?;
            let render_composite_s = render_draw_s + composite_s;

            let (sink_w, sink_h) = self.compositor.renderer_size;
            if let Some(mut sink) = self.frame_sink.take() {
                let view =
                    crate::frames::ComposedFrame::Yuv(frame.yuv.as_ref().expect("checked above"));
                sink.frame(view, sink_w, sink_h, video_pts_us);
                self.frame_sink = Some(sink);
            }

            if self.frames_only {
                self.release_frame(frame, original.take());
                return Ok(Emitted {
                    scale_s,
                    render_composite_s,
                    encode_s: 0.0,
                });
            }

            let t = Instant::now();
            let outs = if self.encoder.takes_yuv() {
                self.encoder
                    .encode_yuv(frame.yuv.as_ref().expect("checked above"), video_pts_us)?
            } else {
                // Software encoder behind a hardware decoder: one full
                // convert into the reused scratch, then the RGBA path
                // unchanged (the pairing the probe can select; never the
                // measured shipping path).
                let yuv = frame.yuv.as_ref().expect("checked above");
                yuv420_to_rgba(
                    &yuv.y,
                    &yuv.chroma_view(),
                    yuv.y_stride,
                    width,
                    height,
                    &mut self.compositor.band_rgba,
                );
                self.encoder
                    .encode(&self.compositor.band_rgba, video_pts_us)?
            };
            let encode_s = t.elapsed().as_secs_f64();
            self.release_frame(frame, original.take());

            for au in outs {
                self.publish(au)?;
            }
            self.stages.render_composite += render_composite_s;
            self.stages.render_draw += render_draw_s;
            self.stages.composite += composite_s;
            self.stages.encode += encode_s;
            self.account_encode_convert();
            return Ok(Emitted {
                scale_s,
                render_composite_s,
                encode_s,
            });
        }
        let (render_draw_s, composite_s) =
            self.compositor
                .compose(&mut frame, lyric_pos_ms, live.enable_progress)?;
        let render_composite_s = render_draw_s + composite_s;

        let t = Instant::now();
        if let Some(mut sink) = self.frame_sink.take() {
            let (sink_w, sink_h) = self.compositor.renderer_size;
            sink.frame(
                crate::frames::ComposedFrame::Rgba(&frame.rgba),
                sink_w,
                sink_h,
                video_pts_us,
            );
            self.frame_sink = Some(sink);
        }
        if self.frames_only {
            self.release_frame(frame, original.take());
            return Ok(Emitted {
                scale_s,
                render_composite_s,
                encode_s: 0.0,
            });
        }
        let outs = self.encoder.encode(&frame.rgba, video_pts_us)?;
        let encode_s = t.elapsed().as_secs_f64();
        self.release_frame(frame, original.take());

        // Every access unit the backend produced for this call, stamped
        // with *its own* pts (`EncodedAu::pts_us`). Software produces exactly
        // the picture just composited — its pts is `video_pts_us`, byte-for-
        // byte the behaviour before the seam existed. Hardware may return
        // an earlier frame's bytes now (its input format disclosed a
        // pipeline delay); muxing them under the current picture's time
        // would drift the burned lyrics off the music (requirement 1), so
        // the codec-echoed pts is the only honest stamp.
        for au in outs {
            self.publish(au)?;
        }

        // Account this frame's compute stages. The mux residual (publish loop
        // + any overhead `emit_frame` itself added) is left to the caller
        // (`step`), which owns the whole-frame wall it starts before demux.
        self.stages.render_composite += render_composite_s;
        self.stages.render_draw += render_draw_s;
        self.stages.composite += composite_s;
        self.stages.encode += encode_s;
        self.account_encode_convert();
        Ok(Emitted {
            scale_s,
            render_composite_s,
            encode_s,
        })
    }

    /// Cut (if this is a keyframe past the first segment) and mux one
    /// encoded access unit, exactly as the frame loop always has — split
    /// out so the end-of-stream flush publishes the hardware encoder's
    /// buffered tail through the identical path.
    ///
    /// Cut on keyframes: each segment then opens with PAT/PMT (the muxer
    /// emits PSI immediately before every keyframe) *and* with a picture a
    /// client can start decoding from. Cutting anywhere else would hand a
    /// renderer a segment it cannot enter.
    fn publish(&mut self, au: EncodedAu) -> Result<()> {
        // Gate on video having been muxed — never on `pending` being
        // non-empty. `step` writes this frame's audio into `pending` *before*
        // the picture is encoded, so at the very first keyframe `pending`
        // already holds audio + PSI: a pending-based test would publish an
        // audio-only, zero-duration segment 0 with no picture and no PCR (the
        // muxer carries PCR only with video packets, muxer.rs `first && pid
        // == VIDEO_PID`). A renderer starting on that stub never reaches
        // PLAYING — verified against a real TV, which played the identical
        // stream the moment the stub segment was dropped from the playlist.
        let out_us = self.to_output_us(au.pts_us);
        if au.is_keyframe && self.frames > 0 {
            self.cut(out_us)?;
        }
        // The muxer's clock is the stream clock: both streams are rebased onto
        // it, and a source swap rebases `source_zero_us` instead of moving the
        // clock, so the timeline runs on through the change.
        self.mux.write_sample(&au.data, out_us, au.is_keyframe)?;
        self.pending.extend(self.mux.writer_mut().drain());
        self.frames += 1;
        self.last_published_out_us = out_us;
        self.produced_end_out_us = self.produced_end_out_us.max(out_us);
        Ok(())
    }

    /// Mux every audio AU whose presentation time has arrived.
    fn write_audio_up_to(&mut self, upto_us: i64) -> Result<()> {
        let Some(a) = self.audio.as_mut() else {
            return Ok(());
        };
        while a.next < a.dts().len() && a.dts()[a.next] + a.offset_us <= upto_us {
            let j = a.next;
            a.next += 1;
            let params = a.params();
            let dts = a.dts()[j];
            let raw = a.read_au(j)?;
            let head = adts::header(&params, raw.len())
                .map_err(|e| anyhow!("ADTS header for sample {j}: {e}"))?;
            let mut framed = Vec::with_capacity(7 + raw.len());
            framed.extend_from_slice(&head);
            framed.extend_from_slice(&raw);
            self.mux
                .write_audio_sample(
                    &framed,
                    dts + a.offset_us - self.start_display_us + self.output_offset_us,
                )?;
            self.pending.extend(self.mux.writer_mut().drain());
        }
        Ok(())
    }

    /// Stream (output) time of a presentation time from the current source.
    fn to_output_us(&self, source_pts_us: i64) -> i64 {
        source_pts_us - self.source_zero_us + self.output_offset_us
    }

    /// Earliest output time a picture may carry, in stream time.
    fn stale_floor_out_us(&self) -> i64 {
        self.last_cut_out_us.max(self.drop_before_out_us)
    }

    /// Song (display) time of a presentation time from the current source.
    /// The audio track is already on this clock; the picture is not until its
    /// offset is added.
    fn to_display_us(&self, source_pts_us: i64) -> i64 {
        source_pts_us + self.pts_offset_us
    }

    /// Act on a bumped [`LiveStyle::generation`].
    ///
    /// The anchor is the wall clock, because requirement 4 makes the
    /// renderer's true position unknowable: everything produced within
    /// [`STYLE_REWIND_MARGIN_SECONDS`] of "now" is the window it is showing.
    fn rewind_for_style_change(&mut self) -> Result<()> {
        if self.cut_starts.is_empty() {
            // Nothing published yet — the change simply lands in the frames
            // we have not produced, which is the cheap case.
            return Ok(());
        }
        let elapsed_us = self.active_elapsed_us();
        let margin_us = (self.opts.style_rewind_margin_s * 1_000_000.0) as i64;
        // The wall clock is relative to when this pipeline started producing,
        // while the stream clock starts at output zero. Anchor the target to
        // the stream start so a settings change rewinds into the tail this
        // stream actually published.
        self.rewind_to_us((elapsed_us - margin_us).max(0))
    }

    /// Move the write head back to the last published segment starting at or
    /// before `target_out_us` and re-produce from there.
    ///
    /// Nothing is *removed* from the playlist: the segments are overwritten
    /// under their existing names, so a renderer mid-buffer sees a list that
    /// only ever grows and re-fetches the tail when it gets to it.
    fn rewind_to_us(&mut self, target_out_us: i64) -> Result<()> {
        let Some(k) = self.cut_starts.iter().rposition(|&s| s <= target_out_us) else {
            return Ok(());
        };
        let boundary = self.cut_starts[k];
        let boundary_display = boundary + self.display_offset_us;
        // The earliest sample, in *decode* order, whose presentation time
        // reaches the boundary. With reordering, frames either side of the
        // boundary interleave in decode order, and resuming at the earliest
        // one whose *pts* qualifies guarantees every display frame from the
        // boundary onward is re-produced (later-arriving ones with pts below
        // it are dropped by the `last_cut_out_us` check). Without reordering
        // this is the plain "first display time ≥ boundary" search.
        let Some(j) = (0..self.pts_us.len())
            .filter(|&n| self.to_output_us(self.pts_us[n]) >= boundary)
            .min()
        else {
            return Ok(());
        };
        if j >= self.dec().index {
            // We have not reached it; there is nothing stale to replace.
            return Ok(());
        }

        self.segmenter.reset_from(k as u64)?;
        self.dec_mut().index = j;
        self.last_cut_out_us = boundary;
        self.drop_before_out_us = boundary;
        self.pending.clear();
        self.finished = false;
        if let Some(a) = self.audio.as_mut() {
            let audio_boundary = boundary_display.max(self.audio_start_us);
            let next = a
                .dts()
                .iter()
                .position(|&t| t + a.offset_us >= audio_boundary)
                .unwrap_or(a.dts().len());
            // FLAC's cursor cannot be moved by index: this re-opens, seeks to
            // the pre-roll AU and replays its history, so the next AU handed
            // out is exactly `next` with a valid MDCT boundary.
            a.seek_to(next)?;
        }

        // Two stateful decoders/encoders sit in this loop and neither can be
        // rewound by rewinding the byte offsets.
        //
        // The *encoder* is replaced outright: a fresh one opens on an IDR, and
        // segment `k` may only begin on a picture a client can enter mid-song.
        // Rebuilding through the seams re-applies `opts.hw` identically to the
        // initial open — a hardware path that opened before reopens now, and
        // one that fell back stays on software (requirement 3: a settings
        // change re-produces, it does not redefine the backend).
        let (w, h) = self.compositor.renderer_size;
        self.encoder = FrameEncoder::new(w, h, self.encoder_fps, self.opts.hw.encode)
            .context("rebuild encoder")?;
        // Fresh backend, restarted conversion counter — the stage delta
        // tracker must restart with it or the next fold would misattribute.
        self.last_enc_convert_ns = 0;

        // The *decoder* holds reference pictures. Feeding it an old P-frame
        // without them would decode to noise, so it is rebuilt and walked
        // forward from the last source IDR at or before the boundary — at most
        // one GOP of discarded decode, and never more than the segment we are
        // about to re-produce anyway.
        let base = (0..=j).rev().find(|&n| self.au_is_idr(n)).unwrap_or(j);
        let codec = self
            .mp4
            .video_codec()
            .expect("gated at open: a pipeline only exists for a decodable codec")
            .clone();
        // The decoder follows the *source* size, not the renderer's output
        // size: downscaling happens in `emit_frame`, after decode.
        let (sw, sh) = self.source_size;
        let mut decoder = VideoDecoder::open(
            &codec,
            self.opts.hw.decode,
            sw,
            sh,
            self.encoder_fps,
            &self.decoder_header,
        )
        .context("rebuild decoder")?;
        // The frames the *old* decoder was still holding will never come out
        // of the new one; only its own feed bookkeeping matters now.
        self.dec_mut().pending_pts.clear();
        for n in base..j {
            let au = self
                .mp4
                .read_sample(self.video_track, n)
                .map_err(|e| anyhow!("read sample {n}: {e}"))?;
            let fed_pts = self.pts_us[n];
            self.dec_mut().pending_pts.push(fed_pts);
            if let Some(f) = decoder.decode(&au)? {
                // Discarded — its bytes are already published in an earlier
                // segment. The pop keeps the pairing list in step with what
                // the decoder has released, so the first picture that *is*
                // emitted gets its own timestamp and not this one's.
                let _ = self.dec_mut().pop_output_pts()?;
                decoder.recycle(f);
            }
        }
        self.dec_mut().decoder = decoder;
        // Restarted counter with the rebuilt instance — see the encoder's
        // identical reset above.
        self.dec_mut().last_convert_ns = 0;

        tracing::debug!(
            "style change: rewound to segment {k} at {boundary}us (sample {j}, GOP base {base})"
        );
        Ok(())
    }

    /// Whether source sample `n` is an entry point a decoder may start cold
    /// at — an IDR for H.264, a sync/keyframe sample for AV1.
    ///
    /// The two codecs look in different places on purpose: H.264 has NALs to
    /// scan (authoritative, and immune to a `stss` table that lags or is
    /// missing), while AV1 samples are OBU streams with no layer *to* scan
    /// cheaply — mp4's `stss` is the container's own word for "decoder may
    /// enter here", and a track without it marks every sample sync, which is
    /// true for an all-intra file.
    fn au_is_idr(&mut self, n: usize) -> bool {
        sample_is_idr(&self.mp4, self.video_track, n)
    }

    /// Drain the in-progress segment and publish it.
    fn cut(&mut self, at_out_us: i64) -> Result<()> {
        let bytes = std::mem::take(&mut self.pending);
        if bytes.is_empty() {
            return Ok(());
        }
        // PES emission always writes whole 188-byte packets, but a trailing
        // partial write would be undecodable; refuse to publish one rather
        // than emit a segment a client stalls on.
        if bytes.len() % 188 != 0 {
            return Err(anyhow!(
                "segment is {} bytes, not a whole number of 188-byte packets",
                bytes.len()
            ));
        }
        let seq = self.segmenter.segment_count();
        let start = self.last_cut_out_us;
        let dur_s = (at_out_us - start).max(0) as f64 / 1_000_000.0;
        self.last_cut_out_us = at_out_us;
        if self.cut_starts.len() as u64 == seq {
            self.cut_starts.push(start);
        }
        self.segmenter.push(&bytes, dur_s)?;
        Ok(())
    }

    // ---- Cross-frame overlap: the two-thread schedule -------------------
    // See [`Engine`] for the shape and [`Options::overlap`] for why.

    /// Bring the decode worker up if it is down.
    ///
    /// Spawn ships the read-only tables (dts/pts, container handle, feed
    /// bounds) by clone and hands the decode state over a one-slot setup
    /// channel, so a spawn failure can put [`Self::dec`] back before the
    /// error surfaces — the pipeline stays usable, just serial.
    fn ensure_engine(&mut self) -> Result<()> {
        if self.engine.is_some() {
            return Ok(());
        }
        let part = self.dec.take().expect("decode state home to spawn engine");
        let (item_tx, item_rx) = sync_channel::<DecMsg>(2);
        let (recycle_tx, recycle_rx) = sync_channel::<Frame>(4);
        let (setup_tx, setup_rx) = sync_channel::<DecodePart>(1);
        let abort = Arc::new(AtomicBool::new(false));
        let err = Arc::new(Mutex::new(None));
        let paced = self.engine_paced;
        let spawned = std::thread::Builder::new()
            .name("picture-decode".into())
            .spawn({
                let mp4 = Arc::clone(&self.mp4);
                let video_track = self.video_track;
                let sample_count = self.sample_count;
                let dts_us = self.dts_us.clone();
                let pts_us = self.pts_us.clone();
                let lead_seconds = self.opts.lead_seconds;
                // Feed pacing is measured on the stream clock, so it keeps
                // meaning the same thing across a source swap.
                let clock = FeedClock {
                    start_display_us: self.start_display_us,
                    pts_offset_us: self.pts_offset_us,
                };
                let started = self.started;
                let paused_us = Arc::clone(&self.paused_us);
                let abort = Arc::clone(&abort);
                let err = Arc::clone(&err);
                move || {
                    let part = setup_rx
                        .recv()
                        .expect("setup channel: pipeline sends decode state");
                    decode_worker(
                        part,
                        mp4,
                        video_track,
                        sample_count,
                        dts_us,
                        pts_us,
                        lead_seconds,
                        clock,
                        started,
                        paused_us,
                        paced,
                        abort,
                        err,
                        item_tx,
                        recycle_rx,
                    )
                }
            });
        let handle = match spawned {
            Ok(handle) => handle,
            Err(e) => {
                self.dec = Some(part);
                return Err(anyhow!("spawn decode worker: {e}"));
            }
        };
        if let Err(setup) = setup_tx.send(part) {
            self.dec = Some(setup.0);
            return Err(anyhow!("decode worker gone before setup"));
        }
        self.engine = Some(Engine {
            handle: Some(handle),
            items: item_rx,
            recycle_tx,
            abort,
            err,
        });
        Ok(())
    }

    /// One overlapped frame: keep the worker in step with style state, then
    /// consume its next message through the serial continuation.
    fn step_overlap(&mut self) -> Result<bool> {
        if self.engine.is_none() && self.dec().index >= self.sample_count {
            // Nothing left to feed and no worker feeding — the serial loop's
            // own first check, in its own position (before the generation
            // check). With a worker up, the feed state travels *with it*;
            // its queue closing at EOS is the exhausted signal, handled
            // after `recv` below.
            return Ok(false);
        }
        let live = self
            .compositor
            .live
            .lock()
            .map(|l| l.clone())
            .unwrap_or_default();
        self.apply_pending_swap(&live)?;
        if live.generation != self.applied_generation {
            // Requirement 3, observed exactly where the serial step observed
            // it — before this frame's continuation. The queued frames are
            // consumed first (serial would have finished them before it saw
            // the bump; this continues them under the new style), then the
            // *same* rewind code runs on the reassembled pipeline, and the
            // next `ensure_engine` respawns the worker at the rewound
            // position. Rewind logic itself never changes. No exhausted
            // check after the rewind on purpose: a rewind would otherwise
            // leave an already-reset tail unreproduced — the respawn below
            // always runs, and a worker spawned at `index == sample_count`
            // simply closes its queue so this fn returns `false`.
            self.applied_generation = live.generation;
            self.stop_engine(true, &live)?;
            self.rewind_for_style_change()?;
        }
        self.ensure_engine()?;
        // Blocking wait: the worker paces itself (paced runs) or runs free
        // (RTF runs), so there is nothing else for the control thread to do.
        // A disconnect here means the worker reached the source's end — its
        // own error or panic arrives through `join_engine` instead.
        let msg = match self.engine.as_ref().expect("engine up").items.recv() {
            Ok(msg) => msg,
            Err(_) => {
                self.join_engine()?;
                return Ok(false);
            }
        };
        self.consume_msg(msg, &live)
    }

    /// Consume one worker message through the serial continuation: style,
    /// stage times, then audio → cut check → render/composite → encode →
    /// publish, with the mux residual measured from *this call's* wall. The
    /// queue wait between worker and control is scheduling, not stage time —
    /// each side already accounts its own half of the frame, so the stage
    /// totals keep the serial loop's meaning.
    fn consume_msg(&mut self, msg: DecMsg, live: &LiveStyle) -> Result<bool> {
        let control_wall = Instant::now();
        // Serial order: the style is the one shared state says *now*
        // (requirement 3), applied before anything renders.
        self.apply_style(live)?;
        match msg {
            DecMsg::Timed(times) => {
                self.stages.demux += times.demux_s;
                self.stages.decode += times.decode_s;
                self.stages.decode_convert += times.decode_convert_s;
                // A picture-less feed left nothing to emit; serial folded
                // its whole-frame wall into `mux`, and misc carries exactly
                // that residual.
                self.stages.mux += times.misc_s;
            }
            DecMsg::Frame(item) => {
                self.stages.demux += item.times.demux_s;
                self.stages.decode += item.times.decode_s;
                self.stages.decode_convert += item.times.decode_convert_s;
                self.stages.mux += item.times.misc_s;
                let video_pts_us = item.video_pts_us;
                let frame = item.frame;

                // Everything due before this picture goes out first, so a
                // renderer reading the stream sequentially never sees a
                // frame land far ahead of its sound.
                if !self.frames_only {
                    // Nothing is muxed in display mode, so nothing may be queued:
                    // `publish` is what drains this, and display never publishes.
                    self.write_audio_up_to(self.to_display_us(video_pts_us))?;
                }
                if self.to_output_us(video_pts_us) < self.stale_floor_out_us() {
                    // The serial staleness cut: a picture an earlier segment
                    // already published (a rewarm leftover, or one behind
                    // the cut) is recycled, not muxed — its bytes would step
                    // the timeline backwards.
                    self.stages.mux += control_wall.elapsed().as_secs_f64();
                    self.recycle_frame(frame);
                    return Ok(true);
                }
                let emitted = self.emit_frame(frame, video_pts_us, live)?;
                // Residual = this call's wall minus the compute it spent,
                // per-frame, never double-counting prior frames.
                self.stages.mux += control_wall.elapsed().as_secs_f64()
                    - emitted.render_composite_s
                    - emitted.encode_s;
                return Ok(true);
            }
        }
        Ok(true)
    }

    /// Tear the engine down and bring the decode state home.
    ///
    /// `emit` decides the queue's fate: `true` runs every queued message
    /// through the exact consume path first (a style change — serial would
    /// have finished those frames before it observed the bump, and the
    /// rewind that follows may overwrite their bytes anyway); `false` drops
    /// them and recycles their pictures straight back to the decoder
    /// (`finish` — a serial loop stopped between steps would simply never
    /// have produced them).
    fn stop_engine(&mut self, emit: bool, live: &LiveStyle) -> Result<()> {
        let Some(engine) = self.engine.take() else {
            return Ok(());
        };
        engine
            .abort
            .store(true, std::sync::atomic::Ordering::Relaxed);
        let mut salvage: Vec<Frame> = Vec::new();
        loop {
            match engine.items.try_recv() {
                Ok(msg) => {
                    if emit {
                        self.consume_msg(msg, live)?;
                    } else if let DecMsg::Frame(item) = msg {
                        salvage.push(item.frame);
                    }
                }
                Err(TryRecvError::Empty) => {
                    if engine.handle.as_ref().map_or(true, |h| h.is_finished()) {
                        // Worker exited with an empty queue — nothing more
                        // can arrive.
                        break;
                    }
                    std::thread::sleep(std::time::Duration::from_millis(1));
                }
                Err(TryRecvError::Disconnected) => break,
            }
        }
        self.engine = Some(engine);
        self.join_engine()?;
        if let Some(dec) = self.dec.as_mut() {
            for frame in salvage {
                dec.decoder.recycle(frame);
            }
        }
        Ok(())
    }

    /// Take the decode state back from the worker and surface its story.
    ///
    /// The channel only said "closed"; this says *why*: the worker's first
    /// recorded error, or its panic. On success the part is installed so
    /// every serial path after this point — `rewind_to_us`, `drain_tail`,
    /// the next `ensure_engine` — sees home state, exactly as it would
    /// between two serial steps.
    fn join_engine(&mut self) -> Result<()> {
        let Some(mut engine) = self.engine.take() else {
            return Ok(());
        };
        engine
            .abort
            .store(true, std::sync::atomic::Ordering::Relaxed);
        let joined = engine.handle.take().map(|handle| handle.join());
        match joined {
            Some(Ok(part)) => self.dec = Some(part),
            Some(Err(panic)) => {
                let message = panic
                    .downcast_ref::<&str>()
                    .map(|s| (*s).to_string())
                    .or_else(|| panic.downcast_ref::<String>().cloned())
                    .unwrap_or_else(|| "non-string panic".to_string());
                return Err(anyhow!(
                    "decode worker panicked: {message} \
                     (decode state lost — this pipeline cannot continue)"
                ));
            }
            None => {}
        }
        if let Some(message) = engine.err.lock().ok().and_then(|mut slot| slot.take()) {
            return Err(anyhow!("decode worker: {message}"));
        }
        Ok(())
    }

    /// Return a decoded picture to whoever will decode the next one: the
    /// engine's recycle channel while the worker runs, the decoder itself
    /// when the state is home (every serial path).
    fn recycle_frame(&mut self, frame: Frame) {
        if let Some(engine) = self.engine.as_ref() {
            // `try_send`, never a blocking send: a full channel means the
            // worker's own recycle drain is behind, and blocking here could
            // deadlock against its item send. Dropping one frame only costs
            // the decoder a pool refill.
            let _ = engine.recycle_tx.try_send(frame);
        } else if let Some(dec) = self.dec.as_mut() {
            dec.decoder.recycle(frame);
        }
        // Neither home nor engine (the worker panicked its state away): the
        // frame simply returns to the codec.
    }

    /// Run the source to completion and publish the final segment + ENDLIST.
    pub fn run(&mut self) -> Result<PipelineStats> {
        while self.step()? {}
        self.finish()
    }

    /// Produce ahead of the wall clock until the source runs out or `stop`
    /// is raised.
    ///
    /// This is the shape a cast session actually wants. [`Self::run`] races to
    /// the end of the song, which is the right way to *measure* throughput;
    /// live it would burn through [`LEAD_SECONDS`] of head start, finish, and
    /// then have nothing left to re-produce when the user changes a setting —
    /// requirement 3 would silently stop working exactly when it is needed.
    ///
    /// Pacing costs nothing against requirement 5: the real-time factor is a
    /// property of the *pipeline* (how fast one second of content can be
    /// produced), measured by [`Self::run`], not of a loop that is
    /// deliberately waiting. Here the guarantee it gives is the stronger one —
    /// the renderer can never catch up, so it is never waiting on us.
    pub fn run_paced(&mut self, stop: &AtomicBool, pause: &AtomicBool) -> Result<PipelineStats> {
        use std::time::Duration;
        let mut pause_since: Option<Instant> = None;
        while !stop.load(Ordering::Relaxed) {
            if pause.load(Ordering::Relaxed) {
                if pause_since.is_none() {
                    pause_since = Some(Instant::now());
                }
                // Do not produce a single frame while the renderer is paused:
                // otherwise the HLS live edge advances and resuming starts
                // wherever the producer got to, not where the user paused.
                std::thread::sleep(Duration::from_millis(20));
                continue;
            }
            if let Some(since) = pause_since.take() {
                self.paused_us
                    .fetch_add(since.elapsed().as_micros() as u64, Ordering::Relaxed);
            }
            if !self.paced_step()? {
                break;
            }
        }
        if let Some(since) = pause_since {
            self.paused_us
                .fetch_add(since.elapsed().as_micros() as u64, Ordering::Relaxed);
        }
        self.finish()
    }

    /// Wall time since production started, excluding every paused stretch.
    fn active_elapsed_us(&self) -> i64 {
        active_elapsed_us(self.started, &self.paused_us)
    }

    /// One iteration of [`Self::run_paced`]: sleep while ahead of the wall
    /// clock, otherwise produce a frame.
    ///
    /// Returns `false` only when the source is exhausted — sleeping counts as
    /// progress, because keeping the head ahead of live *is* the work. Split
    /// out so a caller can interleave something else (a settings change, a
    /// stop check) without giving up the pacing contract.
    pub fn paced_step(&mut self) -> Result<bool> {
        self.update_headroom();
        if self.opts.overlap {
            // The worker paces itself against the same lead budget before
            // each feed, so the control thread's only job here is consuming —
            // and the caller still gets control back once per frame to check
            // its stop flag or poll state, exactly as the serial branch does.
            self.engine_paced = true;
            let result = self.step_overlap();
            self.update_headroom();
            return result;
        }
        use std::time::Duration;
        let lead_us = (self.opts.lead_seconds * 1_000_000.0) as i64;
        let produced_us = if self.dec().index == 0 {
            0
        } else {
            self.to_output_us(self.dts_us[self.dec().index - 1])
        };
        let budget = self.active_elapsed_us().saturating_add(lead_us);
        if produced_us >= budget {
            std::thread::sleep(Duration::from_millis(20));
            self.update_headroom();
            return Ok(true);
        }
        let result = self.step();
        self.update_headroom();
        result
    }

    /// Emit the pictures the decoder still holds when the source runs out —
    /// the reordering tail of a B-frame source (2 frames at
    /// `has_b_frames=2`; nothing at all without reordering).
    ///
    /// Without it the end of every B-frame song would freeze on the TV while
    /// the audio played on: requirement 1's identical display, lost in the
    /// final segment.
    fn drain_tail(&mut self) -> Result<()> {
        if self.dec().index < self.sample_count {
            // The source did not run out (`run_paced` stopped early); these
            // frames belong to production that may still resume.
            return Ok(());
        }
        let t = Instant::now();
        let held = self
            .dec_mut()
            .decoder
            .drain()
            .context("drain decoder tail")?;
        self.stages.decode += t.elapsed().as_secs_f64();
        self.account_decode_convert();
        if held.is_empty() {
            return Ok(());
        }
        let live = self
            .compositor
            .live
            .lock()
            .map(|l| l.clone())
            .unwrap_or_default();
        self.apply_style(&live)?;
        for frame in held {
            let frame_wall = Instant::now();
            let pts_us = self.dec_mut().pop_output_pts()?;
            self.write_audio_up_to(self.to_display_us(pts_us))?;
            if self.to_output_us(pts_us) < self.stale_floor_out_us() {
                continue; // already published in an earlier segment
            }
            let emitted = self.emit_frame(frame, pts_us, &live)?;
            // Residual = this drain frame's wall minus the compute it spent,
            // folded into `mux`.
            self.stages.mux +=
                frame_wall.elapsed().as_secs_f64() - emitted.render_composite_s - emitted.encode_s;
        }
        Ok(())
    }

    /// Presentation time the stream ends at — the last frame's start, on the
    /// *display* timeline. Equal to the old `dts_us.last()` for a stream
    /// without reordering; for one with B-frames the last *fed* sample is a
    /// B-picture somewhere in the middle of the presentation, so the end has
    /// to be the maximum, not the last.
    fn media_end_us(&self) -> i64 {
        self.pts_us.iter().copied().max().unwrap_or(0)
    }

    pub fn finish(&mut self) -> Result<PipelineStats> {
        if !self.finished {
            // Overlapped production: bring the worker home before any of the
            // serial tail below — `drain_tail` needs the decode state, and
            // frames the worker fed but this loop stopped before consuming
            // belong to no frame the stop asked for (a serial loop stopped
            // between steps would never have produced them, so their
            // pictures are recycled instead of emitted).
            let live = self
                .compositor
                .live
                .lock()
                .map(|l| l.clone())
                .unwrap_or_default();
            self.stop_engine(false, &live)?;

            // The reordering tail has to reach the stream before it closes,
            // or a B-frame source loses its final pictures to the drain.
            self.drain_tail()?;

            // And the *encoder's* tail: the hardware path runs frames behind
            // (its input format disclosed a pipeline delay) and the last of
            // them only leaves the codec on end-of-stream. Publishing here —
            // through the same `publish` the frame loop used, watermarked at
            // each AU's own pts — is what makes a hardware-cast song's final
            // segment match the display (requirement 1). Software has
            // nothing buffered; its flush is a no-op and this loop is empty.
            let t = Instant::now();
            let tail = self.encoder.flush().context("flush encoder tail")?;
            // The flush is encoder-bound (hardware pipeline delay draining),
            // so its wall is encoder time.
            self.stages.encode += t.elapsed().as_secs_f64();
            self.account_encode_convert();
            let t = Instant::now();
            for au in tail {
                self.write_audio_up_to(self.to_display_us(au.pts_us))?;
                self.publish(au)?;
            }
            // Publishing the flushed tail is mux-bound.
            self.stages.mux += t.elapsed().as_secs_f64();

            // Sound that trails the last picture still has to be muxed, and
            // it has to land *before* the final cut or the last segment
            // would end silently.
            //
            // The end is where this run's write head actually got to, not
            // where the source happens to end. A stop between segments (song
            // change, teardown) must not mux the rest of the song's audio
            // into one segment and advertise the whole remaining duration: a
            // renderer still reading this playlist would sit on a segment
            // that claims minutes, which looks exactly like a frozen cast. At
            // a genuine end of source the two are equal. `last_published_us`
            // rather than the high-water mark so a stop just after a style
            // rewind cannot claim the stretch the head was moved back over.
            let end = self.last_published_out_us.max(self.last_cut_out_us);
            self.write_audio_up_to(end + self.display_offset_us)?;

            // The tail of the stream is still sitting in `pending`.
            if !self.pending.is_empty() {
                let bytes = std::mem::take(&mut self.pending);
                let start = self.last_cut_out_us;
                let dur_s = (end - start).max(0) as f64 / 1_000_000.0;
                self.last_cut_out_us = end;
                self.segmenter.push(&bytes, dur_s)?;
            }
            self.segmenter.finish()?;
            self.mux.flush().ok();
            self.finished = true;
        }
        let wall = self.active_elapsed_us() as f64 / 1_000_000.0;
        // Produced, not the source's span: a run the caller stopped early
        // produced only what it muxed, and reporting the whole song there
        // made the shutdown log claim four minutes of output for three
        // seconds of picture.
        let media = self.produced_end_out_us.max(0) as f64 / 1_000_000.0;
        Ok(PipelineStats {
            frames: self.frames,
            segments: self.segmenter.segment_count(),
            media_seconds: media,
            wall_seconds: wall,
            rtf: if wall > 0.0 {
                media / wall
            } else {
                f64::INFINITY
            },
        })
    }
}

/// The decode half of the frame loop, on its own thread while
/// [`Options::overlap`] production runs: feed → demux → decode → pop the
/// released picture's pts → send. Everything the control loop still owns —
/// style, audio interleaving, the segment cut, render/composite/encode/mux —
/// stays there, so the bytes the two halves assemble are the serial loop's
/// bytes, just produced concurrently.
///
/// Paces itself against the same lead budget as [`PicturePipeline::paced_step`]
/// when spawned from a paced entry point; otherwise it feeds as fast as it
/// can (the `run`/RTF case). Exits at the source's end (dropping `item_tx`,
/// which the control loop reads as EOS), at `abort` (a style change or
/// `finish`), or by recording the first error into `err` — never drains the
/// decoder: held reordering frames are the serial `drain_tail`'s job, after
/// the join puts the state home. Returns the decode state for
/// [`PicturePipeline`] to reclaim.
/// One source file, read and positioned — every input the frame loop needs,
/// with none of the output stages. Split out so a mid-stream
/// [`PicturePipeline::swap_source`] opens its new source through exactly the
/// same gate: codec, dimensions, audio selection and entry-point positioning.
pub(crate) struct LoadedSource {
    pub(crate) mp4: Arc<Mp4>,
    pub(crate) video_track: usize,
    pub(crate) sample_count: usize,
    pub(crate) dts_us: Vec<i64>,
    pub(crate) pts_us: Vec<i64>,
    pub(crate) audio: Option<AudioSource>,
    pub(crate) header: Vec<u8>,
    pub(crate) codec: Codec,
    pub(crate) width: u32,
    pub(crate) height: u32,
    pub(crate) fps: u32,
    /// Presentation time of the first picture to encode.
    pub(crate) start_pts_us: i64,
    /// Decode starts at the last entry point at or before `start_pts_us`.
    pub(crate) decode_base: usize,
    /// Whether `start_pts_us` is itself an entry point.
    pub(crate) first_is_idr: bool,
    /// First audio AU to hand out, in display time. Already seeked to.
    pub(crate) audio_start_us: i64,
}

/// What a source would contribute to a running stream, without opening a
/// pipeline for it.
///
/// The cast path uses this to decide whether an in-place [`SourceSwap`] is
/// possible: the encoder is created with a picture size and frame rate, so a
/// source that differs in either needs a fresh stream.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SourceProbe {
    pub width: u32,
    pub height: u32,
    pub fps: u32,
}

pub fn probe_source(source: &str) -> Result<SourceProbe> {
    let mp4 = Mp4::open(source).map_err(|e| anyhow!("open {source}: {e}"))?;
    let video_track = mp4
        .video_track()
        .ok_or_else(|| anyhow!("no video track in {source}"))?;
    let t = &mp4.tracks[video_track];
    if t.width == 0 || t.height == 0 {
        return Err(anyhow!("video track reports no dimensions"));
    }
    let fps = if t.fps > 1.0 && t.fps < 240.0 {
        t.fps.round() as u32
    } else {
        30
    };
    Ok(SourceProbe {
        width: t.width,
        height: t.height,
        fps,
    })
}

/// Read and position `source` so its pictures begin at `start_display_us`.
///
/// `start_label` names the caller's start in the "past the end" error — the
/// app's start position for a cast, the switch point for a source swap.
pub(crate) fn load_source(
    source: &str,
    video_offset_ms: i64,
    accompaniment: Option<&str>,
    audio_offset_ms: i64,
    start_display_us: i64,
    start_label: String,
) -> Result<LoadedSource> {
    // `Mp4::open` reports `String` errors, which anyhow cannot attach a
    // context to; wrap it so a bad path still says which file failed.
    let mp4 = Mp4::open(source).map_err(|e| anyhow!("open {source}: {e}"))?;
    let video_track = mp4
        .video_track()
        .ok_or_else(|| anyhow!("no video track in {source}"))?;

    // Gate on the codec *first*. A file this pipeline cannot decode is
    // refused for that reason and no other, so it has to be the reason the
    // user is told about — anything checked before it (dimensions, audio,
    // frame rate) would only ever be a symptom. Matching the codec directly
    // rather than testing for a header: AV1 now carries an `av1C` header too,
    // so "has a header" no longer means "is H.264".
    let codec = match mp4.video_codec() {
        None => {
            return Err(anyhow!("no video track in {source}"));
        }
        Some(c @ (Codec::H264 { .. } | Codec::Av1 { .. })) => c.clone(),
        Some(codec) => {
            return Err(anyhow!(
                "video track is encoded with {}, which cannot be composited; only H.264/AVC \
                 and AV1 sources can be decoded, composited with the lyric layer and \
                 re-encoded for the TV, so this file cannot be cast",
                codec.describe()
            ));
        }
    };
    // The gate above passes only a codec with a decoder header: Annex-B
    // SPS/PPS from `avcC` for H.264, configOBUs from `av1C` for AV1.
    let header = mp4
        .video_header()
        .expect("gated codec carries a decoder header")
        .to_vec();

    let (width, height, fps, dts_us, pts_us, sample_count) = {
        let t = &mp4.tracks[video_track];
        if t.width == 0 || t.height == 0 {
            return Err(anyhow!("video track reports no dimensions"));
        }
        let dts_us: Vec<i64> = t.samples.iter().map(|s| s.dts_us(t.timescale)).collect();
        let pts_us: Vec<i64> = t
            .samples
            .iter()
            .map(|s| s.pts_us(t.timescale, t.pts_shift))
            .collect();
        // A frame rate of zero would make the encoder's IDR period
        // meaningless; fall back to 30 rather than refuse a playable file.
        let fps = if t.fps > 1.0 && t.fps < 240.0 {
            t.fps.round() as u32
        } else {
            30
        };
        (t.width, t.height, fps, dts_us, pts_us, t.samples.len())
    };

    // The audio that reaches the TV: the accompaniment file when one is
    // supplied (accompaniment mode), otherwise the video's own track.
    // Classified by content, not extension — the cast failure that started
    // this work was a FLAC file that `Mp4::open` refused as "no moov".
    let mp4 = Arc::new(mp4);
    let mut audio = match accompaniment {
        Some(path) => {
            match flac_aac::sniff(path).map_err(|e| anyhow!("accompaniment {path}: {e}"))? {
                flac_aac::Sniff::Flac => {
                    let xc = FlacTranscode::open(path)
                        .map_err(|e| anyhow!("open accompaniment {path}: {e}"))?;
                    let track = AudioTrack {
                        index: 0,
                        params: xc.params(),
                        dts: xc.dts.clone(),
                    };
                    Some(AudioSource {
                        kind: AudioKind::Flac(xc),
                        track,
                        next: 0,
                        offset_us: 0,
                    })
                }
                flac_aac::Sniff::Mp4 => {
                    let accomp =
                        Mp4::open(path).map_err(|e| anyhow!("open accompaniment {path}: {e}"))?;
                    let track = select_aac_audio(&accomp)
                        .map_err(|e| anyhow!("accompaniment {path}: {e}"))?
                        .ok_or_else(|| {
                            anyhow!(
                                "accompaniment {path} has no audio track; it cannot replace \
                             the video's own audio"
                            )
                        })?;
                    Some(AudioSource {
                        kind: AudioKind::Mp4(Arc::new(accomp)),
                        track,
                        next: 0,
                        offset_us: 0,
                    })
                }
                flac_aac::Sniff::Unknown => {
                    return Err(anyhow!(
                        "accompaniment {path} is neither an MP4/M4A nor a FLAC file \
                     (first bytes: {})",
                        flac_aac::magic_preview(path)
                    ));
                }
            }
        }
        None => select_aac_audio(&mp4)?.map(|track| AudioSource {
            kind: AudioKind::Mp4(Arc::clone(&mp4)),
            track,
            next: 0,
            offset_us: 0,
        }),
    };

    let offset_us = video_offset_ms.saturating_mul(1000);
    let media_end_hint = pts_us.iter().copied().max().unwrap_or(0);
    // The caller speaks the song/display timeline. The source picture may run
    // ahead of (negative offset) or behind it; land on the source timestamp
    // that the app would show at the requested display time.
    let requested_video_us = start_display_us.saturating_sub(offset_us).max(0);
    if requested_video_us >= media_end_hint {
        return Err(anyhow!("{start_label} is at or past the end of the source"));
    }
    let first = pts_us
        .iter()
        .position(|&p| p >= requested_video_us)
        .ok_or_else(|| anyhow!("no frame at or after the requested start"))?;
    let start_pts_us = pts_us[first];
    // Decode from the last entry point at or before the first frame we want.
    // Frames between it and `first` are decoded but dropped by the
    // `last_cut_out_us` check; without reordering they are simply the frames
    // the requested position skipped over.
    let decode_base = (0..=first)
        .rev()
        .find(|&n| sample_is_idr(&mp4, video_track, n))
        .unwrap_or(0);
    let first_is_idr = sample_is_idr(&mp4, video_track, first);

    // Audio starts with the picture. MP4's cursor is an index; FLAC has to
    // re-open and rebuild its history to begin cleanly at `next`. The anchor
    // is the display time of the first *surviving* picture, so a source whose
    // first frame lands after the request still keeps A and V together.
    let audio_start_us = (start_pts_us + offset_us).max(0);
    // A separate accompaniment is aligned by its own offset (`song = file +
    // offset`); the video's own track is already on the song timeline.
    let audio_offset_us = if accompaniment.is_some() {
        audio_offset_ms.saturating_mul(1000)
    } else {
        0
    };
    if let Some(a) = audio.as_mut() {
        a.offset_us = audio_offset_us;
        let next = a
            .dts()
            .iter()
            .position(|&t| t + a.offset_us >= audio_start_us)
            .unwrap_or(a.dts().len());
        a.seek_to(next)?;
    }

    Ok(LoadedSource {
        mp4,
        video_track,
        sample_count,
        dts_us,
        pts_us,
        audio,
        header,
        codec,
        width,
        height,
        fps,
        start_pts_us,
        decode_base,
        first_is_idr,
        audio_start_us,
    })
}

/// The current source's picture-time → stream-time mapping, handed to the
/// decode worker because it paces the feed and the source can be swapped
/// under it only between engine runs.
#[derive(Clone, Copy)]
struct FeedClock {
    start_display_us: i64,
    pts_offset_us: i64,
}

impl FeedClock {
    fn to_output_us(&self, source_pts_us: i64) -> i64 {
        source_pts_us + self.pts_offset_us - self.start_display_us
    }
}

#[allow(clippy::too_many_arguments)]
fn decode_worker(
    mut part: DecodePart,
    mp4: Arc<Mp4>,
    video_track: usize,
    sample_count: usize,
    dts_us: Vec<i64>,
    pts_us: Vec<i64>,
    lead_seconds: f64,
    clock: FeedClock,
    started: Instant,
    paused_us: Arc<AtomicU64>,
    paced: bool,
    abort: Arc<AtomicBool>,
    err: Arc<Mutex<Option<String>>>,
    item_tx: SyncSender<DecMsg>,
    recycle_rx: Receiver<Frame>,
) -> DecodePart {
    use std::sync::atomic::Ordering;
    loop {
        if abort.load(Ordering::Relaxed) {
            break;
        }
        // Frames the control loop finished encoding come back this way;
        // reclaim before decoding or the codec's pool runs dry.
        while let Ok(frame) = recycle_rx.try_recv() {
            part.decoder.recycle(frame);
        }
        if paced {
            let lead_us = (lead_seconds * 1_000_000.0) as i64;
            let produced_us = if part.index == 0 {
                0
            } else {
                clock.to_output_us(dts_us[part.index - 1])
            };
            let budget = active_elapsed_us(started, &paused_us).saturating_add(lead_us);
            if produced_us >= budget {
                std::thread::sleep(std::time::Duration::from_millis(20));
                continue;
            }
        }
        if part.index >= sample_count {
            break; // source exhausted — dropping `item_tx` ends the control loop
        }
        let i = part.index;
        part.index += 1;
        // Same feed order the serial step used: the pairing list gains this
        // frame's pts *before* any decode can release a picture for it —
        // display-order pairing pops the minimum pending.
        part.pending_pts.push(pts_us[i]);

        let frame_wall = Instant::now();
        let t = Instant::now();
        let au = match mp4.read_sample(video_track, i) {
            Ok(au) => au,
            Err(e) => {
                let _ = *err.lock().unwrap() = Some(format!("read sample {i}: {e}"));
                break;
            }
        };
        let demux_s = t.elapsed().as_secs_f64();
        let t = Instant::now();
        let decoded = match part.decoder.decode(&au) {
            Ok(decoded) => decoded,
            Err(e) => {
                let _ = *err.lock().unwrap() = Some(format!("decode sample {i}: {e}"));
                break;
            }
        };
        let decode_s = t.elapsed().as_secs_f64();
        let previous_convert_ns = part.last_convert_ns;
        let convert_ns = part.decoder.convert_ns();
        part.last_convert_ns = convert_ns;
        let decode_convert_s = convert_ns.saturating_sub(previous_convert_ns) as f64 / 1e9;
        // The worker's half of the serial residual: wall this frame spent
        // that is not demux or decode (feed bookkeeping, the pts pop below).
        let misc_s = (frame_wall.elapsed().as_secs_f64() - demux_s - decode_s).max(0.0);
        let times = StageTimes {
            demux_s,
            decode_s,
            decode_convert_s,
            misc_s,
        };
        let msg = match decoded {
            None => DecMsg::Timed(times),
            Some(frame) => {
                let video_pts_us = match part.pop_output_pts() {
                    Ok(pts) => pts,
                    Err(e) => {
                        let _ = *err.lock().unwrap() = Some(e.to_string());
                        break;
                    }
                };
                DecMsg::Frame(DecodedItem {
                    frame,
                    video_pts_us,
                    times,
                })
            }
        };
        if item_tx.send(msg).is_err() {
            break; // control loop gone (stop/drop) — the part goes home with us
        }
    }
    part
}

#[cfg(test)]
mod cast_envelope_tests {
    use super::*;

    fn h264() -> Codec {
        Codec::H264 {
            annexb_header: Vec::new(),
            length_size: 4,
        }
    }

    fn av1() -> Codec {
        Codec::Av1 {
            sequence_header: Vec::new(),
        }
    }

    fn check(codec: &Codec, width: u32, height: u32, fps: f64) -> Result<(), String> {
        validate_cast_profile("fixture.mp4", codec, width, height, fps, None)
    }

    #[test]
    fn h264_1080p30_is_inside_the_envelope() {
        assert!(check(&h264(), 1920, 1080, 30.0).is_ok());
        assert!(check(&h264(), 1920, 1088, 30.0).is_ok());
        assert!(check(&h264(), 1920, 1080, 29.97).is_ok());
        assert!(check(&h264(), 1920, 1080, 25.0).is_ok());
    }

    #[test]
    fn h264_720p60_is_inside_the_envelope() {
        assert!(check(&h264(), 1280, 720, 60.0).is_ok());
        assert!(check(&h264(), 1280, 720, 59.94).is_ok());
    }

    #[test]
    fn h264_1920x818_60_is_inside_the_envelope() {
        // The original 致闪耀 source: measured 1.13x on the current in-app
        // probe, so it must not be refused by the old 1080p30 budget.
        assert!(check(&h264(), 1920, 818, 60.0).is_ok());
    }

    #[test]
    fn h264_1080p60_is_allowed() {
        // Measured 0.90x on software decode, but a hardware decoder does not
        // care, and refusing here also refused AV1 1080p on a phone with a
        // 240 fps AV1 decoder. Above the software envelope now warns only.
        assert!(check(&h264(), 1920, 1080, 60.0).is_ok());
    }

    #[test]
    fn a_4k_source_is_allowed_when_the_tv_ceiling_downscales_it() {
        // The source is above the output spec, but the picture encoded for
        // the TV is 1080p after `fit_height` — refusing it would be exactly
        // the "cast fails because the TV is smaller" bug this path fixes.
        assert!(
            validate_cast_profile("fixture.mp4", &h264(), 3840, 2160, 30.0, Some(1080)).is_ok()
        );
        assert!(validate_cast_profile("fixture.mp4", &h264(), 3840, 2160, 30.0, Some(720)).is_ok());
        // Without a ceiling the old output-spec refusal still applies.
        assert!(validate_cast_profile("fixture.mp4", &h264(), 3840, 2160, 30.0, None).is_err());
    }

    #[test]
    fn h264_above_1080p_is_refused() {
        let err =
            check(&h264(), 2560, 1440, 30.0).expect_err("1440p is outside the measured envelope");
        assert!(err.contains("max 1920 px per side"), "{err}");
    }

    #[test]
    fn h264_120fps_is_refused_even_at_low_resolution() {
        let err =
            check(&h264(), 640, 480, 120.0).expect_err("the cast output is specified up to 60 fps");
        assert!(err.contains("60 fps"), "{err}");
    }

    #[test]
    fn av1_720p30_is_inside_the_envelope() {
        assert!(check(&av1(), 1280, 720, 30.0).is_ok());
        assert!(check(&av1(), 1280, 720, 29.97).is_ok());
        assert!(check(&av1(), 640, 360, 30.0).is_ok());
    }

    #[test]
    fn av1_1080p30_is_allowed() {
        // The reference phone's `c2.mtk.av1.decoder` is rated 1920x1079 at
        // 240 fps; the old 720p30 ceiling was a software measurement and
        // refused a file the hardware decodes four times faster than real
        // time.
        assert!(check(&av1(), 1920, 1080, 30.0).is_ok());
    }

    #[test]
    fn av1_720p60_is_allowed() {
        assert!(check(&av1(), 1280, 720, 60.0).is_ok());
    }

    #[test]
    fn non_compositable_codecs_are_named() {
        let err = check(&Codec::Other("HEVC (hvc1)".into()), 1920, 1080, 30.0)
            .expect_err("HEVC cannot be composited");
        assert!(err.contains("HEVC (hvc1)"), "{err}");
        assert!(err.contains("H.264/AVC and AV1"), "{err}");
    }

    #[test]
    fn unrateable_fps_is_judged_as_the_pipeline_encodes_it() {
        // `PicturePipeline::open` falls back to 30 fps when the sample table
        // has no usable rate; the guard must not reject a playable file for
        // a metadata gap.
        assert!(check(&h264(), 1920, 1080, 0.0).is_ok());
    }
}
