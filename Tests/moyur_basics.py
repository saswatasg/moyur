#!/usr/bin/env python3
"""Moyur's own parts, checked in a hidden probe: the swipes,
the ⋮ menu, focus and its quiet sites, the language, and themes
someone made, shared as text.

Build first (`./build.sh`), then `python3 Tests/moyur_basics.py`. It uses
split_view.py's harness in a world of its own: started hidden, driven
through ./bench's socket, everything removed afterwards.
"""
import json
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("bld-moyur")


def moyur(**f): return sv.cmd({"do": "moyur", **f})
def ui(**f): return sv.cmd({"do": "ui", **f})


def case_gestures(t):
    """two fingers go back and forward; the other swipes are off unless asked"""
    sv.setup(**{"moyur.gestures": False}); sv.launch()
    p = moyur()
    t.ok("the other gestures off by default", p["gestures"] is False, p)
    t.ok("…the swipe back on, as the Mac has it", p["swipesPages"] is True, p)
    sv.quit(); time.sleep(0.5)
    sv.setup(**{"moyur.gestures": True, "swipe.pages": False}); sv.launch()
    p = moyur()
    t.ok("turned on, they stay on after a launch", p["gestures"] is True)
    t.ok("…and a swipe back turned off is never one", p["swipesPages"] is False and p["followsTheMac"] is False, p)


def case_more(t):
    """the ⋮ holds every tool, by the same names in both layouts"""
    sv.setup(sidebar=False); sv.launch(); sv.page("one"); time.sleep(1)
    lists = []
    for side in (False, True):
        ui(sidebar=side); time.sleep(1)
        lists.append([x.split(" (")[0].rstrip("…") for x in sv.cmd({"do": "moremenu"})["items"]])
    t.ok("one menu in both layouts", lists[0] == lists[1], lists)
    want = {"New Private Window", "History", "Bookmarks", "Todo", "Notes", "Focus Timer", "Theme", "Keyboard Shortcuts", "Settings"}
    t.ok("every tool is in it", want <= {x for x in lists[0]}, want - set(lists[0]))


def case_focus(t):
    """a focus session keeps its quiet sites from opening, and says so"""
    sv.setup(); sv.launch()
    p = moyur()
    t.ok("YouTube is quiet by default", "youtube.com" in p["quiet"], p["quiet"])
    moyur(focus=True)
    sv.cmd({"do": "open", "url": "https://www.youtube.com/watch?v=x"}); time.sleep(1.5)
    # The tab keeps the address it was sent to, as WebKit does after a first
    # load is called off, but no page came: it is hollow, and not loading.
    tab = [x for x in sv.cmd({"do": "tabs"})["tabs"] if "youtube.com" in x["url"]]
    t.ok("…so it doesn't open during focus", tab and tab[0]["hollow"] and not tab[0]["loading"], tab)
    t.ok("…and the window says why", "youtube.com" in moyur()["announcement"], moyur()["announcement"])
    moyur(focus=False)
    t.ok("focus stops", moyur()["focus"] is False)


def case_language(t):
    """Moyur's words in every language, a word for every key"""
    sv.setup(); sv.launch()
    p = moyur()
    t.ok("English to begin with", p["language"] == "en" and p["word"] == "Good morning", p)
    t.ok("every language has a word for every key", p["gaps"] == [], p["gaps"])
    ui(language="hi"); time.sleep(0.3)
    t.ok("Hindi", moyur()["word"] == "सुप्रभात", moyur()["word"])
    ui(language="ja"); time.sleep(0.3)
    t.ok("Japanese, one of the twenty added in 0.3.0", moyur()["word"] == "おはようございます", moyur()["word"])
    ui(language="ar"); time.sleep(0.3)
    t.ok("Arabic", moyur()["word"] == "صباح الخير", moyur()["word"])
    ui(language="zh-Hant"); time.sleep(0.3)
    t.ok("Chinese, Traditional (an id with a hyphen)", moyur()["word"] == "早安", moyur()["word"])
    ui(language="ta"); time.sleep(0.3)
    t.ok("Tamil", moyur()["word"] == "காலை வணக்கம்", moyur()["word"])
    sv.quit(); time.sleep(0.5); sv.launch()
    t.ok("kept after a relaunch", moyur()["language"] == "ta")


def case_themes(t):
    """a theme shared as text is kept, worn, and can be deleted"""
    sv.setup(); sv.launch()
    p = moyur()
    t.ok("Moyur's own theme to begin with", p["theme"] == "moyur" and p["custom"] == [], p)
    shared = json.dumps({"moyurTheme": 1, "name": "Sea glass",
                         "light": {"window": "#e3efec", "page": "#f7fbfa", "ink": "#11302b", "accent": "#1f8a78"}})
    p = moyur(**{"theme-add": shared})
    mine = p.get("added")
    t.ok("pasted, it is kept and worn", mine and p["theme"] == mine and p["wearing"] == mine
         and p["custom"][0]["name"] == "Sea glass", p)
    try:
        moyur(**{"theme-add": '{"moyurTheme": 1, "name": "x", "light": {"window": "red"}}'})
        refused = False
    except RuntimeError as error:
        refused = "not a Moyur theme" in str(error)
    t.ok("not a theme: refused", refused)
    sv.quit(); time.sleep(0.5); sv.launch()
    p = moyur()
    t.ok("still there, still worn, after a relaunch", p["theme"] == mine and len(p["custom"]) == 1, p)
    p = moyur(**{"theme-delete": mine})
    t.ok("deleted, and Moyur's own is back on", p["custom"] == [] and p["theme"] == "moyur" and p["wearing"] == "moyur", p)


def main():
    t = sv.T()
    cases = [case_gestures, case_more, case_focus, case_language, case_themes]
    try:
        for case in cases:
            print(case.__doc__)
            try:
                case(t)
            except Exception as error:  # noqa: BLE001
                t.ok(f"{case.__name__} ran", False, repr(error))
            sv.quit(); time.sleep(0.5)
    finally:
        sv.finish()
    t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
