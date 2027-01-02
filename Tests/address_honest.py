#!/usr/bin/env python3
"""The address line names the page on screen, never one a page only says it
is going to. In a hidden probe; build first (`./build.sh`).

A page that opens a window at another address, stops it and writes a page of
its own there; the same with an address that never answers; a page that
sends its own tab to an address that hangs: none of them gets the other
site's name over its words. An address you asked for is shown while it is on
its way, as before, and gives way to the page if you stop it.
"""
import http.server
import sys
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("address-honest")
t = sv.T()
PAGES = {
    "/stops": "b.onclick = () => { const w = open('https://accounts.example.com/signin'); w.stop();"
              " w.document.body.innerHTML = '<h1>Sign in</h1><input type=password>'; }",
    "/waits": "b.onclick = () => { const w = open('http://' + location.host + '/hang?accounts.example.com');"
              " w.document.body.innerHTML = '<h1>Sign in</h1><input type=password>'; }",
    "/goes": "b.onclick = () => { location = 'http://localhost:' + location.port + '/hang'; }",
    "/itself": "setTimeout(() => { location = 'http://localhost:' + location.port + '/hang'; }, 300)",
}


class Site(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/hang":
            time.sleep(25)
            return
        body = f"<!doctype html><title>{path}</title><button id=b style='font:30px sans-serif'>Go</button><script>{PAGES.get(path, '')}</script>".encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/octet-stream" if path == "/keep" else "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Site)
server.daemon_threads = True
threading.Thread(target=server.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{server.server_port}"


def front():
    now = sv.sp("state")["activeID"]
    return next(x for x in sv.cmd({"do": "tabs"})["tabs"] if x["id"] == now)


def start(path):
    made = sv.sp("open", url=BASE + path)["resultID"]
    sv.sp("select", id=made)
    time.sleep(1)
    return made


try:
    sv.setup()
    sv.launch()
    for path in ("/stops", "/waits"):
        tab = start(path)
        t.ok(f"{path}: the page's own address first", front()["line"] == BASE + path, front()["line"])
        sv.cmd({"do": "tap", "id": tab, "selector": "#b"})
        time.sleep(2)
        now = front()
        t.ok(f"{path}: its window is in front", now["id"] != tab, now["id"])
        t.ok(f"{path}: and isn't called by the address it never showed", "accounts.example.com" not in now["line"], now["line"])
        sv.sp("closeTab", id=now["id"])
    for path in ("/goes", "/itself"):
        tab = start(path)
        if path == "/goes":
            sv.cmd({"do": "tap", "id": tab, "selector": "#b"})
        time.sleep(1.5)
        t.ok(f"{path}: still the page on screen while the next one hangs", front()["line"] == BASE + path, front()["line"])
    # Yours: shown on its way.
    tab = start("/plain")
    sv.cmd({"do": "go", "id": tab, "url": BASE.replace("127.0.0.1", "localhost") + "/hang"})
    time.sleep(1)
    t.ok("an address you asked for shows while it is on its way", front()["line"].endswith("/hang"), front()["line"])
    t.ok("and the page under it can't borrow it", front()["line"].startswith("http://localhost"), front()["line"])
    # Turned away, or a file to keep: the page under it is named again.
    sv.cmd({"do": "go", "id": tab, "url": BASE + "/plain"})
    time.sleep(1.5)
    for url in ("moyur://nothing", BASE + "/keep"):
        sv.cmd({"do": "go", "id": tab, "url": url})
        time.sleep(1.5)
        t.ok(f"{url.split('/')[-1]}: the page still there is the one named", front()["line"] == BASE + "/plain", front()["line"])
    # Another part of the page already here: nothing loads, and the line
    # goes on following the page as it moves itself.
    sv.cmd({"do": "go", "id": tab, "url": BASE + "/plain#inbox"})
    time.sleep(0.8)
    t.ok("#part of the same page: named", front()["line"] == BASE + "/plain#inbox", front()["line"])
    sv.ev(tab, "location.hash = '#label/work'; 1")
    time.sleep(0.8)
    t.ok("and where the page goes on to by itself is named too", front()["line"] == BASE + "/plain#label/work", front()["line"])
    # A site that refuses, tried again: it is the one named throughout.
    sv.cmd({"do": "go", "id": tab, "url": "http://localhost:9/shut"})
    time.sleep(1.5)
    t.ok("a site that can't be reached is the one named", front()["line"] == "http://localhost:9/shut", front()["line"])
    sv.cmd({"do": "press", "code": 15, "chars": "r", "mods": ["cmd"], "letgo": True})
    said = set()
    for _ in range(12):
        said.add(front()["line"]); time.sleep(0.05)
    t.ok("and stays so while it is tried again", said == {"http://localhost:9/shut"}, said)
finally:
    sv.finish()
    server.shutdown()
    t.done()
