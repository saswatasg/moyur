#!/usr/bin/env python3
"""Faults of the redesign found in the last look at it, kept fixed. In a
hidden probe; build first (`./build.sh`).

With the tabs hidden along the top, Downloads opens as a tab rather than as
a card with no button to hang from; hiding the tabs puts away an address
half typed in the row; on a new tab the field in the middle comes back after
the address line is left; the private window's ⋮ menu has the page's own
tools; and Save Page As… on a PDF saves the PDF.
"""
import http.server
import os
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("redesign-faults")
t = sv.T()
PDF = b"""%PDF-1.4
1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj
2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj
3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 300 200]>>endobj
trailer<</Root 1 0 R>>
%%EOF"""


class Site(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        pdf = self.path.endswith(".pdf")
        body = PDF if pdf else b"<!doctype html><title>page</title><h1>A page</h1>"
        self.send_response(200)
        self.send_header("Content-Type", "application/pdf" if pdf else "text/html")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a):
        pass


server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Site)
threading.Thread(target=server.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{server.server_port}"


def ui(**f):
    out = sv.cmd({"do": "ui", **f})
    time.sleep(0.8)
    return out


def run(command):
    sv.cmd({"do": "desk", "run": command})
    time.sleep(0.9)


def typing():
    """The field up, and whether it is the one in the address line."""
    return sv.cmd({"do": "sitesearch"}).get("editing")


try:
    sv.setup()
    sv.launch()
    page = sv.sp("open", url=f"{BASE}/page")["resultID"]
    sv.sp("select", id=page)
    time.sleep(1)
    ui(sidebar=False)

    ui(inline=True)
    t.ok("the address is being typed in its row", typing() is True, typing())
    run("view.fold")
    t.ok("hiding the tabs puts it away", typing() is False, typing())

    internal = lambda: [x.get("internal") for x in sv.cmd({"do": "tabs"})["tabs"]]
    run("history.downloads")
    t.ok("Downloads opens as a tab while they are hidden", any("downloads" in (x or "") for x in internal()), internal())
    run("view.fold")

    file = os.path.join(tempfile.mkdtemp(prefix="moyur-pdf-"), "saved.pdf")
    pdf = sv.sp("open", url=f"{BASE}/paper.pdf")["resultID"]
    sv.sp("select", id=pdf)
    time.sleep(2)
    said = sv.cmd({"do": "pdf", "path": file, "saved": True})
    t.ok("a PDF is saved as itself", said.get("pdf") and open(file, "rb").read() == PDF, said)

    sv.cmd({"do": "private", "action": "open"})
    time.sleep(1)
    sv.cmd({"do": "private", "action": "go", "url": f"{BASE}/page", "window": 2})
    time.sleep(1)
    items = sv.cmd({"do": "moremenu", "window": 2})["items"]
    for want in ("Find on Page…", "Print…", "This Page › Save Page As…", "This Page › Share…"):
        t.ok(f"the private window's ⋮ has {want}", want in items, items)
    t.ok("and nothing that keeps the page", not any("Add to Dock" in x for x in items), items)
finally:
    sv.finish()
    server.shutdown()
    t.done()
