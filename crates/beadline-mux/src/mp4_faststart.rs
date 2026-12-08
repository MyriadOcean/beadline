//! Move the `moov` box ahead of `mdat` ("faststart").
//!
//! [`crate::mp4_writer::Mp4Writer`] streams `ftyp` + `mdat` and appends `moov`
//! at the end, which is ideal for writing but awkward for a renderer that wants
//! to seek before downloading the tail. A cached rendition is served as-is over
//! HTTP Range, so it is rewritten once, after writing, into
//! `ftyp` + `moov` + `mdat`.
//!
//! Chunk offsets in `stco` (and `co64`, should one ever appear) are absolute
//! file offsets, so inserting `moov` before `mdat` shifts every entry by the
//! `moov` size. They are patched in place while the box is still in memory.

use std::fs::File;
use std::io::{BufWriter, Read, Seek, SeekFrom, Write};
use std::path::Path;

use anyhow::{bail, Context, Result};

#[derive(Debug, Clone, Copy)]
struct TopBox {
    kind: [u8; 4],
    start: u64,
    size: u64,
}

/// Rewrite `path` so `moov` precedes `mdat`.
///
/// A file that is already faststart is left untouched. The rewrite goes through
/// a sibling temp file and renames, so a crash never leaves a truncated media
/// file in place of a good one.
pub fn rewrite(path: &Path) -> Result<()> {
    let mut file = File::open(path).with_context(|| format!("open {}", path.display()))?;
    let len = file.metadata()?.len();
    let boxes = top_level_boxes(&mut file, len)?;

    let ftyp = find(&boxes, b"ftyp")?;
    let mdat = find(&boxes, b"mdat")?;
    let moov = find(&boxes, b"moov")?;

    if moov.start < mdat.start {
        // Already faststart.
        return Ok(());
    }

    let mut moov_bytes = read_range(&mut file, moov.start, moov.size)?;
    // New layout: ftyp, then moov, then mdat. The mdat payload moves later by
    // exactly the moov size (both have the same 8-byte header).
    let new_mdat_start = ftyp.size + moov.size;
    let delta = new_mdat_start as i64 - mdat.start as i64;
    patch_chunk_offsets(&mut moov_bytes, delta)?;

    let tmp = path.with_extension("faststart.tmp");
    {
        let mut out = BufWriter::new(
            File::create(&tmp).with_context(|| format!("create {}", tmp.display()))?,
        );
        copy_range(&mut file, &mut out, ftyp.start, ftyp.size)?;
        out.write_all(&moov_bytes).context("write moov")?;
        copy_range(&mut file, &mut out, mdat.start, mdat.size)?;
        out.flush().context("flush faststart file")?;
    }

    std::fs::rename(&tmp, path)
        .with_context(|| format!("publish {}", path.display()))?;
    Ok(())
}

fn find(boxes: &[TopBox], kind: &[u8; 4]) -> Result<TopBox> {
    boxes
        .iter()
        .copied()
        .find(|b| &b.kind == kind)
        .with_context(|| format!("mp4 has no {} box", String::from_utf8_lossy(kind)))
}

fn top_level_boxes(file: &mut File, len: u64) -> Result<Vec<TopBox>> {
    let mut boxes = Vec::new();
    let mut pos = 0u64;
    while pos + 8 <= len {
        file.seek(SeekFrom::Start(pos))?;
        let mut header = [0u8; 8];
        file.read_exact(&mut header)?;
        let size32 = u32::from_be_bytes(header[0..4].try_into().unwrap());
        let kind: [u8; 4] = header[4..8].try_into().unwrap();
        let (size, header_len) = match size32 {
            0 => (len - pos, 8u64),
            1 => {
                let mut ext = [0u8; 8];
                file.read_exact(&mut ext)?;
                (u64::from_be_bytes(ext), 16u64)
            }
            n => (u64::from(n), 8u64),
        };
        if size < header_len {
            bail!("invalid mp4 box {} at {pos}", String::from_utf8_lossy(&kind));
        }
        if pos + size > len {
            bail!(
                "mp4 box {} at {pos} overruns the file ({len} bytes)",
                String::from_utf8_lossy(&kind)
            );
        }
        boxes.push(TopBox {
            kind,
            start: pos,
            size,
        });
        pos += size;
    }
    Ok(boxes)
}

fn read_range(file: &mut File, start: u64, size: u64) -> Result<Vec<u8>> {
    file.seek(SeekFrom::Start(start))?;
    let mut bytes = vec![0u8; usize::try_from(size).context("box too large for memory")?];
    file.read_exact(&mut bytes)?;
    Ok(bytes)
}

fn copy_range(
    file: &mut File,
    out: &mut impl Write,
    start: u64,
    size: u64,
) -> Result<()> {
    file.seek(SeekFrom::Start(start))?;
    let copied = std::io::copy(&mut file.take(size), out).context("copy box")?;
    if copied != size {
        bail!("copied {copied} of {size} bytes");
    }
    Ok(())
}

