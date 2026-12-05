//! Diagnostic tool — not a deliverable.
//!
//! Prints the demuxer's view of an MP4 so it can be cross-checked against
//! `ffprobe -show_streams -show_packets`. It ships nothing and satisfies no
//! requirement on its own; the picture pipeline is the deliverable.
//!
//! ```text
//! nix develop --command cargo run -p beadline-mux --example mp4_inspect -- file.mp4
//! ```

use beadline_mux::mp4::{Codec, Mp4, TrackKind};

fn main() {
    let path = std::env::args()
        .nth(1)
        .expect("usage: mp4_inspect <file.mp4>");
    let mp4 = Mp4::open(&path).unwrap_or_else(|e| {
        eprintln!("open failed: {e}");
        std::process::exit(1);
    });

    println!("duration_us={}", mp4.duration_us);
    if let Some(h) = mp4.video_header() {
        println!("video_header={}", h.len());
    }

    for (i, t) in mp4.tracks.iter().enumerate() {
        let kind = match t.kind {
            TrackKind::Video => "video",
            TrackKind::Audio => "audio",
            TrackKind::Other => "other",
        };
        let codec = match &t.codec {
            Codec::H264 { length_size, .. } => format!("h264(avcc length_size={length_size})"),
            Codec::Aac {
                sample_rate,
                channels,
                ..
            } => format!("aac({sample_rate} Hz, {channels} ch)"),
            Codec::Av1 { sequence_header } => {
                format!("av1(config_obus={} bytes)", sequence_header.len())
            }
            Codec::Other(name) => format!("other({name})"),
        };
        println!(
            "[{i}] {kind} track_id={} {codec} timescale={} fps={:.3} {}x{} samples={} duration_us={} name={:?}",
            t.track_id, t.timescale, t.fps, t.width, t.height,
            t.samples.len(), t.duration_us, t.name,
        );
        for (j, s) in t.samples.iter().enumerate().take(6) {
            println!(
                "    sample[{j}] offset={} size={} dts={} cts_delta={} dts_us={} pts_us={} sync={}",
                s.offset,
                s.size,
                s.dts,
                s.cts_delta,
                s.dts_us(t.timescale),
                s.pts_us(t.timescale, t.pts_shift),
                s.is_sync,
            );
        }
        if t.samples.len() > 6 {
            println!("    … {} more", t.samples.len() - 6);
        }
        match &t.codec {
            Codec::H264 { annexb_header, .. } => println!(
                "    annexb_header={} bytes: {:02x?}",
                annexb_header.len(),
                &annexb_header[..annexb_header.len().min(32)]
            ),
            Codec::Aac {
                audio_specific_config,
                ..
            } => {
                println!("    asc={:02x?}", audio_specific_config)
            }
            Codec::Av1 { sequence_header } => println!(
                "    configOBUs={} bytes: {:02x?}",
                sequence_header.len(),
                &sequence_header[..sequence_header.len().min(32)]
            ),
            Codec::Other(_) => {}
        }
    }

    // Read real samples to prove the offset/length arithmetic works.
    for i in 0..mp4.tracks.len() {
        for j in 0..mp4.tracks[i].samples.len().min(2) {
            match mp4.read_sample(i, j) {
                Ok(b) => println!(
                    "read [{i}][{j}] {} bytes, first 8 = {:02x?}",
                    b.len(),
                    &b[..b.len().min(8)]
                ),
                Err(e) => println!("read [{i}][{j}] FAILED: {e}"),
            }
        }
    }
}
