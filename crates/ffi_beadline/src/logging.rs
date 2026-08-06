//! App-wide `tracing` subscriber.
//!
//! Channels, in order of usefulness for a Flutter desktop/mobile app:
//!
//! - **stdout** (fmt layer): visible in `flutter run` / terminal launches.
//! - **rolling log file** (tracing-appender): `%APPDATA%\beadline\logs\beadline.log`
//!   on Windows, `$XDG_DATA_HOME|~/.local/share/beadline/logs/beadline.log`
//!   elsewhere — this is the release-build channel. Skipped on Android
//!   (logcat is the canonical channel there).
//! - **logcat / oslog** (Android/iOS/macOS only) via a small bridge layer:
//!   forwards tracing events into the `log` crate, where
//!   `flutter_rust_bridge`'s platform loggers (installed by
//!   `setup_default_user_utils`) pick it up. On desktop the bridge is
//!   disabled — instead `LogTracer` bridges third-party `log` records into
//!   `tracing`. The two bridges must never run together (echo loop).
//!
//! Level filtering: `RUST_LOG` env var wins; otherwise `debug` in debug
//! builds and `info` in release builds.

use std::path::PathBuf;
use std::sync::OnceLock;

use tracing::Subscriber;
use tracing_appender::non_blocking::WorkerGuard;
use tracing_subscriber::prelude::*;
use tracing_subscriber::{fmt, EnvFilter};

#[cfg(any(target_os = "android", target_os = "ios", target_os = "macos"))]
use tracing::{Event, Level};

#[cfg(any(target_os = "android", target_os = "ios", target_os = "macos"))]
use tracing_subscriber::layer::{Context, Layer};

/// Keeps the non-blocking file writer thread alive for the app's lifetime.
static FILE_GUARD: OnceLock<WorkerGuard> = OnceLock::new();

/// Install the global subscriber. Safe to call multiple times (idempotent).
pub fn init_tracing() {
    let default_level = if cfg!(debug_assertions) {
        "debug"
    } else {
        "info"
    };
    let filter =
        EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new(default_level));

    // Desktop: bridge third-party `log` records (cast-sender, ...) into
    // `tracing`. Mobile: FRB has already installed a platform `log` logger
    // (logcat/oslog); there we bridge tracing events INTO `log` instead
    // (see `LogBridgeLayer` below). Never both — they would echo-loop.
    #[cfg(not(any(target_os = "android", target_os = "ios", target_os = "macos")))]
    let _ = tracing_log::LogTracer::init();

    let base = tracing_subscriber::registry()
        .with(filter)
        .with(fmt::layer().with_target(true));

    #[cfg(any(target_os = "android", target_os = "ios", target_os = "macos"))]
    let base = base.with(LogBridgeLayer::default());

    // Optional rolling file writer (the release-build channel; none on
    // Android where logcat serves that role).
    let subscriber: Box<dyn Subscriber + Send + Sync> = match file_writer() {
        Some(writer) => Box::new(base.with(fmt::Layer::new().with_writer(writer))),
        None => Box::new(base),
    };

    // set_global_default returns Err if a subscriber is already installed —
    // fine (idempotent).
    let _ = tracing::subscriber::set_global_default(subscriber);
}

/// Non-blocking writer for the rolling log file, if a suitable data
/// directory exists.
fn file_writer() -> Option<tracing_appender::non_blocking::NonBlocking> {
    let path = log_file_path()?;
    let dir = path.parent()?.to_path_buf();
    std::fs::create_dir_all(&dir).ok()?;
    let file_appender = tracing_appender::rolling::never(dir, "beadline.log");
    let (non_blocking, guard) = tracing_appender::non_blocking(file_appender);
    // Leak the guard intentionally: the worker thread must outlive main.
    let _ = FILE_GUARD.set(guard);
    Some(non_blocking)
}

/// Cross-platform log file location. Android has none (logcat instead).
fn log_file_path() -> Option<PathBuf> {
    #[cfg(target_os = "android")]
    {
        return None;
    }
    #[cfg(windows)]
    {
        let appdata = std::env::var("APPDATA").ok()?;
        return Some(
            PathBuf::from(appdata)
                .join("beadline")
                .join("logs")
                .join("beadline.log"),
        );
    }
    #[cfg(not(any(target_os = "android", windows)))]
    {
        let base = std::env::var("XDG_DATA_HOME").ok().or_else(|| {
            std::env::var("HOME")
                .ok()
                .map(|h| format!("{h}/.local/share"))
        })?;
        return Some(
            PathBuf::from(base)
                .join("beadline")
                .join("logs")
                .join("beadline.log"),
        );
    }
}

/// Forwards tracing events into the `log` crate so platform loggers
/// installed by `flutter_rust_bridge::setup_default_user_utils()`
/// (Android logcat, iOS/macOS oslog) receive them as well.
///
/// Desktop builds must NOT include this layer: `LogTracer` is installed
/// there instead, and the two together form an echo loop (bridge -> log ->
/// LogTracer -> tracing -> bridge -> ...).
#[cfg(any(target_os = "android", target_os = "ios", target_os = "macos"))]
#[derive(Default)]
struct LogBridgeLayer;

#[cfg(any(target_os = "android", target_os = "ios", target_os = "macos"))]
impl<S: Subscriber> Layer<S> for LogBridgeLayer {
    fn on_event(&self, event: &Event<'_>, _ctx: Context<'_, S>) {
        // `tracing-log` re-exports the `log` crate (`pub use log;`), so we
        // don't need a direct `log` dependency.
        use tracing_log::log;
        let meta = event.metadata();
        let level = match *meta.level() {
            Level::ERROR => log::Level::Error,
            Level::WARN => log::Level::Warn,
            Level::INFO => log::Level::Info,
            Level::DEBUG => log::Level::Debug,
            Level::TRACE => log::Level::Trace,
        };
        if !log::log_enabled!(target: meta.target(), level) {
            return;
        }

        // Capture the formatted message field (equivalent to the `{}`
        // argument of `tracing::info!(...)`).
        struct Message(String);
        impl tracing::field::Visit for Message {
            fn record_debug(&mut self, field: &tracing::field::Field, value: &dyn std::fmt::Debug) {
                if field.name() == "message" {
                    self.0 = format!("{value:?}");
                }
            }
        }
        let mut message = Message(String::new());
        event.record(&mut message);
        log::log!(target: meta.target(), level, "{}", message.0);
    }
}
