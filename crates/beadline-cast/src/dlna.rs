//! DLNA (UPnP AV) **Digital Media Controller**: discovery and transport.
//!
//! Chromecast-shaped devices speak Cast v2 over TLS; the rest of the world
//! (乐播投屏, Bilibili TV, most Chinese smart TVs) is a **DLNA renderer**: it
//! announces itself over SSDP and only accepts SOAP calls to
//! `urn:schemas-upnp-org:service:AVTransport:1`.
//!
//! This module is deliberately self-contained — SSDP on raw UDP, a minimal
//! HTTP/1.1 client for the LAN descriptions and SOAP calls, and `quick-xml`
//! for the two places XML has to be read (device descriptions and
//! `GetPositionInfo`). No ffmpeg, no extra HTTP stack, no `upnp` mega-crate.
//!
//! The builders/parsers ([`parse_ssdp_location`], [`resolve_url`],
//! [`parse_device_description`], [`build_didl_lite`], [`build_soap_envelope`],
//! [`parse_position_info`], [`xml_escape`]) carry no I/O so they can be unit
//! tested; everything else is thin I/O around them.

use std::collections::{BTreeSet, HashMap, HashSet};
use std::net::{IpAddr, Ipv4Addr, SocketAddr, UdpSocket as StdUdpSocket};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Mutex, OnceLock, RwLock};
use std::time::{Duration, Instant};

use socket2::{Domain, Protocol, Socket, Type};
use tokio::io::{AsyncReadExt, AsyncWriteExt};
use tokio::net::{TcpStream, UdpSocket};
use tokio::sync::mpsc;
use tokio::task::JoinSet;
use tokio::time::timeout;

// ---------------------------------------------------------------------------
// Constants
// ---------------------------------------------------------------------------

/// SSDP multicast endpoint (UPnP Discovery).
pub const SSDP_MULTICAST: &str = "239.255.255.250:1900";

/// SSDP's UDP port (UPnP Discovery).
const SSDP_PORT: u16 = 1900;

/// SSDP multicast group address.
const SSDP_MULTICAST_IP: Ipv4Addr = Ipv4Addr::new(239, 255, 255, 250);

/// Whether a cast-picker session currently wants discovery.
///
/// Set by [`start_discovery_listeners`] and cleared by
/// [`stop_discovery_listeners`]. Scans check it so closing the picker also
/// cancels work that is still in flight.
static DISCOVERY_ACTIVE: AtomicBool = AtomicBool::new(false);

pub(crate) fn discovery_is_active() -> bool {
    DISCOVERY_ACTIVE.load(Ordering::SeqCst)
}

/// How long a device stays in the discovery cache after it was last seen.
///
/// The passive listener refreshes this on every `NOTIFY`, so a live renderer
/// never expires; a TV from a room the user has left disappears within two
/// minutes even if the process keeps running.
const DISCOVERY_CACHE_TTL: Duration = Duration::from_secs(120);

/// Re-fetch a cached description at most this often (friendly names change).
const DESCRIPTION_REFETCH_INTERVAL: Duration = Duration::from_secs(300);

/// How long a `LOCATION` whose description failed is not retried. Without
/// this, a chatty non-renderer (router, printer) would turn every NOTIFY into
/// an HTTP request.
const DESCRIPTION_FAILURE_TTL: Duration = Duration::from_secs(60);

/// `USER-AGENT` sent with `M-SEARCH`; some renderers ignore anonymous searches.
const SSDP_USER_AGENT: &str = "Beadline/1.0 UPnP/1.1 DLNADOC/1.50";

/// The service we need on a renderer: playback control.
pub const AVTRANSPORT_SERVICE_TYPE: &str = "urn:schemas-upnp-org:service:AVTransport:1";

/// The service that reports what media profiles a renderer can sink. Used to
/// learn the largest picture it will accept before we encode one.
pub const CONNECTION_MANAGER_SERVICE_TYPE: &str =
    "urn:schemas-upnp-org:service:ConnectionManager:1";

/// Searched alongside the service type — some renderers only answer for their
/// device type, not for service types.
pub const MEDIA_RENDERER_DEVICE_TYPE: &str = "urn:schemas-upnp-org:device:MediaRenderer:1";

/// DLNA-registered renderer device type used by several vendors.
pub const DLNA_MEDIA_RENDERER_DEVICE_TYPE: &str = "urn:dlna-org:device:MediaRenderer:1";

/// Broadest search; used as a compatibility net and then filtered by the
/// device description actually exposing an `AVTransport` control URL.
pub const SSDP_ALL: &str = "ssdp:all";

/// Upper bound on descriptions we will fetch for one scan, so a chatty network
/// cannot turn discovery into an HTTP flood.
const MAX_LOCATIONS: usize = 32;

const HTTP_TIMEOUT: Duration = Duration::from_secs(5);
const CONNECT_TIMEOUT: Duration = Duration::from_secs(3);

// ---------------------------------------------------------------------------
// Discovered device
// ---------------------------------------------------------------------------

/// A DLNA Digital Media Renderer with an `AVTransport` control endpoint.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DlnaDevice {
    /// `friendlyName` from the device description.
    pub friendly_name: String,
    /// `UDN` (usually `uuid:…`), with any `uuid:` prefix stripped.
    pub udn: String,
    /// `modelName`, falling back to `manufacturer`.
    pub model: String,
    /// Device description URL we were discovered through.
    pub location: String,
    /// Absolute `AVTransport` control URL.
    pub control_url: String,
    /// Absolute `ConnectionManager` control URL, when the description
    /// advertises one. This is where the renderer's sink capabilities live.
    pub connection_manager_url: Option<String>,
    /// Host parsed out of `location` (informational).
    pub host: String,
    /// Port parsed out of `location`.
    pub port: u16,
}

// ---------------------------------------------------------------------------
// Pure parsers / builders
// ---------------------------------------------------------------------------

/// Pull the `LOCATION:` header out of an SSDP discovery *response*.
///
/// The header name is case-insensitive; only absolute URLs are accepted.
pub fn parse_ssdp_location(response: &str) -> Option<String> {
    for line in response.lines() {
        let line = line.trim();
        // A status line ("HTTP/1.1 200 OK") has no colon — keep scanning.
        let Some((name, value)) = line.split_once(':') else {
            continue;
        };
        if !name.trim().eq_ignore_ascii_case("location") {
            continue;
        }
        let value = value.trim();
        if value.starts_with("http://") || value.starts_with("https://") {
            return Some(value.to_string());
        }
    }
    None
}

/// One parsed SSDP datagram that can reveal a renderer.
///
/// The KTV/hotel case is [`SsdpMessage::Alive`] arriving as a **unicast**
/// `NOTIFY` on port 1900: multicast is blocked, so the TV sends the
/// advertisement straight to the phone's IP after the venue's QR auth.
#[derive(Debug, Clone, PartialEq, Eq)]
enum SsdpMessage {
    /// `NOTIFY … NTS: ssdp:alive` (or `ssdp:update`) with a description URL.
    Alive {
        location: String,
        usn: Option<String>,
    },
    /// `NOTIFY … NTS: ssdp:byebye`.
    Byebye {
        location: Option<String>,
        usn: Option<String>,
    },
    /// `HTTP/1.1 200 OK` response to an `M-SEARCH`.
    Response {
        location: String,
        usn: Option<String>,
    },
}

/// Parse a `NOTIFY` / `M-SEARCH` response. Returns `None` for `M-SEARCH`
/// requests and anything that cannot name a device.
fn parse_ssdp_message(datagram: &str) -> Option<SsdpMessage> {
    let first = datagram.lines().next()?.trim();
    let is_notify = first
        .split_whitespace()
        .next()
        .is_some_and(|token| token.eq_ignore_ascii_case("NOTIFY"));
    let is_response = first.starts_with("HTTP/1.1 200") || first.starts_with("HTTP/1.0 200");
    if !is_notify && !is_response {
        return None;
    }

    let location = parse_ssdp_location(datagram);
    let usn = parse_ssdp_usn(datagram);
    if is_response {
        return location.map(|location| SsdpMessage::Response { location, usn });
    }

    let nts = header_value(datagram, "nts").unwrap_or("");
    if nts.eq_ignore_ascii_case("ssdp:byebye") {
        return Some(SsdpMessage::Byebye { location, usn });
    }
    if nts.eq_ignore_ascii_case("ssdp:alive") || nts.eq_ignore_ascii_case("ssdp:update") {
        return location.map(|location| SsdpMessage::Alive { location, usn });
    }
    // A NOTIFY with a LOCATION but no NTS is treated as alive: some devices
    // omit the header.
    location.map(|location| SsdpMessage::Alive { location, usn })
}

/// Case-insensitive SSDP header lookup.
fn header_value<'a>(datagram: &'a str, name: &str) -> Option<&'a str> {
    datagram.lines().find_map(|line| {
        let (header, value) = line.trim().split_once(':')?;
        header
            .trim()
            .eq_ignore_ascii_case(name)
            .then(|| value.trim())
    })
}

/// UUID from a `USN:` header (`uuid:…::urn:…` → `…`).
fn parse_ssdp_usn(datagram: &str) -> Option<String> {
    let usn = header_value(datagram, "usn")?;
    let uuid = usn.split("::").next().unwrap_or(usn).trim();
    let uuid = strip_uuid_prefix(uuid);
    (!uuid.is_empty()).then(|| uuid.to_string())
}

/// Resolve a possibly-relative URL reference against an absolute base URL.
///
/// Implements the parts of RFC 3986 §5.2 that UPnP descriptions actually use:
/// an absolute reference, a root-relative path (`/desc.xml`), a
/// directory-relative path (including `../`) and the `//` network-path form.
/// Dot segments are removed, so `../control` next to `/a/b/desc.xml` resolves
/// to `/a/control`. Anything unrecognisable falls back to the reference.
pub fn resolve_url(base: &str, reference: &str) -> String {
    let reference = reference.trim();
    if reference.starts_with("http://") || reference.starts_with("https://") {
        return reference.to_string();
    }

    let Some((scheme, rest)) = base.split_once("://") else {
        return reference.to_string();
    };
    let Some((authority, base_path)) = rest.split_once('/') else {
        // Base has no path component at all.
        let (reference, suffix) = split_suffix(reference);
        let reference = reference.strip_prefix('/').unwrap_or(reference);
        return format!("{scheme}://{rest}/{reference}{suffix}");
    };
    let authority = authority.to_string();

    // Separate the reference's own query/fragment before touching its path.
    let (reference_path, suffix) = split_suffix(reference);

    let merged = if reference_path.starts_with('/') {
        reference_path.to_string()
    } else if reference_path.starts_with("//") {
        // Network-path reference: the caller keeps scheme, we only pass it on.
        return format!("{scheme}:{reference}");
    } else {
        // `base_path` is everything after the authority's first '/', so the
        // real path is "/" + base_path and its directory keeps that slash.
        let full_path = match base_path.rfind('/') {
            Some(idx) => format!("/{}", &base_path[..=idx]),
            None => "/".to_string(),
        };
        let dir = full_path.split(['?', '#']).next().unwrap_or("/");
        format!("{dir}{reference_path}")
    };

    format!(
        "{scheme}://{authority}{}{suffix}",
        remove_dot_segments(&merged)
    )
}

/// Split a reference into its path and its `?query`/`#fragment` suffix.
fn split_suffix(reference: &str) -> (&str, &str) {
    match reference.find(['?', '#']) {
        Some(idx) => (&reference[..idx], &reference[idx..]),
        None => (reference, ""),
    }
}

/// RFC 3986 §5.2.4 — remove `.` and `..` segments from an absolute path.
fn remove_dot_segments(path: &str) -> String {
    let absolute = path.starts_with('/');
    let trailing = path.ends_with('/');
    let mut segments: Vec<&str> = Vec::new();
    for segment in path.split('/') {
        match segment {
            "" | "." => {}
            ".." => {
                segments.pop();
            }
            other => segments.push(other),
        }
    }
    let mut out = String::new();
    if absolute {
        out.push('/');
    }
    out.push_str(&segments.join("/"));
    if trailing && !out.ends_with('/') {
        out.push('/');
    }
    out
}

/// The interesting parts of a UPnP device description.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DeviceDescription {
    pub friendly_name: String,
    pub udn: String,
    pub model: String,
    /// Absolute `AVTransport` control URL, resolved against the base.
    pub control_url: String,
    /// Absolute `ConnectionManager` control URL, resolved against the base.
    pub connection_manager_url: Option<String>,
}

/// Buffers for the handful of description elements we care about.
#[derive(Default)]
struct DescriptionFields {
    friendly_name: String,
    udn: String,
    model: String,
    manufacturer: String,
    service_type: String,
    control_url: String,
}

