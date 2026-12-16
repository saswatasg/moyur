#!/usr/bin/env python3
"""Today on a new tab (Today.swift, 0.3.1) in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/newtab_today.py`.

Two local sites, 127.0.0.1 and localhost, visited a different number of
times; a long page read part of the way; ads the blocker stops. Read
through ./bench's "today", which reports what the board shows and calls
its buttons' work.

Checked:
- the sites come from this profile's history, most visited first, one
  each, by their names;
- Edit sites' × hides one and the pin keeps one first;
- a long page left part of the way down is under Continue reading, with its
  title; read to the end, it leaves; not while it is open in a tab;
- a private tab's reading is never kept;
- the blocker's count goes up with a blocked ad in an ordinary tab, not in
  a private one;
- with the setting off, nothing is drawn;
- the Chrome Web Store's tile comes after the sites kept with the pin and
  before the most visited, and its switch (home.store) takes it away.
"""
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("newtab-today")

SEEN = []
LONG = "".join(f"<p>Paragraph {i}. " + "Words to read, one after another. " * 30 + "</p>" for i in range(80))


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        SEEN.append(self.path)
        path = self.path.split("?")[0]
        if path == "/long":
            body = f"<!doctype html><title>A long read</title><h1>A long read</h1>{LONG}"
        elif path.startswith("/banner/") or path.startswith("/images/"):
            data = b"GIF89a\x01\x00\x01\x00\x80\x00\x00\x00\x00\x00\xff\xff\xff!\xf9\x04\x01\x00\x00\x00\x00,\x00\x00\x00\x00\x01\x00\x01\x00\x00\x02\x02D\x01\x00;"
            self.send_response(200)
            self.send_header("Content-Type", "image/gif")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
        else:
            body = f"<!doctype html><title>Site {self.headers.get('Host', '').split(':')[0]}</title><p>{path}"
        data = body.encode()
        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
PORT = srv.server_port
ONE = f"http://127.0.0.1:{PORT}"
OTHER = f"http://localhost:{PORT}"


def today(**f): return sv.cmd({"do": "today", **f})


def blank():
    sv.cmd({"do": "tiles", "action": "newtab"})
    time.sleep(0.6)
    return today()


STORE = "chromewebstore.google.com"
def own(r): return [s for s in r["sites"] if STORE not in s["url"]]
def names(r): return [s["name"] for s in own(r)]
def store_at(r): return next((i for i, s in enumerate(r["sites"]) if STORE in s["url"]), None)


def visit(url, tab=None):
    if tab is None:
        tab = sv.sp("open", url=url)["resultID"]
    else:
        sv.ev(tab, f"location.href = '{url}'")
    time.sleep(0.9)
    return tab


def card(r, kind):
    return next((c for c in r["cards"] if c["kind"] == kind), None)


