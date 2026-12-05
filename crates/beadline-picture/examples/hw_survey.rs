//! `hw_survey` — **diagnostic only, not a deliverable.**
//!
//! Thin shell around [`beadline_picture::hw_survey::run_survey`], which
//! carries the doc: it surfaces what the device's MediaCodec stack
//! discloses through the NDK for the two questions the hardware pipeline
//! (candidate F) hinges on — decoder output-layout disclosure and encoder
//! configure/Annex-B behaviour.
//!
//! Usage: `hw_survey --source <file.mp4> [--frames N] [--no-color-request]`
//! Android-only; on other targets it prints a notice and exits.

fn main() {
    let mut source: Option<String> = None;
    let mut frames: usize = 60;
    let mut color_request = true;
    let mut args = std::env::args().skip(1);
    while let Some(a) = args.next() {
        let mut val = |name: &str| {
            args.next().unwrap_or_else(|| {
                eprintln!("{name} needs a value");
                std::process::exit(2);
            })
        };
        match a.as_str() {
            "--source" => source = Some(val("--source")),
            "--frames" => frames = val("--frames").parse().unwrap_or(60),
            "--no-color-request" => color_request = false,
            "-h" | "--help" => {
                eprintln!("usage: hw_survey --source <file.mp4> [--frames N] [--no-color-request]");
                return;
            }
            other => {
                eprintln!("unknown flag {other}");
                std::process::exit(2);
            }
        }
    }
    let source = source.unwrap_or_else(|| {
        eprintln!("--source is required");
        std::process::exit(2);
    });

    #[cfg(not(target_os = "android"))]
    {
        let _ = (source, frames, color_request);
        eprintln!("hw_survey: android-only diagnostic (no MediaCodec on this target)");
    }

    #[cfg(target_os = "android")]
    {
        // Line-accurate streaming already happened on stderr via the
        // library's `say!`; the returned report is what the in-app entry
        // writes to its report file.
        let report = beadline_picture::hw_survey::run_survey(&source, frames, color_request);
        eprintln!("hw_survey: report is {} bytes", report.len());
    }
}
