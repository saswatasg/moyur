"""The private window (PrivateWindow.swift) keeps nothing and tells nothing.

Build first (`./build.sh debug`), then `python3 Tests/private_window.py`.
Everything its start page promises is looked for in its own pages: cookies
blocked until allowed for a site and gone again after, calls off, a canvas
that reads back with noise, the page's size for a screen, Global Privacy
Control sent, a site without HTTPS asked about, DuckDuckGo for searches, no
extensions, history, session or Recently Closed, and the lock.
"""
import http.server
import json
import subprocess
import sys
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("private-window")
HEARD = []


class Site(http.server.BaseHTTPRequestHandler):
    def handle(self):
        # Plain HTTP only: a secure hello is hung up on, as a site without
        # HTTPS does, rather than waited on.
        import socket
        if self.connection.recv(1, socket.MSG_PEEK) == b"\x16": return
        super().handle()

    def do_GET(self):
        HEARD.append((self.headers.get("Host", ""), self.path, self.headers.get("Cookie") or "", self.headers.get("Sec-GPC") or ""))
        if self.path == "/keepsake":
            self.send_response(200)
            self.send_header("Content-Disposition", 'attachment; filename="keepsake.txt"')
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Length", "4")
            self.end_headers()
            self.wfile.write(b"kept")
            return
        body = f"<title>Shop {self.path}</title><h1>Shop</h1><p id=c>{self.headers.get('Cookie') or ''}</p>".encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Set-Cookie", "sent=1; Path=/")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a): pass


def priv(action="state", **f): return sv.cmd({"do": "private", "action": action, **f})


CANVAS = """(() => { const c = document.createElement('canvas'); c.width = 200; c.height = 50;
const x = c.getContext('2d'); x.fillText('hello 123', 5, 20); x.fillRect(3, 3, 50, 9); return c.toDataURL(); })()"""


