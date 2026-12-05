//! Minimal ISOBMFF / MP4 demuxer.
//!
//! Exists so the picture pipeline can pull H.264 video and AAC audio samples
//! **with their timestamps** out of a source file using nothing but Rust: the
//! target is a phone in a KTV room, where shelling out to an `ffmpeg` binary
//! is not an option, and the workspace had no video *decoder* input path at
//! all — only `probe.rs`, which reads headers and stops.
//!
//! Scope is deliberately narrow: **video and audio tracks carried as `avc1`/
//! `avc3` and `mp4a` in a `moov`-first or `moov`-last MP4**, with the sample
//! tables (`stts`/`ctts`/`stss`/`stsz`/`stsc`/`stco|co64`) expanded up front.
//! Anything else surfaces as [`Codec::Other`] rather than as a wrong answer —
//! mis-decoding a frame is worse than refusing it.
//!
//! Sample payloads are returned in **Annex B**, because both consumers want
//! that: `openh264`'s decoder and `TsMuxer` (`beadline_mux::nal` normalises
//! the other framings too, but MP4 is AVCC by construction).

use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::ops::Range;

use crate::nal;

/// Largest `moov` payload we will buffer. A `moov` holding the sample tables
/// of a two-hour movie is a few MB; a gigabyte `moov` means a malformed file.
const MAX_MOOV: usize = 64 * 1024 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum TrackKind {
    Video,
    Audio,
    Other,
}

/// How the samples of a track are compressed.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Codec {
    /// H.264. `annexb_header` is `avcC`'s SPS/PPS re-framed as Annex B, which
    /// is what a decoder must be primed with before the first sample.
    H264 {
        annexb_header: Vec<u8>,
        /// NAL length-prefix size in bytes, from `lengthSizeMinusOne`.
        length_size: usize,
    },
    /// AAC in an `esds` decoder config: raw frames, **not** ADTS framed.
    Aac {
        /// `AudioSpecificConfig`, needed to write ADTS headers.
        audio_specific_config: Vec<u8>,
        sample_rate: u32,
        channels: u16,
    },
    /// AV1. `sequence_header` is `av1C`'s `configOBUs` — normally a single
    /// sequence-header OBU carrying its size field, which is what a decoder
    /// must be primed with before the first sample. Samples themselves are
    /// already in native OBU framing (`obu_has_size_field` set), so
    /// [`Mp4::read_sample`] hands them over untouched.
    Av1 { sequence_header: Vec<u8> },
    /// Something we can read but not decode. The pipeline must not guess.
    Other(String),
}

impl Codec {
    /// How this codec should be named in an error message.
    ///
    /// A refused source has to say *which* codec it uses: "no avcC header"
    /// tells someone holding an HEVC file nothing about why it was rejected.
    pub fn describe(&self) -> String {
        match self {
            Codec::H264 { .. } => "H.264/AVC".to_string(),
            Codec::Aac { .. } => "AAC".to_string(),
            // The same string `describe_sample_entry("av01")` produces, so a
            // file whose av1C is missing is named identically to one whose
            // av1C parsed — the decoder being absent is our problem, not
            // something the user can tell apart.
            Codec::Av1 { .. } => "AV1 (av01)".to_string(),
            Codec::Other(desc) => desc.clone(),
        }
    }
}

#[derive(Debug, Clone, Copy)]
pub struct Sample {
    pub offset: u64,
    pub size: u32,
    /// Decode timestamp, in track timescale.
    pub dts: u64,
    /// Composition offset (edit-list-free presentation skew), in timescale.
    pub cts_delta: i64,
    pub is_sync: bool,
}

impl Sample {
    /// Presentation timestamp in microseconds, after the edit-list shift.
    ///
    /// `dts` is unsigned (decode time cannot be negative), but the edit list
    /// moves the whole presentation timeline back so the first shown frame
    /// lands at zero. A frame shown before the shift therefore yields a
    /// negative pts, which is exactly what a player reports for it.
    pub fn pts_us(&self, timescale: u32, pts_shift: u64) -> i64 {
        let pts = self.dts as i64 + self.cts_delta - pts_shift as i64;
        pts.saturating_mul(1_000_000) / timescale.max(1) as i64
    }
    /// Decode timestamp in microseconds.
    pub fn dts_us(&self, timescale: u32) -> i64 {
        self.dts as i64 * 1_000_000 / timescale.max(1) as i64
    }
}

#[derive(Debug, Clone)]
pub struct Track {
    pub track_id: u32,
    pub kind: TrackKind,
    pub name: String,
    pub timescale: u32,
    pub duration_us: i64,
    pub codec: Codec,
    pub width: u32,
    pub height: u32,
    /// Frames per second derived from the sample table (`avc1` carries no
    /// nominal rate of its own). For an audio track this is AAC frames per
    /// second — 44100/1024 ≈ 43.07 — which is what bounds the final frame.
    /// `0.0` when the track has fewer than two samples or no time span.
    pub fps: f64,
    /// The edit-list presentation offset, in track timescale, subtracted from
    /// every composition time to get the time a player actually shows.
    ///
    /// A B-frame source stores frames in decode order with a `ctts` that
    /// makes the first *presented* frame sit a reordering-delay after decode
    /// time zero; the edit list (`elst` `media_time`) is what tells a player
    /// to skip that delay. Ignoring it leaves every presentation time — and
    /// therefore every burned-in lyric — a fixed skew ahead of the picture,
    /// which breaks requirement 1. `0` when the track carries no edit list.
    pub pts_shift: u64,
    pub samples: Vec<Sample>,
}

impl Track {
    /// End time of sample `i` in microseconds (its start + decode duration).
    pub fn sample_end_us(&self, i: usize) -> i64 {
        let start = self
            .samples
            .get(i)
            .map(|s| s.dts_us(self.timescale))
            .unwrap_or(0);
        match self.samples.get(i + 1) {
            Some(next) => next.dts_us(self.timescale),
            None => start.saturating_add(self.decode_duration_us(i)),
        }
    }

    /// Decode duration of sample `i`, taken from the running `stts` delta.
    fn decode_duration_us(&self, i: usize) -> i64 {
        let Some(cur) = self.samples.get(i) else {
            return 0;
        };
        // `stts` deltas are constant within a run; recover it from the next
        // sample's dts when there is one, else assume the track's own cadence.
        if let Some(next) = self.samples.get(i + 1) {
            let delta = next.dts.saturating_sub(cur.dts);
            return delta as i64 * 1_000_000 / self.timescale.max(1) as i64;
        }
        if self.fps > 0.0 {
            return (1_000_000.0 / self.fps) as i64;
        }
        0
    }
}

pub struct Mp4 {
    /// Seek/read cursor for sample payloads — interior mutability so
    /// [`Mp4::read_sample`] can take `&self` and the pipeline can share one
    /// `Arc<Mp4>` across its decode worker and control thread. Parse-time
    /// reading happens on a local handle before construction.
    file: std::sync::Mutex<File>,
    pub tracks: Vec<Track>,
    pub duration_us: i64,
}

impl Mp4 {
    pub fn open(path: &str) -> Result<Self, String> {
        let mut file = File::open(path).map_err(|e| format!("open {path}: {e}"))?;
        let file_len = file
            .metadata()
            .map_err(|e| format!("stat {path}: {e}"))?
            .len();

        let moov = read_top_level(&mut file, file_len, b"moov")?;
        let (tracks, duration_us) = parse_moov(&moov);

        if tracks.is_empty() {
            return Err("no readable tracks".to_string());
        }
        Ok(Self {
            file: std::sync::Mutex::new(file),
            tracks,
            duration_us,
        })
    }

    pub fn video_track(&self) -> Option<usize> {
        self.tracks.iter().position(|t| t.kind == TrackKind::Video)
    }

    /// The video track's codec, or `None` when the file has no video track.
    pub fn video_codec(&self) -> Option<&Codec> {
        Some(&self.tracks[self.video_track()?].codec)
    }

    /// Human-readable name of the video track's codec, so a caller that can
    /// only accept one codec can refuse every other one *by name*.
    pub fn video_codec_name(&self) -> Option<String> {
        self.video_codec().map(Codec::describe)
    }

