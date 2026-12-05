# Single-player playback plan

Goal: one mpv session owns decode, video, audio and the clock. media_kit stays
the audio/video engine; the Rust compositor stays authoritative for cast/export
and renders only the lyric *layer* for the in-app surface.

Supersedes the texture-from-Rust-pipeline display path for local playback
(kept until this lands, then removed).

## Why

- 4K: mpv decodes in hardware (`hwdec=auto` already set by media_kit_video);
  the Rust pipeline decodes with openh264 on the CPU and cannot do 4K60.
- Sync: today `PlayerEngine` runs `_audioPlayer` and `_videoPlayer` and
  reconciles them. One player removes the seam by construction.
- Parity trade (accepted): the local picture is mpv's video + our lyric layer
  blended on the GPU — same lyrics/style/timing, ±1 LSB and mpv's colour/scaler
  vs the cast's openh264 maths.

## Timeline and offsets (authoritative rule)

**The first available audio source is authoritative.** It defines the song's
zero, duration and seek bar; everything else aligns to it with signed offsets.
Sources are never stretched; a duration mismatch is expressed as an offset or
simply ends (video may run out early; audio end cuts the video tail).

Concretely:

1. `authoritative` = the source `_tryLoadAudioSourceWithFallback` would select
   today (preferred mode, then fallback). Its duration is the song duration and
   the seek bar's length. Sources are never stretched.
2. App offset convention (already used by the engine):
   `source_media_time = song_content_time - source.offset`. A variant whose
   content 0 is at its media 5 s therefore carries offset `-5 s` (skip its
   intro); the same convention covers video intros.
3. **Audio variants may carry different offsets.** mpv plays only one audio
   track at a time, so `audio-delay` is set *per selection*: selecting a track
   applies its own delay. Tracks loaded with the same delay as the current one
   switch gaplessly with `aid`; a different delay is applied (or the track is
   re-added) at the switch — the video is never touched and the clock never
   jumps. Example: authoritative 4:00, variant 4:05 with 5 s extra intro →
   variant offset `-5 s`, `audio-delay = -5 s` when selected.
4. mpv has `--audio-delay` but **no `--video-delay`**, so exactly one
   independent content shift is expressible: the selected audio against the
   video. Which source is the main file therefore decides which offsets work:

   | case | main file | video | audio delay | public position |
   |---|---|---|---|---|
   | no video, or video offset 0 | authoritative audio | external `video-add` (unshifted) | `a_selected` | `mpv_position` |
   | video offset `d ≠ 0` | video, started at `-d` | — (it *is* the clock) | `a_selected − d` | `mpv_position + d` |
   | authoritative audio is the video's own track | video | — | 0 | `mpv_position` |

   `a_selected` is the selected audio source's offset. Starting the video main
   at `-d` skips its intro (or delays it) without consuming the authoritative
   audio's tail, because the audio is an external track.
5. **Playback lasts as long as the longest track** (verified: 2 s video + 5 s
   external audio runs 5.1 s, and vice versa). Consequences:
   - A shorter video simply ends; mpv holds its last frame while the audio keeps
     playing — the agreed freeze behaviour, no second player.
   - A longer video or audio would keep playing past the song, so the engine
     stops at `content = song_duration` (also settable via mpv `--end`).
6. `lyric_offset_ms` stays a lyric-layer-only offset, as today.

## Engine merge — implemented

The video player owns the clock whenever a video is displayed; the separate
audio player is used only when there is no video (or the player cannot host
tracks). No new player instances, one seek, one pause, one position.

- `lib/player/platform_media_player.dart` adds the optional `ExternalAudioHost`
  capability (`attachExternalAudio`, `selectEmbeddedAudio`, `setAudioDelay`).
  `MediaKitPlayer` implements it via `setAudioTrack(AudioTrack.uri(...))`
  (mpv `audio-add`) and `audio-delay`; test mocks do not, so they keep the old
  two-player routing and the existing contract tests stay meaningful.
- `PlayerEngine._routeAudio` replaces `_updateVideoMuteState`:
  - video + its own (linked) audio → video plays embedded audio;
  - video + a different audio file → the file is attached as an external track
    with `audio-delay = a_selected - display.offset`;
  - no video → the separate audio player owns playback.
  It is called after the video media is open (mpv only accepts track adds then)
  from `play`, `loadOnly`, `setAudioMode`, `_reloadActiveSource`,
  `switchDisplaySource` and `refreshDisplaySurface`.
- Position mapping: `song = video_position + display.offset`; the duration is
  the authoritative audio source's (not the video's), and the video may end
  earlier — mpv keeps its last frame while the external audio continues.
- `attachExternalAudio` waits for the *new* media's duration (the previous
  song's duration is stale), and verifies the track count because media_kit's
  command path only logs libmpv errors instead of throwing.
