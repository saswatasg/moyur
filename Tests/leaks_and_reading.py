"""Leaked passwords (PasswordLeaks.swift), the reading list (ReadLater.swift)
and Secure DNS (SecureDNS.swift).

What leaves the Mac for a password is five characters and nothing else; a
leaked one is said once and kept without its name. The list is a bookmark
folder, newest first. Each resolver's profile is one macOS can read.

Build first (`./build.sh debug`), then `python3 Tests/leaks_and_reading.py`.
"""
import hashlib
import http.server
import plistlib
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("leaks-reading")
BAD, GOOD, PADDED = "correct horse", "never leaked at all", "only as padding"
name = lambda p: hashlib.sha1(p.encode()).hexdigest().upper()
ASKED = []


class List(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        ASKED.append((self.path, dict(self.headers)))
        lines = ["0" * 35 + ":3"]
        if self.path.endswith(name(BAD)[:5]): lines.append(name(BAD)[5:] + ":4512")
        if self.path.endswith(name(PADDED)[:5]): lines.append(name(PADDED)[5:] + ":0")
        body = "\r\n".join(lines).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *a): pass


def leaks(**f): return sv.cmd({"do": "leaks", **f})


def main():
    t = sv.T()
    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), List)
    threading.Thread(target=server.serve_forever, daemon=True).start()
    base = f"http://127.0.0.1:{server.server_address[1]}/range/"
    try:
        sv.setup()
        sv.launch()
        t.ok("on to begin with", leaks(service=base)["on"])
        leaks(look=["shop.example", "me", GOOD]); time.sleep(0.8)
        r = leaks()
        t.ok("one that never leaked says nothing", r["found"] == [] and "leak" not in r["said"], r)
        t.ok("five characters are asked about, no more", ASKED and ASKED[-1][0] == "/range/" + name(GOOD)[:5], ASKED[-1:])
        sent = str(ASKED)
        t.ok("no site, no name, no password, no cookie", not any(w in sent for w in ("shop.example", GOOD, name(GOOD)[5:], "Cookie", "Moyur")), ASKED)
        leaks(look=["shop.example", "me", PADDED]); time.sleep(0.8)
        t.ok("padding isn't a leak", leaks()["found"] == [])
        leaks(look=["bank.example", "me", BAD]); time.sleep(0.8)
        r = leaks()
        t.ok("a leaked one is said", len(r["found"]) == 1 and "bank.example" in r["said"], r)
        t.ok("and kept without whose it is", "bank" not in str(r["found"]), r["found"])
        leaks(look=["bank.example", "me", GOOD]); time.sleep(0.8)
        t.ok("changed, the mark goes", leaks()["found"] == [])
        n = len(ASKED)
        leaks(set=False, look=["bank.example", "me", BAD]); time.sleep(0.8)
        t.ok("off, nothing is asked", len(ASKED) == n and leaks()["found"] == [])
        leaks(set=True, service="http://127.0.0.1:9/")
        leaks(look=["bank.example", "me", BAD]); time.sleep(0.8)
        t.ok("no answer isn't a clean one, nor a leak", leaks()["found"] == [])

        # The reading list
        page = f"http://127.0.0.1:{server.server_address[1]}/page"
        tab = sv.sp("open", url=page)["resultID"]
        sv.sp("select", id=tab); time.sleep(1)
        read = lambda **f: sv.cmd({"do": "reading", "id": tab, **f})
        t.ok("empty at first, and offers to add", read()["list"] == [] and read()["title"] == "Add to Reading List", read())
        r = read(toggle=True)
        t.ok("the page is added", [i[1] for i in r["list"]] == [page] and r["title"] == "Remove from Reading List", r)
        r = read(link="https://example.com/a", title="A")
        t.ok("a link goes on top", [i[1] for i in r["list"]] == ["https://example.com/a", page], r["list"])
        t.ok("and only once", len(read(link="https://example.com/a")["list"]) == 2)
        t.ok("nothing but web pages", len(read(link="file:///etc/hosts")["list"]) == 2)
        r = read(toggle=True)
        t.ok("the page is taken off", [i[1] for i in r["list"]] == ["https://example.com/a"], r)

        # Secure DNS
        folder = tempfile.mkdtemp()
        files = sv.cmd({"do": "securedns", "folder": folder})["files"]
        t.ok("a profile for each resolver", len(files) == 4, files)
        for f in files:
            p = plistlib.loads(Path(f).read_bytes())
            dns = p["PayloadContent"][0]
            ok = (p["PayloadType"] == "Configuration" and dns["PayloadType"] == "com.apple.dnsSettings.managed"
                  and dns["DNSSettings"]["DNSProtocol"] == "HTTPS" and dns["DNSSettings"]["ServerURL"].startswith("https://"))
            t.ok(f"{Path(f).name} is right, and removable", ok and p["PayloadRemovalDisallowed"] is False, p)
        t.ok("macOS reads them", all(subprocess.run(["plutil", "-lint", f], capture_output=True).returncode == 0 for f in files))
        found = [f["id"] for f in sv.cmd({"do": "settings", "find": "dns"})["found"]]
        t.ok("Settings finds it", "privacy.dns" in found, found)
        sv.cmd({"do": "ui", "show": "moyur://settings/privacy/securedns"}); time.sleep(0.6)
        t.ok("and has its page", sv.cmd({"do": "settings"})["settingsPage"] == "privacy/securedns", sv.cmd({"do": "settings"})["settingsPage"])
    finally:
        sv.finish()
        server.shutdown()
    t.done()


if __name__ == "__main__":
    main()
