# Single-renderer refactor — status & handoff

Goal: exactly one renderer. `Compositor::compose` (crate `beadline-picture`) is the
only code that draws lyrics. Cast/TV, export burn-in and export preview consume
it; the in-app player consumes the same `LyricRenderer` as an overlay layer.
media_kit (one mpv session) owns local decode/playback and the clock.

> **Local display path superseded (this session).** The in-app surface no longer
> decodes or composites video in Rust: one mpv session (media_kit) renders the
> picture and plays the sound — including a separate audio file as an external
> track on the same clock — while `lyrics_layer_api` overlays the Rust lyric
> layer as a premultiplied transparent texture. The player currently forces
> `hwdec=no`, so decode is ffmpeg software. Verified playing with the
> current/next lyric lines under default Impeller. The `display_api` /
> `DisplayTexture` pipeline documented below still owns cast/export and is no
> longer referenced from Dart; it can be deleted. See
> [single-player-plan.md](./single-player-plan.md).

## Done and verified

- `beadline-picture`: `FrameSink` → `DisplayBuffer` → `DisplayTexture` (irondash) →
  `DisplaySession`, running `frames_only` (no audio, no encoder, no `.ts` segments).
- `crates/ffi_beadline/src/api/display_api.rs`: `display_start(engine, source,
  doc?, font, style?, offsets, start_ms)`, `display_texture_id`,
  `display_aspect_ratio`, `display_stop`, `display_set_paused`.
- Dart `display_screen.dart` renders `Texture(textureId:)`; media_kit's
  `VideoController`/`Video` are gone from the display path — mpv now has no video
  output at all, it only plays the sound.
- Offsets come from `PlayerCastInfo.lyricOffsetMs` / `videoOffsetMs` — no literals.
- The burned-in style is the cast's: `display_start` takes the same `LyricStyle`
  the cast sends, and `enable_progress` + `StyleConfig` are applied before
  `PicturePipeline::open`, so the phone cannot drift from the TV.
- The Flutter lyric overlay is deleted from `display_screen.dart`, along with the
  now-unused widget parameters (`lyricsMode`, countdown/fade settings,
  `fontFamily`), `_buildCleanBackground`, and the media_kit imports.
- Surface aspect comes from `display_aspect_ratio` (pipeline dims), so the texture
  letterboxes instead of being stretched to the screen width.
- Gates green: `flutter analyze lib` 0 errors; `cargo test -p beadline-picture`
  104 tests across 14 binaries (2026-12-02); parity test (display frame vs
  served stream) MAE 1.4–4.2.
- Runtime verified on Linux with **default Impeller**: at 0:09 of 致闪耀的你 the
  texture shows the video frame with the burned-in lyric
  "我会告诉你更多关于你的秘密" — one picture, no Flutter overlay, correct aspect,
  no engine texture errors.
- Real-time playback measured: 60.0 frames/s for a 60 fps source, decode
  5–8 ms/frame, last frame pts advancing 2.00 s per 2.00 s of wall time (was
  13.3 frames/s and 75 ms/frame before the profile fix below).

## What the "black video" actually was

The previous handoff blamed `DisplayBuffer`'s `ComposedFrame::Yuv` branch. That
was wrong for desktop: decode is software there (`VideoDecoder` has no hardware
path off Android), so the sink receives `ComposedFrame::Rgba` and the YUV branch
never runs. Four real bugs, all fixed:

1. **Lyrics-gated start, latched forever.** `_startDisplay` bailed when
   `currentLyrics` was still null (restored playback is paused, lyrics load
   later) *and* `_scheduleDisplay` had already recorded `_displaySourceId`, so
   the start never retried. The latch is now set only when the session exists,
   and the session no longer needs lyrics: `display_start` takes
   `Option<LyricsDocument>` (empty document otherwise) and a document that
   arrives later restarts the session at the current position
   (`didUpdateWidget` identity check). That is why the screen showed the
   Flutter lyric widget over a black card — the Rust texture had never started.
2. **Zero-sized first payload.** Flutter resolves the texture when the `Texture`
   widget mounts, before the producer has written anything. A 0×0 payload cannot
   be wrapped as a texture; Impeller logs
   `Could not create external texture` on every attempt and paints nothing.
   `FramePixels::get_payload` now lends the engine one transparent 1×1 pixel
   until a real frame exists (`texture.rs`, pinned by
   `an_empty_buffer_still_yields_a_valid_payload`). Verified with a synthetic
   64×64 magenta checkerboard under Impeller: it rendered.
