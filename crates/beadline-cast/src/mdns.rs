//! Minimal mDNS/DNS-SD browser for casting receivers.
//!
//! SSDP is not the only way a TV announces itself. 乐播 and several Android-TV
//! vendors publish `_leboremote._tcp` (and related casting services) over
//! mDNS. On a network that filters SSDP this is often the only advertisement
//! that reaches the phone. We listen on UDP 5353, ask for the known service
//! types, resolve `PTR`/`SRV`/`TXT`/`A` records, and hand each IPv4 host to
//! the DLNA description probe. A host that does not expose `AVTransport` is
//! simply ignored.
//!
//! This is deliberately not a general mDNS resolver: no advertising, no
//! IPv6, no cache maintenance beyond what one discovery session needs.

use std::collections::{HashMap, HashSet};
use std::net::{Ipv4Addr, SocketAddr};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use socket2::{Domain, Protocol, Socket, Type};
use tokio::net::UdpSocket;
use tokio::time::timeout;
use tracing::{debug, info, warn};

const MDNS_PORT: u16 = 5353;
const MDNS_MULTICAST: Ipv4Addr = Ipv4Addr::new(224, 0, 0, 251);
const MDNS_TTL: u32 = 255;
const QUERY_INTERVAL: Duration = Duration::from_millis(400);
const HOST_PROBE_COOLDOWN: Duration = Duration::from_secs(60);
const HOST_PROBE_TIMEOUT: Duration = Duration::from_secs(3);
const STATE_RETENTION: Duration = Duration::from_secs(600);

/// Casting service types that can front a DLNA renderer.
///
/// `_leboremote` is 乐播's remote service; `_lelink` is its private control
/// service. The rest are vendor casting services that commonly coexist with
/// DLNA on the same TV. The DLNA probe, not the service name, is what decides
/// whether the device is usable.
const SERVICE_TYPES: &[&str] = &[
    "_leboremote._tcp.local.",
    "_lelink._tcp.local.",
    "_lyra-mdns._tcp.local.",
    "_airkan._tcp.local.",
    "_mi-connect._tcp.local.",
    "_airplay._tcp.local.",
];

/// A casting service resolved to an IPv4 host.
#[derive(Debug, Clone, PartialEq, Eq)]
struct MdnsHost {
    host: Ipv4Addr,
    port: u16,
    instance: String,
    service: String,
    txt: HashMap<String, String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct SrvRecord {
    port: u16,
    target: String,
}

/// Records accumulated across packets. mDNS commonly sends the `PTR` in one
/// packet and the `SRV`/`TXT`/`A` in another (or in the additional section),
/// so resolution cannot be per-datagram.
#[derive(Default)]
struct MdnsState {
    ptr: HashMap<String, Vec<String>>,
    srv: HashMap<String, SrvRecord>,
    txt: HashMap<String, HashMap<String, String>>,
    a: HashMap<String, Ipv4Addr>,
    probed: HashMap<Ipv4Addr, Instant>,
}

impl MdnsState {
    /// Apply one DNS packet and return hosts that became resolvable.
    fn ingest(&mut self, packet: &[u8]) -> Vec<MdnsHost> {
        let Some(records) = parse_dns_packet(packet) else {
            return Vec::new();
        };

        for record in records {
            match record.rdata {
                DnsRdata::Ptr(target) => self
                    .ptr
                    .entry(record.name)
                    .or_default()
                    .push(normalize_name(&target)),
                DnsRdata::Srv { port, target } => {
                    self.srv.insert(
                        record.name,
                        SrvRecord {
                            port,
                            target: normalize_name(&target),
                        },
                    );
                }
                DnsRdata::Txt(txt) => {
                    self.txt.insert(record.name, txt);
                }
                DnsRdata::A(ip) => {
                    self.a.insert(record.name, ip);
                }
                DnsRdata::Other => {}
            }
        }

        let now = Instant::now();
        self.probed
            .retain(|_, at| now.duration_since(*at) < STATE_RETENTION);

        let mut out = Vec::new();
        let mut seen_instances = HashSet::new();
        for service in SERVICE_TYPES {
            let service = normalize_name(service);
            let mut instances = self.ptr.get(&service).cloned().unwrap_or_default();
            // A response may carry SRV without a PTR (known-answer suppression).
            for name in self.srv.keys() {
                if name.ends_with(&format!(".{service}")) {
                    instances.push(name.clone());
                }
            }
            for instance in instances {
                if !seen_instances.insert(instance.clone()) {
                    continue;
                }
                let Some(srv) = self.srv.get(&instance) else {
                    continue;
                };
                let Some(ip) = self.a.get(&srv.target).copied() else {
                    continue;
                };
                if self
                    .probed
                    .get(&ip)
                    .is_some_and(|at| now.duration_since(*at) < HOST_PROBE_COOLDOWN)
                {
                    continue;
                }
                self.probed.insert(ip, now);
                let txt = self.txt.get(&instance).cloned().unwrap_or_default();
                out.push(MdnsHost {
                    host: ip,
                    port: srv.port,
                    instance,
                    service: service.clone(),
                    txt,
                });
            }
        }
        out
    }
}

fn mdns_state() -> &'static Mutex<MdnsState> {
    static STATE: OnceLock<Mutex<MdnsState>> = OnceLock::new();
    STATE.get_or_init(|| Mutex::new(MdnsState::default()))
}

