//! Cast v2 session: TLS connection, receiver launch, media control.
//!
//! Built on `cast-sender`'s low-level `Client` (message send/receive). The
//! design is event-driven:
//!
//! - A single event loop owns `Client::receive()` and dispatches media /
//!   receiver status pushes into shared session state, emitting
//!   `CastEvent::StatusChanged` snapshots.
//! - UI-facing methods (`play`, `pause`, `seek`, ...) fire commands through
//!   an mpsc channel; the receiver's `MEDIA_STATUS` pushes are the source of
//!   truth for player state and position.
//! - A heartbeat task keeps the connection alive (cast devices drop idle
//!   sockets after ~10s of silence).

use std::sync::Arc;
use std::time::Duration;

use cast_sender::namespace::connection::Connection;
use cast_sender::namespace::heartbeat::Heartbeat;
use cast_sender::namespace::media::{
    GetStatusRequestData, IdleReason, LoadRequestData, Media, MediaStatus, PlayerState, RequestData,
};
use cast_sender::namespace::receiver::{Receiver, StopRequest};
use cast_sender::{AppId, Client, Payload, Response};
use tokio::sync::{mpsc, RwLock};

use crate::state::{CastPhase, CastPlayerState, CastStatusSnapshot};

/// Resolve volume/muted from a receiver status response's `status`.
use cast_sender::namespace::media::SeekRequestData;

const HEARTBEAT_INTERVAL: Duration = Duration::from_secs(10);
/// Poll the receiver for `MEDIA_STATUS` while playing, so the controller's
/// position stays fresh even when the receiver only pushes status on state
/// changes. The receiver answers with a regular MediaStatus push, which the
/// response handler applies regardless of request id.
const STATUS_POLL_INTERVAL: Duration = Duration::from_secs(2);
const LAUNCH_TIMEOUT: Duration = Duration::from_secs(10);
/// TCP connect + TLS handshake budget. Without this, a dead device can hang
/// the UI for the OS-level TCP timeout (20s+ on Windows).
const CONNECT_TIMEOUT: Duration = Duration::from_secs(10);
const RECEIVER_NS: &str = "receiver-0";

/// Events produced by the session, consumed by the FRB core.
#[derive(Debug, Clone)]
pub enum CastEvent {
    StatusChanged(CastStatusSnapshot),
}

/// Commands sent into the event loop from UI-facing methods.
#[derive(Debug)]
enum Cmd {
    Load(Box<LoadRequestData>),
    Play,
    Pause,
    Seek { position_ms: i64 },
    SetReceiverVolume { level: f64 },
    Stop,
}

struct SessionState {
    device_name: String,
    app_transport_id: String,
    session_id: String,
    media_session_id: Option<i32>,
    player_state: CastPlayerState,
    position_ms: i64,
    duration_ms: i64,
    volume: f64,
    muted: bool,
    phase: CastPhase,
    message: Option<String>,
}

/// A live cast session handle. Clone-friendly; safe to share with the FRB layer.
pub struct CastSession {
    client: Client,
    state: Arc<RwLock<SessionState>>,
    cmd_tx: mpsc::Sender<Cmd>,
}

