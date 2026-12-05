---
name: beadline-room
description: Domain knowledge and architecture for the beadline room design — host-authority playback sync, cast status mirroring to guests, and live-recast on playback settings change. Covers the Rust sharing protocol, the host broadcast loop, the Dart room/cast view-model plumbing, and the five hard cast requirements that gate every proposed cast solution.
---

## What I Do

- Document the room architecture: one host, N guests, host-authoritative playback.
- Explain how casting obeys the room design (cast is a host-side concern; guests only see a status mirror).
- Document the `CastStatusSync` message and the guest "host is casting" placeholder flow.
- Document the settings-change → live recast pipeline (audio mode / lyric mode apply to an active cast without a restart).
- Enforce these design constraints when changes are proposed.
- **Enforce the five-hard-requirement gate below before any cast solution is proposed or written.**

## Design Principles

1. **Host authority**: Playback state lives on the host device. Guests never drive the media pipeline; they send `PlaybackAction`s and receive state mirrors.
2. **Casting is host-only**: Only the host runs the cast session (`CastSession` in `beadline-cast`). Guests are *notified* about the cast via a status mirror, but never connect to the TV themselves.
3. **Push, don't poll**: The host pushes state to guests on a fixed 2 s timer (`_roomSyncTimer` in `home_page.dart`). Guests apply messages to a single `RoomState` and rebuild.
4. **One-way settings flow**: Playback settings (audio source, accompaniment mode, lyric mode) are chosen by the host. A media/source change triggers a *recast* with a new session URL; a pure lyric-style change is handed to the already-running pipeline (`LiveStyle` generation bump) so the same HLS URL keeps playing and the change lands at the next segment boundary.
5. **Wire shape is the contract**: Protocol messages use a snake_case `messageType` tag, camelCase fields, and `skip_serializing_if` semantics on the Rust side. Dart `fromJson` must tolerate omitted optional fields (Rust `Option::None` is skipped, not `null`).

## Message Protocol (lib/models/sharing_protocol.dart)

All messages extend `SharingMessage` with a static `messageType`. Wire: `{"type": "...", ...fields}`.

| Class | messageType | Direction | Purpose |
|---|---|---|---|
| `HandshakeRequest` | `handshake_request` | guest→host | Join request with display name |
| `HandshakeAck` | `handshake_ack` | host→guest | Accepts/rejects, carries permissions + host name |
| `CatalogRequest/Response/Update` | `catalog_*` | both | Library catalog sync (superseded by `UnionLibraryUpdate` in Rust; removed from Dart) |
| `QueueChange` | `queue_change` | host→guest | Queue mutation notice |
| `QueueSync` | `queue_sync` | host→guest | Full queue state |
| `PlaybackSync` | `playback_sync` | host→guest | **Required** fields: `queueIndex`, `positionMs`, `durationMs`, `isPlaying`, `device`, `updatedAt` |
| `CastStatusSync` | `cast_status_sync` | host→guest | Host cast mirror: `active`, `deviceName?`, `phase?`, `playerState?`, `positionMs?`, `durationMs?`, `isPlaying?`, `timestamp` |
| `PlaybackAction` | `playback_action` | guest→host | play/pause/seek/next/prev |
| `Heartbeat` / `HeartbeatAck` | `heartbeat*` | both | Liveness |
| `SessionModeChange` | `session_mode_change` | host→guest | host/guest mode switch |
| `RoomSettings` / `SettingsChange` | `room_settings` / `settings_change` | host→guest | Room-level settings |
| `PermissionsUpdate` | `permissions_update` | host→guest | Guest permission changes |
| `PlaybackRoutingUpdate` | `playback_routing_update` | host→guest | Source/queue routing change |
| `ParticipantJoined/Left/List` | `participant_*` | host→guest | Presence |

`SharingMessage.fromJson` returns `null` for unknown `type` values — old clients degrade gracefully when new messages appear.

## CastStatusSync (host → guests)

