#!/usr/bin/env python3
"""The agents' card: what each is doing, and its one button, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_pause.py`. The build is
started hidden in a world of its own with "Let coding agents use Moyur" on;
each agent is the bridge inside the app, spoken to over stdio; the window's
question and the card's button are pressed through the bench's `agents`
verb, which only a test run has.

Checked: the card says what each agent is doing ("opening 127.0.0.1"). Its
button reads Pause all with two agents; pressed, nothing an agent asks runs:
it waits, and goes on once resumed, or after a while hears it is paused;
none is let go for being idle meanwhile. The button then reads Disconnect
all, and pressed again disconnects every agent. Pause, resume and the
person's yes are in the activity log.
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

sv.use("agent-pause")
BRIDGE = Path(sv.APP) / "Contents/MacOS/moyur-agent"


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        data = b"<!doctype html><title>Page</title><h1>Page</h1><button>Go</button>"
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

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


def in_thread(fn):
    box = {}
    thread = threading.Thread(target=lambda: box.update(out=fn(), at=time.time()))
    thread.start()
    return thread, box


def let_in(client):
    thread, box = in_thread(lambda: client.tool("tabs"))
    waited(lambda: any(s["state"] == "asking" for s in agents().get("sessions", [])))
    agents("allow")
    thread.join(60)
    return box.get("out", ("", True))


def mine(name):
    return next((s for s in agents().get("sessions", []) if s["client"] == name), {})


def main():
    t = sv.T()
    clients = []
    try:
        sv.setup(agents=True)
        sv.launch()
        a = Client("alpha"); clients.append(a)
        let_in(a)
        b = Client("beta"); clients.append(b)
        let_in(b)

        out, err = a.tool("open", url=f"{BASE}/one", look="none")
        t.ok("the card says what it is doing", mine("alpha").get("doing") == "opening 127.0.0.1", mine("alpha"))
        st = agents()
        t.ok("with two agents the button reads Pause all", st.get("buttonSays") == "Pause all" and not st.get("paused"), st.get("buttonSays"))

        # ---- paused: nothing runs, and goes on once resumed
        agents("button")
        st = agents()
        t.ok("pressed, every agent is paused", st.get("paused") is True, st.get("paused"))
        t.ok("…and the button reads Disconnect all", st.get("buttonSays") == "Disconnect all", st.get("buttonSays"))
        thread, box = in_thread(lambda: a.tool("open", url=f"{BASE}/two", look="none"))
        time.sleep(1.5)
        t.ok("what an agent asks waits", "out" not in box and mine("alpha").get("held") == 1, (box, mine("alpha")))
        resumed = time.time()
        agents("resume-all")
        thread.join(30)
        out, err = box.get("out", ("", True))
        t.ok("…and goes on once resumed", not err and box.get("at", 0) >= resumed, out[:200])
        st = agents()
        t.ok("resumed, the button reads Pause all again", st.get("buttonSays") == "Pause all" and not st.get("paused"), st.get("buttonSays"))

        # ---- held a while: told it is paused, and not let go
        agents("button")
        thread, box = in_thread(lambda: b.tool("tabs"))
        thread.join(20)
        out, err = box.get("out", ("", False))
        t.ok("held a while, an agent hears it is paused", err and "paused" in out and "resume" in out.lower(), out)
        agents("idle", after=1, letGo=2)  # let go after 2 s quiet, as far as the clock knows
        time.sleep(4)
        st = agents()
        t.ok("…and none is let go for being idle", len([s for s in st.get("sessions", []) if s["state"] == "allowed"]) == 2,
             st.get("sessions"))

        # ---- pressed again: every agent disconnected
        agents("idle", after=60, letGo=600)
        agents("button")
        st = agents()
        t.ok("pressed again, every agent is disconnected", not [s for s in st.get("sessions", []) if s["state"] == "allowed"]
             and not st.get("paused"), st.get("sessions"))
        out, err = a.tool("tabs")
        t.ok("…and its next call is refused", err, out)

        log = agents("activity").get("sessions", [])
        alpha = next((x for x in log if x["header"]["client"] == "alpha"), {}).get("entries", [])
        tools = [e["tool"] for e in alpha]
        t.ok("pause and resume are in the log", "pause" in tools and "resume" in tools, tools)
    finally:
        for client in clients:
            client.close()
        sv.finish()
        srv.shutdown()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
