//! H.264 access-unit framing.
//!
//! Encoders disagree about how an access unit reaches us: Android's
//! `MediaCodec` may deliver **AVCC** (4-byte big-endian length prefixes) while
//! `openh264` and `ffmpeg -f h264` deliver **Annex B** (`00 00 01` start
//! codes). MPEG-TS only speaks Annex B, so framing is normalised here before
//! anything is muxed — that is a defect class the old muxers never handled.

/// How NAL units are framed inside a buffer.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Framing {
    /// Start-code prefixed (`00 00 01` / `00 00 00 01`).
    AnnexB,
    /// 4-byte big-endian length prefixed.
    Avcc,
}

/// Detect framing from the buffer's head.
pub fn detect(data: &[u8]) -> Framing {
    if data.len() >= 4
        && data[0] == 0
        && data[1] == 0
        && (data[2] == 1 || (data[2] == 0 && data[3] == 1))
    {
        Framing::AnnexB
    } else {
        Framing::Avcc
    }
}

fn start_code_len(data: &[u8], i: usize) -> Option<usize> {
    if i + 3 <= data.len() && data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1 {
        Some(3)
    } else if i + 4 <= data.len()
        && data[i] == 0
        && data[i + 1] == 0
        && data[i + 2] == 0
        && data[i + 3] == 1
    {
        Some(4)
    } else {
        None
    }
}

/// Split an Annex B buffer into NAL units (start codes stripped).
pub fn split_annexb(data: &[u8]) -> Vec<&[u8]> {
    let mut nals = Vec::new();

    // Skip leading zero padding / the first start code.
    let mut i = 0;
    while i < data.len() {
        if let Some(l) = start_code_len(data, i) {
            i += l;
            break;
        }
        i += 1;
    }
    if i >= data.len() {
        return nals;
    }

    let mut nal_start = i;
    loop {
        // Find the next start code at or after the current NAL.
        let mut j = nal_start;
        let mut next = None;
        while j < data.len() {
            if let Some(l) = start_code_len(data, j) {
                next = Some((j, l));
                break;
            }
            j += 1;
        }

        let end = next.map(|(k, _)| k).unwrap_or(data.len());
        if end > nal_start {
            nals.push(&data[nal_start..end]);
        }
        match next {
            Some((k, l)) => nal_start = k + l,
            None => break,
        }
    }
    nals
}

/// Split an AVCC buffer into NAL units (length prefixes stripped).
pub fn split_avcc(data: &[u8]) -> Result<Vec<&[u8]>, String> {
    let mut nals = Vec::new();
    let mut i = 0;
    while i < data.len() {
        if i + 4 > data.len() {
            return Err(format!("truncated length prefix at byte {i}"));
        }
        let len = u32::from_be_bytes([data[i], data[i + 1], data[i + 2], data[i + 3]]) as usize;
        i += 4;
        if len == 0 {
            return Err("zero-length NAL".to_string());
        }
        if i + len > data.len() {
            return Err(format!("NAL length {len} overruns buffer"));
        }
        nals.push(&data[i..i + len]);
        i += len;
    }
    Ok(nals)
}

/// NAL unit type (last 5 header bits of the first byte).
pub fn nal_type(nal: &[u8]) -> Option<u8> {
    nal.first().map(|b| b & 0x1F)
}

pub fn is_sps(nal: &[u8]) -> bool {
    nal_type(nal) == Some(7)
}
pub fn is_pps(nal: &[u8]) -> bool {
    nal_type(nal) == Some(8)
}
pub fn is_idr(nal: &[u8]) -> bool {
    nal_type(nal) == Some(5)
}
/// Access unit delimiter.
pub fn is_aud(nal: &[u8]) -> bool {
    nal_type(nal) == Some(9)
}

