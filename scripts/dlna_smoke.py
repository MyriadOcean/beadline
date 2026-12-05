#!/usr/bin/env python3
"""Drive a local gmediarender with HLS — dev-only cast smoke test.

This is a **diagnostic only — not a deliverable**. It proves that the DLNA
transport (description parse, ``SetAVTransportURI``, ``Play``, HLS fetch and
position advance) works against a plain local DMR. It does *not* prove
picture/lyric fidelity on a real TV and must never be described as meeting
the display requirements.

The app runs the real HLS media server on the phone. Here we generate a
small HLS fixture with ffmpeg and serve it from this machine, then push its
URL to ``gmediarender``. The renderer is started by this script, so no
phone or TV is required. The sinks are ``fakesink``: this proves decode and
HLS fetch, not real-time pacing or latency.

Usage (from the repo root)::

    nix develop --command python3 scripts/dlna_smoke.py
    just cast-smoke

Useful arguments::

    --interface enp7s0       override the detected LAN interface
    --ip 192.168.1.20        override the advertised IP
    --duration 20            HLS fixture duration in seconds
    --hls-dir path           serve an existing HLS dir instead of generating
    --renderer-port 49152   override the DMR HTTP port

Why not SSDP discovery? gmediarender and this script run on the same host;
the production discovery deliberately skips its own address, and a local
receiver does not answer the app's multicast M-SEARCH on every setup. The
real cast path is still exercised over the LAN via the description URL and
SOAP control. For phone -> PC discovery use ``just cast-address`` and the
manual address field.
"""

from __future__ import annotations

import argparse
import http.server
import random
import re
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path


AVT_SERVICE = "urn:schemas-upnp-org:service:AVTransport:1"
CONTENT_TYPE_HLS = "application/vnd.apple.mpegurl"


def run(cmd: list[str], *, check: bool = True) -> subprocess.CompletedProcess[str]:
    return subprocess.run(cmd, check=check, text=True, capture_output=True)


def local_route() -> tuple[str | None, str | None]:
    """Return (interface, IPv4) from the default route."""
    proc = run(["ip", "route", "get", "1.1.1.1"], check=False)
    if proc.returncode != 0:
        return None, None
    iface = ip = None
    fields = proc.stdout.split()
    for i, field in enumerate(fields):
        if field == "dev" and i + 1 < len(fields):
            iface = fields[i + 1]
        if field == "src" and i + 1 < len(fields):
            ip = fields[i + 1]
    return iface, ip


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("0.0.0.0", 0))
        return s.getsockname()[1]


def free_renderer_port() -> int:
    """gmediarender only accepts 49152..65535 for its HTTP/UPnP port."""
    rng = random.SystemRandom()
    for _ in range(200):
        port = rng.randrange(49152, 65536)
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
            try:
                s.bind(("0.0.0.0", port))
            except OSError:
                continue
            return port
    raise RuntimeError("no free gmediarender port in 49152..65535")


def log_tail(path: Path, lines: int = 40) -> str:
    try:
        text = path.read_text(errors="replace").splitlines()
    except OSError:
        return ""
    return "\n".join(text[-lines:])


def http_get(url: str, timeout: float = 2.0) -> bytes:
    with urllib.request.urlopen(url, timeout=timeout) as response:
        return response.read()


