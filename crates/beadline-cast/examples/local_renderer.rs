//! Local DLNA MediaRenderer for exercising beadline casts from this PC.
//!
//! **Diagnostic only — not a deliverable.** This is a test renderer: it
//! advertises a MediaRenderer over SSDP, accepts the AVTransport /
//! ConnectionManager / RenderingControl SOAP calls the app makes, and plays
//! the pushed HLS URL with mpv. It does not claim picture/lyric fidelity and
//! is not part of the shipping cast path.
//!
//! Why this exists: the app's real target is a black-box TV. A local DMR lets
//! us run the *actual* `CastViewModel -> cast_start -> HLS -> renderer` path
//! on the LAN, including the phone's `CastForegroundService`, without needing
//! the venue TV. The renderer is deliberately small and inspectable.
//!
//! Run:
//!
//! ```text
//! nix develop --command cargo run -p beadline-cast --example local_renderer
//! nix develop --command cargo run -p beadline-cast --example local_renderer -- --no-video --mute
//! ```
//!
//! The phone should discover it as "Beadline Local Renderer". If SSDP is
//! blocked, use the printed `http://<ip>:49152/description.xml` address in
//! the cast sheet's manual field.
//!
//! Some Wi-Fi APs block phone -> PC TCP (client isolation) even when ping
//! works. In that case forward a phone-local port over USB:
//!
//! ```text
//! adb reverse tcp:80 tcp:49152
//! ```
//!
//! then enter `127.0.0.1` in the cast sheet. The description advertises
//! relative service URLs, so the control calls follow the host used to fetch
//! it instead of the LAN address printed by SSDP. The HLS/MP4 URL still
//! points at the phone, and the PC fetches that directly.

use std::error::Error;
use std::net::{IpAddr, Ipv4Addr, SocketAddr, SocketAddrV4, UdpSocket as StdUdpSocket};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicU8, Ordering};
use std::sync::Arc;
use std::time::Duration;

use axum::body::Bytes;
use axum::extract::State;
use axum::http::{header, HeaderMap};
use axum::response::{IntoResponse, Response};
use axum::routing::{get, post};
use axum::Router;
use beadline_cast::dlna::xml_unescape;
use serde_json::{json, Value};
use socket2::{Domain, Protocol, Socket, Type};
use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
use tokio::net::{TcpListener, UdpSocket, UnixStream};
use tokio::process::{Child, Command};
use tokio::sync::Mutex;
use tokio::time::{sleep, timeout, Instant};

const SSDP_MULTICAST: &str = "239.255.255.250:1900";
const SSDP_MULTICAST_IP: Ipv4Addr = Ipv4Addr::new(239, 255, 255, 250);
const SSDP_PORT: u16 = 1900;
const DEFAULT_PORT: u16 = 49152;

const AVT: &str = "urn:schemas-upnp-org:service:AVTransport:1";
const CM: &str = "urn:schemas-upnp-org:service:ConnectionManager:1";
const RCS: &str = "urn:schemas-upnp-org:service:RenderingControl:1";
const MEDIA_RENDERER: &str = "urn:schemas-upnp-org:device:MediaRenderer:1";
const DLNA_MEDIA_RENDERER: &str = "urn:dlna-org:device:MediaRenderer:1";

#[derive(Debug, Clone)]
struct Options {
    ip: Option<Ipv4Addr>,
    port: u16,
    name: String,
    no_video: bool,
    mute: bool,
    no_ssdp: bool,
    mpv: String,
}

impl Default for Options {
    fn default() -> Self {
        Self {
            ip: None,
            port: DEFAULT_PORT,
            name: "Beadline Local Renderer".into(),
            no_video: false,
            mute: false,
            no_ssdp: false,
            mpv: "mpv".into(),
        }
    }
}

#[derive(Debug, Default, Clone)]
struct TransportState {
    uri: Option<String>,
    metadata: String,
    next_uri: Option<String>,
    next_metadata: String,
    /// A `Seek` that arrived before mpv had a loaded file. Applied after the
    /// first `Play`, when the app seeks a raw file before starting it.
    pending_seek: Option<f64>,
}

struct Renderer {
    name: String,
    uuid: String,
    base_url: String,
    mpv: Mutex<Mpv>,
    transport: Mutex<TransportState>,
    volume: AtomicU8,
    muted: AtomicBool,
}

struct Mpv {
    reader: BufReader<UnixStream>,
    next_id: u64,
    child: Child,
    socket: PathBuf,
}

