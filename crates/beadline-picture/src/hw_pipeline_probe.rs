//! **Diagnostic only — not a deliverable.**
//!
//! In-app picture-pipeline A/B driver for candidate F: the Kotlin
//! [`HwPipelineReceiver`](https://developer.android.com) broadcast runs this
//! through `hw_pipeline_jni` *inside the app process* — the only process on
//! the device where MediaCodec decoding actually produces pictures (a
//! standalone binary exec'd over `adb shell` feeds the component but gets
//! zero frames back; the survey's module doc records the same limitation).
//!
//! One mode string selects the whole experiment:
//!
//! | mode         | backends (`Auto`/`Off`)      | mid-run style flip |
//! |--------------|------------------------------|--------------------|
//! | `hw`         | hardware if the device takes it | no              |
//! | `sw`         | software                     | no               |
//! | `hw-style`   | hardware                     | yes (req 3)       |
//! | `sw-style`   | software                     | yes (baseline)    |
//!
//! Every mode takes a `-serial` suffix (`hw-serial`, `hw-style-serial`, …)
//! that flips [`Options::overlap`] off: the strictly serial loop, as the
//! byte-parity oracle on the wire. An A/B pair on one device differs *only*
//! in the schedule, which is how requirement 5's cross-frame overlap is
//! measured against its own baseline (`overlap=true|false` in the report).
//!
//! It runs the *shipped* `PicturePipeline` — same `Options`, same open, same
//! pacing, same mux/segment writes — so the report's RTF and the HLS output
//! directory are exactly what a cast would have served. The report always
//! records the **actual** backends after `Auto`'s construction-time
//! fallback, never the requested ones.
//!
//! For the style modes the driver mutates `LiveStyle` (layout → floating,
//! `generation += 1`) once two segments exist — the same rewrite trigger the
//! app performs — and then reports **when the output directory first changes
//! again**: the production-side half of requirement 3's propagation budget
//! (the TV's own buffering is the other half and is measured separately
//! against a real renderer).

use std::sync::{Arc, Mutex};
use std::time::Instant;

use beadline_capture::renderer::Layout;

use crate::encode::HwOptions;
use crate::pipeline::{
    LiveStyle, Options, PicturePipeline, SharedLive, LEAD_SECONDS, STYLE_REWIND_MARGIN_SECONDS,
};

