//! HLS transcoding for codecs the Cast receiver cannot decode (e.g. AV1).
//!
//! The TV's Default Media Receiver lacks an AV1 decoder, so AV1 sources must
//! be converted to H.264 on the phone before the receiver can render them.
//! This module shells out to an `ffmpeg` binary and produces a fragmented-MP4
//! HLS stream (`.m3u8` + `init.mp4` + `seg_*.m4s`) in a session temp dir:
//!
//! - Hardware is used when available (probed once per process and cached):
//!   `av1_cuvid` decode, and `h264_nvenc`/`h264_amf`/`h264_qsv`/
//!   `h264_videotoolbox`/`h264_vaapi`/`h264_mediacodec` encode, falling back
//!   to libdav1d + libx264.
//! - The receiver plays HLS natively and seeks by re-reading the playlist, so
//!   backwards seeks are instant; forward seeks beyond the generated window
//!   restart ffmpeg at the target time (fast input seek on a local file).
//! - All segments are kept on disk (`-hls_list_size 0`) so the receiver can
//!   always reach earlier parts; the temp dir is removed with the session.

use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::sync::OnceLock;
use std::time::Duration;

use tokio::io::{AsyncBufReadExt, BufReader};
use tokio::process::Child;

/// ffmpeg binary supplied by the host (mobile apps bundle one and set this).
static FFMPEG_OVERRIDE: OnceLock<Option<PathBuf>> = OnceLock::new();

/// Set the ffmpeg binary path (mobile platforms hand the bundled binary here).
pub fn set_ffmpeg_path(path: Option<String>) {
    let _ = FFMPEG_OVERRIDE.set(path.map(PathBuf::from));
}

/// Locate an ffmpeg binary: override → `BEADLINE_FFMPEG` env → PATH →
/// well-known install locations.
pub fn find_ffmpeg() -> Option<PathBuf> {
    if let Some(Some(p)) = FFMPEG_OVERRIDE.get() {
        if p.is_file() {
            return Some(p.clone());
        }
    }
    if let Ok(p) = std::env::var("BEADLINE_FFMPEG") {
        let p = PathBuf::from(p);
        if p.is_file() {
            return Some(p);
        }
    }
    if let Some(paths) = std::env::var_os("PATH") {
        for dir in std::env::split_paths(&paths) {
            for name in ["ffmpeg.exe", "ffmpeg"] {
                let candidate = dir.join(name);
                if candidate.is_file() {
                    return Some(candidate);
                }
            }
        }
    }
    // Well-known install locations (kdenlive ships ffmpeg; brew/apt defaults).
    for candidate in [
        "D:\\kdenlive\\bin\\ffmpeg.exe",
        "/opt/homebrew/bin/ffmpeg",
        "/usr/local/bin/ffmpeg",
        "/usr/bin/ffmpeg",
    ] {
        let p = PathBuf::from(candidate);
        if p.is_file() {
            return Some(p);
        }
    }
    None
}

/// Probe the (first) video codec of a media file by parsing `ffmpeg -i`
/// header output. Returns e.g. `"av1"`, `"hevc"`, `"h264"`. Only the demuxer
/// header is read, so this is fast for moov-at-front files.
pub async fn probe_video_codec(ffmpeg: &Path, source: &str) -> Option<String> {
    let out = tokio::process::Command::new(ffmpeg)
        .args(["-hide_banner", "-i", source])
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .output()
        .await
        .ok()?;
    let stderr = String::from_utf8_lossy(&out.stderr);
    let line = stderr
        .lines()
        .find(|l| l.contains("Stream #") && l.contains("Video:"))?;
    let after = line.split("Video:").nth(1)?;
    let codec = after.trim().split([' ', ',']).next()?;
    Some(codec.to_string())
}

/// Whether a probed codec must be transcoded for the receiver.
pub fn needs_transcode(codec: &str) -> bool {
    matches!(codec.to_ascii_lowercase().as_str(), "av1")
}

// ---------------------------------------------------------------------------
// Hardware capability probe (cached per process)
// ---------------------------------------------------------------------------

