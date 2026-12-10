#!/usr/bin/env python3
"""The blocker's pause and lists (Moyur 0.3.0), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/moyur_shield.py`. In its own
world (never the Moyur someone is using):

- The pause: the site card's For This Visit lets a page's ads through until
  the tab goes to another site; Always lets them through on the site in
  every tab, until Settings › Privacy's Remove; a private tab has the line
  too; View › Ads on This Site… is offered on a web page.
- `--lists`: the community lists (ShieldLists.swift) are compiled and on:
  a request EasyList blocks never arrives, and a page's own requests do.
"""
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("moyur-shield")
SEEN = []


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        SEEN.append(self.path)
        if self.path.startswith("/images/") or self.path.startswith("/banner/"):
            body = b"x"
            self.send_response(200); self.send_header("Content-Type", "image/gif"); self.send_header("Content-Length", "1"); self.end_headers(); self.wfile.write(body)
            return
        if self.path.startswith("/banner-page"):
            body = (b"<!doctype html><title>banner</title><p>page</p>"
                    b"<div id='onetrust-banner-sdk' style='position:fixed;left:0;right:0;bottom:0;height:120px;background:#eee'>"
                    b"<p>We use cookies.</p><button id='onetrust-accept-btn-handler' onclick=\"document.title='accepted'\">Accept All</button>"
                    b"<button id='onetrust-reject-all-handler' onclick=\"document.title='rejected';this.parentNode.style.display='none'\">Reject All</button></div>")
            self.send_response(200); self.send_header("Content-Type", "text/html"); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
            return
        if self.path.startswith("/wall-page"):
            body = (b"<!doctype html><title>wall</title><p>article</p>"
                    b"<div style='position:fixed;inset:0;background:rgba(0,0,0,.6);display:flex;align-items:center;justify-content:center'>"
                    b"<div style='background:white;width:420px;height:220px;padding:20px'>We noticed you're using an ad blocker. "
                    b"Please disable your ad blocker to keep reading.</div></div>")
            self.send_response(200); self.send_header("Content-Type", "text/html"); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)
            return
        body = (f"<!doctype html><title>{self.path.strip('/')}</title>"
                "<div class='ad-slot' id='ad' style='height:40px'>slot</div>"
                "<p>page</p>").encode()
        self.send_response(200); self.send_header("Content-Type", "text/html"); self.send_header("Content-Length", str(len(body))); self.end_headers(); self.wfile.write(body)

    def log_message(self, *a): pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Page); threading.Thread(target=srv.serve_forever, daemon=True).start()
PORT = srv.server_port
ONE = f"http://127.0.0.1:{PORT}"
OTHER = f"http://localhost:{PORT}"


def open_page(url, private=False):
    r = sv.cmd({"do": "open", "url": url, "private": private}) if private else {"id": sv.sp("open", url=url)["resultID"]}
    time.sleep(1.2)
    return r["id"]


def ad(id):
    try:
        return sv.ev(id, "getComputedStyle(document.getElementById('ad')).display")
    except Exception:
        return None


def wait_ad(id, want, within=8):
    until = time.time() + within
    seen = None
    while time.time() < until:
        seen = ad(id)
        if seen == want: return seen
        time.sleep(0.25)
    return seen


def state(id=None):
    return sv.cmd({"do": "shield", **({"id": id[:8]} if id else {})})


def card(id):
    sv.cmd({"do": "ui", "finishedit": True}); time.sleep(0.2)
    sv.cmd({"do": "ui", "siteinfo": True, "siteinfoid": id[:8]}); time.sleep(0.8)