def soap(control_url: str, action: str, args: str) -> str:
    body = (
        '<?xml version="1.0" encoding="utf-8"?>\r\n'
        '<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" '
        's:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">'
        f"<s:Body><u:{action} xmlns:u=\"{AVT_SERVICE}\">{args}</u:{action}>"
        "</s:Body></s:Envelope>"
    ).encode()
    request = urllib.request.Request(
        control_url,
        data=body,
        method="POST",
        headers={
            "Content-Type": 'text/xml; charset="utf-8"',
            "SOAPAction": f'"{AVT_SERVICE}#{action}"',
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=5) as response:
            return response.read().decode(errors="replace")
    except urllib.error.HTTPError as exc:
        detail = exc.read().decode(errors="replace")
        raise RuntimeError(f"{action} failed HTTP {exc.code}: {detail}") from exc


def local_name(tag: str) -> str:
    return tag.rsplit("}", 1)[-1]


def find_text(xml: str, name: str) -> str | None:
    root = ET.fromstring(xml)
    for node in root.iter():
        if local_name(node.tag) == name:
            return node.text or ""
    return None


def xml_escape(value: str) -> str:
    return (
        value.replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace('"', "&quot;")
        .replace("'", "&apos;")
    )


def find_av_transport(description_xml: str, base_url: str) -> str:
    root = ET.fromstring(description_xml)
    url_base = None
    for node in root.iter():
        if local_name(node.tag) == "URLBase" and node.text:
            url_base = node.text.strip()
            break
    base = url_base or base_url
    for service in root.iter():
        if local_name(service.tag) != "service":
            continue
        service_type = control_url = None
        for child in service:
            name = local_name(child.tag)
            if name == "serviceType":
                service_type = (child.text or "").strip()
            elif name == "controlURL":
                control_url = (child.text or "").strip()
        if service_type == AVT_SERVICE and control_url:
            return urllib.parse.urljoin(base, control_url)
    raise RuntimeError("device description has no AVTransport control URL")


def wait_for_description(url: str, timeout: float = 10.0) -> str:
    deadline = time.monotonic() + timeout
    last_error: Exception | None = None
    while time.monotonic() < deadline:
        try:
            return http_get(url).decode(errors="replace")
        except Exception as exc:  # noqa: BLE001 - diagnostic retry loop
            last_error = exc
            time.sleep(0.2)
    raise RuntimeError(f"renderer did not answer {url}: {last_error}")


def generate_hls(directory: Path, duration: int) -> None:
    cmd = [
        "ffmpeg",
        "-hide_banner",
        "-loglevel",
        "error",
        "-y",
        "-f",
        "lavfi",
        "-i",
        "testsrc2=size=1280x720:rate=30",
        "-f",
        "lavfi",
        "-i",
        "sine=frequency=440:sample_rate=48000",
        "-t",
        str(duration),
        "-c:v",
        "libx264",
        "-preset",
        "veryfast",
        "-tune",
        "zerolatency",
        "-g",
        "30",
        "-keyint_min",
        "30",
        "-sc_threshold",
        "0",
        "-b:v",
        "2M",
        "-c:a",
        "aac",
        "-b:a",
        "128k",
        "-f",
        "hls",
        "-hls_time",
        "1",
        "-hls_list_size",
        "0",
        "-hls_segment_filename",
        str(directory / "seg%03d.ts"),
        str(directory / "index.m3u8"),
    ]
    proc = run(cmd, check=False)
    if proc.returncode != 0:
        raise RuntimeError(f"ffmpeg failed:\n{proc.stderr[-2000:]}")


class HlsHandler(http.server.SimpleHTTPRequestHandler):
    playlist_requests = 0
    segment_requests = 0

    def do_GET(self) -> None:  # noqa: N802 - stdlib method name
        if self.path.endswith(".m3u8"):
            type(self).playlist_requests += 1
        elif self.path.endswith(".ts"):
            type(self).segment_requests += 1
        super().do_GET()

    def log_message(self, format: str, *args: object) -> None:
        # Keep the test output focused; the gmediarender log has the details.
        pass


def start_http(directory: Path, port: int) -> http.server.ThreadingHTTPServer:
    handler = lambda *args, **kwargs: HlsHandler(  # noqa: E731
        *args, directory=str(directory), **kwargs
    )
    server = http.server.ThreadingHTTPServer(("0.0.0.0", port), handler)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    return server


def start_renderer(
    iface: str, port: int, log_path: Path, extra: list[str]
) -> subprocess.Popen[str]:
    cmd = [
        "gmediarender",
        "-I",
        iface,
        "-f",
        "Beadline Smoke Renderer",
        "-p",
        str(port),
        "--gstout-videosink=fakesink",
        "--gstout-audiosink=fakesink",
        f"--logfile={log_path}",
        *extra,
    ]
    return subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.STDOUT, text=True)


def wait_playing(control_url: str, timeout: float) -> int:
    deadline = time.monotonic() + timeout
    state = "UNKNOWN"
    position = 0
    while time.monotonic() < deadline:
        state_body = soap(
            control_url, "GetTransportInfo", "<InstanceID>0</InstanceID>"
        )
        state = find_text(state_body, "CurrentTransportState") or state
        position_body = soap(
            control_url, "GetPositionInfo", "<InstanceID>0</InstanceID>"
        )
        rel = find_text(position_body, "RelTime") or "0:00:00"
        match = re.fullmatch(r"(\d+):(\d{2}):(\d{2})", rel)
        if match:
            position = (
                int(match.group(1)) * 3600
                + int(match.group(2)) * 60
                + int(match.group(3))
            )
        if state == "PLAYING" and position > 0:
            return position
        if state == "STOPPED" and position > 0:
            return position
        time.sleep(0.25)
    raise RuntimeError(
        f"renderer did not advance (state={state}, position={position}s)"
    )