/// The passive mDNS tasks and sockets for the current picker session.
struct MdnsListener {
    tasks: Vec<tokio::task::JoinHandle<()>>,
    sockets: Vec<Arc<UdpSocket>>,
}

fn listener_state() -> &'static Mutex<Option<MdnsListener>> {
    static LISTENER: OnceLock<Mutex<Option<MdnsListener>>> = OnceLock::new();
    LISTENER.get_or_init(|| Mutex::new(None))
}

fn listener_sockets() -> Vec<Arc<UdpSocket>> {
    listener_state()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .as_ref()
        .map(|listener| listener.sockets.clone())
        .unwrap_or_default()
}

/// Start the passive mDNS listener for the current picker session.
///
/// The active flag is checked while holding the listener lock so a concurrent
/// picker close cannot be raced by a late start.
pub(crate) async fn ensure_listener() {
    let mut listener = listener_state().lock().unwrap_or_else(|e| e.into_inner());
    if !crate::dlna::discovery_is_active() || listener.is_some() {
        return;
    }
    let mut sockets = Vec::new();
    for ip in crate::dlna::local_ipv4_interfaces() {
        match bind_mdns_socket(ip) {
            Ok(socket) => sockets.push(Arc::new(socket)),
            Err(e) => debug!("mdns: bind on {ip}:{MDNS_PORT} failed: {e}"),
        }
    }
    if let Ok(socket) = bind_mdns_socket(Ipv4Addr::UNSPECIFIED) {
        sockets.push(Arc::new(socket));
    }

    let count = sockets.len();
    let tasks = sockets
        .iter()
        .map(|socket| tokio::spawn(run_listener(socket.clone())))
        .collect();
    *listener = Some(MdnsListener { tasks, sockets });
    if count == 0 {
        warn!("mdns: could not bind UDP {MDNS_PORT}; using unicast query fallback");
    } else {
        info!("mdns: passive listener started on {count} socket(s)");
    }
}

pub(crate) async fn stop_listener() {
    let listener = listener_state()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .take();
    if let Some(listener) = listener {
        for task in listener.tasks {
            task.abort();
            // Await the abort so UDP 5353 is free before a later picker open.
            let _ = task.await;
        }
    }
}

fn bind_mdns_socket(ip: Ipv4Addr) -> std::io::Result<UdpSocket> {
    let socket = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
    socket.set_reuse_address(true)?;
    #[cfg(unix)]
    socket.set_reuse_port(true).ok();
    socket.bind(&SocketAddr::from((ip, MDNS_PORT)).into())?;

    if ip.is_unspecified() {
        let _ = socket.join_multicast_v4(&MDNS_MULTICAST, &Ipv4Addr::UNSPECIFIED);
    } else if let Err(e) = socket.join_multicast_v4(&MDNS_MULTICAST, &ip) {
        debug!("mdns: multicast join on {ip} failed: {e}");
    }
    socket.set_multicast_ttl_v4(MDNS_TTL)?;
    socket.set_multicast_loop_v4(false).ok();
    socket.set_nonblocking(true)?;
    UdpSocket::from_std(socket.into())
}

