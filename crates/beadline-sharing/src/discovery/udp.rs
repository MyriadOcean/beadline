use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};

use serde::{Deserialize, Serialize};
use tokio::net::UdpSocket;
use tokio::sync::RwLock;

/// UDP discovery port.
pub const DISCOVERY_PORT: u16 = 18521;

/// Broadcast interval (2 seconds).
pub const ADVERTISE_INTERVAL: Duration = Duration::from_secs(2);

/// Stale timeout for discovered servers.
pub const STALE_TIMEOUT: Duration = Duration::from_secs(15);

/// The UDP broadcast payload.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BroadcastPayload {
    #[serde(rename = "type")]
    pub msg_type: String,
    pub device_name: String,
    pub port: u16,
}

/// A discovered server.
#[derive(Debug, Clone, serde::Serialize, serde::Deserialize)]
pub struct DiscoveredServerInfo {
    pub device_name: String,
    pub host: String,
    pub port: u16,
}

/// Shared state for discovered servers — used by both the UDP listener
/// and the FRB `get_discovered_servers` function.
fn discovered_servers() -> &'static Arc<RwLock<HashMap<String, (DiscoveredServerInfo, Instant)>>> {
    static INSTANCE: OnceLock<Arc<RwLock<HashMap<String, (DiscoveredServerInfo, Instant)>>>> =
        OnceLock::new();
    INSTANCE.get_or_init(|| Arc::new(RwLock::new(HashMap::new())))
}

/// Run the advertise loop on all real network interfaces.
/// Call this in a spawned tokio task.
pub async fn run_advertise_loop(
    port: u16,
    device_name: String,
    mut stop_rx: tokio::sync::watch::Receiver<bool>,
) {
    let interfaces = local_ip_address::list_afinet_netifas().unwrap_or_default();

    let mut sockets = Vec::new();
    for (name, ip) in interfaces {
        let n = name.to_lowercase();
        if n.contains("vmware")
            || n.contains("vmnet")
            || n.contains("hyperv")
            || n.contains("vethernet")
            || n.contains("docker")
            || n.contains("wsl")
            || n.contains("virtual")
            || n.contains("vpn")
            || n.contains("tunnel")
            || n.contains("loopback")
            || n.contains("hamachi")
        {
            continue;
        }
        if let Ok(socket) = UdpSocket::bind(SocketAddr::new(ip, 0)).await {
            socket.set_broadcast(true).ok();
            sockets.push(socket);
        }
    }

    if sockets.is_empty() {
        if let Ok(socket) = UdpSocket::bind("0.0.0.0:0").await {
            socket.set_broadcast(true).ok();
            sockets.push(socket);
        }
    }

    let payload = BroadcastPayload {
        msg_type: "beadline_advertise".into(),
        device_name,
        port,
    };
    let data = serde_json::to_vec(&payload).unwrap_or_default();

    let mut interval = tokio::time::interval(ADVERTISE_INTERVAL);
    loop {
        tokio::select! {
            _ = interval.tick() => {
                for sock in &sockets {
                    let _ = sock.send_to(&data, "255.255.255.255:18521").await;
                    if let Ok(local_addr) = sock.local_addr() {
                        if let std::net::IpAddr::V4(ip) = local_addr.ip() {
                            let o = ip.octets();
                            let bcast = format!("{}.{}.{}.255:18521", o[0], o[1], o[2]);
                            let _ = sock.send_to(&data, &bcast).await;
                        }
                    }
                }
            }
            _ = stop_rx.changed() => {
                break;
            }
        }
    }
}

/// Run the discovery listener loop.
/// Call this in a spawned tokio task.
pub async fn run_discover_loop(
    advertise_port: u16,
    advertise_name: String,
    mut stop_rx: tokio::sync::watch::Receiver<bool>,
) {
    let socket = match UdpSocket::bind("0.0.0.0:18521").await {
        Ok(s) => s,
        Err(e) => {
            tracing::error!("Failed to bind discovery socket: {}", e);
            return;
        }
    };
    socket.set_broadcast(true).ok();
    tracing::info!("Discovery listener started on 0.0.0.0:18521");

    let mut buf = vec![0u8; 4096];
    let mut cleanup_interval = tokio::time::interval(STALE_TIMEOUT);

    loop {
        tokio::select! {
            result = socket.recv_from(&mut buf) => {
                match result {
                    Ok((len, addr)) => {
                        tracing::debug!("Discovery: received {} bytes from {}", len, addr);
                        process_datagram(&buf[..len], addr, advertise_port, &advertise_name).await;
                    }
                    Err(e) => {
                        tracing::warn!("Discovery recv error: {}", e);
                    }
                }
            }
            _ = cleanup_interval.tick() => {
                cleanup_stale().await;
            }
            _ = stop_rx.changed() => {
                tracing::info!("Discovery listener stopped");
                break;
            }
        }
    }
}

async fn process_datagram(
    data: &[u8],
    sender_addr: SocketAddr,
    advertise_port: u16,
    advertise_name: &str,
) {
    let payload: BroadcastPayload = match serde_json::from_slice(data) {
        Ok(p) => p,
        Err(_) => return,
    };
    if payload.msg_type != "beadline_advertise" {
        return;
    }
    if payload.port == advertise_port && payload.device_name == advertise_name {
        return;
    }

    let host = sender_addr.ip().to_string();
    let key = format!("{}:{}", host, payload.port);

    let info = DiscoveredServerInfo {
        device_name: payload.device_name,
        host,
        port: payload.port,
    };

    discovered_servers()
        .write()
        .await
        .insert(key, (info, Instant::now()));
}

async fn cleanup_stale() {
    let now = Instant::now();
    discovered_servers()
        .write()
        .await
        .retain(|_, (_, last_seen)| now.duration_since(*last_seen) < STALE_TIMEOUT);
}

/// Get the current list of discovered servers (non-stale).
pub async fn get_discovered_servers() -> Vec<DiscoveredServerInfo> {
    let servers = discovered_servers().read().await;
    let now = Instant::now();
    servers
        .values()
        .filter(|(_, last_seen)| now.duration_since(*last_seen) < STALE_TIMEOUT)
        .map(|(info, _)| info.clone())
        .collect()
}
