#!/usr/bin/env python3
"""What an agent's tab loads (AgentLoading), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_loading.py`. The build
is started hidden in a world of its own with "Let coding agents use Moyur"
on; the agent is the bridge inside the app, spoken to over stdio; the
window's question is answered through the bench's `agents` verb.

A page with an image, a web font, a video and a frame from another site
(localhost against 127.0.0.1). Checked by what the server is asked for: an
agent's tab fetches none of them, and still reads the page; your own tab
fetches them all; a screenshot brings the image back; open images: true
loads it from the start; with Settings › Agents › Load only what agents
need off, everything loads.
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

sv.use("agent-loading")
BRIDGE = Path(sv.APP) / "Contents/MacOS/moyur-agent"
ASKED = []
PNG = bytes.fromhex("89504e470d0a1a0a0000000d4948445200000001000000010806000000"
                    "1f15c4890000000d49444154789c6360000002000154a24f5d0000000049454e44ae426082")


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path
        ASKED.append(path)
        if path.startswith("/page"):
            tag = path.split("?")[-1]
            other = f"http://localhost:{srv.server_port}/frame?{tag}"
            body = ("<!doctype html><title>Light</title>"
                    f"<style>@font-face{{font-family:X;src:url(/font.woff?{tag})}} h1{{font-family:X}}</style>"
                    f"<h1>Light page</h1><p>Words to read.</p><button>Go</button>"
                    f"<img src='/img.png?{tag}' width=40 height=40 alt='a picture'>"
                    f"<video src='/v.mp4?{tag}' preload=auto autoplay muted></video>"
                    f"<iframe src='{other}' width=100 height=50></iframe>").encode()
            kind = "text/html; charset=utf-8"
        elif path.startswith("/img.png"):
            body, kind = PNG, "image/png"
        elif path.startswith("/frame"):
            body, kind = b"<!doctype html><p>frame</p>", "text/html"
        else:
            body, kind = b"x" * 64, "application/octet-stream"
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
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
        time.sleep(0.2)
    return None


def let_in(client):
    box = {}
    thread = threading.Thread(target=lambda: box.update(out=client.tool("tabs")))
    thread.start()
    waited(lambda: any(s["state"] == "asking" for s in agents().get("sessions", [])))
    agents("allow")
    thread.join(60)


def fetched(tag):
    return {p.split("?")[0] for p in ASKED if p.endswith("?" + tag)}


def main():
    t = sv.T()
    a = None
    try:
        sv.setup(agents=True)
        subprocess.run(["defaults", "delete", sv.SUITE, "agentLight"], stderr=subprocess.DEVNULL)
        sv.launch()
        a = Client("alpha")
        let_in(a)

        out, err = a.tool("open", url=f"{BASE}/page?agent")
        time.sleep(1.5)
        got = fetched("agent")
        t.ok("an agent's tab reads the page", not err and "Light page" in out, out[:200])
        t.ok("…without its image, font or video", not {"/img.png", "/font.woff", "/v.mp4"} & got, got)
        t.ok("…or another site's frame", "/frame" not in got, got)

        sv.cmd({"do": "open", "url": f"{BASE}/page?yours"})
        waited(lambda: {"/img.png", "/frame"} <= fetched("yours"), 10)
        got = fetched("yours")
        t.ok("your own tab loads them all", {"/img.png", "/font.woff", "/frame"} <= got, got)

        page = out.split(" ")[0]
        shot = a.rpc("tools/call", {"name": "screenshot", "arguments": {"page": page}})
        kinds = [c.get("type") for c in shot.get("content", [])]
        t.ok("a screenshot is taken", "image" in kinds, kinds)
        t.ok("…with its image fetched for it", "/img.png" in fetched("agent"), fetched("agent"))

        a.tool("open", url=f"{BASE}/page?asked", images=True, look="none")
        waited(lambda: "/img.png" in fetched("asked"), 8)
        got = fetched("asked")
        t.ok("open images: true loads them", "/img.png" in got and "/font.woff" not in got, got)

        subprocess.run(["defaults", "write", sv.SUITE, "agentLight", "-bool", "false"])
        a.tool("open", url=f"{BASE}/page?off", look="none")
        waited(lambda: {"/img.png", "/frame"} <= fetched("off"), 8)
        got = fetched("off")
        t.ok("Load only what agents need off: everything loads", {"/img.png", "/font.woff", "/frame"} <= got, got)
        subprocess.run(["defaults", "delete", sv.SUITE, "agentLight"])

        found = sv.cmd({"do": "settings", "find": "load only what agents need"}).get("found", [])
        t.ok("the switch is in Settings › Agents", any(f["id"] == "agents.light" and f["page"] == "agents" for f in found), found)
    finally:
        if a:
            a.close()
        sv.finish()
        srv.shutdown()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