def main():
    t = sv.T()
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Site)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    port = server.server_address[1]
    here, there = f"http://localhost:{port}", f"http://127.0.0.1:{port}"
    try:
        sv.setup()
        subprocess.run(["defaults", "write", sv.SUITE, "private.lock.after", "-float", "1.5"])
        sv.launch()
        sv.page("p1")
        first = priv()
        t.ok("⇧⌘N is the private window's", first["key"] == "⇧⌘N", first["key"])
        t.ok("an ordinary window isn't private", not first["private"], first)

        w = priv("open")
        n = w["n"]
        def do(action="state", **f): return priv(action, window=n, **f)
        tab = sv.cmd({"do": "windows"})["windows"][n - 1]["ids"][0]
        def js(text): return sv.cmd({"do": "eval", "window": n, "id": tab, "js": text}).get("value")
        def go(url, wait=0.0):
            out = do("go", url=url); time.sleep(wait); return out
        t.ok("a window of its own, private", w["windows"] == [False, True] and w["private"], w["windows"])
        t.ok("one empty tab in its own store", len(w["tabs"]) == 1 and w["tabs"][0]["shy"] and w["tabs"][0]["own"], w["tabs"])
        t.ok("no pins in it", not any(x["pin"] for x in w["tabs"]), w["tabs"])
        t.ok("searches go to DuckDuckGo", w["search"].startswith("https://duckduckgo.com/?q=peacock"), w["search"])
        t.ok("written down nowhere", not w["saved"], w)
        t.ok("no extension in its pages, nor told of it", w["extensions"] is False and w["told"] is False, w)

        # Cookies.
        go(here + "/one"); go(here + "/two")
        js("document.cookie = 'script=1'")
        s = do()
        t.ok("cookies blocked: none kept", s["cookies"] == [], s["cookies"])
        t.ok("…none read by the page", js("document.cookie") == "", js("document.cookie"))
        t.ok("…none sent back", all(not c for h, p, c, g in HEARD if p in ("/one", "/two")), HEARD)
        t.ok("Global Privacy Control sent", all(g == "1" for h, p, c, g in HEARD if p in ("/one", "/two")), HEARD)
        do("allow", on=True)
        go(here + "/three")
        s = do()
        t.ok("allowed for one site: its cookie is kept", "localhost sent" in s["cookies"], s)
        t.ok("…and sent back", any("sent=1" in c for h, p, c, g in HEARD if p == "/three"), HEARD[-3:])
        go(there + "/four"); js("document.cookie = 'script=1'"); time.sleep(0.5)
        go(there + "/five")
        s = do()
        t.ok("another site's still blocked", not any(c.startswith("127.0.0.1") for c in s["cookies"]), s["cookies"])
        t.ok("…and nothing sent there", all(not c for h, p, c, g in HEARD if p in ("/four", "/five")), HEARD[-3:])
        go(here + "/six")
        do("allow", on=False)
        s = do()
        t.ok("blocked again: gone at once", s["cookies"] == [] and s["allowed"] == [], s)

        # What a site can tell of the Mac.
        t.ok("calls are off", js("(() => { try { new RTCPeerConnection(); return 'on' } catch (e) { return e.name } })()") == "NotAllowedError",
             js("typeof RTCPeerConnection"))
        a, wide = js(CANVAS), js("screen.width + 'x' + innerWidth")
        t.ok("the screen is the page's own size", wide and wide.split("x")[0] == wide.split("x")[1], wide)
        o = sv.sp("open", url=here + "/plain")["resultID"]; time.sleep(1)
        plain = sv.cmd({"do": "eval", "window": 1, "id": o, "js": CANVAS}).get("value")
        t.ok("a canvas reads back with noise", a and plain and a != plain, (str(a)[-40:], str(plain)[-40:]))

        # A second tab shares the window's store; the other window knows nothing.
        s = priv(host="localhost", window=n)
        seen = s["history"]
        go(here + "/seven")
        t.ok("no visit in the history", priv(host="localhost", window=n)["history"] == seen, seen)

        # A file downloaded is yours; that you downloaded it isn't written down.
        go(here + "/keepsake"); time.sleep(1)
        go(here + "/eight")

        # A site without HTTPS.
        do("asksLocal", on=True)
        go(there + "/plain", 1.5)
        s = do()
        t.ok("a page without HTTPS is asked about", "secure connection" in s["tabs"][0]["failure"], s["tabs"])
        t.ok("…and wasn't fetched", not any(p == "/plain" and h.startswith("127") for h, p, c, g in HEARD), HEARD[-2:])
        do("anyway"); time.sleep(0.5)
        s = do()
        t.ok("Open Anyway opens it", s["tabs"][0]["failure"] == "" and any(p == "/plain" and h.startswith("127") for h, p, c, g in HEARD), s["tabs"])
        do("asksLocal", on=False)

        # The lock.
        do("left"); time.sleep(0.4)
        t.ok("just left: not locked yet", not do()["locked"])
        time.sleep(2)
        t.ok("left long enough: locked", do()["locked"])
        do("unlock")
        t.ok("unlocked by you", not do()["locked"])

        # Closed: nothing of it anywhere.
        other = sv.cmd({"do": "windows"})["windows"][0]["tabs"]
        t.ok("no page of it went to the other window", not any(x.endswith(("/one", "/seven", "/eight")) for x in other), other)
        sv.cmd({"do": "windows", "action": "close", "n": n}); time.sleep(0.8)
        s = priv()
        t.ok("closed: gone", s["windows"] == [False], s["windows"])
        t.ok("not in Recently Closed", s["ghosts"] == 0 and not sv.cmd({"do": "windows"})["closedWindows"], s["ghosts"])
        time.sleep(1.5)
        found = subprocess.run(["grep", "-rla", "-e", "/seven", "-e", "/five", "-e", "keepsake", sv.SUPPORT],
                               capture_output=True, text=True).stdout.split()
        t.ok("no file of Moyur's names a page of it", not found, found)

        # The key itself, pressed on a page: the window the menus name, not
        # a private tab in this one.
        before = sv.cmd({"do": "windows"})["windows"][0]["ids"]
        sv.cmd({"do": "keyeq", "code": 45, "chars": "n", "mods": ["shift"]}); time.sleep(1)
        s = priv()
        t.ok("⇧⌘N opens a private window", s["windows"] == [False, True], s["windows"])
        t.ok("…and no tab in the one it was pressed in", sv.cmd({"do": "windows"})["windows"][0]["ids"] == before, before)
    finally:
        sv.finish()
        server.shutdown()
        t.done()


if __name__ == "__main__":
    main()