def main():
    t = sv.T()
    try:
        sv.setup()
        sv.launch()

        # History: localhost three times, 127.0.0.1 once.
        a = visit(f"{OTHER}/one")
        visit(f"{OTHER}/two", a)
        visit(f"{OTHER}/three", a)
        b = visit(f"{ONE}/x")
        time.sleep(0.5)
        r = blank()
        t.ok("shows on a new tab", r["shows"], r)
        t.ok("the Chrome Web Store first, with nothing kept", store_at(r) == 0, r["sites"])
        hosts = [s["url"] for s in own(r)]
        t.ok("the sites, most visited first, one each", len(hosts) == 2 and "localhost" in hosts[0] and "127.0.0.1" in hosts[1], hosts)
        t.ok("each by its name", names(r)[:1] == ["Site localhost"] or names(r)[0] in ("localhost", "Site localhost"), names(r))

        # Edit sites: hide, then pin.
        r = today(action="hide", site="127.0.0.1")
        t.ok("the × hides a site", all("127.0.0.1" not in s["url"] for s in r["sites"]) and "127.0.0.1" in r["hidden"], r)
        r = today(action="pin", site="localhost")
        t.ok("the pin keeps one, first", r["sites"] and r["sites"][0]["pinned"] and "localhost" in r["sites"][0]["url"], r["sites"])
        t.ok("the store after the kept one", store_at(r) == 1, r["sites"])
        r = today(action="unpin", site=r["sites"][0]["name"])
        t.ok("and lets it go", own(r) and not own(r)[0]["pinned"], r["sites"])

        # Continue reading.
        c = visit(f"{ONE}/long")
        sv.ev(c, "window.scrollTo(0, 0.4 * (document.documentElement.scrollHeight - innerHeight)); 1")
        today(action="report", id=c)
        sv.ev(c, "window.scrollTo(0, 0.45 * (document.documentElement.scrollHeight - innerHeight)); 1")
        today(action="report", id=c)
        time.sleep(2.5)
        r = blank()
        t.ok("not under Continue while it is open in a tab", card(r, "reading") is None, r["cards"])
        sv.ev(c, f"location.href = '{ONE}/after'")
        time.sleep(1.0)
        r = blank()
        reading = card(r, "reading")
        t.ok("a long page left part of the way is under Continue reading", reading and reading["rows"] == ["A long read"], r["cards"])
        c2 = visit(f"{ONE}/long")
        sv.ev(c2, "window.scrollTo(0, document.documentElement.scrollHeight); 1")
        today(action="report", id=c2)
        time.sleep(2.5)
        sv.ev(c2, f"location.href = '{ONE}/after2'")
        time.sleep(1.0)
        r = blank()
        t.ok("read to the end, it leaves", card(r, "reading") is None, r["cards"])

        # A private tab's reading is never kept.
        p = sv.cmd({"do": "open", "url": f"{ONE}/long?private", "private": True})["id"][:8]
        time.sleep(1.2)
        sv.ev(p, "window.scrollTo(0, 0.5 * (document.documentElement.scrollHeight - innerHeight)); 1")
        today(action="report", id=p)
        time.sleep(1.0)
        sv.ev(p, f"location.href = '{ONE}/after3'")
        time.sleep(3.0)
        r = blank()
        t.ok("a private tab's reading is not kept", card(r, "reading") is None, r["cards"])

        # The blocker's count: a blocked ad in an ordinary tab counts.
        until = time.time() + 45
        while time.time() < until and sv.cmd({"do": "shieldlists"}).get("on", 0) == 0:
            time.sleep(0.5)
        before = today()["blocked"]
        d = visit(f"{ONE}/ads")
        sv.ev(d, f"""(() => {{ const i = new Image(); i.src = '{OTHER}/banner/ad_728x90.gif?t=' + Date.now();
            document.body.appendChild(i); return 1 }})()""")
        time.sleep(2.0)
        after = today()["blocked"]
        banner = [x for x in SEEN if x.startswith("/banner/")]
        t.ok("a blocked ad counts this week", after > before and not banner, (before, after, banner))
        q = sv.cmd({"do": "open", "url": f"{ONE}/ads2", "private": True})["id"][:8]
        time.sleep(1.2)
        sv.ev(q, f"""(() => {{ const i = new Image(); i.src = '{OTHER}/banner/ad_728x90.gif?p=' + Date.now();
            document.body.appendChild(i); return 1 }})()""")
        time.sleep(2.0)
        t.ok("a private tab's don't", today()["blocked"] == after, (after, today()["blocked"]))
        r = blank()
        t.ok("the count is on the board", r["blocked"] >= 1, r)

        # The store's switch: off, the tile goes and the sites stay.
        sv.cmd({"do": "settings", "set": "home.store", "value": False})
        r = blank()
        t.ok("the store's switch off: its tile goes", store_at(r) is None and own(r), r["sites"])

        # Off: nothing.
        sv.cmd({"do": "settings", "set": "home.grid", "value": False})
        r = blank()
        t.ok("off: nothing drawn", not r["shows"] and r["height"] == 0, r)
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