3. **Texture dropped on the wrong thread.** The sink owns the `DisplayTexture`,
   which the pipeline drops on the producer thread; irondash's `Capsule` asserts
   it is dropped on the run-loop thread that registered it (`Capsule was dropped
   on wrong thread with data still in it!`). `DisplaySession` now keeps one
   `Arc<SendableTexture>` handle, so the last reference drops on the UI thread.
   This fired whenever the producer exited (end of song, stop, restart).
4. **Paused before the first picture.** A restored, paused session was paused
   before `step()` ever emitted, so the still frame a paused player must show did
   not exist. The producer now ignores pause until the first picture lands, then
   holds it.

## Why playback was slow and out of sync

Measured in a debug build: **13.3 frames/s with 75 ms/frame in decode** for a
60 fps source. The picture advanced ~0.45 s per 2 s of wall time — it ran at
0.22× the audio and could never catch up.

Cause: the root `Cargo.toml` already pins `opt-level = 3` for the picture,
capture, mux and lyrics crates (see `[profile.dev.package.*]`), but **`openh264`
— the software H.264 decoder — was not in that list**, so the codec ran at
opt-level 0. The same file already records the identical lesson for the NVENC
encoder (34 ms/frame vs 4 ms).

Fix: `[profile.dev.package.openh264] opt-level = 3` and
`[profile.dev.package.openh264-sys2] opt-level = 3`. After: 60.0 frames/s,
5–8 ms/frame decode, frame pts tracking wall time exactly.

Known remaining gap (not fixed yet): the producer is paced by its own `dt` loop
and never drops frames, so if throughput ever falls below real time (4K, a slow
machine, a non-optimized build) the picture falls behind permanently.
`_syncDisplay` cannot detect it as written: it compares the audio position with
a wall-clock extrapolation *of the same audio position*. The robust fix is to
push the audio position into the session (`display_set_clock`) and let the
producer drop late frames / wait when ahead; also worth making
`display_start` non-blocking and skipping the encoder in `frames_only`.

## Verification recipe

```sh
# Rust
nix develop --command cargo test -p beadline-picture
# new texture unit test (full lib run segfaults at teardown, see below)
nix develop --command cargo test -p ffi_beadline --lib an_empty_buffer_still_yields_a_valid_payload
# Dart
nix develop --command flutter analyze lib
# Run + look at it (Wayland/niri; xdotool does NOT see windows here)
nix develop --command flutter run -d linux
niri msg --json windows | python3 -c "import json,sys;[print(w['id'],w['title'][:40]) for w in json.load(sys.stdin)]"
niri msg action screenshot-window --id <id> --path /tmp/window.png   # then read it
```

Pointer injection works if needed: `ydotoold --socket-path=$XDG_RUNTIME_DIR/.ydotool_socket`,
then `ydotool mousemove --absolute X Y` where X/Y are on a **0–32767 axis**, not pixels.
The user can also just click a queue item themselves. Synthetic clicks/keys were
unreliable here; the session bus works better:
`dbus-send --session --dest=org.mpris.MediaPlayer2.com.example.beadline.playback.instance<PID>
--type=method_call /org/mpris/MediaPlayer2 org.mpris.MediaPlayer2.Player.Previous`
switches song and starts playback (Play alone does nothing at end-of-song, and
Seek/SetPosition are not wired).

## Still unverified / not done

- `cargo test -p ffi_beadline --lib` reports all tests passing, then the test
  binary exits with SIGSEGV during teardown (pre-existing, unrelated to the
  display code; the texture test passes in isolation).
- Android device run — **done** on `2602EPTC0G` (Android 16, API 36):
  single mpv played a 1080p source with an external audio track
  (`audio-delay` 5700 ms), MediaCodec decode (`c2.mtk.avc.decoder`), and the
  Rust lyric texture over the video (screenshot at 0:23/5:14). media_kit logs
  `h264_mediacodec: Both surface and native_window are NULL` while the output
  surface is still attaching, then renders normally.
