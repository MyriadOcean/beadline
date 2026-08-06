//! Google Cast device discovery via mDNS (`_googlecast._tcp.local.`).
//!
//! Chromecast / Google TV / Android TV devices advertise themselves over
//! mDNS with TXT records: `fn` (friendly name), `id` (UUID), `md` (model),
//! `ic` (icon path) and more. We browse and resolve them into `CastDevice`
//! entries, extracting connection host + port for the Cast v2 TLS socket.

use std::collections::HashMap;
use std::net::Ipv4Addr;
use std::time::Duration;

use mdns_sd::{ResolvedService, ServiceDaemon, ServiceEvent};

use crate::state::CastDevice;

/// mDNS service type for Google Cast devices.
pub const CAST_SERVICE_TYPE: &str = "_googlecast._tcp.local.";

/// Browse for Cast devices for up to `timeout`, returning unique devices.
///
/// Runs in a blocking thread because mDNS resolution is socket bound; the
/// returned list is de-duplicated by device UUID.
pub async fn discover_devices(timeout: Duration) -> Result<Vec<CastDevice>, String> {
    tokio::task::spawn_blocking(move || discover_devices_blocking(timeout))
        .await
        .map_err(|e| format!("discovery task failed: {e}"))?
}

fn discover_devices_blocking(timeout: Duration) -> Result<Vec<CastDevice>, String> {
    tracing::info!("cast: browsing {CAST_SERVICE_TYPE} for {timeout:?}");
    let daemon = ServiceDaemon::new().map_err(|e| e.to_string())?;
    let receiver = daemon
        .browse(CAST_SERVICE_TYPE)
        .map_err(|e| e.to_string())?;

    let end = std::time::Instant::now() + timeout;
    let mut devices: HashMap<String, CastDevice> = HashMap::new();

    loop {
        let remaining = end.saturating_duration_since(std::time::Instant::now());
        if remaining.is_zero() {
            break;
        }
        match receiver.recv_timeout(remaining) {
            Ok(ServiceEvent::ServiceResolved(info)) => {
                if let Some(device) = service_info_to_device(&info) {
                    tracing::info!(
                        "cast: found device '{}' ({}) at {}:{}, uuid={}",
                        device.friendly_name,
                        device.model,
                        device.host,
                        device.port,
                        device.uuid
                    );
                    devices.insert(device.uuid.clone(), device);
                }
            }
            Ok(_) => continue, // SearchStarted / Found / Removed
            Err(_) => break,   // timeout or channel closed
        }
    }

    let _ = daemon.shutdown();
    tracing::info!(
        "cast: discovery finished, {} device(s) found",
        devices.len()
    );
    Ok(devices.into_values().collect())
}

/// Convert a resolved mDNS service into a `CastDevice`.
fn service_info_to_device(info: &ResolvedService) -> Option<CastDevice> {
    let host_v4 = info.get_addresses_v4().iter().next().copied();
    device_from_parts(info.get_fullname(), info.get_port(), host_v4, |key| {
        info.get_properties()
            .get(key)
            .map(|p| p.val_str().to_string())
    })
}

/// Parse the advertised records into a device, independent of the mDNS crate
/// so the logic is unit-testable without network traffic.
fn device_from_parts(
    fullname: &str,
    port: u16,
    host_v4: Option<Ipv4Addr>,
    get_prop: impl Fn(&str) -> Option<String>,
) -> Option<CastDevice> {
    let uuid = get_prop("id")?;
    if uuid.is_empty() {
        tracing::debug!("cast mDNS entry without id, ignoring: {fullname}");
        return None;
    }

    let friendly_name = get_prop("fn")
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| fullname.to_string());

    let model = get_prop("md")
        .filter(|s| !s.is_empty())
        .unwrap_or_else(|| "Google Cast".to_string());

    let host = host_v4?.to_string();

    Some(CastDevice {
        friendly_name,
        uuid,
        model,
        host,
        port,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::HashMap;

    fn props(entries: &[(&str, &str)]) -> HashMap<String, String> {
        entries
            .iter()
            .map(|(k, v)| (k.to_string(), v.to_string()))
            .collect()
    }

    #[test]
    fn parses_google_cast_txt_records() {
        // Set up the same TXT records a Chromecast advertises.
        let p = props(&[
            ("fn", "Living Room TV"),
            ("id", "9bf7b4d0a0123b4c5d6e7f8a90123"),
            ("md", "Chromecast"),
            ("rs", "0"),
            ("ic", "/setup/icon.png"),
            ("ve", "04"),
        ]);
        let device = device_from_parts(
            "Living Room TV._googlecast._tcp.local.",
            8009,
            Some("192.168.1.50".parse().unwrap()),
            |k| p.get(k).cloned(),
        )
        .unwrap();

        assert_eq!(device.friendly_name, "Living Room TV");
        assert_eq!(device.uuid, "9bf7b4d0a0123b4c5d6e7f8a90123");
        assert_eq!(device.model, "Chromecast");
        assert_eq!(device.host, "192.168.1.50");
        assert_eq!(device.port, 8009);
    }

    #[test]
    fn ignores_entries_without_uuid() {
        let p = props(&[("fn", "Unknown")]);
        assert!(device_from_parts(
            "Unknown._googlecast._tcp.local.",
            8009,
            Some("192.168.1.60".parse().unwrap()),
            |k| p.get(k).cloned()
        )
        .is_none());
    }

    #[test]
    fn requires_ipv4_address() {
        let p = props(&[("fn", "No IPv4"), ("id", "abc123")]);
        assert!(
            device_from_parts("No IPv4._googlecast._tcp.local.", 8009, None, |k| p
                .get(k)
                .cloned())
            .is_none()
        );
    }
}