impl CastSession {
    /// Establish a session with the given device (TLS to port 8009), launch
    /// the default media receiver, and connect to its transport.
    ///
    /// Returns a session handle plus the receiver for status events.
    pub async fn connect(
        host: &str,
        port: u16,
        device_name: String,
    ) -> Result<(Arc<CastSession>, mpsc::Receiver<CastEvent>), String> {
        tracing::info!("cast: connecting to {host}:{port}");
        // Note: cast-sender 0.3's `Client::connect` parses its argument as a
        // bare IP address and hardcodes port 8009 — passing "host:port"
        // fails with "invalid IP address syntax". Port 8009 is the standard
        // Cast TLS port, so the mDNS-advertised port is only logged.
        let client = tokio::time::timeout(CONNECT_TIMEOUT, Client::connect(host))
            .await
            .map_err(|_| format!("cast: connect to {host}:{port} timed out"))?
            .map_err(|e| format!("cast connect to {host}:{port} failed: {e}"))?;
        tracing::info!("cast: connected to {host}:{port}");

        // Connection handshake on the virtual "receiver-0" transport.
        client
            .send(
                RECEIVER_NS.into(),
                Payload::Connection(Connection::Connect),
                None,
            )
            .await
            .map_err(|e| e.to_string())?;

        // Launch the default media receiver app.
        client
            .send(
                RECEIVER_NS.into(),
                Payload::Receiver(Receiver::launch_request(AppId::DefaultMediaReceiver)),
                Some(1),
            )
            .await
            .map_err(|e| e.to_string())?;

        let (session_id, transport_id, volume, muted) =
            tokio::time::timeout(LAUNCH_TIMEOUT, resolve_launch(&client))
                .await
                .map_err(|_| "cast: receiver launch timed out".to_string())??;

        // Connect to the media receiver's transport namespace.
        client
            .send(
                transport_id.clone(),
                Payload::Connection(Connection::Connect),
                None,
            )
            .await
            .map_err(|e| e.to_string())?;

        let state = Arc::new(RwLock::new(SessionState {
            device_name,
            app_transport_id: transport_id,
            session_id,
            media_session_id: None,
            player_state: CastPlayerState::Idle,
            position_ms: 0,
            duration_ms: 0,
            volume,
            muted,
            phase: CastPhase::Connected,
            message: None,
        }));

        let (cmd_tx, cmd_rx) = mpsc::channel(32);
        let (event_tx, event_rx) = mpsc::channel(32);

        let session = Arc::new(CastSession {
            client: client.clone(),
            state: state.clone(),
            cmd_tx,
        });

        tokio::spawn(run_event_loop(
            client,
            state.clone(),
            event_tx.clone(),
            cmd_rx,
        ));

        // Emit the initial "connected" snapshot so the UI updates promptly.
        let _ = event_tx
            .send(CastEvent::StatusChanged(snapshot(&state).await))
            .await;

        Ok((session, event_rx))
    }

    /// Load media on the receiver (autoplay is decided by the caller via the
    /// `LoadRequestData.autoplay` / `current_time` fields).
    pub async fn load(&self, req: LoadRequestData) -> Result<(), String> {
        self.cmd_tx
            .send(Cmd::Load(Box::new(req)))
            .await
            .map_err(|_| "cast session closed".to_string())
    }

    pub async fn play(&self) -> Result<(), String> {
        self.cmd_tx
            .send(Cmd::Play)
            .await
            .map_err(|_| "cast session closed".to_string())
    }

    pub async fn pause(&self) -> Result<(), String> {
        self.cmd_tx
            .send(Cmd::Pause)
            .await
            .map_err(|_| "cast session closed".to_string())
    }

    /// Seek to an absolute position in milliseconds.
    pub async fn seek(&self, position_ms: i64) -> Result<(), String> {
        self.cmd_tx
            .send(Cmd::Seek { position_ms })
            .await
            .map_err(|_| "cast session closed".to_string())
    }

    /// Set the receiver (master) volume, 0.0..=1.0.
    pub async fn set_receiver_volume(&self, level: f64) -> Result<(), String> {
        self.cmd_tx
            .send(Cmd::SetReceiverVolume { level })
            .await
            .map_err(|_| "cast session closed".to_string())
    }

    /// Stop the media and close the launched app.
    pub async fn stop(&self) -> Result<(), String> {
        let session_id = self.state.read().await.session_id.clone();
        let _ = self.cmd_tx.send(Cmd::Stop).await;
        let _ = self
            .client
            .send(
                RECEIVER_NS.into(),
                Payload::Receiver(Receiver::Stop(StopRequest { session_id })),
                None,
            )
            .await;
        Ok(())
    }

    /// Current status snapshot (used on connect before the first push).
    pub async fn status_snapshot(&self) -> CastStatusSnapshot {
        snapshot(&self.state).await
    }

    pub async fn device_name(&self) -> String {
        self.state.read().await.device_name.clone()
    }
}

