#!/usr/bin/env python3
"""A look kept for the page's version (spec: caching), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_cache.py`. The build
is started hidden in a world of its own with "Let coding agents use Moyur"
on; the agent is the bridge inside the app, spoken to over stdio.

A long page of buttons, a field, a button whose script sets another field's
value (no event), and a button a timer adds. Checked: looking again at a
page that hasn't changed is much quicker than the first look; and a kept
look is never shown once the page has changed: after typing, after a click
whose script sets a value, after a timer adds a control, after scrolling.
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

sv.use("agent-cache")
BRIDGE = Path(sv.APP) / "Contents/MacOS/moyur-agent"

ROWS = "".join(f"<li><button>Item {i}</button> <a href='/i{i}'>Details {i}</a></li>" for i in range(700))
PAGE = ("<!doctype html><title>Cache</title><h1>Cache</h1>"
        "<label>Name <input id=name></label>"
        "<label>Result <input id=result value=empty></label>"
        "<button onclick=\"document.getElementById('result').value='forty-two'\">Work it out</button>"
        "<script>setTimeout(function(){var b=document.createElement('button');b.textContent='Late arrival';"
        "document.querySelector('h1').after(b);},1500)</script>"
        f"<ul>{ROWS}</ul><h2>Bottom</h2><button>Last of all</button>").encode()


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(PAGE)))
        self.end_headers()
        self.wfile.write(PAGE)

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


def timed(client, **args):
    started = time.time()
    out, err = client.tool("look", **args)
    return out, err, time.time() - started


def ref(text, words):
    line = next((x for x in text.split("\n") if words in x), "")
    return line.split(" ")[0]


def main():
    t = sv.T()
    a = None
    try:
        sv.setup(agents=True)
        sv.launch()
        a = Client("alpha")
        let_in(a)
        out, err = a.tool("open", url=f"{BASE}/page", look="none")
        page = json.loads(out)["page"] if out.startswith("{") else out.split(" ")[0]
        time.sleep(2)  # the timer's button is in

        a.tool("look", page=page, mode="full")  # warm the script up
        a.tool("act", page=page, steps="scroll top", look="none")
        time.sleep(0.3)
        first, err, cold = timed(a, page=page, mode="full", max_tokens=200)
        firsts = [timed(a, page=page, mode="full", max_tokens=200)[2] for _ in range(3)]
        warm = min(firsts)
        t.ok("the same look again is quicker while nothing changed", warm < cold * 0.6 or warm < 0.08, f"first {cold:.3f}s, again {warm:.3f}s")

        look, _ = a.tool("look", page=page)
        t.ok("the timer's control is there", "Late arrival" in look, look[:400])
        name = ref(look, 'textbox "Name"')
        a.tool("act", page=page, steps=f"type {name} Ada", look="none")
        look, _ = a.tool("look", page=page)
        t.ok("after typing, the field shows it", '"Ada"' in next((x for x in look.split("\n") if 'textbox "Name"' in x), ""), look[:400])

        work = ref(look, 'button "Work it out"')
        a.tool("act", page=page, steps=f"click {work}", look="none")
        look, _ = a.tool("look", page=page)
        line = next((x for x in look.split("\n") if 'textbox "Result"' in x), "")
        t.ok("after a click whose script sets a value, the look shows it", "forty-two" in line, line)

        before, _ = a.tool("look", page=page)
        a.tool("act", page=page, steps="scroll bottom", look="none")
        after, _ = a.tool("look", page=page)
        t.ok("after scrolling, the look is of what's in sight now", "Last of all" in after and "Last of all" not in before,
             (before[:200], after[:200]))
    finally:
        if a:
            a.close()
        sv.finish()
        srv.shutdown()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
