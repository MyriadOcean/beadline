#[flutter_rust_bridge::frb(sync)] // Synchronous mode for simplicity of the demo
pub fn greet(name: String) -> String {
    format!("Hello, {name}!")
}

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    // Default utilities - feel free to customize
    flutter_rust_bridge::setup_default_user_utils();

    // Install the app-wide `tracing` subscriber (stdout + rolling log file,
    // RUST_LOG override, logcat bridge on Android). Must run after
    // setup_default_user_utils() so the platform `log` logger is installed
    // first on Android/iOS.
    crate::logging::init_tracing();

    tracing::info!("beadline: Rust core initialized");
}
