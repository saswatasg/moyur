#!/usr/bin/env python3
"""The open tab stays in sight when the window is made smaller, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/open_tab_in_sight.py`. With
more tabs than the window holds, the one you are on was scrolled to as you
picked it; then the window's corner pulled in hid it: under the sidebar's
foot, or past the end of the row across the top, with nothing to say where
it had gone. Here the last of thirty tabs is open and the window is made
smaller a step at a time, in both layouts. A sidebar you scrolled elsewhere
yourself stays where you left it. And the audit's case: eighteen tabs, from
the top to the side.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("open-in-sight")


def size(w, h, steps=12):
    sv.cmd({"do": "resize", "width": w, "height": h, "steps": steps}); time.sleep(1.2)


def layout(v):
    sv.cmd({"do": "settings", "set": "tabs.layout", "value": v}); time.sleep(1.2)


def inside():
    """Whether the open tab's row lies whole in the sidebar's scroll."""
    c = sv.cmd({"do": "columnscroll"})
    live, room = c.get("live"), c.get("room")
    return bool(c["scrolls"] and live and live[0] >= room[0] - 1 and live[1] <= room[1] + 1), (live, room, c.get("offset"))


def main():
    t = sv.T()
    try:
        sv.setup(sidebar=False); sv.launch(); size(1280, 800, 1)
        ids = [sv.page(f"t{i}") for i in range(18)]
        layout("left")
        ok, why = inside() if sv.cmd({"do": "columnscroll"})["scrolls"] else (True, "all of them fit")
        t.ok("eighteen tabs, from the top to the side: the open one is in sight", ok, why)

        for i in range(18, 30): ids.append(sv.sp("open", url=f"{sv.BASE}/t{i}")["resultID"])
        sv.sp("select", id=ids[-1]); time.sleep(1)
        ok, why = inside()
        t.ok("down the side: the last tab, picked, is in sight", ok, why)
        size(1280, 520)
        ok, why = inside()
        t.ok("down the side: and still is in a shorter window", ok, why)

        # Scrolled elsewhere by hand, it stays there.
        size(1280, 800)
        sv.cmd({"do": "columnscroll", "wheel": -3000}); time.sleep(0.5)
        size(1280, 620)
        c = sv.cmd({"do": "columnscroll"})
        t.ok("a sidebar scrolled elsewhere by hand stays where it was", c["scrolls"] and c["offset"] < 2, c.get("offset"))

        size(1280, 800); layout("top")
        sv.sp("select", id=ids[0]); time.sleep(0.5); sv.sp("select", id=ids[-1]); time.sleep(1.2)
        def shown():
            p = sv.cmd({"do": "probe"}); s = p["joined"]["shape"]
            return p["topRun"]["scrolls"] and len(s) == 5 and s[1] - s[0] > 30, (s, p["topRun"])
        ok, why = shown()
        t.ok("across the top: the last tab, picked, is in sight", ok, why)
        size(820, 800)
        ok, why = shown()
        t.ok("across the top: and still is in a narrower window", ok, why)
    finally:
        sv.finish()
    t.done()
    return 1 if t.failed else 0


if __name__ == "__main__":
    sys.exit(main())
