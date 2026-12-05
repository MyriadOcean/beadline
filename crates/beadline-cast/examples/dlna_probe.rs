//! Discover DLNA renderers on the LAN and optionally push a URL to one.
//!
//! This exists so reachability of a real 乐播投屏 / Bilibili TV / smart-TV
//! renderer can be proven from a laptop, without building the phone app.
//!
//! ```sh
//! # 1. What is on the network?
//! nix develop --command cargo run -q -p beadline-cast --example dlna_probe
//!
//! # 2. Point a renderer at something it can play.
//! nix develop --command cargo run -q -p beadline-cast --example dlna_probe -- \
//!     --control-url http://192.168.1.5:6000/ctl/AVTransport \
//!     --url http://192.168.1.2:8765/cast/media/tok --title "Test"
//!
//! # 3. Drive it.
//! nix develop --command cargo run -q -p beadline-cast --example dlna_probe -- \
//!     --control-url http://192.168.1.5:6000/ctl/AVTransport --position
//! ```

use std::time::Duration;

use beadline_cast::dlna::{
    build_didl_lite, upnp_class_for, AvTransport, DlnaDevice, AVTRANSPORT_SERVICE_TYPE,
};

fn arg_value<'a>(args: &'a [String], name: &str) -> Option<String> {
    args.iter()
        .position(|arg| arg == name)
        .and_then(|idx| args.get(idx + 1))
        .cloned()
}

fn has_flag(args: &[String], name: &str) -> bool {
    args.iter().any(|arg| arg == name)
}

fn print_usage() {
    eprintln!(
        "dlna_probe — discover and drive DLNA renderers\n\
         \n\
         options:\n\
         \x20 --timeout <secs>      SSDP scan window (default 4)\n\
         \x20 --control-url <url>   AVTransport control URL (from the listing)\n\
         \x20 --url <url>           media URL to push (needs --control-url)\n\
         \x20 --title <text>        DIDL-Lite title (default 'Beadline')\n\
         \x20 --content-type <mime> video/mp4 (default), audio/mpeg, …\n\
         \x20 --seek-ms <ms>        REL_TIME seek (works before or after Play)\n\
         \x20 --pause | --stop       transport commands\n\
         \x20 --position             print GetPositionInfo once\n\
         \x20 --transport            print GetTransportInfo once"
    );
}

#[tokio::main]
async fn main() {
    tracing_subscriber::fmt()
        .with_env_filter(
            tracing_subscriber::EnvFilter::try_from_default_env().unwrap_or_else(|_| "info".into()),
        )
        .init();

    let args: Vec<String> = std::env::args().skip(1).collect();
    if has_flag(&args, "--help") || has_flag(&args, "-h") {
        print_usage();
        return;
    }

    // ── Discovery ────────────────────────────────────────────────────────
    let control_url = arg_value(&args, "--control-url");
    if control_url.is_none() {
        let timeout_secs: f64 = arg_value(&args, "--timeout")
            .and_then(|v| v.parse().ok())
            .unwrap_or(4.0);
        match beadline_cast::dlna::discover_devices(Duration::from_secs_f64(timeout_secs)).await {
            Ok(devices) if devices.is_empty() => {
                eprintln!(
                    "no DLNA renderer answered in {timeout_secs}s.\n\
                     Is the TV on the same LAN, with casting/投屏 enabled?"
                );
            }
            Ok(devices) => print_devices(&devices),
            Err(e) => eprintln!("SSDP discovery failed: {e}"),
        }
        if control_url.is_none() {
            return;
        }
    }

    // ── Control ──────────────────────────────────────────────────────────
    let control_url = control_url.expect("checked above");
    let transport = AvTransport::new(control_url);

    if let Some(url) = arg_value(&args, "--url") {
        let title = arg_value(&args, "--title").unwrap_or_else(|| "Beadline".to_string());
        let content_type = arg_value(&args, "--content-type").unwrap_or_else(|| "video/mp4".into());
        let didl = build_didl_lite(
            &title,
            &url,
            &content_type,
            upnp_class_for(&content_type),
            None,
        );
        println!("SetAVTransportURI {url}");
        if let Err(e) = transport.set_uri(&url, &didl).await {
            eprintln!("SetAVTransportURI failed: {e}");
            return;
        }
        println!("Play");
        if let Err(e) = transport.play().await {
            eprintln!("Play failed: {e}");
            return;
        }
    }

    if let Some(position) = arg_value(&args, "--seek-ms").and_then(|v| v.parse::<i64>().ok()) {
        println!("Seek {}", beadline_cast::dlna::format_rel_time(position));
        if let Err(e) = transport.seek(position).await {
            eprintln!("Seek failed: {e}");
        }
    }

    if has_flag(&args, "--pause") {
        println!("Pause");
        if let Err(e) = transport.pause().await {
            eprintln!("Pause failed: {e}");
        }
    }

    if has_flag(&args, "--stop") {
        println!("Stop");
        if let Err(e) = transport.stop().await {
            eprintln!("Stop failed: {e}");
        }
    }

    if has_flag(&args, "--position") {
        match transport.get_position_info().await {
            Ok(info) => println!(
                "GetPositionInfo → track={} duration={}ms position={}ms uri={}",
                info.track, info.duration_ms, info.rel_time_ms, info.entry
            ),
            Err(e) => eprintln!("GetPositionInfo failed: {e}"),
        }
    }

    if has_flag(&args, "--transport") {
        match transport.get_transport_info().await {
            Ok(state) => println!("GetTransportInfo → {state}"),
            Err(e) => eprintln!("GetTransportInfo failed: {e}"),
        }
    }
}

fn print_devices(devices: &[DlnaDevice]) {
    println!("serviceType: {AVTRANSPORT_SERVICE_TYPE}");
    println!("{} DLNA renderer(s) found:\n", devices.len());
    for device in devices {
        println!("  {}", device.friendly_name);
        println!("    model     {}", device.model);
        println!("    host      {}:{}", device.host, device.port);
        println!("    udn       {}", device.udn);
        println!("    control   {}", device.control_url);
        println!();
    }
    println!("re-run with --control-url <control> to drive one of them");
}