- Rust: `CastStatusSync` variant in `crates/beadline-sharing/src/protocol.rs` (serde rename `cast_status_sync`; `deviceName`/`playerState` skip when `None`).
- Dart: class in `sharing_protocol.dart`, re-exported from `lib/sharing/sharing_layer.dart`.
- Published by the host in `HomePage._broadcastPlaybackToGuests()` — the same 2 s timer as `PlaybackSync` — mirroring `CastViewModel.snapshot` (`deviceName`, `phase.name`, `playerState?.name`, `position/duration`, `isPlaying == CastPlayerState.playing`).
- Inactive cast → `active: false` message, which clears the guest placeholder.

### Guest rendering

1. `RoomState` carries `hostCastActive`, `hostCastDeviceName`, `hostCastPhase`, `hostCastPositionMs`, `hostCastDurationMs`, `hostCastIsPlaying` — preserved through `bump()` and `withRemotePlayback()`.
2. `DisplayScreen` video branch: `room.hostCastActive` → `_buildHostCastingPlaceholder` (cast icon + `hostCasting` i18n key + device name + phase label via `_hostCastPhaseLabel`, an opaque-string switch defaulting to idle).

## Settings Change → Live Recast (host side)

Flow in `lib/player/cast_view_model.dart`:

1. `ref.listen(roomViewModelProvider, ...)` → `_maybeRecastOnSettingsChange()` on every `RoomState` bump.
2. Build a 3-part signature from the synchronous Rust cache — `getRoomSync().settings` (`lib/room/room_state.dart`): `audioMode | lyricsMode.name | sourceSelection`. `RoomState` itself has **no** settings; the cache is authoritative.
3. Diff against `_lastCastSettingsSignature`; if a cast is active and the signature changed → `_startCast(preserveTvState: true, startAtMs: currentTvPosition)`.
4. `_startCast` gates lyrics through `_castLyricsPayload()` (returns `null` when `LyricsMode.off`, when there are no lyrics, or when the BLRC round-trip is empty; otherwise the parsed document re-serialized to BLRC plus a `LyricStyle`) and passes the result as `CastMedia.lyricsBlrc` / `CastMedia.style`, alongside `audioPathOrUrl`.
5. **Lyrics ride as the compositor's inputs, not as a payload the TV reads.** `MediaEntry::new` validates the BLRC at registration (degrading to "no lyrics" on failure) and keeps it raw in `MediaEntry.lyrics_blrc` alongside `MediaEntry.style`. There is no `/cast/lyrics/` or `/cast/vtt/` route — a DLNA renderer has no code path that could fetch either. The lyric layer is composited into the picture the phone encodes (`beadline-picture`), which is what satisfies requirement 1 — see "Current status" below.

### The five hard requirements (BLOCKING — read before changing this flow)

The cast-lyrics spec is exactly five requirements. **All five must be met by any
solution before that solution is proposed, designed, implemented, or presented
as done.** A solution missing one is an invalid solution, not a partial one.

| # | Requirement |
|---|---|
| **1** | **Identical display, including identical lyrics.** The TV shows *exactly* what the in-app display shows — layout, colors, lyric mode (`screen` / `rolling` / floating), and the smooth per-word progressing karaoke fill. |
| **2** | **No waiting after startup.** Only the *initial* startup may take <20 s. Everything afterwards is instant — **including when the song changes**. |
| **3** | **Live propagation.** Any in-app setting change (lyric mode `screen` → `rolling`, source, style) appears on the TV while casting, no manual reconnect, no waiting. |
| **4** | **The target is a black box.** Cast only — nothing ever installed, opened, registered, or configured on the TV. |
| **5** | **Real-time latency + throughput.** After any in-app action (settings, song change, seek, pause/resume) the TV reflects it within **N ms** (**N = 4000 ms**). Real-time factor **> 1** (1 s of content in <1 s wall time), as large as possible **without sacrificing quality**. Settings may take effect from the **next segment boundary** if an instant switch is not affordable. |

**Gate procedure.** Before writing anything, state how the proposal satisfies
each of the five, one per requirement. If any one is unsatisfied: **stop**, do
not propose/implement/present it, and return the precise blocker as a question.
Never relabel a miss as a "known gap", "limitation", "later phase", "optional
fallback", "add-on", or "nice-to-have". Quarantined diagnostic steps (proving a
protocol works end-to-end) are allowed but must be labeled
`diagnostic only — not a deliverable` and must never be described as meeting
requirement 1.

#### Verdict per device family (settled — do not re-argue)