/// A plausible NAL header: forbidden_zero_bit clear and a type we recognise.
fn looks_like_nal(nal: &[u8]) -> bool {
    match nal.first() {
        Some(b) if b & 0x80 == 0 => matches!(b & 0x1F, 1..=12 | 14..=21),
        _ => false,
    }
}

/// Normalise an access unit to NAL units regardless of the encoder's framing.
///
/// Falls back to treating the whole buffer as one NAL when the framing is
/// ambiguous but the head looks like a valid NAL header — dropping a frame is
/// worse than muxing an odd one, and the decoder will tell us either way.
pub fn split(data: &[u8]) -> Vec<&[u8]> {
    if data.is_empty() {
        return Vec::new();
    }
    match detect(data) {
        Framing::AnnexB => split_annexb(data),
        Framing::Avcc => match split_avcc(data) {
            Ok(nals) => nals,
            Err(_) if looks_like_nal(data) => vec![data],
            Err(_) => Vec::new(),
        },
    }
}

/// Render one NAL unit as Annex B (`00 00 00 01` + bytes).
pub fn to_annexb(nal: &[u8], out: &mut Vec<u8>) {
    out.extend_from_slice(&[0, 0, 0, 1]);
    out.extend_from_slice(nal);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn detects_framing() {
        assert_eq!(detect(&[0, 0, 0, 1, 0x65]), Framing::AnnexB);
        assert_eq!(detect(&[0, 0, 1, 0x65]), Framing::AnnexB);
        assert_eq!(detect(&[0, 0, 0, 10, 0x65]), Framing::Avcc);
        assert_eq!(detect(&[0, 10, 0, 1, 0x65]), Framing::Avcc);
    }

    #[test]
    fn splits_annexb_stream() {
        let data = [
            0, 0, 0, 1, 0x67, 0x42, 0, 0, 0, 1, 0x68, 0xCE, 0, 0, 1, 0x65, 0x88,
        ];
        let nals = split(&data);
        assert_eq!(nals.len(), 3);
        assert_eq!(nals[0], &[0x67, 0x42]);
        assert_eq!(nals[1], &[0x68, 0xCE]);
        assert_eq!(nals[2], &[0x65, 0x88]);
    }

    #[test]
    fn splits_avcc_stream() {
        let mut data = Vec::new();
        for nal in [
            [0x67u8, 0x42].as_slice(),
            [0x68, 0xCE].as_slice(),
            [0x65, 0x88, 0x00].as_slice(),
        ] {
            data.extend_from_slice(&(nal.len() as u32).to_be_bytes());
            data.extend_from_slice(nal);
        }
        let nals = split(&data);
        assert_eq!(nals.len(), 3);
        assert_eq!(nals[2], &[0x65, 0x88, 0x00]);
    }

    #[test]
    fn avcc_single_nal_covering_whole_buffer() {
        let mut data = (3u32).to_be_bytes().to_vec();
        data.extend_from_slice(&[0x65, 1, 2]);
        let nals = split(&data);
        assert_eq!(nals.len(), 1);
        assert_eq!(nals[0], &[0x65, 1, 2]);
    }

    #[test]
    fn garbage_is_not_silently_misframed() {
        // Not Annex B, and AVCC lengths overrun -> falls back only if the head
        // looks like a NAL header.
        let nals = split(&[0x05, 1, 2, 3, 4, 5, 6]);
        assert_eq!(nals.len(), 1);
        assert!(looks_like_nal(nals[0]));
    }

    #[test]
    fn nal_types() {
        assert!(is_sps(&[0x67]));
        assert!(is_pps(&[0x68]));
        assert!(is_idr(&[0x65]));
        assert!(is_aud(&[0x09]));
        assert_eq!(nal_type(&[0x01]), Some(1));
    }

    #[test]
    fn annexb_writer_emits_four_byte_start_code() {
        let mut out = Vec::new();
        to_annexb(&[0x65, 0x88], &mut out);
        assert_eq!(out, [0, 0, 0, 1, 0x65, 0x88]);
    }
}
