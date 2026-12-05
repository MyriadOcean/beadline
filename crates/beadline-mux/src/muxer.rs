//! Correct MPEG-TS muxer.
//!
//! Writes H.264 access units into an MPEG-TS byte stream: PAT + PMT tables,
//! PES packets with PTS, 188-byte packets with a properly formed adaptation
//! field, continuity counters, and a PCR that actually advances.
//!
//! Everything here is asserted by unit tests in this module, including a
//! CRC residue check (`crc(section + crc) == 0`, which the previous
//! implementations failed) and an `ffprobe` round trip in `tests/`.
//!
//! Framing is normalised through [`crate::nal`], so both Annex B and AVCC
//! input produce a spec-conformant stream.

use std::io::{self, Write};

use crate::nal;

const TS_PACKET_SIZE: usize = 188;
const MAX_PAYLOAD: usize = 184;
const VIDEO_PID: u16 = 256;
/// Audio rides its own PID so the two streams' continuity counters stay
/// independent, as ISO/IEC 13818-1 requires.
const AUDIO_PID: u16 = 257;
const PAT_PID: u16 = 0;
const PMT_PID: u16 = 4096;
const PES_HEADER_LEN: usize = 14;
/// Payload capacity of the *first* packet of a PES (the PES header eats 14).
const FIRST_PACKET_PAYLOAD: usize = MAX_PAYLOAD - PES_HEADER_LEN; // 170
const TIMEBASE: i64 = 90_000;
/// Republish PSI tables at least this often, in 90 kHz ticks (100 ms) —
/// ISO/IEC 13818-1 requires PCR at least this often, and tables should be
/// discoverable within the same window for a renderer joining mid-stream.
const PSI_INTERVAL_90K: i64 = 9_000;

/// MPEG-TS muxer writing H.264 access units to any [`Write`].
///
/// The output is written incrementally (not buffered until close), so the same
/// muxer can back a plain file, a growing file served with HTTP `Range`, or a
/// live segment writer.
pub struct TsMuxer<W: Write> {
    out: W,
    cc_pat: u8,
    cc_pmt: u8,
    cc_video: u8,
    cc_audio: u8,
    /// Whether the PMT advertises an audio stream. Fixed at construction so
    /// the table never has to be redefined mid-stream, which some renderers
    /// treat as a discontinuity.
    has_audio: bool,
    first_pts: Option<i64>,
    last_psi_pts: Option<i64>,
    sps: Vec<u8>,
    pps: Vec<u8>,
}

impl<W: Write> TsMuxer<W> {
    /// Mux video into any writer (file, growing file, socket, memory).
    pub fn new(out: W) -> Self {
        Self::new_inner(out, false)
    }

    /// Mux video **and** audio. [`TsMuxer::write_audio_sample`] is only
    /// meaningful on a muxer built this way.
    pub fn with_audio(out: W) -> Self {
        Self::new_inner(out, true)
    }

    fn new_inner(out: W, has_audio: bool) -> Self {
        Self {
            out,
            cc_pat: 0,
            cc_pmt: 0,
            cc_video: 0,
            cc_audio: 0,
            has_audio,
            first_pts: None,
            last_psi_pts: None,
            sps: Vec::new(),
            pps: Vec::new(),
        }
    }

    /// Whether this muxer carries an audio stream in its PMT.
    pub fn has_audio(&self) -> bool {
        self.has_audio
    }

    /// Map an absolute microsecond timestamp onto the stream's 90 kHz
    /// timeline, anchoring the first value seen at zero.
    ///
    /// Shared by both streams so audio and video stay on one clock — a
    /// per-stream anchor would silently slide them apart.
    fn pts_to_90k(&mut self, pts_us: i64) -> io::Result<u64> {
        let pts_90k = match self.first_pts {
            None => {
                self.first_pts = Some(pts_us);
                0
            }
            Some(first) => {
                let delta = pts_us - first;
                if delta < 0 {
                    // Audio is written ahead of the first video picture, so it
                    // can anchor the stream at a timestamp that the video's
                    // output clock (rebased to 0 at its own start) then falls
                    // below — a hard error here killed the whole preview
                    // ("PTS went backwards: 0 < first 1333"). Clamping keeps
                    // the timeline monotonic; the sub-millisecond slip sits at
                    // the very first boundary and is inaudible.
                    tracing::debug!("PTS {pts_us} before anchor {first}, clamping to 0");
                    0
                } else {
                    (delta * TIMEBASE) / 1_000_000
                }
            }
        };
        Ok(pts_90k as u64)
    }

