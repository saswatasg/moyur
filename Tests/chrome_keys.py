#!/usr/bin/env python3
"""The keys people know from Chrome, in a hidden probe: ⇧⌘B the bookmarks
bar, ⌥⌘← and ⌥⌘→ the tabs either side, ⌘D the star, ⌘S the page saved, and
⌃⌘S the tabs folded away; a key someone set themselves is kept.

Build first (`./build.sh`), then `python3 Tests/chrome_keys.py`. It uses the
split suite's harness: started hidden, no window shown, everything removed
afterwards. ⌘S is read from the ⋮ menu, not pressed: it asks where to save.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("chrome-keys")
t = sv.T()


def press(code, chars, *mods):
    sv.cmd({"do": "press", "code": code, "chars": chars, "mods": list(mods)})


def until(what, want, within=5):
    """`what()` until it is `want`: the page has a key first, and hands it back."""
    end = time.time() + within
    while (got := what()) != want and time.time() < end: time.sleep(0.2)
    return got


def moyur(key): return lambda: sv.cmd({"do": "moyur"})[key]
def front(): return next((x["title"] for x in sv.sp("state")["tabs"] if x["id"] == sv.sp("state")["activeID"]), None)


try:
    for where, side in (("sidebar", True), ("tabs on top", False)):
        sv.setup(sidebar=side); sv.launch()
        for name in ("one", "two", "three"): sv.page(name)
        time.sleep(1.2)
        here = front()
        press(123, "\uf702", "cmd", "opt"); time.sleep(0.8)
        back = front()
        t.ok(f"{where}: ⌥⌘← goes to the tab before", back != here, (here, back))
        press(124, "\uf703", "cmd", "opt")
        t.ok(f"{where}: ⌥⌘→ comes back", until(front, here) == here, front())
        press(11, "B", "cmd", "shift")
        t.ok(f"{where}: ⇧⌘B shows the bookmarks bar", until(moyur("bookmarksBar"), True) is True)
        press(11, "B", "cmd", "shift")
        t.ok(f"{where}: …and hides it", until(moyur("bookmarksBar"), False) is False)
        press(1, "\x13", "cmd", "ctrl")
        t.ok(f"{where}: ⌃⌘S folds the tabs away", until(moyur("folded"), True) is True)
        press(1, "\x13", "cmd", "ctrl")
        t.ok(f"{where}: …and brings them back", until(moyur("folded"), False) is False)
        keys = sv.cmd({"do": "moremenu"})["keys"]
        t.ok(f"{where}: the menu says ⌘S saves, ⌘D bookmarks", keys.get("This Page › Save Page As…") == "⌘S"
             and keys.get("Bookmarks › Bookmark This Page…") == "⌘D", keys)
        sv.quit()
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
