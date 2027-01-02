#!/usr/bin/env python3
"""#1496: ⌘D keeps the page, its card hanging from the star, whatever the
layout; with the tabs folded away there is no star, and a word says so.
Typing in the address, which stands in the star's place, is put away first.

Build first (`./build.sh`), then `python3 Tests/bookmark_hidden_door.py`. It
uses the split suite's harness: started hidden in a world of its own, no
window shown, everything removed afterwards.

The card hangs only from the star (BookmarkDoor): with none, ⌘D set the
dropdown open with no view to show it, so nothing appeared, and the card
came up later, out of nowhere, once the star was back.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("bookmark-hidden-door")
t = sv.T()


def bookmark(typing=False):
    # As in the window in front: Moyur's own keys, then the page's, which
    # hands back what it doesn't use. A hidden app has no window in front, and
    # its menu bar, not filled in again since the page came, took the key.
    until = time.time() + 5
    if typing: sv.cmd({"do": "press", "code": 2, "chars": "d", "mods": ["cmd"]})
    else: sv.cmd({"do": "keyeq", "code": 2, "chars": "d"})
    while time.time() < until and not sv.cmd({"do": "probe"}).get("bookmarkCount"): time.sleep(0.2)
    time.sleep(0.8)


try:
    for where, look, typing in (
            ("sidebar", {"sidebar": True}, False), ("tabs on top", {"sidebar": False}, False),
            ("sidebar, typing", {"sidebar": True}, True), ("tabs on top, typing", {"sidebar": False}, True),
            ("compact sidebar", {"sidebar": True, "address.shown": False}, False),
            ("compact on top", {"sidebar": False, "address.shown": False}, False),
            ("icons", {"sidebar": True, "sidebar.icons": True}, False),
            ("folded", {"sidebar": True, "sidebar.hides": True}, False)):
        sv.setup(**look); sv.launch()
        sv.page("one"); time.sleep(1.5)
        if typing: sv.cmd({"do": "ui", "inline": True}); time.sleep(0.5)
        bookmark(typing)
        p, s = sv.cmd({"do": "probe"}), sv.sp("state")
        t.ok(f"{where}: ⌘D keeps the page", p.get("bookmarkCount") == 1, p.get("bookmarkCount"))
        if where == "folded":
            t.ok(f"{where}: no card left open with nothing to hang from", not p.get("bookmarksOpen"), p)
            t.ok(f"{where}: a word says it was kept", s.get("announced", "").startswith("Bookmarked"), s.get("announced"))
            bookmark()
            t.ok(f"{where}: again, it says it's kept already", sv.sp("state").get("announced") == "Already a bookmark")
        else:
            t.ok(f"{where}: the card hangs from the star", p.get("bookmarksOpen") and p.get("bookmarkCard"), p)
        sv.finish()
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