impl Mpv {
    async fn spawn(options: &Options) -> Result<Self, String> {
        let socket = std::env::temp_dir().join(format!(
            "beadline-dmr-{}-{}.sock",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map(|d| d.as_nanos())
                .unwrap_or(0)
        ));
        let _ = std::fs::remove_file(&socket);

        let mut command = Command::new(&options.mpv);
        command
            .arg("--no-config")
            .arg("--no-terminal")
            .arg("--idle=yes")
            .arg("--keep-open=no")
            .arg("--pause=yes")
            .arg("--cache=yes")
            .arg("--msg-level=all=warn")
            .arg("--audio-client-name=beadline-dmr")
            .arg(format!("--input-ipc-server={}", socket.display()));
        if options.no_video {
            command.arg("--vo=null").arg("--force-window=no");
        } else {
            command.arg("--force-window=yes");
        }
        if options.mute {
            command.arg("--mute=yes").arg("--ao=null");
        }
        command.kill_on_drop(true);
        let child = command
            .spawn()
            .map_err(|e| format!("spawn '{}': {e}", options.mpv))?;

        let mut last = String::new();
        for _ in 0..60 {
            match UnixStream::connect(&socket).await {
                Ok(stream) => {
                    return Ok(Self {
                        reader: BufReader::new(stream),
                        next_id: 0,
                        child,
                        socket,
                    });
                }
                Err(e) => {
                    last = e.to_string();
                    sleep(Duration::from_millis(100)).await;
                }
            }
        }
        Err(format!(
            "mpv did not create IPC socket {}: {last}",
            socket.display()
        ))
    }

    async fn request(&mut self, command: Vec<Value>) -> Result<Value, String> {
        self.next_id += 1;
        let id = self.next_id;
        let mut line = serde_json::to_string(&json!({
            "command": command,
            "request_id": id,
        }))
        .map_err(|e| e.to_string())?;
        line.push('\n');
        self.reader
            .get_mut()
            .write_all(line.as_bytes())
            .await
            .map_err(|e| e.to_string())?;

        let deadline = Instant::now() + Duration::from_secs(10);
        loop {
            let mut response = String::new();
            let read = timeout(
                deadline.saturating_duration_since(Instant::now()),
                self.reader.read_line(&mut response),
            )
            .await
            .map_err(|_| "mpv IPC timed out".to_string())?
            .map_err(|e| e.to_string())?;
            if read == 0 {
                return Err("mpv closed its IPC socket".into());
            }
            let value: Value = serde_json::from_str(response.trim()).map_err(|e| e.to_string())?;
            if value.get("request_id").and_then(Value::as_u64) != Some(id) {
                continue;
            }
            let error = value
                .get("error")
                .and_then(Value::as_str)
                .unwrap_or("success");
            if error != "success" {
                return Err(format!("mpv: {error}"));
            }
            return Ok(value.get("data").cloned().unwrap_or(Value::Null));
        }
    }

    async fn property(&mut self, name: &str) -> Option<Value> {
        self.request(vec![json!("get_property"), json!(name)])
            .await
            .ok()
    }

    async fn number_property(&mut self, name: &str) -> Option<f64> {
        self.property(name).await?.as_f64()
    }

    async fn bool_property(&mut self, name: &str) -> Option<bool> {
        self.property(name).await?.as_bool()
    }

    async fn set_property(&mut self, name: &str, value: Value) -> Result<(), String> {
        self.request(vec![json!("set_property"), json!(name), value])
            .await
            .map(|_| ())
    }

    async fn load(&mut self, uri: &str) -> Result<(), String> {
        self.request(vec![json!("loadfile"), json!(uri), json!("replace")])
            .await?;
        // SetAVTransportURI is not Play; keep the first frame paused until the
        // controller calls Play.
        self.set_property("pause", json!(true)).await
    }

    async fn play(&mut self) -> Result<(), String> {
        self.set_property("pause", json!(false)).await
    }

    async fn pause(&mut self) -> Result<(), String> {
        self.set_property("pause", json!(true)).await
    }

    async fn stop(&mut self) -> Result<(), String> {
        self.request(vec![json!("stop")]).await.map(|_| ())
    }

    async fn seek(&mut self, seconds: f64) -> Result<(), String> {
        self.request(vec![json!("seek"), json!(seconds), json!("absolute")])
            .await
            .map(|_| ())
    }

    async fn position(&mut self) -> f64 {
        self.number_property("time-pos").await.unwrap_or(0.0)
    }

    async fn duration(&mut self) -> f64 {
        self.number_property("duration").await.unwrap_or(0.0)
    }

    async fn volume(&mut self) -> Option<u8> {
        self.number_property("volume")
            .await
            .map(|v| v.clamp(0.0, 100.0) as u8)
    }

    async fn set_volume(&mut self, volume: u8) -> Result<(), String> {
        self.set_property("volume", json!(volume)).await
    }

    async fn muted(&mut self) -> Option<bool> {
        self.bool_property("mute").await
    }

    async fn set_muted(&mut self, muted: bool) -> Result<(), String> {
        self.set_property("mute", json!(muted)).await
    }

    async fn state(&mut self) -> &'static str {
        if self.bool_property("idle-active").await.unwrap_or(true) {
            return "STOPPED";
        }
        if self.bool_property("eof-reached").await.unwrap_or(false) {
            return "STOPPED";
        }
        if self.bool_property("pause").await.unwrap_or(true) {
            "PAUSED_PLAYBACK"
        } else {
            "PLAYING"
        }
    }

    fn pid(&self) -> u32 {
        self.child.id().unwrap_or(0)
    }
}

