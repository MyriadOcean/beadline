//! Pure-Rust video resolution probing.
//!
//! Reads only the container headers (`moov`/`trak`/`stsd` atoms for MP4) to
//! extract the first *video* stream's dimensions without spawning any external
//! process or decoding a single frame.
//!
//! Box semantics used throughout: a "range" is `[start, end)` of the box
//! **including** its 8-byte (or 16-byte extended) header, and a child box is
//! therefore searched starting at `parent_start + 8`. Getting this consistent
//! matters — an off-by-8 here silently returns `None` on perfectly good files,
//! and a mis-counted `VisualSampleEntry` offset reads zeros instead of the
//! width.

use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::ops::Range;
use std::path::Path;

/// Largest `moov` payload we are willing to buffer. A `moov` is atom
/// metadata — a few KB to a few MB; anything bigger means we mis-parsed.
const MAX_MOOV_BYTES: u64 = 128 * 1024 * 1024;

/// Probe a media file and return `(width, height)` of the first video stream.
///
/// Supports MP4 (ISOMP4) containers by parsing the `moov` → `trak` → `stsd`
/// hierarchy. Audio-only tracks are skipped, so a file that lists its audio
/// track first still resolves.
///
/// Returns `None` when the file cannot be opened, the container format is
/// unsupported (non-MP4), or no track yields video dimensions.
pub fn probe_video_resolution(source: &str) -> Option<(u32, u32)> {
    let path = Path::new(source);
    let mut file = File::open(path).ok()?;
    let file_len = file.metadata().ok()?.len();

    // Seek straight to `moov`. A top-level `mdat` can be gigabytes; it is
    // skipped with seeks and never read.
    let moov = read_top_level_payload(&mut file, file_len, b"moov")?;
    video_dims(&moov)
}

/// Seek through the top-level boxes until `wanted` is found, then read only
/// that box's payload.
fn read_top_level_payload(file: &mut File, file_len: u64, wanted: &[u8; 4]) -> Option<Vec<u8>> {
    let mut pos = 0u64;
    while pos + 8 <= file_len {
        file.seek(SeekFrom::Start(pos)).ok()?;

        let mut header = [0u8; 16];
        file.read_exact(&mut header[..8]).ok()?;
        let size32 = u32::from_be_bytes([header[0], header[1], header[2], header[3]]);

        let mut header_len = 8u64;
        let size = match size32 {
            // 0 == "box extends to end of file".
            0 => file_len.saturating_sub(pos),
            // 1 == 64-bit extended size follows the type field.
            1 => {
                file.read_exact(&mut header[8..16]).ok()?;
                header_len = 16;
                u64::from_be_bytes([
                    header[8], header[9], header[10], header[11], header[12], header[13],
                    header[14], header[15],
                ])
            }
            s => s as u64,
        };

        if size < header_len || pos.saturating_add(size) > file_len {
            return None;
        }

        if &header[4..8] == wanted {
            let payload_len = size - header_len;
            if payload_len > MAX_MOOV_BYTES {
                return None;
            }
            // The cursor already sits exactly at the payload start.
            let mut payload = vec![0u8; payload_len as usize];
            file.read_exact(&mut payload).ok()?;
            return Some(payload);
        }

        pos += size;
    }
    None
}

/// Find `typ` among the boxes in `buf[start..end]`, returning its range
/// **including** the box header.
fn find_box(buf: &[u8], range: Range<usize>, typ: &[u8; 4]) -> Option<Range<usize>> {
    let mut pos = range.start;
    let end = range.end.min(buf.len());
    while pos + 8 <= end {
        let size32 = read_u32_be(buf, pos)? as usize;
        let (size, header_len) = match size32 {
            0 => (end - pos, 8usize),
            1 => {
                if pos + 16 > buf.len() {
                    return None;
                }
                (read_u64_be(buf, pos + 8)? as usize, 16usize)
            }
            s => (s, 8usize),
        };
        if size < header_len || pos + size > end {
            return None;
        }
        if &buf[pos + 4..pos + 8] == typ {
            return Some(pos..pos + size);
        }
        pos += size;
    }
    None
}

