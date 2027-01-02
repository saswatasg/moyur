#!/usr/bin/env python3
"""A link or a window opened from the private window stays in it, whatever
way the page asks: a new tab, with or without an opener, a window from a
script, one of a size. In a hidden probe; build first (`./build.sh`)."""
import http.server
import sys
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("private-links")
t = sv.T()
BODY = """<!doctype html><title>%s</title><p style="font:30px sans-serif">
<a id=a href=/one target=_blank rel=opener>one</a> <a id=n href=/two target=_blank>two</a>
<button id=w onclick="window.open('/three')">three</button> <button id=p onclick="window.open('/four', 'x', 'width=500,height=400')">four</button>"""


class Site(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body = (BODY % self.path).encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Site)
threading.Thread(target=server.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{server.server_port}"


def windows():
    return sv.cmd({"do": "windows"})["windows"]


try:
    sv.setup()
    sv.launch()
    before = windows()[0]["tabs"]
    sv.cmd({"do": "private", "action": "open"})
    time.sleep(1.5)
    sv.cmd({"do": "private", "action": "go", "url": BASE + "/shop", "window": 2})
    time.sleep(1.5)
    shop = windows()[1]["ids"][0]
    for selector, path in (("#a", "/one"), ("#n", "/two"), ("#w", "/three"), ("#p", "/four")):
        sv.cmd({"do": "split", "action": "select", "id": shop, "window": 2})
        time.sleep(0.5)
        sv.cmd({"do": "tap", "id": shop, "selector": selector, "window": 2})
        time.sleep(1.5)
        now = windows()
        t.ok(f"{path}: a tab of the private window", BASE + path in now[1]["tabs"], now[1]["tabs"])
        t.ok(f"{path}: nothing in the ordinary one, and no window of its own", len(now) == 2 and now[0]["tabs"] == before, now)
    own = sv.cmd({"do": "private", "window": 2})["tabs"]
    t.ok("each keeps the private window's cookies", own and all(x["own"] and x["shy"] for x in own), own)
    sv.cmd({"do": "windows", "action": "close", "n": 2})
    time.sleep(1)
    t.ok("closed: none of them left", len(windows()) == 1 and windows()[0]["tabs"] == before, windows())
finally:
    sv.finish()
    server.shutdown()
    t.done()