    pub fn audio_track(&self) -> Option<usize> {
        self.tracks.iter().position(|t| t.kind == TrackKind::Audio)
    }

    /// Read one sample's payload, normalised to Annex B for H.264.
    ///
    /// `&self`: the seek cursor behind the reads is interior
    /// ([`Mutex`]-guarded, see the field), so a shared `Arc<Mp4>` can be
    /// read from the pipeline's decode worker and control thread at once —
    /// the lock lives only across the seek+read, never across a frame.
    pub fn read_sample(&self, track: usize, sample: usize) -> Result<Vec<u8>, String> {
        let t = self
            .tracks
            .get(track)
            .ok_or_else(|| format!("no track {track}"))?;
        let s = t
            .samples
            .get(sample)
            .ok_or_else(|| format!("no sample {sample} on track {track}"))?;
        let (offset, size) = (s.offset, s.size as usize);

        let mut buf = vec![0u8; size];
        let mut file = self
            .file
            .lock()
            .map_err(|_| "mp4 sample file lock poisoned".to_string())?;
        file.seek(SeekFrom::Start(offset))
            .map_err(|e| format!("seek {offset}: {e}"))?;
        file.read_exact(&mut buf)
            .map_err(|e| format!("read {size} bytes at {offset}: {e}"))?;
        drop(file);

        match &t.codec {
            Codec::H264 { length_size, .. } => avcc_to_annexb(&buf, *length_size),
            // AV1 samples are already in native OBU framing — `obu_has_size_field`
            // set on every OBU, which is exactly what a dav1d-style decoder
            // consumes. Verified against ffmpeg's muxer: no rewrite needed.
            Codec::Av1 { .. } => Ok(buf),
            // Audio and unknown codecs are passed through verbatim: AAC stays
            // raw (ADTS is added by the muxer), and an unknown codec is not
            // ours to reframe.
            _ => Ok(buf),
        }
    }

    /// Decoder config for the video track, ready for a decoder's prime step:
    /// Annex-B SPS/PPS for H.264, `av1C`'s configOBUs for AV1.
    pub fn video_header(&self) -> Option<&[u8]> {
        let i = self.video_track()?;
        match &self.tracks[i].codec {
            Codec::H264 { annexb_header, .. } => Some(annexb_header.as_slice()),
            Codec::Av1 { sequence_header } => Some(sequence_header.as_slice()),
            _ => None,
        }
    }
}

/// Convert an AVCC payload to Annex B using the track's declared prefix size.
fn avcc_to_annexb(data: &[u8], length_size: usize) -> Result<Vec<u8>, String> {
    let mut out = Vec::with_capacity(data.len() + 8);
    let mut i = 0usize;
    while i < data.len() {
        if i + length_size > data.len() {
            return Err(format!("truncated length prefix at byte {i}"));
        }
        let mut len = 0usize;
        for k in 0..length_size {
            len = (len << 8) | data[i + k] as usize;
        }
        i += length_size;
        if len == 0 || i + len > data.len() {
            return Err(format!("NAL length {len} overruns buffer at byte {i}"));
        }
        nal::to_annexb(&data[i..i + len], &mut out);
        i += len;
    }
    Ok(out)
}

// ---------------------------------------------------------------------------
// Top-level box reading
// ---------------------------------------------------------------------------

/// Read the payload of a top-level box (header stripped).
fn read_top_level(file: &mut File, file_len: u64, wanted: &[u8; 4]) -> Result<Vec<u8>, String> {
    let mut pos = 0u64;
    while pos + 8 <= file_len {
        file.seek(SeekFrom::Start(pos))
            .map_err(|e| format!("seek {pos}: {e}"))?;
        let mut hdr = [0u8; 8];
        file.read_exact(&mut hdr)
            .map_err(|e| format!("read header at {pos}: {e}"))?;

        let size = u32::from_be_bytes([hdr[0], hdr[1], hdr[2], hdr[3]]);
        let typ = [hdr[4], hdr[5], hdr[6], hdr[7]];
        let (body, total) = match size {
            0 => {
                // Box extends to EOF.
                (file_len - (pos + 8), file_len - pos)
            }
            1 => {
                // 64-bit extended size.
                let mut ext = [0u8; 8];
                file.read_exact(&mut ext)
                    .map_err(|e| format!("read ext size at {pos}: {e}"))?;
                let ext = u64::from_be_bytes(ext);
                if ext < 16 {
                    return Err(format!("extended size {ext} too small at {pos}"));
                }
                (ext - 16, ext)
            }
            s => (s as u64 - 8, s as u64),
        };

        if &typ == wanted {
            let body = body.min(MAX_MOOV as u64) as usize;
            let mut buf = vec![0u8; body];
            file.read_exact(&mut buf)
                .map_err(|e| format!("read {wanted:?} payload: {e}"))?;
            return Ok(buf);
        }

        if total < 8 {
            return Err(format!("box at {pos} declares size {total}"));
        }
        pos += total;
    }
    Err(format!("top-level box {wanted:?} not found"))
}

// ---------------------------------------------------------------------------
// moov / trak / stbl parsing
// ---------------------------------------------------------------------------

/// Walk the payload of a container box, yielding `(type, payload_range)`.
fn children(buf: &[u8], range: Range<usize>) -> Vec<([u8; 4], Range<usize>)> {
    let mut out = Vec::new();
    let mut i = range.start;
    while i + 8 <= range.end {
        let size = u32::from_be_bytes([buf[i], buf[i + 1], buf[i + 2], buf[i + 3]]) as usize;
        let typ = [buf[i + 4], buf[i + 5], buf[i + 6], buf[i + 7]];
        if size == 0 {
            // Runs to the end of the enclosing range.
            let end = range.end;
            if end > i + 8 {
                out.push((typ, (i + 8)..end));
            }
            break;
        }
        if size < 8 || i + size > range.end {
            break;
        }
        out.push((typ, (i + 8)..(i + size)));
        i += size;
    }
    out
}

fn first_child<'a>(buf: &'a [u8], range: &Range<usize>, typ: &[u8; 4]) -> Option<Range<usize>> {
    children(buf, range.clone())
        .into_iter()
        .find(|(t, _)| t == typ)
        .map(|(_, r)| r)
}

/// The track's edit-list presentation offset, in track timescale.
///
/// `edts/elst` maps the decode-time timeline onto the presentation timeline a
/// player shows. We only need the offset of the *first* mapped entry, which is
/// the `media_time` the presentation starts at: a player shows sample pts
/// `media_time` at presentation time zero, so every pts must be shifted back
/// by it.
///
/// The entry forms that matter here:
/// - `media_time >= 0`: a normal edit that starts `media_time` into the media.
///   This is where a B-frame source parks its reordering delay, and it is the
///   case that fixes requirement 1. Multi-entry lists are not composed — the
///   first mapped entry is taken and the rest ignored, which is correct for
///   the single-edit files our pipeline reads.
/// - `media_time == -1`: an empty edit, i.e. pure delay with no media. It
///   shifts the timeline but shows nothing, so it is skipped and the next
///   entry decides.
///
/// Returns `None` when there is no usable entry, which callers read as "no
/// shift" — the safe default, and identical to the behaviour before the edit
/// list was parsed at all.
fn parse_edit_list_shift(buf: &[u8], trak: &Range<usize>) -> Option<u64> {
    let edts = first_child(buf, trak, b"edts")?;
    let elst = first_child(buf, &edts, b"elst")?;
    let version = *buf.get(elst.start)?;
    let count = u32_at(buf, &elst, 4)? as usize;

    // Entry size differs by version: version 1 widens segment_duration and
    // media_time to 64 bits.
    let (entry_size, media_time_signed): (usize, fn(&[u8], usize) -> Option<i64>) = if version == 1
    {
        (24, |buf: &[u8], off: usize| -> Option<i64> {
            let i = off + 8; // skip 8-byte segment_duration
            let mut b = [0u8; 8];
            b.copy_from_slice(buf.get(i..i + 8)?);
            Some(i64::from_be_bytes(b))
        })
    } else {
        (12, |buf: &[u8], off: usize| -> Option<i64> {
            let i = off + 4; // skip 4-byte segment_duration
            let mut b = [0u8; 4];
            b.copy_from_slice(buf.get(i..i + 4)?);
            Some(i32::from_be_bytes(b) as i64)
        })
    };

    for n in 0..count {
        let off = elst.start + 8 + n * entry_size;
        if off + entry_size > elst.end {
            break;
        }
        let media_time = match media_time_signed(buf, off) {
            Some(t) => t,
            None => break,
        };
        if media_time < 0 {
            // Empty edit: a delay that shows no media. Not the mapping point.
            continue;
        }
        return Some(media_time as u64);
    }
    None
}

