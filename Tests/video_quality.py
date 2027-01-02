"""The site card says what a video is really playing at (VideoQuality.swift).

Build first (`./build.sh debug`), then `python3 Tests/video_quality.py`.
A short clip of each size is made here and played; the words for a protected
film with a small screen connected are asked for by their numbers, as no test
can play one.
"""
import http.server
import os
import re
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("video-quality")
CLIP = b""


class Site(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        body, kind = (CLIP, "video/mp4") if self.path.endswith("mp4") else (
            b"<title>Film</title><video id=v muted playsinline loop autoplay width=600 src=clip.mp4></video>", "text/html")
        total, asked = len(body), re.match(r"bytes=(\d+)-(\d*)", self.headers.get("Range") or "")
        a = int(asked[1]) if asked else 0
        b = min(int(asked[2] or total - 1), total - 1) if asked else total - 1
        self.send_response(206 if asked else 200)
        self.send_header("Content-Type", kind)
        self.send_header("Accept-Ranges", "bytes")
        if asked: self.send_header("Content-Range", f"bytes {a}-{b}/{total}")
        self.send_header("Content-Length", str(b - a + 1))
        self.end_headers()
        try: self.wfile.write(body[a:b + 1])
        except OSError: pass

    def log_message(self, *a): pass


def site(**f): return sv.cmd({"do": "site", **f})


def main():
    global CLIP
    t = sv.T()
    with tempfile.TemporaryDirectory() as folder:
        clip = os.path.join(folder, "clip.mp4")
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=3840x2160:rate=30", "-t", "2",
                        "-c:v", "hevc_videotoolbox", "-b:v", "8M", "-tag:v", "hvc1", "-pix_fmt", "yuv420p",
                        "-movflags", "+faststart", clip], check=True)
        CLIP = Path(clip).read_bytes()
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Site)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            sv.setup(); sv.launch()
            tab = sv.sp("open", url=f"http://localhost:{server.server_address[1]}/film")["resultID"]
            sv.sp("select", id=tab)
            size = None
            for _ in range(40):
                size = sv.cmd({"do": "eval", "id": tab, "js": "window.v ? v.videoWidth : 0"}).get("value")
                if size: break
                time.sleep(0.25)
            t.ok("a 4K clip is decoded at 4K", size == 3840, size)
            name = lambda *video: site(video=list(video))["line"]
            t.ok("4K by name", name(3840, 2160, 9, 0, 0) == "4K (3840 × 2160)", name(3840, 2160, 9, 0, 0))
            t.ok("a wide film goes by its width", name(3840, 1600, 9, 0, 0).startswith("4K") and name(1920, 800, 9, 0, 0).startswith("1080p"))
            t.ok("small sizes too", [name(1280, 720, 9, 0, 0)[:4], name(854, 480, 9, 0, 0)[:4]] == ["720p", "480p"])
            t.ok("no picture, no line", name(0, 0, 0, 0, 0) == "")
            why = lambda small, *video: site(small=small, video=list(video))["why"]
            t.ok("a protected film under 4K, two small screens: says so", "2 connected screens" in why(2, 1280, 720, 900, 0, 1), why(2, 1280, 720, 900, 0, 1))
            t.ok("…not with every screen 4K", why(0, 1280, 720, 900, 0, 1) == "")
            t.ok("…nor for a film already at 4K", why(2, 3840, 2160, 900, 0, 1) == "")
            t.ok("…nor for a video nobody protects", why(2, 1280, 720, 900, 0, 0) == "")
            t.ok("many frames dropped: says so", "dropping" in why(0, 3840, 2160, 900, 90, 0))
            t.ok("a few aren't worth a word", why(0, 3840, 2160, 900, 9, 0) == "")
            if len(sys.argv) > 1:
                print(site(small=-1, path=sys.argv[1]))
        finally:
            sv.finish()
            server.shutdown()
    t.done()


if __name__ == "__main__":
    main()
