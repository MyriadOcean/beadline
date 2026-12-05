//! ADTS framing for AAC carried in MPEG-TS.
//!
//! A source MP4 stores AAC **raw** (no sync word, no length), while a TS
//! stream declaring `stream_type = 0x0F` (ISO/IEC 13818-7 ADTS) must carry
//! each frame behind a 7-byte ADTS header. Without it a renderer either
//! refuses the audio track or plays noise.
//!
//! The header is cross-checked against `ffmpeg`'s own ADTS output for the
//! pipeline's fixture:
//!
//! ```text
//! profile=1  freq=4 (44100)  chan=1  frame_length=287 (280 payload + 7)
//! → ff f1 50 40 23 ff fc
//! ```

use anyhow::{anyhow, Result};

/// MPEG-4 Audio Object Types that `profile = objectType - 1` addresses in
/// ADTS, and their names for error messages.
const SUPPORTED_AOTS: [u8; 4] = [1, 2, 3, 4]; // Main, LC, SSR, LTP

/// Index → sample rate table from ISO/IEC 14496-3.
const RATES: [u32; 13] = [
    96_000, 88_200, 64_000, 48_000, 44_100, 32_000, 24_000, 22_050, 16_000, 12_000, 11_025, 8_000,
    7_350,
];

/// What an ADTS header needs to know about the stream.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AdtsParams {
    /// MPEG-4 audio object type, e.g. `2` for AAC-LC. Taken from the
    /// `AudioSpecificConfig`, which does describe this correctly.
    pub aot: u8,
    pub sample_rate: u32,
    /// Channel count.
    ///
    /// Deliberately **not** read from `AudioSpecificConfig`'s
    /// `channelConfiguration` field: real files exist whose ASC carries `0`
    /// ("channels described by a PCE") while the `mp4a` sample entry and the
    /// decoded stream are plainly mono/stereo. `ffmpeg` writes the ADTS
    /// channel field from the decoded stream, not the ASC, and it is the
    /// reference this crate is checked against.
    pub channels: u16,
}

impl AdtsParams {
    pub fn from_asc(asc: &[u8], sample_rate: u32, channels: u16) -> Result<Self> {
        let aot = match asc.first() {
            Some(&b) => b >> 3,
            None => return Err(anyhow!("empty AudioSpecificConfig")),
        };
        if !SUPPORTED_AOTS.contains(&aot) {
            return Err(anyhow!(
                "unsupported audio object type {aot}; ADTS profile field only covers {SUPPORTED_AOTS:?}"
            ));
        }
        Ok(Self {
            aot,
            sample_rate,
            channels,
        })
    }

    fn frequency_index(&self) -> Result<u8> {
        RATES
            .iter()
            .position(|&r| r == self.sample_rate)
            .map(|i| i as u8)
            .ok_or_else(|| anyhow!("sample rate {} has no ADTS index", self.sample_rate))
    }

    fn profile(&self) -> Result<u8> {
        // ADTS `profile` is one less than the object type; 2 (LC) → 1.
        if self.aot == 0 || self.aot > 4 {
            return Err(anyhow!(
                "audio object type {} is not an ADTS profile",
                self.aot
            ));
        }
        Ok(self.aot - 1)
    }
}