def main() -> int:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("--interface", help="LAN interface (default: route lookup)")
    parser.add_argument("--ip", help="advertised LAN IPv4 (default: route lookup)")
    parser.add_argument("--duration", type=int, default=20, help="HLS seconds (20)")
    parser.add_argument(
        "--hls-dir",
        type=Path,
        help="serve an existing HLS directory (e.g. rtf_probe output)",
    )
    parser.add_argument("--renderer-port", type=int, help="DMR HTTP port (default: free)")
    parser.add_argument("--http-port", type=int, help="HLS HTTP port (default: free)")
    parser.add_argument(
        "--renderer-arg",
        action="append",
        default=[],
        help="extra argument passed to gmediarender (repeatable)",
    )
    args = parser.parse_args()

    route_iface, route_ip = local_route()
    iface = args.interface or route_iface
    ip = args.ip or route_ip
    if not iface or not ip:
        print("cannot determine LAN interface/IP; pass --interface and --ip", file=sys.stderr)
        return 2
    if shutil.which("gmediarender") is None:
        print("gmediarender not found; run inside `nix develop`", file=sys.stderr)
        return 2
    if shutil.which("ffmpeg") is None:
        print("ffmpeg not found; run inside `nix develop`", file=sys.stderr)
        return 2
    if args.renderer_port is not None and not 49152 <= args.renderer_port <= 65535:
        print("gmediarender --port must be in 49152..65535", file=sys.stderr)
        return 2

    workdir = Path(tempfile.mkdtemp(prefix="beadline-dlna-smoke-"))
    renderer_port = args.renderer_port or free_renderer_port()
    http_port = args.http_port or free_port()
    renderer_log = workdir / "gmediarender.log"
    hls_dir = workdir / "hls"
    hls_dir.mkdir()
    renderer: subprocess.Popen[str] | None = None
    server: http.server.ThreadingHTTPServer | None = None
    ok = False

    try:
        if args.hls_dir is not None:
            hls_dir = args.hls_dir.expanduser().resolve()
            if not (hls_dir / "index.m3u8").is_file():
                raise RuntimeError(f"no index.m3u8 in {hls_dir}")
            print(f"fixture:  {hls_dir} (existing HLS)")
        else:
            print(f"fixture:  {hls_dir} ({args.duration}s, 1280x720@30)")
            generate_hls(hls_dir, args.duration)
        server = start_http(hls_dir, http_port)
        print(f"HLS:      http://{ip}:{http_port}/index.m3u8")
        renderer = start_renderer(iface, renderer_port, renderer_log, args.renderer_arg)
        description_url = f"http://{ip}:{renderer_port}/description.xml"
        description = wait_for_description(description_url)
        control_url = find_av_transport(description, description_url)
        print(f"renderer: {description_url}")
        print(f"control:  {control_url}")

        media_url = f"http://{ip}:{http_port}/index.m3u8"
        didl = (
            '<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" '
            'xmlns:dc="http://purl.org/dc/elements/1.1/" '
            'xmlns:upnp="urn:schemas-upnp-org:metadata-1-0/upnp/">'
            '<item id="0" parentID="-1" restricted="1">'
            "<upnp:class>object.item.videoItem</upnp:class>"
            "<dc:title>Beadline DLNA smoke</dc:title>"
            f'<res protocolInfo="http-get:*:{CONTENT_TYPE_HLS}:*">'
            f"{xml_escape(media_url)}</res></item></DIDL-Lite>"
        )
        soap(
            control_url,
            "SetAVTransportURI",
            "<InstanceID>0</InstanceID>"
            f"<CurrentURI>{xml_escape(media_url)}</CurrentURI>"
            f"<CurrentURIMetaData>{xml_escape(didl)}</CurrentURIMetaData>",
        )
        soap(control_url, "Play", "<InstanceID>0</InstanceID><Speed>1</Speed>")
        position = wait_playing(control_url, timeout=12.0)
        if HlsHandler.playlist_requests == 0:
            raise RuntimeError("renderer never fetched index.m3u8")
        if HlsHandler.segment_requests == 0:
            raise RuntimeError("renderer fetched the playlist but no HLS segments")
        print(
            f"OK:       player advanced to {position}s; "
            f"{HlsHandler.segment_requests} HLS segment(s) fetched"
        )
        ok = True
    except Exception as exc:  # noqa: BLE001 - diagnostic entry point
        print(f"FAIL: {exc}", file=sys.stderr)
        if renderer_log.exists():
            tail = log_tail(renderer_log)
            if tail:
                print("--- gmediarender.log (tail) ---", file=sys.stderr)
                print(tail, file=sys.stderr)
    finally:
        if renderer is not None:
            renderer.terminate()
            try:
                renderer.wait(timeout=5)
            except subprocess.TimeoutExpired:
                renderer.kill()
        if server is not None:
            server.shutdown()
            server.server_close()
        shutil.rmtree(workdir, ignore_errors=True)
    return 0 if ok else 1


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