/// Run one A/B unit and return the report text (also written verbatim to
/// the report path by the JNI entry). Never panics out: every failure mode
/// becomes a line in the returned report, because the receiver worker has
/// nowhere else to put it.
pub fn run_probe(
    source: &str,
    font_path: &str,
    lyrics_path: &str,
    out_dir: &str,
    mode: &str,
    report_path: &str,
) -> String {
    // Each stage writes a checkpoint into the report file *as it goes*: if a
    // run wedges (an app-process-only failure mode observed once), the last
    // line names the exact stage instead of "running" forever.
    let beat = |stage: &str| {
        let _ = std::fs::write(report_path, format!("hw_pipeline: running {stage}\n"));
    };
    let (mode_with_serial, output_height) = match mode.rsplit_once('@') {
        Some((b, h)) => match h.parse::<u32>() {
            Ok(h) => (b, Some(h)),
            Err(_) => {
                return format!("hw_pipeline: bad output height in mode '{mode}' (want @<u32>)\n")
            }
        },
        None => (mode, None),
    };
    let serial = mode_with_serial.ends_with("-serial");
    let base = mode_with_serial.trim_end_matches("-serial");
    let (hw_on, style_change) = match base {
        "hw" => (true, false),
        "sw" => (false, false),
        "hw-style" => (true, true),
        "sw-style" => (false, true),
        other => {
            return format!(
                "hw_pipeline: unknown mode '{other}' \
                 (want hw|sw|hw-style|sw-style, each optionally with -serial and @<height>)\n"
            )
        }
    };
    let hw = if hw_on {
        HwOptions::AUTO
    } else {
        HwOptions::OFF
    };

    let font_data = match std::fs::read(font_path) {
        Ok(b) => b,
        Err(e) => return format!("hw_pipeline: read font {font_path}: {e}\n"),
    };
    let lyrics_text = match std::fs::read_to_string(lyrics_path) {
        Ok(t) => t,
        Err(e) => return format!("hw_pipeline: read lyrics {lyrics_path}: {e}\n"),
    };
    let doc = match beadline_lyrics::parse_lyrics_with_format(&lyrics_text, "blrc") {
        Ok(d) => d,
        Err(e) => return format!("hw_pipeline: parse lyrics: {e:#}\n"),
    };
    let _ = std::fs::create_dir_all(out_dir);

    let live: SharedLive = Arc::new(Mutex::new(LiveStyle::default()));

    // Construction time is requirement 2's number for this path: codec
    // open + first playlist published, before any pacing begins.
    beat("opening");
    let open_t = Instant::now();
    let mut pipeline = match PicturePipeline::open(
        source,
        doc,
        Options {
            font_data,
            video_offset_ms: 0,
            start_at_ms: 0,
            out_dir: out_dir.to_string().into(),
            segment_target_s: 1.0,
            lead_seconds: LEAD_SECONDS,
            style_rewind_margin_s: STYLE_REWIND_MARGIN_SECONDS,
            hw,
            overlap: !serial,
            accompaniment: None,
            audio_offset_ms: 0,
            lyric_offset_ms: 0,
            output_height,
        },
        Arc::clone(&live),
    ) {
        Ok(p) => p,
        Err(e) => return format!("hw_pipeline: open failed: {e:#}\n"),
    };
    let open_ms = open_t.elapsed().as_secs_f64() * 1000.0;
    let (dec, enc) = pipeline.backends();

    let run = if style_change {
        run_with_style_flip(&mut pipeline, &live, out_dir, report_path)
    } else {
        run_unpaced(&mut pipeline, report_path)
    };
    let (stats, flip, first_change) = match run {
        Ok(r) => r,
        Err(e) => return format!("hw_pipeline: run failed: {e:#}\n"),
    };
    beat("finalizing");
    let st = pipeline.stages();
    let st_total = st.total().max(1e-9);

    let mut report = format!(
        "mode={mode} open_ms={open_ms:.1} decoder={dec} encoder={enc} \
         overlap={} output_height={output_height:?} rayon_threads={} cpus={}\n\
         frames={} segments={} media_s={:.3} wall_s={:.3} rtf={:.3}\n",
        !serial,
        rayon::current_num_threads(),
        std::thread::available_parallelism()
            .map(|n| n.get())
            .unwrap_or(0),
        stats.frames,
        stats.segments,
        stats.media_seconds,
        stats.wall_seconds,
        stats.rtf
    );
    // Per-stage attribution (requirement 5's tuning lever): where the frame
    // loop's wall actually went. ms/frame and share of the accounted stage
    // time — the residual `mux` is the TS write + segment cut, which should
    // be small; a large `render_composite` or `encode` names the stage to
    // optimise next. `dec_conv`/`enc_conv` are the *pure colour conversion*
    // sub-parts of decode/encode (YUV→RGBA in, RGBA→NV12 out) — if they
    // dominate, the conversion math is the target, not the codec.
    // `render_draw`/`composite` split `render_composite` at the
    // `with_layer` closure boundary (fill+raster vs blend). Measured on
    // device (4K30): draw 7.4 ms/f vs composite 3.6 ms/f — the floor is the
    // full-frame layer buffer, so the next lever is draw-side (band-limit
    // the layer), not blend-side.
    let mf = stats.frames.max(1) as f64;
    report.push_str(&format!(
        "stages: demux={:.2}%/{:.2}ms/f decode={:.2}%/{:.2}ms/f scale={:.2}%/{:.2}ms/f \
         render_composite={:.2}%/{:.2}ms/f encode={:.2}%/{:.2}ms/f mux={:.2}%/{:.2}ms/f \
         dec_conv={:.2}ms/f enc_conv={:.2}ms/f render_draw={:.2}ms/f composite={:.2}ms/f \
         (accounted={:.3}s of {:.3}s wall)\n",
        st.demux / st_total * 100.0,
        st.demux * 1000.0 / mf,
        st.decode / st_total * 100.0,
        st.decode * 1000.0 / mf,
        st.scale / st_total * 100.0,
        st.scale * 1000.0 / mf,
        st.render_composite / st_total * 100.0,
        st.render_composite * 1000.0 / mf,
        st.encode / st_total * 100.0,
        st.encode * 1000.0 / mf,
        st.mux / st_total * 100.0,
        st.mux * 1000.0 / mf,
        st.decode_convert * 1000.0 / mf,
        st.encode_convert * 1000.0 / mf,
        st.render_draw * 1000.0 / mf,
        st.composite * 1000.0 / mf,
        st_total,
        stats.wall_seconds,
    ));
    if let (Some(flip), Some(change)) = (flip, first_change) {
        report.push_str(&format!(
            "style_flip_s={flip:.3} first_output_change_after_flip_ms={change:.1}\n"
        ));
    } else if style_change {
        report.push_str("style_change: never triggered (fewer than two segments)\n");
    }
    report
}