/// Wait for the `ReceiverStatus` response to our launch request (id 1).
async fn resolve_launch(client: &Client) -> Result<(String, String, f64, bool), String> {
    loop {
        let resp = client
            .receive()
            .await
            .map_err(|e| format!("cast: receive during launch failed: {e}"))?;

        // Reply to device pings while waiting.
        if let Payload::Heartbeat(Heartbeat::Ping) = &resp.payload {
            let _ = client
                .send(
                    RECEIVER_NS.into(),
                    Payload::Heartbeat(Heartbeat::Pong),
                    None,
                )
                .await;
            continue;
        }

        if let Payload::Receiver(Receiver::ReceiverStatus(status)) = &resp.payload {
            if resp.request_id != Some(1) {
                continue;
            }
            let apps = status.status.applications.as_ref();
            let app = apps.and_then(|apps| {
                apps.iter()
                    .find(|a| a.app_id == AppId::DefaultMediaReceiver && !a.transport_id.is_empty())
            });

            if let Some(app) = app {
                let volume = status.status.volume.level.unwrap_or(1.0);
                let muted = status.status.volume.muted.unwrap_or(false);
                tracing::info!(
                    "cast: receiver launched (session_id={}, transport_id={})",
                    app.session_id,
                    app.transport_id
                );
                return Ok((
                    app.session_id.clone(),
                    app.transport_id.clone(),
                    volume,
                    muted,
                ));
            }
            // Receiver is still launching — keep waiting.
        }
    }
}

async fn run_event_loop(
    client: Client,
    state: Arc<RwLock<SessionState>>,
    event_tx: mpsc::Sender<CastEvent>,
    mut cmd_rx: mpsc::Receiver<Cmd>,
) {
    let mut heartbeat = tokio::time::interval(HEARTBEAT_INTERVAL);
    // Skip the immediate first tick.
    heartbeat.tick().await;

    // Periodic media-status poll while playing (keeps the controller's
    // position/duration fresh). First tick is consumed immediately.
    let mut status_poll = tokio::time::interval(STATUS_POLL_INTERVAL);
    status_poll.tick().await;

    // The receiver correlates requests by `requestId` and rejects requests
    // without one (InvalidRequestId). Start at 1; LAUNCH already used id 1
    // on the receiver namespace, but ids only need to be unique per
    // transport/namespace.
    let mut next_request_id: u32 = 1;

    loop {
        tokio::select! {
            _ = heartbeat.tick() => {
                tracing::trace!("cast: heartbeat ping");
                let _ = client.send(
                    RECEIVER_NS.into(),
                    Payload::Heartbeat(Heartbeat::Ping),
                    None,
                ).await;
            }
            _ = status_poll.tick() => {
                // No media session yet — polling would only produce noise.
                if state.read().await.media_session_id.is_some() {
                    next_request_id = next_request_id.wrapping_add(1);
                    let request_id = next_request_id;
                    let transport = state.read().await.app_transport_id.clone();
                    tracing::trace!("cast: status poll");
                    let _ = client.send(
                        transport,
                        Payload::Media(Media::GetStatus(GetStatusRequestData::default())),
                        Some(request_id),
                    ).await;
                }
            }
            cmd = cmd_rx.recv() => {
                match cmd {
                    Some(cmd) => {
                        tracing::debug!("cast: command: {cmd:?}");
                        next_request_id = next_request_id.wrapping_add(1);
                        let request_id = next_request_id;
                        if let Err(e) = handle_command(&client, &state, cmd, request_id).await {
                            tracing::error!("cast: command failed: {e}");
                            emit_error(&event_tx, &state, e).await;
                        }
                    }
                    None => break,
                }
            }
            resp = client.receive() => {
                match resp {
                    Ok(resp) => {
                        if let Err(e) = handle_response(&client, &state, &event_tx, resp).await {
                            tracing::warn!("cast: response handling: {e}");
                        }
                    }
                    Err(e) => {
                        let msg = format!("cast: connection lost: {e}");
                        tracing::error!("{msg}");
                        emit_error(&event_tx, &state, msg).await;
                        break;
                    }
                }
            }
        }
    }
    tracing::info!("cast: session event loop exited");
}