impl Drop for Mpv {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.socket);
    }
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn Error>> {
    let options = parse_args()?;
    let ip = options.ip.unwrap_or_else(|| {
        local_ip_address::local_ip()
            .ok()
            .and_then(|ip| match ip {
                IpAddr::V4(ip) => Some(ip),
                IpAddr::V6(_) => None,
            })
            .unwrap_or(Ipv4Addr::LOCALHOST)
    });
    if ip.is_loopback() {
        eprintln!(
            "warning: local_ip() returned loopback; pass --ip <LAN IPv4> so the phone can reach this renderer"
        );
    }
    let base_url = format!("http://{ip}:{}", options.port);
    let uuid = format!("uuid:{}", uuid::Uuid::new_v4());
    let renderer = Arc::new(Renderer {
        name: options.name.clone(),
        uuid: uuid.clone(),
        base_url: base_url.clone(),
        mpv: Mutex::new(Mpv::spawn(&options).await?),
        transport: Mutex::new(TransportState::default()),
        volume: AtomicU8::new(100),
        muted: AtomicBool::new(options.mute),
    });

    if !options.no_ssdp {
        if let Err(e) = spawn_ssdp(renderer.clone(), ip).await {
            eprintln!("SSDP unavailable: {e}");
            eprintln!("manual address: {base_url}/description.xml");
        }
    }

    let app = Router::new()
        .route("/", get(status))
        .route("/status", get(status))
        .route("/description.xml", get(description))
        .route("/avt.xml", get(avt_scpd))
        .route("/cm.xml", get(cm_scpd))
        .route("/rcs.xml", get(rcs_scpd))
        .route("/control/avt", post(avt_control))
        .route("/control/cm", post(cm_control))
        .route("/control/rcs", post(rcs_control))
        .with_state(renderer.clone());

    let listener = TcpListener::bind((Ipv4Addr::UNSPECIFIED, options.port)).await?;
    println!("renderer: {} ({uuid})", options.name);
    println!("description: {base_url}/description.xml");
    println!("control:     {base_url}/control/avt");
    println!("status:      {base_url}/status");
    println!(
        "mpv:         {} (pid {})",
        options.mpv,
        renderer.mpv.lock().await.pid()
    );
    println!(
        "ssdp:        {}",
        if options.no_ssdp { "off" } else { "on" }
    );
    axum::serve(listener, app).await?;
    Ok(())
}

fn parse_args() -> Result<Options, Box<dyn Error>> {
    let mut options = Options::default();
    let mut args = std::env::args().skip(1);
    while let Some(arg) = args.next() {
        match arg.as_str() {
            "--ip" => {
                let value = args.next().ok_or("--ip needs an IPv4 address")?;
                options.ip = Some(value.parse()?);
            }
            "--port" => {
                options.port = args.next().ok_or("--port needs a number")?.parse()?;
            }
            "--name" => {
                options.name = args.next().ok_or("--name needs a value")?;
            }
            "--no-video" => options.no_video = true,
            "--mute" => options.mute = true,
            "--no-ssdp" => options.no_ssdp = true,
            "--mpv" => {
                options.mpv = args.next().ok_or("--mpv needs a path")?;
            }
            "--help" | "-h" => {
                println!(
                    "usage: local_renderer [--ip ADDR] [--port N] [--name NAME]\n\
                     \x20                    [--no-video] [--mute] [--no-ssdp] [--mpv PATH]"
                );
                std::process::exit(0);
            }
            other => return Err(format!("unknown argument: {other}").into()),
        }
    }
    Ok(options)
}

async fn status(State(renderer): State<Arc<Renderer>>) -> Response {
    let mut mpv = renderer.mpv.lock().await;
    let state = mpv.state().await;
    let position = mpv.position().await;
    let duration = mpv.duration().await;
    let volume = mpv.volume().await.unwrap_or(0);
    let muted = mpv.muted().await.unwrap_or(false);
    let pid = mpv.pid();
    drop(mpv);
    let uri = renderer.transport.lock().await.uri.clone();
    json_response(json!({
        "name": renderer.name,
        "uuid": renderer.uuid,
        "base_url": renderer.base_url,
        "uri": uri,
        "state": state,
        "position": position,
        "duration": duration,
        "volume": volume,
        "muted": muted,
        "mpv_pid": pid,
    }))
}