/// Walk `moov`'s tracks and return the first one that exposes video
/// dimensions.
fn video_dims(moov: &[u8]) -> Option<(u32, u32)> {
    let full = 0..moov.len();
    // `moov`'s own header is already stripped, so its children start at 0.
    let mut search = full;
    while let Some(trak) = find_box(moov, search.clone(), b"trak") {
        let next = trak.end..moov.len();
        if let Some(dims) = track_dims(moov, trak) {
            return Some(dims);
        }
        search = next;
    }
    None
}

/// `trak` → `mdia` → `minf` → `stbl` → `stsd` → first video sample entry.
fn track_dims(buf: &[u8], trak: Range<usize>) -> Option<(u32, u32)> {
    let mdia = find_box(buf, trak.start + 8..trak.end, b"mdia")?;
    let minf = find_box(buf, mdia.start + 8..mdia.end, b"minf")?;
    let stbl = find_box(buf, minf.start + 8..minf.end, b"stbl")?;
    let stsd = find_box(buf, stbl.start + 8..stbl.end, b"stsd")?;

    // stsd payload = 4-byte version/flags + 4-byte entry count, then entries.
    let mut pos = stsd.start + 16;
    while pos + 8 <= stsd.end {
        let entry_size = read_u32_be(buf, pos)? as usize;
        if entry_size < 8 || pos + entry_size > stsd.end {
            break;
        }
        let entry_type = &buf[pos + 4..pos + 8];
        if is_video_entry_type(entry_type) && entry_size >= 36 {
            // VisualSampleEntry (ISO 14496-12 §8.1.2), counted from the box
            // header: 8 box + 8 SampleEntry + 2 pre_defined + 2 reserved +
            // 12 pre_defined = 32, then width (2) and height (2).
            let w = u16::from_be_bytes([buf[pos + 32], buf[pos + 33]]) as u32;
            let h = u16::from_be_bytes([buf[pos + 34], buf[pos + 35]]) as u32;
            if w > 0 && h > 0 {
                return Some((w, h));
            }
        }
        pos += entry_size;
    }
    None
}

/// The 4-byte sample-entry type of a *visual* sample entry.
///
/// `mp4a` is deliberately absent — it is the audio entry, and its bytes at
/// these offsets are the sample rate, not a resolution.
fn is_video_entry_type(t: &[u8]) -> bool {
    matches!(
        t,
        b"avc1"
            | b"avc3"
            | b"hev1"
            | b"hev2"
            | b"hvc1"
            | b"hvc2"
            | b"mp4v"
            | b"encv"
            | b"av01"
            | b"vp09"
            | b"vp08"
            | b"dvh1"
            | b"dvhe"
    )
}

fn read_u32_be(buf: &[u8], offset: usize) -> Option<u32> {
    buf.get(offset..offset + 4)
        .map(|b| u32::from_be_bytes([b[0], b[1], b[2], b[3]]))
}