fn u32_at(buf: &[u8], r: &Range<usize>, off: usize) -> Option<u32> {
    let i = r.start + off;
    if i + 4 > r.end {
        return None;
    }
    Some(u32::from_be_bytes([
        buf[i],
        buf[i + 1],
        buf[i + 2],
        buf[i + 3],
    ]))
}

fn u16_at(buf: &[u8], r: &Range<usize>, off: usize) -> Option<u16> {
    let i = r.start + off;
    if i + 2 > r.end {
        return None;
    }
    Some(u16::from_be_bytes([buf[i], buf[i + 1]]))
}

fn u64_at(buf: &[u8], r: &Range<usize>, off: usize) -> Option<u64> {
    let i = r.start + off;
    if i + 8 > r.end {
        return None;
    }
    Some(u64::from_be_bytes([
        buf[i],
        buf[i + 1],
        buf[i + 2],
        buf[i + 3],
        buf[i + 4],
        buf[i + 5],
        buf[i + 6],
        buf[i + 7],
    ]))
}

fn parse_moov(moov: &[u8]) -> (Vec<Track>, i64) {
    let full = 0..moov.len();

    // `mvhd` gives the movie duration; a track may be shorter.
    let mvhd_duration = first_child(moov, &full, b"mvhd").and_then(|r| {
        let version = moov[r.start];
        if version == 1 {
            let ts = u32_at(moov, &r, 20)?;
            let dur = u64_at(moov, &r, 24)?;
            Some(dur as i64 * 1_000_000 / ts.max(1) as i64)
        } else {
            let ts = u32_at(moov, &r, 12)?;
            let dur = u32_at(moov, &r, 16)?;
            Some(dur as i64 * 1_000_000 / ts.max(1) as i64)
        }
    });

    let mut tracks = Vec::new();
    for (_, trak) in children(moov, full.clone()) {
        if let Some(t) = parse_trak(moov, trak) {
            tracks.push(t);
        }
    }
    let track_max = tracks.iter().map(|t| t.duration_us).max().unwrap_or(0);
    (tracks, mvhd_duration.unwrap_or(track_max).max(track_max))
}

fn parse_trak(buf: &[u8], trak: Range<usize>) -> Option<Track> {
    let tkhd = first_child(buf, &trak, b"tkhd")?;
    let version = buf[tkhd.start];
    let track_id = if version == 1 {
        u32_at(buf, &tkhd, 20)?
    } else {
        u32_at(buf, &tkhd, 12)?
    };

    let mdia = first_child(buf, &trak, b"mdia")?;
    let mdhd = first_child(buf, &mdia, b"mdhd")?;
    let v = buf[mdhd.start];
    let (timescale, mdia_duration) = if v == 1 {
        (u32_at(buf, &mdhd, 20)?, u64_at(buf, &mdhd, 24)?)
    } else {
        (u32_at(buf, &mdhd, 12)?, u32_at(buf, &mdhd, 16)? as u64)
    };
    if timescale == 0 {
        return None;
    }

    let hdlr = first_child(buf, &mdia, b"hdlr")?;
    // FullBox(4) + pre_defined(4) + handler_type(4)
    let handler = [
        *buf.get(hdlr.start + 8)?,
        *buf.get(hdlr.start + 9)?,
        *buf.get(hdlr.start + 10)?,
        *buf.get(hdlr.start + 11)?,
    ];
    let kind = match &handler {
        b"vide" => TrackKind::Video,
        b"soun" => TrackKind::Audio,
        _ => TrackKind::Other,
    };

    let minf = first_child(buf, &mdia, b"minf")?;
    let stbl = first_child(buf, &minf, b"stbl")?;

    let stsd = first_child(buf, &stbl, b"stsd")?;
    let entry_count = u32_at(buf, &stsd, 4)? as usize;
    if entry_count == 0 {
        return None;
    }
    // The first sample entry begins after version/flags + entry_count; its
    // own box carries its size and fourcc.
    let entry_start = stsd.start + 8;
    let entry_range = {
        let start = entry_start;
        if start + 8 > stsd.end {
            return None;
        }
        let size = u32::from_be_bytes([buf[start], buf[start + 1], buf[start + 2], buf[start + 3]])
            as usize;
        if size < 8 || start + size > stsd.end {
            return None;
        }
        (start + 8)..(start + size)
    };
    let entry_type = [
        buf[entry_start + 4],
        buf[entry_start + 5],
        buf[entry_start + 6],
        buf[entry_start + 7],
    ];

    let (codec, width, height, fps, name) =
        parse_sample_entry(buf, &entry_range, &entry_type, kind)?;

    let samples = parse_sample_table(buf, &stbl, kind)?;
    // `avc1` carries no frame rate, so `parse_sample_entry` can only say
    // "unknown". Derive it here from the sample table: without it the last
    // sample has no following DTS to bound it and `sample_end_us` would
    // report a zero-length final frame.
    let fps = if fps > 0.0 {
        fps
    } else {
        derive_fps(&samples, timescale)
    };
    let duration_us = mdia_duration as i64 * 1_000_000 / timescale as i64;
    // The edit list (`elst`) is the only thing that says where the presentation
    // timeline begins. A B-frame source parks the reordering delay there, and
    // a player skips it; so must we, or every burned-in lyric lands a fixed
    // skew ahead of the picture it belongs to.
    let pts_shift = parse_edit_list_shift(buf, &trak).unwrap_or(0);

    Some(Track {
        track_id,
        kind,
        name,
        timescale,
        duration_us,
        codec,
        width,
        height,
        fps,
        pts_shift,
        samples,
    })
}

/// Average frame rate from the sample table: `(n-1) * timescale / Δdts`.
/// Returns `0.0` when there are fewer than two samples or no time span,
/// so callers can tell "unknown" from "measured".
fn derive_fps(samples: &[Sample], timescale: u32) -> f64 {
    if samples.len() < 2 || timescale == 0 {
        return 0.0;
    }
    let span = samples.last().unwrap().dts.saturating_sub(samples[0].dts);
    if span == 0 {
        return 0.0;
    }
    (samples.len() - 1) as f64 * timescale as f64 / span as f64
}