async fn run_listener(socket: Arc<UdpSocket>) {
    let mut buf = vec![0u8; 9000];
    loop {
        match socket.recv_from(&mut buf).await {
            Ok((len, _from)) => handle_datagram(&buf[..len]),
            Err(e) => {
                warn!("mdns: listener recv error: {e}");
                tokio::time::sleep(Duration::from_secs(1)).await;
            }
        }
    }
}

fn handle_datagram(data: &[u8]) {
    let hosts = {
        let mut state = mdns_state().lock().unwrap_or_else(|e| e.into_inner());
        state.ingest(data)
    };
    for host in hosts {
        info!(
            "mdns: '{}' at {}:{} ({}) lelinkport={:?}",
            host.instance,
            host.host,
            host.port,
            host.service,
            host.txt.get("lelinkport")
        );
        tokio::spawn(async move {
            if !crate::dlna::discovery_is_active() {
                return;
            }
            if crate::dlna::probe_and_cache_host_with_timeout(
                &host.host.to_string(),
                HOST_PROBE_TIMEOUT,
            )
            .await
            .is_none()
            {
                debug!(
                    "mdns: {}:{} did not expose a DLNA description",
                    host.host, host.port
                );
            }
        });
    }
}

/// Ask for the known casting services.
///
/// With a 5353 listener the normal multicast query is enough. When binding
/// 5353 failed (another app owns it without `SO_REUSEPORT`), an ephemeral
/// socket asks for a unicast response (`QU` bit) instead.
pub(crate) async fn scan(scan_timeout: Duration) {
    if !crate::dlna::discovery_is_active() {
        return;
    }
    ensure_listener().await;
    let sockets = listener_sockets();
    if sockets.is_empty() {
        ephemeral_browse(scan_timeout.min(Duration::from_secs(4))).await;
        return;
    }

    for delay in [Duration::ZERO, QUERY_INTERVAL, QUERY_INTERVAL] {
        if !crate::dlna::discovery_is_active() {
            return;
        }
        if !delay.is_zero() {
            tokio::time::sleep(delay).await;
        }
        send_queries(false).await;
    }
}

async fn send_queries(unicast_response: bool) {
    let packet = build_query(unicast_response);
    for socket in listener_sockets() {
        if let Err(e) = socket.send_to(&packet, (MDNS_MULTICAST, MDNS_PORT)).await {
            debug!("mdns: query send failed: {e}");
        }
    }
}

async fn ephemeral_browse(scan_timeout: Duration) {
    let socket = match bind_ephemeral_socket() {
        Ok(socket) => socket,
        Err(e) => {
            debug!("mdns: ephemeral socket bind failed: {e}");
            return;
        }
    };
    let packet = build_query(true);
    let deadline = Instant::now() + scan_timeout;
    let mut next_query = Instant::now();
    let mut buf = vec![0u8; 9000];

    while Instant::now() < deadline {
        if !crate::dlna::discovery_is_active() {
            return;
        }
        if Instant::now() >= next_query {
            if let Err(e) = socket.send_to(&packet, (MDNS_MULTICAST, MDNS_PORT)).await {
                debug!("mdns: ephemeral query send failed: {e}");
                return;
            }
            next_query = Instant::now() + QUERY_INTERVAL;
        }
        let remaining = deadline.saturating_duration_since(Instant::now());
        match timeout(
            remaining.min(Duration::from_millis(200)),
            socket.recv_from(&mut buf),
        )
        .await
        {
            Ok(Ok((len, _from))) => handle_datagram(&buf[..len]),
            Ok(Err(e)) => {
                debug!("mdns: ephemeral recv error: {e}");
                return;
            }
            Err(_) => {}
        }
    }
}

fn bind_ephemeral_socket() -> std::io::Result<UdpSocket> {
    let socket = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
    socket.set_reuse_address(true)?;
    socket.bind(&SocketAddr::from((Ipv4Addr::UNSPECIFIED, 0)).into())?;
    socket.set_multicast_ttl_v4(MDNS_TTL)?;
    socket.set_nonblocking(true)?;
    UdpSocket::from_std(socket.into())
}

/// Clear resolver state so Search Again re-probes the network.
pub(crate) fn reset() {
    *mdns_state().lock().unwrap_or_else(|e| e.into_inner()) = MdnsState::default();
}

// ---------------------------------------------------------------------------
// DNS packet parsing
// ---------------------------------------------------------------------------