| Path | Meets 1? | Verdict |
|---|---|---|
| **DLNA renderer (乐播投屏 / Bilibili TV)** — *must-have* | Only if the lyrics are **burned into the picture** | DLNA has **no receiver-side code path** (no JS, no message channel, no `customData`), and its subtitle support is a non-standard vendor extension (`sec:CaptionInfo`/`CaptionInfoEx`, plain SRT text) that cannot render colors, layout, or karaoke. **Requirement 1 can only be met by compositing the lyrics into the video stream the phone encodes.** The phone generates the picture; the TV only plays a URL. |
| **Google Cast** | — | **Removed by user decision.** Not a path: a Chromecast needs internet to load its web receiver (DLNA is pure LAN), its dongles are not in the target set, and the JS receiver had no pixel-level fidelity check. Do not propose re-adding it. |
| **WebVTT text track / stock Default Media Receiver** | **No** | Plain current line, no colors, no layout, no karaoke. The user rejected it explicitly: *"it is not acceptable, the identical to app is a must."* Do not propose it as the answer. |

#### Requirement 5 is the transport, so it is checked FIRST

End-to-end change latency is dominated by how much buffered content the
renderer holds:

| Transport | Expected change latency | Meets N≈4 s? |
|---|---|---|
| HLS `.m3u8`, 1 s segments, ~3-segment live window | ~1–3 s | **yes** |
| HLS `.m3u8`, 2 s segments | ~2–4 s | **yes** |
| Growing MPEG-TS read over HTTP `Range` (player reads near the write head) | <1 s | yes — kept only as an optional automatic upgrade |

The budget, component by component, for a black-box HLS client: (1) the
segment must finish before the playlist can list it — 0…D; (2) the server
publishes the playlist — ~0; (3) the client re-fetches the playlist on its
own schedule, at best every `TARGETDURATION` — 0…D; (4) segment download —
tens of ms on a LAN; (5) **the client's own live offset, ~3 segments,
not under our control**; (6) display — 1 frame. Worst case ≈ 5D.

Component 5 is why requirement 5 and sub-second latency are incompatible on
a black box: the renderer's buffer policy exists to absorb jitter, and
requirement 4 forbids installing anything that could configure it. N was
therefore raised from 1000 ms to **4000 ms** by explicit user decision —
compatibility across the KTV rooms they cannot access was chosen over
latency on the devices that might support a near-live transport.

**HLS is the compatibility floor and the shipped default.** Growing MPEG-TS
is an optional upgrade, never a requirement. The container probe
(`container_probe`) is a **tuning and device-survey instrument, not a gate**:
it measures the real-time factor and records which transports a given box
accepts. Throughput (clause 2) is separately verified by measuring the
real-time factor of encode+mux+serve under load; never buy it with lower
bitrate/resolution/fps.

#### Current status: requirements **architecturally met**; hardware survey pending

- `discovery.rs` browses **both** `_googlecast._tcp.local.` (mDNS) and SSDP
  `urn:*:device:MediaRenderer:1`, merged and de-duped by uuid; `cast_start`
  branches to an `AvTransport` SOAP client (`SetAVTransportURI`/`Play`/
  `Pause`/`Seek`/`Stop` + a 250 ms position poller) for the DLNA family.
- **When a lyric layer is present, `cast_start` pushes the composited HLS
  playlist, not the raw file.** `prepare_picture_pipeline`
  (`ffi_beadline/src/api/cast_api.rs`) drives `beadline-picture`
  (`crates/beadline-picture`, ~8 kLOC): decode the video (H.264 or AV1) →
  composite the lyric layer (same `beadline-capture` renderer the app uses,
  so the karaoke fill is pixel-identical — proven by `banded_parity` /
  `overlap_parity`) → hardware or software encode → TS-mux with AAC audio →
  a growing HLS playlist registered under `/cast/hls/{token}/`. **This is how
  requirement 1 is met**: the TV only ever plays a URL whose picture already
  contains the lyrics.
- **With no lyric layer** (`LyricsMode.off`, or the song has none) the plain
  served file URL is pushed when no downscale is needed — which is still
  requirement 1, because the app draws no lyrics either. If the target TV's
  ceiling is below the source, the pipeline still runs with an empty lyric
  document and `LyricsMode.off`, so the picture is produced at the capped
  1080p/720p size instead of sending a resolution the set may refuse.
  Nothing is "missing" in that case; the stream simply has no burned-in layer.