/// Parse one `stsd` sample entry into a codec + display geometry.
fn parse_sample_entry(
    buf: &[u8],
    entry: &Range<usize>,
    entry_type: &[u8; 4],
    kind: TrackKind,
) -> Option<(Codec, u32, u32, f64, String)> {
    // Both Visual and Sound sample entries start with SampleEntry:
    // 6 reserved bytes + data_reference_index.
    if entry.len() < 8 {
        return None;
    }

    if kind == TrackKind::Audio && entry_type == b"mp4a" {
        // SampleEntry(8) + SoundDescription(20) = 28, then children.
        let channels = u16_at(buf, entry, 16).unwrap_or(2);
        let sample_rate = u32_at(buf, entry, 24).unwrap_or(44_100) >> 16;
        let children_start = entry.start + 28;
        if children_start > entry.end {
            return None;
        }
        let child_range = children_start..entry.end;
        let esds = first_child(buf, &child_range, b"esds")?;
        let asc = parse_esds_asc(&buf[esds.start..esds.end])?;
        return Some((
            Codec::Aac {
                audio_specific_config: asc,
                sample_rate: sample_rate.max(1),
                channels,
            },
            0,
            0,
            0.0,
            "aac".to_string(),
        ));
    }

    if matches!(entry_type, b"avc1" | b"avc3") {
        // VisualSampleEntry is 78 bytes, then children.
        if entry.len() < 78 {
            return None;
        }
        let width = u16_at(buf, entry, 24)? as u32;
        let height = u16_at(buf, entry, 26)? as u32;
        let children_start = entry.start + 78;
        if children_start > entry.end {
            return None;
        }
        let child_range = children_start..entry.end;
        let avcc = first_child(buf, &child_range, b"avcC")?;
        let (annexb_header, length_size) = parse_avcc(&buf[avcc.start..avcc.end])?;
        // Nominal frame rate: timescale-based, refined later by the caller.
        return Some((
            Codec::H264 {
                annexb_header,
                length_size,
            },
            width,
            height,
            0.0,
            "h264".to_string(),
        ));
    }

    if matches!(entry_type, b"av01") {
        // Same 78-byte VisualSampleEntry prefix as avc1, then children —
        // `av1C` carries the AV1CodecConfigurationRecord.
        if entry.len() < 78 {
            return None;
        }
        let width = u16_at(buf, entry, 24)? as u32;
        let height = u16_at(buf, entry, 26)? as u32;
        let children_start = entry.start + 78;
        if children_start > entry.end {
            return None;
        }
        let child_range = children_start..entry.end;
        // Without a parseable av1C the track is still carried and named below
        // — a file we must refuse should say "AV1", not fail to open.
        if let Some(av1c) = first_child(buf, &child_range, b"av1C") {
            if let Some(sequence_header) = parse_av1c(&buf[av1c.start..av1c.end]) {
                return Some((
                    Codec::Av1 { sequence_header },
                    width,
                    height,
                    0.0,
                    "av1".to_string(),
                ));
            }
        }
        // Fall through to the generic carry-and-name path.
    }

    // Every video sample entry — `avc1`, `hvc1`, `av01` and the rest — starts
    // with the same 78-byte VisualSampleEntry prefix, so the frame size is
    // readable whatever the codec is. Carrying it means a file we must refuse
    // still reports what it is, instead of failing first on "no dimensions"
    // and never naming the codec that was actually the problem.
    let (width, height) = if kind == TrackKind::Video {
        if entry.len() < 78 {
            return None;
        }
        (
            u16_at(buf, entry, 24)? as u32,
            u16_at(buf, entry, 26)? as u32,
        )
    } else {
        (0, 0)
    };

    // Something else we can carry but not decode. Name it so a refused
    // source can say what it actually is rather than printing an opaque
    // fourcc back at the user.
    let fourcc = String::from_utf8_lossy(entry_type).to_string();
    let described = describe_sample_entry(&fourcc);
    Some((Codec::Other(described), width, height, 0.0, fourcc))
}

/// Human name for a sample entry this demuxer can carry but not decode.
///
/// Recognises the codecs that actually turn up in the wild so that refusing
/// one is informative — an HEVC or AV1 file is a normal thing to be handed,
/// not a corrupt one.
fn describe_sample_entry(fourcc: &str) -> String {
    match fourcc {
        "hvc1" | "hev1" => format!("HEVC/H.265 ({fourcc})"),
        "av01" => format!("AV1 ({fourcc})"),
        "vp09" => format!("VP9 ({fourcc})"),
        "vvc1" | "vvi1" => format!("VVC/H.266 ({fourcc})"),
        "mp4v" => format!("MPEG-4 Visual ({fourcc})"),
        "ac-3" | "ec-3" => format!("Dolby audio ({fourcc})"),
        other => format!("codec '{other}'"),
    }
}

/// `avcC` (AVCDecoderConfigurationRecord) → Annex-B SPS/PPS + NAL prefix size.
fn parse_avcc(data: &[u8]) -> Option<(Vec<u8>, usize)> {
    if data.len() < 7 {
        return None;
    }
    // data[0] version, [1] profile, [2] compat, [3] level,
    // [4] 0xFC | lengthSizeMinusOne
    let length_size = ((data[4] & 0x03) as usize) + 1;
    let mut i = 5;
    let num_sps = (data[i] & 0x1F) as usize;
    i += 1;
    let mut out = Vec::new();
    for _ in 0..num_sps {
        if i + 2 > data.len() {
            return None;
        }
        let len = u16::from_be_bytes([data[i], data[i + 1]]) as usize;
        i += 2;
        if i + len > data.len() {
            return None;
        }
        nal::to_annexb(&data[i..i + len], &mut out);
        i += len;
    }
    if i >= data.len() {
        return Some((out, length_size));
    }
    let num_pps = data[i] as usize;
    i += 1;
    for _ in 0..num_pps {
        if i + 2 > data.len() {
            return None;
        }
        let len = u16::from_be_bytes([data[i], data[i + 1]]) as usize;
        i += 2;
        if i + len > data.len() {
            return None;
        }
        nal::to_annexb(&data[i..i + len], &mut out);
        i += len;
    }
    Some((out, length_size))
}

/// `av1C` (AV1CodecConfigurationRecord) → the `configOBUs` a decoder is primed
/// with.
///
/// The record is 4 bytes of flags followed by `configOBUs`. Only `marker` and
/// `version` are validated here; the other flag bits (profile, level, tier,
/// bit depth, chroma subsampling, chroma sample position) describe the stream
/// but a software decoder reads them from the sequence-header OBU itself, so
/// they are not carried. `configOBUs` is normally that one OBU with its size
/// field set.
fn parse_av1c(data: &[u8]) -> Option<Vec<u8>> {
    if data.len() < 4 {
        return None;
    }
    // marker (1 bit) must be 1, version (7 bits) must be 1.
    if data[0] != 0x81 {
        return None;
    }
    let config = &data[4..];
    // An empty configOBUs is legal per the spec but useless to a decoder; it
    // is refused here rather than priming with nothing and failing later on
    // the first sample with an opaque error.
    if config.is_empty() {
        return None;
    }
    Some(config.to_vec())
}

/// `esds` → `AudioSpecificConfig` (the 5-byte descriptor payload).
fn parse_esds_es(data: &[u8]) -> Option<Vec<u8>> {
    // Descriptor: tag(1) + length (1..4 bytes, MSB-continuation).
    if data.is_empty() || data[0] != 0x03 {
        return None;
    }
    let mut i = 1usize;
    let mut len = 0usize;
    for _ in 0..4 {
        let b = *data.get(i)?;
        i += 1;
        len = (len << 7) | (b & 0x7F) as usize;
        if b & 0x80 == 0 {
            break;
        }
    }
    // ES_Descriptor: ES_ID(2) + flags(1) [+ optional deps]
    i += 3;
    // DecoderConfigDescriptor: tag(1) + length + 13 bytes + decoder specific
    if data.get(i) != Some(&0x04) {
        return None;
    }
    i += 1;
    let mut dlen = 0usize;
    for _ in 0..4 {
        let b = *data.get(i)?;
        i += 1;
        dlen = (dlen << 7) | (b & 0x7F) as usize;
        if b & 0x80 == 0 {
            break;
        }
    }
    i += 13;
    // DecoderSpecificInfo: tag(0x05) + length + ASC
    if data.get(i) != Some(&0x05) {
        return None;
    }
    i += 1;
    let mut alen = 0usize;
    for _ in 0..4 {
        let b = *data.get(i)?;
        i += 1;
        alen = (alen << 7) | (b & 0x7F) as usize;
        if b & 0x80 == 0 {
            break;
        }
    }
    if i + alen > data.len() {
        return None;
    }
    let _ = (len, dlen);
    Some(data[i..i + alen].to_vec())
}

/// `esds` box payload → `AudioSpecificConfig`.
fn parse_esds_asc(data: &[u8]) -> Option<Vec<u8>> {
    if data.len() < 4 {
        return None;
    }
    parse_esds_es(&data[4..])
}

// ---------------------------------------------------------------------------
// stbl sample tables
// ---------------------------------------------------------------------------

