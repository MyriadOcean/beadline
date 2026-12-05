//! Transport-level compression for large JSON frames.
//!
//! Large room catalogs (host → guests) and provider chunks (guest → host) are
//! gzip-compressed and wrapped in a small JSON envelope. Receivers unwrap it
//! before parsing, so the protocol above this layer stays plain JSON.

use std::io::{Read, Write};

use base64::Engine as _;
use flate2::read::GzDecoder;
use flate2::write::GzEncoder;
use flate2::Compression;

/// Frames below this size are sent verbatim (compression + base64 overhead).
const COMPRESSION_THRESHOLD: usize = 4096;
/// Hard cap on decompressed bytes to reject decompression bombs.
const MAX_DECOMPRESSED_BYTES: usize = 64 * 1024 * 1024;

pub fn maybe_compress(message: &str) -> String {
    if message.len() <= COMPRESSION_THRESHOLD {
        return message.to_string();
    }
    compress(message).unwrap_or_else(|| message.to_string())
}

fn compress(message: &str) -> Option<String> {
    let mut encoder = GzEncoder::new(Vec::new(), Compression::default());
    encoder.write_all(message.as_bytes()).ok()?;
    let compressed = encoder.finish().ok()?;
    // Base64 grows the payload by ~33%; only use the envelope when the
    // finished wire frame is actually smaller than the plain message.
    let data = base64::engine::general_purpose::STANDARD.encode(compressed);
    let envelope = serde_json::json!({
        "type": "compressed",
        "encoding": "gzip",
        "data": data,
    })
    .to_string();
    (envelope.len() < message.len()).then_some(envelope)
}

/// Returns the inner JSON when [message] is a compressed envelope.
pub fn decode_envelope(message: &str) -> Option<String> {
    let value: serde_json::Value = serde_json::from_str(message).ok()?;
    if value.get("type").and_then(|v| v.as_str())? != "compressed" {
        return None;
    }
    if value.get("encoding").and_then(|v| v.as_str())? != "gzip" {
        return None;
    }
    let data = value.get("data").and_then(|v| v.as_str())?;
    let compressed = base64::engine::general_purpose::STANDARD
        .decode(data)
        .ok()?;

    let decoder = GzDecoder::new(compressed.as_slice());
    let mut limited = decoder.take((MAX_DECOMPRESSED_BYTES + 1) as u64);
    let mut out = Vec::new();
    limited.read_to_end(&mut out).ok()?;
    if out.len() > MAX_DECOMPRESSED_BYTES {
        return None;
    }
    String::from_utf8(out).ok()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn small_messages_pass_through() {
        let message = r#"{"type":"queue_sync"}"#;
        assert_eq!(maybe_compress(message), message);
        assert!(decode_envelope(message).is_none());
    }

    #[test]
    fn large_messages_round_trip_compressed() {
        let songs: Vec<String> = (0..1000)
            .map(|index| format!(r#"{{"id":"song-{index}","title":"Song {index}"}}"#))
            .collect();
        let message = format!(r#"{{"type":"room_content","songs":[{}]}}"#, songs.join(","));
        let compressed = maybe_compress(&message);

        assert!(compressed.len() < message.len());
        assert!(compressed.contains(r#""type":"compressed""#));
        assert_eq!(
            decode_envelope(&compressed).as_deref(),
            Some(message.as_str())
        );
    }

    #[test]
    fn redundant_payload_compresses_effectively() {
        // Room snapshots are mostly redundant by design: a queue/catalog is
        // re-sent on every change and every 2s while playing. Highly
        // repetitive JSON must win clearly once it crosses the threshold,
        // not just shrink by a few bytes.
        let entry = serde_json::json!({
            "id": "entry-1",
            "songUnitId": "song-1",
            "order": 0,
            "addedByUserId": "host",
            "addedByDeviceName": "Host",
            "addedAt": "2026-01-01T00:00:00Z",
        })
        .to_string();
        let message = format!(
            r#"{{"type":"queue_sync","queueId":"main","entries":[{}]}}"#,
            std::iter::repeat_n(entry, 5000)
                .collect::<Vec<_>>()
                .join(",")
        );
        assert!(message.len() > 100_000);

        let compressed = maybe_compress(&message);
        assert!(
            compressed.len() * 4 < message.len(),
            "redundant payload should shrink at least 4x, got {} -> {}",
            message.len(),
            compressed.len()
        );
        assert_eq!(
            decode_envelope(&compressed).as_deref(),
            Some(message.as_str())
        );
    }

    #[test]
    fn incompressible_messages_are_sent_verbatim() {
        // Deterministic high-entropy bytes, base64-encoded so the JSON stays
        // valid UTF-8. gzip cannot win enough to pay for base64 + the
        // envelope, so the transport must not wrap it.
        let mut state = 0x9E37_79B9_7F4A_7C15u64;
        let mut bytes = Vec::with_capacity(12 * 1024);
        while bytes.len() < 12 * 1024 {
            state ^= state << 13;
            state ^= state >> 7;
            state ^= state << 17;
            bytes.extend_from_slice(&state.to_le_bytes());
        }
        let payload = base64::engine::general_purpose::STANDARD.encode(bytes);
        let message = format!(r#"{{"type":"provider_catalog","data":"{payload}"}}"#);

        assert_eq!(maybe_compress(&message), message);
        assert!(decode_envelope(&message).is_none());
    }

    #[test]
    fn threshold_is_inclusive() {
        let message = "x".repeat(COMPRESSION_THRESHOLD);
        assert_eq!(maybe_compress(&message), message);
    }

    #[test]
    fn malformed_envelopes_are_ignored() {
        assert!(decode_envelope(r#"{"type":"compressed"}"#).is_none());
        assert!(decode_envelope(r#"{"type":"compressed","encoding":"br","data":"x"}"#).is_none());
        assert!(
            decode_envelope(r#"{"type":"compressed","encoding":"gzip","data":"%%%"}"#).is_none()
        );
    }

    #[test]
    fn plain_messages_are_not_decoded_as_envelopes() {
        assert!(decode_envelope(r#"{"type":"room_content","songs":[]}"#).is_none());
    }
}