async fn description(State(renderer): State<Arc<Renderer>>) -> Response {
    // Relative service URLs resolve against whatever host the client used to
    // fetch the description. That keeps manual `127.0.0.1:49152` working over
    // `adb reverse` while SSDP still advertises the LAN address in LOCATION.
    let xml = format!(
        r#"<?xml version="1.0" encoding="utf-8"?>
<root xmlns="urn:schemas-upnp-org:device-1-0" xmlns:dlna="urn:schemas-dlna-org:device-1-0">
  <specVersion><major>1</major><minor>0</minor></specVersion>
  <device>
    <deviceType>{MEDIA_RENDERER}</deviceType>
    <friendlyName>{}</friendlyName>
    <manufacturer>beadline</manufacturer>
    <modelDescription>Local DLNA test renderer</modelDescription>
    <modelName>Beadline Local Renderer</modelName>
    <modelNumber>1</modelNumber>
    <serialNumber>{}</serialNumber>
    <UDN>{}</UDN>
    <dlna:X_DLNADOC>DMR-1.50</dlna:X_DLNADOC>
    <serviceList>
      <service>
        <serviceType>{CM}</serviceType>
        <serviceId>urn:upnp-org:serviceId:ConnectionManager</serviceId>
        <SCPDURL>/cm.xml</SCPDURL>
        <controlURL>/control/cm</controlURL>
        <eventSubURL>/event/cm</eventSubURL>
      </service>
      <service>
        <serviceType>{AVT}</serviceType>
        <serviceId>urn:upnp-org:serviceId:AVTransport</serviceId>
        <SCPDURL>/avt.xml</SCPDURL>
        <controlURL>/control/avt</controlURL>
        <eventSubURL>/event/avt</eventSubURL>
      </service>
      <service>
        <serviceType>{RCS}</serviceType>
        <serviceId>urn:upnp-org:serviceId:RenderingControl</serviceId>
        <SCPDURL>/rcs.xml</SCPDURL>
        <controlURL>/control/rcs</controlURL>
        <eventSubURL>/event/rcs</eventSubURL>
      </service>
    </serviceList>
  </device>
</root>"#,
        xml_escape(&renderer.name),
        xml_escape(&renderer.uuid),
        xml_escape(&renderer.uuid),
    );
    xml_response(xml)
}

async fn avt_scpd() -> Response {
    xml_response(scpd(
        &[
            "SetAVTransportURI",
            "SetNextAVTransportURI",
            "Play",
            "Pause",
            "Stop",
            "Seek",
            "GetTransportInfo",
            "GetPositionInfo",
            "GetMediaInfo",
            "GetTransportSettings",
            "GetDeviceCapabilities",
            "GetCurrentTransportActions",
            "SetPlayMode",
        ],
        &[
            ("TransportState", "string", false),
            ("TransportStatus", "string", false),
            ("TransportPlaySpeed", "string", false),
            ("CurrentTransportActions", "string", false),
            ("CurrentURI", "string", false),
            ("CurrentURIMetaData", "string", false),
            ("NextURI", "string", false),
            ("NextURIMetaData", "string", false),
            ("PlayMode", "string", false),
        ],
    ))
}

async fn cm_scpd() -> Response {
    xml_response(scpd(
        &[
            "GetProtocolInfo",
            "GetCurrentConnectionIDs",
            "GetCurrentConnectionInfo",
        ],
        &[
            ("SourceProtocolInfo", "string", false),
            ("SinkProtocolInfo", "string", false),
            ("CurrentConnectionIDs", "string", false),
        ],
    ))
}

async fn rcs_scpd() -> Response {
    xml_response(scpd(
        &["GetVolume", "SetVolume", "GetMute", "SetMute"],
        &[
            ("Volume", "ui2", false),
            ("Mute", "boolean", false),
            ("PresetNameList", "string", false),
        ],
    ))
}

async fn avt_control(
    State(renderer): State<Arc<Renderer>>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let (service, action) = soap_action(&headers);
    if service != AVT {
        return soap_fault(401, "Invalid Action");
    }
    let body = String::from_utf8_lossy(&body);
    let result = match action.as_str() {
        "SetAVTransportURI" => set_av_transport_uri(&renderer, &body).await,
        "SetNextAVTransportURI" => set_next_av_transport_uri(&renderer, &body).await,
        "Play" => play(&renderer).await,
        "Pause" => pause(&renderer).await,
        "Stop" => stop(&renderer).await,
        "Seek" => seek(&renderer, &body).await,
        "GetTransportInfo" => get_transport_info(&renderer).await,
        "GetPositionInfo" => get_position_info(&renderer).await,
        "GetMediaInfo" => get_media_info(&renderer).await,
        "GetTransportSettings" => Ok(
            "<PlayMode>NORMAL</PlayMode><RecQualityMode>NOT_IMPLEMENTED</RecQualityMode>".into(),
        ),
        "GetDeviceCapabilities" => Ok(
            "<PlayMedia>NETWORK</PlayMedia><RecMedia>NOT_IMPLEMENTED</RecMedia>\
             <RecQualityModes>NOT_IMPLEMENTED</RecQualityModes>"
                .into(),
        ),
        "GetCurrentTransportActions" => Ok("<Actions>Play,Pause,Stop,Seek</Actions>".into()),
        "SetPlayMode" => Ok(String::new()),
        other => {
            eprintln!("avt: unknown action {other}");
            Err((401, "Invalid Action"))
        }
    };
    match result {
        Ok(inner) => soap_ok(&action, AVT, &inner),
        Err((code, description)) => soap_fault(code, description),
    }
}