#[derive(Debug, Default, Clone)]
struct HwCapabilities {
    has_av1_cuvid: bool,
    has_nvenc: bool,
    has_amf: bool,
    has_qsv: bool,
    has_videotoolbox: bool,
    has_vaapi: bool,
    has_mediacodec: bool,
}

static HW_CAPS: OnceLock<HwCapabilities> = OnceLock::new();

async fn hw_capabilities(ffmpeg: &Path) -> HwCapabilities {
    if let Some(caps) = HW_CAPS.get() {
        return caps.clone();
    }
    let mut caps = HwCapabilities::default();
    for (args, is_decoder) in [
        (&["-hide_banner", "-decoders"][..], true),
        (&["-hide_banner", "-encoders"][..], false),
    ] {
        if let Ok(out) = tokio::process::Command::new(ffmpeg)
            .args(args)
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .output()
            .await
        {
            let text = String::from_utf8_lossy(&out.stdout);
            let has = |name: &str| {
                text.lines()
                    .any(|l| l.split_whitespace().any(|w| w == name))
            };
            if is_decoder {
                caps.has_av1_cuvid = has("av1_cuvid");
            } else {
                caps.has_nvenc = has("h264_nvenc");
                caps.has_amf = has("h264_amf");
                caps.has_qsv = has("h264_qsv");
                caps.has_videotoolbox = has("h264_videotoolbox");
                caps.has_vaapi = has("h264_vaapi");
                caps.has_mediacodec = has("h264_mediacodec");
            }
        }
    }
    let _ = HW_CAPS.set(caps.clone());
    caps
}

/// Chosen pipeline: (hardware-decode args, encoder name).
fn pick_pipeline(caps: &HwCapabilities) -> (Vec<String>, &'static str) {
    // Decode: AV1 via CUVID when present. Without `-hwaccel_output_format
    // cuda`, decoded frames are copied back to system memory, so any encoder
    // (including libx264) works below.
    let decode: Vec<String> = if caps.has_av1_cuvid {
        vec!["-hwaccel".into(), "cuda".into()]
    } else {
        Vec::new()
    };

    let encoder: &'static str = if caps.has_nvenc {
        "h264_nvenc"
    } else if caps.has_amf {
        "h264_amf"
    } else if caps.has_qsv {
        "h264_qsv"
    } else if caps.has_videotoolbox {
        "h264_videotoolbox"
    } else if caps.has_vaapi {
        "h264_vaapi"
    } else if caps.has_mediacodec {
        "h264_mediacodec"
    } else {
        "libx264"
    };

    (decode, encoder)
}

/// Encoder-specific arguments for the chosen encoder.
fn encoder_args(encoder: &str) -> Vec<String> {
    let bitrate = ["-b:v", "8M", "-maxrate", "10M", "-bufsize", "16M"];
    match encoder {
        "h264_nvenc" => {
            let mut args: Vec<String> = ["-c:v", "h264_nvenc", "-preset", "p4"]
                .iter()
                .map(|s| s.to_string())
                .collect();
            args.extend(bitrate.iter().map(|s| s.to_string()));
            args
        }
        "libx264" => vec![
            "-c:v".into(),
            "libx264".into(),
            "-preset".into(),
            "veryfast".into(),
            "-crf".into(),
            "23".into(),
        ],
        other => {
            let mut args: Vec<String> = vec!["-c:v".into(), (*other).into()];
            args.extend(bitrate.iter().map(|s| s.to_string()));
            args
        }
    }
}

// ---------------------------------------------------------------------------
// Command construction
// ---------------------------------------------------------------------------

