#!/usr/bin/env python3
"""Cookie banners in an agent's tab (spec: agent-tab loading), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_banner.py`. The build
is started hidden in a world of its own with "Let coding agents use Moyur"
on and Settings › Privacy's cookie-banner switch off; the agent is the
bridge inside the app, spoken to over stdio.

A page with a OneTrust banner. Checked: an agent's tab answers it "only
necessary" (Reject All, never Accept) though the switch is off, and on a
site left to the person; the agent's next look says "cookie banner:
rejected (…)" in its header, once for the document; the person's own tab,
with the switch off, leaves the banner alone.
"""
import json
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("agent-banner")
BRIDGE = Path(sv.APP) / "Contents/MacOS/moyur-agent"


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        body = (b"<!doctype html><title>banner</title><h1>Article</h1><p>page</p><button>Read more</button>"
                b"<div id='onetrust-banner-sdk' style='position:fixed;left:0;right:0;bottom:0;height:120px;background:#eee'>"
                b"<p>We use cookies.</p><button id='onetrust-accept-btn-handler' onclick=\"document.title='accepted'\">Accept All</button>"
                b"<button id='onetrust-reject-all-handler' onclick=\"document.title='rejected';this.parentNode.style.display='none'\">"
                b"Reject All</button></div>")
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Page)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"


class Client:
    def __init__(self, name):
        self.p = subprocess.Popen([str(BRIDGE), "mcp", "--world", sv.W], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True, start_new_session=True)
        self.n = 0
        self.rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": name}})

    def rpc(self, method, params=None):
        self.n += 1
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": self.n, "method": method, "params": params or {}}) + "\n")
        self.p.stdin.flush()
        out = json.loads(self.p.stdout.readline())
        return out.get("result", out)

    def tool(self, name, **args):
        out = self.rpc("tools/call", {"name": name, "arguments": args})
        content = out.get("content") or [{}]
        return content[0].get("text", ""), bool(out.get("isError"))

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(5)
        except Exception:
            self.p.kill()


def agents(action="state", **f):
    return sv.cmd({"do": "agents", "action": action, **f})


def waited(predicate, within=15):
    until = time.time() + within
    while time.time() < until:
        got = predicate()
        if got:
            return got
        time.sleep(0.3)
    return None


def let_in(client):
    box = {}
    thread = threading.Thread(target=lambda: box.update(out=client.tool("tabs")))
    thread.start()
    waited(lambda: any(s["state"] == "asking" for s in agents().get("sessions", [])))
    agents("allow")
    thread.join(60)


def page_of(out):
    return json.loads(out)["page"] if out.startswith("{") else out.split(" ")[0]


def answered(client, page):
    """The header of the first look that has the banner answered."""
    def header():
        out, err = client.tool("look", page=page)
        first = out.split("\n")[0]
        return first if "· rejected ·" in first or "· accepted ·" in first else None
    return waited(header, 15) or ""


def main():
    t = sv.T()
    a = None
    try:
        sv.setup(agents=True)
        subprocess.run(["defaults", "write", sv.SUITE, "privacy.cookieBanners", "-bool", "false"])
        sv.launch()
        a = Client("alpha")
        let_in(a)

        out, err = a.tool("open", url=f"{BASE}/one", look="none")
        page = page_of(out)
        first = answered(a, page)
        t.ok("an agent's tab answers the banner Reject All, with the switch off", "· rejected ·" in first, first)
        t.ok("…and its look says so in the header", "cookie banner: rejected (" in first.lower(), first)
        again, _ = a.tool("look", page=page)
        t.ok("…once for the document", "cookie banner" not in again.split("\n")[0], again.split("\n")[0])

        sv.cmd({"do": "open", "url": f"{BASE}/yours"})
        time.sleep(4)
        mine = [x for x in sv.cmd({"do": "tabs"}).get("tabs", []) if "/yours" in (x.get("url") or "")]
        title = mine[0].get("title") if mine else None
        t.ok("your own tab, with the switch off, leaves the banner alone", title == "banner", mine)

        subprocess.run(["defaults", "write", sv.SUITE, "consent.skip", "-array", "127.0.0.1"])
        out, err = a.tool("open", url=f"{BASE}/two", look="none")
        page = page_of(out)
        first = answered(a, page)
        t.ok("on a site left to you, an agent's tab still answers it", "· rejected ·" in first and "cookie banner: rejected" in first.lower(),
             first)
        subprocess.run(["defaults", "delete", sv.SUITE, "consent.skip"], stderr=subprocess.DEVNULL)
    finally:
        if a:
            a.close()
        subprocess.run(["defaults", "delete", sv.SUITE, "privacy.cookieBanners"], stderr=subprocess.DEVNULL)
        sv.finish()
        srv.shutdown()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