async fn cm_control(
    State(_renderer): State<Arc<Renderer>>,
    headers: HeaderMap,
    _body: Bytes,
) -> Response {
    let (service, action) = soap_action(&headers);
    if service != CM {
        return soap_fault(401, "Invalid Action");
    }
    let result: Result<String, (u16, &str)> = match action.as_str() {
        "GetProtocolInfo" => Ok(
            "<Source></Source>\
             <Sink>http-get:*:application/vnd.apple.mpegurl:*,http-get:*:video/mp4:DLNA.ORG_PN=AVC_MP4_MP_FHD_1080p_AAC,http-get:*:video/mp4:DLNA.ORG_PN=AVC_MP4_MP_HD_720p_AAC</Sink>"
                .into(),
        ),
        "GetCurrentConnectionIDs" => Ok("<ConnectionIDs>0</ConnectionIDs>".into()),
        "GetCurrentConnectionInfo" => Ok(
            "<RcsID>0</RcsID><AVTransportID>0</AVTransportID>\
             <ProtocolInfo></ProtocolInfo><PeerConnectionManager></PeerConnectionManager>\
             <PeerConnectionID>-1</PeerConnectionID><Direction>Input</Direction>\
             <Status>OK</Status>"
                .into(),
        ),
        other => {
            eprintln!("cm: unknown action {other}");
            Err((401, "Invalid Action"))
        }
    };
    match result {
        Ok(inner) => soap_ok(&action, CM, &inner),
        Err((code, description)) => soap_fault(code, description),
    }
}

async fn rcs_control(
    State(renderer): State<Arc<Renderer>>,
    headers: HeaderMap,
    body: Bytes,
) -> Response {
    let (service, action) = soap_action(&headers);
    if service != RCS {
        return soap_fault(401, "Invalid Action");
    }
    let body = String::from_utf8_lossy(&body);
    let result: Result<String, (u16, &str)> = match action.as_str() {
        "GetVolume" => {
            let mut mpv = renderer.mpv.lock().await;
            let volume = mpv
                .volume()
                .await
                .unwrap_or_else(|| renderer.volume.load(Ordering::Relaxed));
            Ok(format!("<CurrentVolume>{volume}</CurrentVolume>"))
        }
        "SetVolume" => {
            let Some(volume) = xml_tag(&body, "DesiredVolume").and_then(|v| v.parse::<u8>().ok())
            else {
                return soap_fault(402, "Invalid Args");
            };
            let volume = volume.min(100);
            renderer.volume.store(volume, Ordering::Relaxed);
            let mut mpv = renderer.mpv.lock().await;
            if let Err(e) = mpv.set_volume(volume).await {
                eprintln!("rcs: set volume failed: {e}");
                return soap_fault(501, "Action Failed");
            }
            Ok(String::new())
        }
        "GetMute" => {
            let mut mpv = renderer.mpv.lock().await;
            let muted = mpv
                .muted()
                .await
                .unwrap_or_else(|| renderer.muted.load(Ordering::Relaxed));
            Ok(format!(
                "<CurrentMute>{}</CurrentMute>",
                if muted { 1 } else { 0 }
            ))
        }
        "SetMute" => {
            let Some(value) = xml_tag(&body, "DesiredMute") else {
                return soap_fault(402, "Invalid Args");
            };
            let muted = matches!(
                value.trim().to_ascii_lowercase().as_str(),
                "1" | "true" | "yes"
            );
            renderer.muted.store(muted, Ordering::Relaxed);
            let mut mpv = renderer.mpv.lock().await;
            if let Err(e) = mpv.set_muted(muted).await {
                eprintln!("rcs: set mute failed: {e}");
                return soap_fault(501, "Action Failed");
            }
            Ok(String::new())
        }
        other => {
            eprintln!("rcs: unknown action {other}");
            Err((401, "Invalid Action"))
        }
    };
    match result {
        Ok(inner) => soap_ok(&action, RCS, &inner),
        Err((code, description)) => soap_fault(code, description),
    }
}

async fn set_av_transport_uri(
    renderer: &Renderer,
    body: &str,
) -> Result<String, (u16, &'static str)> {
    let uri = xml_tag(body, "CurrentURI").unwrap_or_default();
    if uri.trim().is_empty() {
        return Err((402, "Invalid Args"));
    }
    let metadata = xml_tag(body, "CurrentURIMetaData").unwrap_or_default();
    {
        let mut transport = renderer.transport.lock().await;
        transport.uri = Some(uri.clone());
        transport.metadata = metadata;
        transport.pending_seek = None;
    }
    let mut mpv = renderer.mpv.lock().await;
    if let Err(e) = mpv.load(&uri).await {
        eprintln!("avt: load failed: {e}");
        return Err((501, "Action Failed"));
    }
    Ok(String::new())
}