- Android **release** restore/playback was broken by
  `shared_preferences_android` 2.5.x's JNI path (`NoSuchMethodError ...
  SharedPreferencesApiRegistrar.getAll`): the queue restored its songs but not
  the active index, so no song could start. `pubspec.yaml` overrides it to
  `2.4.23` (the last method-channel release); release restore and playback are
  verified. 4K AV1 `千灯绘` plays with `av1_mediacodec` (hardware). Its source
  is still a `file_picker` cache path, so it needs re-importing/copying into
  permanent storage for durability.
- Live checks still worth doing: switching original/accompaniment mid-song
  (track + delay swap), seek/pause on the merged player, and a shorter video
  freezing its last frame while the audio continues.
- 4K headroom: `hwdec=no` is now Windows-only (old D3D11VA workaround); Linux
  and Android keep media_kit's hardware-decode default. The 4K30 cast probe
  passes; local 4K60 and 4K + lyrics both play (the earlier black was a missing
  picker-cache file; next bullet).
- **The 4K black was a missing picker-cache source, not the renderer.**
  千灯绘 had two display sources, both under `cache/file_picker/...`; Android
  purged the preferred one. The queue kept the song metadata (title,
  duration), so the player opened a nonexistent file and stayed black.
  Restoring the file made the original AV1 4K60 play. A test LRC added to the
  unit also rendered over the 4K video, so **4K + lyrics works with the lyric
  `Texture`**; no overlay, decoder or resolution change is needed. The
  repeated `av1_mediacodec` / `h264_mediacodec` "Both surface and
  native_window are NULL" warnings are benign.
- The import flow stores file-picker **cache** paths. Android can purge that
  cache; picked media must be copied into permanent storage, and existing
  picker-path units migrated. The `hasLyrics` guard in the display is only a
  no-op optimization (skip an empty layer), not a 4K workaround.
- The startup `moov atom not found` race and the external-track accumulation
  are fixed (serialized video operations + resume-after-open; `audio-remove`
  before each attach).
- Phase 0.5 release + hardware-encode `rtf_probe` measurement — **done** with
  the in-app `hw_pipeline_probe` on `2602EPTC0G` (release APK, app foreground,
  8 CPUs, 4 rayon threads):

  | source | backend | condition | media | wall | RTF |
  |---|---|---|---|---|---|
  | 1080p60, 20 s | hardware decode + encode (MediaCodec) | foreground (8 CPUs) | 19.983 s | 3.403 s | **5.87×** |
  | 1080p60, 20 s | hardware decode + encode (MediaCodec) | background receiver (4 CPUs) | 19.983 s | 7.600 s | **2.63×** |
  | 4K30, 10 s | hardware decode + encode (MediaCodec) | foreground (8 CPUs) | 9.967 s | 4.193 s | **2.38×** |
  | 1080p60, 20 s | software (openh264) | foreground (8 CPUs) | 19.983 s | 21.421 s | **0.93×** |
  | 4K60 AV1 `千灯绘`, 10 s | hardware AV1 decode + hardware encode | foreground (8 CPUs, 4 rayon) | 9.983 s | 9.505 s | **1.05×** |
  | 4K60 AV1 `千灯绘`, 10 s | hardware AV1 decode + hardware encode | background receiver (4 CPUs, 4 rayon) | 9.983 s | 14.257 s | **0.70×** |
  | 4K30 AV1 `花骨朵` 6.69 Mbps, 10 s | hardware AV1 decode + hardware encode | foreground (8 CPUs, 8 rayon) | 9.969 s | 5.225 s | **1.91×** |
  | 4K30 AVC `花骨朵` 18.70 Mbps, 10 s | hardware H.264 decode + hardware encode | foreground (8 CPUs, 8 rayon) | 10.135 s | 4.954 s | **2.05×** |
  | 4K30 AV1 `花骨朵` 6.69 Mbps, 10 s | hardware AV1 decode + hardware encode | background receiver (4 CPUs, 4 rayon) | 9.969 s | 6.848 s | **1.46×** |
  | 4K30 AVC `花骨朵` 18.70 Mbps, 10 s | hardware H.264 decode + hardware encode | background receiver (4 CPUs, 4 rayon) | 10.135 s | 8.056 s | **1.26×** |

  The `花骨朵` pair is the controlled codec A/B: same 4K30 content and
  60–70 s segment; the AV1 source is 136 MB, the AVC source 380 MB
  (2.8× larger, 6.69 vs 18.70 Mbps). Foreground AVC is only ~7% faster
  (2.05× vs 1.91×; AV1 decode 7.42 vs H.264 6.65 ms/f). In the 4-CPU
  background set the order flips: AV1 1.46× vs AVC 1.26×, and the AVC
  render stage also inflates (18.06 vs 15.51 ms/f) because the 3× bitrate
  decode contends with the render/encode overlap. Both stay above real
  time at 4K30; AV1 is the smaller and (background) faster source.

  The 4K60 AV1 sample is a 10 s mid-song slice (60 s offset) of the real
  3840×2160 60 fps file. Decode and encode are hardware MediaCodec; the
  4K lyric **draw/composite is CPU software**. In the pre-rewrite run,
  foreground stage cost was decode 6.82 ms/f, render/composite 9.98 ms/f
  (draw 6.61 + composite 3.37), encode 4.76 ms/f. Background the same
  render rose to 16.94 ms/f and decode to 8.33 ms/f, because Android grants
  the broadcast process 4 CPUs and a lower CPU/frequency set; that version
  missed real time (0.70×). At 60 fps the foreground run had only ~5%
  headroom; 4K30 H.264 (2.38×) is a different codec/frame-rate case and is
  not comparable.

  1080p60 survives the background cpuset (5.87× → 2.63×), but the same
  ~2.2× drop made 4K60 AV1 fall below real time (1.05× → 0.70×) before the
  integer-row scaler rewrite.

  **Post banded-parallel + glyph-cache measurements (2026-12-02).** The
  conversion and composite paths now split large dirty bands across rayon
  stripes, and the lyric renderer caches rasterized glyph coverage masks
  (`GlyphKey` = glyph id + exact scale/position bits + bold). The glyph cache
  is the larger win: at 1440p draw fell from 9.15 to 5.63 ms/f and RTF rose
  from 0.933× to 1.143×. Same device, profile APK, unpaced probe, **4-CPU
  background cpuset**, 4 rayon threads:

  | source → output | RTF | wall | draw | composite | decode | scale | mux |
  |---|---|---|---|---|---|---|---|
  | native 1440p60 AV1 → 1440 | **1.143×** | 8.734 s | 5.63 | 4.11 | 5.86 | — | — |
  | 4K60 AV1 → 1080 | **0.931–1.104×** | 9.042–10.721 s | 3.22–3.64 | 2.73–2.88 | 10.13–12.00 | 2.01–2.16 | 2.20–2.34 |
  | 4K60 AV1 → 720 | **0.985–0.989×** | 10.092–10.131 s | 1.92 | 1.82–2.13 | 12.32–12.41 | 2.44–2.61 | 2.64–2.78 |
  | 4K30 AV1 → 720 | **1.996×** | 4.992 s | 1.86 | 1.64 | 12.26 | 2.34 | 2.64 |
  | 4K30 AV1 → 1080 | **1.777×** | 5.607 s | 3.55 | 2.83 | 12.30 | 2.07 | 2.42 |
  | 4K30 AV1 → 1440 | **0.958×** | 10.400 s | 5.90 | 2.72 | 12.44 | 19.97 | 20.38 |
  | 4K60 AV1 → 2160 (old) | **0.650×** | — | — | — | — | — | — |
  | 4K60 AV1 → 1440 (old) | **0.429×** | — | — | — | — | — | — |

  Native 1440 and the current-content 4K30 rows clear real time in the
  background cpuset; 4K30→1080 and 4K30→720 have comfortable headroom.
  The 4K60→1080 runs at 0.931–1.104× and 4K60→720 at 0.985–0.989× are the
  **background** worst case, not the real-cast budget. 4K30→1440 still misses
  in the background because the fractional 1.5× scaler costs ~20 ms/f and mux
  also rises to ~20 ms/f — draw/composite are not the bottleneck there. The
  old “minimum 1.044×” claim covered 720p output and is superseded.

  **Real-cast cpuset (2026-12-03).** With a cast session active and the app
  foreground, the process was `Cpus_allowed_list: 0-7` (`cpuset:/top-app`),
  not the `0-3` background cpuset used above. Re-running the same unpaced
  probe on the real-cast cpuset (8 CPUs, 8 rayon, plain-MP4 cast active so
  the cast itself did not contend) gives:

  | source → output | RTF | wall | note |
  |---|---|---|---|
  | 4K30 AV1 → 1080 | **2.948×** | 3.381 s | shipped default |
  | 4K60 AV1 → 1080 | **1.561–1.646×** | 6.064–6.394 s | two runs, shipped default |
  | 4K60 AV1 → 720 | **1.756×** | 5.684 s | explicit 720 TV |
  | 4K30 AV1 → 1440 | **2.048×** | 4.866 s | probe only; cast refuses >1920 px |
  | 4K60 AV1 → 1440 | **1.064×** | 9.380 s | probe only; cast refuses >1920 px |
  | 4K60 AV1 → 2160 | **1.546×** | 6.458 s | probe only; cast refuses >1920 px |

  The 4K60→1080 default now clears real time on the real-cast cpuset; the
  0.931–1.104× background range must not be presented as the cast result.
  4K60→720 also clears (1.756×). The 1440/2160 rows are diagnostic only:
  `validate_cast_source_for_output` enforces `MAX_CAST_DIM = 1920` px per
  side, so the shipped cast never emits those sizes. Report `cpus` and
  `rayon_threads` with every RTF number.

  **Automatic output-height policy (2026-12-02):** `FALLBACK_TARGET_HEIGHT`
  is **1080**, and `resolve_output_height` caps an advertised TV ceiling at
  **1080** (`MAX_CAST_OUTPUT_HEIGHT`). A 4K source plus lyrics on a 4K TV is
  therefore composited at 1080p instead of being refused; an explicitly 720p
  TV still gets 720p because the cap is a `min`; no path upscales. This makes
  the shipped default path the 1080p row above for both current 4K30
  (**2.948×** real-cast; 1.777–1.805× background) and 4K60
  (**1.561–1.646×** real-cast). The cap also matches the cast spec
  (`MAX_CAST_DIM = 1920` px per side), so 1440/2160 outputs are refused
  before encoding; a 1440/4K preference remains future work.

  **Android RTF policy:** every Android RTF measurement must report the
  actual `cpus`, `rayon_threads`, and cpuset/foreground state. The 2026-12-02
  rows above are background (4 CPUs, 4 rayon); the 2026-12-03 rows are the
  real-cast cpuset (8 CPUs, 8 rayon). Historical foreground rows are headroom
  only, not the gate.

  Software misses real time and drops frames (1169/1200); hardware has 5.9×
  (1080p60) and 2.4× (4K30) headroom.
  These `hw`/`sw` rows are the **unpaced capability loop** (`run_unpaced`): it
  races the pipeline to measure how fast it can catch up. The shipped cast
  drives `run_paced`, which sleeps once it is `LEAD_SECONDS` ahead, so its
  steady-state RTF is ~1.1–1.2 by design (the cast A/B recorded 1.119). The
  5.87×/2.38× are headroom, not the cast's steady speed.
- The **shipped cast/export default is already Auto** (hardware with
  construction-time software fallback): `loadEncoderMode()` returns 0 unless
  the user chose otherwise, and `HwPreference::Off` is only the enum's
  low-level default. The earlier on-device A/B is recorded in
  `cast_api.rs` (RTF 1.119, PSNR 39.5 dB / SSIM 0.989, karaoke fill
  pixel-identical at t=1.0/2.5/4.0 s).
- Requirement 3 (mid-run style flip) A/B on the release build:
  `hw-style` output changed **0.7 ms** after the flip; `sw-style` 1.9 ms.
  Both propagate the rewrite immediately. These two runs use the shipped
  *paced* loop plus the style rewind, so their reported RTF (1.104 / 0.708)
  is not a throughput comparison — the propagation time is the gate. The
  unpaced rows above are the throughput measurements.
- Probe reports are now written to the app's external files dir so a
  non-debuggable release build can be surveyed without `run-as`.
- The refactor and policy migration are committed; the integer fast-path
  scaler, diagnostic probe/reporting, local receiver script, and this doc
  are uncommitted.
- **Next step (done):** the single-player merge is implemented — one mpv owns
  video + audio + clock and the Rust renderer supplies only the lyric layer;
  see [single-player-plan.md](./single-player-plan.md). The `display_api`
  texture pipeline is no longer used by Dart and can be deleted after the live
  checks above.
