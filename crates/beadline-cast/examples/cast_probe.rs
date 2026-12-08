//! Throwaway probe: list Google Cast devices on the LAN via the production
//! mDNS discovery code.
//! Usage: `cargo run -p beadline-cast --example cast_probe`

use std::time::Duration;

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    println!("discovering cast devices for 8s...");
    let devices = beadline_cast::discovery::discover_devices(Duration::from_secs(8)).await?;
    if devices.is_empty() {
        println!("NO CAST DEVICES FOUND");
    } else {
        for d in &devices {
            println!(
                "FOUND: {} (id={}, host={}:{})",
                d.friendly_name, d.uuid, d.host, d.port
            );
        }
    }
    Ok(())
}