/// Build the 7-byte ADTS header that precedes a frame of `payload_len`
/// bytes.
///
/// `protection_absent = 1` (no CRC) and `adts_buffer_fullness = 0x7FF`
/// (VBR), which is what `ffmpeg` emits and what every renderer accepts.
pub fn header(params: &AdtsParams, payload_len: usize) -> Result<[u8; 7]> {
    let profile = params.profile()?;
    let freq = params.frequency_index()?;
    // 1-bit field: 0 = MPEG-4, matching the `AudioObjectType` in the ASC.
    let id = 0u8;
    // ADTS carries three bits: 0 means "defined in PCE", 1..=6 are the
    // usual layouts. Anything above 6 cannot be expressed and is refused
    // rather than wrapped into a different channel count.
    if params.channels > 7 {
        return Err(anyhow!(
            "channel count {} does not fit ADTS's 3-bit channel_configuration",
            params.channels
        ));
    }
    let channels = params.channels as u8;
    let frame_length = payload_len
        .checked_add(7)
        .ok_or_else(|| anyhow!("frame length overflow"))?;
    if frame_length >= (1 << 13) {
        return Err(anyhow!(
            "AAC frame of {frame_length} bytes exceeds ADTS's 13-bit length field"
        ));
    }

    let mut h = [0u8; 7];
    // 12-bit sync, 1-bit ID, 2-bit layer, 1-bit protection_absent.
    h[0] = 0xFF;
    h[1] = 0xF0 | (id << 3) | 0x01;
    // profile(2) sampling_frequency_index(4) private(1) channel MSB(1)
    h[2] = (profile << 6) | (freq << 2) | ((channels >> 2) & 0x01);

    // channel(2) original(1) home(1) copyright bits(2) frame_length hi(2)
    h[3] = ((channels & 0x03) << 6) | ((frame_length >> 11) as u8 & 0x03);
    h[4] = ((frame_length >> 3) & 0xFF) as u8;
    // frame_length lo(3) adts_buffer_fullness hi(5)
    h[5] = (((frame_length & 0x07) as u8) << 5) | 0x1F;
    // adts_buffer_fullness lo(6) number_of_raw_data_blocks(2) = 0
    h[6] = 0xFC;
    Ok(h)
}

/// Frame length encoded in a header, for round-trip tests.
pub fn frame_length(h: &[u8; 7]) -> usize {
    (((h[3] & 0x03) as usize) << 11) | ((h[4] as usize) << 3) | ((h[5] >> 5) as usize)
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The exact header `ffmpeg -c copy -f adts` writes for the pipeline's
    /// fixture: AAC-LC, 44100 Hz, mono, 280-byte first frame.
    #[test]
    fn reproduces_ffmpeg_output_for_the_fixture() {
        let p = AdtsParams {
            aot: 2,
            sample_rate: 44_100,
            channels: 1,
        };
        let h = header(&p, 280).expect("header");
        assert_eq!(h, [0xFF, 0xF1, 0x50, 0x40, 0x23, 0xFF, 0xFC]);
        assert_eq!(frame_length(&h), 287, "280 payload + 7 header");
    }

    #[test]
    fn stereo_and_other_rates_land_on_the_right_indices() {
        let p = AdtsParams {
            aot: 2,
            sample_rate: 48_000,
            channels: 2,
        };
        let h = header(&p, 100).expect("header");
        // profile 1, freq index 3, channels 2 → 0x4C / 0x80-ish
        assert_eq!(h[2], (1 << 6) | (3 << 2) | 0, "profile/freq/chan MSB");
        assert_eq!((h[3] >> 6) & 0x03, 2, "channel_configuration = 2");
        assert_eq!(frame_length(&h), 107);
    }

    #[test]
    fn aot_comes_from_the_asc_high_bits() {
        // 0x12 → AOT = 0x12 >> 3 = 2 (AAC-LC).
        let p = AdtsParams::from_asc(&[0x12, 0x08], 44_100, 1).expect("params");
        assert_eq!(p.aot, 2);
    }

    #[test]
    fn an_asc_with_no_object_type_is_refused() {
        assert!(AdtsParams::from_asc(&[], 44_100, 1).is_err());
    }

    #[test]
    fn an_unsampleable_rate_is_refused_rather_than_guessed() {
        let p = AdtsParams {
            aot: 2,
            sample_rate: 12_345,
            channels: 1,
        };
        assert!(header(&p, 10).is_err());
    }

    #[test]
    fn frames_over_the_13_bit_limit_are_refused() {
        let p = AdtsParams {
            aot: 2,
            sample_rate: 44_100,
            channels: 1,
        };
        assert!(header(&p, (1 << 13) - 7).is_err());
    }

    #[test]
    fn protection_absent_and_fullness_are_the_values_renderers_expect() {
        let p = AdtsParams {
            aot: 2,
            sample_rate: 44_100,
            channels: 1,
        };
        let h = header(&p, 64).expect("header");
        assert_eq!(h[1] & 0x01, 1, "protection_absent: no CRC follows");
        assert_eq!(h[5] & 0x1F, 0x1F, "fullness high bits set (0x7FF)");
        assert_eq!(h[6], 0xFC, "fullness low + no raw-data blocks");
    }
}