/// Add `delta` to every chunk offset in every `stco`/`co64` box in `moov`.
///
/// The boxes are located by their type marker inside the moov payload. The
/// surrounding header is validated (box size must match the entry count) so a
/// random `stco` byte sequence inside e.g. `udta` text cannot be corrupted.
fn patch_chunk_offsets(moov: &mut [u8], delta: i64) -> Result<()> {
    let mut scanned = 0usize;
    while scanned + 4 <= moov.len() {
        let stco_at = find_type(&moov[scanned..], b"stco");
        let co64_at = find_type(&moov[scanned..], b"co64");
        let Some((found, is_co64)) = (match (stco_at, co64_at) {
            (Some(a), Some(b)) => Some(if a <= b { (a, false) } else { (b, true) }),
            (Some(a), None) => Some((a, false)),
            (None, Some(b)) => Some((b, true)),
            (None, None) => None,
        }) else {
            break;
        };
        let kind_at = scanned + found;
        let Some(box_start) = kind_at.checked_sub(4) else {
            scanned = kind_at + 4;
            continue;
        };
        if kind_at + 12 > moov.len() {
            break;
        }
        let box_size = u32::from_be_bytes(
            moov[box_start..box_start + 4].try_into().unwrap(),
        ) as usize;
        let count = u32::from_be_bytes(
            moov[kind_at + 8..kind_at + 12].try_into().unwrap(),
        ) as usize;
        let entry_size: usize = if is_co64 { 8 } else { 4 };
        let expected = 16usize
            .checked_add(entry_size.checked_mul(count).unwrap_or(usize::MAX))
            .unwrap_or(usize::MAX);
        if box_size != expected || box_start + box_size > moov.len() {
            // Not a real chunk-offset box (or a shape we do not understand).
            scanned = kind_at + 4;
            continue;
        }

        let entries_at = kind_at + 12;
        for i in 0..count {
            let at = entries_at + i * entry_size;
            if is_co64 {
                let value = u64::from_be_bytes(moov[at..at + 8].try_into().unwrap());
                let patched = i64::try_from(value)
                    .ok()
                    .and_then(|v| v.checked_add(delta))
                    .context("co64 offset overflow")?;
                let patched = u64::try_from(patched).context("negative co64 offset")?;
                moov[at..at + 8].copy_from_slice(&patched.to_be_bytes());
            } else {
                let value = u32::from_be_bytes(moov[at..at + 4].try_into().unwrap());
                let patched = i64::from(value)
                    .checked_add(delta)
                    .context("stco offset overflow")?;
                let patched = u32::try_from(patched)
                    .context("stco offset exceeds 4 GiB after faststart")?;
                moov[at..at + 4].copy_from_slice(&patched.to_be_bytes());
            }
        }
        scanned = box_start + box_size;
    }
    Ok(())
}

fn find_type(haystack: &[u8], needle: &[u8; 4]) -> Option<usize> {
    haystack
        .windows(needle.len())
        .position(|window| window == needle)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn box_of(kind: &[u8; 4], payload: &[u8]) -> Vec<u8> {
        let mut out = Vec::with_capacity(8 + payload.len());
        out.extend_from_slice(&((payload.len() + 8) as u32).to_be_bytes());
        out.extend_from_slice(kind);
        out.extend_from_slice(payload);
        out
    }

    fn stco(offsets: &[u32]) -> Vec<u8> {
        let mut payload = Vec::new();
        payload.extend_from_slice(&0u32.to_be_bytes()); // version + flags
        payload.extend_from_slice(&(offsets.len() as u32).to_be_bytes());
        for value in offsets {
            payload.extend_from_slice(&value.to_be_bytes());
        }
        box_of(b"stco", &payload)
    }

    fn sample_file(tag: &str, faststart: bool) -> (std::path::PathBuf, usize, usize) {
        let dir = std::env::temp_dir().join(format!(
            "beadline-faststart-{tag}-{}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        let path = dir.join("video.mp4");

        let ftyp = box_of(b"ftyp", b"isomisom");
        // The writer points at the mdat payload, which is 8 bytes past the box.
        let original_mdat_payload = ftyp.len() as u32 + 8;
        let moov = box_of(b"moov", &stco(&[original_mdat_payload]));
        let mdat = box_of(b"mdat", &[9u8; 64]);

        let mut bytes = Vec::new();
        bytes.extend_from_slice(&ftyp);
        if faststart {
            bytes.extend_from_slice(&moov);
            bytes.extend_from_slice(&mdat);
        } else {
            bytes.extend_from_slice(&mdat);
            bytes.extend_from_slice(&moov);
        }
        std::fs::write(&path, &bytes).unwrap();
        (path, ftyp.len(), moov.len())
    }

    fn stco_entry(path: &Path) -> u32 {
        let bytes = std::fs::read(path).unwrap();
        let at = find_type(&bytes, b"stco").unwrap();
        u32::from_be_bytes(bytes[at + 12..at + 16].try_into().unwrap())
    }

    #[test]
    fn moves_moov_before_mdat_and_patches_offsets() {
        let (path, ftyp_len, moov_len) = sample_file("move", false);
        rewrite(&path).unwrap();

        let bytes = std::fs::read(&path).unwrap();
        let moov_at = find_type(&bytes, b"moov").unwrap() - 4;
        let mdat_at = find_type(&bytes, b"mdat").unwrap() - 4;
        assert!(moov_at < mdat_at, "moov must precede mdat");
        assert_eq!(moov_at, ftyp_len);

        // Original payload offset was ftyp + 8; after inserting moov it is
        // ftyp + moov + 8.
        assert_eq!(stco_entry(&path), (ftyp_len + moov_len + 8) as u32);
    }

    #[test]
    fn already_faststart_is_untouched() {
        let (path, _, _) = sample_file("already", true);
        let before = std::fs::read(&path).unwrap();
        rewrite(&path).unwrap();
        assert_eq!(std::fs::read(&path).unwrap(), before);
    }

    #[test]
    fn random_stco_text_is_not_patched() {
        // A `stco` marker whose surrounding size does not match the entry count
        // is not a real box and must be left alone.
        let payload = b"....stco\x00\x00\x00\x00\xff\xff\xff\xff";
        let mut moov = payload.to_vec();
        let before = moov.clone();
        patch_chunk_offsets(&mut moov, 100).unwrap();
        assert_eq!(moov, before);
    }
}
