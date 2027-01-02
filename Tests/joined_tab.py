#!/usr/bin/env python3
"""The open tab and its page as one sheet, with the tabs across the top.

Build first (`./build.sh debug`), then `python3 Tests/joined_tab.py`, in a
hidden probe. The tab in front rises out of the page: it stands where its tab
is, in the colour of the page's top edge (sampled there, a sticky header's
while the page is scrolled, else the page's own), its writing light on a dark
one. And the Moyur AI button beside the bookmarks opens the chat and closes it.
"""
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("joined-tab")
TALL = "<div style='height:6000px'></div>"
PAGES = {
    "/red": f"<style>body{{margin:0;background:#fff}}</style><div style='background:#8a1020;height:120px'></div>{TALL}",
    "/sticky": f"<style>body{{margin:0;background:#fff}}</style><div style='background:#123a8a;height:80px;position:sticky;top:0'></div>{TALL}",
    "/dark": f"<style>body{{margin:0;background:#101418;color:#fff}}</style>dark{TALL}",
    "/plain": "plain",
}


class H(BaseHTTPRequestHandler):
    def do_GET(self):
        body = f"<!doctype html><title>{self.path[1:]}</title>{PAGES.get(self.path, '')}".encode()
        self.send_response(200); self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
threading.Thread(target=srv.serve_forever, daemon=True).start()
HERE = f"http://127.0.0.1:{srv.server_port}"


def joined(): return sv.cmd({"do": "probe"})["joined"]


def near(hexed, want, by=10):
    if not hexed: return False
    a, b = hexed.lstrip("#"), want.lstrip("#")
    return all(abs(int(a[i:i + 2], 16) - int(b[i:i + 2], 16)) <= by for i in (0, 2, 4))


def scroll(id, y):
    # A page out of sight has no frames to say it scrolled in: said for it.
    sv.ev(id, f"window.scrollTo(0, {y}); 1")
    sv.cmd({"do": "today", "action": "report", "id": id})


def until(check, within=6):
    end = time.time() + within
    while time.time() < end:
        j = joined()
        if check(j): return j
        time.sleep(0.15)
    return joined()


def main():
    t = sv.T()
    try:
        # With the address row up, the tab stands on that row, not the page.
        sv.setup(sidebar=False); sv.launch()
        sv.cmd({"do": "pages", "on": True})
        red = sv.sp("open", url=HERE + "/red")["resultID"]
        sv.sp("focus", id=red); time.sleep(2)
        j = joined()
        t.ok("the address row up: the tab takes nothing from the page's pixels", j["on"] and j["took"] == [] and not near(j["tone"], "8a1020"), j)
        sv.quit()
        sv.setup(sidebar=False, **{"address.shown": False}); sv.launch()
        # The colour is read off the page as painted: painted out of sight.
        sv.cmd({"do": "pages", "on": True})
        ids = {n: sv.sp("open", url=HERE + n)["resultID"] for n in PAGES}
        time.sleep(1.5)

        sv.sp("focus", id=ids["/red"])
        j = until(lambda j: near(j["tone"], "8a1020"))
        t.ok("the tab wears the top of its page", j["on"] and near(j["tone"], "8a1020") and j["dark"] is True, j)
        first = j["shape"]
        t.ok("it stands on the page, curving out both sides",
             len(first) == 5 and 0 < first[2] < 10 and first[3] > 5 and first[4] > 5 and first[1] - first[0] > 100, first)
        scroll(ids["/red"], 2000)
        j = until(lambda j: near(j["tone"], "ffffff"))
        t.ok("scrolled past the header, the page's own colour", near(j["tone"], "ffffff") and j["dark"] is False, j)
        scroll(ids["/red"], 0)
        j = until(lambda j: near(j["tone"], "8a1020"))
        t.ok("back at the top, the header's again", near(j["tone"], "8a1020"), j)

        sv.sp("focus", id=ids["/sticky"])
        until(lambda j: near(j["tone"], "123a8a"))
        scroll(ids["/sticky"], 2000); time.sleep(1)
        j = joined()
        t.ok("a header that stays put keeps its colour on the tab, scrolled", near(j["tone"], "123a8a"), j)
        t.ok("the shape went along to the tab picked", j["shape"][0] > first[0] + 50, (first, j["shape"]))

        sv.sp("focus", id=ids["/dark"])
        j = until(lambda j: near(j["tone"], "101418"))
        t.ok("a dark page, light writing", near(j["tone"], "101418") and j["dark"] is True, j)

        sv.sp("newTab"); time.sleep(0.8)
        j = joined()
        t.ok("a new tab wears Moyur's own ground", j["tone"] == "" and len(j["shape"]) == 5, j)

        # Many tabs: the row scrolls, and the tab half out of it is joined by
        # what shows, never past the run's edge.
        for i in range(28): sv.sp("open", url=f"{HERE}/plain?{i}")
        time.sleep(1.2)
        last = sv.order(sv.sp("state"))[-1]
        sv.sp("focus", id=last)
        # The row takes a moment to come to it.
        j = until(lambda j: len(j["shape"]) == 5 and j["shape"][1] - j["shape"][0] > 30)
        t.ok("in a full row, still under its tab", len(j["shape"]) == 5 and 30 < j["shape"][1] - j["shape"][0] < 200,
             (j, sv.cmd({"do": "probe"}).get("topRun"), len(sv.order(sv.sp("state")))))

        # The Moyur AI button, beside the bookmarks: the chat, and away again.
        def press(): return sv.cmd({"do": "ai", "action": "chat", "to": "press", "text": "Ask Moyur"})
        def panel(): return sv.sp("state") and sv.cmd({"do": "ai", "action": "chat", "to": "state"})
        was = panel(); press(); time.sleep(0.8); opened = panel(); press(); time.sleep(0.8); shut = panel()
        t.ok("the Moyur AI button opens the chat, and closes it", not was["shown"] and opened["shown"] and not shut["shown"], (was, opened, shut))

        sv.cmd({"do": "ui", "sidebar": True}); time.sleep(0.8)
        t.ok("not with the tabs down the side", joined()["on"] is False, joined())
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