/// Build the ffmpeg command for an HLS transcode. `target_start` (with
/// `-copyts`) makes the output timestamps continue from the seek position so
/// the receiver's timeline stays consistent after a seek-restart. `ass_path`,
/// when given, appends ffmpeg's `ass` filter (libass) to the video chain so
/// karaoke lyrics are burned into the frames.
///
/// `audio_source`, when given, is added as a second input and replaces the
/// video file's own audio track (`-map 1:a:0?`). This is how playback
/// settings such as accompaniment mode reach the TV: the audio timeline of
/// the accompaniment file is not aligned with the video's, so the seek
/// restart must apply `-ss` to both inputs.
async fn build_command(
    ffmpeg: &Path,
    source: &str,
    dir: &Path,
    target_start: Option<f64>,
    ass_path: Option<&Path>,
    audio_source: Option<&Path>,
) -> Result<(tokio::process::Command, String), String> {
    let caps = hw_capabilities(ffmpeg).await;
    let (decode_args, encoder) = pick_pipeline(&caps);
    tracing::info!(
        "cast: transcode pipeline: decoder={} encoder={encoder} audio={}",
        if decode_args.is_empty() {
            "libdav1d (sw)"
        } else {
            "av1_cuvid (hw)"
        },
        if audio_source.is_some() {
            "remapped (2nd input)"
        } else {
            "video-native"
        }
    );

    let mut cmd = tokio::process::Command::new(ffmpeg);
    cmd.current_dir(dir)
        .args(["-hide_banner", "-loglevel", "warning", "-y"]);
    // Input seek applies per input: with a remapped audio track both inputs
    // must start at the same target so the audio stays aligned with video.
    if let Some(t) = target_start {
        cmd.arg("-ss").arg(t.to_string());
    }
    cmd.args(&decode_args).args(["-i", source]);
    if let Some(audio) = audio_source {
        if let Some(t) = target_start {
            cmd.arg("-ss").arg(t.to_string());
        }
        cmd.arg("-i").arg(audio);
    }
    if target_start.is_some() {
        cmd.arg("-copyts");
    }
    // NOTE: all output options must precede the output URL; anything after it
    // becomes "trailing options" and is ignored by ffmpeg.
    //
    // Segment format: MPEG-TS, NOT fragmented MP4. Cast receivers (especially
    // Android-TV DMR builds) are known to fetch fMP4 playlists + segments and
    // then fail to start playback (endless loading) because they cannot parse
    // the fMP4 sample format. MPEG-TS HLS plays on every Cast receiver.
    //
    // NB: `-hls_playlist_type vod` must NOT be used here — with VOD the muxer
    // buffers the playlist and only writes it once the transcode completes,
    // so the receiver would never see it. A plain growing playlist is what
    // the DMR polls (it fetches segments sequentially from 0:00, no live-edge
    // wait).
    // Audio mapping: `0:a:0?` = the video's own track; with a remapped
    // audio input, `1:a:0?` = the second input's track (missing audio on the
    // remap input degrades to a silent video instead of failing).
    if audio_source.is_some() {
        cmd.args(["-map", "0:v:0", "-map", "1:a:0?", "-sn", "-dn"]);
    } else {
        cmd.args(["-map", "0:v:0", "-map", "0:a:0?", "-sn", "-dn"]);
    }
    // Video chain: keep the existing scale, append the lyrics burn-in when a
    // karaoke ASS file was generated for this session.
    let mut vf = "scale=-2:min(1080\\,ih)".to_string();
    if let Some(ass) = ass_path {
        // The ASS lives inside the output dir — the process cwd — so reference
        // it by file name only: an absolute Windows path would require
        // drive-colon and backslash escaping inside the filtergraph.
        let name = ass
            .file_name()
            .unwrap_or_else(|| ass.as_os_str())
            .to_string_lossy();
        vf.push_str(",ass=");
        vf.push_str(&escape_filter_token(&name));
    }
    cmd.arg("-vf").arg(&vf);
    cmd.args([
        "-r",
        "30",
        "-g",
        "60",
        "-sc_threshold",
        "0",
        "-c:a",
        "aac",
        "-b:a",
        "192k",
        "-ac",
        "2",
    ]);
    cmd.args(&encoder_args(&encoder));
    cmd.args([
        "-f",
        "hls",
        "-hls_time",
        "4",
        "-hls_list_size",
        "0",
        "-hls_flags",
        "independent_segments+temp_file",
        "-hls_segment_filename",
        "seg_%05d.ts",
        "index.m3u8",
    ]);
    cmd.stdout(Stdio::null()).stderr(Stdio::piped());
    Ok((cmd, encoder.to_string()))
}