/// Expand the four sample tables into a flat, dts-sorted sample list.
fn parse_sample_table(buf: &[u8], stbl: &Range<usize>, kind: TrackKind) -> Option<Vec<Sample>> {
    // stsz: sample_size + sample_count + entries
    let stsz = first_child(buf, stbl, b"stsz")?;
    let fixed = u32_at(buf, &stsz, 4)?;
    let count = u32_at(buf, &stsz, 8)? as usize;
    if count == 0 {
        return Some(Vec::new());
    }
    let mut sizes = Vec::with_capacity(count);
    if fixed != 0 {
        sizes.resize(count, fixed);
    } else {
        let entries_start = stsz.start + 12;
        if entries_start + count * 4 > stsz.end {
            return None;
        }
        for i in 0..count {
            let p = entries_start + i * 4;
            sizes.push(u32::from_be_bytes([
                buf[p],
                buf[p + 1],
                buf[p + 2],
                buf[p + 3],
            ]));
        }
    }

    // stsc: (first_chunk, samples_per_chunk) runs
    let stsc = first_child(buf, stbl, b"stsc")?;
    let sc_count = u32_at(buf, &stsc, 4)? as usize;
    let mut sc_entries = Vec::with_capacity(sc_count);
    for i in 0..sc_count {
        let p = stsc.start + 8 + i * 12;
        if p + 12 > stsc.end {
            return None;
        }
        let first = u32::from_be_bytes([buf[p], buf[p + 1], buf[p + 2], buf[p + 3]]);
        let per = u32::from_be_bytes([buf[p + 4], buf[p + 5], buf[p + 6], buf[p + 7]]);
        sc_entries.push((first.max(1), per));
    }
    if sc_entries.is_empty() {
        return None;
    }

    // stco / co64: chunk offsets. Kept as u64 — a 32-bit file truncates
    // fine, but a `co64` above 4 GiB must not silently land in the middle
    // of a sample.
    let chunk_offsets: Vec<u64> = if let Some(stco) = first_child(buf, stbl, b"stco") {
        read_u32_list(buf, &stco, 4)?
            .into_iter()
            .map(u64::from)
            .collect()
    } else if let Some(co64) = first_child(buf, stbl, b"co64") {
        read_u64_list(buf, &co64, 4)?
    } else {
        return None;
    };

    // Assign each sample an offset by walking chunks.
    let mut offsets = Vec::with_capacity(count);
    let mut sample_idx = 0usize;
    for (ci, &chunk_off) in chunk_offsets.iter().enumerate() {
        if sample_idx >= count {
            break;
        }
        let chunk_no = (ci as u32) + 1;
        let per = samples_per_chunk(&sc_entries, chunk_no);
        let mut off = chunk_off;
        for _ in 0..per {
            if sample_idx >= count {
                break;
            }
            offsets.push(off);
            off += u64::from(sizes[sample_idx]);
            sample_idx += 1;
        }
    }
    if offsets.len() < count {
        // Some writers put every sample in the last chunk; fall back to a
        // sequential layout only if offsets ran out, which would otherwise
        // yield a silently corrupt stream.
        return None;
    }

    // stts: decode deltas
    let stts = first_child(buf, stbl, b"stts")?;
    let deltas = expand_u32_pairs(buf, &stts)?;
    if deltas.len() < count {
        return None;
    }

    // ctts (optional): composition offsets
    let cts_deltas: Vec<i64> = if let Some(ctts) = first_child(buf, stbl, b"ctts") {
        let version = buf[ctts.start];
        expand_ctts_pairs(buf, &ctts, version == 1)?
    } else {
        vec![0; count]
    };

    // stss (optional): sync samples; absent means every sample is sync.
    let sync: Vec<usize> = if let Some(stss) = first_child(buf, stbl, b"stss") {
        let n = u32_at(buf, &stss, 4)? as usize;
        let mut v = Vec::with_capacity(n);
        for i in 0..n {
            let p = stss.start + 8 + i * 4;
            if p + 4 > stss.end {
                return None;
            }
            v.push(u32::from_be_bytes([buf[p], buf[p + 1], buf[p + 2], buf[p + 3]]) as usize);
        }
        v
    } else if kind == TrackKind::Video {
        // No stss in a video track is unusual but legal: treat all as sync.
        (1..=count).collect()
    } else {
        Vec::new()
    };

    let mut samples = Vec::with_capacity(count);
    let mut dts = 0u64;
    for i in 0..count {
        let is_sync = if kind == TrackKind::Video {
            if sync.is_empty() {
                true
            } else {
                sync.binary_search(&(i + 1)).is_ok()
            }
        } else {
            true
        };
        samples.push(Sample {
            offset: offsets[i],
            size: sizes[i],
            dts,
            cts_delta: cts_deltas.get(i).copied().unwrap_or(0),
            is_sync,
        });
        dts += deltas[i] as u64;
    }
    Some(samples)
}

fn samples_per_chunk(entries: &[(u32, u32)], chunk_no: u32) -> u32 {
    let mut per = entries[0].1;
    for &(first, p) in entries {
        if first <= chunk_no {
            per = p;
        } else {
            break;
        }
    }
    per
}

fn read_u32_list(buf: &[u8], r: &Range<usize>, skip: usize) -> Option<Vec<u32>> {
    let count = u32_at(buf, r, skip)? as usize;
    let start = r.start + skip + 4;
    if start + count * 4 > r.end {
        return None;
    }
    Some(
        (0..count)
            .map(|i| {
                let p = start + i * 4;
                u32::from_be_bytes([buf[p], buf[p + 1], buf[p + 2], buf[p + 3]])
            })
            .collect(),
    )
}

fn read_u64_list(buf: &[u8], r: &Range<usize>, skip: usize) -> Option<Vec<u64>> {
    let count = u32_at(buf, r, skip)? as usize;
    let start = r.start + skip + 4;
    if start + count * 8 > r.end {
        return None;
    }
    Some(
        (0..count)
            .map(|i| u64_at(buf, r, skip + 4 + i * 8).unwrap_or(0))
            .collect(),
    )
}

/// `stts` → one decode delta per sample.
fn expand_u32_pairs(buf: &[u8], r: &Range<usize>) -> Option<Vec<u32>> {
    let entry_count = u32_at(buf, r, 4)? as usize;
    let mut out = Vec::new();
    let mut i = 0usize;
    while i < entry_count {
        let p = r.start + 8 + i * 8;
        if p + 8 > r.end {
            return None;
        }
        let n = u32::from_be_bytes([buf[p], buf[p + 1], buf[p + 2], buf[p + 3]]) as usize;
        let delta = u32::from_be_bytes([buf[p + 4], buf[p + 5], buf[p + 6], buf[p + 7]]);
        out.resize(out.len() + n, delta);
        i += 1;
    }
    Some(out)
}