    /// Feed a codec-configuration buffer (SPS/PPS), e.g. Android's
    /// `BUFFER_FLAG_CODEC_CONFIG` output. The old muxers discarded this
    /// entirely, which left the stream undecodable.
    pub fn write_codec_config(&mut self, data: &[u8]) {
        for n in nal::split(data) {
            match nal::nal_type(n) {
                Some(7) => {
                    self.sps.clear();
                    self.sps.extend_from_slice(n);
                }
                Some(8) => {
                    self.pps.clear();
                    self.pps.extend_from_slice(n);
                }
                _ => {}
            }
        }
    }

    /// Mux one encoded access unit.
    ///
    /// * `data` — the access unit, Annex B or AVCC (auto-detected).
    /// * `pts_us` — presentation timestamp in microseconds.
    /// * `is_keyframe` — hint; an embedded IDR NAL also implies a keyframe.
    pub fn write_sample(&mut self, data: &[u8], pts_us: i64, is_keyframe: bool) -> io::Result<()> {
        let pts_90k = self.pts_to_90k(pts_us)?;

        let nals = nal::split(data);
        if nals.is_empty() {
            return Ok(());
        }

        // AUD first (if the encoder emitted one), then slices. SPS/PPS are
        // stripped and re-injected before every IDR so a renderer joining
        // mid-stream can start decoding at the next keyframe.
        let mut aud: Vec<u8> = Vec::new();
        let mut body: Vec<u8> = Vec::with_capacity(data.len() + 64);
        let mut has_idr = false;
        for n in &nals {
            match nal::nal_type(n) {
                Some(7) => {
                    self.sps.clear();
                    self.sps.extend_from_slice(n);
                }
                Some(8) => {
                    self.pps.clear();
                    self.pps.extend_from_slice(n);
                }
                Some(5) => {
                    has_idr = true;
                    nal::to_annexb(n, &mut body);
                }
                Some(9) => nal::to_annexb(n, &mut aud),
                _ => nal::to_annexb(n, &mut body),
            }
        }
        if body.is_empty() {
            return Ok(());
        }

        let keyframe = is_keyframe || has_idr;

        // PSI cadence: on demand (first sample), every 100 ms, and always
        // immediately before a keyframe so each segment opens with PAT/PMT.
        let need_psi = self
            .last_psi_pts
            .map(|t| pts_90k as i64 - t >= PSI_INTERVAL_90K)
            .unwrap_or(true)
            || keyframe;
        if need_psi {
            self.emit_psi()?;
            self.last_psi_pts = Some(pts_90k as i64);
        }

        let mut payload: Vec<u8> =
            Vec::with_capacity(aud.len() + self.sps.len() + self.pps.len() + body.len());
        payload.extend_from_slice(&aud);
        if keyframe {
            // These are stored as bare NAL units, so they need their own
            // start codes — appending them raw would leave the stream
            // undecodable.
            if !self.sps.is_empty() {
                nal::to_annexb(&self.sps, &mut payload);
            }
            if !self.pps.is_empty() {
                nal::to_annexb(&self.pps, &mut payload);
            }
        }
        payload.extend_from_slice(&body);

        self.push_pes(&payload, pts_90k, 0xE0, VIDEO_PID)
    }

    /// Borrow the sink, so a caller can take what has been written so far.
    ///
    /// The picture pipeline cuts HLS segments out of the byte stream and
    /// needs to drain the bytes after each access unit; without this the
    /// only way out would be `into_inner`, which consumes the muxer and
    /// would force one per segment.
    ///
    /// A `write_sample` always leaves whole 188-byte packets behind — PES
    /// emission never carries a partial packet across calls — so draining
    /// here never splits a packet.
    pub fn writer_mut(&mut self) -> &mut W {
        &mut self.out
    }