impl DescriptionFields {
    fn clear(&mut self, element: &str) {
        match element {
            "friendlyname" => self.friendly_name.clear(),
            "udn" => self.udn.clear(),
            "modelname" => self.model.clear(),
            "manufacturer" => self.manufacturer.clear(),
            "servicetype" => self.service_type.clear(),
            "controlurl" => self.control_url.clear(),
            _ => {}
        }
    }

    fn push(&mut self, element: &str, text: &str) {
        match element {
            "friendlyname" => self.friendly_name.push_str(text),
            "udn" => self.udn.push_str(text),
            "modelname" => self.model.push_str(text),
            "manufacturer" => self.manufacturer.push_str(text),
            "servicetype" => self.service_type.push_str(text),
            "controlurl" => self.control_url.push_str(text),
            _ => {}
        }
    }
}

/// Parse a UPnP device description and locate the `AVTransport` control URL.
///
/// Returns `None` when the document has no `AVTransport` service — that is the
/// filter keeping media *servers* and renderers without playback control out
/// of the device list. Embedded (child) devices are searched too, because real
/// renderers put their services there.
pub fn parse_device_description(xml: &str, base: &str) -> Option<DeviceDescription> {
    let mut fields = DescriptionFields::default();
    let mut stack: Vec<String> = Vec::new();
    let mut av_control: Option<String> = None;
    let mut cm_control: Option<String> = None;

    let mut reader = quick_xml::Reader::from_str(xml);
    reader.config_mut().trim_text(true);

    loop {
        let event = match reader.read_event() {
            Ok(event) => event,
            // Tolerate a truncated or otherwise odd document: use what we read.
            Err(_) => break,
        };
        match event {
            quick_xml::events::Event::Start(e) => {
                let name = local_name(e.name());
                fields.clear(&name);
                stack.push(name);
            }
            quick_xml::events::Event::Empty(e) => {
                // `<service/>` (or an empty `<controlURL/>`) has no End event.
                let name = local_name(e.name());
                if name == "service" {
                    take_service(&mut fields, &mut av_control, &mut cm_control);
                }
            }
            quick_xml::events::Event::End(e) => {
                let name = local_name(e.name());
                if name == "service" {
                    take_service(&mut fields, &mut av_control, &mut cm_control);
                }
                if stack.last().map(String::as_str) == Some(name.as_str()) {
                    stack.pop();
                }
            }
            quick_xml::events::Event::Text(t) => {
                // quick-xml 0.42: BytesText exposes decoded UTF-8 directly.
                let text = xml_unescape(t.as_ref());
                if let Some(element) = stack.last() {
                    fields.push(element, &text);
                }
            }
            quick_xml::events::Event::Eof => break,
            _ => {}
        }
    }

    // A description cut off before `</service>` still deserves a look.
    take_service(&mut fields, &mut av_control, &mut cm_control);

    let control_url = av_control?;
    let friendly_name = if fields.friendly_name.is_empty() {
        host_of(base).unwrap_or_else(|| base.to_string())
    } else {
        fields.friendly_name
    };
    let model = if fields.model.is_empty() {
        fields.manufacturer
    } else {
        fields.model
    };

    Some(DeviceDescription {
        friendly_name,
        udn: strip_uuid_prefix(fields.udn.trim()),
        model,
        control_url: resolve_url(base, &control_url),
        connection_manager_url: cm_control.map(|url| resolve_url(base, &url)),
    })
}

/// If the service block we just closed is one we use, remember its URL.
///
/// A device may advertise `AVTransport` and `ConnectionManager`; both are
/// captured, and the first occurrence of each wins (embedded devices repeat
/// service blocks).
fn take_service(
    fields: &mut DescriptionFields,
    av_control: &mut Option<String>,
    cm_control: &mut Option<String>,
) {
    let service = fields.service_type.trim();
    let url = fields.control_url.trim();
    if !url.is_empty() {
        if service == AVTRANSPORT_SERVICE_TYPE && av_control.is_none() {
            *av_control = Some(url.to_string());
        }
        if service == CONNECTION_MANAGER_SERVICE_TYPE && cm_control.is_none() {
            *cm_control = Some(url.to_string());
        }
    }
    fields.service_type.clear();
    fields.control_url.clear();
}

/// Local part of a possibly-prefixed element name, lower-cased for matching.
fn local_name(name: quick_xml::name::QName<'_>) -> String {
    // quick-xml 0.42: QName wraps a `&str`, so no lossy UTF-8 step remains.
    let raw = name.0;
    let local = raw.rsplit(':').next().unwrap_or(raw);
    local.to_ascii_lowercase()
}

/// Strip a leading `uuid:` (UPnP) or `urn:uuid:` prefix from a UDN.
fn strip_uuid_prefix(udn: &str) -> String {
    for prefix in ["urn:uuid:", "uuid:"] {
        if let Some(rest) = udn.strip_prefix(prefix) {
            return rest.to_string();
        }
    }
    udn.to_string()
}

/// Host part of an absolute URL, without port.
fn host_of(url: &str) -> Option<String> {
    let rest = url.split("://").nth(1)?;
    let authority = rest.split('/').next()?;
    Some(authority.rsplit('@').next()?.split(':').next()?.to_string())
}

/// Minimal XML entity decoding for text nodes (`&amp;` → `&`, …).
pub fn xml_unescape(input: &str) -> String {
    if !input.contains('&') {
        return input.to_string();
    }
    let mut out = String::with_capacity(input.len());
    let mut rest = input;
    while let Some(idx) = rest.find('&') {
        out.push_str(&rest[..idx]);
        let tail = &rest[idx..];
        let end = tail.find(';').map(|i| i + 1);
        let entity = end.map(|i| &tail[..i]);
        let replacement: Option<String> = match entity {
            Some("&lt;") => Some("<".to_string()),
            Some("&gt;") => Some(">".to_string()),
            Some("&amp;") => Some("&".to_string()),
            Some("&quot;") => Some("\"".to_string()),
            Some("&apos;") => Some("'".to_string()),
            Some(e) if e.starts_with("&#") => {
                let hex = e.starts_with("&#x") || e.starts_with("&#X");
                let digits = if hex {
                    &e[3..e.len() - 1]
                } else {
                    &e[2..e.len() - 1]
                };
                let radix = if hex { 16 } else { 10 };
                u32::from_str_radix(digits, radix)
                    .ok()
                    .and_then(char::from_u32)
                    .map(|c| c.to_string())
            }
            _ => None,
        };
        match replacement {
            Some(text) => {
                out.push_str(&text);
                rest = &tail[end.unwrap_or(1)..];
            }
            None => {
                out.push('&');
                rest = &tail[1..];
            }
        }
    }
    out.push_str(rest);
    out
}

/// Escape text for use inside an XML element.
pub fn xml_escape(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for c in input.chars() {
        match c {
            '&' => out.push_str("&amp;"),
            '<' => out.push_str("&lt;"),
            '>' => out.push_str("&gt;"),
            '"' => out.push_str("&quot;"),
            '\'' => out.push_str("&apos;"),
            _ => out.push(c),
        }
    }
    out
}

/// Build the DIDL-Lite metadata that accompanies `SetAVTransportURI`.
///
/// `upnp_class` is an `object.item.*` value; use [`upnp_class_for`] to pick it
/// from a MIME type. The returned string is *not* escaped — `set_uri` escapes
/// it when it goes into the SOAP body, as UPnP requires.
pub fn build_didl_lite(
    title: &str,
    uri: &str,
    content_type: &str,
    upnp_class: &str,
    size: Option<u64>,
) -> String {
    let size_attr = size.map(|s| format!(" size=\"{s}\"")).unwrap_or_default();
    format!(
        "<DIDL-Lite \
         xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\" \
         xmlns:dc=\"http://purl.org/dc/elements/1.1/\" \
         xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\" \
         xmlns:dlna=\"urn:schemas-dlna-org:metadata-1-0/\">\
         <item id=\"0\" parentID=\"-1\" restricted=\"1\">\
         <upnp:class>{upnp_class}</upnp:class>\
         <dc:title>{}</dc:title>\
         <res protocolInfo=\"http-get:*:{content_type}:*\"{size_attr}>{}</res>\
         </item></DIDL-Lite>",
        xml_escape(title),
        xml_escape(uri),
    )
}

/// `object.item.*` for a MIME type — renderers reject a mismatched class.
pub fn upnp_class_for(content_type: &str) -> &'static str {
    if content_type.starts_with("audio/") {
        "object.item.audioItem.musicTrack"
    } else if content_type.starts_with("image/") {
        "object.item.imageItem.photo"
    } else {
        "object.item.videoItem"
    }
}

/// Wrap action arguments in a SOAP 1.1 envelope.
pub fn build_soap_envelope(action: &str, service_type: &str, args: &str) -> String {
    format!(
        "<?xml version=\"1.0\" encoding=\"utf-8\"?>\r\n\
         <s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" \
         s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">\r\n\
         <s:Body>\r\n\
         <u:{action} xmlns:u=\"{service_type}\">{args}</u:{action}>\r\n\
         </s:Body>\r\n\
         </s:Envelope>"
    )
}

/// `HH:MM:SS` (UPnP `REL_TIME`) for a millisecond value — the `Seek` target.
pub fn format_rel_time(position_ms: i64) -> String {
    let ms = position_ms.max(0);
    let total_secs = ms / 1000;
    format!(
        "{:02}:{:02}:{:02}",
        total_secs / 3600,
        (total_secs % 3600) / 60,
        total_secs % 60
    )
}

/// Parse a UPnP `H:MM:SS[.mmm]` time value into milliseconds.
pub fn parse_rel_time(value: &str) -> Option<i64> {
    let (hms, frac) = match value.split_once('.') {
        Some((hms, frac)) => (hms, frac),
        None => (value, ""),
    };
    let mut parts = hms.split(':');
    let h: i64 = parts.next()?.trim().parse().ok()?;
    let m: i64 = parts.next()?.trim().parse().ok()?;
    let s: i64 = parts.next()?.trim().parse().ok()?;
    let millis = match frac.len() {
        0 => 0,
        1 => frac.parse::<i64>().ok()? * 100,
        2 => frac.parse::<i64>().ok()? * 10,
        _ => frac.chars().take(3).collect::<String>().parse().ok()?,
    };
    Some(((h * 3600 + m * 60 + s) * 1000) + millis)
}

/// Everything a renderer reports about the current transport position.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct PositionInfo {
    /// Track number (1-based); `0` means no track.
    pub track: i64,
    /// Media duration in milliseconds (`0` when unknown).
    pub duration_ms: i64,
    /// Relative position in milliseconds.
    pub rel_time_ms: i64,
    /// Absolute position in milliseconds.
    pub abs_time_ms: i64,
    /// URI of the current media, if the renderer reports one.
    pub entry: String,
}

/// Parse a `GetPositionInfo` SOAP response.
pub fn parse_position_info(xml: &str) -> Result<PositionInfo, String> {
    if let Some(fault) = soap_fault(xml) {
        return Err(fault);
    }
    Ok(PositionInfo {
        track: xml_tag_text(xml, "Track")
            .and_then(|t| t.parse().ok())
            .unwrap_or(0),
        duration_ms: xml_tag_text(xml, "TrackDuration")
            .and_then(|t| parse_rel_time(&t))
            .unwrap_or(0),
        rel_time_ms: xml_tag_text(xml, "RelTime")
            .and_then(|t| parse_rel_time(&t))
            .unwrap_or(0),
        abs_time_ms: xml_tag_text(xml, "AbsTime")
            .and_then(|t| parse_rel_time(&t))
            .unwrap_or(0),
        entry: xml_tag_text(xml, "TrackURI")
            .or_else(|| xml_tag_text(xml, "Entry"))
            .unwrap_or_default(),
    })
}

/// First `<tag>`…`</tag>` text value, entity-decoded, if present.
fn xml_tag_text(xml: &str, tag: &str) -> Option<String> {
    let open = format!("<{tag}>");
    let close = format!("</{tag}>");
    let start = xml.find(&open)? + open.len();
    let end = xml[start..].find(&close)? + start;
    Some(xml_unescape(xml[start..end].trim()))
}

/// Turn a SOAP fault into a readable message (`None` when it is a success).
pub fn soap_fault(xml: &str) -> Option<String> {
    if !xml.contains("Fault") {
        return None;
    }
    let code = xml_tag_text(xml, "errorCode");
    let description = xml_tag_text(xml, "errorDescription");
    let detail = xml_tag_text(xml, "faultstring").or_else(|| xml_tag_text(xml, "faultcode"));
    let message = match (code, description) {
        (Some(code), Some(description)) => format!("UPnP error {code}: {description}"),
        (Some(code), None) => format!("UPnP error {code}"),
        (None, description) => description.unwrap_or_else(|| "SOAP fault".to_string()),
    };
    match detail {
        Some(detail) if detail != message => Some(format!("{message} ({detail})")),
        _ => Some(message),
    }
}

