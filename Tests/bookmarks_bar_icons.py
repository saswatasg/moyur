#!/usr/bin/env python3
"""The bookmarks bar's items, named and renamed to nothing, in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/bookmarks_bar_icons.py`.
It uses the split suite's harness: started hidden in a world of its own, no
window shown or brought forward, everything removed afterwards. The window
is sized while hidden (bench `bar` width), on no screen. With PICTURES=dir,
a PNG of the bar, and of it overflowing, is left there.

Every bookmark shows its name; one renamed to nothing is its icon alone, in
a square as tall as the bar's others, its address on hover. The » takes
exactly what the row has no room for. (Icons only for every bookmark, idea
980, went with 1.7.2: it had no setting since 2026-12-12.)
"""
import json
import os
import sys
import uuid
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("bookmarks-bar-icons")
PICTURES = os.environ.get("PICTURES")


def mark(title, url):
    return {"id": str(uuid.uuid4()).upper(), "title": title, "url": url}


def folder(title, children):
    return {"id": str(uuid.uuid4()).upper(), "title": title, "children": children}


def world(roots):
    os.makedirs(sv.SUPPORT, exist_ok=True)
    json.dump(roots, open(f"{sv.SUPPORT}/bookmarks.json", "w"))


def bar(**f):
    if PICTURES and "shot" in f:
        f["path"] = f"{PICTURES}/bar-{f.pop('shot')}.png"
    f.pop("shot", None)
    return sv.cmd({"do": "bar", **f})


def main():
    t = sv.T()
    try:
        few = [folder("Work", [mark("Inside", f"{sv.BASE}/in")]),
               mark("Alpha site", f"{sv.BASE}/a"),
               mark("", f"{sv.BASE}/unnamed"),
               mark("Beta site with a longer name", "http://localhost:1/b"),
               folder("Reading", [mark("R1", f"{sv.BASE}/r1")])]
        sv.setup(sidebar=False, **{"bookmarks.bar": True})
        world(few)
        sv.launch()

        off = bar(width=1100, shot="off")
        w = [f[2] for f in off["frames"]]
        t.ok("named bookmarks show their names (wider than a square)", w[1] > 40 and w[3] > 40, w)
        t.ok("one renamed to nothing is its icon alone (idea 334)", abs(w[2] - 22) < 0.5, w)
        t.ok("folders keep their names", w[0] > 40 and w[4] > 40, w)
        t.ok("tooltips are addresses", off["tips"][1].endswith("/a") and off["tips"][2].endswith("/unnamed") and off["tips"][0] == "Work", off["tips"])
        t.ok("only the unnamed one is bare", off["bare"] == [False, False, True, False, False], off["bare"])
        t.ok("nothing goes to the » with room for all", off["hidden"] == [], off)
        t.ok("the bar picture was taken", not PICTURES or off["saved"], off.get("saved"))
        sv.quit()

        # Overflow with the narrower items: 80 bookmarks and a folder.
        many = [mark(f"Bookmark number {i}", f"{sv.BASE}/m{i}") for i in range(80)]
        many.insert(40, folder("Deep", [mark("Deep 1", f"{sv.BASE}/deep1")]))
        sv.setup(sidebar=False, **{"bookmarks.bar": True})
        world(many)
        sv.launch()
        b = bar(width=900, shot="overflow")
        roots, hidden, frames = b["roots"], b["hidden"], b["frames"]
        k = len(roots) - len(hidden)
        t.ok("eighty-one at 900 points: some go to the »", 0 < len(hidden) < len(roots), (k, len(roots)))
        t.ok("the » holds exactly the last ones, in order", hidden == roots[k:], (roots[k:k + 3], hidden[:3]))
        t.ok("the last one shown ends before the »", frames[k - 1][0] + frames[k - 1][2] <= 900 - 10 - 26 + 0.5, frames[k - 1])
        t.ok("the next one wouldn't have fitted", frames[k][0] + frames[k][2] > 900 - 10 - 26, frames[k])
        top = [m["title"] for m in b["menu"] if m["depth"] == 0]
        t.ok("the » menu lists the hidden ones by name", top == hidden, (top[:3], hidden[:3]))
        p = bar(pick=hidden[-1])
        t.ok("a bookmark picked from the » opens", p["active"].endswith("/m79"), p["active"])
    finally:
        t.done(); sv.finish()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
