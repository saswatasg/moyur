#!/usr/bin/env python3
"""Moyur's VPN (VPN.swift, Tunnel/), end to end, offline, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/moyur_vpn.py`. A WireGuard
server for tests (Tunnel/cmd/testpeer) runs on 127.0.0.1; its own network,
inside it, answers every name with itself and serves a page that says who
reached it. So a page that shows the tunnel's address came through the
tunnel, and one looked up by name was looked up inside it.

In its own world (never the Moyur someone is using):

- A configuration brought in turns the VPN on, offers the tool, and a page
  by name comes through the tunnel; Moyur sent the name, not an address.
- Calls are off: RTCPeerConnection throws, also in a frame made by script.
- This Mac stays direct: a page on 127.0.0.1 opens with the VPN on.
- The tunnel ending: a page fails with the VPN's page (nothing direct),
  then it comes back by itself and the page with it.
- Off: pages no longer reach the tunnel. On again across a relaunch: the
  first page waits for the tunnel rather than failing.
- Remove: the tool goes, the configuration is gone.
- A file that isn't a configuration is refused with a reason.
"""
import json
import subprocess
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sv.use("moyur-vpn")
PEER = ROOT / "build" / "moyur-testpeer"
NAME = "http://news.example.test/"


class Local(BaseHTTPRequestHandler):
    def do_GET(self):
        body = b"<!doctype html><title>local</title><p id=via>local</p>"
        self.send_response(200); self.send_header("Content-Type", "text/html"); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Local); threading.Thread(target=srv.serve_forever, daemon=True).start()
LOCAL = f"http://127.0.0.1:{srv.server_port}/"


def peer():
    subprocess.run(["go", "build", "-o", str(PEER), "./cmd/testpeer"], cwd=ROOT / "Tunnel", check=True)
    p = subprocess.Popen([str(PEER)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
    first = json.loads(p.stdout.readline())
    if "conf" not in first: raise SystemExit(f"test peer: {first}")
    return p, first["conf"]


def counts(p):
    p.stdin.write("\n"); p.stdin.flush()
    return json.loads(p.stdout.readline())


def vpn(**f): return sv.cmd({"do": "vpn", **f})


def wait_vpn(want, within=20):
    until = time.time() + within
    s = vpn()
    while time.time() < until:
        s = vpn()
        if s["phase"].startswith(want): return s
        time.sleep(0.3)
    return s


def tab(id):
    return next((t for t in sv.cmd({"do": "tabs"})["tabs"] if t["id"].startswith(id[:8])), {})


def via(id, within=12):
    until = time.time() + within
    seen = None
    while time.time() < until:
        try:
            seen = sv.ev(id, "document.getElementById('via') && document.getElementById('via').textContent")
        except Exception:
            seen = None
        if seen: return seen
        time.sleep(0.3)
    return seen


def failure(id, within=12):
    until = time.time() + within
    f = ""
    while time.time() < until:
        f = tab(id).get("failure", "")
        if f: return f
        time.sleep(0.3)
    return f


def run(t):
    p, conf = peer()
    try:
        sv.setup(); sv.launch()
        s = vpn()
        t.ok("before a configuration: off, and no VPN tool", not s["on"] and not s["offered"], s)

        try:
            vpn(conf="[Interface]\nAddress = 10.0.0.2/32\n")
            t.ok("a file that isn't a configuration is refused", False)
        except RuntimeError as e:
            t.ok("a file that isn't a configuration is refused, saying why", "WireGuard" in str(e), str(e))

        s = vpn(conf=conf, name="Test server")
        t.ok("brought in: on, and offered", s["on"] and s["offered"] and s["profile"] == "Test server", s)
        items = sv.cmd({"do": "moremenu"})["items"]
        t.ok("its switch is in the ⋮ menu", "Turn VPN Off" in items, items)
        s = wait_vpn("connected")
        t.ok("connected (a handshake with the server)", s["phase"] == "connected" and s["port"] > 0 and s["proxied"], s)
        t.ok("calls are off in every page while it's on", s["scripts"] == 1, s)

        a = sv.cmd({"do": "open", "url": NAME})["id"]
        t.ok("a page by name comes through the tunnel", via(a) == "10.66.0.2", (via(a, 1), tab(a)))
        until = time.time() + 5
        s = vpn()
        while s["names"] < 1 and time.time() < until:
            time.sleep(0.5); s = vpn()
        t.ok("…and Moyur sent the name, to be looked up inside", s["names"] >= 1, s)
        t.ok("…which the server's own resolver answered", counts(p)["lookups"] >= 1)

        rtc = sv.ev(a, "(() => { try { new RTCPeerConnection(); return 'made' } catch (e) { return e.name } })()")
        t.ok("RTCPeerConnection throws NotAllowedError", rtc == "NotAllowedError", rtc)
        framed = sv.ev(a, """(() => { const f = document.createElement('iframe'); document.body.appendChild(f);
            try { new f.contentWindow.RTCPeerConnection(); return 'made' } catch (e) { return e.name } })()""")
        t.ok("…also from a frame made by script", framed == "NotAllowedError", framed)

        l = sv.cmd({"do": "open", "url": LOCAL})["id"]
        t.ok("this Mac stays direct: a page on 127.0.0.1 opens", via(l) == "local", tab(l))

        vpn(kill=True)
        time.sleep(0.3)
        sv.cmd({"do": "go", "id": a, "url": NAME + "after"})
        f = failure(a, within=6)
        t.ok("the tunnel ended: the page fails with the VPN's page, nothing direct", f == vpn()["failure"], (f, vpn()))
        s = wait_vpn("connected", within=20)
        t.ok("…it comes back by itself", s["phase"] == "connected", s)
        t.ok("…and the page with it", via(a) == "10.66.0.2" and tab(a).get("failure") == "", tab(a))

        before = counts(p)["hits"]
        s = vpn(on=False)
        t.ok("off: the proxy is gone", not s["on"] and not s["proxied"] and s["scripts"] == 0, s)
        b = sv.cmd({"do": "open", "url": NAME + "off"})["id"]
        time.sleep(4)
        t.ok("…and a page no longer reaches the tunnel", counts(p)["hits"] == before and via(b, 1) is None, tab(b))

        vpn(on=True)
        wait_vpn("connected")
        sv.quit(); sv.launch()
        c = sv.cmd({"do": "open", "url": NAME + "relaunch"})["id"]
        t.ok("opening with it on: the first page waits for the tunnel, then comes through", via(c, within=15) == "10.66.0.2" and tab(c).get("failure") == "", (tab(c), vpn()))

        s = vpn(remove=True)
        t.ok("Remove: off, and the tool goes with the configuration", not s["on"] and not s["offered"] and s["profile"] == "", s)
        sv.quit()
    finally:
        try: p.stdin.close()
        except Exception: pass
        p.terminate()


def main():
    t = sv.T()
    try:
        run(t)
    finally:
        sv.quit()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