- Accompaniment sources now set `_currentAudioOffset` from their own `offset`,
  so per-variant alignment feeds the delay.
- Cast sessions (`openPlayers: false`) are untouched.
- Tests: 22 engine tests pass, including a new
  `Single-player routing a video hosts a separate audio file and owns the clock`
  (attach, delay sign, mute routing, position mapping, authoritative duration).

Known issues — all three resolved:

- **Startup race** (`refreshDisplaySurface` vs a song open): fixed by
  serializing every stop/open flow (`play`, `loadOnly`, `setAudioMode`,
  `_reloadActiveSource`, `switchDisplaySource`, `refreshDisplaySurface`) on one
  future chain, and by resuming the just-opened media (`resume()`) instead of
  calling `play()`, which reopened media whose open was still in flight and
  produced `moov atom not found`.
- **External tracks piling up on mode switches**: `MediaKitPlayer` now removes
  its previously added tracks (`audio-remove`, matched by the
  `beadline-external` title) before attaching a new one, and when selecting the
  embedded track.
- **Forced software decode**: `_applyPlayerWorkarounds` (`hwdec=no`,
  `vd-lavc-threads=2`) is now Windows-only — the driver crashes it guards
  against are Windows D3D11VA. Linux/Android keep media_kit's `hwdec=auto`
  (Android: the controller default), which is what 4K needs.

## Display changes — implemented

The layer + surface are done and verified; the engine merge below is the only
remaining step.

- `crates/ffi_beadline/src/api/lyrics_layer_api.rs` adds
  `lyrics_layer_start`, `lyrics_layer_set_clock`, `lyrics_layer_resize`,
  `lyrics_layer_set_document`, `lyrics_layer_set_style`,
  `lyrics_layer_texture_id`, `lyrics_layer_stop`.
  The texture holds premultiplied RGBA (Flutter treats external textures as
  premultiplied); only rows the renderer drew are updated, previous rows are
  cleared first, and the payload falls back to 1×1 transparent until the first
  draw.
- `LyricRenderer` now owns its face (`FontArc`) instead of `Box::leak`-ing it,
  and `with_geometry` reuses the parsed face, so window resizes never leak or
  re-parse the font. The lyric-fidelity gate stays byte-identical.
- `lib/player/display_screen.dart` renders media_kit `Video` under the lyric
  `Texture` inside one `AspectRatio`; the layer is sized from the video's
  `videoParams` and the widget's physical pixels (grow re-rasterizes, shrink
  keeps the larger texture). Lyrics are driven by the player position on every
  widget update; document/style/font changes are applied in place.
- Verified: 1080p60 video plays at real time under default Impeller with the
  burned-in-style lyric layer (current/next lines), position advancing in step
  with the audio. `flutter analyze lib` 0 errors, 21 player engine tests, 3
  lyric-fidelity tests and 96 picture tests pass.

## Display changes (design notes)

- Restore media_kit's `Video(controller: …)` for the display surface
  (`hwdec=auto`); the Rust video pipeline is no longer used locally.
- New Rust API in `crates/ffi_beadline/src/api/display_api.rs` (or a sibling):
  - `lyrics_layer_start(engine_handle, doc, font_data, style, width, height)`
    → texture id and aspect. `width/height` = the video's pixel size from
    `PlayerState.videoParams` (`dw`/`dh`), scaled down only when the widget is
    smaller; see the sizing rule below.
  - `lyrics_layer_set_clock(pos_ms)` — render the layer for that position.
  - `lyrics_layer_stop()`.
  - Implementation: `LyricRenderer::with_layer` (dirty rows only), clear the
    previous rows, **premultiply** alpha before upload (Flutter treats external
    textures as premultiplied), skip the upload when no row changed, and bump
    the texture version otherwise.
- **Layer sizing / resize.** Rasterize at
  `video_pixels × min(1, display_physical_w / video_w, display_physical_h / video_h)`
  — always the video's aspect, never larger than the source, never coarser than
  the widget's physical pixels. Consequences:
  - Growing the window beyond the current layer size re-rasterizes (debounced
    ~100 ms); while dragging, the old texture is GPU-scaled for a few frames, so
    text is briefly soft, then sharp. Shrinking keeps the larger texture
    (downscaled = crisp), no work.
  - At 4K on a 1080p window the layer is 1080p-class (cheap upload); at 4K on a
    4K window it is 4K — the same cost class as the video itself. Text sharpness
    tracks the video, never worse.
  - Band-only updates at 4K would need a GL sub-rectangle upload; not part of
    the first cut.
- Dart: `Stack` inside one `AspectRatio` — `Video` below, `Texture` above.
  Drive `lyrics_layer_set_clock` from the player's position stream; pause simply
  stops the clock. Size/ratio from `VideoController.rect` / `videoParams`.
- Delete the 700 ms divergence logic, display restart-on-seek and
  `display_set_paused`.