/// The unpaced race `rtf_probe` measures with — one `step` per source
/// frame, checkpointed so a wedge names its frame (the shipped cast drives
/// `run_paced` instead; both share `step`, so this measures the same work).
fn run_unpaced(
    pipeline: &mut PicturePipeline,
    report_path: &str,
) -> anyhow::Result<(crate::pipeline::PipelineStats, Option<f64>, Option<f64>)> {
    let mut step = 0u64;
    let mut last_segs = 0u64;
    while pipeline.step()? {
        step += 1;
        let segs = pipeline.segmenter().segment_count();
        if segs != last_segs || step % 60 == 0 {
            last_segs = segs;
            let _ = std::fs::write(
                report_path,
                format!("hw_pipeline: running step={step} segs={segs}\n"),
            );
        }
    }
    let _ = std::fs::write(report_path, "hw_pipeline: running finishing\n");
    let stats = pipeline.finish()?;
    Ok((stats, None, None))
}

/// The shipped paced loop with the app's rewrite trigger spliced in —
/// mirrors `tests/style_change.rs`, but measures the wall time from the
/// mutation to the first output-directory change after it (a rewritten
/// segment file or a new one).
fn run_with_style_flip(
    pipeline: &mut PicturePipeline,
    live: &SharedLive,
    out_dir: &str,
    report_path: &str,
) -> anyhow::Result<(crate::pipeline::PipelineStats, Option<f64>, Option<f64>)> {
    let started = Instant::now();
    let mut flipped = false;
    let mut flip_at = None;
    let mut baseline: Vec<(String, std::time::SystemTime)> = Vec::new();
    let mut first_change: Option<f64> = None;
    let mut last_beat = Instant::now();

    loop {
        if !pipeline.paced_step()? {
            break;
        }
        if last_beat.elapsed().as_secs_f64() > 1.0 {
            last_beat = Instant::now();
            let _ = std::fs::write(
                report_path,
                format!(
                    "hw_pipeline: running paced segs={} flipped={flipped}\n",
                    pipeline.segmenter().segment_count()
                ),
            );
        }
        let count = pipeline.segmenter().segment_count();
        if !flipped && count >= 2 {
            // The app's rewrite: a new layout plus a bumped generation the
            // pipeline cannot swallow (even an identical style twice means
            // "draw it again").
            {
                let mut g = live.lock().expect("live lock");
                g.style.layout = Layout::Floating;
                g.generation += 1;
            }
            flipped = true;
            flip_at = Some(started.elapsed().as_secs_f64());
            baseline = snapshot_mtimes(out_dir);
            let _ = std::fs::write(
                report_path,
                format!(
                    "hw_pipeline: running flipped at {:.3}s\n",
                    flip_at.unwrap_or(0.0)
                ),
            );
            continue;
        }
        if flipped && first_change.is_none() && changed(&baseline, &snapshot_mtimes(out_dir)) {
            first_change = Some(started.elapsed().as_secs_f64());
        }
    }
    let _ = std::fs::write(report_path, "hw_pipeline: running finishing\n");
    let stats = pipeline.finish()?;
    Ok((stats, flip_at, first_change))
}

/// Newest-write time per segment-ish file in `out_dir` (`.ts`/`.m3u8`).
fn snapshot_mtimes(out_dir: &str) -> Vec<(String, std::time::SystemTime)> {
    let mut v = Vec::new();
    if let Ok(rd) = std::fs::read_dir(out_dir) {
        for e in rd.flatten() {
            let name = e.file_name().to_string_lossy().into_owned();
            if let Ok(md) = e.metadata() {
                if let Ok(m) = md.modified() {
                    if name.ends_with(".ts") || name.ends_with(".m3u8") {
                        v.push((name, m));
                    }
                }
            }
        }
    }
    v.sort();
    v
}

/// Any file created or re-written between two snapshots — the production
/// side reacting (requirement 3's first half).
fn changed(
    before: &[(String, std::time::SystemTime)],
    after: &[(String, std::time::SystemTime)],
) -> bool {
    for (name, t) in after {
        match before.iter().find(|(n, _)| n == name) {
            Some((_, t0)) if *t0 != *t => return true,
            None => return true, // new file
            _ => {}
        }
    }
    false
}