// ---------------------------------------------------------------------------
// Minimal HTTP/1.1 client (LAN only, no TLS)
// ---------------------------------------------------------------------------

/// A parsed HTTP response.
#[derive(Debug, Clone)]
pub struct HttpResponse {
    pub status: u16,
    /// Header names lower-cased.
    pub headers: Vec<(String, String)>,
    pub body: Vec<u8>,
}

impl HttpResponse {
    pub fn header(&self, name: &str) -> Option<&str> {
        self.headers
            .iter()
            .find(|(key, _)| key.eq_ignore_ascii_case(name))
            .map(|(_, value)| value.as_str())
    }

    pub fn body_string(&self) -> String {
        String::from_utf8_lossy(&self.body).into_owned()
    }
}

/// Where a URL points: host, port and path (including query).
#[derive(Debug, Clone, PartialEq, Eq)]
struct Endpoint {
    host: String,
    port: u16,
    path: String,
}

fn parse_endpoint(url: &str) -> Result<Endpoint, String> {
    let (scheme, rest) = url
        .split_once("://")
        .ok_or_else(|| format!("not an absolute URL: {url}"))?;
    if scheme != "http" {
        return Err(format!("unsupported URL scheme '{scheme}' (http only)"));
    }
    let (authority, path) = match rest.find('/') {
        Some(idx) => (&rest[..idx], &rest[idx..]),
        None => (rest, "/"),
    };
    let authority = authority.rsplit('@').next().unwrap_or(authority);
    let (host, port) = match authority.rsplit_once(':') {
        Some((host, port)) if !host.is_empty() && port.chars().all(|c| c.is_ascii_digit()) => (
            host.to_string(),
            port.parse::<u16>()
                .map_err(|_| format!("bad port in {url}"))?,
        ),
        _ => (authority.to_string(), 80),
    };
    Ok(Endpoint {
        host,
        port,
        path: path.to_string(),
    })
}

/// Perform a blocking HTTP/1.1 request over the LAN.
///
/// Sends `Connection: close` and reads to EOF, which keeps the client small:
/// no pooling, no redirects, no chunked *requests*. Chunked *responses* are
/// decoded because renderers use them freely.
async fn http_request(
    method: &str,
    url: &str,
    headers: &[(&str, String)],
    body: Option<&[u8]>,
) -> Result<HttpResponse, String> {
    let endpoint = parse_endpoint(url)?;
    let body = body.unwrap_or(&[]);

    let host_header = if endpoint.port == 80 {
        endpoint.host.clone()
    } else {
        format!("{}:{}", endpoint.host, endpoint.port)
    };
    let mut request = format!(
        "{method} {} HTTP/1.1\r\nHost: {host_header}\r\nConnection: close\r\n",
        endpoint.path,
    );
    for (name, value) in headers {
        request.push_str(&format!("{name}: {value}\r\n"));
    }
    if !body.is_empty() {
        request.push_str(&format!("Content-Length: {}\r\n", body.len()));
    }
    request.push_str("\r\n");

    let exchange = async {
        let mut stream = timeout(
            CONNECT_TIMEOUT,
            TcpStream::connect((endpoint.host.as_str(), endpoint.port)),
        )
        .await
        .map_err(|_| format!("connect timeout to {}", endpoint.host))?
        .map_err(|e| format!("connect to {}:{} failed: {e}", endpoint.host, endpoint.port))?;

        stream
            .write_all(request.as_bytes())
            .await
            .map_err(|e| format!("write failed: {e}"))?;
        if !body.is_empty() {
            stream
                .write_all(body)
                .await
                .map_err(|e| format!("write failed: {e}"))?;
        }
        stream
            .flush()
            .await
            .map_err(|e| format!("flush failed: {e}"))?;

        let mut raw = Vec::new();
        stream
            .read_to_end(&mut raw)
            .await
            .map_err(|e| format!("read failed: {e}"))?;
        Ok::<_, String>(raw)
    };

    let raw = timeout(HTTP_TIMEOUT, exchange)
        .await
        .map_err(|_| format!("HTTP timeout for {url}"))??;
    parse_http_response(&raw)
}

/// Split a raw HTTP/1.1 response into status, headers and (dechunked) body.
fn parse_http_response(raw: &[u8]) -> Result<HttpResponse, String> {
    let text = String::from_utf8_lossy(raw);
    let (head, body_start) = match text.find("\r\n\r\n") {
        Some(idx) => (&text[..idx], idx + 4),
        None => match text.find("\n\n") {
            Some(idx) => (&text[..idx], idx + 2),
            None => return Err("malformed HTTP response: no header terminator".to_string()),
        },
    };
    let mut lines = head.split("\r\n");
    let status_line = lines.next().ok_or("empty HTTP response")?;
    let status = status_line
        .split_whitespace()
        .nth(1)
        .and_then(|code| code.parse::<u16>().ok())
        .ok_or_else(|| format!("bad status line: {status_line}"))?;

    let mut headers = Vec::new();
    for line in lines {
        if let Some((name, value)) = line.split_once(':') {
            headers.push((name.trim().to_ascii_lowercase(), value.trim().to_string()));
        }
    }

    let body_bytes = &raw[body_start.min(raw.len())..];
    let body = if headers.iter().any(|(name, value)| {
        name == "transfer-encoding" && value.to_ascii_lowercase().contains("chunked")
    }) {
        decode_chunked(body_bytes)?
    } else {
        body_bytes.to_vec()
    };

    Ok(HttpResponse {
        status,
        headers,
        body,
    })
}

/// Decode a `Transfer-Encoding: chunked` body.
fn decode_chunked(mut input: &[u8]) -> Result<Vec<u8>, String> {
    let mut out = Vec::new();
    loop {
        let line_end = input
            .windows(2)
            .position(|w| w == b"\r\n")
            .ok_or("chunked body: missing size line")?;
        let size_line = String::from_utf8_lossy(&input[..line_end]);
        let size_hex = size_line.split(';').next().unwrap_or("").trim();
        let size = usize::from_str_radix(size_hex, 16)
            .map_err(|_| format!("chunked body: bad size '{size_hex}'"))?;
        input = &input[line_end + 2..];
        if size == 0 {
            return Ok(out);
        }
        if input.len() < size {
            return Err("chunked body: truncated chunk".to_string());
        }
        out.extend_from_slice(&input[..size]);
        input = &input[size..];
        if input.starts_with(b"\r\n") {
            input = &input[2..];
        }
    }
}

// ---------------------------------------------------------------------------
// Discovery cache
// ---------------------------------------------------------------------------

/// A renderer we have seen, and when.
struct CachedDevice {
    device: DlnaDevice,
    last_seen: Instant,
    fetched_at: Instant,
}

fn device_cache() -> &'static RwLock<HashMap<String, CachedDevice>> {
    static CACHE: OnceLock<RwLock<HashMap<String, CachedDevice>>> = OnceLock::new();
    CACHE.get_or_init(|| RwLock::new(HashMap::new()))
}

fn in_flight_locations() -> &'static Mutex<HashSet<String>> {
    static IN_FLIGHT: OnceLock<Mutex<HashSet<String>>> = OnceLock::new();
    IN_FLIGHT.get_or_init(|| Mutex::new(HashSet::new()))
}

fn description_failures() -> &'static Mutex<HashMap<String, Instant>> {
    static FAILURES: OnceLock<Mutex<HashMap<String, Instant>>> = OnceLock::new();
    FAILURES.get_or_init(|| Mutex::new(HashMap::new()))
}

/// Devices seen recently, de-duplicated by UDN and sorted for the picker.
pub fn cached_devices() -> Vec<DlnaDevice> {
    let cache = device_cache().read().unwrap_or_else(|e| e.into_inner());
    let now = Instant::now();
    let mut by_udn: HashMap<String, DlnaDevice> = HashMap::new();
    for cached in cache.values() {
        if now.duration_since(cached.last_seen) > DISCOVERY_CACHE_TTL {
            continue;
        }
        by_udn
            .entry(cached.device.udn.clone())
            .or_insert_with(|| cached.device.clone());
    }
    let mut devices: Vec<_> = by_udn.into_values().collect();
    devices.sort_by(|a, b| a.friendly_name.cmp(&b.friendly_name));
    devices
}

/// Drop everything the cache learned; the picker's "search again" uses this so
/// a TV from a room the user has left is not returned from cache.
pub fn clear_cached_devices() {
    device_cache()
        .write()
        .unwrap_or_else(|e| e.into_inner())
        .clear();
    description_failures()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .clear();
    in_flight_locations()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .clear();
    reset_subnet_scan_cooldown();
    crate::mdns::reset();
}

/// Insert or refresh a renderer; one UDN never occupies two cache entries.
fn cache_device(device: DlnaDevice) {
    let now = Instant::now();
    let mut cache = device_cache().write().unwrap_or_else(|e| e.into_inner());
    cache.retain(|_, cached| cached.device.udn != device.udn);
    cache.insert(
        device.location.clone(),
        CachedDevice {
            device,
            last_seen: now,
            fetched_at: now,
        },
    );
}

fn touch_cached(location: &str) {
    let mut cache = device_cache().write().unwrap_or_else(|e| e.into_inner());
    if let Some(cached) = cache.get_mut(location) {
        cached.last_seen = Instant::now();
    }
}

fn forget_location(location: &str) {
    device_cache()
        .write()
        .unwrap_or_else(|e| e.into_inner())
        .remove(location);
}

fn forget_udn(udn: &str) {
    device_cache()
        .write()
        .unwrap_or_else(|e| e.into_inner())
        .retain(|_, cached| cached.device.udn != udn);
}

/// Fetch a description once, then cache it. De-duplicates concurrent fetches
/// for the same `LOCATION` (the listener and the active scan race by design).
fn schedule_description_fetch(location: String, usn: Option<String>) {
    let needs_fetch = {
        let cache = device_cache().read().unwrap_or_else(|e| e.into_inner());
        match cache.get(&location) {
            Some(cached) => cached.fetched_at.elapsed() >= DESCRIPTION_REFETCH_INTERVAL,
            None => true,
        }
    };
    if !needs_fetch {
        touch_cached(&location);
        return;
    }

    {
        let mut failures = description_failures()
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        let now = Instant::now();
        failures.retain(|_, at| now.duration_since(*at) < DESCRIPTION_FAILURE_TTL);
        if failures.contains_key(&location) {
            return;
        }
    }

    {
        let mut in_flight = in_flight_locations()
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        if !in_flight.insert(location.clone()) {
            return;
        }
    }

    tokio::spawn(async move {
        let fetched = fetch_description(location.clone()).await;
        in_flight_locations()
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .remove(&location);
        match fetched {
            Some(mut device) => {
                // The USN is the device's UUID when the description omitted a
                // UDN (some cheap KTV boxes do).
                if let Some(usn) = usn {
                    if device.udn == device.location {
                        device.udn = usn;
                    }
                }
                description_failures()
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .remove(&location);
                tracing::info!(
                    "dlna: found device '{}' ({}) at {}",
                    device.friendly_name,
                    device.model,
                    device.host
                );
                cache_device(device);
            }
            None => {
                description_failures()
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .insert(location.clone(), Instant::now());
                // Still advertising (we saw a NOTIFY/response): keep a known
                // device alive across a transient HTTP failure.
                touch_cached(&location);
            }
        }
    });
}

// ---------------------------------------------------------------------------
// Passive SSDP listener
// ---------------------------------------------------------------------------

/// The passive SSDP tasks for the current picker session.
///
/// This is the only path that can see a **unicast** SSDP `NOTIFY` — the shape
/// KTV/hotel networks use after their QR-code authentication (multicast is
/// blocked, so the TV sends the advertisement straight to the phone's IP on
/// port 1900). Owning the task handles (instead of a process-wide `OnceCell`)
/// lets [`stop_discovery_listeners`] close the UDP 1900 sockets when the
/// picker closes.
struct SsdpListener {
    tasks: Vec<tokio::task::JoinHandle<()>>,
}

fn ssdp_listener() -> &'static Mutex<Option<SsdpListener>> {
    static LISTENER: OnceLock<Mutex<Option<SsdpListener>>> = OnceLock::new();
    LISTENER.get_or_init(|| Mutex::new(None))
}

/// Start the passive listener for the current picker session.
///
/// The active flag is checked while holding the listener lock: a concurrent
/// stop either sees and aborts the tasks, or clears the flag before this
/// starts them.
async fn ensure_ssdp_listener() {
    let mut listener = ssdp_listener().lock().unwrap_or_else(|e| e.into_inner());
    if !discovery_is_active() || listener.is_some() {
        return;
    }
    let sockets = bind_ssdp_listener_sockets();
    if sockets.is_empty() {
        tracing::warn!(
            "dlna: could not bind UDP 1900; unicast SSDP NOTIFY discovery is unavailable"
        );
        return;
    }
    let count = sockets.len();
    let tasks = sockets
        .into_iter()
        .map(|socket| tokio::spawn(run_ssdp_listener(socket)))
        .collect();
    *listener = Some(SsdpListener { tasks });
    tracing::info!("dlna: passive SSDP listener started on {count} socket(s)");
}

