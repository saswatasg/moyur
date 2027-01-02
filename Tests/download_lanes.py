#!/usr/bin/env python3
"""Moyur's own downloads (Lanes.swift, 0.3.1) in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/download_lanes.py`.

A local server serves a file in pieces (Accept-Ranges, Content-Range, an
ETag, If-Range), slowly, and only to a browser that has the cookie its page
set: the tab's sign-in has to go with every piece. It counts how many
connections are open at once and what each asked for.

Checked:
- a big file from such a site is taken over: one row of Moyur's own, none
  of WebKit's, several connections at once, the circle showing;
- Pause stops every connection and the count stays; Resume goes on with
  ranges from where each piece was, not from the start;
- quitting mid-way and opening again: it goes on by itself, asking with
  If-Range and the ETag, and the file comes out whole and right;
- connections dropped mid-way are asked again, and it still finishes;
- a file that changed on the site while Moyur was closed starts again and
  comes out as the new version, not half of each;
- a site without ranges, and a private tab, stay WebKit's;
- Off in Settings leaves it WebKit's.
"""
import hashlib
import subprocess
import sys
import threading
import time
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("download-lanes")

SIZE = 12 * 1024 * 1024
V1 = bytes((i * 7 + 3) & 0xFF for i in range(SIZE))
V2 = bytes((i * 13 + 1) & 0xFF for i in range(SIZE))
STATE = {"body": V1, "etag": '"v1"', "drop": 0, "pace": 0.04, "open": 0, "most": 0}
LOG = []
LOCK = threading.Lock()
CHUNK = 32 * 1024


class H(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def send_body(self, code, body, kind="text/html", extra=()):
        self.send_response(code)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body)))
        for k, v in extra:
            self.send_header(k, v)
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/page":
            body = (b"<!doctype html><title>files</title><a id=big href='/big.bin'>big</a>"
                    b" <a id=plain href='/plain.bin'>plain</a>")
            return self.send_body(200, body, extra=[("Set-Cookie", "sid=signed-in; Path=/")])
        if path not in ("/big.bin", "/plain.bin"):
            return self.send_body(404, b"no")
        rng = self.headers.get("Range")
        with LOCK:
            LOG.append({"path": path, "range": rng, "ifrange": self.headers.get("If-Range"),
                        "cookie": self.headers.get("Cookie") or "", "ua": self.headers.get("User-Agent") or ""})
            body, etag = STATE["body"], STATE["etag"]
        if "sid=signed-in" not in (self.headers.get("Cookie") or ""):
            return self.send_body(403, b"sign in first")
        ranges = path == "/big.bin"
        start, end = 0, SIZE - 1
        partial = False
        if ranges and rng and rng.startswith("bytes="):
            a, _, b = rng[6:].partition("-")
            ifr = self.headers.get("If-Range")
            if ifr is None or ifr == etag:
                start, end = int(a or 0), int(b) if b else SIZE - 1
                partial = True
        self.send_response(206 if partial else 200)
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Disposition", f'attachment; filename="{path[1:]}"')
        self.send_header("Content-Length", str(end - start + 1))
        if ranges:
            self.send_header("Accept-Ranges", "bytes")
            self.send_header("ETag", etag)
            if partial:
                self.send_header("Content-Range", f"bytes {start}-{end}/{SIZE}")
        self.end_headers()
        with LOCK:
            STATE["open"] += 1
            STATE["most"] = max(STATE["most"], STATE["open"])
            drop = STATE["drop"] > 0 and partial and start > 0
            if drop:
                STATE["drop"] -= 1
        sent = start
        try:
            while sent <= end:
                if drop and sent - start > 256 * 1024:
                    self.connection.shutdown(2)
                    self.close_connection = True
                    return
                piece = body[sent:min(end + 1, sent + CHUNK)]
                self.wfile.write(piece)
                sent += len(piece)
                time.sleep(STATE["pace"])
        except (BrokenPipeError, ConnectionResetError, OSError):
            return
        finally:
            with LOCK:
                STATE["open"] -= 1

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), H)
srv.daemon_threads = True
srv.handle_error = lambda *a: None  # a connection Moyur let go of mid-way is not news
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"
FOLDER = Path(sv.SUPPORT) / "Downloads"


