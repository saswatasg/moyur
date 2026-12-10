#!/usr/bin/env python3
"""Agents' downloads and the files tool (spec: files; section 10), in a
hidden probe.

Build first (`./build.sh`), then `python3 Tests/agent_files.py`. The build
is started hidden in a world of its own with "Let coding agents use Moyur"
on; the agent is the bridge inside the app, spoken to over stdio. A test
world downloads into a folder of its own, never ~/Downloads.

Checked: a link the server sends as an attachment, a link with `download`
and a file the page makes itself (a blob) each land in Moyur Agent inside
the downloads folder, marked as downloaded from the web; `files downloads`
lists them with their paths, and the next look says each once. A hidden
name is saved unhidden. A file that says it's over 100 MB is refused, and
one that grows past it is stopped and its part removed. Another session
sees none of them. `files id=… path=…` copies one only into a folder the
person allowed, never over a file, never under a hidden name; from there
`act`'s upload step can put it into a page's file field.
"""
import json
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("agent-files")
BRIDGE = Path(sv.APP) / "Contents/MacOS/moyur-agent"
MB = 1024 * 1024

PAGE = ("<!doctype html><title>Files</title><h1>Files</h1>"
        "<p><a href='/report.csv'>Report</a></p>"
        "<p><a href='/notes' download='notes.txt'>Notes</a></p>"
        "<p><a href='/dotted'>Dotted</a></p>"
        "<p><a href='/huge.bin'>Huge</a></p>"
        "<p><a href='/stream.bin'>Stream</a></p>"
        "<button onclick=\"var a=document.createElement('a');a.href=window.URL.createObjectURL(new Blob(['hello blob'],{type:'text/plain'}));"
        "a.download='made.txt';document.body.appendChild(a);a.click();\">Make one</button>"
        "<form><label>Your file <input type=file id=cv></label></form>"
        "<p id=chosen></p><script>document.getElementById('cv').onchange=function(e){"
        "document.getElementById('chosen').textContent='chosen '+e.target.files[0].name;};</script>").encode()


class Page(BaseHTTPRequestHandler):
    def send(self, body, kind, extra=None, length=None):
        self.send_response(200)
        self.send_header("Content-Type", kind)
        self.send_header("Content-Length", str(len(body) if length is None else length))
        for key, value in (extra or {}).items():
            self.send_header(key, value)
        self.end_headers()
        self.wfile.write(body)

    def do_GET(self):
        path = self.path.split("?")[0]
        if path == "/report.csv":
            self.send(b"name,price\nchai,20\n", "text/csv", {"Content-Disposition": 'attachment; filename="report.csv"'})
        elif path == "/notes":
            self.send(b"some notes\n", "text/plain")
        elif path == "/dotted":
            self.send(b"not hidden\n", "application/octet-stream", {"Content-Disposition": 'attachment; filename=".profile"'})
        elif path == "/huge.bin":
            # Says 150 MB, sends a little: refused before a byte is kept.
            try:
                self.send(b"x" * 1024, "application/octet-stream", {"Content-Disposition": "attachment"}, length=150 * MB)
            except OSError:
                pass
        elif path == "/stream.bin":
            # Says nothing of its size, then sends 120 MB.
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Disposition", 'attachment; filename="stream.bin"')
            self.end_headers()
            chunk = b"y" * MB
            try:
                for _ in range(120):
                    self.wfile.write(chunk)
            except OSError:
                pass
        else:
            self.send(PAGE, "text/html; charset=utf-8")

    def log_message(self, *a):
        pass