def pause(t):
    sv.setup(); sv.launch()
    a = open_page(f"{ONE}/a")
    t.ok("blocking at first: the slot is hidden", wait_ad(a, "none") == "none", ad(a))
    s = state(a)
    t.ok("the card has the line, and the menu item is on", s["cardLine"] and s["menu"], s)
    t.ok("…and says blocking is on", s["state"] == "on", s)

    card(a); sv.cmd({"do": "ui", "cardallow": "visit"})
    t.ok("For This Visit: reloaded with the slot showing", wait_ad(a, "block") == "block", ad(a))
    s = state(a)
    t.ok("…the card says for this visit, and nothing is kept", s["state"] == "visit" and s["paused"] == [], s)

    b = open_page(f"{ONE}/b")
    t.ok("another tab on the same site still blocks (a visit is the tab's)", wait_ad(b, "none") == "none", ad(b))

    sv.ev(a, f"location.href = '{OTHER}/elsewhere'"); time.sleep(1.5)
    s = state(a)
    t.ok("going to another site ends the visit", s["visit"] == "" and s["state"] == "on", s)
    t.ok("…and blocks there", wait_ad(a, "none") == "none", ad(a))
    sv.ev(a, f"location.href = '{ONE}/again'"); time.sleep(1.5)
    t.ok("coming back blocks again", wait_ad(a, "none") == "none", ad(a))

    card(a); sv.cmd({"do": "ui", "cardallow": "always"})
    t.ok("Always: reloaded with the slot showing", wait_ad(a, "block") == "block", ad(a))
    s = state(a)
    t.ok("…kept by site in Settings' list", s["state"] == "always" and s["paused"] == ["127.0.0.1"], s)
    sv.ev(b, "location.reload()"); time.sleep(1.2)
    t.ok("…and every tab on the site lets ads through", wait_ad(b, "block") == "block", ad(b))

    sv.quit(); sv.launch()
    c = open_page(f"{ONE}/after")
    t.ok("Always outlasts a relaunch", wait_ad(c, "block") == "block" and state(c)["state"] == "always", state(c))
    state(c) and sv.cmd({"do": "shield", "remove": "127.0.0.1"})
    sv.ev(c, "location.reload()"); time.sleep(1.2)
    t.ok("Settings' Remove blocks there again", wait_ad(c, "none") == "none" and state(c)["paused"] == [], state(c))

    p = open_page(f"{ONE}/private", private=True)
    s = state(p)
    t.ok("a private tab has the line too", s["cardLine"], s)
    card(p); sv.cmd({"do": "ui", "cardallow": "visit"})
    t.ok("…For This Visit works there", wait_ad(p, "block") == "block", ad(p))
    t.ok("…and leaves nothing behind", state(p)["paused"] == [], state(p))
    sv.quit()


def lists(t):
    """With the community lists compiled: a third-party request that the
    test list blocks never arrives; the page's own does."""
    sv.setup(); sv.launch()
    until = time.time() + 30
    lists = {}
    while time.time() < until:
        lists = sv.cmd({"do": "shieldlists"})
        if lists.get("on", 0) > 0: break
        time.sleep(0.5)
    t.ok("compiled in the background at first launch, in under 30 s", lists.get("on", 0) > 0, lists)
    SEEN.clear()
    a = open_page(f"{ONE}/lists")
    sv.ev(a, f"""(() => {{ for (const p of ['/banner/ad_728x90.gif', '/images/photo.jpg']) {{
        const i = new Image(); i.src = '{OTHER}' + p + '?t=' + Date.now(); document.body.appendChild(i) }} }})()""")
    time.sleep(2.0)
    lists = sv.cmd({"do": "shieldlists"})
    t.ok("the lists are compiled and on", lists.get("rules", 0) > 20000 and lists.get("chunks", 0) >= 3 and not lists.get("failed"), lists)
    sv.quit(); sv.launch()
    time.sleep(1.5)
    again = sv.cmd({"do": "shieldlists"})
    t.ok("a relaunch finds them compiled (no second compile)", again.get("on", 0) == lists.get("chunks") and again.get("seconds", 9) < 1.0, again)
    banner = [p for p in SEEN if p.startswith("/banner/")]
    pixel = [p for p in SEEN if p.startswith("/images/")]
    t.ok("a request the lists block never arrives", banner == [], SEEN)
    t.ok("…while an ordinary one does", pixel != [], SEEN)
    sv.quit()


def extras(t):
    """Cookie banners answered, the ad wall's line, Open in Chrome."""
    sv.setup(); sv.launch()
    a = open_page(f"{ONE}/banner-page")
    until = time.time() + 10
    title = None
    while time.time() < until:
        title = sv.ev(a, "document.title")
        if title in ("rejected", "accepted"): break
        time.sleep(0.4)
    t.ok("a cookie banner is answered “only necessary” (Reject All), never Accept", title == "rejected", title)
    s = state(a)
    t.ok("…and the tab knows which tool it answered, for Hidden on This Site", s["consent"].lower().startswith("onetrust") and s["consentReady"], s)
    w = open_page(f"{ONE}/wall-page")
    until = time.time() + 12
    s = state(w)
    while time.time() < until and not s["adWall"]:
        time.sleep(0.5); s = state(w)
    t.ok("a page asking to turn the ad blocker off gets the quiet line", s["adWall"], s)
    p = open_page(f"{ONE}/plain")
    time.sleep(9)
    t.ok("…an ordinary page doesn't", not state(p)["adWall"], state(p))
    t.ok("Open in another browser is offered for a web page", state(p)["elsewhere"].startswith("Open in"), state(p))
    sv.quit()


def main():
    t = sv.T()
    try:
        pause(t)
        extras(t)
        if "--lists" in sys.argv or "--all" in sys.argv:
            lists(t)
    finally:
        sv.quit()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
