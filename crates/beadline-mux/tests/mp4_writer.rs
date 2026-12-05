//! Round-trip: what [`Mp4Writer`] writes, [`Mp4`] must read back.
//!
//! The writer is the export path's container. The demuxer is the only reader
//! in the workspace and is already pinned by its own tests, so a write→read
//! round-trip is a meaningful structural check. Decodability is proven
//! separately by the picture crate's export test, which drives a real encoder
//! and `ffmpeg`.

use beadline_mux::mp4::Mp4;
use beadline_mux::mp4_writer::{AudioSpec, Mp4Writer, VideoSpec};

/// Annex-B access unit with SPS, PPS and an IDR.
fn idr_au() -> Vec<u8> {
    let mut v = Vec::new();
    for nal in [
        [0x67u8, 0x42, 0xC0, 0x1E, 0xDA, 0x02].as_slice(),
        [0x68, 0xCE, 0x3C, 0x80].as_slice(),
        [0x65, 0x88, 0x84, 0x00, 0x33].as_slice(),
    ] {
        v.extend_from_slice(&[0, 0, 0, 1]);
        v.extend_from_slice(nal);
    }
    v
}

/// Annex-B access unit with a single non-IDR slice.
fn p_au(payload: u8) -> Vec<u8> {
    let mut v = vec![0, 0, 0, 1, 0x41, payload, payload, payload];
    v.extend_from_slice(&[0, 0, 1, 0x41, 0xAA]); // a 3-byte start code too
    v
}

fn write_sample_file(path: &std::path::Path, with_audio: bool) {
    let audio = with_audio.then(|| AudioSpec {
        audio_specific_config: vec![0x11, 0x90],
        sample_rate: 48_000,
        channels: 2,
    });
    let mut w = Mp4Writer::create(
        path,
        VideoSpec {
            width: 320,
            height: 180,
            fps: 30,
            bitrate_bps: 4_000_000,
        },
        audio,
    )
    .expect("create writer");

    let au = idr_au();
    w.write_video(&au, 0, 0, true).expect("first IDR");
    for i in 1..30u8 {
        w.write_video(&p_au(i), i as i64 * 33_333, i as i64 * 33_333, false)
            .expect("P frame");
    }
    w.write_video(&idr_au(), 30 * 33_333, 30 * 33_333, true)
        .expect("second IDR");
    assert_eq!(w.video_sample_count(), 31);

    if with_audio {
        for i in 0..20i64 {
            w.write_audio(&[i as u8; 5], i * 21_333)
                .expect("audio sample");
        }
    }
    w.finish().expect("finish");
}

#[test]
fn a_written_file_round_trips_through_the_demuxer() {
    let dir = std::env::temp_dir().join(format!("beadline-mp4-writer-{}", std::process::id()));
    std::fs::create_dir_all(&dir).expect("dir");
    let path = dir.join("roundtrip.mp4");
    write_sample_file(&path, true);

    let mp4 = Mp4::open(path.to_str().expect("utf8")).expect("open what we wrote");
    let video = mp4.video_track().expect("video track");
    assert_eq!(
        (mp4.tracks[video].width, mp4.tracks[video].height),
        (320, 180)
    );
    assert_eq!(mp4.tracks[video].samples.len(), 31);
    match mp4.video_codec() {
        Some(beadline_mux::mp4::Codec::H264 { annexb_header, .. }) => {
            // The parameter sets were lifted out of the stream into avcC.
            assert!(
                annexb_header.starts_with(&[0, 0, 0, 1, 0x67]),
                "avcC must carry the SPS"
            );
            let nals = beadline_mux::nal::split(annexb_header);
            assert!(
                nals.iter().any(|n| beadline_mux::nal::is_sps(n))
                    && nals.iter().any(|n| beadline_mux::nal::is_pps(n)),
                "avcC must carry both parameter sets"
            );
        }
        other => panic!("expected H.264, got {other:?}"),
    }

    // The demuxer hands samples back as Annex B; the parameter sets were
    // stripped into avcC, so only the IDR slice is left.
    let first = mp4.read_sample(video, 0).expect("read first sample");
    assert!(first.starts_with(&[0, 0, 0, 1]), "sample must be Annex B");
    assert_eq!(first[4] & 0x1F, 5, "it is an IDR");
    assert!(
        !first.windows(5).any(|w| w == [0, 0, 0, 1, 0x67]),
        "SPS must not be duplicated inside the sample"
    );
    assert!(
        !first.windows(5).any(|w| w == [0, 0, 0, 1, 0x68]),
        "PPS must not be duplicated inside the sample"
    );

    // Keyframe flags and sizes made it through the tables.
    assert!(mp4.tracks[video].samples[0].is_sync);
    assert!(!mp4.tracks[video].samples[1].is_sync);
    assert!(mp4.tracks[video].samples[30].is_sync);

    let audio = mp4.audio_track().expect("audio track");
    assert_eq!(mp4.tracks[audio].samples.len(), 20);
    match &mp4.tracks[audio].codec {
        beadline_mux::mp4::Codec::Aac {
            audio_specific_config,
            sample_rate,
            channels,
        } => {
            assert_eq!(audio_specific_config, &vec![0x11, 0x90]);
            assert_eq!(*sample_rate, 48_000);
            assert_eq!(*channels, 2);
        }
        other => panic!("expected AAC, got {other:?}"),
    }
    let au = mp4.read_sample(audio, 3).expect("read audio sample");
    assert_eq!(au, vec![3u8; 5]);
}

#[test]
fn a_video_only_export_is_a_valid_single_track_file() {
    let dir = std::env::temp_dir().join(format!("beadline-mp4-writer-one-{}", std::process::id()));
    std::fs::create_dir_all(&dir).expect("dir");
    let path = dir.join("video_only.mp4");
    write_sample_file(&path, false);

    let mp4 = Mp4::open(path.to_str().expect("utf8")).expect("open");
    assert!(mp4.video_track().is_some());
    assert!(mp4.audio_track().is_none());
    assert_eq!(mp4.tracks[mp4.video_track().unwrap()].samples.len(), 31);
}

#[test]
fn reordered_samples_are_refused() {
    let dir = std::env::temp_dir().join(format!("beadline-mp4-writer-pts-{}", std::process::id()));
    std::fs::create_dir_all(&dir).expect("dir");
    let path = dir.join("bad.mp4");
    let mut w = Mp4Writer::create(
        &path,
        VideoSpec {
            width: 320,
            height: 180,
            fps: 30,
            bitrate_bps: 4_000_000,
        },
        None,
    )
    .expect("create");
    w.write_video(&idr_au(), 0, 0, true).expect("idr");
    let err = w
        .write_video(&p_au(1), 100_000, 120_000, false)
        .expect_err("pts != dts must be refused");
    assert!(err.to_string().contains("reordering"), "{err}");
}

#[test]
fn missing_parameter_sets_are_refused() {
    let dir = std::env::temp_dir().join(format!("beadline-mp4-writer-sps-{}", std::process::id()));
    std::fs::create_dir_all(&dir).expect("dir");
    let path = dir.join("no_sps.mp4");
    let mut w = Mp4Writer::create(
        &path,
        VideoSpec {
            width: 320,
            height: 180,
            fps: 30,
            bitrate_bps: 4_000_000,
        },
        None,
    )
    .expect("create");
    let err = w
        .write_video(&p_au(1), 0, 0, false)
        .expect_err("an AU without SPS/PPS cannot start a track");
    assert!(err.to_string().contains("SPS"), "{err}");
}
