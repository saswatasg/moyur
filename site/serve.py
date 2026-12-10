#!/usr/bin/env python3
"""Serves site/public on this Mac as Vercel will: /releases is releases.html,
and a page that isn't there is 404.html. POST /api/feedback runs the real
function through try_feedback.js, which sends nothing anywhere;
POST /api/checkout answers as the site does before Paddle is set up.

    python3 site/serve.py [port]      # default 8642
"""
import http.server
import json
import subprocess
import sys
from urllib.parse import parse_qsl
from pathlib import Path

PUBLIC = Path(__file__).resolve().parent / "public"


class Pages(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(PUBLIC), **kwargs)

    def send_head(self):
        path = self.path.split("?", 1)[0].split("#", 1)[0]
        if path != "/" and not Path(path).suffix and (PUBLIC / (path.lstrip("/") + ".html")).is_file():
            self.path = path + ".html"
        elif path != "/" and not (PUBLIC / path.lstrip("/")).exists():
            self.send_response(404)
            body = (PUBLIC / "404.html").read_bytes()
            self.send_header("Content-Type", "text/html; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
            return None
        return super().send_head()

    def do_POST(self):
        if self.path.split("?", 1)[0] == "/api/checkout":
            # Paddle isn't reached from this Mac: answer as the site does
            # before its Paddle settings are in.
            data = b'{"ok": false, "error": "off"}'
            self.send_response(503)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
            return
        if self.path.split("?", 1)[0] != "/api/feedback":
            self.send_error(404)
            return
        raw = self.rfile.read(int(self.headers.get("Content-Length") or 0)).decode("utf-8", "replace")
        kind = self.headers.get("Content-Type", "")
        body = json.loads(raw or "{}") if "json" in kind else dict(parse_qsl(raw))
        request = {"method": "POST", "body": body,
                   "headers": {k.lower(): v for k, v in self.headers.items() if k.lower() in ("accept", "origin")}}
        request["headers"].pop("origin", None)  # this Mac's own address isn't the site's
        ran = subprocess.run(["node", str(Path(__file__).resolve().parent / "try_feedback.js"), json.dumps(request)],
                             capture_output=True, text=True, timeout=20)
        out = json.loads(ran.stdout)
        print("feedback would send:", json.dumps(out["relayed"] and out["relayed"]["fields"], ensure_ascii=False), file=sys.stderr)
        self.send_response(out["status"])
        for name, value in out["headers"].items():
            self.send_header(name, value)
        data = json.dumps(out["body"]).encode() if out["body"] is not None else b""
        if data:
            self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


if __name__ == "__main__":
    port = int(sys.argv[1]) if len(sys.argv) > 1 else 8642
    http.server.ThreadingHTTPServer(("127.0.0.1", port), Pages).serve_forever()
