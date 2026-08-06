//! Throwaway smoke test: run the production transcode path against a real AV1
//! file under `E:\Inbox` (found by name, avoiding shell encoding issues with
//! the Chinese paths).
//!
//! Usage: `cargo run -p beadline-cast --example hls_smoke`

use std::path::{Path, PathBuf};
use std::time::Duration;

use beadline_cast::transcode::{find_ffmpeg, needs_transcode, probe_video_codec, HlsTranscoder};

fn find_av1_file(root: &Path, depth: usize) -> Option<PathBuf> {
    if depth > 5 {
        return None;
    }
    let Ok(entries) = std::fs::read_dir(root) else {
        return None;
    };
    let mut best: Option<PathBuf> = None;
    let mut best_is_4k = false;
    for entry in entries.flatten() {
        let path = entry.path();
        let name = path.file_name().and_then(|n| n.to_str()).unwrap_or("");
        if name == "broken" || name == "recycle" || name == "System Volume Information" {
            continue;
        }
        if path.is_dir() {
            if let Some(found) = find_av1_file(&path, depth + 1) {
                let is_4k = found
                    .file_name()
                    .and_then(|n| n.to_str())
                    .map(|n| n.contains("4K"))
                    .unwrap_or(false);
                if is_4k && !best_is_4k {
                    best = Some(found);
                    best_is_4k = true;
                } else if best.is_none() {
                    best = Some(found);
                }
            }
        } else if name.contains("AV1") && name.ends_with(".mp4") {
            if name.contains("4K") && !best_is_4k {
                best = Some(path);
                best_is_4k = true;
            } else if best.is_none() {
                best = Some(path);
            }
        }
    }
    best
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env()
                .unwrap_or_else(|_| "beadline_cast=info".into()),
        )
        .init();

    let ffmpeg = find_ffmpeg().expect("ffmpeg not found");
    println!("ffmpeg: {}", ffmpeg.display());

    let src = find_av1_file(Path::new("E:\\Inbox"), 0).expect("no AV1 mp4 under E:\\Inbox");
    println!("source: {}", src.display());

    // Raw probe: capture ffmpeg stderr to a UTF-8 file for accurate diagnosis.
    let out = tokio::process::Command::new(&ffmpeg)
        .args(["-hide_banner", "-i"])
        .arg(src.to_str().unwrap())
        .output()
        .await?;
    let stderr = String::from_utf8_lossy(&out.stderr).to_string();
    let _ = std::fs::write(
        "C:\\Users\\zerowin\\AppData\\Local\\Temp\\opencode\\raw_probe.txt",
        &stderr,
    );
    println!("raw probe exit: {:?}", out.status.code());
    let stream_line = stderr
        .lines()
        .find(|l| l.contains("Video:"))
        .unwrap_or("(no video stream line)");
    println!("video line: {stream_line}");
    if stderr.contains("No such file") {
        println!("!!! ffmpeg could not open the file (path encoding issue?)");
        return Ok(());
    }

    let codec = probe_video_codec(&ffmpeg, src.to_str().unwrap())
        .await
        .expect("probe failed");
    println!(
        "probed codec: {codec} -> needs_transcode: {}",
        needs_transcode(&codec)
    );

    let dir = std::env::temp_dir().join("beadline_cast_smoke");
    let _ = std::fs::remove_dir_all(&dir);
    let mut tx = HlsTranscoder::start(&ffmpeg, src.to_str().unwrap(), &dir, None, None).await?;
    tx.wait_ready(Duration::from_secs(60)).await?;
    tokio::time::sleep(Duration::from_secs(10)).await;
    let secs = HlsTranscoder::generated_seconds(&dir).await;
    println!(
        "after 10s wall clock: {secs:.0}s of media generated ({:.1}x realtime)",
        secs / 10.0
    );

    // Forward seek beyond the window: restart on the real file.
    let restarted = tx.seek_to(150.0).await?;
    println!("seek_to(150) restarted: {restarted}");
    let secs2 = HlsTranscoder::generated_seconds(&dir).await;
    println!("window after restart: {secs2:.0}s");

    tx.stop().await;
    let _ = std::fs::remove_dir_all(&dir);
    println!("SMOKE OK");
    Ok(())
}