/// Escape a token for use inside an ffmpeg filtergraph option.
///
/// Filter separators (`:`, `,`, `;`) plus bracket/quote characters are
/// backslash-escaped so the value is parsed as a single token. Spaces need no
/// escaping — the arg is passed as one argv element, and the filtergraph
/// parser only splits on those characters.
fn escape_filter_token(token: &str) -> String {
    let mut out = String::with_capacity(token.len() + 8);
    for ch in token.chars() {
        match ch {
            ':' | ',' | ';' | '[' | ']' | '\'' | '\\' => {
                out.push('\\');
                out.push(ch);
            }
            _ => out.push(ch),
        }
    }
    out
}

fn spawn_with_logging(mut cmd: tokio::process::Command) -> Result<Child, String> {
    let mut child = cmd
        .spawn()
        .map_err(|e| format!("ffmpeg spawn failed: {e}"))?;
    if let Some(stderr) = child.stderr.take() {
        tokio::spawn(async move {
            let mut lines = BufReader::new(stderr).lines();
            while let Ok(Some(line)) = lines.next_line().await {
                tracing::debug!("cast ffmpeg: {line}");
            }
        });
    }
    Ok(child)
}

// ---------------------------------------------------------------------------
// Transcoder
// ---------------------------------------------------------------------------

/// A running HLS transcode for one media token.
pub struct HlsTranscoder {
    pub dir: PathBuf,
    source: PathBuf,
    ffmpeg: PathBuf,
    /// Karaoke ASS file burned into the output (None = plain transcode).
    ass: Option<PathBuf>,
    /// Optional audio track replacing the video's own audio (accompaniment /
    /// separate audio source). Kept for seek-restarts.
    audio_source: Option<PathBuf>,
    child: Option<Child>,
}

impl HlsTranscoder {
    /// Spawn ffmpeg transcoding `source` into HLS output in `dir` (absolute).
    /// `ass_path` optionally points at an ASS file whose subtitles are
    /// rendered into the frames (persisted so seek restarts keep the burn).
    /// `audio_source` optionally replaces the video's own audio with another
    /// file's track (persisted so seek restarts keep the remap).
    /// Returns once the process is spawned; call [`Self::wait_ready`] before
    /// handing the playlist to the receiver.
    pub async fn start(
        ffmpeg: &Path,
        source: &str,
        dir: &Path,
        ass_path: Option<&Path>,
        audio_source: Option<&Path>,
    ) -> Result<Self, String> {
        tokio::fs::create_dir_all(dir)
            .await
            .map_err(|e| format!("hls dir create failed: {e}"))?;
        let (cmd, _encoder) =
            build_command(ffmpeg, source, dir, None, ass_path, audio_source).await?;
        let child = spawn_with_logging(cmd)?;
        Ok(Self {
            dir: dir.to_path_buf(),
            source: PathBuf::from(source),
            ffmpeg: ffmpeg.to_path_buf(),
            ass: ass_path.map(|p| p.to_path_buf()),
            audio_source: audio_source.map(|p| p.to_path_buf()),
            child: Some(child),
        })
    }

    /// Wait until the playlist and at least one complete segment exist.
    pub async fn wait_ready(&mut self, timeout: Duration) -> Result<(), String> {
        let deadline = tokio::time::Instant::now() + timeout;
        loop {
            if Self::has_segments(&self.dir).await {
                return Ok(());
            }
            if let Some(child) = self.child.as_mut() {
                if let Ok(Some(_)) = child.try_wait() {
                    return Err("ffmpeg exited before producing segments".to_string());
                }
            }
            if tokio::time::Instant::now() >= deadline {
                return Err("timed out waiting for transcode segments".to_string());
            }
            tokio::time::sleep(Duration::from_millis(200)).await;
        }
    }