## Architecture: policy in Rust, I/O in media_kit

media_kit remains the **platform I/O layer** — libmpv decode/render, video output,
audio focus, desktop/Android notifications, MPRIS, media sessions. A future Rust
GUI framework would bring its own equivalent; this project does not re-own that
stack (tried before, dropped).

What moves to Rust is the **playback policy**, so one tested implementation
serves Flutter today and any future frontend:

1. **Routing / offset math** — implemented:
   - `crates/beadline-core/src/playback.rs`: `route()` returns owner, external
     track URI, `audio-delay`, timeline offset and duration source;
     `song_position()`, `seek_targets()`; 7 unit tests.
   - `crates/ffi_beadline/src/api/playback_policy_api.rs`: FRB mirrors and sync
     entry points.
   - `lib/player/playback_policy.dart`: `PlaybackPolicy` /
     `RustPlaybackPolicy` (production). The engine calls it from `_routeAudio`,
     both player-state mappers, `seekTo`, the video start seek,
     `loadOnly`/`refreshDisplaySurface`/`switchDisplaySource`, and the audio
     seeks after mode switches. One rule: embedded (or no) audio makes the video
     the song clock (offset 0); an external file uses the display offset.
   - Unit tests inject `test/services/fake_playback_policy.dart` (the FRB
     library is not loadable under `flutter test`); the oracle mirrors the
     Rust rules, which the Rust tests pin. 22 engine tests pass.
2. **Source selection / fallback** — implemented:
   - `select_audio()` returns try-ordered candidate IDs: the preferred source
     first, then ascending priority, primary mode then (when allowed) the other
     mode. `_play` and explicit mode switches allow the cross-mode fallback;
     cast/restore loads do not.
   - `select_display()` applies the display filter (enabled / image-only /
     disabled / hidden) and the preferred display before priority;
     `select_hover()` does the same for lyrics.
   - `resolve_duration()`: loaded audio → first accompaniment → display under the
     filter → 3 minutes. `is_linked_audio()` is the one definition of a linked
     track.
   - Naming: the policy filter enum is `DisplayFilter`; `beadline-sharing`
     already owns `DisplayMode`, and the bridge generates both into Dart.
   - The engine keeps only the I/O loop: it loads candidates in the policy's
     order and reports the mode that won. Engine tests inject the oracle; 22
     pass. Rust policy tests: 25.
3. **Session state machine** — implemented for completion:
   - `advance()` returns the next queue index or `None`: sequential stops at
     the end, repeat-all wraps, repeat-one holds, random never returns the
     current index (the caller supplies a uniform roll in `[0, len-2]` and the
     policy maps it around the current item; no retry loop).
   - `advanceToNext()` in `QueuePlaybackMixin` now asks
     `defaultPlaybackPolicy`; the guest/no-auto-advance rule stays in the UI
     callback because it is a UI/room rule, not a queue rule.
   - Remaining transition guards (no song loaded, same audio mode already
     active, mode hidden) are one-line adapter guards; the decisions they
     guard — which source, which mode, which index — are all Rust now.

Interface: Dart passes policy inputs (source descriptors + the player facts it
already receives) and applies the returned decisions to media_kit; Rust never
touches the player. FRB mirrors carry the descriptors/decisions.

Testing: the FRB library is not loadable from `flutter test`, so `PlayerEngine`
takes a `PlaybackPolicy` interface — the Rust-backed implementation in
production, a small fake in adapter tests. Policy correctness lives in Rust
unit tests; the existing mock-based tests keep covering the I/O adapter.

## Cast / export

Unchanged: `PicturePipeline` still decodes the source, composites with the same
renderer and encodes. The local path shares the renderer, not the pipeline.

## Tests / verification

- Engine unit tests (mocks): authoritative duration wins; track switch keeps
  position; offset → `audio-delay` sign; differing-offset switch swaps tracks
  without touching the video; cast sessions open nothing.
- Rust unit tests: layer pixels equal `render_frame` before premultiplication;
  transparent outside dirty rows; no upload when unchanged; premultiplied
  output checks.
- Manual: 4K60 video + accompaniment; switch original/accompaniment mid-song;
  seek; pause; lyric line matches the cast frame; cast/export unchanged.
- Keep the old display path behind a temporary switch until this is verified.

## Open questions

- `video-add` + external-track selection through media_kit on Android (libmpv
  is the same engine; verify `command` works there).
- Verify that mpv *visually* holds the last frame when a video track ends while
  audio continues (the timing behaviour is confirmed). If the VO clears instead,
  capture the final frame with mpv's `screenshot` command at the track's end and
  show it as a still.
- HDR sources: mpv may tone-map; our SDR lyric layer blended over it can look
  wrong — out of scope until an HDR source exists.
- 4K layer updates are full-texture uploads in the first cut; move the layer
  upload to a GL sub-rectangle only if profiling shows the need.
