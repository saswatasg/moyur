"""Page Check (PageCheck.swift): a page with one of each mistake, a page
with none, and what the panel does with them, in both layouts.

Build first (`./build.sh debug`), then `python3 Tests/page_check.py`.
"""
import http.server
import struct
import sys
import threading
import time
import zlib
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("page-check")


def png(w, h):
    chunk = lambda k, d: struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
    rows = b"".join(b"\0" + b"\x33\x66\x99" * w for _ in range(h))
    return b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows)) + chunk(b"IEND", b"")


BAD = """<html><head><script src="slow.js"></script>
<meta name=viewport content="width=device-width, maximum-scale=1, user-scalable=no">
<meta name=robots content="noindex"><link rel=canonical href="/a"><link rel=canonical href="/b">
<script type="application/ld+json">{oops}</script></head>
<body style="background:#fff;margin:8px">
<h2>First</h2><h5>Too deep</h5>
<img src="big.png" style="width:100px;height:100px">
<img src="big.png" loading=lazy alt="top" style="width:400px;height:300px">
<img src="gone.png" alt="gone" style="width:60px;height:60px;display:inline-block">
<img src="big.png?wide" alt="wide" style="width:300px;height:80px">
<p id=faint style="color:#bbb">Faint words here</p>
<p style="color:#bbb;background:linear-gradient(#000,#111)">Over a gradient, not judged</p>
<p id=twice>one</p><p id=twice>two</p><font color=black>old</font>
<form><input name=email><button></button></form>
<a href="/x"><svg width=10 height=10></svg></a><a href="/y">click here</a><a href="javascript:void 0">script link</a>
<div aria-hidden=true><a href="/z">still reachable</a></div>
<iframe src="/frame" width=80 height=40></iframe><input tabindex=5 aria-label=jump>
<div style="height:4000px"></div><img src="big.png?far" alt="far" width=300 height=300>
</body></html>"""

GOOD = """<!DOCTYPE html><html lang=en><head><meta charset=utf-8><title>Good page</title>
<meta name=description content="A page with nothing wrong."><meta name=viewport content="width=device-width, initial-scale=1">
<script defer src="slow.js"></script></head><body style="background:#fff;color:#111"><main><h1>Good</h1><h2>Next</h2>
<img src="small.png" alt="A blue square" width=100 height=100>
<label for=e>Email</label><input id=e><button aria-label="Send">x</button><a href="/prices">See our prices</a>
</main></body></html>"""


class Site(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        path = self.path.split("?")[0]
        code, kind, body = 200, "text/html", b""
        if path == "/bad/page": body = BAD.encode()
        elif path == "/good/page": body = GOOD.encode()
        elif path == "/frame": body = b"<title>f</title>hi"
        elif path == "/robots.txt": kind, body = "text/plain", b"User-agent: other\nDisallow: /good\n\nUser-agent: *\nDisallow: /bad/\nAllow: /good\n"
        elif path.endswith("slow.js"): kind, body = "text/javascript", b"/*" + b"x" * 30000 + b"*/"
        elif path.endswith("big.png"): kind, body = "image/png", png(1600, 1200)
        elif path.endswith("small.png"): kind, body = "image/png", png(200, 200)
        else: code, body = 404, b"no"
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        try: self.wfile.write(body)
        except OSError: pass

    def log_message(self, *a): pass


def check(**f): return sv.cmd({"do": "check", **f})


def main():
    t = sv.T()
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Site)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://localhost:{server.server_address[1]}"
    try:
        for side in (False, True):
            where = "sidebar" if side else "top"
            sv.setup()
            sv.launch()
            sv.cmd({"do": "ui", "sidebar": side})
            tab = sv.sp("open", url=base + "/bad/page")["resultID"]
            sv.sp("select", id=tab)
            sv.cmd({"do": "pages", "on": True, "window": True})
            time.sleep(1.5)
            r = check(action="toggle")
            t.ok(f"{where}: opens beside the page and reads it", r["shown"] and r.get("url") == base + "/bad/page", {k: r.get(k) for k in ("shown", "url", "trouble")})
            found = r.get("found", {})
            wanted = {"blocking", "bigimages", "lazyfirst", "offscreen", "plain", "alt", "fields", "buttons", "links", "contrast", "lang", "zoom",
                      "hidden", "frames", "headings", "tabindex", "main", "broken", "doctype", "stretched", "sameid", "oldtags",
                      "title", "noindex", "robots", "description", "h1", "canonical", "vague", "nohref", "data"}
            t.ok(f"{where}: every mistake is found", wanted <= set(found), sorted(wanted - set(found)))
            t.ok(f"{where}: and nothing else but a size or two", set(found) - wanted <= {"nosize", "charset", "heavy"}, sorted(set(found) - wanted))
            t.ok(f"{where}: text over a gradient isn't judged", found.get("contrast", {}).get("count") == 1, found.get("contrast"))
            t.ok(f"{where}: the report as text says how to fix", "Fix: Add a label" in r.get("words", ""))
            if side:
                sv.quit()
                continue
            # Without the style the cookie-banner blocker takes away by itself.
            shape = "document.documentElement.outerHTML.replace(/<style id=.autoconsent[^]*?<.style>/, '').length + ':' + scrollY"
            was = sv.cmd({"do": "eval", "id": tab, "js": shape})["value"]
            check(action="show", rule="offscreen")
            time.sleep(1.2)
            now = sv.cmd({"do": "eval", "id": tab, "js": shape})["value"]
            t.ok("Show scrolls to it and changes nothing in the page", was.split(":")[0] == now.split(":")[0] and float(now.split(":")[1]) > 1000, [was, now])
            t.ok("the page can't see the check", sv.cmd({"do": "eval", "id": tab, "js": "typeof window.__moyurCheck"})["value"] == "undefined")
            sv.cmd({"do": "eval", "id": tab, "js": f"location.href = '{base}/good/page'; 1"})
            time.sleep(1)
            r = check(action="fresh")
            t.ok("a good page has nothing wrong", set(r.get("found", {})) <= {"plain"}, r.get("found"))
            s = r["scores"]
            t.ok("and scores full marks", (s["access"], s["practice"], s["search"]) == (100, 100, 100), s)
            t.ok("loaded again, its speed is timed", s["speed"] > 85 and "paint" in r["times"], [s, r["times"], r["notes"]])
            r = check(action="toggle")
            t.ok("pressed again it closes, and the report goes", not r["shown"] and "url" not in r)
            sv.quit()
    finally:
        sv.finish()
        server.shutdown()
    t.done()


if __name__ == "__main__":
    main()