async fn stop_ssdp_listener() {
    let listener = ssdp_listener()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .take();
    if let Some(listener) = listener {
        for task in listener.tasks {
            task.abort();
            // Await the abort so the socket is dropped before a later picker
            // open tries to bind UDP 1900 again.
            let _ = task.await;
        }
    }
}

/// Start the passive discovery listeners for a picker session.
///
/// Called by [`discover_devices`] whenever the picker opens. Nothing binds
/// SSDP/mDNS at app startup: idle power stays low, and discovery only runs
/// while the user is choosing a device.
pub(crate) async fn start_discovery_listeners() {
    DISCOVERY_ACTIVE.store(true, Ordering::SeqCst);
    ensure_ssdp_listener().await;
    crate::mdns::ensure_listener().await;
}

/// Stop the passive listeners and cancel the scan when the picker closes.
///
/// The discovery cache is intentionally kept: reopening the picker returns it
/// immediately while a fresh scan refreshes it in the background.
pub(crate) async fn stop_discovery_listeners() {
    DISCOVERY_ACTIVE.store(false, Ordering::SeqCst);
    stop_background_scan().await;
    stop_ssdp_listener().await;
    crate::mdns::stop_listener().await;
    tracing::info!("dlna: discovery listeners stopped");
}

/// Bind UDP 1900 on every private IPv4 interface (plus a wildcard socket).
///
/// `SO_REUSEADDR`/`SO_REUSEPORT` are essential: Android's own UPnP stacks and
/// other casting apps also bind 1900. A socket bound to a specific interface
/// address still receives unicast sent to that address; the wildcard socket
/// catches packets for an address we failed to enumerate (or one that appeared
/// after the listener started).
fn bind_ssdp_listener_sockets() -> Vec<UdpSocket> {
    let mut sockets = Vec::new();
    for ip in local_ipv4_interfaces() {
        match bind_ssdp_socket(ip) {
            Ok(socket) => sockets.push(socket),
            Err(e) => tracing::debug!("dlna: UDP 1900 bind on {ip} failed: {e}"),
        }
    }
    if let Ok(socket) = bind_ssdp_socket(Ipv4Addr::UNSPECIFIED) {
        sockets.push(socket);
    }
    sockets
}

fn bind_ssdp_socket(ip: Ipv4Addr) -> std::io::Result<UdpSocket> {
    let socket = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
    socket.set_reuse_address(true)?;
    #[cfg(unix)]
    socket.set_reuse_port(true).ok();
    socket.bind(&SocketAddr::from((ip, SSDP_PORT)).into())?;

    // Join the multicast group on this interface as well: multicast NOTIFY
    // still arrives on networks that have not blocked it.
    if ip.is_unspecified() {
        let _ = socket.join_multicast_v4(&SSDP_MULTICAST_IP, &Ipv4Addr::UNSPECIFIED);
    } else if let Err(e) = socket.join_multicast_v4(&SSDP_MULTICAST_IP, &ip) {
        tracing::debug!("dlna: multicast join on {ip} failed: {e}");
    }
    socket.set_multicast_ttl_v4(4).ok();
    socket.set_multicast_loop_v4(false).ok();
    socket.set_nonblocking(true)?;
    UdpSocket::from_std(socket.into())
}

async fn run_ssdp_listener(socket: UdpSocket) {
    let mut buf = [0u8; 8192];
    loop {
        match socket.recv_from(&mut buf).await {
            Ok((len, _from)) => {
                let datagram = String::from_utf8_lossy(&buf[..len]);
                handle_ssdp_datagram(&datagram);
            }
            Err(e) => {
                tracing::warn!("dlna: SSDP listener recv error: {e}");
                tokio::time::sleep(Duration::from_secs(1)).await;
            }
        }
    }
}

fn handle_ssdp_datagram(datagram: &str) {
    match parse_ssdp_message(datagram) {
        Some(SsdpMessage::Alive { location, usn }) => {
            schedule_description_fetch(location, usn);
        }
        Some(SsdpMessage::Response { location, usn }) => {
            schedule_description_fetch(location, usn);
        }
        Some(SsdpMessage::Byebye { location, usn }) => {
            if let Some(location) = location {
                forget_location(&location);
            }
            if let Some(usn) = usn {
                forget_udn(&usn);
            }
        }
        None => {}
    }
}

// ---------------------------------------------------------------------------
// Active scan
// ---------------------------------------------------------------------------

/// Browse SSDP for DLNA renderers and resolve their `AVTransport` control URL.
///
/// Discovery has four paths that share one cache:
/// - a **passive** SSDP listener on UDP 1900, which sees multicast
///   advertisements and, crucially, the unicast `NOTIFY` a KTV/hotel TV sends
///   after its QR authentication;
/// - a **passive** mDNS listener on UDP 5353 for 乐播/related casting
///   services;
/// - an **active** SSDP scan (multicast + broadcast + unicast per host);
/// - an automatic **subnet TCP probe** for networks that drop all discovery
///   traffic but still route unicast to the renderer.
///
/// Returns immediately when the cache already has a device, and otherwise as
/// soon as any path caches the first renderer. The scan keeps running while
/// the picker is open so later devices still appear;
/// [`stop_discovery_listeners`] cancels it when the picker closes.
pub async fn discover_devices(scan_timeout: Duration) -> Result<Vec<DlnaDevice>, String> {
    start_discovery_listeners().await;
    let cached = cached_devices();
    start_background_scan(scan_timeout);
    if !cached.is_empty() {
        return Ok(cached);
    }

    // No cached device: wait for the passive listener or the scan to produce
    // one, bounded by the caller's timeout. Polling the cache is deliberate:
    // it is a tiny lock-protected map and it avoids a lost-wakeup race between
    // the listener task and this wait.
    let deadline = Instant::now() + scan_timeout;
    loop {
        if !discovery_is_active() {
            break;
        }
        let now = Instant::now();
        if now >= deadline {
            break;
        }
        let remaining = deadline.saturating_duration_since(now);
        tokio::time::sleep(remaining.min(Duration::from_millis(150))).await;
        let devices = cached_devices();
        if !devices.is_empty() {
            return Ok(devices);
        }
    }
    Ok(cached_devices())
}

/// One active scan at a time, owned so a picker close can cancel it.
static SCAN_RUNNING: AtomicBool = AtomicBool::new(false);

struct BackgroundScan {
    task: tokio::task::JoinHandle<()>,
}

fn background_scan() -> &'static Mutex<Option<BackgroundScan>> {
    static SCAN: OnceLock<Mutex<Option<BackgroundScan>>> = OnceLock::new();
    SCAN.get_or_init(|| Mutex::new(None))
}

/// Run the active scan at most once at a time.
///
/// Three paths run concurrently and share the device cache:
/// - SSDP multicast/broadcast/unicast M-SEARCH (the standard path);
/// - mDNS queries for 乐播/related casting services;
/// - a bounded `/24` TCP probe for networks that block all discovery traffic
///   but still route unicast between the phone and the TV.
fn start_background_scan(scan_timeout: Duration) {
    if !discovery_is_active() || SCAN_RUNNING.swap(true, Ordering::SeqCst) {
        return;
    }
    let task = tokio::spawn(async move {
        let (tx, mut rx) = mpsc::unbounded_channel();
        let ssdp = tokio::task::spawn_blocking(move || ssdp_scan(scan_timeout, tx));
        let mdns = tokio::spawn(crate::mdns::scan(scan_timeout));
        let subnet = tokio::spawn(scan_subnet(scan_timeout));

        while let Some(location) = rx.recv().await {
            schedule_description_fetch(location, None);
        }
        match ssdp.await {
            Ok(Ok(())) => {}
            Ok(Err(e)) => tracing::warn!("dlna: SSDP scan failed: {e}"),
            Err(e) => tracing::warn!("dlna: SSDP scan task failed: {e}"),
        }
        if let Err(e) = mdns.await {
            tracing::warn!("dlna: mDNS scan task failed: {e}");
        }
        if let Err(e) = subnet.await {
            tracing::warn!("dlna: subnet scan task failed: {e}");
        }
        SCAN_RUNNING.store(false, Ordering::SeqCst);
    });
    *background_scan().lock().unwrap_or_else(|e| e.into_inner()) = Some(BackgroundScan { task });
}

async fn stop_background_scan() {
    let scan = background_scan()
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .take();
    if let Some(scan) = scan {
        scan.task.abort();
        let _ = scan.task.await;
    }
    // The detached scan children check `discovery_is_active()` and exit
    // without touching the network once they see the close.
    SCAN_RUNNING.store(false, Ordering::SeqCst);
}

// ---------------------------------------------------------------------------
// Automatic subnet probe (no SSDP/mDNS)
// ---------------------------------------------------------------------------

/// A full `/24` probe is a fallback, not something to repeat on every picker
/// open. Search Again resets this through [`clear_cached_devices`].
const SUBNET_SCAN_COOLDOWN: Duration = Duration::from_secs(45);
const SUBNET_CONNECT_TIMEOUT: Duration = Duration::from_millis(200);
const SUBNET_CONNECT_CONCURRENCY: usize = 128;
const SUBNET_PROBE_CONCURRENCY: usize = 8;
const SUBNET_PROBE_TIMEOUT: Duration = Duration::from_secs(2);

fn subnet_scan_cooldown() -> &'static Mutex<Option<Instant>> {
    static LAST: OnceLock<Mutex<Option<Instant>>> = OnceLock::new();
    LAST.get_or_init(|| Mutex::new(None))
}

fn reset_subnet_scan_cooldown() {
    *subnet_scan_cooldown()
        .lock()
        .unwrap_or_else(|e| e.into_inner()) = None;
}

fn claim_subnet_scan() -> bool {
    let mut last = subnet_scan_cooldown()
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let now = Instant::now();
    if let Some(at) = *last {
        if now.duration_since(at) < SUBNET_SCAN_COOLDOWN {
            return false;
        }
    }
    *last = Some(now);
    true
}

/// Probe every host on the local `/24` for an open DLNA description port.
///
/// This is the last-resort path for a network that drops SSDP multicast,
/// broadcast **and** mDNS, but still routes unicast TCP (the same
/// reachability a DLNA control URL needs). Ports are connect-tested first, so
/// only hosts with a plausible renderer port get an HTTP description fetch.
async fn scan_subnet(scan_timeout: Duration) {
    if !discovery_is_active() || !claim_subnet_scan() {
        return;
    }
    let interfaces = local_ipv4_interfaces();
    if interfaces.is_empty() {
        return;
    }

    let mut candidates = BTreeSet::new();
    for local in interfaces {
        let [a, b, c, _] = local.octets();
        for d in 1..=254u8 {
            let ip = Ipv4Addr::new(a, b, c, d);
            if ip == local {
                continue;
            }
            for port in PROBE_PORTS {
                candidates.insert((ip, *port));
            }
        }
    }

    let connect_deadline = Instant::now() + scan_timeout.min(Duration::from_secs(5));
    let mut open = BTreeSet::new();
    let mut connects = JoinSet::new();
    for (ip, port) in candidates {
        if !discovery_is_active() || Instant::now() >= connect_deadline {
            break;
        }
        while connects.len() >= SUBNET_CONNECT_CONCURRENCY {
            if let Some(Ok(Some(pair))) = connects.join_next().await {
                open.insert(pair);
            }
        }
        connects.spawn(async move {
            match timeout(
                SUBNET_CONNECT_TIMEOUT,
                TcpStream::connect(SocketAddr::from((ip, port))),
            )
            .await
            {
                Ok(Ok(_)) => Some((ip, port)),
                _ => None,
            }
        });
    }
    while let Some(result) = connects.join_next().await {
        if let Ok(Some(pair)) = result {
            open.insert(pair);
        }
    }

    if !discovery_is_active() {
        return;
    }
    if open.is_empty() {
        tracing::debug!("dlna: subnet scan found no open renderer port");
        return;
    }
    tracing::debug!(
        "dlna: subnet scan found {} open renderer port(s)",
        open.len()
    );

    let mut probes = JoinSet::new();
    for (ip, port) in open {
        while probes.len() >= SUBNET_PROBE_CONCURRENCY {
            let _ = probes.join_next().await;
        }
        probes.spawn(async move {
            let target = format!("{ip}:{port}");
            probe_and_cache_host_with_timeout(&target, SUBNET_PROBE_TIMEOUT).await
        });
    }
    while probes.join_next().await.is_some() {}
}

