//! Minimal MP4 (ISOBMFF) writer for exported videos.
//!
//! One H.264 video track plus an optional AAC audio track, written as
//! `ftyp` + streamed `mdat` + `moov` built at [`Mp4Writer::finish`]. This is
//! the file-export counterpart to the read-only demuxer in [`crate::mp4`];
//! field layouts follow the same parser so a write→read round-trip is
//! meaningful.
//!
//! Two deliberate simplifications keep this small and safe:
//!
//! * **Audio is buffered until `finish`.** A whole song's AAC track is a few
//!   megabytes, and buffering it lets each track be a *single* chunk with one
//!   `stco` entry — no interleaved chunk table, no seeking per sample.
//! * **No `ctts`.** The encoders the export drives emit no B-frames, so
//!   presentation and decode order agree; a caller that violates that is
//!   refused rather than written with a missing composition offset table.

use std::fs::File;
use std::io::{BufWriter, Seek, SeekFrom, Write};
use std::path::{Path, PathBuf};

use anyhow::{bail, Context, Result};

use crate::nal;

/// Video track timescale — 90 kHz, the conventional MPEG clock.
pub const VIDEO_TIMESCALE: u32 = 90_000;

/// Movie timescale for `mvhd`/`tkhd` durations.
const MOVIE_TIMESCALE: u32 = 1_000;

#[derive(Debug, Clone, Copy)]
pub struct VideoSpec {
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub bitrate_bps: u32,
}

#[derive(Debug, Clone)]
pub struct AudioSpec {
    /// `AudioSpecificConfig` for the `esds` decoder-specific info.
    pub audio_specific_config: Vec<u8>,
    pub sample_rate: u32,
    pub channels: u16,
}

struct VideoSample {
    size: u32,
    dts: u32,
    keyframe: bool,
}

struct AudioSample {
    data: Vec<u8>,
    dts: u32,
}

pub struct Mp4Writer {
    out: BufWriter<File>,
    path: PathBuf,
    video: VideoSpec,
    audio: Option<AudioSpec>,
    /// SPS/PPS taken from the first IDR; `avcC` cannot be written before then.
    sps: Option<Vec<u8>>,
    pps: Option<Vec<u8>>,
    video_samples: Vec<VideoSample>,
    audio_samples: Vec<AudioSample>,
    /// Byte offset of the `mdat` box header, for the size patch at `finish`.
    mdat_offset: u64,
    /// Byte offset of the first sample in `mdat`, i.e. the video chunk offset.
    mdat_payload_offset: u64,
    audio_timescale: u32,
    /// The first audio AU's own time, in audio ticks. A positive value is the
    /// track's delay (`song = file + offset`): MP4 has no absolute per-track
    /// start, so it becomes an empty edit before the media.
    audio_delay: u32,
}

