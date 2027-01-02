#!/usr/bin/env python3
"""Closing tab after tab across the top without moving the pointer, in a
hidden probe.

Build first (`./build.sh debug`), then `python3 Tests/tab_closing_width.py`.
With more tabs than fit at full width, each one closed gives the rest more
room. They don't take it while the pointer is in the row, however slowly the
closing goes (it used to be half a second), so the next cross is always where
the last one was; once the pointer leaves, they do. Closing the last tab has
the ones left grow just enough for the new last cross to be there. The bench's
`rowhand` stands in for the pointer and the press, which a hidden window
never hears.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("tab-closing-width")


def row(**hand):
    return sv.cmd({"do": "rowhand", **hand})["tabs"]


def wide(tab):
    return tab["to"] - tab["from"]


def under(tabs, x):
    """The tab whose cross, a little in from its right edge, is at x."""
    return next((tab for tab in tabs if abs(tab["to"] - x) <= 1), None)


def run(t, what, groups):
    sv.setup(sidebar=False, **{"tabs.groups": groups}); sv.launch()
    try:
        # A window's width of its own, so it's the same on any screen.
        sv.cmd({"do": "windows", "action": "frame", "n": 1, "frame": [80, 80, 1600, 800]})
        for i in range(20):
            sv.sp("open", url=f"{sv.BASE}/t{i}")
        time.sleep(1.0)
        tabs = row(inside=True)
        first = wide(tabs[3])
        t.ok(f"{what}: twenty tabs have given ground", len(tabs) >= 20 and first < 120, (len(tabs), first))

        # Eight, one after another, the pointer still, the slow ones well past half a second.
        x, stayed = tabs[3]["to"], []
        for n in range(8):
            tab = under(tabs, x)
            if tab is None: break
            tabs = row(close=tab["id"], wait=1.4 if n in (2, 5) else 0.7)
            stayed.append(under(tabs, x) is not None)
        t.ok(f"{what}: eight closed, the cross under the pointer every time", stayed == [True] * 8, stayed)
        t.ok(f"{what}: none of the rest has widened", abs(wide(tabs[3]) - first) <= 0.5, (first, wide(tabs[3])))

        tabs = row(inside=False, wait=0.2)
        t.ok(f"{what}: out for a moment, they still hold", abs(wide(tabs[3]) - first) <= 0.5, wide(tabs[3]))
        tabs = row(inside=True, wait=0.8)
        t.ok(f"{what}: and back in, they go on holding", abs(wide(tabs[3]) - first) <= 0.5, wide(tabs[3]))
        tabs = row(inside=False, wait=1.6)
        t.ok(f"{what}: the pointer gone, they take the room", wide(tabs[3]) > first + 10, (first, wide(tabs[3])))

        # The last, and the last again: the row still ends where it did.
        tabs = row(inside=True)
        x, ends = tabs[-1]["to"], []
        while wide(tabs[-1]) < 175 and len(tabs) > 4:
            tabs = row(close=tabs[-1]["id"], wait=0.8)
            ends.append(round(tabs[-1]["to"] - x, 1))
        reached = [end for end in ends[:-1]]
        t.ok(f"{what}: from the end, the new last cross comes under the pointer",
             len(reached) >= 2 and all(abs(end) <= 1 for end in reached), ends)
    finally:
        sv.quit()


def main():
    t = sv.T()
    try:
        run(t, "plain row", False)
        run(t, "groups on", True)
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
