#!/usr/bin/env python3
"""Quitting during a download leaves no cut-off file that looks whole. In a
hidden probe; build first (`./build.sh`).

What had arrived stays, what was still coming in goes, and a file of yours
with the same name isn't touched. A name longer than a disk takes is cut to
fit rather than failing.
"""
import http.server
import os
import sys
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("download-quit")
t = sv.T()
LONG = "n" * 400 + ".pdf"


class Site(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        slow = self.path == "/slow"
        if self.path == "/page":
            body = b"<!doctype html><title>page</title>"
        else:
            body = b"y" * (1 << 20)
        self.send_response(200)
        self.send_header("Content-Type", "text/html" if self.path == "/page" else "application/octet-stream")
        if self.path != "/page":
            name = {"/slow": "slow.bin", "/quick": "quick.bin"}.get(self.path, LONG)
            self.send_header("Content-Disposition", f'attachment; filename="{name}"')
        self.send_header("Content-Length", str(len(body) * (40 if slow else 1)))
        self.end_headers()
        try:
            for _ in range(40 if slow else 1):
                self.wfile.write(body)
                self.wfile.flush()
                if slow:
                    time.sleep(0.5)
        except OSError:
            pass

    def log_message(self, *a):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Site)
server.daemon_threads = True
threading.Thread(target=server.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{server.server_port}"
FOLDER = Path(sv.SUPPORT) / "Downloads"


def files():
    return sorted(f for f in os.listdir(FOLDER) if not f.startswith(".")) if FOLDER.is_dir() else []


try:
    sv.setup()
    sv.launch()
    FOLDER.mkdir(parents=True, exist_ok=True)
    (FOLDER / "slow.bin").write_bytes(b"mine")
    tab = sv.sp("open", url=f"{BASE}/page")["resultID"]
    sv.sp("select", id=tab)
    time.sleep(1)
    for path in ("/quick", "/long", "/slow"):
        sv.cmd({"do": "go", "id": tab, "url": BASE + path})
        time.sleep(2.5)
    before = files()
    long = [f for f in before if f.startswith("nnn")]
    t.ok("a name too long for the disk is cut to fit", len(long) == 1 and long[0].endswith("n.pdf") and len(long[0]) == 200, before)
    t.ok("one is still coming in", "slow 2.bin" in before, before)
    sv.quit()
    time.sleep(1)
    after = files()
    t.ok("after quitting, what was cut short is gone", "slow 2.bin" not in after, after)
    t.ok("what had arrived is there, whole", (FOLDER / "quick.bin").stat().st_size == 1 << 20 and long[0] in after, after)
    t.ok("and your own file of that name is as it was", (FOLDER / "slow.bin").read_bytes() == b"mine")
finally:
    sv.finish()
    server.shutdown()
    t.done()