async fn set_next_av_transport_uri(
    renderer: &Renderer,
    body: &str,
) -> Result<String, (u16, &'static str)> {
    let uri = xml_tag(body, "NextURI").unwrap_or_default();
    let metadata = xml_tag(body, "NextURIMetaData").unwrap_or_default();
    let mut transport = renderer.transport.lock().await;
    transport.next_uri = (!uri.trim().is_empty()).then_some(uri);
    transport.next_metadata = metadata;
    Ok(String::new())
}

async fn play(renderer: &Renderer) -> Result<String, (u16, &'static str)> {
    let pending_seek = {
        let mut transport = renderer.transport.lock().await;
        if transport.uri.is_none() {
            return Err((701, "Transition not available"));
        }
        transport.pending_seek.take()
    };
    let mut mpv = renderer.mpv.lock().await;
    if let Err(e) = mpv.play().await {
        eprintln!("avt: play failed: {e}");
        return Err((501, "Action Failed"));
    }
    if let Some(seconds) = pending_seek {
        // `loadfile` returns before mpv knows the duration; wait briefly so a
        // seek sent before Play still lands on the requested position.
        for _ in 0..40 {
            if mpv.duration().await > 0.0 {
                break;
            }
            sleep(Duration::from_millis(50)).await;
        }
        if let Err(e) = mpv.seek(seconds).await {
            eprintln!("avt: deferred seek failed: {e}");
        }
    }
    Ok(String::new())
}

async fn pause(renderer: &Renderer) -> Result<String, (u16, &'static str)> {
    if renderer.transport.lock().await.uri.is_none() {
        return Err((701, "Transition not available"));
    }
    let mut mpv = renderer.mpv.lock().await;
    if let Err(e) = mpv.pause().await {
        eprintln!("avt: pause failed: {e}");
        return Err((501, "Action Failed"));
    }
    Ok(String::new())
}

async fn stop(renderer: &Renderer) -> Result<String, (u16, &'static str)> {
    renderer.transport.lock().await.pending_seek = None;
    let mut mpv = renderer.mpv.lock().await;
    if let Err(e) = mpv.stop().await {
        eprintln!("avt: stop failed: {e}");
        return Err((501, "Action Failed"));
    }
    Ok(String::new())
}

async fn seek(renderer: &Renderer, body: &str) -> Result<String, (u16, &'static str)> {
    let target = xml_tag(body, "Target").unwrap_or_default();
    let seconds = parse_time(&target).ok_or((402, "Invalid Args"))?;
    let mut mpv = renderer.mpv.lock().await;
    if let Err(e) = mpv.seek(seconds).await {
        // Some controllers seek before Play while mpv is still loading the
        // file. Keep the request and apply it on Play instead of failing the
        // whole cast start.
        eprintln!("avt: deferring seek to {seconds:.3}s ({e})");
        renderer.transport.lock().await.pending_seek = Some(seconds);
    }
    Ok(String::new())
}

async fn get_transport_info(renderer: &Renderer) -> Result<String, (u16, &'static str)> {
    let mut mpv = renderer.mpv.lock().await;
    let state = mpv.state().await;
    Ok(format!(
        "<CurrentTransportState>{state}</CurrentTransportState>\
         <CurrentTransportStatus>OK</CurrentTransportStatus>\
         <CurrentSpeed>1</CurrentSpeed>"
    ))
}

async fn get_position_info(renderer: &Renderer) -> Result<String, (u16, &'static str)> {
    let (uri, metadata) = {
        let transport = renderer.transport.lock().await;
        (
            transport.uri.clone().unwrap_or_default(),
            transport.metadata.clone(),
        )
    };
    let mut mpv = renderer.mpv.lock().await;
    let position = mpv.position().await;
    let duration = mpv.duration().await;
    let rel = format_time(position);
    Ok(format!(
        "<Track>1</Track>\
         <TrackDuration>{}</TrackDuration>\
         <TrackMetaData>{}</TrackMetaData>\
         <TrackURI>{}</TrackURI>\
         <RelTime>{rel}</RelTime>\
         <AbsTime>{rel}</AbsTime>\
         <RelCount>0</RelCount>\
         <AbsCount>0</AbsCount>",
        format_time(duration),
        xml_escape(&metadata),
        xml_escape(&uri),
    ))
}