srv = ThreadingHTTPServer(("127.0.0.1", 0), Page)
threading.Thread(target=srv.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{srv.server_port}"


class Client:
    def __init__(self, name):
        self.p = subprocess.Popen([str(BRIDGE), "mcp", "--world", sv.W], stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=subprocess.DEVNULL, text=True, start_new_session=True)
        self.n = 0
        self.rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": name}})

    def rpc(self, method, params=None):
        self.n += 1
        self.p.stdin.write(json.dumps({"jsonrpc": "2.0", "id": self.n, "method": method, "params": params or {}}) + "\n")
        self.p.stdin.flush()
        out = json.loads(self.p.stdout.readline())
        return out.get("result", out)

    def tool(self, tool, **args):
        out = self.rpc("tools/call", {"name": tool, "arguments": args})
        content = out.get("content") or [{}]
        return content[0].get("text", ""), bool(out.get("isError"))

    def close(self):
        try:
            self.p.stdin.close()
            self.p.wait(5)
        except Exception:
            self.p.kill()


def agents(action="state", **f):
    return sv.cmd({"do": "agents", "action": action, **f})


def waited(predicate, within=15):
    until = time.time() + within
    while time.time() < until:
        got = predicate()
        if got:
            return got
        time.sleep(0.3)
    return None


def let_in(client):
    box = {}
    thread = threading.Thread(target=lambda: box.update(out=client.tool("tabs")))
    thread.start()
    waited(lambda: any(s["state"] == "asking" for s in agents().get("sessions", [])))
    agents("allow")
    thread.join(60)


def page_of(text):
    return json.loads(text)["page"] if text.startswith("{") else text.split(" ")[0]


def listed(client):
    return client.tool("files")[0]


def entry(text, did):
    """The line for one download, with its path line if it has one."""
    lines = text.split("\n")
    for i, line in enumerate(lines):
        if line.startswith(did + " "):
            path = lines[i + 1].strip() if i + 1 < len(lines) and lines[i + 1].startswith("   /") else ""
            return line, path
    return "", ""


def main():
    t = sv.T()
    clients = []
    allowed = Path(tempfile.mkdtemp(prefix="agent-files-"))
    try:
        sv.setup(agents=True)
        for key in ("agentUploadFolders",):
            subprocess.run(["defaults", "delete", sv.SUITE, key], stderr=subprocess.DEVNULL)
        sv.launch()
        a = Client("alpha"); clients.append(a)
        t.ok("files is one of the tools", "files" in {x["name"] for x in a.rpc("tools/list")["tools"]})
        let_in(a)
        page = page_of(a.tool("open", url=f"{BASE}/files", look="none")[0])
        out = listed(a)
        t.ok("none yet", "0 downloads" in out and "Moyur Agent" in out, out)

        # ---- an attachment
        a.tool("act", page=page, steps='click "Report"', look="none")
        out = waited(lambda: (lambda o: o if "d1 done" in o else None)(listed(a)))
        line, path = entry(out or "", "d1")
        t.ok("an attachment is downloaded", "report.csv" in line and path.endswith("/Moyur Agent/report.csv"), out)
        home_downloads = str(Path.home() / "Downloads")
        t.ok("…into the test world's folder, never ~/Downloads", path and not path.startswith(home_downloads + "/"), path)
        t.ok("…whole", path and Path(path).read_bytes() == b"name,price\nchai,20\n", path)
        mark = subprocess.run(["xattr", "-p", "com.apple.quarantine", path], capture_output=True, text=True)
        t.ok("…marked as downloaded from the web", mark.returncode == 0 and mark.stdout.strip(), mark.stdout or mark.stderr)
        look, _ = a.tool("look", page=page)
        t.ok("the next look says it once", "download d1 report.csv: done" in look.split("\n")[0], look.split("\n")[0])
        look, _ = a.tool("look", page=page)
        t.ok("…and not again", "download d1" not in look.split("\n")[0], look.split("\n")[0])

        # ---- a link with download, a hidden name, a file the page made
        a.tool("act", page=page, steps='click "Notes"', look="none")
        a.tool("act", page=page, steps='click "Dotted"', look="none")
        a.tool("act", page=page, steps='click "Make one"', look="none")
        out = waited(lambda: (lambda o: o if o.count(" done ") >= 4 else None)(listed(a))) or listed(a)
        names = {entry(out or "", d)[0].split(" ")[2] if entry(out or "", d)[0] else "" for d in ("d2", "d3", "d4")}
        t.ok("a link with download, by its name", "notes.txt" in names, out)
        t.ok("a hidden name is saved unhidden", "profile" in names and ".profile" not in (out or ""), out)
        made = next((entry(out, d)[1] for d in ("d2", "d3", "d4") if "made.txt" in entry(out, d)[0]), "")
        t.ok("a file the page made itself", made and Path(made).read_text() == "hello blob", out)

        # ---- too big
        a.tool("act", page=page, steps='click "Huge"', look="none")
        out = waited(lambda: (lambda o: o if "d5 refused" in o else None)(listed(a)))
        t.ok("a file that says it's over 100 MB is refused", out and "larger than 100 MB" in entry(out, "d5")[0], out)
        a.tool("act", page=page, steps='click "Stream"', look="none")
        out = waited(lambda: (lambda o: o if "d6 refused" in o or "d6 done" in o else None)(listed(a)), 40)
        line, _ = entry(out or "", "d6")
        t.ok("one that grows past it is stopped", "refused" in line and "grew past 100 MB" in line, out)
        folder = Path(entry(out, "d1")[1]).parent
        t.ok("…and its part removed", not any(p.name.startswith("stream") for p in folder.iterdir()), sorted(p.name for p in folder.iterdir()))

        # ---- another session sees none
        b = Client("beta"); clients.append(b)
        let_in(b)
        out = listed(b)
        t.ok("another session sees none of them", "0 downloads" in out, out)

        # ---- save
        report = entry(listed(a), "d1")[1]
        out, err = a.tool("files", id="d1", path=str(allowed / "report.csv"))
        t.ok("save needs a folder the person allowed", err and "no_folders" in out, out)
        subprocess.run(["defaults", "write", sv.SUITE, "agentUploadFolders", "-array", str(allowed)])
        time.sleep(0.5)
        out, err = a.tool("files", id="d1", path=str(allowed / "report.csv"))
        t.ok("…then copies it there", not err and (allowed / "report.csv").read_bytes() == Path(report).read_bytes(), out)
        out, err = a.tool("files", id="d1", path=str(allowed / "report.csv"))
        t.ok("…never over a file", err and "exists" in out, out)
        (allowed / "sub").mkdir()
        out, err = a.tool("files", id="d1", path=str(allowed / "sub"))
        t.ok("…into a folder by its own name", not err and (allowed / "sub" / "report.csv").exists(), out)
        out, err = a.tool("files", id="d1", path=str(Path(tempfile.gettempdir()) / "elsewhere.csv"))
        t.ok("…not outside it", err and "not_allowed_folder" in out, out)
        out, err = a.tool("files", id="d1", path=str(allowed / ".hidden.csv"))
        t.ok("…nor under a hidden name", err and "not_allowed_folder" in out, out)
        out, err = a.tool("files", id="d5", path=str(allowed / "huge.bin"))
        t.ok("…and only a finished one", err and "not_done" in out, out)
        out, err = b.tool("files", id="d1", path=str(allowed / "theirs.csv"))
        t.ok("…and only its own", err and "no_download" in out, out)

        # ---- upload
        look, _ = a.tool("look", page=page)
        field = next((x for x in look.split("\n") if "Your file" in x), "").split(" ")[0]
        out, err = a.tool("act", page=page, steps=[f"upload {field} {allowed / 'report.csv'}"], look="none")
        text, _ = a.tool("read", page=page)
        t.ok("a saved file can be uploaded from there", not err and "chosen report.csv" in text, (out, text[-200:]))
    finally:
        for client in clients:
            client.close()
        subprocess.run(["defaults", "delete", sv.SUITE, "agentUploadFolders"], stderr=subprocess.DEVNULL)
        sv.finish()
        srv.shutdown()
        shutil.rmtree(allowed, ignore_errors=True)
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
