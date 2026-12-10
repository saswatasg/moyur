#!/usr/bin/env python3
"""`fetch`, an agent's page read without a tab (AgentFetch), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_fetch.py`. The build
is started hidden in a world of its own with "Let coding agents use Moyur"
on; the agent is the bridge inside the app, spoken to over stdio.

A local server tells a fetch from a tab by Sec-Fetch-Mode (a tab's pages
are navigations). Checked: a static page's words come back without a tab
and without its scripts, styles, images or frames being asked for; pages
that need JavaScript (an app's empty root, a <noscript> asking for it, an
empty main) are opened in a tab and read there, "rendered (page needs
JavaScript)" in the header, and the site is remembered, so the next page
there goes straight to a tab; robots.txt is asked and obeyed, redirects
included; the agent profile's cookies go with it and the person's never
do; JSON comes back fenced; a 404 says so; a static page takes under
1.5 s; the activity log has it.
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

sv.use("agent-fetch")
BRIDGE = Path(sv.APP) / "Contents/MacOS/moyur-agent"
ASKED = []
WORDS = " ".join(["The quick brown fox reads a long article about rivers and the towns along them."] * 10)
BUNDLE = ("var r=document.getElementById('root')||document.getElementById('app')||document.querySelector('main');"
          "r.innerHTML='<h1>Rendered by script</h1><p>'+'Words from the script. '.repeat(30)+'</p>';")


def page(title, body):
    return f"<!doctype html><html><head><title>{title}</title></head><body>{body}</body></html>"


ROUTES = {
    "/robots.txt": ("text/plain", "User-agent: *\nDisallow: /private\n"),
    "/static": ("text/html", page("Rivers", "<link rel=stylesheet href=/style.css><h1>Rivers</h1>"
                                  f"<p>{WORDS}</p><img src=/img.png alt=a><iframe src=/frame></iframe><script src=/app.js></script>")),
    "/static2": ("text/html", page("Towns", f"<h1>Towns</h1><p>{WORDS}</p><script src=/app.js></script>")),
    "/private": ("text/html", page("Private", f"<h1>Private</h1><p>{WORDS}</p>")),
    "/echo": None,
    "/spa": ("text/html", page("App", "<div id=root></div><script src=/bundle.js></script>")),
    "/spa2": ("text/html", page("App two", "<div id=root></div><script src=/bundle.js></script>")),
    "/noscript": ("text/html", page("NS", "<nav>Home · About · Contact · Blog · Shop · Help</nav>"
                                    "<noscript>Please enable JavaScript to use this site.</noscript>"
                                    f"<p>{WORDS[:400]}</p><div id=app></div><script src=/bundle.js></script>")),
    "/emptymain": ("text/html", page("EM", f"<header>Site name · {WORDS[:300]}</header><main></main>"
                                     "<footer>Footer words, address, phone, links to everything.</footer><script src=/bundle.js></script>")),
    "/bundle.js": ("application/javascript", BUNDLE),
    "/app.js": ("application/javascript", "1"),
    "/style.css": ("text/css", "h1{color:red}"),
    "/data.json": ("application/json", '{"river": "Hooghly", "towns": 12}'),
}


class Server(BaseHTTPRequestHandler):
    def do_GET(self):
        path, _, query = self.path.partition("?")
        how = "tab" if self.headers.get("Sec-Fetch-Mode") == "navigate" else "fetch"
        ASKED.append((path, how, self.headers.get("Cookie") or "", self.headers.get("Host") or ""))
        extra = []
        status = 200
        if path in ("/go", "/go-private"):
            self.send_response(302)
            self.send_header("Location", "/static" if path == "/go" else "/private")
            self.send_header("Content-Length", "0")
            self.end_headers()
            return
        if path == "/setcookie":
            extra.append(("Set-Cookie", f"{query}; Path=/"))
            kind, body = "text/html", page("Set", f"<p>set {query}</p>")
        elif path == "/echo":
            kind, body = "text/html", page("Echo", f"<h1>Echo</h1><p>cookies: [{self.headers.get('Cookie') or 'none'}]</p>")
        elif path in ROUTES:
            kind, body = ROUTES[path]
        else:
            status, kind, body = 404, "text/html", page("Not found", "<h1>Not found</h1><p>No such page here.</p>")
        data = body.encode()
        self.send_response(status)
        self.send_header("Content-Type", kind + ("; charset=utf-8" if kind.startswith("text/") else ""))
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        for name, value in extra:
            self.send_header(name, value)
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Server)
threading.Thread(target=srv.serve_forever, daemon=True).start()
ONE = f"http://127.0.0.1:{srv.server_port}"
OTHER = f"http://localhost:{srv.server_port}"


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


def asked(path, how=None, since=0):
    return [a for a in ASKED[since:] if a[0] == path and (how is None or a[1] == how)]


def forget_sites():
    subprocess.run(["defaults", "delete", sv.SUITE, "agentNeedsJS"], stderr=subprocess.DEVNULL)


def main():
    t = sv.T()
    a = None
    try:
        sv.setup(agents=True)
        forget_sites()
        sv.launch()
        a = Client("alpha")
        let_in(a)

        names = [x["name"] for x in a.rpc("tools/list").get("tools", [])]
        t.ok("fetch is one of the tools", "fetch" in names, names)

        # ---- a static page: its words, no tab, nothing else asked for
        tabs_before = len(sv.cmd({"do": "tabs"}).get("tabs", []))
        out, err = a.tool("fetch", url=f"{ONE}/static")
        head = out.split("\n")[0]
        t.ok("a static page is read without a tab", not err and head.startswith("fetch · Rivers") and "rivers and the towns" in out, out[:300])
        t.ok("…no tab was opened for it", len(sv.cmd({"do": "tabs"}).get("tabs", [])) == tabs_before)
        t.ok("…and only the page was asked for: no script, style, image or frame",
             asked("/static", "fetch") and not any(asked(p) for p in ("/app.js", "/style.css", "/img.png", "/frame")),
             [x[:2] for x in ASKED])
        t.ok("…after robots.txt", asked("/robots.txt"), [x[:2] for x in ASKED])
        started = time.time()
        out, err = a.tool("fetch", url=f"{ONE}/static2")
        took = time.time() - started
        t.ok("a static page takes under 1.5 s", not err and "Towns" in out and took < 1.5, f"{took:.2f}s")

        # ---- robots.txt, redirects
        out, err = a.tool("fetch", url=f"{ONE}/private")
        t.ok("a page robots.txt disallows is refused", err and "robots" in out and "open" in out, out)
        t.ok("…and never asked for", not asked("/private"), [x[:2] for x in ASKED])
        out, err = a.tool("fetch", url=f"{ONE}/go")
        t.ok("a redirect is followed", not err and "Rivers" in out and "/static" in out.split("\n")[0], out[:200])
        out, err = a.tool("fetch", url=f"{ONE}/go-private")
        t.ok("…but not to a page robots.txt disallows", err and "robots" in out and not asked("/private"), out)

        # ---- cookies: the agent profile's, never the person's
        a.tool("open", url=f"{ONE}/setcookie?agentsid=a1", look="none")
        sv.cmd({"do": "open", "url": f"{ONE}/setcookie?yoursid=y1"})
        waited(lambda: asked("/setcookie", "tab") and len(asked("/setcookie")) >= 2, 8)
        time.sleep(1)
        out, err = a.tool("fetch", url=f"{ONE}/echo")
        t.ok("the agent profile's cookies go with it", "agentsid=a1" in out, out[-200:])
        t.ok("…and the person's never do", "yoursid" not in out, out[-200:])

        # ---- JSON, 404
        out, err = a.tool("fetch", url=f"{ONE}/data.json")
        t.ok("JSON comes back fenced", not err and "```json" in out and "Hooghly" in out, out[:300])
        out, err = a.tool("fetch", url=f"{ONE}/nowhere")
        t.ok("a 404 says so in the header", "HTTP 404" in out.split("\n")[0] and "Not found" in out, out[:200])

        # ---- pages that need JavaScript: opened in a tab, and remembered
        mark = len(ASKED)
        out, err = a.tool("fetch", url=f"{OTHER}/spa")
        head = out.split("\n")[0]
        t.ok("an app's empty root is opened in a tab and read there", not err and "rendered (page needs JavaScript)" in head
             and "Rendered by script" in out and head.startswith("p"), out[:300])
        t.ok("…fetched first, then rendered", asked("/spa", "fetch", mark) and asked("/spa", "tab", mark), [x[:2] for x in ASKED[mark:]])
        mark = len(ASKED)
        out, err = a.tool("fetch", url=f"{OTHER}/spa2")
        t.ok("the site is remembered: its next page goes straight to a tab",
             "rendered (page needs JavaScript)" in out.split("\n")[0] and not asked("/spa2", "fetch", mark) and asked("/spa2", "tab", mark),
             [x[:2] for x in ASKED[mark:]])
        out2, _ = a.tool("fetch", url=f"{OTHER}/spa2", offset=0)
        t.ok("…and asked again, read in the same tab", out2.split(" ")[0] == out.split(" ")[0] and len(asked("/spa2", "tab", mark)) == 1,
             (out2[:60], out[:60]))

        forget_sites()
        time.sleep(0.5)
        out, err = a.tool("fetch", url=f"{OTHER}/noscript")
        t.ok("a <noscript> asking for JavaScript is rendered", "rendered (page needs JavaScript)" in out.split("\n")[0], out[:200])
        forget_sites()
        time.sleep(0.5)
        out, err = a.tool("fetch", url=f"{OTHER}/emptymain")
        t.ok("an empty main is rendered", "rendered (page needs JavaScript)" in out.split("\n")[0], out[:200])

        st = agents()
        log = agents("activity").get("sessions", [])
        tools = [e["tool"] for x in log if x["header"]["client"] == "alpha" for e in x["entries"]]
        t.ok("fetches are in the activity log", "fetch" in tools, tools)
        t.ok("help says how", "robots.txt" in a.tool("help", topic="read")[0])
    finally:
        if a:
            a.close()
        forget_sites()
        sv.finish()
        srv.shutdown()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