/// `ctts` → one composition offset per sample (signed when version == 1).
fn expand_ctts_pairs(buf: &[u8], r: &Range<usize>, signed: bool) -> Option<Vec<i64>> {
    let entry_count = u32_at(buf, r, 4)? as usize;
    let mut out = Vec::new();
    for i in 0..entry_count {
        let p = r.start + 8 + i * 8;
        if p + 8 > r.end {
            return None;
        }
        let n = u32::from_be_bytes([buf[p], buf[p + 1], buf[p + 2], buf[p + 3]]) as usize;
        let raw = u32::from_be_bytes([buf[p + 4], buf[p + 5], buf[p + 6], buf[p + 7]]);
        let v = if signed {
            raw as i32 as i64
        } else {
            raw as i64
        };
        out.resize(out.len() + n, v);
    }
    Some(out)
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;

    // ── tiny ISOBMFF writer ────────────────────────────────────────────────
    fn box_of(typ: &[u8; 4], payload: &[u8]) -> Vec<u8> {
        let mut v = Vec::with_capacity(8 + payload.len());
        v.extend_from_slice(&((payload.len() + 8) as u32).to_be_bytes());
        v.extend_from_slice(typ);
        v.extend_from_slice(payload);
        v
    }
    fn fullbox(typ: &[u8; 4], body: &[u8]) -> Vec<u8> {
        let mut p = vec![0u8; 4]; // version 0 + flags
        p.extend_from_slice(body);
        box_of(typ, &p)
    }

    /// A `moov` with one H.264 video track laid out exactly as the tables say:
    /// 4 samples across 2 chunks, only #1 and #3 sync, sizes 10/20/30/40,
    /// decode deltas 1000 each (timescale 1000 ⇒ 1 ms/sample), ctts +500.
    ///
    /// When `elst_media_time` is `Some`, an `edts/elst` is inserted that starts
    /// the presentation timeline that many ticks into the media — the shape a
    /// B-frame source writes to park its reordering delay.
    ///
    /// Containers (`trak`/`mdia`/`minf`/`stbl`) are built by concatenating
    /// *complete child boxes* and wrapping the result — a FullBox's payload
    /// starts with its own version/flags, so appending children to a
    /// version-prefixed box would leave the size field covering the wrong
    /// span and the children invisible.
    fn moov_video() -> Vec<u8> {
        moov_video_inner(None, false)
    }

    /// As `moov_video`, but the track carries an `elst` starting presentation
    /// at `media_time` ticks into the media (timescale 1000).
    fn moov_video_with_elst(media_time: i32) -> Vec<u8> {
        moov_video_inner(Some(single_elst_body(media_time)), false)
    }

    /// The same moov, but the sample entry is `av01` with an `av1C` child
    /// carrying the `configOBUs` ffmpeg writes. Built structurally, not by
    /// patching bytes: every box size is computed by `box_of` as the entry is
    /// assembled, so the whole tree stays consistent.
    fn moov_av1() -> Vec<u8> {
        moov_video_inner(None, true)
    }

    /// An `elst` body (version/flags + one entry) whose media_time marks where
    /// the presentation timeline begins.
    fn single_elst_body(media_time: i32) -> Vec<u8> {
        let mut body = 0u32.to_be_bytes().to_vec(); // version 0 + flags
        body.extend_from_slice(&1u32.to_be_bytes()); // entry_count
        body.extend_from_slice(&4_000u32.to_be_bytes()); // segment_duration
        body.extend_from_slice(&media_time.to_be_bytes());
        body.extend_from_slice(&0x0001_0000u32.to_be_bytes()); // rate 1.0
        body
    }

    fn moov_video_inner(elst_body: Option<Vec<u8>>, av1: bool) -> Vec<u8> {
        // ── leaves ─────────────────────────────────────────────────────────
        // tkhd (v0): creation, modification, track_id …
        let tkhd = fullbox(
            b"tkhd",
            &[
                0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0x0F, 0xA0,
            ],
        );
        // mdhd (v0): creation, modification, timescale, duration, lang, quality
        let mdhd = fullbox(
            b"mdhd",
            &[
                0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x03, 0xE8, // timescale 1000
                0, 0, 0x0F, 0xA0, // duration 4000
                0x55, 0xC4, 0, 0,
            ],
        );
        // hdlr: pre_defined, handler_type, reserved, name
        let hdlr = fullbox(
            b"hdlr",
            &[
                0, 0, 0, 0, b'v', b'i', b'd', b'e', 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
                b'v', b'i', b'd', b'e', 0,
            ],
        );

        // ── stbl ───────────────────────────────────────────────────────────
        let mut stsd_entry = Vec::new();
        stsd_entry.extend_from_slice(&0u32.to_be_bytes());
        stsd_entry.extend_from_slice(&0u16.to_be_bytes());
        stsd_entry.extend_from_slice(&1u16.to_be_bytes()); // data_ref_index
        stsd_entry.extend_from_slice(&[0u8; 16]);
        stsd_entry.extend_from_slice(&640u16.to_be_bytes());
        stsd_entry.extend_from_slice(&360u16.to_be_bytes());
        stsd_entry.extend_from_slice(&0x0048_0000u32.to_be_bytes());
        stsd_entry.extend_from_slice(&0x0048_0000u32.to_be_bytes());
        stsd_entry.extend_from_slice(&0u32.to_be_bytes());
        stsd_entry.extend_from_slice(&1u16.to_be_bytes());
        stsd_entry.extend_from_slice(&[0u8; 32]);
        stsd_entry.extend_from_slice(&0x0018u16.to_be_bytes());
        stsd_entry.extend_from_slice(&(-1i16).to_be_bytes());
        assert_eq!(stsd_entry.len(), 78, "VisualSampleEntry is 78 bytes");

        let mut vse_payload = stsd_entry;
        let (sample_entry_fourcc, child_box): (&[u8; 4], Vec<u8>) = if av1 {
            // `av1C` = 4 flag bytes + the configOBUs ffmpeg writes.
            let mut record = vec![0x81u8, 0x00, 0x0c, 0x00];
            record.extend_from_slice(FFMPEG_AV1_CONFIG_OBUS);
            (b"av01", box_of(b"av1C", &record))
        } else {
            let sps = [0x67u8, 0x42, 0x00, 0x1e];
            let pps = [0x68u8, 0xce, 0x38, 0x80];
            let mut avcc = vec![1u8, 0x42, 0x00, 0x1e, 0xFF, 0xE1];
            avcc.extend_from_slice(&(sps.len() as u16).to_be_bytes());
            avcc.extend_from_slice(&sps);
            avcc.push(1);
            avcc.extend_from_slice(&(pps.len() as u16).to_be_bytes());
            avcc.extend_from_slice(&pps);
            (b"avc1", box_of(b"avcC", &avcc))
        };
        vse_payload.extend_from_slice(&child_box);
        let sample_entry = box_of(sample_entry_fourcc, &vse_payload);

        let mut stsd_body = 0u32.to_be_bytes().to_vec(); // version/flags
        stsd_body.extend_from_slice(&1u32.to_be_bytes());
        stsd_body.extend_from_slice(&sample_entry);
        let stsd = box_of(b"stsd", &stsd_body);

        // entry_count = 1, one run: 4 samples at 1000/1000 s each
        let stts = fullbox(b"stts", &[0, 0, 0, 1, 0, 0, 0, 4, 0, 0, 0x03, 0xE8]);
        let stss = fullbox(b"stss", &[0, 0, 0, 2, 0, 0, 0, 1, 0, 0, 0, 3]);
        // ctts entries must tile every sample: one run covering all four.
        // A count of 1 would leave samples 2..=4 uncovered (offset 0).
        let ctts = fullbox(b"ctts", &[0, 0, 0, 1, 0, 0, 0, 4, 0, 0, 0x01, 0xF4]);
        let mut stsz_body = 0u32.to_be_bytes().to_vec(); // version/flags
        stsz_body.extend_from_slice(&0u32.to_be_bytes()); // variable sizes
        stsz_body.extend_from_slice(&4u32.to_be_bytes());
        for sz in [10u32, 20, 30, 40] {
            stsz_body.extend_from_slice(&sz.to_be_bytes());
        }
        let stsz = box_of(b"stsz", &stsz_body);
        // chunk 1 ⇒ 1 sample; chunk 2 ⇒ 3 samples.
        // Each entry is 12 bytes: first_chunk, samples_per_chunk,
        // sample_description_index — dropping the third truncates run #2.
        let mut stsc_body = 0u32.to_be_bytes().to_vec(); // version/flags
        stsc_body.extend_from_slice(&2u32.to_be_bytes()); // entry_count
        for (first, per) in [(1u32, 1u32), (2, 3)] {
            stsc_body.extend_from_slice(&first.to_be_bytes());
            stsc_body.extend_from_slice(&per.to_be_bytes());
            stsc_body.extend_from_slice(&1u32.to_be_bytes()); // desc index
        }
        let stsc = box_of(b"stsc", &stsc_body);
        // chunks at byte 1000 and 1010
        let stco = fullbox(b"stco", &[0, 0, 0, 2, 0, 0, 0x03, 0xE8, 0, 0, 0x03, 0xF2]);

        let stbl = box_of(
            b"stbl",
            &[stsd, stts, stss, ctts, stsz, stsc, stco].concat(),
        );
        let minf = box_of(b"minf", &stbl);
        let mdia = box_of(b"mdia", &[mdhd, hdlr, minf].concat());

        // edts/elst, only when asked: version 0, one entry whose media_time
        // marks where the presentation timeline begins.
        let trak = match elst_body {
            Some(body) => {
                let elst = box_of(b"elst", &body);
                let edts = box_of(b"edts", &elst);
                box_of(b"trak", &[tkhd, edts, mdia].concat())
            }
            None => box_of(b"trak", &[tkhd, mdia].concat()),
        };

        // mvhd (v0): creation, modification, timescale, duration, …
        let mvhd = fullbox(
            b"mvhd",
            &[
                0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x03, 0xE8, 0, 0, 0x0F, 0xA0, 0, 0, 0, 2,
            ],
        );
        box_of(b"moov", &[mvhd, trak].concat())
    }

    // ── framing helpers ────────────────────────────────────────────────────

    #[test]
    fn avcc_samples_become_annex_b() {
        let mut raw = Vec::new();
        for nal in [&[0x65u8, 1, 2][..], &[0x41u8, 3][..]] {
            raw.extend_from_slice(&(nal.len() as u32).to_be_bytes());
            raw.extend_from_slice(nal);
        }
        let out = avcc_to_annexb(&raw, 4).unwrap();
        assert_eq!(out, [0, 0, 0, 1, 0x65, 1, 2, 0, 0, 0, 1, 0x41, 3]);
    }

    #[test]
    fn avcc_rejects_overrunning_length() {
        let mut raw = (100u32).to_be_bytes().to_vec();
        raw.extend_from_slice(&[0x65, 1]);
        assert!(avcc_to_annexb(&raw, 4).is_err());
    }

    #[test]
    fn avcc_respects_two_byte_prefixes() {
        let mut raw = (2u16).to_be_bytes().to_vec();
        raw.extend_from_slice(&[0x65, 9]);
        let out = avcc_to_annexb(&raw, 2).unwrap();
        assert_eq!(out, [0, 0, 0, 1, 0x65, 9]);
    }

    #[test]
    fn parse_avcc_yields_annex_b_header_and_prefix_size() {
        let sps = [0x67u8, 0x42, 0x00, 0x1e];
        let pps = [0x68u8, 0xce, 0x38, 0x80];
        let mut d = vec![1u8, 0x42, 0x00, 0x1e, 0xFF, 0xE1];
        d.extend_from_slice(&(sps.len() as u16).to_be_bytes());
        d.extend_from_slice(&sps);
        d.push(1);
        d.extend_from_slice(&(pps.len() as u16).to_be_bytes());
        d.extend_from_slice(&pps);

        let (header, len) = parse_avcc(&d).unwrap();
        assert_eq!(len, 4);
        let nals = nal::split_annexb(&header);
        assert_eq!(nals.len(), 2);
        assert!(nal::is_sps(nals[0]));
        assert!(nal::is_pps(nals[1]));
    }

    // ── sample-table expansion ─────────────────────────────────────────────

    #[test]
    fn stts_runs_expand_per_sample() {
        let mut body = 3u32.to_be_bytes().to_vec(); // entry_count
        body.extend_from_slice(&2u32.to_be_bytes()); // 2 × 10
        body.extend_from_slice(&10u32.to_be_bytes());
        body.extend_from_slice(&1u32.to_be_bytes()); // 1 × 30
        body.extend_from_slice(&30u32.to_be_bytes());
        body.extend_from_slice(&1u32.to_be_bytes()); // 1 × 40
        body.extend_from_slice(&40u32.to_be_bytes());
        let b = fullbox(b"stts", &body);
        // `first_child` yields the payload, i.e. after the 8-byte box header.
        let r = 8..b.len();
        assert_eq!(expand_u32_pairs(&b, &r).unwrap(), vec![10, 10, 30, 40]);
    }

    #[test]
    fn ctts_signed_offsets_from_version_1() {
        let mut payload = vec![1u8, 0, 0, 0]; // version 1, flags 0
        payload.extend_from_slice(&2u32.to_be_bytes()); // entry_count
        payload.extend_from_slice(&1u32.to_be_bytes()); // count
        payload.extend_from_slice(&(-1i32 as u32).to_be_bytes());
        payload.extend_from_slice(&1u32.to_be_bytes());
        payload.extend_from_slice(&5i32.to_be_bytes());
        let b = box_of(b"ctts", &payload);
        assert_eq!(b[8], 1, "ctts must carry version 1 for signed offsets");
        let r = 8..b.len();
        assert_eq!(expand_ctts_pairs(&b, &r, true).unwrap(), vec![-1, 5]);
    }

    #[test]
    fn stsc_lookup_follows_the_enclosing_run() {
        let entries = [(1u32, 1u32), (2, 3), (5, 2)];
        assert_eq!(samples_per_chunk(&entries, 1), 1);
        assert_eq!(samples_per_chunk(&entries, 4), 3);
        assert_eq!(samples_per_chunk(&entries, 5), 2);
    }

    // ── end to end through parse_moov ──────────────────────────────────────

    #[test]
    fn parses_track_geometry_and_codec() {
        let moov = moov_video();
        let (tracks, duration) = parse_moov(&moov[8..]);
        assert_eq!(tracks.len(), 1);
        let t = &tracks[0];
        assert_eq!(t.kind, TrackKind::Video);
        assert_eq!(t.track_id, 1);
        assert_eq!(t.timescale, 1000);
        assert_eq!(t.width, 640);
        assert_eq!(t.height, 360);
        // mdhd duration 4000 @ timescale 1000 ⇒ 4 s
        assert_eq!(t.duration_us, 4_000_000);
        assert_eq!(duration, 4_000_000);
        match &t.codec {
            Codec::H264 {
                annexb_header,
                length_size,
            } => {
                assert_eq!(*length_size, 4);
                let nals = nal::split_annexb(annexb_header);
                assert_eq!(nals.len(), 2, "SPS + PPS");
            }
            other => panic!("expected H264, got {other:?}"),
        }
    }

    #[test]
    fn expands_sizes_offsets_deltas_and_sync() {
        let moov = moov_video();
        let (tracks, _) = parse_moov(&moov[8..]);
        let t = &tracks[0];
        assert_eq!(t.samples.len(), 4);

        // sizes straight out of stsz
        let sizes: Vec<u32> = t.samples.iter().map(|s| s.size).collect();
        assert_eq!(sizes, vec![10, 20, 30, 40]);

        // chunk 1 holds sample 1 at offset 1000; chunk 2 holds 2..=4 at 1010,
        // laid out back to back by their own sizes.
        let offsets: Vec<u64> = t.samples.iter().map(|s| s.offset).collect();
        assert_eq!(offsets, vec![1000, 1010, 1030, 1060]);

        // stts: one run of 4 samples at delta 1000 with timescale 1000
        // ⇒ one second apart ⇒ 1_000_000 µs, not 1000 µs.
        let dts: Vec<i64> = t.samples.iter().map(|s| s.dts_us(t.timescale)).collect();
        assert_eq!(dts, vec![0, 1_000_000, 2_000_000, 3_000_000]);

        // ctts: +500 ticks on every sample ⇒ +500_000 µs
        let pts: Vec<i64> = t
            .samples
            .iter()
            .map(|s| s.pts_us(t.timescale, t.pts_shift))
            .collect();
        assert_eq!(pts, vec![500_000, 1_500_000, 2_500_000, 3_500_000]);

        // stss: 1 and 3 are sync
        let sync: Vec<bool> = t.samples.iter().map(|s| s.is_sync).collect();
        assert_eq!(sync, vec![true, false, true, false]);
    }

    #[test]
    fn an_edit_list_shifts_presentation_back_to_zero() {
        // ctts +500 and elst media_time 500 cancel: a player shows the first
        // frame at 0, not 500 ms. Before the edit list was parsed the pts ran
        // 500 ms ahead of the picture, which is what misaligned every burned
        // lyric on a B-frame source.
        let moov = moov_video_with_elst(500);
        let (tracks, _) = parse_moov(&moov[8..]);
        let t = &tracks[0];
        assert_eq!(t.pts_shift, 500, "media_time must land in pts_shift");

        let pts: Vec<i64> = t
            .samples
            .iter()
            .map(|s| s.pts_us(t.timescale, t.pts_shift))
            .collect();
        assert_eq!(pts, vec![0, 1_000_000, 2_000_000, 3_000_000]);

        // Decode time is unaffected by the edit list: it still starts at 0 and
        // the reorder delay is a presentation-only concept.
        let dts: Vec<i64> = t.samples.iter().map(|s| s.dts_us(t.timescale)).collect();
        assert_eq!(dts, vec![0, 1_000_000, 2_000_000, 3_000_000]);
    }

    #[test]
    fn an_empty_edit_is_skipped_and_the_next_mapping_decides() {
        // media_time -1 is an empty edit — a delay that shows no media. The
        // shift must come from the first entry that actually maps media, else a
        // leading delay would be mistaken for the presentation origin and every
        // lyric would burn in at the wrong time.
        let mut body = 0u32.to_be_bytes().to_vec(); // version 0 + flags
        body.extend_from_slice(&2u32.to_be_bytes()); // entry_count
        body.extend_from_slice(&250u32.to_be_bytes()); // segment_duration
        body.extend_from_slice(&(-1i32).to_be_bytes()); // media_time: empty edit
        body.extend_from_slice(&0x0001_0000u32.to_be_bytes()); // rate 1.0
        body.extend_from_slice(&3_750u32.to_be_bytes()); // segment_duration
        body.extend_from_slice(&750i32.to_be_bytes()); // media_time: real
        body.extend_from_slice(&0x0001_0000u32.to_be_bytes()); // rate 1.0

        let moov = moov_video_inner(Some(body), false);
        let (tracks, _) = parse_moov(&moov[8..]);
        assert_eq!(
            tracks[0].pts_shift, 750,
            "the empty edit must not be the shift"
        );
    }

    #[test]
    fn last_sample_end_comes_from_the_fps_fallback() {
        let moov = moov_video();
        let (mut tracks, _) = parse_moov(&moov[8..]);
        tracks[0].fps = 25.0;
        let t = &tracks[0];
        // Sample index 3 starts at 3_000_000 µs. With no following sample
        // its end is recovered from the fps cadence (25 fps ⇒ 40_000 µs),
        // not left at zero.
        assert_eq!(t.sample_end_us(3), 3_000_000 + 40_000);
    }

    // ── carrying, naming and refusing codecs we cannot decode ──────────────

    #[test]
    fn names_the_codecs_a_user_actually_meets() {
        assert_eq!(describe_sample_entry("hvc1"), "HEVC/H.265 (hvc1)");
        assert_eq!(describe_sample_entry("hev1"), "HEVC/H.265 (hev1)");
        assert_eq!(describe_sample_entry("av01"), "AV1 (av01)");
        assert_eq!(describe_sample_entry("vp09"), "VP9 (vp09)");
        assert_eq!(describe_sample_entry("vvc1"), "VVC/H.266 (vvc1)");
        assert_eq!(describe_sample_entry("ac-3"), "Dolby audio (ac-3)");
        // Anything genuinely unfamiliar still yields its fourcc, never silence.
        assert_eq!(describe_sample_entry("zzzz"), "codec 'zzzz'");
    }

    #[test]
    fn describe_reads_as_a_sentence_in_an_error() {
        assert_eq!(
            Codec::H264 {
                annexb_header: Vec::new(),
                length_size: 4
            }
            .describe(),
            "H.264/AVC"
        );
        assert_eq!(
            Codec::Aac {
                audio_specific_config: Vec::new(),
                sample_rate: 48_000,
                channels: 2
            }
            .describe(),
            "AAC"
        );
        assert_eq!(Codec::Other("AV1 (av01)".into()).describe(), "AV1 (av01)");
    }

    /// Rewrite every occurrence of `from` in `buf` to `to`, reporting how
    /// many there were, so a test that patches a box type fails loudly if
    /// the fixture stops containing it.
    fn replace_all(buf: &[u8], from: &[u8], to: &[u8]) -> (Vec<u8>, usize) {
        assert_eq!(from.len(), to.len());
        let mut out = buf.to_vec();
        let mut hits = 0;
        for i in 0..=buf.len().saturating_sub(from.len()) {
            if &buf[i..i + from.len()] == from {
                out[i..i + to.len()].copy_from_slice(to);
                hits += 1;
            }
        }
        (out, hits)
    }

    /// The path a user's HEVC or AV1 file takes: the track is **carried**
    /// rather than dropped, its frame size survives, and it is identified by
    /// a name the refusal can quote. Dropping it instead would make the
    /// caller report "no video track", which is not why the file was refused.
    #[test]
    fn a_non_h264_video_track_is_carried_and_named() {
        let moov = moov_video();
        let (patched, hits) = replace_all(&moov, b"avc1", b"av01");
        assert_eq!(hits, 1, "the synthetic moov has exactly one avc1 box");

        let path = std::env::temp_dir().join(format!("beadline-nonavc-{}.mp4", std::process::id()));
        std::fs::write(&path, &patched).expect("write fixture");
        let mp4 = Mp4::open(path.to_str().expect("utf-8 path")).expect("open");
        let _ = std::fs::remove_file(&path);

        assert_eq!(
            mp4.video_track(),
            Some(0),
            "an av01 track must be carried, not dropped"
        );
        let codec = mp4.video_codec().expect("video codec");
        assert!(
            matches!(codec, Codec::Other(_)),
            "an av01 track cannot be H.264: {codec:?}"
        );
        assert_eq!(mp4.video_codec_name().as_deref(), Some("AV1 (av01)"));
        assert!(
            mp4.video_header().is_none(),
            "there is no decoder header for a codec we cannot decode"
        );
        // Width and height come from the VisualSampleEntry prefix that every
        // video codec shares, so a refusal is never preceded by a spurious
        // "video track reports no dimensions".
        assert_eq!(mp4.tracks[0].width, 640);
        assert_eq!(mp4.tracks[0].height, 360);
    }

    /// `configOBUs` taken verbatim from an ffmpeg-muxed AV1 file, so the
    /// record shape under test is the one players actually meet: a single
    /// sequence-header OBU (type 1) with its size field set.
    const FFMPEG_AV1_CONFIG_OBUS: &[u8] = &[
        0x0a, 0x0b, 0x00, 0x00, 0x00, 0x04, 0x3c, 0xfe, 0xcc, 0x02, 0xf8, 0x00, 0x40,
    ];

    #[test]
    fn an_av1_track_carries_its_sequence_header() {
        let moov = moov_av1();
        let (tracks, _) = parse_moov(&moov[8..]);
        let t = &tracks[0];
        match &t.codec {
            Codec::Av1 { sequence_header } => {
                assert_eq!(
                    sequence_header.as_slice(),
                    FFMPEG_AV1_CONFIG_OBUS,
                    "av1C's configOBUs must reach the decoder untouched"
                );
            }
            other => panic!("expected Codec::Av1, got {other:?}"),
        }
        assert_eq!(t.codec.describe(), "AV1 (av01)");
        // Geometry still comes from the shared VisualSampleEntry prefix.
        assert_eq!((t.width, t.height), (640, 360));
    }

    #[test]
    fn an_av1_track_without_a_parseable_av1c_is_carried_but_not_decodable() {
        // The fourcc says av01 but the child box is still avcC — the shape a
        // relabelled file takes. It must be carried and named AV1, with no
        // decoder header, exactly like any other codec we cannot decode.
        let moov = moov_video();
        let (patched, _) = replace_all(&moov, b"avc1", b"av01");
        let path =
            std::env::temp_dir().join(format!("beadline-av01-noav1c-{}.mp4", std::process::id()));
        std::fs::write(&path, &patched).expect("write fixture");
        let mp4 = Mp4::open(path.to_str().expect("utf-8 path")).expect("open");
        let _ = std::fs::remove_file(&path);

        let codec = mp4.video_codec().expect("video codec");
        assert!(
            matches!(codec, Codec::Other(_)),
            "an av01 track without av1C cannot be decoded: {codec:?}"
        );
        assert_eq!(mp4.video_codec_name().as_deref(), Some("AV1 (av01)"));
        assert!(mp4.video_header().is_none());
    }

    #[test]
    fn av1c_record_shapes_are_accepted_or_refused_predictably() {
        // The record ffmpeg writes: marker=1, version=1, then configOBUs.
        let mut good = vec![0x81u8, 0x00, 0x0c, 0x00];
        good.extend_from_slice(FFMPEG_AV1_CONFIG_OBUS);
        assert_eq!(parse_av1c(&good).unwrap(), FFMPEG_AV1_CONFIG_OBUS);

        // Too short to even hold the flag bytes.
        assert_eq!(parse_av1c(&[0x81, 0x00]), None);
        // Wrong marker or version: a record we would misread.
        assert_eq!(parse_av1c(&[0x01, 0x00, 0x00, 0x00, 0xff]), None);
        assert_eq!(parse_av1c(&[0x82, 0x00, 0x00, 0x00, 0xff]), None);
        // Structurally valid but carries nothing to prime a decoder with.
        assert_eq!(parse_av1c(&[0x81, 0x00, 0x0c, 0x00]), None);
    }
}