- **Accompaniment-mode audio is muxed**: when `CastMedia.audio_path_or_url`
  carries a separate local AAC file, the pipeline substitutes it for the
  video's own track (see `Options.accompaniment`); a remote accompaniment URL
  or a file with no audio track is refused up front rather than silently
  falling back to the video's own audio.
- **Requirement 5 throughput is measured**, not assumed: hardware
  decode+encode clears real time on the shipped default path. The cpuset is
  part of the result, not a footnote.
  - **Background probe cpuset (4 CPUs, 4 rayon, 2026-12-02):** native
    1440p60 AV1 **1.143×**, 4K30 AV1 → 1080 **1.777–1.805×**, 4K30 AV1 →
    720 **1.996×**; 4K60 AV1 → 1080 **0.931–1.104×** (repeated, not stable),
    4K60 → 720 **0.985–0.989×** (two runs); 4K30 → 1440 **0.958×**
    (fractional 1.5× scaler + mux ~20 ms/f each).
  - **Real-cast cpuset (8 CPUs, 8 rayon, 2026-12-03):** with a cast active
    and the app foreground, `/proc/<pid>/status` was `Cpus_allowed_list:
    0-7` (`cpuset:/top-app`). Unpaced probe on that cpuset: 4K30 → 1080
    **2.948×**, 4K60 → 1080 **1.561–1.646×**, 4K60 → 720 **1.756×**.
    4K60 → 1440 **1.064×** and 4K60 → 2160 **1.546×** are probe-only; the
    actual cast refuses outputs above `MAX_CAST_DIM = 1920` px per side.
  - **Do not use the 4-CPU background numbers as the cast budget.** 4K60 →
    1080 clears real time on the real-cast cpuset; the earlier 0.931–1.104×
    range is a background-probe worst case. 4K60 is not current content, but
    it is no longer a sub-1 claim on the real-cast cpuset.
  - HLS keeps the TV inside N = 4000 ms (see the budget above). Re-measure on
    target hardware with `cargo run -p beadline-picture --example rtf_probe`
    — it is labeled `DIAGNOSTIC ONLY` and claims none of requirements 1–5
    itself.
- **Automatic output height is 1080p:** `FALLBACK_TARGET_HEIGHT = 1080` and
  `resolve_output_height` caps an advertised TV ceiling at
  `MAX_CAST_OUTPUT_HEIGHT = 1080`. Unknown or >1080 TVs get 1080; an
  explicitly 720p TV stays 720; nothing upscales. A 4K source + lyrics on a
  4K TV is downscaled and cast, not refused. The cap also matches the cast
  spec: `MAX_CAST_DIM = 1920` px per side, so 1440/2160 outputs are refused
  before encoding; those probe rows are diagnostic only. At the real-cast
  cpuset 4K30 → 1080 is **2.948×** and 4K60 → 1080 **1.561–1.646×**, so the
  shipped 1080p default clears real time for both. A 1440/4K preference is
  still not shipped.
- **Requirement 1's pixel-identity is unit-tested** (`banded_parity`,
  `overlap_parity`, `pipeline_fixture`, `style_change`), not just argued.
  The glyph cache is pinned by `lyric_fidelity::glyph_cache_is_byte_identical`
  (cold vs warm render is byte-identical in Screen/Rolling/Floating).
- **Live HLS clock (2026-10-29, gmediarender):** `LEAD_SECONDS` was lowered
  from 8 to **2** after measuring that a live client enters near the live
  edge rather than at segment 0; `#EXT-X-START` is emitted for clients that
  honour it (GStreamer 1.26.11 does not). A playing recast freezes the
  producer at 2 segments (paused: 3), pushes the URI, waits 900 ms and
  unpauses. `wait_for_segments` stops waiting once the producer reports
  `done`, so a seek near the end does not burn the whole latency budget on
  segments that cannot exist. `cast_start_dlna` sends `Stop` before pushing a
  **new** URI so a paused renderer cannot apply its old transport position to
  the new stream.
