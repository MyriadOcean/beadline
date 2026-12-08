//! Device discovery.
//!
//! DLNA only. Google Cast discovery (mDNS browsing of
//! `_googlecast._tcp.local.`) went with the Cast protocol itself: we can no
//! longer talk to those devices, so listing them would only put a picker
//! entry on screen that does nothing when tapped.
//!
//! SSDP, mDNS and the automatic subnet probe live in [`crate::dlna`] and
//! [`crate::mdns`]; this module is the thin façade the app calls, converting
//! `DlnaDevice` into the shared [`CastDevice`] shape and de-duplicating by
//! UUID (one renderer can answer more than one search).

use std::collections::HashMap;
use std::time::Duration;

use crate::state::CastDevice;

/// Browse for DLNA renderers for up to `timeout`.
pub async fn discover_devices(timeout: Duration) -> Result<Vec<CastDevice>, String> {
    let devices = crate::dlna::discover_devices(timeout).await?;
    Ok(dedupe(devices.into_iter().map(CastDevice::from).collect()))
}

/// Devices the passive SSDP listener has already seen, without touching the
/// network. Kept for callers that want to paint a picker before the browse
/// completes; [`discover_devices`] already returns the cache instantly.
pub fn cached_devices() -> Vec<CastDevice> {
    dedupe(
        crate::dlna::cached_devices()
            .into_iter()
            .map(CastDevice::from)
            .collect(),
    )
}

/// Forget the discovery cache so the next browse re-scans the network.
pub fn clear_cached_devices() {
    crate::dlna::clear_cached_devices();
}

/// Stop the passive SSDP/mDNS listeners and any scan still in flight.
///
/// The app calls this when the cast picker closes. The cache is kept, so the
/// next picker open paints instantly and refreshes in the background.
pub async fn stop_discovery() {
    crate::dlna::stop_discovery_listeners().await;
}

/// Debug-only: probe one host directly for a DLNA renderer, bypassing SSDP.
///
/// Not a product discovery path and not a substitute for automatic
/// discovery. It exists for local-renderer development and `adb reverse`,
/// where the phone cannot initiate traffic to the PC. Normal discovery must
/// find the TV without asking the user for an address; the release UI has
/// no field for this.
///
/// Accepts a bare host, `host:port`, or a full description URL — see
/// [`crate::dlna::probe_host`] for the exact shapes.
pub async fn probe_device(target: &str) -> Result<CastDevice, String> {
    let device = crate::dlna::probe_host(target).await?;
    Ok(CastDevice::from(device))
}

/// De-duplicate by UUID, keeping the first occurrence.
fn dedupe(devices: Vec<CastDevice>) -> Vec<CastDevice> {
    let mut seen: HashMap<String, CastDevice> = HashMap::new();
    for device in devices {
        seen.entry(device.uuid.clone()).or_insert(device);
    }
    seen.into_values().collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dlna(uuid: &str) -> CastDevice {
        CastDevice::dlna(
            "乐播投屏",
            uuid,
            "Android TV",
            "192.168.1.50",
            49152,
            Some("http://192.168.1.50:49152/description.xml"),
        )
    }

    #[test]
    fn dedupe_keeps_the_first_entry_for_a_uuid() {
        let mut first = dlna("shared");
        first.friendly_name = "Prefer me".into();

        let mut second = dlna("shared");
        second.friendly_name = "Skip me".into();

        let merged = dedupe(vec![first, dlna("other"), second]);
        assert_eq!(merged.len(), 2);
        let shared = merged
            .iter()
            .find(|device| device.uuid == "shared")
            .expect("shared uuid survives");
        assert_eq!(shared.friendly_name, "Prefer me");
    }
}