    /// True when the playlist has real content (a positive segment duration)
    /// and at least one non-empty `seg_*.ts`. A finalized zero-duration
    /// segment (encoder that yielded no frames) is treated as no output.
    pub async fn has_segments(dir: &Path) -> bool {
        let Ok(playlist) = tokio::fs::read_to_string(dir.join("index.m3u8")).await else {
            return false;
        };
        if !playlist.contains("#EXTM3U") {
            return false;
        }
        if Self::generated_seconds(dir).await <= 0.0 {
            return false;
        }
        let Ok(mut rd) = tokio::fs::read_dir(dir).await else {
            return false;
        };
        while let Ok(Some(e)) = rd.next_entry().await {
            let name = e.file_name();
            let name = name.to_string_lossy();
            if name.starts_with("seg_") && name.ends_with(".ts") {
                // A finalized but empty segment (encoder that yielded zero
                // frames and exited "success") is not usable output.
                if e.metadata().await.map(|m| m.len()).unwrap_or(0) > 0 {
                    return true;
                }
            }
        }
        false
    }

    /// Sum of `EXTINF` durations in the playlist (transcoded seconds so far).
    pub async fn generated_seconds(dir: &Path) -> f64 {
        let Ok(text) = tokio::fs::read_to_string(dir.join("index.m3u8")).await else {
            return 0.0;
        };
        let mut total = 0.0;
        for line in text.lines() {
            if let Some(rest) = line.strip_prefix("#EXTINF:") {
                if let Ok(secs) = rest.split(',').next().unwrap_or("0").parse::<f64>() {
                    total += secs;
                }
            }
        }
        total
    }

    /// Seek the generated stream to `target_secs`.
    ///
    /// Backwards/within-window seeks need no action (segments are kept on
    /// disk and the receiver re-reads the playlist). Forward seeks beyond the
    /// generated window kill ffmpeg and restart it at the target time (fast
    /// input seek on a local file), rewriting the playlist.
    pub async fn seek_to(&mut self, target_secs: f64) -> Result<bool, String> {
        let generated = Self::generated_seconds(&self.dir).await;
        if target_secs <= generated + 8.0 {
            return Ok(false);
        }
        tracing::info!(
            "cast: hls seek to {target_secs:.0}s (generated {generated:.0}s) - restarting transcode"
        );

        // Stop the current ffmpeg and clear generated segments.
        if let Some(mut child) = self.child.take() {
            let _ = child.kill().await;
            let _ = child.wait().await;
        }
        if let Ok(mut rd) = tokio::fs::read_dir(&self.dir).await {
            while let Ok(Some(e)) = rd.next_entry().await {
                let name = e.file_name();
                let name = name.to_string_lossy();
                if name.starts_with("seg_") && name.ends_with(".ts") {
                    let _ = tokio::fs::remove_file(e.path()).await;
                }
            }
        }

        let (cmd, _encoder) = build_command(
            &self.ffmpeg,
            self.source.to_str().unwrap_or_default(),
            &self.dir,
            Some(target_secs),
            self.ass.as_deref(),
            self.audio_source.as_deref(),
        )
        .await?;
        let child = spawn_with_logging(cmd)?;
        self.child = Some(child);
        self.wait_ready(Duration::from_secs(20)).await?;
        Ok(true)
    }