async fn get_media_info(renderer: &Renderer) -> Result<String, (u16, &'static str)> {
    let (uri, metadata, next_uri, next_metadata) = {
        let transport = renderer.transport.lock().await;
        (
            transport.uri.clone().unwrap_or_default(),
            transport.metadata.clone(),
            transport.next_uri.clone().unwrap_or_default(),
            transport.next_metadata.clone(),
        )
    };
    let duration = renderer.mpv.lock().await.duration().await;
    Ok(format!(
        "<NrTracks>{}</NrTracks>\
         <MediaDuration>{}</MediaDuration>\
         <CurrentURI>{}</CurrentURI>\
         <CurrentURIMetaData>{}</CurrentURIMetaData>\
         <NextURI>{}</NextURI>\
         <NextURIMetaData>{}</NextURIMetaData>\
         <PlayMedium>NETWORK</PlayMedium>\
         <RecordMedium>NOT_IMPLEMENTED</RecordMedium>\
         <WriteStatus>NOT_IMPLEMENTED</WriteStatus>",
        if uri.is_empty() { 0 } else { 1 },
        format_time(duration),
        xml_escape(&uri),
        xml_escape(&metadata),
        xml_escape(&next_uri),
        xml_escape(&next_metadata),
    ))
}

fn scpd(actions: &[&str], variables: &[(&str, &str, bool)]) -> String {
    let mut out = String::from(
        r#"<?xml version="1.0" encoding="utf-8"?>
<scpd xmlns="urn:schemas-upnp-org:service-1-0">
  <specVersion><major>1</major><minor>0</minor></specVersion>
  <actionList>"#,
    );
    for action in actions {
        out.push_str("<action><name>");
        out.push_str(action);
        out.push_str("</name><argumentList></argumentList></action>");
    }
    out.push_str("</actionList><serviceStateTable>");
    for (name, data_type, events) in variables {
        out.push_str("<stateVariable sendEvents=\"");
        out.push_str(if *events { "yes" } else { "no" });
        out.push_str("\"><name>");
        out.push_str(name);
        out.push_str("</name><dataType>");
        out.push_str(data_type);
        out.push_str("</dataType></stateVariable>");
    }
    out.push_str("</serviceStateTable></scpd>");
    out
}

fn soap_action(headers: &HeaderMap) -> (String, String) {
    let raw = headers
        .get("soapaction")
        .and_then(|value| value.to_str().ok())
        .unwrap_or("")
        .trim()
        .trim_matches('"');
    let (service, action) = raw.rsplit_once('#').unwrap_or(("", raw));
    (service.to_string(), action.to_string())
}

fn soap_ok(action: &str, service: &str, inner: &str) -> Response {
    let xml = format!(
        r#"<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
  <s:Body><u:{action}Response xmlns:u="{service}">{inner}</u:{action}Response></s:Body>
</s:Envelope>"#
    );
    xml_response(xml)
}

fn soap_fault(code: u16, description: &str) -> Response {
    let xml = format!(
        r#"<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
  <s:Body><s:Fault>
    <faultcode>s:Client</faultcode>
    <faultstring>UPnPError</faultstring>
    <detail><UPnPError xmlns="urn:schemas-upnp-org:control-1-0">
      <errorCode>{code}</errorCode>
      <errorDescription>{}</errorDescription>
    </UPnPError></detail>
  </s:Fault></s:Body>
</s:Envelope>"#,
        xml_escape(description)
    );
    (
        axum::http::StatusCode::INTERNAL_SERVER_ERROR,
        [(header::CONTENT_TYPE, "text/xml; charset=\"utf-8\"")],
        xml,
    )
        .into_response()
}

fn xml_response(body: String) -> Response {
    (
        [(header::CONTENT_TYPE, "text/xml; charset=\"utf-8\"")],
        body,
    )
        .into_response()
}

fn json_response(value: Value) -> Response {
    (
        [(header::CONTENT_TYPE, "application/json")],
        value.to_string(),
    )
        .into_response()
}

fn xml_tag(xml: &str, tag: &str) -> Option<String> {
    let open = format!("<{tag}>");
    let close = format!("</{tag}>");
    let start = xml.find(&open)? + open.len();
    let end = xml[start..].find(&close)? + start;
    Some(xml_unescape(xml[start..end].trim()))
}

fn xml_escape(input: &str) -> String {
    input
        .replace('&', "&amp;")
        .replace('<', "&lt;")
        .replace('>', "&gt;")
        .replace('"', "&quot;")
        .replace('\'', "&apos;")
}

fn format_time(seconds: f64) -> String {
    let total = seconds.max(0.0).round() as u64;
    format!(
        "{}:{:02}:{:02}",
        total / 3600,
        (total % 3600) / 60,
        total % 60
    )
}

fn parse_time(value: &str) -> Option<f64> {
    let value = value.trim();
    if value.is_empty() {
        return None;
    }
    let parts: Vec<&str> = value.split(':').collect();
    match parts.as_slice() {
        [seconds] => seconds.parse().ok(),
        [minutes, seconds] => {
            Some(minutes.parse::<f64>().ok()? * 60.0 + seconds.parse::<f64>().ok()?)
        }
        [hours, minutes, seconds] => Some(
            hours.parse::<f64>().ok()? * 3600.0
                + minutes.parse::<f64>().ok()? * 60.0
                + seconds.parse::<f64>().ok()?,
        ),
        _ => None,
    }
}