- **Measured on the reference renderer:** cold paused cast of a 1280×720@30
  diagnostic (at 1:02) → play, 6 s later app 1:06 / TV `RelTime` 4; song
  change to 姑苏 gave app 0:10 / TV 0:10 with a new token; switching back to
  the 720p30 song gave app 0:09 / TV 0:08 with another new token; all three
  transitions kept the app process alive (the former libmpv song-change
  `SIGSEGV` path is avoided by selecting cast sources with
  `openPlayers: false`). Toggling *Lyrics Progress* while casting logged
  `settings change pushed into the running pipeline (generation 1)`, kept
  the same URL, and did not re-`SetAVTransportURI`.
- **Dart hand-off guard:** a cast-path `loadOnly(openPlayers: false)` marks
  the local players stale; when the cast ends, `_restoreLocalPlayback`
  reopens the current unit at the TV position before resuming, instead of
  resuming the previous song's libmpv instance.
- **Reusable local receiver (diagnostic only — not a deliverable):**
  `just cast-local` starts the in-repo renderer
  (`crates/beadline-cast/examples/local_renderer.rs`): SSDP MediaRenderer,
  AVTransport/ConnectionManager/RenderingControl, mpv playback.
  `just cast-local-headless` drops video/audio. `just cast-address` prints
  the debug-only manual address when SSDP finds nothing. If phone→PC TCP is
  blocked (AP isolation/host firewall), use `adb reverse tcp:80 tcp:49152`
  and enter `127.0.0.1`; the description uses relative service URLs so the
  control calls follow the host used to fetch it. This is **debug-build
  only**: profile/release builds hide the address field, and it is never a
  substitute for discovery or requirement 1/4 evidence. `just cast-smoke` still
  runs `scripts/dlna_smoke.py` against gmediarender, which generates an HLS
  fixture, starts a DMR + HTTP server, drives `SetAVTransportURI`/`Play`,
  and requires fetched segments and position progress. Both prove the
  DLNA/HLS plumbing only — **not** picture or lyric fidelity, and not the
  real-TV latency gate. `just cast-smoke --hls-dir <dir>` serves an existing
  playlist (for example `rtf_probe` output) instead of generating one, so
  the real composited HLS bytes can be played without a phone.
- **Real-cast cpuset (2026-12-03):** with a cast session active and the app
  in the foreground, `/proc/<pid>/status` showed `Cpus_allowed_list: 0-7`
  (`cpuset:/top-app`). The background `hw@` probe measured `0-3`
  (`cpuset:/background`). Probe RTF numbers are therefore pessimistic for a
  real cast; do not treat `0-3` as the cast budget. This also means a
  local-renderer cast is the right place to re-measure 4K60/1440 RTF.
- **Local renderer discovery (verified 2026-12-03):** after opening
  **TCP 49152** and **UDP 1900** in the host firewall, the phone found
  "Beadline Local Renderer" in the normal cast sheet via SSDP and started a
  cast with **no address entered**. Earlier failures were self-inflicted:
  the renderer had been launched with `--no-ssdp`, and the host firewall was
  dropping phone→PC TCP/UDP. `adb reverse` is TCP-only and cannot carry
  SSDP, so it is a debug-build fallback only; profile/release builds hide
  the manual field. For local tests, start the renderer without `--no-ssdp` and allow
  UDP 1900 + TCP 49152. A discovered cast delivered the phone's MP4 URL and
  a seek-before-Play was deferred and applied (54 → 59.92 s).
- Still genuinely open, in priority order:
  1. **On-hardware validation** — the gmediarender measurements above are a
     desktop/renderer reference, not a 乐播投屏 / Bilibili TV box; the
     song-change run used a temporary 720p30 diagnostic fixture (original
     restored), so the real TV family still needs the end-to-end survey. `container_probe`
     (`crates/beadline-cast/examples/container_probe.rs`) exists for this
     and is `diagnostic only — not a deliverable`.
  2. **`cast_set_volume`** returns an explicit error on DLNA (volume lives on
     RenderingControl, which is not discovered). Cosmetic; the TV's own remote
     still changes volume. Do not describe the DLNA path as complete without
     noting this.