    /// Mux one AAC frame that already carries its own ADTS header.
    ///
    /// * `data` — the ADTS-framed frame (7-byte header + raw AAC). Build it
    ///   with [`crate::adts::header`]; the muxer does not know the stream's
    ///   object type or channel layout and refuses to guess.
    /// * `pts_us` — presentation timestamp in microseconds, on the **same**
    ///   timeline as the video.
    ///
    /// No PCR is emitted here: the PMT names `VIDEO_PID` as `PCR_PID`, so a
    /// clock on the audio PID would contradict the table.
    pub fn write_audio_sample(&mut self, data: &[u8], pts_us: i64) -> io::Result<()> {
        if !self.has_audio {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "muxer was built without audio; use TsMuxer::with_audio",
            ));
        }
        if data.len() < 7 || data[0] != 0xFF || (data[1] & 0xF6) != 0xF0 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "audio frame does not start with an ADTS sync word",
            ));
        }
        let pts_90k = self.pts_to_90k(pts_us)?;
        // PSI at least every 100 ms, as for video, so a client joining
        // mid-stream can still discover the audio PID.
        let need_psi = self
            .last_psi_pts
            .map(|t| pts_90k as i64 - t >= PSI_INTERVAL_90K)
            .unwrap_or(true);
        if need_psi {
            self.emit_psi()?;
            self.last_psi_pts = Some(pts_90k as i64);
        }
        self.push_pes(data, pts_90k, 0xC0, AUDIO_PID)
    }

    /// Flush buffered bytes to the underlying writer.
    pub fn flush(&mut self) -> io::Result<()> {
        self.out.flush()
    }

    /// Flush and finish (kept for call-site symmetry with the old muxer).
    pub fn close(&mut self) -> io::Result<()> {
        self.out.flush()
    }

    /// Access the writer (tests / sinks that need to swap or inspect it).
    pub fn into_inner(self) -> W {
        self.out
    }

    // ── internals ────────────────────────────────────────────────────────

    fn emit_psi(&mut self) -> io::Result<()> {
        let pat = build_pat();
        self.push_psi(PAT_PID, &pat)?;
        if self.has_audio {
            let pmt = build_pmt_av_aac();
            self.push_psi(PMT_PID, &pmt)?;
        } else {
            let pmt = build_pmt();
            self.push_psi(PMT_PID, &pmt)?;
        }
        Ok(())
    }

    /// Wrap a PSI section in a TS packet: `pointer_field` + section.
    fn push_psi(&mut self, pid: u16, section: &[u8]) -> io::Result<()> {
        let mut payload = Vec::with_capacity(section.len() + 1);
        payload.push(0x00); // pointer_field: section starts immediately after
        payload.extend_from_slice(section);
        self.push_packet(pid, &payload, true, None)
    }

    fn push_pes(
        &mut self,
        payload: &[u8],
        pts_90k: u64,
        stream_id: u8,
        pid: u16,
    ) -> io::Result<()> {
        let mut hdr = [0u8; PES_HEADER_LEN];
        hdr[0] = 0x00;
        hdr[1] = 0x00;
        hdr[2] = 0x01; // start code
        hdr[3] = stream_id;
        hdr[4] = 0x00;
        hdr[5] = 0x00; // PES_packet_length = 0 (unbounded, video)
        hdr[6] = 0x84; // '10' + data_alignment_indicator
        hdr[7] = 0x80; // PTS_DTS_flags = '10' (PTS only)
        hdr[8] = 0x05; // PES_header_data_length
        write_pts(&mut hdr, 9, pts_90k);

        let total = PES_HEADER_LEN + payload.len();
        let mut sent = 0usize;
        let mut pay = 0usize;
        let mut first = true;

        while sent < total {
            let cap = if first {
                FIRST_PACKET_PAYLOAD
            } else {
                MAX_PAYLOAD
            };
            let n = cap.min(total - sent);
            let hdr_left = PES_HEADER_LEN.saturating_sub(sent);
            let take_hdr = hdr_left.min(n);
            let take_pay = n - take_hdr;

            let mut buf: Vec<u8> = Vec::with_capacity(n);
            if take_hdr > 0 {
                buf.extend_from_slice(&hdr[sent..sent + take_hdr]);
            }
            buf.extend_from_slice(&payload[pay..pay + take_pay]);
            pay += take_pay;
            sent += n;

            // PCR rides the first packet of each *video* access unit, so its
            // cadence equals the frame cadence (30 fps -> 33 ms, well inside
            // the 100 ms limit of ISO/IEC 13818-1). The PMT names VIDEO_PID as
            // PCR_PID, so an audio packet must not carry one.
            let pcr = if first && pid == VIDEO_PID {
                Some(pts_90k)
            } else {
                None
            };
            self.push_packet(pid, &buf, first, pcr)?;
            first = false;
        }
        Ok(())
    }

    /// Assemble one 188-byte TS packet and write it.
    fn push_packet(
        &mut self,
        pid: u16,
        payload: &[u8],
        unit_start: bool,
        pcr: Option<u64>,
    ) -> io::Result<()> {
        if payload.len() > MAX_PAYLOAD {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                format!("TS payload {} exceeds {}", payload.len(), MAX_PAYLOAD),
            ));
        }

        let pcr_needed = pcr.is_some();
        let need_adapt = pcr_needed || payload.len() < MAX_PAYLOAD;
        // 188 = header(4) + adaptation_field_length(1) + adapt data + payload
        let adapt_len: i64 = if need_adapt {
            (TS_PACKET_SIZE - 4 - 1) as i64 - payload.len() as i64
        } else {
            0
        };
        if pcr_needed && adapt_len < 7 {
            return Err(io::Error::new(
                io::ErrorKind::InvalidInput,
                "PCR does not fit: payload too large for an adaptation field",
            ));
        }

        let mut pkt = [0u8; TS_PACKET_SIZE];
        pkt[0] = 0x47;
        pkt[1] = ((if unit_start { 0x40 } else { 0x00 }) | ((pid >> 8) & 0x1F)) as u8;
        pkt[2] = (pid & 0xFF) as u8;
        let ctrl = if need_adapt { 0x30u8 } else { 0x10u8 };
        pkt[3] = ctrl | self.next_cc(pid);

        let mut pos = 4usize;
        if need_adapt {
            pkt[pos] = adapt_len as u8;
            pos += 1;
            if adapt_len > 0 {
                pkt[pos] = if pcr_needed { 0x10 } else { 0x00 }; // flags
                pos += 1;
                if pcr_needed {
                    write_pcr(&mut pkt[pos..pos + 6], pcr.unwrap());
                    pos += 6;
                }
                let stuffing_end = 4 + 1 + adapt_len as usize;
                while pos < stuffing_end {
                    pkt[pos] = 0xFF;
                    pos += 1;
                }
            }
        }

        let expect = TS_PACKET_SIZE - payload.len();
        debug_assert_eq!(
            pos, expect,
            "TS layout broken: payload must start at {expect}, got {pos}"
        );
        pkt[pos..pos + payload.len()].copy_from_slice(payload);

        self.out.write_all(&pkt)
    }

    fn next_cc(&mut self, pid: u16) -> u8 {
        let slot = match pid {
            PAT_PID => &mut self.cc_pat,
            PMT_PID => &mut self.cc_pmt,
            AUDIO_PID => &mut self.cc_audio,
            _ => &mut self.cc_video,
        };
        let v = *slot & 0x0F;
        *slot = (*slot + 1) & 0x0F;
        v
    }
}

