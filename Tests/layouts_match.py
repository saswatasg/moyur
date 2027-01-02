#!/usr/bin/env python3
"""Tabs across the top and tabs down the side are one browser, in a hidden
probe: the same controls, by the same names, in the same order.

Build first (`./build.sh`), then `python3 Tests/layouts_match.py`. One full
window (a square pin, a folder with a folder in it, a group, a pair, loose
tabs) is switched between the two and read as VoiceOver finds it. Nothing is
shown.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("layouts-match")
t = sv.T()

# The same few, in this order; every tool is behind the last.
DOORS = ["Ask Moyur", "Downloads", "More"]
STAR = "Bookmark This Page"


def pf(**f): return sv.cmd({"do": "pinfolder", **f})
def ui(**f): return sv.cmd({"do": "ui", **f})


def controls():
    found = sv.cmd({"do": "ai", "action": "chat", "to": "names"})["names"]
    return [x for x in found if x["kind"] == "AXButton" and x["w"] > 1]


def names(found): return [x["name"] for x in found]


def both(**set):
    """The controls in each layout, top first."""
    out = []
    for side in (False, True):
        ui(sidebar=side, **set); time.sleep(1.2)
        out.append(controls())
    return out


try:
    sv.setup(sidebar=False, **{"tabs.groups": True}); sv.launch()
    square, a, b, g, l, r, z = [sv.page(x) for x in ("square", "inwork", "indocs", "ingroup", "left", "right", "loose")]
    sv.cmd({"do": "windows", "action": "frame", "n": 1, "frame": [80, 80, 1400, 900]})
    pf(action="on")
    for id in (a, b): pf(action="pin", id=id)
    pf(action="new", name="Work", id=a)
    pf(action="new", name="Docs", **{"in": "Work"})
    pf(action="move", id=b, folder="Docs")
    sv.cmd({"do": "group", "id": g, "new": True, "name": "Birds"})
    sv.sp("select", id=l); sv.sp("pair", id=r, **{"with": l}, side="right")
    sv.sp("select", id=z); time.sleep(0.8)

    top, side = both()
    print("  top: ", names(top)); print("  side:", names(side))
    inside = {"inwork", "indocs", "Docs"}  # in the folder's list across the top
    t.ok("every control across the top is down the side", not set(names(top)) - set(names(side)), set(names(top)) - set(names(side)))
    t.ok("and the other way round, a folder's own in its list", set(names(side)) - set(names(top)) == inside, set(names(side)) - set(names(top)))
    t.ok("nothing without a name, or named for its picture", all(x["name"].strip() and x["name"] not in ("Edit", "Add", "Arrow Down Circle") for x in top + side))
    for name in ["New Tab", *DOORS, STAR, "Work", "Birds", "Hide Tabs", "Back", "Forward", "Reload"]:
        t.ok(f"{name} in both", name in names(top) and name in names(side))
    pages = [n for n in names(top) if n in ("square", "ingroup", "left", "right", "loose", "Work", "Birds")]
    t.ok("pins, folders, groups and tabs in one order", pages == [n for n in names(side) if n in pages], (pages, names(side)))
    # The same hint and key on each.
    said = [{x["name"]: x["help"] for x in found if x["name"] in ("Back", "Forward", "Reload", STAR, *DOORS, "Hide Tabs", "Work", "Birds")} for found in (top, side)]
    t.ok("each says the same thing", said[0] == said[1], said)
    for found, where in ((top, "across the top"), (side, "down the side")):
        row = [x for x in found if x["name"] in DOORS]
        t.ok(f"{where}: Ask Moyur, Downloads, then ⋮, in one row", [x["name"] for x in sorted(row, key=lambda x: x["x"])] == DOORS
             and len({x["y"] for x in row}) == 1, row)

    # The open tab in a folder: its button is the open one, in both.
    sv.sp("select", id=b); time.sleep(0.6)
    ui(sidebar=False); time.sleep(1)
    j = sv.cmd({"do": "probe"})["joined"]
    work = next(x for x in controls() if x["name"] == "Work")
    t.ok("open in a folder: the folder's button joins the page", len(j["shape"]) == 5
         and abs(j["shape"][0] - work["x"]) < 3 and abs(j["shape"][1] - work["x"] - work["w"]) < 3, (j["shape"], work))
    sv.cmd({"do": "ai", "action": "chat", "to": "press", "text": "Work"}); time.sleep(0.8)
    t.ok("pressed, it opens its list", pf(action="state").get("openTop") == "Work", pf(action="state").get("openTop"))
    lines = pf(action="state").get("topLines")
    t.ok("the list: the folder inside, its tab, then the other", [x[2] for x in lines or []] == ["Docs", "indocs", "inwork"], lines)
    sv.sp("select", id=z); time.sleep(0.8)
    t.ok("another tab picked: the list is away", pf(action="state").get("openTop") is None)

    # Ask Moyur taken out goes from both.
    hid = both(hidesAsk=True)
    t.ok("Ask Moyur hidden in both", all("Ask Moyur" not in names(x) for x in hid), [names(x) for x in hid])
    ui(hidesAsk=False)
    n = sv.cmd({"do": "private", "action": "open"})["n"]
    sv.cmd({"do": "windows", "action": "frame", "n": n, "frame": [80, 80, 1400, 900]})
    own = []
    for look in ({"sidebar": False}, {"sidebar": True}, {"sidebar": True, "iconcolumn": True}):
        ui(**look); time.sleep(1.2)
        own.append(sorted({x["name"] for x in sv.cmd({"do": "ai", "action": "chat", "to": "names", "window": n})["names"]
                           if x["kind"] == "AXButton" and x["w"] > 1}))
    print("  private:", own)
    # The column of icons has no room for names or Hide Tabs, here as anywhere.
    t.ok("the private window has the same buttons in both", own[0] == own[1], own)
    t.ok("…and as icons, with none of the pinned folders", not {"Work", "Docs"} & set(own[0] + own[1] + own[2])
         and {"Private", "More"} <= set(own[2]), own[2])
    t.ok("…its own and the ⋮, no AI", {"Private", "More", "New Tab"} <= set(own[0])
         and "Ask Moyur" not in own[0], own[0])
    ui(iconcolumn=False)
    sv.cmd({"do": "windows", "action": "close", "n": n}); time.sleep(0.6)
    back = both()
    t.ok("and back as it was", names(back[0]) == names(top) and names(back[1]) == names(side), [names(x) for x in back])
finally:
    sv.finish()
t.done()
sys.exit(1 if t.failed else 0)
