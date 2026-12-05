# beadline developer tasks. `just` with no arguments lists them.

default:
    @just --list

# ---------------------------------------------------------------------------
# Cast — local reference renderer
#
# The app casts to a plain DLNA DMR. `gmediarender` is exactly that, so it
# exercises discovery, the composited HLS URL, buffering and timing without a
# TV. Dev-only: nothing here ships, and a reference renderer is not proof of
# what a real (black-box) TV does with the stream.
#
# Phone and PC must be on the same network. The media server runs on the
# *phone*, so only the renderer's port has to be reachable on this machine.
# ---------------------------------------------------------------------------

# Default route's interface and address: the LAN the phone is on too.
lan_iface := `ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}'`
lan_ip := `ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="src"){print $(i+1); exit}}'`

# libupnp listens here; libupnp bumps it when taken (the log names the one used).
cast_port := "49152"

# Debug-only: address for the cast sheet's manual field when discovery fails.
cast-address:
    @echo "{{lan_ip}}:{{cast_port}}"

# Unlike gmediarender, this is the app's own example renderer: it implements
# the AVTransport/ConnectionManager/RenderingControl calls beadline makes and
# plays the pushed URL with mpv. Prefer it when validating the real phone ->
# HLS -> renderer path, especially when SSDP is blocked on the LAN.
#
# Debug-only: if the phone cannot open a TCP connection to this PC (AP
# isolation or host firewall), use `adb reverse` and the manual field:
#   adb reverse tcp:80 tcp:49152
#   enter 127.0.0.1 in the cast sheet
# Release builds hide that field; it is not the normal discovery path.
#
# In-repo local DLNA renderer (diagnostic only — not a deliverable).
cast-local *ARGS:
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ -z "{{lan_ip}}" ]]; then
      echo "cannot determine the LAN IP; pass --ip <ip> in ARGS" >&2
      exit 1
    fi
    exec nix develop --command cargo run -p beadline-cast --example local_renderer -- \
      --ip "{{lan_ip}}" {{ARGS}}

# Same in-repo renderer without a video window or audio output.
cast-local-headless *ARGS:
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ -z "{{lan_ip}}" ]]; then
      echo "cannot determine the LAN IP; pass --ip <ip> in ARGS" >&2
      exit 1
    fi
    exec nix develop --command cargo run -p beadline-cast --example local_renderer -- \
      --ip "{{lan_ip}}" --no-video --mute {{ARGS}}

# Headless gmediarender + HLS smoke test (diagnostic only).
cast-smoke *ARGS:
    #!/usr/bin/env bash
    set -euo pipefail
    exec nix develop --command python3 scripts/dlna_smoke.py {{ARGS}}

# Run the reference renderer: video in a window, sound through PipeWire.
# Extra arguments go to gmediarender (e.g. --gstout-audiosink=pulsesink).
cast-renderer *ARGS:
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ -z "{{lan_iface}}" ]]; then
      echo "cannot determine the LAN interface; pass -I <iface> explicitly" >&2
      exit 1
    fi
    exec nix develop --command gmediarender \
      -I "{{lan_iface}}" -f "Beadline Renderer" -p "{{cast_port}}" \
      --gstout-videosink=autovideosink \
      --gstout-audiosink=autoaudiosink \
      --logfile=/tmp/gmediarender.log \
      {{ARGS}}

# Same renderer without a video window: hear the cast, no player window.
cast-renderer-audio *ARGS:
    #!/usr/bin/env bash
    set -euo pipefail
    if [[ -z "{{lan_iface}}" ]]; then
      echo "cannot determine the LAN interface; pass -I <iface> explicitly" >&2
      exit 1
    fi
    exec nix develop --command gmediarender \
      -I "{{lan_iface}}" -f "Beadline Renderer (audio)" -p "{{cast_port}}" \
      --gstout-videosink=fakesink \
      --gstout-audiosink=autoaudiosink \
      --logfile=/tmp/gmediarender.log \
      {{ARGS}}

# Prove the desktop audio path the renderer uses (a few seconds of tone).
cast-audio-test:
    #!/usr/bin/env bash
    set -euo pipefail
    nix develop --command gst-launch-1.0 -q \
      audiotestsrc num-buffers=5 ! audioconvert ! autoaudiosink

# Follow what the renderer does with the stream (URI push, fetch, EOS).
cast-log:
    #!/usr/bin/env bash
    set -euo pipefail
    touch /tmp/gmediarender.log
    exec tail -f /tmp/gmediarender.log