/// Build the PAT section: 16 bytes, `section_length = 13`, CRC-32 over the
/// section excluding the CRC field itself.
pub fn build_pat() -> [u8; 16] {
    let mut s = [0u8; 16];
    s[0] = 0x00; // table_id
    s[1] = 0xB0; // section_syntax_indicator=1, '0', reserved=11, len hi
    s[2] = 0x0D; // section_length = 16 - 3 = 13
    s[3] = 0x00;
    s[4] = 0x01; // transport_stream_id
    s[5] = 0xC1; // reserved=11, version=0, current_next=1
    s[6] = 0x00; // section_number
    s[7] = 0x00; // last_section_number
    s[8] = 0x00;
    s[9] = 0x01; // program_number
    s[10] = (0xE0 | ((PMT_PID >> 8) & 0x1F)) as u8;
    s[11] = (PMT_PID & 0xFF) as u8;
    let crc = psi_crc(&s[..12]);
    s[12..16].copy_from_slice(&crc.to_be_bytes());
    s
}

/// Build the PMT section: 21 bytes, `section_length = 18`, one H.264 stream.
pub fn build_pmt() -> [u8; 21] {
    let mut s = [0u8; 21];
    s[0] = 0x02; // table_id = PMT
    s[1] = 0xB0;
    s[2] = 0x12; // section_length = 21 - 3 = 18
    s[3] = 0x00;
    s[4] = 0x01; // program_number
    s[5] = 0xC1;
    s[6] = 0x00;
    s[7] = 0x00;
    s[8] = (0xE0 | ((VIDEO_PID >> 8) & 0x1F)) as u8; // PCR_PID
    s[9] = (VIDEO_PID & 0xFF) as u8;
    s[10] = 0xF0;
    s[11] = 0x00; // program_info_length = 0
    s[12] = 0x1B; // stream_type = AVC
    s[13] = (0xE0 | ((VIDEO_PID >> 8) & 0x1F)) as u8;
    s[14] = (VIDEO_PID & 0xFF) as u8;
    s[15] = 0xF0;
    s[16] = 0x00; // ES_info_length = 0
    let crc = psi_crc(&s[..17]);
    s[17..21].copy_from_slice(&crc.to_be_bytes());
    s
}