    /// Stop ffmpeg; the caller removes the temp dir.
    pub async fn stop(&mut self) {
        if let Some(mut child) = self.child.take() {
            let _ = child.kill().await;
            let _ = child.wait().await;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Generate a tiny H.264 test clip with ffmpeg (skipped when unavailable).
    async fn make_test_clip(dir: &Path, ffmpeg: &Path) {
        make_test_clip_of_duration(dir, ffmpeg, 2).await;
    }

    /// Generate a tiny H.264 test clip with ffmpeg. `duration_secs` must be
    /// large enough for the test's seek targets (seeks beyond EOF produce a
    /// zero-duration dud playlist, which `has_segments` now rejects).
    async fn make_test_clip_of_duration(dir: &Path, ffmpeg: &Path, duration_secs: u32) {
        let src = dir.join("src.mp4");
        let st = tokio::process::Command::new(ffmpeg)
            .args([
                "-hide_banner",
                "-loglevel",
                "error",
                "-y",
                "-f",
                "lavfi",
                "-i",
                &format!("testsrc2=size=320x240:rate=30:duration={duration_secs}"),
                "-f",
                "lavfi",
                "-i",
                &format!("sine=frequency=440:duration={duration_secs}"),
                "-c:v",
                "libx264",
                "-preset",
                "ultrafast",
                "-c:a",
                "aac",
                "-shortest",
                "-movflags",
                "+faststart",
                "-pix_fmt",
                "yuv420p",
            ])
            .arg(&src)
            .status()
            .await
            .unwrap();
        assert!(st.success(), "test source generation failed");
    }

    #[tokio::test]
    async fn ffmpeg_override_is_honored() {
        let probe =
            std::env::temp_dir().join(format!("beadline_ffmpeg_probe_{}", std::process::id()));
        std::fs::write(&probe, b"x").unwrap();
        set_ffmpeg_path(Some(probe.to_string_lossy().into()));
        let found = find_ffmpeg();
        assert!(found.is_some());
        assert_eq!(found.unwrap(), probe);
        let _ = std::fs::remove_file(&probe);
    }

    #[tokio::test]
    async fn hls_transcode_end_to_end() {
        let Some(ffmpeg) = find_ffmpeg() else {
            eprintln!("ffmpeg not found; skipping");
            return;
        };

        let dir = std::env::temp_dir().join(format!("beadline_cast_tx_{}", std::process::id()));
        let _ = std::fs::create_dir_all(&dir);
        // 60 s clip: the seek restart below targets 30 s, which must lie
        // inside real content (a seek beyond EOF "succeeds" with a
        // zero-duration dud playlist, which `has_segments` now rejects).
        make_test_clip_of_duration(&dir, &ffmpeg, 60).await;

        // Karaoke ASS burned into the frames during the transcode. It must
        // live inside the hls dir (the process cwd) so the relative
        // `ass=lyrics.ass` filter reference resolves.
        let hls_dir = dir.join("hls");
        std::fs::create_dir_all(&hls_dir).unwrap();
        let ass = hls_dir.join("lyrics.ass");
        std::fs::write(
            &ass,
            "[Script Info]\nScriptType: v4.00+\nPlayResX: 640\nPlayResY: 360\n\
             \n[V4+ Styles]\nFormat: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n\
             Style: Main,Arial,36,&H0000FFFF,&H00FFFFFF,&H00000000,&H96000000,-1,0,0,0,100,100,0,0,1,2,1,2,10,10,30,1\n\
             \n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n\
             Dialogue: 0,0:00:00.00,0:00:02.00,Main,,0,0,0,,{\\k50}HELLO {\\k50}WORLD\n",
        )
        .unwrap();
        let mut tx = HlsTranscoder::start(
            &ffmpeg,
            dir.join("src.mp4").to_str().unwrap(),
            &hls_dir,
            Some(&ass),
            None,
        )
        .await
        .unwrap();
        tx.wait_ready(Duration::from_secs(30)).await.unwrap();
        assert!(HlsTranscoder::has_segments(&hls_dir).await);
        let playlist = tokio::fs::read_to_string(hls_dir.join("index.m3u8"))
            .await
            .unwrap();
        assert!(playlist.starts_with("#EXTM3U"));
        assert!(playlist.contains(".ts"));
        assert!(HlsTranscoder::generated_seconds(&hls_dir).await > 0.0);

        // Forward seek beyond generated window restarts and regenerates
        // (the restart must keep the ass filter and produce real output).
        let restarted = tx.seek_to(30.0).await.unwrap();
        assert!(restarted);
        tx.wait_ready(Duration::from_secs(30)).await.unwrap();
        assert!(HlsTranscoder::has_segments(&hls_dir).await);
        assert!(
            HlsTranscoder::generated_seconds(&hls_dir).await > 0.0,
            "the restarted transcode must produce segments with real duration"
        );

        tx.stop().await;
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn hls_transcode_remaps_audio_from_second_input() {
        let Some(ffmpeg) = find_ffmpeg() else {
            eprintln!("ffmpeg not found; skipping");
            return;
        };

        let dir = std::env::temp_dir().join(format!(
            "beadline_cast_tx_audio_{}_{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let _ = std::fs::create_dir_all(&dir);
        // 60 s video with its own audio track + a separate audio file (the
        // long duration leaves room for a beyond-window seek restart below).
        let src = dir.join("src.mp4");
        let st = tokio::process::Command::new(&ffmpeg)
            .args([
                "-hide_banner",
                "-loglevel",
                "error",
                "-y",
                "-f",
                "lavfi",
                "-i",
                "testsrc2=size=320x240:rate=30:duration=60",
                "-f",
                "lavfi",
                "-i",
                "sine=frequency=880:duration=60",
                "-c:v",
                "libx264",
                "-preset",
                "ultrafast",
                "-c:a",
                "aac",
                "-shortest",
                "-movflags",
                "+faststart",
                "-pix_fmt",
                "yuv420p",
            ])
            .arg(&src)
            .status()
            .await
            .unwrap();
        assert!(st.success(), "test source generation failed");
        // A second, different audio-only file (the "accompaniment").
        let accomp = dir.join("accomp.mp3");
        let st = tokio::process::Command::new(&ffmpeg)
            .args([
                "-hide_banner",
                "-loglevel",
                "error",
                "-y",
                "-f",
                "lavfi",
                "-i",
                "sine=frequency=440:duration=60",
                "-c:a",
                "libmp3lame",
                "-q:a",
                "9",
            ])
            .arg(&accomp)
            .status()
            .await
            .unwrap();
        assert!(st.success(), "accompaniment generation failed");

        let hls_dir = dir.join("hls");
        std::fs::create_dir_all(&hls_dir).unwrap();
        let mut tx = HlsTranscoder::start(
            &ffmpeg,
            src.to_str().unwrap(),
            &hls_dir,
            None,
            Some(&accomp),
        )
        .await
        .unwrap();
        tx.wait_ready(Duration::from_secs(30)).await.unwrap();
        assert!(HlsTranscoder::has_segments(&hls_dir).await);
        assert!(HlsTranscoder::generated_seconds(&hls_dir).await > 0.0);

        // A forward seek beyond the generated window must restart with the
        // audio remap still in place (the stored second input) and produce
        // real segments.
        let restarted = tx.seek_to(30.0).await.unwrap();
        assert!(restarted);
        tx.wait_ready(Duration::from_secs(30)).await.unwrap();
        assert!(HlsTranscoder::has_segments(&hls_dir).await);
        assert!(
            HlsTranscoder::generated_seconds(&hls_dir).await > 0.0,
            "the restarted remapped transcode must produce real segments"
        );

        tx.stop().await;
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn probe_codec_detects_h264() {
        let Some(ffmpeg) = find_ffmpeg() else {
            eprintln!("ffmpeg not found; skipping");
            return;
        };
        let dir = std::env::temp_dir().join(format!("beadline_cast_pr_{}", std::process::id()));
        let _ = std::fs::create_dir_all(&dir);
        make_test_clip(&dir, &ffmpeg).await;
        assert_eq!(
            probe_video_codec(&ffmpeg, dir.join("src.mp4").to_str().unwrap())
                .await
                .as_deref(),
            Some("h264")
        );
        assert!(needs_transcode("av1"));
        assert!(!needs_transcode("h264"));
        let _ = std::fs::remove_dir_all(&dir);
    }

    #[tokio::test]
    async fn has_segments_rejects_empty_segment() {
        let dir = std::env::temp_dir().join(format!(
            "beadline_cast_hs_{}_{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        std::fs::create_dir_all(&dir).unwrap();
        // Zero-duration playlist with a non-empty segment: the encoder
        // yielded no frames yet the muxer finalized a "segment".
        std::fs::write(dir.join("index.m3u8"), "#EXTM3U\n#EXTINF:0.0,\nseg_00000.ts\n").unwrap();
        std::fs::write(dir.join("seg_00000.ts"), vec![0u8; 188]).unwrap();
        assert!(
            !HlsTranscoder::has_segments(&dir).await,
            "a finalized zero-duration segment must not count as output"
        );
        std::fs::write(dir.join("index.m3u8"), "#EXTM3U\n#EXTINF:4.0,\nseg_00000.ts\n").unwrap();
        assert!(HlsTranscoder::has_segments(&dir).await);
        // Empty segment with a real duration is also rejected.
        std::fs::write(dir.join("seg_00000.ts"), b"").unwrap();
        assert!(!HlsTranscoder::has_segments(&dir).await);
        let _ = std::fs::remove_dir_all(&dir);
    }
}
