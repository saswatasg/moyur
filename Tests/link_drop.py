#!/usr/bin/env python3
"""A link, a bookmark or an address carried to the page's edge opens beside
it, the two as a pair, as a tab carried there does (Moyur 1.5).

Build first (`./build.sh`), then `python3 Tests/link_drop.py`. A hidden
probe in a world of its own, with split_view.py's harness.

- a link let go at the right edge opens on the right, paired; at the left,
  on the left;
- a bookmark of the bar carries its id: its address opens;
- an address carried as text opens;
- in the middle of the page nothing opens beside it (the page takes it);
- a file, or text that isn't an address, never opens beside;
- with Split View off, nothing opens beside.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("link-drop")


def drop(page, carry, url, x):
    return sv.cmd({"do": "split", "action": "linkdrop", "id": page, "carry": carry, "url": url, "x": x})


def fresh():
    """A tab on its own, in front, with no pair."""
    id = sv.page("long")
    time.sleep(0.5)
    return id


def pair_of(state, id):
    return next((p for p in state["splits"] if id in p["tabs"]), None)


def main():
    t = sv.T()
    try:
        sv.setup()
        sv.launch()

        page = fresh()
        right = drop(page, "link", f"{sv.BASE}/tone", 0.97)
        pair = pair_of(right, page)
        t.ok("a link at the right edge is read", right["read"].endswith("/tone"), right)
        t.ok("it opens beside, on the right", right["side"] == "right" and right["beside"] != "", right)
        t.ok("the two are a pair, the page on the left", pair is not None and pair["left"] == page
             and pair["right"] == right["beside"], pair)

        page = fresh()
        left = drop(page, "link", f"{sv.BASE}/tone", 0.02)
        pair = pair_of(left, page)
        t.ok("at the left edge, on the left", left["side"] == "left" and pair is not None
             and pair["right"] == page and pair["left"] == left["beside"], (left, pair))

        page = fresh()
        mark = drop(page, "bookmark", f"{sv.BASE}/tone", 0.97)
        t.ok("a bookmark carries its address", mark["read"].endswith("/tone") and mark["beside"] != "", mark)

        page = fresh()
        text = drop(page, "text", f"{sv.BASE}/tone", 0.97)
        t.ok("an address as text opens", text["read"].endswith("/tone") and text["beside"] != "", text)

        page = fresh()
        middle = drop(page, "link", f"{sv.BASE}/tone", 0.5)
        t.ok("in the middle, nothing beside", middle["side"] == "" and middle["beside"] == "", middle)
        t.ok("and no pair", pair_of(middle, page) is None, middle["splits"])

        file = drop(page, "file", "/tmp/somewhere.html", 0.97)
        t.ok("a file never opens beside", file["read"] == "" and file["beside"] == "", file)
        words = drop(page, "text", "two words", 0.97)
        t.ok("nor text that isn't an address", words["read"] == "" and words["beside"] == "", words)
        script = drop(page, "text", "javascript:alert(1)", 0.97)
        t.ok("nor a script address", script["read"] == "" and script["beside"] == "", script)

        sv.cmd({"do": "split", "action": "enabled", "on": False})
        off = drop(page, "link", f"{sv.BASE}/tone", 0.97)
        t.ok("with Split View off, nothing beside", off["beside"] == "", off)
        sv.cmd({"do": "split", "action": "enabled", "on": True})
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