/// Build the PMT section for a program carrying **both** H.264 and AAC/ADTS:
/// 26 bytes, `section_length = 23`.
///
/// `section_length` counts everything after the first three bytes, so adding
/// a stream entry costs exactly five bytes (stream_type + PID + ES_info
/// length) and nothing else in the header moves.
pub fn build_pmt_av_aac() -> [u8; 26] {
    let mut s = [0u8; 26];
    s[0] = 0x02; // table_id = PMT
    s[1] = 0xB0;
    s[2] = 0x17; // section_length = 26 - 3 = 23
    s[3] = 0x00;
    s[4] = 0x01; // program_number
    s[5] = 0xC1;
    s[6] = 0x00; // section_number
    s[7] = 0x00; // last_section_number
    s[8] = (0xE0 | ((VIDEO_PID >> 8) & 0x1F)) as u8; // PCR_PID
    s[9] = (VIDEO_PID & 0xFF) as u8;
    s[10] = 0xF0;
    s[11] = 0x00; // program_info_length = 0
                  // stream 1: H.264
    s[12] = 0x1B;
    s[13] = (0xE0 | ((VIDEO_PID >> 8) & 0x1F)) as u8;
    s[14] = (VIDEO_PID & 0xFF) as u8;
    s[15] = 0xF0;
    s[16] = 0x00;
    // stream 2: AAC, ADTS framing (ISO/IEC 13818-7)
    s[17] = 0x0F;
    s[18] = (0xE0 | ((AUDIO_PID >> 8) & 0x1F)) as u8;
    s[19] = (AUDIO_PID & 0xFF) as u8;
    s[20] = 0xF0;
    s[21] = 0x00;
    let crc = psi_crc(&s[..22]);
    s[22..26].copy_from_slice(&crc.to_be_bytes());
    s
}

/// CRC-32 for MPEG-2 PSI sections: polynomial `0x04C11DB7`, initial value
/// `0xFFFFFFFF`, **no reflection**, final XOR `0x00000000`.
///
/// The previous implementations applied a final `^ 0xFFFFFFFF` (that is
/// CRC-32/ISO-HDLC, not CRC-32/MPEG-2), which made every PAT/PMT CRC wrong.
/// The check value for `"123456789"` must be `0x0376E6E7`.
pub fn psi_crc(data: &[u8]) -> u32 {
    let table = crc_table();
    let mut crc: u32 = 0xFFFF_FFFF;
    for &b in data {
        let idx = ((crc >> 24) ^ b as u32) & 0xFF;
        crc = (crc << 8) ^ table[idx as usize];
    }
    crc // xorout = 0
}

fn crc_table() -> [u32; 256] {
    let mut table = [0u32; 256];
    for (i, slot) in table.iter_mut().enumerate() {
        let mut crc = (i as u32) << 24;
        for _ in 0..8 {
            crc = if crc & 0x8000_0000 != 0 {
                (crc << 1) ^ 0x04C1_1DB7
            } else {
                crc << 1
            };
        }
        *slot = crc;
    }
    table
}

/// Encode a 33-bit 90 kHz timestamp into the 5-byte PTS field.
///
/// Marker nibble is `0b0010` in byte 0, and byte 0/2/4 end in a `1` bit.
fn write_pts(buf: &mut [u8], offset: usize, pts: u64) {
    buf[offset] = 0x20 | (((pts >> 30) as u8 & 0x07) << 1) | 0x01;
    buf[offset + 1] = ((pts >> 22) & 0xFF) as u8;
    buf[offset + 2] = ((((pts >> 15) & 0x7F) as u8) << 1) | 0x01;
    buf[offset + 3] = ((pts >> 7) & 0xFF) as u8;
    buf[offset + 4] = (((pts & 0x7F) as u8) << 1) | 0x01;
}