struct ScanSocket {
    socket: StdUdpSocket,
    local_ip: Ipv4Addr,
}

/// One scan socket per private IPv4 interface. Binding the source address and
/// setting `IP_MULTICAST_IF` makes the M-SEARCH leave on that interface
/// instead of whichever route the OS prefers (VPN, cellular, …).
fn scan_sockets() -> Vec<ScanSocket> {
    let mut sockets = Vec::new();
    for ip in local_ipv4_interfaces() {
        match bind_scan_socket(ip) {
            Ok(socket) => sockets.push(ScanSocket {
                socket,
                local_ip: ip,
            }),
            Err(e) => tracing::debug!("dlna: scan socket on {ip} failed: {e}"),
        }
    }
    if sockets.is_empty() {
        if let Ok(socket) = bind_scan_socket(Ipv4Addr::UNSPECIFIED) {
            sockets.push(ScanSocket {
                socket,
                local_ip: Ipv4Addr::UNSPECIFIED,
            });
        }
    }
    sockets
}

fn bind_scan_socket(ip: Ipv4Addr) -> std::io::Result<StdUdpSocket> {
    let socket = Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP))?;
    socket.set_reuse_address(true)?;
    socket.set_broadcast(true)?;
    socket.set_multicast_ttl_v4(4)?;
    socket.set_multicast_loop_v4(false)?;
    if !ip.is_unspecified() {
        socket.set_multicast_if_v4(&ip).ok();
    }
    socket.bind(&SocketAddr::from((ip, 0)).into())?;
    let socket: StdUdpSocket = socket.into();
    socket.set_read_timeout(Some(Duration::from_millis(120)))?;
    Ok(socket)
}

/// Every search target that can identify a renderer, plus `ssdp:all`.
const SEARCH_TARGETS: &[&str] = &[
    MEDIA_RENDERER_DEVICE_TYPE,
    DLNA_MEDIA_RENDERER_DEVICE_TYPE,
    AVTRANSPORT_SERVICE_TYPE,
    "upnp:rootdevice",
    SSDP_ALL,
];

/// Send M-SEARCH over multicast, broadcast **and** unicast, and collect
/// `LOCATION` headers until the deadline.
///
/// Unicast per-host M-SEARCH is the part that reaches renderers on networks
/// that drop multicast but still route unicast; broadcast covers the same link
/// when multicast is filtered.
fn ssdp_scan(
    scan_timeout: Duration,
    locations_tx: mpsc::UnboundedSender<String>,
) -> Result<(), String> {
    if !discovery_is_active() {
        return Ok(());
    }
    let sockets = scan_sockets();
    if sockets.is_empty() {
        return Err("no usable IPv4 interface for SSDP".to_string());
    }
    send_msearches(&sockets);

    let deadline = Instant::now() + scan_timeout;
    let resend_at = Instant::now() + Duration::from_millis(500);
    let mut resent = false;
    let mut locations: BTreeSet<String> = BTreeSet::new();
    let mut buf = [0u8; 4096];

    while Instant::now() < deadline {
        if !discovery_is_active() {
            break;
        }
        if !resent && Instant::now() >= resend_at {
            // Repeat: several renderers drop the first datagram.
            send_msearches(&sockets);
            resent = true;
        }

        let mut saw_packet = false;
        for scan_socket in &sockets {
            // Bound each pass so one chatty socket cannot starve the others.
            for _ in 0..64 {
                match scan_socket.socket.recv_from(&mut buf) {
                    Ok((len, _)) => {
                        saw_packet = true;
                        let response = String::from_utf8_lossy(&buf[..len]);
                        if let Some(location) = parse_ssdp_location(&response) {
                            if locations.insert(location.clone()) {
                                let _ = locations_tx.send(location);
                                if locations.len() >= MAX_LOCATIONS {
                                    return Ok(());
                                }
                            }
                        }
                    }
                    Err(e)
                        if e.kind() == std::io::ErrorKind::WouldBlock
                            || e.kind() == std::io::ErrorKind::TimedOut =>
                    {
                        break;
                    }
                    Err(e) => {
                        tracing::warn!("dlna: SSDP read error: {e}");
                        break;
                    }
                }
            }
        }
        if !saw_packet {
            std::thread::sleep(Duration::from_millis(20));
        }
    }

    tracing::debug!("dlna: SSDP scan collected {} location(s)", locations.len());
    Ok(())
}

fn send_msearches(sockets: &[ScanSocket]) {
    for scan_socket in sockets {
        // Multicast: the normal UPnP path.
        for target in SEARCH_TARGETS {
            let message = build_msearch(target, SSDP_MULTICAST, 2);
            let _ = scan_socket
                .socket
                .send_to(message.as_bytes(), (SSDP_MULTICAST_IP, SSDP_PORT));
        }

        // Broadcast: many networks filter multicast but pass broadcast.
        let wildcard = scan_socket.local_ip.is_unspecified();
        let broadcasts: &[Ipv4Addr] = if wildcard {
            &[Ipv4Addr::BROADCAST]
        } else {
            &[Ipv4Addr::BROADCAST, subnet_broadcast(scan_socket.local_ip)]
        };
        for host in broadcasts {
            let message = build_msearch(SSDP_ALL, &format!("{host}:{SSDP_PORT}"), 1);
            let _ = scan_socket
                .socket
                .send_to(message.as_bytes(), (*host, SSDP_PORT));
        }

        if wildcard {
            continue;
        }

        // Unicast: reach a renderer on a network that drops both multicast and
        // broadcast. One `ssdp:all` per host keeps this cheap.
        let [a, b, c, _] = scan_socket.local_ip.octets();
        for d in 1..=254u8 {
            let host = Ipv4Addr::new(a, b, c, d);
            if host == scan_socket.local_ip {
                continue;
            }
            let message = build_msearch(SSDP_ALL, &format!("{host}:{SSDP_PORT}"), 1);
            let _ = scan_socket
                .socket
                .send_to(message.as_bytes(), (host, SSDP_PORT));
        }
    }
}

/// `x.y.z.255` for the /24 around `ip` (a /16 or larger still receives the
/// limited broadcast `255.255.255.255` above).
fn subnet_broadcast(ip: Ipv4Addr) -> Ipv4Addr {
    let [a, b, c, _] = ip.octets();
    Ipv4Addr::new(a, b, c, 255)
}

/// One M-SEARCH datagram. `host` is the `HOST:` header value: the multicast
/// group for a multicast search, or the target address for a unicast one.
fn build_msearch(target: &str, host: &str, mx: u8) -> String {
    format!(
        "M-SEARCH * HTTP/1.1\r\n\
         HOST: {host}\r\n\
         MAN: \"ssdp:discover\"\r\n\
         MX: {mx}\r\n\
         ST: {target}\r\n\
         USER-AGENT: {SSDP_USER_AGENT}\r\n\r\n"
    )
}

/// Private IPv4 addresses of physical interfaces, with obvious virtual,
/// cellular and VPN interfaces filtered out.
pub(crate) fn local_ipv4_interfaces() -> Vec<Ipv4Addr> {
    let mut ips = Vec::new();
    if let Ok(interfaces) = local_ip_address::list_afinet_netifas() {
        for (name, ip) in interfaces {
            let IpAddr::V4(ip) = ip else { continue };
            if ip.is_loopback() || !is_lan_ipv4(ip) || is_virtual_interface(&name) {
                continue;
            }
            if !ips.contains(&ip) {
                ips.push(ip);
            }
        }
    }
    if ips.is_empty() {
        if let Ok(IpAddr::V4(ip)) = local_ip_address::local_ip() {
            if is_lan_ipv4(ip) && !ip.is_loopback() {
                ips.push(ip);
            }
        }
    }
    ips
}

/// RFC1918 plus the address ranges hotel/KTV networks actually hand out:
/// CGNAT (`100.64/10`) and link-local (`169.254/16`).
pub(crate) fn is_lan_ipv4(ip: Ipv4Addr) -> bool {
    let octets = ip.octets();
    ip.is_private() || ip.is_link_local() || (octets[0] == 100 && (64..=127).contains(&octets[1]))
}

fn is_virtual_interface(name: &str) -> bool {
    let name = name.to_ascii_lowercase();
    if name == "lo" || name.starts_with("lo0") {
        return true;
    }
    [
        "vmware",
        "vmnet",
        "hyperv",
        "vethernet",
        "docker",
        "veth",
        "virbr",
        "wsl",
        "virtual",
        "vpn",
        "tunnel",
        "hamachi",
        "rmnet",
        "ccmni",
        "pdp",
        "clat",
        "dummy",
        "tun",
        "tap",
        "ppp",
    ]
    .iter()
    .any(|needle| name.contains(needle))
}

/// GET a device description and turn it into a [`DlnaDevice`].
async fn fetch_description(location: String) -> Option<DlnaDevice> {
    let response = match http_request("GET", &location, &[], None).await {
        Ok(response) => response,
        Err(e) => {
            tracing::debug!("dlna: description fetch failed for {location}: {e}");
            return None;
        }
    };
    if response.status != 200 {
        tracing::debug!(
            "dlna: description for {location} answered {}",
            response.status
        );
        return None;
    }
    let body = response.body_string();
    let description = parse_device_description(&body, &location)?;
    let host = host_of(&location)?;
    let port = port_of(&location);
    Some(DlnaDevice {
        friendly_name: description.friendly_name,
        udn: if description.udn.is_empty() {
            location.clone()
        } else {
            description.udn
        },
        model: description.model,
        location,
        control_url: description.control_url,
        connection_manager_url: description.connection_manager_url,
        host,
        port,
    })
}

/// Port of an absolute URL (80 when omitted).
fn port_of(url: &str) -> u16 {
    let Some(rest) = url.split("://").nth(1) else {
        return 80;
    };
    let authority = rest.split('/').next().unwrap_or("");
    authority
        .rsplit_once(':')
        .and_then(|(_, port)| port.parse().ok())
        .unwrap_or(80)
}

// ---------------------------------------------------------------------------
// Direct probe (no SSDP)
// ---------------------------------------------------------------------------

/// Ports a renderer's device description commonly lives on, in probe order.
///
/// `1080` at `/` is the MagiConnect / TCL shape seen in the wild (the
/// renderer impersonates Windows Media Player for compatibility). `49152` is
/// the UPnP default ephemeral port; `1538` is the nonstandard port used by
/// several UPnP/DLNA examples in the wild. `80` catches appliances that fold
/// the description into their web UI. `8200`/`5000` catch a few Android-TV
/// boxes. When the caller supplies an explicit port none of these are used.
const PROBE_PORTS: &[u16] = &[1080, 1538, 49152, 49153, 49154, 80, 8200, 5000];

/// Description paths to try on each probe port, in order.
///
/// `/` first because that is where the MagiConnect/TCL renderer serves it;
/// the rest are the UPnP-spec and vendor conventions.
const PROBE_PATHS: &[&str] = &[
    "/",
    "/description.xml",
    "/rootDesc.xml",
    "/upnp/dev/description.xml",
];

/// Probe one host directly for a DLNA renderer, bypassing SSDP entirely.
///
/// SSDP is multicast; hotels, KTV rooms and isolated Wi-Fi networks routinely
/// block it, which leaves a perfectly reachable renderer invisible to
/// discovery. This path needs only a **unicast TCP** connection, so it works
/// wherever the caller can supply an address — the same reachability that
/// already lets `cast_start` drive a renderer once its control URL is known.
///
/// `target` may be:
/// * a bare host — `192.168.1.50` (every port in [`PROBE_PORTS`] is tried);
/// * `host:port` — `192.168.1.50:1080` (that port only, all [`PROBE_PATHS`]);
/// * a full URL — `http://192.168.1.50:1080/description.xml` (that exact
///   endpoint, plus the common description paths on the same origin).
///
/// Candidates are probed concurrently; the first description that exposes an
/// `AVTransport` control URL wins. A Cast device answering on 8008 is skipped
/// naturally — its description has no `AVTransport`, so it parses to `None`.
pub async fn probe_host(target: &str) -> Result<DlnaDevice, String> {
    let target = target.trim();
    if target.is_empty() {
        return Err("probe target is empty".to_string());
    }

    let locations = probe_locations(target);
    if locations.is_empty() {
        return Err(format!("no probe locations derived from '{target}'"));
    }
    tracing::debug!(
        "dlna: probing {} location(s) for '{}'",
        locations.len(),
        target
    );

    let handles: Vec<_> = locations
        .into_iter()
        .map(|location| tokio::spawn(fetch_description(location)))
        .collect();

    // The first renderer-shaped description to resolve wins; the rest keep
    // running in the background and are dropped when this returns.
    for handle in handles {
        if let Ok(Some(device)) = handle.await {
            tracing::info!(
                "dlna: probe found '{}' ({}) at {}",
                device.friendly_name,
                device.model,
                device.location
            );
            return Ok(device);
        }
    }
    Err(format!("no DLNA renderer found at '{target}'"))
}

