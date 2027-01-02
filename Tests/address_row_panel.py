#!/usr/bin/env python3
"""The address row with the side panel open, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/address_row_panel.py`. With
the tabs along the top, the row under them takes the page's own colour from
one side of the window to the other. With the side panel open it stopped
where the page did, and the buttons at its end stood on the window's ground.

A hidden window (split_view.py's harness) is drawn into a file, never shown,
and the row's colour is read off it at both ends, with the panel closed and
open; nothing on screen or brought forward, everything removed afterwards.
"""
import os
import sys
import tempfile
import time
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("address-row-panel")


def ends(name):
    """The colours of the row just inside the window's two sides, clear of its buttons."""
    path = os.path.join(tempfile.gettempdir(), f"address-row-panel-{name}.png")
    sv.cmd({"do": "picture", "window": 1, "path": path, "page": False, "settle": .5})
    image = Image.open(path).convert("RGB")
    scale = image.width / 1280
    y = round(ROW * scale)
    found = [image.getpixel((round(x * scale), y)) for x in (30, 1280 - 30)]
    os.remove(path)
    return found


def near(a, b):
    return max(abs(x - y) for x, y in zip(a, b)) <= 4


# Down the window: just under the tabs, over the row's own buttons.
ROW = 49


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=False, **{"address.shown": True})
        sv.launch()
        sv.cmd({"do": "windows", "action": "frame", "n": 1, "frame": [60, 60, 1280, 800]})
        sv.sp("open", url=f"{sv.BASE}/plain")
        time.sleep(2)
        left, right = ends("closed")
        t.ok("the row is one colour across the window", near(left, right), (left, right))
        sv.cmd({"do": "ai", "action": "chat", "to": "open"})
        time.sleep(1.2)
        left, right = ends("open")
        t.ok("…and with the side panel open", near(left, right), (left, right))
        t.done()
    finally:
        sv.finish()


if __name__ == "__main__":
    main()