async fn handle_command(
    client: &Client,
    state: &Arc<RwLock<SessionState>>,
    cmd: Cmd,
    request_id: u32,
) -> Result<(), String> {
    let guard = state.read().await;
    let transport = guard.app_transport_id.clone();
    let sid = guard.media_session_id;
    let muted = guard.muted;
    drop(guard);

    match cmd {
        Cmd::Load(req) => {
            tracing::info!("cast: loading media: {}", req.media.content_id);
            {
                let mut st = state.write().await;
                st.phase = CastPhase::Loading;
                st.message = None;
            }
            client
                .send(
                    transport,
                    Payload::Media(Media::Load(*req)),
                    Some(request_id),
                )
                .await
                .map_err(|e| e.to_string())
        }
        Cmd::Play | Cmd::Pause | Cmd::Seek { .. } | Cmd::Stop if sid.is_none() => {
            // Media not loaded yet (still connecting/loading): the receiver
            // has no session to control. Swallow the command — the UI must
            // not enter an error state because of a stray button press.
            tracing::debug!("cast: ignoring {cmd:?}: no media session yet");
            Ok(())
        }
        Cmd::Play => client
            .send(
                transport,
                Payload::Media(Media::Play(RequestData {
                    media_session_id: sid,
                    ..Default::default()
                })),
                Some(request_id),
            )
            .await
            .map_err(|e| e.to_string()),
        Cmd::Pause => client
            .send(
                transport,
                Payload::Media(Media::Pause(RequestData {
                    media_session_id: sid,
                    ..Default::default()
                })),
                Some(request_id),
            )
            .await
            .map_err(|e| e.to_string()),
        Cmd::Seek { position_ms } => client
            .send(
                transport,
                Payload::Media(Media::Seek(SeekRequestData {
                    current_time: Some(position_ms as f64 / 1000.0),
                    media_session_id: sid,
                    ..Default::default()
                })),
                Some(request_id),
            )
            .await
            .map_err(|e| e.to_string()),
        Cmd::SetReceiverVolume { level } => client
            .send(
                RECEIVER_NS.into(),
                Payload::Receiver(Receiver::set_volume_request(level.clamp(0.0, 1.0), muted)),
                Some(request_id),
            )
            .await
            .map_err(|e| e.to_string()),
        Cmd::Stop => client
            .send(
                transport,
                Payload::Media(Media::Stop(RequestData {
                    media_session_id: sid,
                    ..Default::default()
                })),
                Some(request_id),
            )
            .await
            .map_err(|e| e.to_string()),
    }
}