/// Probe a host found by mDNS or the automatic subnet scan, then cache it.
///
/// Unlike the manual [`probe_host`], this is called speculatively for hosts
/// that merely look like casting receivers, so it is bounded by `budget` and
/// never surfaces a user-facing error.
pub(crate) async fn probe_and_cache_host_with_timeout(
    target: &str,
    budget: Duration,
) -> Option<DlnaDevice> {
    match timeout(budget, probe_host(target)).await {
        Ok(Ok(device)) => {
            cache_device(device.clone());
            Some(device)
        }
        Ok(Err(e)) => {
            tracing::debug!("dlna: automatic probe of '{target}' failed: {e}");
            None
        }
        Err(_) => {
            tracing::debug!("dlna: automatic probe of '{target}' timed out");
            None
        }
    }
}

/// Candidate description URLs for a probe target, de-duplicated and in
/// preference order (see [`PROBE_PORTS`] / [`PROBE_PATHS`]).
fn probe_locations(target: &str) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    let mut push = |url: String| {
        if !out.contains(&url) {
            out.push(url);
        }
    };

    // A blank target yields nothing — `probe_host` rejects it before I/O,
    // and generating `http://:1080/`-shaped URLs would only waste a round trip.
    let target = target.trim();
    if target.is_empty() {
        return out;
    }

    // A full URL is always worth trying as-is, plus its origin's common paths.
    if target.starts_with("http://") || target.starts_with("https://") {
        push(target.to_string());
        if let Some(origin) = origin_of(target) {
            for path in PROBE_PATHS {
                push(format!("{origin}{path}"));
            }
        }
        return out;
    }

    // host:port restricts the probe to that one port; a bare host tries all.
    let (host, ports) = match split_host_port(target) {
        Some((host, port)) => (host.to_string(), vec![port]),
        None => (target.to_string(), PROBE_PORTS.to_vec()),
    };
    for port in ports {
        for path in PROBE_PATHS {
            push(format!("http://{host}:{port}{path}"));
        }
    }
    out
}

/// `http://host:port` origin of a URL, for building sibling description paths.
fn origin_of(url: &str) -> Option<String> {
    let scheme = url.split("://").next()?;
    let rest = url.split("://").nth(1)?;
    let authority = rest.split('/').next()?;
    if authority.is_empty() {
        return None;
    }
    Some(format!("{scheme}://{authority}"))
}

/// Split `host:port`, returning `None` for a bare host (or a bracketless IPv6
/// literal, which has no port to split off).
fn split_host_port(target: &str) -> Option<(&str, u16)> {
    let (host, port) = target.rsplit_once(':')?;
    if host.is_empty() || host.contains('/') || port.is_empty() {
        return None;
    }
    let port: u16 = port.parse().ok()?;
    Some((host, port))
}

// ---------------------------------------------------------------------------
// AVTransport control
// ---------------------------------------------------------------------------

/// Invoke one UPnP SOAP action on a control URL.
///
/// Shared by `AVTransport` and `ConnectionManager` so the envelope, headers
/// and fault handling cannot drift between the two services.
async fn soap_call(
    control_url: &str,
    service_type: &str,
    action: &str,
    args: &str,
) -> Result<String, String> {
    let body = build_soap_envelope(action, service_type, args);
    let soap_action = format!("\"{service_type}#{action}\"");
    let headers = [
        ("Content-Type", "text/xml; charset=\"utf-8\"".to_string()),
        ("SOAPAction", soap_action),
    ];
    let response = http_request("POST", control_url, &headers, Some(body.as_bytes())).await?;
    if !(200..300).contains(&response.status) {
        return Err(format!("{control_url} answered HTTP {}", response.status));
    }
    let text = response.body_string();
    match soap_fault(&text) {
        Some(fault) => Err(fault),
        None => Ok(text),
    }
}

/// Client for one renderer's `ConnectionManager` service.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ConnectionManager {
    /// Absolute control URL from the device description.
    pub control_url: String,
}

impl ConnectionManager {
    pub fn new(control_url: impl Into<String>) -> Self {
        Self {
            control_url: control_url.into(),
        }
    }

    /// The renderer's `Sink` protocolInfo CSV (`GetProtocolInfo`).
    pub async fn sink_protocol_info(&self) -> Result<String, String> {
        let body = soap_call(
            &self.control_url,
            CONNECTION_MANAGER_SERVICE_TYPE,
            "GetProtocolInfo",
            "",
        )
        .await?;
        xml_tag_text(&body, "Sink").ok_or_else(|| {
            format!(
                "ConnectionManager at {} returned no <Sink> protocolInfo",
                self.control_url
            )
        })
    }
}

/// Ask a renderer for the largest video height it advertises.
///
/// Returns `Ok(None)` when the renderer answered but advertised no profile
/// this parser can turn into a height; callers use their own conservative
/// fallback (720p in the cast path). An error means the query itself failed.
pub async fn query_max_video_height(connection_manager_url: &str) -> Result<Option<u32>, String> {
    let manager = ConnectionManager::new(connection_manager_url);
    let sink = manager.sink_protocol_info().await?;
    Ok(max_video_height_from_protocol_info(&sink))
}

/// Largest height advertised by a `Sink` protocolInfo CSV.
///
/// The CSV is `protocol:network:contentFormat:additionalInfo` entries; the
/// DLNA profile name (`DLNA.ORG_PN=AVC_MP4_MP_HD_720p_AAC`) or an explicit
/// `RES=1920x1080` hint is what carries the picture size. Only AVC entries
/// matter because the pipeline's output is H.264; HEVC/AV1 profiles describe
/// capabilities this stream cannot use.
pub fn max_video_height_from_protocol_info(csv: &str) -> Option<u32> {
    let mut max = None;
    for entry in csv.split(',') {
        let mut fields = entry.splitn(4, ':');
        let _protocol = fields.next();
        let _network = fields.next();
        let Some(content_format) = fields.next() else {
            continue;
        };
        let content_format = content_format.trim().to_ascii_lowercase();
        if !content_format.starts_with("video/") {
            continue;
        }
        let additional = fields.next().unwrap_or("");
        // Our output is H.264. An HEVC/AV1-only profile says nothing about
        // whether this sink will take the stream we can produce, so it must
        // not raise the ceiling.
        if advertises_foreign_codec(additional) {
            continue;
        }
        // An explicit RES= is more precise than a profile class (a CIF
        // profile paired with RES=1280x720 is still a 720p sink).
        let height = res_height(additional).or_else(|| profile_height(additional));
        if let Some(h) = height {
            max = Some(max.map_or(h, |m: u32| m.max(h)));
        }
    }
    max
}

/// Whether the profile names a codec this pipeline does not output.
fn advertises_foreign_codec(additional: &str) -> bool {
    let upper = additional.to_ascii_uppercase();
    ["HEVC", "H265", "H.265", "AV1", "VP9", "VP8"]
        .iter()
        .any(|codec| upper.contains(codec))
}

/// Height class encoded in a DLNA profile name, if it names one.
fn profile_height(additional: &str) -> Option<u32> {
    let upper = additional.to_ascii_uppercase();
    let profile = upper
        .split(';')
        .find_map(|part| part.trim().strip_prefix("DLNA.ORG_PN="))
        .unwrap_or("");
    if profile.is_empty() {
        return None;
    }
    // Order matters: `HD_1080i` contains `HD`, and `FHD`/`4K` must beat the
    // generic 1080/720 checks.
    if profile.contains("4K") || profile.contains("2160") {
        Some(2160)
    } else if profile.contains("1080P") || profile.contains("FHD") {
        Some(1080)
    } else if profile.contains("1080I") {
        // Our output is progressive; treat an interlaced-only 1080p sink as
        // 720p rather than sending it a picture it may refuse.
        Some(720)
    } else if profile.contains("720") || profile.contains("HD") {
        Some(720)
    } else if profile.contains("576") {
        Some(576)
    } else if profile.contains("480") || profile.contains("SD") {
        Some(480)
    } else if profile.contains("CIF") {
        Some(288)
    } else {
        None
    }
}

/// Explicit `RES=WxH` or `RES=W,H` hint, if present.
fn res_height(additional: &str) -> Option<u32> {
    let upper = additional.to_ascii_uppercase();
    let start = upper.find("RES=")? + 4;
    let value = upper[start..]
        .split(|c: char| c == ';' || c == ':')
        .next()?
        .trim()
        .to_ascii_lowercase();
    let (_, h) = value.split_once('x').or_else(|| value.split_once(','))?;
    h.trim().parse::<u32>().ok().filter(|h| *h > 0)
}

/// Client for one renderer's `AVTransport` service.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AvTransport {
    /// Absolute control URL from the device description.
    pub control_url: String,
}

impl AvTransport {
    pub fn new(control_url: impl Into<String>) -> Self {
        Self {
            control_url: control_url.into(),
        }
    }

    /// Invoke a SOAP action with pre-rendered arguments, returning the body.
    async fn soap(&self, action: &str, args: &str) -> Result<String, String> {
        soap_call(&self.control_url, AVTRANSPORT_SERVICE_TYPE, action, args).await
    }

    /// Point the renderer at a URL and describe it with DIDL-Lite metadata.
    pub async fn set_uri(&self, uri: &str, didl_lite: &str) -> Result<(), String> {
        let args = format!(
            "<InstanceID>0</InstanceID>\
             <CurrentURI>{}</CurrentURI>\
             <CurrentURIMetaData>{}</CurrentURIMetaData>",
            xml_escape(uri),
            xml_escape(didl_lite),
        );
        self.soap("SetAVTransportURI", &args).await.map(|_| ())
    }

    pub async fn play(&self) -> Result<(), String> {
        self.soap("Play", "<InstanceID>0</InstanceID><Speed>1</Speed>")
            .await
            .map(|_| ())
    }

    pub async fn pause(&self) -> Result<(), String> {
        self.soap("Pause", "<InstanceID>0</InstanceID>")
            .await
            .map(|_| ())
    }

    pub async fn stop(&self) -> Result<(), String> {
        self.soap("Stop", "<InstanceID>0</InstanceID>")
            .await
            .map(|_| ())
    }

    /// Seek within the current media (`REL_TIME`).
    pub async fn seek(&self, position_ms: i64) -> Result<(), String> {
        let args = format!(
            "<InstanceID>0</InstanceID><Unit>REL_TIME</Unit><Target>{}</Target>",
            format_rel_time(position_ms)
        );
        self.soap("Seek", &args).await.map(|_| ())
    }

    /// Ask the renderer where it is (also the way to learn its transport state).
    pub async fn get_position_info(&self) -> Result<PositionInfo, String> {
        let body = self
            .soap("GetPositionInfo", "<InstanceID>0</InstanceID>")
            .await?;
        parse_position_info(&body)
    }

    /// Ask the renderer what it is doing: `PLAYING`, `PAUSED_PLAYBACK`, …
    pub async fn get_transport_info(&self) -> Result<String, String> {
        let body = self
            .soap("GetTransportInfo", "<InstanceID>0</InstanceID>")
            .await?;
        xml_tag_text(&body, "CurrentTransportState")
            .ok_or_else(|| "transport state missing from response".to_string())
    }
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_location_from_ssdp_response() {
        let response = "HTTP/1.1 200 OK\r\n\
                        CACHE-CONTROL: max-age=1800\r\n\
                        EXT:\r\n\
                        LOCATION: http://192.168.1.23:49152/desc.xml\r\n\
                        SERVER: Linux/4.19 UPnP/1.0 LeBo/1.0\r\n\
                        ST: urn:schemas-upnp-org:device:MediaRenderer:1\r\n\r\n";
        assert_eq!(
            parse_ssdp_location(response),
            Some("http://192.168.1.23:49152/desc.xml".to_string())
        );
    }

    #[test]
    fn location_header_is_case_insensitive_and_requires_http() {
        assert_eq!(
            parse_ssdp_location("HTTP/1.1 200 OK\r\nlocation: http://a/b\r\n\r\n"),
            Some("http://a/b".to_string())
        );
        assert_eq!(
            parse_ssdp_location("LOCATION: /relative/path\r\n\r\n"),
            None
        );
        assert_eq!(parse_ssdp_location("HTTP/1.1 200 OK\r\n\r\n"), None);
    }

