#!/usr/bin/env python3
"""Calls at once (spec: parallelism), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_parallel.py`. The build
is started hidden in a world of its own with "Let coding agents use Moyur"
on; the agent is the bridge inside the app, spoken to over stdio, with
several JSON-RPC calls sent before any is answered.

A local server whose /slow pages take a while, and which keeps when each
request started and ended. Checked: two slow calls on different tabs run
side by side; two on one tab run one after the other, in the order sent;
`open urls: […]` opens five pages in one call, each with its brief look,
never more than three loading at once; more than five is refused.
"""
import json
import subprocess
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("agent-parallel")
BRIDGE = Path(sv.APP) / "Contents/MacOS/moyur-agent"
SEEN = []  # (path+query, start, end)
NOW = {"in": 0, "most": 0}
LOCK = threading.Lock()


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/favicon.ico":
            self.send_response(404)
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        start = time.time()
        slow = url.path == "/slow"
        if slow:
            with LOCK:
                NOW["in"] += 1
                NOW["most"] = max(NOW["most"], NOW["in"])
        try:
            if slow:
                time.sleep(int(parse_qs(url.query).get("ms", ["1000"])[0]) / 1000)
            tag = parse_qs(url.query).get("tag", [url.path.strip("/")])[0]
            body = f"<!doctype html><title>{tag}</title><h1>{tag}</h1><p>Words.</p><button>Go</button>".encode()
            self.send_response(200)
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)
        finally:
            if slow:
                with LOCK:
                    NOW["in"] -= 1
            SEEN.append((self.path, start, time.time()))

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Page)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"


class Client:
    """Calls sent without waiting; answers taken by id, in whatever order."""

    def __init__(self, name):
        self.p = subprocess.Popen([str(BRIDGE), "mcp", "--world", sv.W], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True, start_new_session=True)
        self.n = 0
        self.got = {}
        self.lock = threading.Condition()
        threading.Thread(target=self._read, daemon=True).start()
        self.wait(self.send("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": name}}))

    def _read(self):
        for line in self.p.stdout:
            try:
                out = json.loads(line)
            except ValueError:
                continue
            with self.lock:
                self.got[out.get("id")] = (out, time.time())
                self.lock.notify_all()

    def send(self, method, params=None):
        with self.lock:
            self.n += 1
            n = self.n
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": n, "method": method, "params": params or {}}) + "\n")
        self.p.stdin.flush()
        return n

    def call(self, name, **args):
        return self.send("tools/call", {"name": name, "arguments": args})

    def wait(self, n, within=60):
        until = time.time() + within
        with self.lock:
            while n not in self.got and time.time() < until:
                self.lock.wait(0.2)
            out, at = self.got.get(n, ({}, None))
        result = out.get("result", out)
        content = result.get("content") or [{}]
        return content[0].get("text", ""), bool(result.get("isError")), at

    def tool(self, name, **args):
        return self.wait(self.call(name, **args))[:2]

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
    n = client.call("tabs")
    waited(lambda: any(s["state"] == "asking" for s in agents().get("sessions", [])))
    agents("allow")
    client.wait(n)


def page_of(text):
    return json.loads(text)["page"] if text.startswith("{") else text.split(" ")[0]


def seen(tag):
    return next((s for s in SEEN if f"tag={tag}" in s[0]), None)


def main():
    t = sv.T()
    a = None
    try:
        sv.setup(agents=True)
        sv.launch()
        a = Client("alpha")
        let_in(a)
        one = page_of(a.tool("open", url=f"{BASE}/one", look="none")[0])
        two = page_of(a.tool("open", url=f"{BASE}/two", look="none")[0])

        # ---- different tabs: side by side
        started = time.time()
        n1 = a.call("go", page=one, url=f"{BASE}/slow?ms=1500&tag=left", look="none")
        n2 = a.call("go", page=two, url=f"{BASE}/slow?ms=1500&tag=right", look="none")
        out1, err1, _ = a.wait(n1)
        out2, err2, _ = a.wait(n2)
        took = time.time() - started
        t.ok("two slow calls on different tabs both answer", not err1 and not err2, (out1[:120], out2[:120]))
        left, right = seen("left"), seen("right")
        t.ok("…side by side: the second began before the first ended", left and right and right[1] < left[2] and left[1] < right[2],
             (left, right))
        t.ok("…in about the time of one", took < 2.8, f"{took:.2f}s")

        # ---- one tab: one after the other, in order
        n1 = a.call("go", page=one, url=f"{BASE}/slow?ms=1000&tag=first", look="none")
        n2 = a.call("go", page=one, url=f"{BASE}/fast?tag=second", look="none")
        a.wait(n1)
        out, err, _ = a.wait(n2)
        first, second = seen("first"), seen("second")
        t.ok("two calls on one tab run in the order sent", first and second and second[1] >= first[2] - 0.05, (first, second))
        look, _ = a.tool("look", page=one, mode="brief")
        t.ok("…and the tab is where the second left it", "second" in look.split("\n")[0], look[:120])

        # ---- open urls: five at once, three loading at most
        NOW["most"] = 0
        urls = [f"{BASE}/slow?ms=1200&tag=many{i}" for i in range(5)]
        started = time.time()
        out, err = a.tool("open", urls=urls)
        took = time.time() - started
        heads = [line for line in out.split("\n") if line.startswith("p") and " · many" in line]
        t.ok("open urls opens five pages in one call", not err and len(heads) == 5, out[:600])
        t.ok("…each with its brief look", out.count("--- page content") == 5, out.count("--- page content"))
        t.ok("…never more than three loading at once", NOW["most"] == 3, NOW["most"])
        t.ok("…sooner than one after another", took < 5.5, f"{took:.2f}s")
        out, err = a.tool("open", urls=[f"{BASE}/x{i}" for i in range(6)])
        t.ok("more than five is refused", err and "too_many_urls" in out, out)
        st = agents()
        mine = [s for s in st.get("sessions", []) if s["client"] == "alpha"]
        t.ok("nothing is left running", mine and mine[0].get("held") == 0, mine)
    finally:
        if a:
            a.close()
        sv.finish()
        srv.shutdown()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