fn read_u64_be(buf: &[u8], offset: usize) -> Option<u64> {
    buf.get(offset..offset + 8)
        .map(|b| u64::from_be_bytes([b[0], b[1], b[2], b[3], b[4], b[5], b[6], b[7]]))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Assemble a box: `[size][type][payload]`.
    fn boxed(typ: &[u8; 4], payload: &[u8]) -> Vec<u8> {
        let mut out = Vec::with_capacity(8 + payload.len());
        out.extend_from_slice(&((8 + payload.len()) as u32).to_be_bytes());
        out.extend_from_slice(typ);
        out.extend_from_slice(payload);
        out
    }

    /// A `VisualSampleEntry` whose width/height sit at +32/+34 from the box
    /// header — the exact layout the parser must honour.
    fn visual_entry(typ: &[u8; 4], w: u16, h: u16) -> Vec<u8> {
        let mut p = Vec::new();
        p.extend_from_slice(&[0u8; 6]); // reserved
        p.extend_from_slice(&1u16.to_be_bytes()); // data_reference_index
        p.extend_from_slice(&0u16.to_be_bytes()); // pre_defined
        p.extend_from_slice(&0u16.to_be_bytes()); // reserved
        p.extend_from_slice(&[0u8; 12]); // pre_defined[3]
        p.extend_from_slice(&w.to_be_bytes());
        p.extend_from_slice(&h.to_be_bytes());
        p.extend_from_slice(&[0u8; 4]); // tail so the entry clears 36 bytes
        let mut entry = Vec::new();
        entry.extend_from_slice(&((8 + p.len()) as u32).to_be_bytes());
        entry.extend_from_slice(typ);
        entry.extend_from_slice(&p);
        entry
    }

    fn audio_entry() -> Vec<u8> {
        // mp4a: 6 reserved + 2 dri + 8 reserved-ish + sample fields. Contains
        // a bogus 48000 at the width offset to prove it is never read.
        let mut p = vec![0u8; 6];
        p.extend_from_slice(&1u16.to_be_bytes());
        p.extend_from_slice(&[0u8; 20]);
        p.extend_from_slice(&48000u16.to_be_bytes());
        p.extend_from_slice(&0u16.to_be_bytes());
        let mut entry = Vec::new();
        entry.extend_from_slice(&((8 + p.len()) as u32).to_be_bytes());
        entry.extend_from_slice(b"mp4a");
        entry.extend_from_slice(&p);
        entry
    }

    fn stsd(entries: &[Vec<u8>]) -> Vec<u8> {
        let mut p = vec![0u8; 4]; // version/flags
        p.extend_from_slice(&(entries.len() as u32).to_be_bytes());
        for e in entries {
            p.extend_from_slice(e);
        }
        boxed(b"stsd", &p)
    }

    fn track(entries: &[Vec<u8>]) -> Vec<u8> {
        let stsd_box = stsd(entries);
        let stbl = boxed(b"stbl", &stsd_box);
        let minf = boxed(b"minf", &stbl);
        let mdia = boxed(b"mdia", &minf);
        boxed(b"trak", &mdia)
    }

    fn mp4(tracks: &[Vec<u8>]) -> Vec<u8> {
        let mut moov_payload = Vec::new();
        for t in tracks {
            moov_payload.extend_from_slice(t);
        }
        let mut out = Vec::new();
        out.extend_from_slice(&boxed(b"ftyp", b"isom\0\0\0\0isomiso2"));
        out.extend_from_slice(&boxed(b"moov", &moov_payload));
        // A fat `mdat` after `moov` must never be read.
        out.extend_from_slice(&boxed(b"mdat", &[0u8; 64]));
        out
    }

    fn write_tmp(bytes: &[u8], name: &str) -> std::path::PathBuf {
        let dir =
            std::env::temp_dir().join(format!("beadline_probe_{}_{}", std::process::id(), name));
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("fixture.mp4");
        std::fs::write(&path, bytes).unwrap();
        path
    }

    #[test]
    fn probe_returns_none_for_nonexistent_file() {
        assert!(probe_video_resolution("/nonexistent/file.mp4").is_none());
    }

    #[test]
    fn probe_returns_none_for_empty_file() {
        let path = write_tmp(b"", "empty");
        assert!(probe_video_resolution(path.to_str().unwrap()).is_none());
        let _ = std::fs::remove_dir_all(path.parent().unwrap());
    }

    #[test]
    fn probe_returns_none_for_garbage_file() {
        let path = write_tmp(b"this is not a video file at all", "garbage");
        assert!(probe_video_resolution(path.to_str().unwrap()).is_none());
        let _ = std::fs::remove_dir_all(path.parent().unwrap());
    }

    #[test]
    fn probe_reads_width_and_height_from_a_video_track() {
        let path = write_tmp(&mp4(&[track(&[visual_entry(b"avc1", 1920, 818)])]), "video");
        assert_eq!(
            probe_video_resolution(path.to_str().unwrap()),
            Some((1920, 818))
        );
        let _ = std::fs::remove_dir_all(path.parent().unwrap());
    }

    /// An audio track listed first must be skipped, not misread as 48000x0.
    #[test]
    fn probe_skips_audio_track_listed_first() {
        let path = write_tmp(
            &mp4(&[
                track(&[audio_entry()]),
                track(&[visual_entry(b"avc1", 1280, 720)]),
            ]),
            "audio_first",
        );
        assert_eq!(
            probe_video_resolution(path.to_str().unwrap()),
            Some((1280, 720))
        );
        let _ = std::fs::remove_dir_all(path.parent().unwrap());
    }

    #[test]
    fn probe_returns_none_for_audio_only_file() {
        let path = write_tmp(&mp4(&[track(&[audio_entry()])]), "audio_only");
        assert!(probe_video_resolution(path.to_str().unwrap()).is_none());
        let _ = std::fs::remove_dir_all(path.parent().unwrap());
    }
}