    #[test]
    fn parses_a_unicast_notify_as_alive() {
        // The exact shape a KTV/hotel TV sends straight to the phone's IP:1900
        // after the venue's QR authentication.
        let notify = "NOTIFY * HTTP/1.1\r\n\
                      HOST: 239.255.255.250:1900\r\n\
                      CACHE-CONTROL: max-age=1800\r\n\
                      NTS: ssdp:alive\r\n\
                      USN: uuid:1f2e3d4c-0000-1111-2222-333344445555::urn:schemas-upnp-org:device:MediaRenderer:1\r\n\
                      LOCATION: http://192.168.1.50:49152/desc.xml\r\n\
                      SERVER: Linux/4.19 UPnP/1.0 LeBo/1.0\r\n\r\n";
        assert_eq!(
            parse_ssdp_message(notify),
            Some(SsdpMessage::Alive {
                location: "http://192.168.1.50:49152/desc.xml".into(),
                usn: Some("1f2e3d4c-0000-1111-2222-333344445555".into()),
            })
        );
    }

    #[test]
    fn parses_byebye_and_ignores_msearch_requests() {
        let byebye = "NOTIFY * HTTP/1.1\r\n\
                      NTS: ssdp:byebye\r\n\
                      USN: uuid:abc::urn:schemas-upnp-org:device:MediaRenderer:1\r\n\r\n";
        assert_eq!(
            parse_ssdp_message(byebye),
            Some(SsdpMessage::Byebye {
                location: None,
                usn: Some("abc".into()),
            })
        );

        let request = "M-SEARCH * HTTP/1.1\r\n\
                       HOST: 239.255.255.250:1900\r\n\
                       MAN: \"ssdp:discover\"\r\n\
                       MX: 2\r\n\
                       ST: ssdp:all\r\n\r\n";
        assert_eq!(parse_ssdp_message(request), None);
    }

    #[test]
    fn parses_a_200_ok_response_with_usn() {
        let response = "HTTP/1.1 200 OK\r\n\
                        USN: uuid:deadbeef::urn:schemas-upnp-org:service:AVTransport:1\r\n\
                        LOCATION: http://192.168.1.50:49152/desc.xml\r\n\
                        ST: urn:schemas-upnp-org:service:AVTransport:1\r\n\r\n";
        assert_eq!(
            parse_ssdp_message(response),
            Some(SsdpMessage::Response {
                location: "http://192.168.1.50:49152/desc.xml".into(),
                usn: Some("deadbeef".into()),
            })
        );
    }

    #[test]
    fn msearch_carries_the_required_headers() {
        let message = build_msearch(SSDP_ALL, SSDP_MULTICAST, 2);
        assert!(message.starts_with("M-SEARCH * HTTP/1.1\r\n"));
        assert!(message.contains("HOST: 239.255.255.250:1900\r\n"));
        assert!(message.contains("MAN: \"ssdp:discover\"\r\n"));
        assert!(message.contains("MX: 2\r\n"));
        assert!(message.contains("ST: ssdp:all\r\n"));
        assert!(message.contains("USER-AGENT: "));
        assert!(message.ends_with("\r\n\r\n"));

        // A unicast search points HOST at the target, not the multicast group.
        let unicast = build_msearch(SSDP_ALL, "192.168.1.50:1900", 1);
        assert!(unicast.contains("HOST: 192.168.1.50:1900\r\n"));
    }

    #[test]
    fn subnet_broadcast_is_the_slash_24_broadcast() {
        assert_eq!(
            subnet_broadcast(Ipv4Addr::new(192, 168, 1, 42)),
            Ipv4Addr::new(192, 168, 1, 255)
        );
        assert_eq!(
            subnet_broadcast(Ipv4Addr::new(10, 0, 5, 7)),
            Ipv4Addr::new(10, 0, 5, 255)
        );
    }

    #[test]
    fn virtual_and_loopback_interfaces_are_filtered() {
        for name in [
            "lo",
            "lo0",
            "docker0",
            "veth123",
            "vmnet8",
            "tun0",
            "rmnet_data0",
            "wlan0",
        ] {
            assert_eq!(
                is_virtual_interface(name),
                name != "wlan0",
                "unexpected filter verdict for {name}"
            );
        }
        assert!(!is_virtual_interface("en0"));
        assert!(!is_virtual_interface("wlp2s0"));
    }

    #[test]
    fn resolves_urls_against_base() {
        let base = "http://192.168.1.23:49152/desc.xml";
        assert_eq!(
            resolve_url(base, "/upnp/AVTransport.xml"),
            "http://192.168.1.23:49152/upnp/AVTransport.xml"
        );
        assert_eq!(
            resolve_url(base, "AVTransport.xml"),
            "http://192.168.1.23:49152/AVTransport.xml"
        );
        assert_eq!(
            resolve_url(base, "http://10.0.0.4/control"),
            "http://10.0.0.4/control"
        );
        assert_eq!(
            resolve_url("http://host:8080/a/b/desc.xml", "../control"),
            "http://host:8080/a/control"
        );
        assert_eq!(
            resolve_url("http://host:8080", "/control"),
            "http://host:8080/control"
        );
    }

    const DESCRIPTION: &str = r#"<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <specVersion><major>1</major><minor>0</minor></specVersion>
  <device>
    <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
    <friendlyName>客厅电视 LeBo</friendlyName>
    <manufacturer>LeBo &amp; Partners</manufacturer>
    <modelName>S2</modelName>
    <UDN>uuid:1f2e3d4c-0000-1111-2222-333344445555</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:RenderingControl:1</serviceType>
        <controlURL>/upnp/RenderingControl.xml</controlURL>
      </service>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>/upnp/AVTransport.xml</controlURL>
      </service>
    </serviceList>
  </device>
</root>"#;

    #[test]
    fn parses_renderer_description() {
        let parsed = parse_device_description(DESCRIPTION, "http://192.168.1.23:49152/desc.xml")
            .expect("description must parse");
        assert_eq!(parsed.friendly_name, "客厅电视 LeBo");
        assert_eq!(parsed.model, "S2");
        assert_eq!(parsed.udn, "1f2e3d4c-0000-1111-2222-333344445555");
        assert_eq!(
            parsed.control_url,
            "http://192.168.1.23:49152/upnp/AVTransport.xml"
        );
    }

    #[test]
    fn description_without_avtransport_is_rejected() {
        let xml = r#"<root><device>
            <friendlyName>Printer</friendlyName>
            <serviceList><service>
              <serviceType>urn:schemas-upnp-org:service:PrintBasic:1</serviceType>
              <controlURL>/print</controlURL>
            </service></serviceList>
        </device></root>"#;
        assert!(parse_device_description(xml, "http://192.168.1.9:8080/desc.xml").is_none());
    }

    #[test]
    fn description_uses_falls_back_to_manufacturer_and_host() {
        let xml = r#"<root><device>
            <manufacturer>SomeCo</manufacturer>
            <serviceList><service>
              <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
              <controlURL>http://192.168.1.7:6000/ctl</controlURL>
            </service></serviceList>
        </device></root>"#;
        let parsed =
            parse_device_description(xml, "http://192.168.1.7:6000/desc.xml").expect("parse");
        assert_eq!(parsed.model, "SomeCo");
        assert_eq!(parsed.friendly_name, "192.168.1.7");
        assert_eq!(parsed.control_url, "http://192.168.1.7:6000/ctl");
    }

    #[test]
    fn handles_prefixed_elements_and_empty_service() {
        let xml = r#"<root><d:device xmlns:d="urn:schemas-upnp-org:device-1-0">
            <d:friendlyName>TV</d:friendlyName>
            <d:serviceList><d:service>
              <d:serviceType>urn:schemas-upnp-org:service:AVTransport:1</d:serviceType>
              <d:controlURL>/ctl/AVTransport</d:controlURL>
            </d:service></d:serviceList>
        </d:device></root>"#;
        let parsed =
            parse_device_description(xml, "http://192.168.1.7:80/desc.xml").expect("parse");
        assert_eq!(parsed.friendly_name, "TV");
        // The port from the base URL is preserved verbatim (`:80` is legal,
        // if redundant) — the control URL is otherwise fully resolved.
        assert_eq!(parsed.control_url, "http://192.168.1.7:80/ctl/AVTransport");
    }

    #[test]
    fn unescapes_xml_entities() {
        assert_eq!(xml_unescape("A &amp; B"), "A & B");
        assert_eq!(xml_unescape("&lt;tag&gt;"), "<tag>");
        assert_eq!(xml_unescape("&#65;&#x42;"), "AB");
        assert_eq!(xml_unescape("no entities"), "no entities");
        assert_eq!(xml_unescape("bare & not an entity"), "bare & not an entity");
    }

    #[test]
    fn escapes_for_embedding() {
        assert_eq!(xml_escape("a<b>&\"c\""), "a&lt;b&gt;&amp;&quot;c&quot;");
    }

    #[test]
    fn didl_lite_describes_the_media() {
        let didl = build_didl_lite(
            "Song & Co",
            "http://192.168.1.2:8765/cast/media/tok",
            "video/mp4",
            upnp_class_for("video/mp4"),
            Some(1234),
        );
        assert!(didl.contains("<upnp:class>object.item.videoItem</upnp:class>"));
        assert!(didl.contains("Song &amp; Co"));
        assert!(didl.contains("protocolInfo=\"http-get:*:video/mp4:*\""));
        assert!(didl.contains("size=\"1234\""));
        assert!(didl.contains("http://192.168.1.2:8765/cast/media/tok"));
        assert_eq!(
            upnp_class_for("audio/mpeg"),
            "object.item.audioItem.musicTrack"
        );
        assert_eq!(upnp_class_for("image/png"), "object.item.imageItem.photo");
    }

    #[test]
    fn soap_envelope_carries_action_and_args() {
        let envelope = build_soap_envelope(
            "Play",
            AVTRANSPORT_SERVICE_TYPE,
            "<InstanceID>0</InstanceID>",
        );
        assert!(
            envelope.contains("<u:Play xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\">")
        );
        assert!(envelope.contains("<InstanceID>0</InstanceID>"));
        assert!(envelope.contains("s:Envelope"));
        assert!(envelope.starts_with("<?xml"));
    }

    #[test]
    fn rel_time_roundtrip() {
        assert_eq!(format_rel_time(0), "00:00:00");
        assert_eq!(format_rel_time(65_000), "00:01:05");
        assert_eq!(format_rel_time(3_723_000), "01:02:03");
        assert_eq!(format_rel_time(-5), "00:00:00");

        assert_eq!(parse_rel_time("00:00:00"), Some(0));
        assert_eq!(parse_rel_time("0:01:05"), Some(65_000));
        assert_eq!(parse_rel_time("1:02:03.500"), Some(3_723_500));
        assert_eq!(parse_rel_time("0:00:01.25"), Some(1_250));
        assert_eq!(parse_rel_time("N/A"), None);
    }

    #[test]
    fn parses_position_info() {
        let xml = r#"<?xml version="1.0"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
  <s:Body>
    <u:GetPositionInfoResponse xmlns:u="urn:schemas-upnp-org:service:AVTransport:1">
      <Track>1</Track>
      <TrackDuration>0:04:00</TrackDuration>
      <TrackURI>http://192.168.1.2:8765/cast/media/tok</TrackURI>
      <RelTime>0:01:30</RelTime>
      <AbsTime>0:01:30</AbsTime>
    </u:GetPositionInfoResponse>
  </s:Body>
</s:Envelope>"#;
        let info = parse_position_info(xml).expect("position info parses");
        assert_eq!(info.track, 1);
        assert_eq!(info.duration_ms, 240_000);
        assert_eq!(info.rel_time_ms, 90_000);
        assert_eq!(info.abs_time_ms, 90_000);
        assert_eq!(info.entry, "http://192.168.1.2:8765/cast/media/tok");
    }

    #[test]
    fn soap_fault_becomes_an_error() {
        let fault = r#"<?xml version="1.0"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
  <s:Body>
    <s:Fault>
      <faultcode>s:Client</faultcode>
      <faultstring>UPnPError</faultstring>
      <detail>
        <UPnPError xmlns="urn:schemas-upnp-org:control-1-0">
          <errorCode>701</errorCode>
          <errorDescription>Transition not available</errorDescription>
        </UPnPError>
      </detail>
    </s:Fault>
  </s:Body>
</s:Envelope>"#;
        let message = soap_fault(fault).expect("fault detected");
        assert!(message.contains("UPnP error 701"), "{message}");
        assert!(message.contains("Transition not available"), "{message}");
        assert!(parse_position_info(fault).is_err());

        let ok = "<u:PlayResponse xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\"/>";
        assert!(soap_fault(ok).is_none());
    }

    #[test]
    fn parses_http_response_with_chunked_body() {
        let raw = b"HTTP/1.1 200 OK\r\n\
                    Content-Type: text/xml\r\n\
                    Transfer-Encoding: chunked\r\n\r\n\
                    5\r\nhello\r\n6\r\n world\r\n0\r\n\r\n";
        let response = parse_http_response(raw).expect("parses");
        assert_eq!(response.status, 200);
        assert_eq!(response.header("content-type"), Some("text/xml"));
        assert_eq!(response.body_string(), "hello world");
    }