async fn spawn_ssdp(renderer: Arc<Renderer>, ip: Ipv4Addr) -> Result<(), String> {
    let socket =
        Socket::new(Domain::IPV4, Type::DGRAM, Some(Protocol::UDP)).map_err(|e| e.to_string())?;
    socket.set_reuse_address(true).map_err(|e| e.to_string())?;
    #[cfg(unix)]
    socket.set_reuse_port(true).map_err(|e| e.to_string())?;
    socket
        .bind(&SocketAddrV4::new(Ipv4Addr::UNSPECIFIED, SSDP_PORT).into())
        .map_err(|e| format!("bind UDP {SSDP_PORT}: {e}"))?;
    socket
        .join_multicast_v4(&SSDP_MULTICAST_IP, &ip)
        .map_err(|e| format!("join SSDP multicast on {ip}: {e}"))?;
    socket
        .set_multicast_if_v4(&ip)
        .map_err(|e| format!("set SSDP multicast interface {ip}: {e}"))?;
    // Loopback keeps the local M-SEARCH test working; it only adds one
    // local copy of our own NOTIFY, which is harmless on a LAN.
    socket
        .set_multicast_loop_v4(true)
        .map_err(|e| e.to_string())?;
    socket.set_nonblocking(true).map_err(|e| e.to_string())?;
    let std_socket: StdUdpSocket = socket.into();
    let udp = UdpSocket::from_std(std_socket).map_err(|e| e.to_string())?;
    tokio::spawn(async move {
        if let Err(e) = ssdp_loop(udp, renderer).await {
            eprintln!("SSDP stopped: {e}");
        }
    });
    Ok(())
}

async fn ssdp_loop(udp: UdpSocket, renderer: Arc<Renderer>) -> Result<(), String> {
    let mut interval = tokio::time::interval(Duration::from_secs(30));
    let mut buffer = [0u8; 4096];
    loop {
        tokio::select! {
            _ = interval.tick() => {
                if let Err(e) = send_alive(&udp, &renderer).await {
                    eprintln!("SSDP notify failed: {e}");
                }
            }
            result = udp.recv_from(&mut buffer) => {
                let (read, peer) = result.map_err(|e| e.to_string())?;
                let datagram = String::from_utf8_lossy(&buffer[..read]);
                if !datagram.starts_with("M-SEARCH") {
                    continue;
                }
                let Some(st) = ssdp_header(&datagram, "st") else {
                    continue;
                };
                let st = st.trim();
                let targets = if st.eq_ignore_ascii_case("ssdp:all") {
                    vec![MEDIA_RENDERER]
                } else if ssdp_targets(&renderer).iter().any(|target| target.eq_ignore_ascii_case(st)) {
                    vec![st]
                } else {
                    continue;
                };
                for target in targets {
                    let response = ssdp_response(&renderer, target);
                    if let Err(e) = udp.send_to(response.as_bytes(), peer).await {
                        eprintln!("SSDP reply to {peer} failed: {e}");
                    }
                }
            }
        }
    }
}

fn ssdp_targets(renderer: &Renderer) -> Vec<&str> {
    vec![
        "upnp:rootdevice",
        renderer.uuid.as_str(),
        MEDIA_RENDERER,
        DLNA_MEDIA_RENDERER,
        AVT,
        CM,
        RCS,
    ]
}

async fn send_alive(udp: &UdpSocket, renderer: &Renderer) -> Result<(), String> {
    let destination: SocketAddr = SSDP_MULTICAST.parse().map_err(|e| format!("{e}"))?;
    for target in ssdp_targets(renderer) {
        let message = format!(
            "NOTIFY * HTTP/1.1\r\n\
             HOST: {SSDP_MULTICAST}\r\n\
             CACHE-CONTROL: max-age=1800\r\n\
             LOCATION: {}/description.xml\r\n\
             SERVER: Linux/1.0 UPnP/1.1 BeadlineDMR/0.1\r\n\
             NT: {target}\r\n\
             NTS: ssdp:alive\r\n\
             USN: {}::{target}\r\n\
             \r\n",
            renderer.base_url, renderer.uuid
        );
        udp.send_to(message.as_bytes(), destination)
            .await
            .map_err(|e| e.to_string())?;
    }
    Ok(())
}

fn ssdp_response(renderer: &Renderer, target: &str) -> String {
    format!(
        "HTTP/1.1 200 OK\r\n\
         CACHE-CONTROL: max-age=1800\r\n\
         EXT:\r\n\
         LOCATION: {}/description.xml\r\n\
         SERVER: Linux/1.0 UPnP/1.1 BeadlineDMR/0.1\r\n\
         ST: {target}\r\n\
         USN: {}::{target}\r\n\
         \r\n",
        renderer.base_url, renderer.uuid
    )
}

fn ssdp_header<'a>(datagram: &'a str, name: &str) -> Option<&'a str> {
    datagram.lines().find_map(|line| {
        let (header, value) = line.trim().split_once(':')?;
        header
            .trim()
            .eq_ignore_ascii_case(name)
            .then(|| value.trim())
    })
}