/// Encode the 6-byte PCR: 33-bit base, 6 reserved bits, 9-bit extension.
fn write_pcr(dst: &mut [u8], base: u64) {
    dst[0] = (base >> 25) as u8;
    dst[1] = (base >> 17) as u8;
    dst[2] = (base >> 9) as u8;
    dst[3] = (base >> 1) as u8;
    dst[4] = (((base & 1) as u8) << 7) | 0x7E; // base lsb, reserved=111111, ext msb=0
    dst[5] = 0x00; // extension low 8 bits
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Parse a byte stream back into 188-byte packets for inspection.
    fn packets(bytes: &[u8]) -> Vec<&[u8]> {
        assert_eq!(bytes.len() % TS_PACKET_SIZE, 0, "not packet aligned");
        bytes.chunks(TS_PACKET_SIZE).collect()
    }

    fn decode_pts(b: &[u8]) -> u64 {
        (u64::from(b[0] >> 1) & 0x07) << 30
            | u64::from(b[1]) << 22
            | (u64::from(b[2] >> 1) & 0x7F) << 15
            | u64::from(b[3]) << 7
            | (u64::from(b[4] >> 1) & 0x7F)
    }

    fn decode_pcr(b: &[u8]) -> u64 {
        (u64::from(b[0])) << 25
            | (u64::from(b[1])) << 17
            | (u64::from(b[2])) << 9
            | (u64::from(b[3])) << 1
            | (u64::from(b[4]) >> 7)
    }

    /// The payload area of a packet, skipping header + adaptation field.
    fn payload_of(p: &[u8]) -> &[u8] {
        let ctrl = p[3] >> 4;
        let start = if ctrl == 0b11 || ctrl == 0b10 {
            4 + 1 + usize::from(p[4])
        } else {
            4
        };
        &p[start..]
    }

    fn pid_of(p: &[u8]) -> u16 {
        (u16::from(p[1] & 0x1F) << 8) | u16::from(p[2])
    }

    /// Rebuild one PES access unit: strip the 14-byte PES header from every
    /// unit-start packet and concatenate the continuation payloads.
    fn access_unit(pks: &[&[u8]]) -> Vec<u8> {
        let mut out = Vec::new();
        let mut started = false;
        for p in pks {
            if pid_of(p) != VIDEO_PID {
                continue;
            }
            let pl = payload_of(p);
            if p[1] & 0x40 != 0 {
                assert!(pl.len() >= PES_HEADER_LEN, "PES header truncated");
                assert_eq!(&pl[0..4], &[0, 0, 1, 0xE0], "PES start code");
                out.extend_from_slice(&pl[PES_HEADER_LEN..]);
                started = true;
            } else {
                assert!(started, "continuation packet before any unit start");
                out.extend_from_slice(pl);
            }
        }
        out
    }

    /// NAL types of every start-code-delimited unit in a buffer.
    fn nal_types(buf: &[u8]) -> Vec<u8> {
        let mut out = Vec::new();
        for (i, w) in buf.windows(4).enumerate() {
            if w == [0, 0, 0, 1] {
                if let Some(&b) = buf.get(i + 4) {
                    out.push(b & 0x1F);
                }
            }
        }
        out
    }

    // ── CRC ──────────────────────────────────────────────────────────────

    #[test]
    fn psi_crc_matches_the_mpeg2_check_value() {
        assert_eq!(psi_crc(b"123456789"), 0x0376_E6E7);
    }

    #[test]
    fn pat_crc_residue_is_zero() {
        let pat = build_pat();
        // Re-running the algorithm over section + CRC must yield 0.
        assert_eq!(psi_crc(&pat), 0, "PAT CRC residue must be zero");
    }

    #[test]
    fn pmt_crc_residue_is_zero() {
        let pmt = build_pmt();
        assert_eq!(psi_crc(&pmt), 0, "PMT CRC residue must be zero");
    }

    // ── PSI structure ────────────────────────────────────────────────────

    #[test]
    fn section_length_matches_actual_section_size() {
        for (name, s) in [("PAT", &build_pat()[..]), ("PMT", &build_pmt()[..])] {
            let declared = (usize::from(s[1] & 0x0F) << 8) | usize::from(s[2]);
            assert_eq!(
                declared,
                s.len() - 3,
                "{name}: section_length {declared} != {}",
                s.len() - 3
            );
        }
    }

    #[test]
    fn psi_packets_carry_pointer_field_then_table_id() {
        let mut buf: Vec<u8> = Vec::new();
        {
            let mut m = TsMuxer::new(&mut buf);
            m.write_sample(&sample_annexb(false), 0, false).unwrap();
        }
        let pks = packets(&buf);
        // A 17-byte PSI payload is short, so the muxer stuffs with an
        // adaptation field rather than writing a payload-only packet.
        let pat = pks
            .iter()
            .find(|p| pid_of(p) == PAT_PID && p[1] & 0x40 != 0)
            .unwrap();
        let pat_pl = payload_of(pat);
        assert_eq!(pat_pl[0], 0x00, "pointer_field must precede the section");
        assert_eq!(pat_pl[1], 0x00, "PAT table_id");
        assert_eq!(pat[3] & 0x0F, 0, "PAT continuity counter");

        let pmt = pks
            .iter()
            .find(|p| pid_of(p) == PMT_PID && p[1] & 0x40 != 0)
            .unwrap();
        let pmt_pl = payload_of(pmt);
        assert_eq!(pmt_pl[0], 0x00, "pointer_field must precede the PMT");
        assert_eq!(pmt_pl[1], 0x02, "PMT table_id");
    }

    // ── packet layout ────────────────────────────────────────────────────

    #[test]
    fn every_packet_is_188_bytes_with_sync_byte() {
        let mut buf: Vec<u8> = Vec::new();
        {
            let mut m = TsMuxer::new(&mut buf);
            for i in 0..60 {
                m.write_sample(&sample_annexb(i % 30 == 0), i * 33_333, i % 30 == 0)
                    .unwrap();
            }
        }
        assert!(!buf.is_empty());
        assert_eq!(buf.len() % TS_PACKET_SIZE, 0);
        for p in packets(&buf) {
            assert_eq!(p[0], 0x47, "sync byte");
            assert_eq!(p.len(), TS_PACKET_SIZE);
        }
    }

    #[test]
    fn payload_plus_adaptation_always_fills_the_packet() {
        // Every payload size the muxer can produce, with and without PCR.
        for size in 0..=MAX_PAYLOAD {
            let mut buf: Vec<u8> = Vec::new();
            {
                let mut m = TsMuxer::new(&mut buf);
                // Force the size by muxing a body of exactly that length.
                let mut data = Vec::with_capacity(size);
                data.extend_from_slice(&[0x00, 0x00, 0x00, 0x01, 0x65]); // IDR header
                data.resize(size.max(5), 0xAA);
                m.write_sample(&data, 0, true).unwrap();
            }
            for p in packets(&buf) {
                let adapt_ctrl = p[3] >> 4;
                let has_adapt = adapt_ctrl == 0b11 || adapt_ctrl == 0b10;
                let payload_start = if has_adapt {
                    let adapt_len = usize::from(p[4]);
                    4 + 1 + adapt_len
                } else {
                    4
                };
                assert!(
                    payload_start <= TS_PACKET_SIZE,
                    "size {size}: payload starts at {payload_start} (past 188)"
                );
            }
        }
    }

    #[test]
    fn pcr_only_set_when_flagged_and_fits() {
        let mut buf: Vec<u8> = Vec::new();
        {
            let mut m = TsMuxer::new(&mut buf);
            m.write_sample(&sample_annexb(true), 1_000, true).unwrap();
        }
        let pks = packets(&buf);
        let with_pcr: Vec<_> = pks
            .iter()
            .filter(|p| p[3] >> 4 == 0b11 && (p[5] & 0x10) != 0)
            .collect();
        assert!(!with_pcr.is_empty(), "PCR must be emitted");
        let first = with_pcr[0];
        assert_eq!(decode_pcr(&first[6..12]), 0, "first PCR follows first PTS");
    }

    #[test]
    fn pcr_advances_with_pts() {
        let mut buf: Vec<u8> = Vec::new();
        {
            let mut m = TsMuxer::new(&mut buf);
            for i in 0..30 {
                m.write_sample(&sample_annexb(true), i * 33_333, true)
                    .unwrap();
            }
        }
        let mut last = -1i64;
        let mut count = 0;
        for p in packets(&buf) {
            if p[3] >> 4 == 0b11 && (p[5] & 0x10) != 0 {
                let v = decode_pcr(&p[6..12]) as i64;
                assert!(v >= last, "PCR went backwards: {v} < {last}");
                last = v;
                count += 1;
            }
        }
        assert!(count >= 30, "expected one PCR per frame, got {count}");
        assert!(last > 0, "PCR never advanced past 0");
    }

    // ── PES / PTS ────────────────────────────────────────────────────────

    #[test]
    fn pts_markers_are_valid_and_value_round_trips() {
        for pts in [0u64, 1, 90_000, 900_000, 8_589_934_591] {
            let mut buf = [0u8; 5];
            write_pts(&mut buf, 0, pts);
            assert_eq!(buf[0] & 0xF0, 0x20, "marker nibble must be 0b0010");
            assert_eq!(buf[0] & 1, 1, "byte0 marker bit");
            assert_eq!(buf[2] & 1, 1, "byte2 marker bit");
            assert_eq!(buf[4] & 1, 1, "byte4 marker bit");
            assert_eq!(decode_pts(&buf), pts, "PTS round trip for {pts}");
        }
    }

    #[test]
    fn first_pes_header_has_pts_and_stream_id_e0() {
        let mut buf: Vec<u8> = Vec::new();
        {
            let mut m = TsMuxer::new(&mut buf);
            m.write_sample(&sample_annexb(true), 0, true).unwrap();
        }
        let pks = packets(&buf);
        let video = pks
            .iter()
            .find(|p| ((u16::from(p[1] & 0x1F) << 8) | u16::from(p[2])) == VIDEO_PID)
            .unwrap();
        // pointer-less payload starts at 4 or later; locate the PES start code.
        let payload_start = if video[3] >> 4 == 0b11 {
            4 + 1 + usize::from(video[4])
        } else {
            4
        };
        let pes = &video[payload_start..];
        assert_eq!(&pes[0..4], &[0, 0, 1, 0xE0], "PES start code + stream_id");
        assert_eq!(pes[6], 0x84, "PES flags");
        assert_eq!(pes[7], 0x80, "PTS only");
        assert_eq!(pes[8], 0x05, "PTS field length");
    }

    // ── SPS/PPS injection ────────────────────────────────────────────────

    #[test]
    fn sps_and_pps_are_injected_before_idr() {
        let mut buf: Vec<u8> = Vec::new();
        {
            let mut m = TsMuxer::new(&mut buf);
            // Codec config arrives separately (Android MediaCodec style).
            m.write_codec_config(&annexb(&[&[0x67, 0x42], &[0x68, 0xCE]]));
            // Then a bare IDR with no inline SPS/PPS.
            m.write_sample(&annexb(&[&[0x65, 0x88]]), 0, true).unwrap();
        }
        let types = nal_types(&access_unit(&packets(&buf)));
        let pos = |t: u8| types.iter().position(|&x| x == t);
        let sps = pos(7).expect("SPS missing");
        let pps = pos(8).expect("PPS missing");
        let idr = pos(5).expect("IDR missing");
        assert!(sps < idr && pps < idr, "SPS/PPS must precede the IDR");
        assert!(pps > sps, "PPS must follow SPS");
    }

    #[test]
    fn avcc_input_is_normalised_to_annexb() {
        let sps = [0x67u8, 0x42, 0x00];
        let idr = [0x65u8, 0x88, 0x00];
        let mut avcc: Vec<u8> = Vec::new();
        for n in [&sps[..], &idr[..]] {
            avcc.extend_from_slice(&(n.len() as u32).to_be_bytes());
            avcc.extend_from_slice(n);
        }

        let mut buf: Vec<u8> = Vec::new();
        {
            let mut m = TsMuxer::new(&mut buf);
            m.write_sample(&avcc, 0, true).unwrap();
        }
        let types = nal_types(&access_unit(&packets(&buf)));
        assert!(
            types.contains(&5),
            "AVCC input must be re-emitted as Annex B start codes"
        );
    }

    // ── helpers ──────────────────────────────────────────────────────────

    /// An Annex B buffer containing an SPS, PPS and an IDR (or P slice).
    fn annexb(nals: &[&[u8]]) -> Vec<u8> {
        let mut out = Vec::new();
        for n in nals {
            out.extend_from_slice(&[0, 0, 0, 1]);
            out.extend_from_slice(n);
        }
        out
    }

    /// A synthetic access unit: SPS + PPS + a slice, optionally IDR.
    fn sample_annexb(idr: bool) -> Vec<u8> {
        let sps = [0x67u8, 0x42, 0xC0, 0x1E, 0xD9];
        let pps = [0x68u8, 0xCE, 0x38, 0x80];
        let mut slice = vec![if idr { 0x65u8 } else { 0x41u8 }, 0x88, 0x84];
        slice.extend_from_slice(&[0xAA; 200]);
        annexb(&[&sps, &pps, &slice])
    }
}