    #[test]
    fn parses_http_response_with_content_length() {
        let raw = b"HTTP/1.1 404 Not Found\r\nContent-Length: 9\r\n\r\nnot found";
        let response = parse_http_response(raw).expect("parses");
        assert_eq!(response.status, 404);
        assert_eq!(response.body_string(), "not found");
    }

    #[test]
    fn endpoints_parse_host_port_and_path() {
        assert_eq!(
            parse_endpoint("http://192.168.1.5:8080/a/b?x=1").unwrap(),
            Endpoint {
                host: "192.168.1.5".into(),
                port: 8080,
                path: "/a/b?x=1".into()
            }
        );
        assert_eq!(
            parse_endpoint("http://example.com").unwrap(),
            Endpoint {
                host: "example.com".into(),
                port: 80,
                path: "/".into()
            }
        );
        assert!(parse_endpoint("https://example.com").is_err());
        assert!(parse_endpoint("mailto:x").is_err());
    }

    #[tokio::test]
    async fn http_client_posts_soap_to_a_local_server() {
        use axum::{routing::post, Router};

        let app = Router::new().route(
            "/ctl/AVTransport",
            post(|body: String| async move {
                // The action name must appear in both the envelope and the
                // SOAPAction header the client sends.
                assert!(body.contains("<u:Play"), "envelope: {body}");
                assert!(body.contains("<InstanceID>0</InstanceID>"));
                (
                    [(
                        axum::http::header::CONTENT_TYPE,
                        "text/xml; charset=\"utf-8\"",
                    )],
                    "<?xml version=\"1.0\"?><u:PlayResponse \
                     xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\"/>",
                )
            }),
        );

        let listener = tokio::net::TcpListener::bind("127.0.0.1:0")
            .await
            .expect("bind");
        let addr = listener.local_addr().expect("local addr");
        tokio::spawn(async move {
            axum::serve(listener, app).await.expect("serve");
        });

        let transport = AvTransport::new(format!("http://{addr}/ctl/AVTransport"));
        transport.play().await.expect("play succeeds");
    }

    #[tokio::test]
    async fn avtransport_surfaces_upnp_faults() {
        use axum::{routing::post, Router};

        let app = Router::new().route(
            "/ctl",
            post(|| async {
                (
                    [(
                        axum::http::header::CONTENT_TYPE,
                        "text/xml; charset=\"utf-8\"",
                    )],
                    "<?xml version=\"1.0\"?><s:Envelope \
                     xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\"><s:Body>\
                     <s:Fault><faultstring>UPnPError</faultstring><detail>\
                     <UPnPError><errorCode>701</errorCode>\
                     <errorDescription>Transition not available</errorDescription>\
                     </UPnPError></detail></s:Fault></s:Body></s:Envelope>",
                )
            }),
        );

        let listener = tokio::net::TcpListener::bind("127.0.0.1:0")
            .await
            .expect("bind");
        let addr = listener.local_addr().expect("local addr");
        tokio::spawn(async move {
            axum::serve(listener, app).await.expect("serve");
        });

        let transport = AvTransport::new(format!("http://{addr}/ctl"));
        let err = transport.play().await.expect_err("fault surfaces");
        assert!(err.contains("UPnP error 701"), "{err}");
    }

    // --- direct probe (no SSDP) ------------------------------------------

    #[test]
    fn probe_locations_expands_a_bare_host_across_ports_and_paths() {
        let locations = probe_locations("192.168.1.50");
        // Every port × every path, de-duplicated, and the MagiConnect shape
        // (port 1080 at `/`) must be among them.
        assert!(locations.contains(&"http://192.168.1.50:1080/".to_string()));
        assert!(locations.contains(&"http://192.168.1.50:49152/description.xml".to_string()));
        assert!(locations.contains(&"http://192.168.1.50:80/".to_string()));
        // No duplicates.
        let unique: std::collections::HashSet<_> = locations.iter().collect();
        assert_eq!(unique.len(), locations.len());
    }

    #[test]
    fn probe_locations_with_an_explicit_port_stays_on_that_port() {
        let locations = probe_locations("192.168.1.50:1080");
        assert!(!locations.is_empty());
        for location in &locations {
            assert!(
                location.starts_with("http://192.168.1.50:1080/"),
                "stayed on the given port: {location}"
            );
        }
        // The root path is tried first — that is where MagiConnect serves it.
        assert_eq!(locations[0], "http://192.168.1.50:1080/");
    }

    #[test]
    fn probe_locations_uses_a_full_url_as_is_plus_its_origin() {
        let locations = probe_locations("http://192.168.1.50:1080/custom.xml");
        // The exact URL is first, then the common paths on the same origin.
        assert_eq!(locations[0], "http://192.168.1.50:1080/custom.xml");
        assert!(locations.contains(&"http://192.168.1.50:1080/".to_string()));
        // Never escapes the given origin.
        for location in &locations {
            assert!(location.starts_with("http://192.168.1.50:1080/"));
        }
    }

    #[test]
    fn split_host_port_separates_host_and_port() {
        assert_eq!(
            split_host_port("192.168.1.50:1080"),
            Some(("192.168.1.50", 1080))
        );
        // A bare host has no port to split off.
        assert_eq!(split_host_port("192.168.1.50"), None);
        // A path means this is not a bare host:port.
        assert_eq!(split_host_port("192.168.1.50/path"), None);
        // Non-numeric port is rejected.
        assert_eq!(split_host_port("host:abc"), None);
    }

    #[test]
    fn origin_of_keeps_scheme_host_and_port() {
        assert_eq!(
            origin_of("http://192.168.1.50:1080/description.xml"),
            Some("http://192.168.1.50:1080".to_string())
        );
        assert_eq!(
            origin_of("http://example.com/a/b"),
            Some("http://example.com".to_string())
        );
        assert_eq!(origin_of("not-a-url"), None);
    }

    #[tokio::test]
    async fn probe_host_finds_a_renderer_serving_its_description() {
        use axum::{routing::get, Router};

        // A MagiConnect/TCL-shaped description: Windows Media Player
        // impersonation, AVTransport at a sub-path, served at `/`.
        let description = r#"<?xml version="1.0" encoding="UTF-8"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <deviceType>urn:schemas-upnp-org:device:MediaRenderer:1</deviceType>
    <friendlyName>TCL Smart TV</friendlyName>
    <manufacturer>Microsoft Corporation</manufacturer>
    <modelName>Windows Media Player</modelName>
    <UDN>uuid:bf3c3ffd-777e-4d76-bdb8-e7ed7be7fefe</UDN>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>AVTransport/bf3c3ffd/control</controlURL>
      </service>
    </serviceList>
  </device>
</root>"#;

        let app = Router::new().route("/", get(move || async move { description.to_string() }));

        let listener = tokio::net::TcpListener::bind("127.0.0.1:0")
            .await
            .expect("bind");
        let addr = listener.local_addr().expect("local addr");
        tokio::spawn(async move {
            axum::serve(listener, app).await.expect("serve");
        });

        // host:port form — the probe must find the renderer at `/`.
        let device = probe_host(&addr.to_string()).await.expect("found");
        assert_eq!(device.friendly_name, "TCL Smart TV");
        assert_eq!(device.host, addr.ip().to_string());
        assert_eq!(device.port, addr.port());
        // The control URL is resolved against the description's base.
        assert_eq!(
            device.control_url,
            format!("http://{addr}/AVTransport/bf3c3ffd/control")
        );
    }

    #[tokio::test]
    async fn probe_host_rejects_a_host_with_no_renderer() {
        // Bind a port then drop the listener, so the port is closed: the
        // probe must fail cleanly rather than hang or panic.
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0")
            .await
            .expect("bind");
        let addr = listener.local_addr().expect("local addr");
        drop(listener);

        let err = probe_host(&format!("{addr}/"))
            .await
            .expect_err("no renderer");
        assert!(err.contains("no DLNA renderer"), "{err}");
    }

    #[test]
    fn probe_host_rejects_an_empty_target() {
        // Synchronous guard: an empty target is rejected before any I/O.
        assert!(probe_locations("").is_empty());
    }

    #[tokio::test]
    async fn stopping_discovery_without_a_session_is_idempotent() {
        // Closing a picker that never bound a listener (or closing it twice)
        // must be a no-op, and must leave the next open free to start.
        stop_discovery_listeners().await;
        assert!(!discovery_is_active());
        stop_discovery_listeners().await;
        assert!(!discovery_is_active());
    }
}

#[cfg(test)]
mod device_model_tests {
    use super::*;
    use crate::state::{CastDevice, PROTOCOL_DLNA};

    #[test]
    fn dlna_devices_convert_with_their_control_url() {
        let dlna = DlnaDevice {
            friendly_name: "客厅电视".into(),
            udn: "1f2e3d4c".into(),
            model: "S2".into(),
            location: "http://192.168.1.23:49152/desc.xml".into(),
            control_url: "http://192.168.1.23:49152/upnp/AVTransport.xml".into(),
            connection_manager_url: Some(
                "http://192.168.1.23:49152/upnp/ConnectionManager.xml".into(),
            ),
            host: "192.168.1.23".into(),
            port: 49152,
        };
        let device = CastDevice::from(dlna);
        assert_eq!(device.protocol, PROTOCOL_DLNA);
        assert!(device.is_dlna());
        assert_eq!(
            device.control_url.as_deref(),
            Some("http://192.168.1.23:49152/upnp/AVTransport.xml")
        );
        assert_eq!(device.uuid, "1f2e3d4c");
        assert_eq!(device.friendly_name, "客厅电视");
    }
}

#[cfg(test)]
mod capability_tests {
    use super::*;

    #[test]
    fn description_captures_both_avtransport_and_connection_manager() {
        let xml = r#"<?xml version="1.0"?>
<root xmlns="urn:schemas-upnp-org:device-1-0">
  <device>
    <friendlyName>KTV TV</friendlyName>
    <UDN>uuid:abc</UDN>
    <modelName>S2</modelName>
    <serviceList>
      <service>
        <serviceType>urn:schemas-upnp-org:service:ConnectionManager:1</serviceType>
        <controlURL>/upnp/ConnectionManager.xml</controlURL>
      </service>
      <service>
        <serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType>
        <controlURL>/upnp/AVTransport.xml</controlURL>
      </service>
    </serviceList>
  </device>
</root>"#;
        let description = parse_device_description(xml, "http://192.168.1.20:49152/desc.xml")
            .expect("renderer description");
        assert_eq!(
            description.control_url,
            "http://192.168.1.20:49152/upnp/AVTransport.xml"
        );
        assert_eq!(
            description.connection_manager_url.as_deref(),
            Some("http://192.168.1.20:49152/upnp/ConnectionManager.xml")
        );
    }

    #[test]
    fn sink_protocol_info_maps_avc_profiles_to_heights() {
        let csv = "\
http-get:*:video/mp4:DLNA.ORG_PN=AVC_MP4_MP_SD_AAC,,\
http-get:*:video/mp4:DLNA.ORG_PN=AVC_MP4_MP_HD_720p_AAC,,\
http-get:*:video/mp4:DLNA.ORG_PN=AVC_MP4_MP_HD_1080i_AAC,,\
http-get:*:video/mp4:DLNA.ORG_PN=AVC_MP4_MP_FHD_1080p_AAC,,\
http-get:*:video/mp4:DLNA.ORG_PN=AVC_MP4_MP_4K_2160p_AAC,,\
http-get:*:video/mp4:DLNA.ORG_PN=HEVC_MP4_MP_4K_2160p_AAC,,\
http-get:*:audio/mpeg:DLNA.ORG_PN=MP3,,";
        assert_eq!(max_video_height_from_protocol_info(csv), Some(2160));
        // HEVC is ignored even when it advertises 4K: our output is H.264.
        let hevc = "http-get:*:video/mp4:DLNA.ORG_PN=HEVC_MP4_MP_4K_2160p_AAC";
        assert_eq!(max_video_height_from_protocol_info(hevc), None);
    }

    #[test]
    fn sink_protocol_info_reads_resolution_hints_and_unknown_is_none() {
        assert_eq!(
            max_video_height_from_protocol_info(
                "http-get:*:video/mp4:DLNA.ORG_PN=AVC_MP4_BL_CIF15_AAC;RES=1280x720"
            ),
            Some(720)
        );
        assert_eq!(
            max_video_height_from_protocol_info("http-get:*:video/mp4:RES=1920x1080"),
            Some(1080)
        );
        assert_eq!(
            max_video_height_from_protocol_info("http-get:*:video/mp4:DLNA.ORG_PN=UNKNOWN"),
            None
        );
        assert_eq!(
            max_video_height_from_protocol_info("http-get:*:audio/mpeg:*"),
            None
        );
    }
}