impl Mp4Writer {
    pub fn create(path: &Path, video: VideoSpec, audio: Option<AudioSpec>) -> Result<Self> {
        if video.width == 0 || video.height == 0 {
            bail!("video dimensions must be non-zero");
        }
        // H.264 with 4:2:0 needs even dimensions.
        if video.width % 2 != 0 || video.height % 2 != 0 {
            bail!(
                "video dimensions must be even for H.264 4:2:0 ({}x{})",
                video.width,
                video.height
            );
        }
        if let Some(a) = audio.as_ref() {
            if a.sample_rate == 0 {
                bail!("audio sample rate must be non-zero");
            }
            if a.audio_specific_config.is_empty() {
                bail!("audio track needs an AudioSpecificConfig");
            }
        }
        if let Some(parent) = path.parent() {
            std::fs::create_dir_all(parent)
                .with_context(|| format!("create {}", parent.display()))?;
        }
        let file = File::create(path).with_context(|| format!("create {}", path.display()))?;
        let mut out = BufWriter::new(file);
        write_ftyp(&mut out)?;
        let mdat_offset = out.stream_position().context("tell before mdat")?;
        // Size patched in `finish`; a 32-bit box covers any song-sized export.
        out.write_all(&0u32.to_be_bytes())?;
        out.write_all(b"mdat")?;
        let mdat_payload_offset = out.stream_position().context("tell mdat payload")?;
        let audio_timescale = audio.as_ref().map_or(48_000, |a| a.sample_rate);
        Ok(Self {
            out,
            path: path.to_path_buf(),
            video,
            audio,
            sps: None,
            pps: None,
            video_samples: Vec::new(),
            audio_samples: Vec::new(),
            mdat_offset,
            mdat_payload_offset,
            audio_timescale,
            audio_delay: 0,
        })
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    pub fn video_sample_count(&self) -> usize {
        self.video_samples.len()
    }

    /// Write one video access unit.
    ///
    /// `au` is whatever the encoder produced: Annex-B (openh264, Android
    /// MediaCodec) or AVCC — [`nal::split`] normalises both. Parameter sets
    /// are lifted out of the stream into `avcC` on the first IDR and dropped
    /// from every sample: they are stream configuration, not picture data,
    /// and duplicating them in `mdat` confuses strict parsers.
    pub fn write_video(
        &mut self,
        au: &[u8],
        dts_us: i64,
        pts_us: i64,
        keyframe: bool,
    ) -> Result<()> {
        if pts_us != dts_us {
            bail!(
                "export assumes no frame reordering, but a sample has pts {pts_us} != dts {dts_us}"
            );
        }
        let nals = nal::split(au);
        if nals.is_empty() {
            bail!("access unit carries no NAL units");
        }
        let mut payload = Vec::with_capacity(au.len());
        for n in &nals {
            if nal::is_sps(n) {
                self.sps.get_or_insert_with(|| n.to_vec());
                continue;
            }
            if nal::is_pps(n) {
                self.pps.get_or_insert_with(|| n.to_vec());
                continue;
            }
            let len = u32::try_from(n.len()).context("NAL too large")?;
            payload.extend_from_slice(&len.to_be_bytes());
            payload.extend_from_slice(n);
        }
        if payload.is_empty() {
            // Parameter-set-only access unit (possible on a config change).
            return Ok(());
        }
        if self.sps.is_none() || self.pps.is_none() {
            bail!("the first video sample must carry SPS and PPS");
        }
        let dts = ticks(dts_us, VIDEO_TIMESCALE);
        self.video_samples.push(VideoSample {
            size: u32::try_from(payload.len()).context("sample too large")?,
            dts,
            keyframe,
        });
        self.out.write_all(&payload).context("write video sample")?;
        Ok(())
    }

    /// Buffer one raw AAC access unit (no ADTS header).
    pub fn write_audio(&mut self, au: &[u8], dts_us: i64) -> Result<()> {
        if self.audio.is_none() {
            bail!("audio sample written to a writer without an audio track");
        }
        let dts = ticks(dts_us, self.audio_timescale);
        if self.audio_samples.is_empty() {
            // A later start is a track delay, expressed as an empty edit.
            self.audio_delay = dts;
        }
        self.audio_samples.push(AudioSample {
            data: au.to_vec(),
            dts: dts.saturating_sub(self.audio_delay),
        });
        Ok(())
    }

    /// Patch the `mdat` size, append the buffered audio, and write `moov`.
    pub fn finish(mut self) -> Result<()> {
        let (Some(sps), Some(pps)) = (self.sps.take(), self.pps.take()) else {
            bail!("no IDR was written, so avcC has no parameter sets");
        };
        if self.video_samples.is_empty() {
            bail!("the export produced no video samples");
        }

        // The audio track is one contiguous chunk after the video samples.
        let audio_chunk_offset = self
            .out
            .stream_position()
            .context("tell before audio samples")?;
        for s in &self.audio_samples {
            self.out.write_all(&s.data).context("write audio sample")?;
        }
        let mdat_end = self.out.stream_position().context("tell after samples")?;

        let mdat_size = mdat_end - self.mdat_offset;
        let mdat_size_u32 = u32::try_from(mdat_size).context("mdat exceeds 4 GiB")?;
        self.out.flush().context("flush samples")?;
        self.out
            .seek(SeekFrom::Start(self.mdat_offset))
            .context("seek to mdat size")?;
        self.out
            .write_all(&mdat_size_u32.to_be_bytes())
            .context("patch mdat size")?;
        self.out
            .seek(SeekFrom::Start(mdat_end))
            .context("seek back to the end")?;

        let moov = self.build_moov(&sps, &pps, audio_chunk_offset)?;
        self.out.write_all(&moov).context("write moov")?;
        self.out.flush().context("flush moov")?;
        Ok(())
    }

    fn build_moov(&self, sps: &[u8], pps: &[u8], audio_chunk_offset: u64) -> Result<Vec<u8>> {
        let video_media = media_duration(
            &self.video_samples.iter().map(|s| s.dts).collect::<Vec<_>>(),
            default_delta(self.video.fps, VIDEO_TIMESCALE),
        );
        let audio_media = media_duration(
            &self.audio_samples.iter().map(|s| s.dts).collect::<Vec<_>>(),
            default_delta(0, self.audio_timescale),
        );
        let video_movie = to_movie_ticks(video_media, VIDEO_TIMESCALE);
        let audio_delay_movie = to_movie_ticks(self.audio_delay, self.audio_timescale);
        let audio_movie =
            to_movie_ticks(audio_media, self.audio_timescale).saturating_add(audio_delay_movie);
        let movie_duration = video_movie.max(audio_movie);

        let mut payload = Vec::new();
        payload.extend_from_slice(&mvhd(
            movie_duration,
            if self.audio.is_some() { 3 } else { 2 },
        ));
        payload.extend_from_slice(&self.build_video_trak(sps, pps, video_media, video_movie)?);
        if self.audio.is_some() {
            payload.extend_from_slice(&self.build_audio_trak(
                audio_media,
                audio_movie,
                audio_chunk_offset,
            )?);
        }
        Ok(box_of(b"moov", &payload))
    }

    fn build_video_trak(
        &self,
        sps: &[u8],
        pps: &[u8],
        media_duration: u32,
        movie_duration: u32,
    ) -> Result<Vec<u8>> {
        let mut tables = Vec::new();
        tables.extend_from_slice(&stsd_avc1(
            self.video.width,
            self.video.height,
            &avcc(sps, pps)?,
        ));
        let dts: Vec<u32> = self.video_samples.iter().map(|s| s.dts).collect();
        tables.extend_from_slice(&stts(&dts, default_delta(self.video.fps, VIDEO_TIMESCALE)));
        // stss only when some samples are not sync (all-intra needs none).
        if self.video_samples.iter().any(|s| !s.keyframe) {
            let sync: Vec<u32> = self
                .video_samples
                .iter()
                .enumerate()
                .filter(|(_, s)| s.keyframe)
                .map(|(i, _)| i as u32 + 1)
                .collect();
            tables.extend_from_slice(&stss(&sync));
        }
        tables.extend_from_slice(&stsc_one_chunk(self.video_samples.len() as u32));
        let sizes: Vec<u32> = self.video_samples.iter().map(|s| s.size).collect();
        tables.extend_from_slice(&stsz(&sizes));
        tables.extend_from_slice(&stco(&[self.mdat_payload_offset]));

        Ok(trak(
            1,
            media_duration,
            movie_duration,
            VIDEO_TIMESCALE,
            b"vide",
            0,
            video_minf(&box_of(b"stbl", &tables)),
            self.video.width,
            self.video.height,
            None,
        ))
    }

    fn build_audio_trak(
        &self,
        media_duration: u32,
        movie_duration: u32,
        chunk_offset: u64,
    ) -> Result<Vec<u8>> {
        let a = self.audio.as_ref().context("audio track without a spec")?;
        let mut tables = Vec::new();
        tables.extend_from_slice(&stsd_mp4a(a));
        let dts: Vec<u32> = self.audio_samples.iter().map(|s| s.dts).collect();
        tables.extend_from_slice(&stts(&dts, default_delta(0, self.audio_timescale)));
        tables.extend_from_slice(&stsc_one_chunk(self.audio_samples.len() as u32));
        let sizes: Vec<u32> = self
            .audio_samples
            .iter()
            .map(|s| s.data.len() as u32)
            .collect();
        tables.extend_from_slice(&stsz(&sizes));
        tables.extend_from_slice(&stco(&[chunk_offset]));

        // A delayed track starts with an empty edit; without it every player
        // would pull the audio 1.5 s earlier than the app plays it.
        let edts = (self.audio_delay > 0).then(|| {
            let delay_movie = to_movie_ticks(self.audio_delay, self.audio_timescale);
            box_of(b"edts", &edit_list(delay_movie, movie_duration))
        });
        Ok(trak(
            2,
            media_duration,
            movie_duration,
            self.audio_timescale,
            b"soun",
            0x0100, // full volume
            audio_minf(&box_of(b"stbl", &tables)),
            0,
            0,
            edts,
        ))
    }
}

// ---------------------------------------------------------------------------
// Time
// ---------------------------------------------------------------------------

fn ticks(us: i64, timescale: u32) -> u32 {
    if us <= 0 {
        return 0;
    }
    let t = (us as u128 * timescale as u128 + 500_000) / 1_000_000;
    u32::try_from(t).unwrap_or(u32::MAX)
}

/// One frame at `fps`; a default for the last sample and for odd inputs.
fn default_delta(fps: u32, timescale: u32) -> u32 {
    if fps == 0 {
        // Audio: one AAC frame is 1024 samples, and the timescale is the rate.
        return 1024.min(timescale.max(1));
    }
    (timescale / fps.max(1)).max(1)
}

fn to_movie_ticks(media_ticks: u32, timescale: u32) -> u32 {
    if timescale == 0 {
        return 0;
    }
    (media_ticks as u64 * MOVIE_TIMESCALE as u64 / timescale as u64) as u32
}

/// Track duration in its own timescale: the last delta carries forward.
fn media_duration(dts: &[u32], default: u32) -> u32 {
    match dts {
        [] => 0,
        [_] => default,
        _ => {
            let last = *dts.last().unwrap_or(&0);
            let prev = dts[dts.len() - 2];
            last.saturating_add(last.saturating_sub(prev).max(1))
        }
    }
}

// ---------------------------------------------------------------------------
// Boxes
// ---------------------------------------------------------------------------

fn box_of(typ: &[u8; 4], payload: &[u8]) -> Vec<u8> {
    let mut v = Vec::with_capacity(8 + payload.len());
    v.extend_from_slice(&((payload.len() + 8) as u32).to_be_bytes());
    v.extend_from_slice(typ);
    v.extend_from_slice(payload);
    v
}

fn fullbox(typ: &[u8; 4], version: u8, flags: u32, body: &[u8]) -> Vec<u8> {
    let mut p = Vec::with_capacity(4 + body.len());
    p.push(version);
    p.extend_from_slice(&flags.to_be_bytes()[1..]);
    p.extend_from_slice(body);
    box_of(typ, &p)
}

fn write_ftyp(out: &mut impl Write) -> Result<()> {
    let mut p = Vec::new();
    p.extend_from_slice(b"isom");
    p.extend_from_slice(&0x200u32.to_be_bytes());
    for brand in [b"isom", b"iso2", b"avc1", b"mp41"] {
        p.extend_from_slice(brand);
    }
    out.write_all(&box_of(b"ftyp", &p)).context("write ftyp")?;
    Ok(())
}

const MATRIX: [u32; 9] = [0x0001_0000, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000];

fn mvhd(duration: u32, next_track_id: u32) -> Vec<u8> {
    let mut b = Vec::new();
    b.extend_from_slice(&0u32.to_be_bytes()); // creation
    b.extend_from_slice(&0u32.to_be_bytes()); // modification
    b.extend_from_slice(&MOVIE_TIMESCALE.to_be_bytes());
    b.extend_from_slice(&duration.to_be_bytes());
    b.extend_from_slice(&0x0001_0000u32.to_be_bytes()); // rate 1.0
    b.extend_from_slice(&0x0100u16.to_be_bytes()); // volume 1.0
    b.extend_from_slice(&[0u8; 10]); // reserved
    for m in MATRIX {
        b.extend_from_slice(&m.to_be_bytes());
    }
    b.extend_from_slice(&[0u8; 24]); // pre_defined
    b.extend_from_slice(&next_track_id.to_be_bytes());
    fullbox(b"mvhd", 0, 0, &b)
}

fn tkhd(track_id: u32, duration_movie: u32, volume: u16, width: u32, height: u32) -> Vec<u8> {
    let mut b = Vec::new();
    b.extend_from_slice(&0u32.to_be_bytes()); // creation
    b.extend_from_slice(&0u32.to_be_bytes()); // modification
    b.extend_from_slice(&track_id.to_be_bytes());
    b.extend_from_slice(&0u32.to_be_bytes()); // reserved
    b.extend_from_slice(&duration_movie.to_be_bytes());
    b.extend_from_slice(&[0u8; 8]); // reserved
    b.extend_from_slice(&0u16.to_be_bytes()); // layer
    b.extend_from_slice(&0u16.to_be_bytes()); // alternate group
    b.extend_from_slice(&volume.to_be_bytes());
    b.extend_from_slice(&0u16.to_be_bytes()); // reserved
    for m in MATRIX {
        b.extend_from_slice(&m.to_be_bytes());
    }
    b.extend_from_slice(&(width << 16).to_be_bytes());
    b.extend_from_slice(&(height << 16).to_be_bytes());
    fullbox(b"tkhd", 0, 3, &b)
}

fn mdhd(duration: u32, timescale: u32) -> Vec<u8> {
    let mut b = Vec::new();
    b.extend_from_slice(&0u32.to_be_bytes()); // creation
    b.extend_from_slice(&0u32.to_be_bytes()); // modification
    b.extend_from_slice(&timescale.to_be_bytes());
    b.extend_from_slice(&duration.to_be_bytes());
    b.extend_from_slice(&0x55C4u16.to_be_bytes()); // language "und"
    b.extend_from_slice(&0u16.to_be_bytes()); // pre_defined
    fullbox(b"mdhd", 0, 0, &b)
}

fn hdlr(kind: &[u8; 4]) -> Vec<u8> {
    let name: &[u8] = if kind == b"vide" {
        b"VideoHandler\0"
    } else {
        b"SoundHandler\0"
    };
    let mut b = Vec::new();
    b.extend_from_slice(&0u32.to_be_bytes()); // pre_defined
    b.extend_from_slice(kind);
    b.extend_from_slice(&[0u8; 12]); // reserved
    b.extend_from_slice(name);
    fullbox(b"hdlr", 0, 0, &b)
}

fn dinf() -> Vec<u8> {
    // dref with one "self-contained" url entry (flags 1 ⇒ empty body).
    let mut dref = Vec::new();
    dref.extend_from_slice(&1u32.to_be_bytes()); // entry count
    dref.extend_from_slice(&fullbox(b"url ", 0, 1, &[]));
    let dref = fullbox(b"dref", 0, 0, &dref);
    box_of(b"dinf", &dref)
}

fn video_minf(stbl: &[u8]) -> Vec<u8> {
    let mut b = Vec::new();
    b.extend_from_slice(&fullbox(b"vmhd", 0, 1, &[0u8; 8]));
    b.extend_from_slice(&dinf());
    b.extend_from_slice(stbl);
    box_of(b"minf", &b)
}

fn audio_minf(stbl: &[u8]) -> Vec<u8> {
    let mut b = Vec::new();
    b.extend_from_slice(&fullbox(b"smhd", 0, 0, &[0u8; 4]));
    b.extend_from_slice(&dinf());
    b.extend_from_slice(stbl);
    box_of(b"minf", &b)
}

fn trak(
    track_id: u32,
    media_duration: u32,
    movie_duration: u32,
    timescale: u32,
    handler: &[u8; 4],
    volume: u16,
    minf: Vec<u8>,
    width: u32,
    height: u32,
    edts: Option<Vec<u8>>,
) -> Vec<u8> {
    let mut mdia = Vec::new();
    mdia.extend_from_slice(&mdhd(media_duration, timescale));
    mdia.extend_from_slice(&hdlr(handler));
    mdia.extend_from_slice(&minf);
    let mut payload = Vec::new();
    payload.extend_from_slice(&tkhd(track_id, movie_duration, volume, width, height));
    if let Some(edts) = edts {
        payload.extend_from_slice(&edts);
    }
    payload.extend_from_slice(&box_of(b"mdia", &mdia));
    box_of(b"trak", &payload)
}

fn stsd_avc1(width: u32, height: u32, avcc: &[u8]) -> Vec<u8> {
    let mut entry = Vec::new();
    entry.extend_from_slice(&[0u8; 6]); // reserved
    entry.extend_from_slice(&1u16.to_be_bytes()); // data_reference_index
    entry.extend_from_slice(&[0u8; 16]); // pre_defined/reserved/pre_defined[3]
    entry.extend_from_slice(&(width as u16).to_be_bytes());
    entry.extend_from_slice(&(height as u16).to_be_bytes());
    entry.extend_from_slice(&0x0048_0000u32.to_be_bytes()); // 72 dpi
    entry.extend_from_slice(&0x0048_0000u32.to_be_bytes());
    entry.extend_from_slice(&0u32.to_be_bytes()); // reserved
    entry.extend_from_slice(&1u16.to_be_bytes()); // frame_count
    entry.extend_from_slice(&[0u8; 32]); // compressorname
    entry.extend_from_slice(&0x0018u16.to_be_bytes()); // depth
    entry.extend_from_slice(&(-1i16).to_be_bytes()); // pre_defined
    entry.extend_from_slice(avcc);
    let mut b = Vec::new();
    b.extend_from_slice(&1u32.to_be_bytes()); // entry count
    b.extend_from_slice(&box_of(b"avc1", &entry));
    fullbox(b"stsd", 0, 0, &b)
}

fn stsd_mp4a(a: &AudioSpec) -> Vec<u8> {
    let mut entry = Vec::new();
    entry.extend_from_slice(&[0u8; 6]); // reserved
    entry.extend_from_slice(&1u16.to_be_bytes()); // data_reference_index
    entry.extend_from_slice(&[0u8; 8]); // version/revision/vendor
    entry.extend_from_slice(&a.channels.to_be_bytes());
    entry.extend_from_slice(&16u16.to_be_bytes()); // sample size
    entry.extend_from_slice(&0u16.to_be_bytes()); // pre_defined
    entry.extend_from_slice(&0u16.to_be_bytes()); // reserved
    entry.extend_from_slice(&(a.sample_rate << 16).to_be_bytes());
    entry.extend_from_slice(&esds(&a.audio_specific_config));
    let mut b = Vec::new();
    b.extend_from_slice(&1u32.to_be_bytes());
    b.extend_from_slice(&box_of(b"mp4a", &entry));
    fullbox(b"stsd", 0, 0, &b)
}

fn avcc(sps: &[u8], pps: &[u8]) -> Result<Vec<u8>> {
    if sps.len() < 4 {
        bail!("SPS too short to describe the stream in avcC");
    }
    let mut b = Vec::new();
    b.push(1); // configurationVersion
    b.push(sps[1]); // AVCProfileIndication
    b.push(sps[2]); // profile_compatibility
    b.push(sps[3]); // AVCLevelIndication
    b.push(0xFF); // reserved(6) + lengthSizeMinusOne(2) = 3 (4-byte lengths)
    b.push(0xE1); // reserved(3) + numOfSPS(5) = 1
    b.extend_from_slice(&(sps.len() as u16).to_be_bytes());
    b.extend_from_slice(sps);
    b.push(1); // numPPS
    b.extend_from_slice(&(pps.len() as u16).to_be_bytes());
    b.extend_from_slice(pps);
    Ok(box_of(b"avcC", &b))
}

/// One MPEG-4 descriptor: tag + 7-bit continuation length + payload.
fn descriptor(tag: u8, payload: &[u8]) -> Vec<u8> {
    let mut v = vec![tag];
    let len = payload.len();
    if len < 0x80 {
        v.push(len as u8);
    } else {
        v.push(0x80 | ((len >> 21) & 0x7F) as u8);
        v.push(0x80 | ((len >> 14) & 0x7F) as u8);
        v.push(0x80 | ((len >> 7) & 0x7F) as u8);
        v.push((len & 0x7F) as u8);
    }
    v.extend_from_slice(payload);
    v
}

fn esds(asc: &[u8]) -> Vec<u8> {
    let dsi = descriptor(0x05, asc);
    let mut dcd = Vec::new();
    dcd.push(0x40); // objectTypeIndication: MPEG-4 Audio
    dcd.push(0x15); // streamType 5 (audio) << 2 | upstream 0 | reserved 1
    dcd.extend_from_slice(&[0u8; 3]); // bufferSizeDB
    dcd.extend_from_slice(&0u32.to_be_bytes()); // maxBitrate
    dcd.extend_from_slice(&0u32.to_be_bytes()); // avgBitrate
    dcd.extend_from_slice(&dsi);
    let dcd = descriptor(0x04, &dcd);
    let sl = descriptor(0x06, &[0x02]); // SLConfigDescriptor: predefined MP4
    let mut es = Vec::new();
    es.extend_from_slice(&0u16.to_be_bytes()); // ES_ID
    es.push(0); // flags
    es.extend_from_slice(&dcd);
    es.extend_from_slice(&sl);
    fullbox(b"esds", 0, 0, &descriptor(0x03, &es))
}

/// `elst` for a delayed track: an empty edit, then the media itself.
fn edit_list(delay_movie: u32, media_movie: u32) -> Vec<u8> {
    let mut b = Vec::new();
    b.extend_from_slice(&2u32.to_be_bytes()); // entry count
                                              // Empty edit: shows nothing for `delay`, then the media starts at 0.
    b.extend_from_slice(&delay_movie.to_be_bytes());
    b.extend_from_slice(&(-1i32).to_be_bytes());
    b.extend_from_slice(&0x0001_0000u32.to_be_bytes()); // rate 1.0
    b.extend_from_slice(&media_movie.to_be_bytes());
    b.extend_from_slice(&0i32.to_be_bytes());
    b.extend_from_slice(&0x0001_0000u32.to_be_bytes());
    fullbox(b"elst", 0, 0, &b)
}

/// `stts` from absolute decode times; equal deltas coalesce.
fn stts(dts: &[u32], default: u32) -> Vec<u8> {
    // One delta per sample: the gaps between absolute times, with the last
    // sample repeating the previous delta (or the default when there is only
    // one).
    let mut deltas: Vec<u32> = Vec::with_capacity(dts.len());
    for pair in dts.windows(2) {
        deltas.push(pair[1].saturating_sub(pair[0]).max(1));
    }
    if dts.is_empty() {
        deltas.push(default.max(1));
    } else {
        deltas.push(deltas.last().copied().unwrap_or(default).max(1));
    }
    let mut entries: Vec<(u32, u32)> = Vec::new();
    for delta in deltas {
        match entries.last_mut() {
            Some((count, d)) if *d == delta => *count += 1,
            _ => entries.push((1, delta)),
        }
    }
    let mut b = Vec::new();
    b.extend_from_slice(&(entries.len() as u32).to_be_bytes());
    for (count, delta) in entries {
        b.extend_from_slice(&count.to_be_bytes());
        b.extend_from_slice(&delta.to_be_bytes());
    }
    fullbox(b"stts", 0, 0, &b)
}

fn stss(sync: &[u32]) -> Vec<u8> {
    let mut b = Vec::new();
    b.extend_from_slice(&(sync.len() as u32).to_be_bytes());
    for s in sync {
        b.extend_from_slice(&s.to_be_bytes());
    }
    fullbox(b"stss", 0, 0, &b)
}

fn stsc_one_chunk(count: u32) -> Vec<u8> {
    let mut b = Vec::new();
    b.extend_from_slice(&1u32.to_be_bytes()); // entry count
    b.extend_from_slice(&1u32.to_be_bytes()); // first_chunk
    b.extend_from_slice(&count.to_be_bytes()); // samples_per_chunk
    b.extend_from_slice(&1u32.to_be_bytes()); // sample_description_index
    fullbox(b"stsc", 0, 0, &b)
}

fn stsz(sizes: &[u32]) -> Vec<u8> {
    let mut b = Vec::new();
    b.extend_from_slice(&0u32.to_be_bytes()); // fixed size 0 = table follows
    b.extend_from_slice(&(sizes.len() as u32).to_be_bytes());
    for s in sizes {
        b.extend_from_slice(&s.to_be_bytes());
    }
    fullbox(b"stsz", 0, 0, &b)
}

fn stco(offsets: &[u64]) -> Vec<u8> {
    let mut b = Vec::new();
    b.extend_from_slice(&(offsets.len() as u32).to_be_bytes());
    for o in offsets {
        let off = u32::try_from(*o).unwrap_or(u32::MAX);
        b.extend_from_slice(&off.to_be_bytes());
    }
    fullbox(b"stco", 0, 0, &b)
}