def lanes(**f): return sv.cmd({"do": "lanes", **f})
def rows(): return sv.cmd({"do": "downloads-rows"})
def sha(data): return hashlib.sha256(data).hexdigest()[:12]


def wait(cond, within=60, every=0.25):
    end = time.time() + within
    while time.time() < end:
        r = lanes()
        if cond(r):
            return r
        time.sleep(every)
    return lanes()


def fresh():
    # What a step before left: its rows taken off, its files gone.
    for _ in range(len(lanes()["jobs"])):
        lanes(press="cancel", index=0)
    time.sleep(0.3)
    with LOCK:
        LOG.clear()
        STATE.update(open=0, most=0, drop=0)
    for f in FOLDER.glob("*.bin*") if FOLDER.exists() else []:
        f.unlink()


def start(path, tab=None):
    if tab is None:
        sv.sp("open", url=f"{BASE}/page")
        time.sleep(1.0)
        tab = sv.sp("state")["tabs"][-1]["id"]
    sv.ev(tab, f"location.href = '{path}'")
    return tab


def landed(name):
    f = FOLDER / name
    return f.read_bytes() if f.exists() else b""


def main():
    t = sv.T()
    try:
        sv.setup()
        sv.launch()

        # 1. Taken over, several connections, the circle up.
        fresh()
        start("/big.bin")
        r = wait(lambda r: r["jobs"] and r["jobs"][0]["connections"] >= 2, within=20)
        job = r["jobs"][0] if r["jobs"] else {}
        t.ok("taken: one row of Moyur's own", len(r["jobs"]) == 1 and job.get("name") == "big.bin", r)
        t.ok("taken: WebKit's row let go", r["entries"] == 0, r)
        t.ok("taken: several connections at once", job.get("connections", 0) >= 2 and STATE["most"] >= 2, (job, STATE["most"]))
        t.ok("taken: the circle shows it", r["showing"], r)
        with LOCK:
            asked = [x for x in LOG if x["path"] == "/big.bin"]
        t.ok("taken: every piece asked with the tab's sign-in", asked and all("sid=signed-in" in x["cookie"] for x in asked), asked[:3])
        t.ok("taken: asked as the browser", asked and all("Safari" in x["ua"] for x in asked), asked[:1])

        # 2. Pause and Resume.
        time.sleep(1.0)
        lanes(press="pause", index=0)
        time.sleep(1.5)
        r = lanes()
        held = r["jobs"][0]["received"] if r["jobs"] else -1
        time.sleep(1.5)
        r2 = lanes()
        t.ok("pause: paused, nothing open at the site", r2["jobs"] and r2["jobs"][0]["state"] == "paused" and STATE["open"] == 0,
             (r2, STATE["open"]))
        t.ok("pause: the count stays", r2["jobs"] and r2["jobs"][0]["received"] == held and 0 < held < SIZE, (held, r2))
        with LOCK:
            LOG.clear()
        STATE["pace"] = 0.004
        lanes(press="resume", index=0)
        r = wait(lambda r: not r["jobs"], within=90)
        with LOCK:
            asked = [x["range"] for x in LOG if x["path"] == "/big.bin"]
        t.ok("resume: finished, no row left", not r["jobs"], r)
        t.ok("resume: went on from where each piece was", asked and all(a and not a.startswith("bytes=0-") for a in asked), asked)
        data = landed("big.bin")
        t.ok("resume: the file is whole and right", sha(data) == sha(V1), (len(data), sha(data), sha(V1)))
        t.ok("resume: no part file left", not list(FOLDER.glob("*.moyurpart")), list(FOLDER.iterdir()))
        t.ok("resume: in the Completed list", any(c["name"] == "big.bin" for c in r["completed"]), r["completed"])

        # 3. Quit mid-way, open again: it goes on by itself.
        fresh()
        STATE["pace"] = 0.04
        start("/big.bin")
        r = wait(lambda r: r["jobs"] and r["jobs"][0]["received"] > SIZE // 5, within=40)
        sv.quit()
        time.sleep(1)
        with LOCK:
            LOG.clear()
        # Slow until it is seen going on: a quick Mac had it done before.
        STATE["pace"] = 0.05
        sv.launch()
        r = wait(lambda r: r["jobs"] and r["jobs"][0]["state"] == "running", within=20)
        t.ok("quit: back after opening again, and going on by itself", r["jobs"] and r["jobs"][0]["state"] == "running", r)
        STATE["pace"] = 0.003
        r = wait(lambda r: not r["jobs"], within=90)
        with LOCK:
            asked = [x for x in LOG if x["path"] == "/big.bin"]
        t.ok("quit: asked for the rest with If-Range and the ETag", asked and all(x["ifrange"] == '"v1"' for x in asked), asked[:2])
        t.ok("quit: not from the start", asked and not any(x["range"] and x["range"].startswith("bytes=0-") for x in asked),
             [x["range"] for x in asked])
        data = landed("big.bin")
        t.ok("quit: the file is whole and right", sha(data) == sha(V1), (len(data), sha(data)))

        # 4. Connections dropped mid-way: asked again, still right.
        fresh()
        STATE["drop"] = 3
        STATE["pace"] = 0.008
        start("/big.bin")
        wait(lambda r: r["jobs"], within=20)
        r = wait(lambda r: not r["jobs"], within=120)
        data = landed("big.bin")
        t.ok("drops: finished all the same", not r["jobs"], r)
        t.ok("drops: the file is whole and right", sha(data) == sha(V1), (len(data), sha(data)))

        # 5. The file changed on the site while Moyur was closed.
        fresh()
        STATE["pace"] = 0.04
        start("/big.bin")
        wait(lambda r: r["jobs"] and r["jobs"][0]["received"] > SIZE // 5, within=40)
        sv.quit()
        with LOCK:
            STATE["body"], STATE["etag"] = V2, '"v2"'
        STATE["pace"] = 0.003
        sv.launch()
        wait(lambda r: r["jobs"], within=20)
        r = wait(lambda r: not r["jobs"] or r["jobs"][0]["state"] == "failed", within=120)
        data = landed("big.bin")
        t.ok("changed: started again and came out as the new version", sha(data) == sha(V2), (len(data), sha(data), sha(V2), r))
        with LOCK:
            STATE["body"], STATE["etag"] = V1, '"v1"'

        # 6. A site without ranges stays WebKit's.
        fresh()
        STATE["pace"] = 0.002
        start("/plain.bin")
        time.sleep(2)
        r = lanes()
        t.ok("no ranges: no row of Moyur's own", not r["jobs"], r)
        end = time.time() + 60
        while time.time() < end and len(landed("plain.bin")) != SIZE:
            time.sleep(0.5)
        t.ok("no ranges: WebKit brought it in", landed("plain.bin") == V1, len(landed("plain.bin")))

        # 7. A private tab stays WebKit's.
        fresh()
        tab = sv.cmd({"do": "open", "url": f"{BASE}/page", "private": True})["id"][:8]
        time.sleep(1.2)
        sv.ev(tab, "location.href = '/big.bin'")
        time.sleep(3)
        r = lanes()
        with LOCK:
            asked = [x for x in LOG if x["path"] == "/big.bin"]
        t.ok("private: no row of Moyur's own", not r["jobs"], r)
        t.ok("private: the site was asked once, by WebKit", len(asked) == 1 and not asked[0]["range"], asked)

        # 8. Off: WebKit's.
        fresh()
        lanes(connections=0)
        start("/big.bin")
        time.sleep(2.5)
        r = lanes()
        t.ok("off: no row of Moyur's own", not r["jobs"], r)
        lanes(connections=4)
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