- **The second-Flutter-engine overlay (`lib/overlay/overlay_main.dart`) is
  NOT the path.** It was an earlier diagnostic that A/B-tested whether
  streaming a second engine's `MediaCodec` output could work; it is superseded
  by `beadline-picture` and must not be described as the requirement-1 answer.

## Rust Cast Semantics (crates/beadline-cast)

- **Media is served two ways**, chosen by `cast_start`: the **composited HLS
  playlist** when a lyric layer is present (lyrics burned into the picture the
  phone encodes — see "Current status"), else the **direct file URL with Range
  support** when there are no lyrics to draw. `probe::probe_video_resolution`
  is a pure-Rust container parser, no ffmpeg dependency.
- Lyrics ride on `CastMedia.lyrics_blrc` as the **compositor's input**; `MediaEntry::new` validates the BLRC at registration (degrading to "no lyrics" on failure) and keeps it raw in `MediaEntry.lyrics_blrc` plus `MediaEntry.style`. No `/cast/lyrics/` or `/cast/vtt/` route exists.
- `cast_start(device, media, start_playing, start_position_ms)` — there is no receiver app id because there is no receiver to launch. A DLNA renderer is driven with `SetAVTransportURI` + `Play` over its `control_url`.
- `CastStatusSync` is a protocol concern (beadline-sharing), not a cast concern — the host's Dart layer mirrors the `CastStatusSnapshot` into it.

## Constraints When Changing

- Never hand-edit `frb_generated.*`; after Rust signature changes run:
  ```
  $env:Path = "D:\flutter\bin;" + $env:Path; flutter_rust_bridge_codegen generate
  ```
  **Critical:** `flutter_rust_bridge_codegen` is a cargo-installed binary (NOT `dart run`). Requires `flutter` on PATH (`D:\flutter\bin`). Without it, codegen silently succeeds but does NOT regenerate files.
- i18n: edit only `.i18n.json`, regenerate with `dart run slang build`.
- Protocol changes: keep Rust serde rename snake_case, keep optional-field skipping, and keep Dart `fromJson` tolerant of absent fields (backward compatibility with older room peers).
- New settings that change what the TV receives (media, audio, or the receiver's lyric layer) must extend `_castSettingsSignature` in `cast_view_model.dart` — otherwise changes won't apply to an active cast.
- `RoomState` must preserve `hostCast*` fields through both `bump()` and `withRemotePlayback()` (easy to drop on copyWith changes).
- Guest UI must not reach into cast internals; it only reads `RoomState.hostCast*` fields.

## Encapsulation Rule (enforced)

The rest of the app **never asks "am I in a remote room"** — it asks two facade questions on `RoomNotifier`:

1. **"May I act?"** — the effective capability getters: `canControlPlayback`, `canSkip`, `canSeek`, `canAddToQueue`, `canRemoveFromQueue`, `canRearrangeQueue`, `canViewLibrary`, `canViewPlaylists`, `canShuffleQueue`, `canUseRemoveAfterPlay`. Host/local → always `true`; guest → the host's grant (`myPermissions`).
2. **"Where does the action land?"** — the routing ops: `sendPlaybackAction`, `playQueueEntry`, `removeQueueEntry`, `reorderQueue`, `seekTo`, `syncSettings`. Host/local → drives the local engine/Rust state; guest → sends the corresponding `PlaybackAction`/`QueueChange`/`SettingsChange` to the host. Call sites never branch on role.
3. **"What is my playback surface?"** — `canPlayLocally` (host/local: `true`, guest: `false`; the guest's engine is only a mirror) and `isViewingRemoteCatalog` (guest shows the host's catalog).

Direct reads of `isGuest` / `isHosting` / `isLocalRoom` / `myPermissions` / `activeRoomState` are restricted to:

- `lib/sharing/**` (the room layer itself) and `lib/room/**` (the Rust cache)
- `lib/views/home_page.dart`, `lib/sharing/room_join_view.dart`, `lib/settings/settings_section_room.dart` (the room UX shell)
- `lib/player/display_screen.dart` may read `RoomState.hostCast*` only (notification mirror, never to drive behavior)

Everything else — player widgets, queue view, library view, settings sheet, source selector — must use the capability getters and routing ops. Verify with: `rg -n "\.isGuest|\.isHosting|\.myPermissions|activeRoomState" lib` (allowlisted files only may appear).