#[derive(Debug, PartialEq, Eq)]
enum DnsRdata {
    Ptr(String),
    Srv { port: u16, target: String },
    Txt(HashMap<String, String>),
    A(Ipv4Addr),
    Other,
}

#[derive(Debug, PartialEq, Eq)]
struct DnsRecord {
    name: String,
    rdata: DnsRdata,
}

fn parse_dns_packet(data: &[u8]) -> Option<Vec<DnsRecord>> {
    if data.len() < 12 {
        return None;
    }
    let qdcount = u16::from_be_bytes([data[4], data[5]]) as usize;
    let ancount = u16::from_be_bytes([data[6], data[7]]) as usize;
    let nscount = u16::from_be_bytes([data[8], data[9]]) as usize;
    let arcount = u16::from_be_bytes([data[10], data[11]]) as usize;

    let mut pos = 12;
    for _ in 0..qdcount {
        read_name(data, &mut pos)?;
        if pos + 4 > data.len() {
            return None;
        }
        pos += 4;
    }

    let total = ancount.checked_add(nscount)?.checked_add(arcount)?;
    let mut records = Vec::with_capacity(total.min(64));
    for _ in 0..total {
        let name = read_name(data, &mut pos)?;
        if pos + 10 > data.len() {
            return None;
        }
        let rtype = u16::from_be_bytes([data[pos], data[pos + 1]]);
        let class = u16::from_be_bytes([data[pos + 2], data[pos + 3]]);
        let rdlength = u16::from_be_bytes([data[pos + 8], data[pos + 9]]) as usize;
        pos += 10;
        if pos + rdlength > data.len() {
            return None;
        }
        let rdata = parse_rdata(data, pos, &data[pos..pos + rdlength], rtype, class)?;
        pos += rdlength;
        records.push(DnsRecord {
            name: normalize_name(&name),
            rdata,
        });
    }
    Some(records)
}

fn parse_rdata(
    packet: &[u8],
    rdata_start: usize,
    rdata: &[u8],
    rtype: u16,
    class: u16,
) -> Option<DnsRdata> {
    // Cache-flush is the top bit; the rest must still be class IN.
    if class & 0x7fff != 1 {
        return Some(DnsRdata::Other);
    }
    match rtype {
        1 if rdata.len() == 4 => Some(DnsRdata::A(Ipv4Addr::new(
            rdata[0], rdata[1], rdata[2], rdata[3],
        ))),
        12 => {
            let mut pos = rdata_start;
            let target = read_name(packet, &mut pos)?;
            Some(DnsRdata::Ptr(target))
        }
        16 => {
            let mut txt = HashMap::new();
            let mut i = 0;
            while i < rdata.len() {
                let len = rdata[i] as usize;
                i += 1;
                if i + len > rdata.len() {
                    break;
                }
                let text = String::from_utf8_lossy(&rdata[i..i + len]);
                if let Some((key, value)) = text.split_once('=') {
                    txt.insert(key.to_ascii_lowercase(), value.to_string());
                } else if !text.is_empty() {
                    txt.insert(text.to_ascii_lowercase(), String::new());
                }
                i += len;
            }
            Some(DnsRdata::Txt(txt))
        }
        33 => {
            if rdata.len() < 6 {
                return None;
            }
            let port = u16::from_be_bytes([rdata[4], rdata[5]]);
            let mut pos = rdata_start + 6;
            let target = read_name(packet, &mut pos)?;
            Some(DnsRdata::Srv { port, target })
        }
        _ => Some(DnsRdata::Other),
    }
}

/// Read a possibly-compressed DNS name and advance `offset` past it.
fn read_name(data: &[u8], offset: &mut usize) -> Option<String> {
    let mut pos = *offset;
    let mut labels = Vec::new();
    let mut jumped = false;
    let mut jumps = 0usize;

    loop {
        if pos >= data.len() {
            return None;
        }
        let len = data[pos];
        if len & 0xc0 == 0xc0 {
            if pos + 1 >= data.len() {
                return None;
            }
            let target = (((len & 0x3f) as usize) << 8) | data[pos + 1] as usize;
            if !jumped {
                *offset = pos + 2;
            }
            pos = target;
            jumped = true;
            jumps += 1;
            if jumps > 32 {
                return None;
            }
            continue;
        }
        if len & 0xc0 != 0 {
            return None;
        }
        pos += 1;
        if len == 0 {
            break;
        }
        let end = pos + len as usize;
        if end > data.len() {
            return None;
        }
        labels.push(String::from_utf8_lossy(&data[pos..end]).into_owned());
        pos = end;
    }

    if !jumped {
        *offset = pos;
    }
    Some(if labels.is_empty() {
        ".".to_string()
    } else {
        format!("{}.", labels.join("."))
    })
}