async fn handle_response(
    client: &Client,
    state: &Arc<RwLock<SessionState>>,
    event_tx: &mpsc::Sender<CastEvent>,
    resp: Response,
) -> Result<(), String> {
    match resp.payload {
        Payload::Heartbeat(Heartbeat::Ping) => {
            client
                .send(
                    RECEIVER_NS.into(),
                    Payload::Heartbeat(Heartbeat::Pong),
                    None,
                )
                .await
                .map_err(|e| e.to_string())?;
        }
        // Receiver (master) status — volume / app lifecycle.
        Payload::Receiver(Receiver::ReceiverStatus(status)) => {
            {
                let mut st = state.write().await;
                if let Some(level) = status.status.volume.level {
                    st.volume = level;
                }
                if let Some(muted) = status.status.volume.muted {
                    st.muted = muted;
                }
                // The launched app exited (user quit it on the TV, or we sent
                // STOP): the session is done. Drive the UI back to idle.
                if status
                    .status
                    .applications
                    .as_ref()
                    .is_some_and(|a| a.is_empty())
                    && st.phase != CastPhase::Idle
                {
                    tracing::info!("cast: receiver has no running apps — session ended");
                    st.phase = CastPhase::Idle;
                    st.message = None;
                }
            }
            emit_status(event_tx, state).await;
        }
        // Media status pushes — player state, position, duration.
        Payload::Media(Media::MediaStatus(status)) => {
            let mut st = state.write().await;
            if let Some(s) = status.status.first() {
                // Prefer the loading item's session id from `extended_status`:
                // the transitional Idle push (old item interrupted by our
                // LOAD) carries the OLD session id at the top level.
                st.media_session_id = s
                    .extended_status
                    .as_ref()
                    .and_then(|e| e.media_session_id)
                    .or(Some(s.media_session_id));
                st.position_ms = (s.current_time * 1000.0) as i64;
                if let Some(media) = &s.media {
                    if let Some(duration) = media.duration {
                        st.duration_ms = (duration * 1000.0) as i64;
                    }
                }
                if let Some(level) = s.volume.level {
                    st.volume = level;
                }
                if let Some(muted) = s.volume.muted {
                    st.muted = muted;
                }
                st.player_state = player_state_from(&s);
                st.phase = match st.player_state {
                    CastPlayerState::Idle => match s.idle_reason {
                        // Transitional: our LOAD interrupted the previous
                        // item while the new one is still loading (the
                        // loading state lives in `extended_status`). Not an
                        // error — silently continue.
                        Some(IdleReason::Interrupted) | Some(IdleReason::Cancelled) | None => {
                            st.message = None;
                            CastPhase::Connected
                        }
                        // The media actually ended.
                        Some(IdleReason::Finished) => {
                            st.message = Some("media ended".to_string());
                            tracing::info!("cast: media ended");
                            CastPhase::Connected
                        }
                        Some(IdleReason::Error) => {
                            st.message = Some("media error on receiver".to_string());
                            CastPhase::Connected
                        }
                    },
                    CastPlayerState::Playing => {
                        st.message = None;
                        CastPhase::Playing
                    }
                    CastPlayerState::Paused => {
                        st.message = None;
                        CastPhase::Paused
                    }
                    CastPlayerState::Buffering => {
                        st.message = None;
                        if st.phase == CastPhase::Connected {
                            CastPhase::Loading
                        } else {
                            CastPhase::Buffering
                        }
                    }
                };
                tracing::debug!(
                    "cast: media status: {:?} {:.1}s/{:.1}s",
                    st.player_state,
                    st.position_ms as f64 / 1000.0,
                    st.duration_ms as f64 / 1000.0
                );
            }
            drop(st);
            emit_status(event_tx, state).await;
        }
        // Receiver-side failures.
        Payload::Media(Media::LoadFailed)
        | Payload::Media(Media::LoadCancelled)
        | Payload::Media(Media::InvalidPlayerState) => {
            emit_error(event_tx, state, "receiver rejected the media".to_string()).await;
        }
        // Receiver rejected a command (e.g. missing/invalid requestId).
        Payload::Media(Media::InvalidRequest(err)) => {
            emit_error(
                event_tx,
                state,
                format!("receiver rejected the request: {:?}", err.reason),
            )
            .await;
        }
        _ => { /* ignore other namespace traffic (multizone, custom, etc.) */ }
    }
    Ok(())
}

fn player_state_from(s: &MediaStatus) -> CastPlayerState {
    match s.player_state {
        PlayerState::Idle => CastPlayerState::Idle,
        PlayerState::Playing => CastPlayerState::Playing,
        PlayerState::Paused => CastPlayerState::Paused,
        PlayerState::Buffering => CastPlayerState::Buffering,
    }
}

async fn emit_status(event_tx: &mpsc::Sender<CastEvent>, state: &Arc<RwLock<SessionState>>) {
    let _ = event_tx
        .send(CastEvent::StatusChanged(snapshot(state).await))
        .await;
}

async fn emit_error(
    event_tx: &mpsc::Sender<CastEvent>,
    state: &Arc<RwLock<SessionState>>,
    message: String,
) {
    tracing::error!("cast: {message}");
    {
        let mut st = state.write().await;
        st.phase = CastPhase::Error;
        st.message = Some(message.clone());
    }
    emit_status(event_tx, state).await;
}

async fn snapshot(state: &RwLock<SessionState>) -> CastStatusSnapshot {
    let st = state.read().await;
    CastStatusSnapshot {
        phase: st.phase,
        device_name: Some(st.device_name.clone()),
        player_state: Some(st.player_state),
        position_ms: st.position_ms,
        duration_ms: st.duration_ms,
        volume: st.volume,
        muted: st.muted,
        message: st.message.clone(),
    }
}