fn normalize_name(name: &str) -> String {
    let mut name = name.trim().to_ascii_lowercase();
    if name.is_empty() {
        return ".".to_string();
    }
    if !name.ends_with('.') {
        name.push('.');
    }
    name
}

fn build_query(unicast_response: bool) -> Vec<u8> {
    let mut packet = Vec::with_capacity(12 + SERVICE_TYPES.len() * 40);
    packet.extend_from_slice(&0u16.to_be_bytes()); // ID
    packet.extend_from_slice(&0u16.to_be_bytes()); // flags
    packet.extend_from_slice(&(SERVICE_TYPES.len() as u16).to_be_bytes());
    packet.extend_from_slice(&0u16.to_be_bytes()); // ANCOUNT
    packet.extend_from_slice(&0u16.to_be_bytes()); // NSCOUNT
    packet.extend_from_slice(&0u16.to_be_bytes()); // ARCOUNT

    for service in SERVICE_TYPES {
        packet.extend_from_slice(&encode_name(service));
        packet.extend_from_slice(&12u16.to_be_bytes()); // PTR
        let qclass = if unicast_response { 0x8001u16 } else { 1u16 };
        packet.extend_from_slice(&qclass.to_be_bytes());
    }
    packet
}

fn encode_name(name: &str) -> Vec<u8> {
    let mut out = Vec::new();
    for label in name.split('.').filter(|label| !label.is_empty()) {
        let bytes = label.as_bytes();
        let len = bytes.len().min(63);
        out.push(len as u8);
        out.extend_from_slice(&bytes[..len]);
    }
    out.push(0);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dns_name(name: &str) -> Vec<u8> {
        encode_name(name)
    }

    fn record(name: &str, rtype: u16, rdata: &[u8]) -> Vec<u8> {
        let mut out = dns_name(name);
        out.extend_from_slice(&rtype.to_be_bytes());
        out.extend_from_slice(&1u16.to_be_bytes()); // IN
        out.extend_from_slice(&120u32.to_be_bytes()); // TTL
        out.extend_from_slice(&(rdata.len() as u16).to_be_bytes());
        out.extend_from_slice(rdata);
        out
    }

    fn packet(records: &[Vec<u8>]) -> Vec<u8> {
        let mut out = Vec::new();
        out.extend_from_slice(&0u16.to_be_bytes());
        out.extend_from_slice(&0u16.to_be_bytes());
        out.extend_from_slice(&0u16.to_be_bytes());
        out.extend_from_slice(&(records.len() as u16).to_be_bytes());
        out.extend_from_slice(&0u16.to_be_bytes());
        out.extend_from_slice(&0u16.to_be_bytes());
        for record in records {
            out.extend_from_slice(record);
        }
        out
    }

    fn srv_rdata(port: u16, target: &str) -> Vec<u8> {
        let mut out = Vec::new();
        out.extend_from_slice(&0u16.to_be_bytes());
        out.extend_from_slice(&0u16.to_be_bytes());
        out.extend_from_slice(&port.to_be_bytes());
        out.extend_from_slice(&dns_name(target));
        out
    }

    fn txt_rdata(entries: &[&str]) -> Vec<u8> {
        let mut out = Vec::new();
        for entry in entries {
            out.push(entry.len() as u8);
            out.extend_from_slice(entry.as_bytes());
        }
        out
    }

    #[test]
    fn parses_ptr_srv_txt_and_a_into_a_host() {
        let service = "_leboremote._tcp.local.";
        let instance = format!("TV.{service}");
        let data = packet(&[
            record(service, 12, &dns_name(&instance)),
            record(&instance, 33, &srv_rdata(52266, "tv.local.")),
            record(
                &instance,
                16,
                &txt_rdata(&["lelinkport=52266", "mirror=7100"]),
            ),
            record("tv.local.", 1, &[192, 168, 1, 50]),
        ]);

        let mut state = MdnsState::default();
        let hosts = state.ingest(&data);
        assert_eq!(hosts.len(), 1);
        let host = &hosts[0];
        assert_eq!(host.host, Ipv4Addr::new(192, 168, 1, 50));
        assert_eq!(host.port, 52266);
        assert_eq!(host.instance, instance.to_ascii_lowercase());
        assert_eq!(host.service, service);
        assert_eq!(
            host.txt.get("lelinkport").map(String::as_str),
            Some("52266")
        );
        assert_eq!(host.txt.get("mirror").map(String::as_str), Some("7100"));

        // The same announcement must not launch a second probe.
        assert!(state.ingest(&data).is_empty());
    }

    #[test]
    fn resolves_when_a_record_arrives_after_srv() {
        let service = "_leboremote._tcp.local.";
        let instance = format!("TV.{service}");
        let first = packet(&[
            record(service, 12, &dns_name(&instance)),
            record(&instance, 33, &srv_rdata(52266, "tv.local.")),
        ]);
        let second = packet(&[record("tv.local.", 1, &[10, 0, 0, 7])]);

        let mut state = MdnsState::default();
        assert!(state.ingest(&first).is_empty());
        let hosts = state.ingest(&second);
        assert_eq!(hosts.len(), 1);
        assert_eq!(hosts[0].host, Ipv4Addr::new(10, 0, 0, 7));
    }

    #[test]
    fn ignores_unknown_services() {
        let service = "_printer._tcp.local.";
        let instance = format!("Office.{service}");
        let data = packet(&[
            record(service, 12, &dns_name(&instance)),
            record(&instance, 33, &srv_rdata(631, "printer.local.")),
            record("printer.local.", 1, &[192, 168, 1, 9]),
        ]);

        let mut state = MdnsState::default();
        assert!(state.ingest(&data).is_empty());
    }

    #[test]
    fn follows_compression_pointers() {
        let mut data = vec![0u8; 12];
        let name_offset = data.len();
        data.extend_from_slice(&dns_name("tv.local."));
        let pointer_offset = data.len();
        data.extend_from_slice(&[0xc0, name_offset as u8]);

        let mut offset = pointer_offset;
        assert_eq!(read_name(&data, &mut offset).as_deref(), Some("tv.local."));
        assert_eq!(offset, pointer_offset + 2);
    }

    #[test]
    fn rejects_pointer_loops_and_truncated_names() {
        let looped = [0xc0, 0x00];
        let mut offset = 0;
        assert!(read_name(&looped, &mut offset).is_none());

        let truncated = [5u8, b't', b'v'];
        let mut offset = 0;
        assert!(read_name(&truncated, &mut offset).is_none());
    }

    #[test]
    fn query_lists_every_service_as_ptr() {
        let query = build_query(false);
        assert_eq!(
            u16::from_be_bytes([query[4], query[5]]),
            SERVICE_TYPES.len() as u16
        );
        assert!(!query.is_empty());

        let unicast = build_query(true);
        assert_eq!(
            u16::from_be_bytes([unicast[unicast.len() - 2], unicast[unicast.len() - 1]]),
            0x8001
        );
    }

    #[test]
    fn normalizes_case_and_trailing_dot() {
        assert_eq!(normalize_name("TV.Local"), "tv.local.");
        assert_eq!(normalize_name("tv.local."), "tv.local.");
        assert_eq!(normalize_name(""), ".");
    }

    #[test]
    fn accepts_cgnat_and_link_local_interfaces() {
        assert!(crate::dlna::is_lan_ipv4(Ipv4Addr::new(100, 64, 0, 1)));
        assert!(crate::dlna::is_lan_ipv4(Ipv4Addr::new(100, 127, 255, 254)));
        assert!(crate::dlna::is_lan_ipv4(Ipv4Addr::new(169, 254, 1, 2)));
        assert!(crate::dlna::is_lan_ipv4(Ipv4Addr::new(192, 168, 1, 2)));
        assert!(!crate::dlna::is_lan_ipv4(Ipv4Addr::new(100, 128, 0, 1)));
        assert!(!crate::dlna::is_lan_ipv4(Ipv4Addr::new(8, 8, 8, 8)));
    }
}
