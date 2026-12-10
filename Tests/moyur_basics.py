#!/usr/bin/env python3
"""Moyur's own parts, checked in a hidden probe: gestures off unless asked,
the lean-to-loaded dial, focus and its quiet sites, the language, and themes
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
    """swipes and the window's edge are off unless turned on"""
    sv.setup(**{"moyur.gestures": False}); sv.launch()
    p = moyur()
    t.ok("gestures off by default", p["gestures"] is False, p)
    t.ok("…so a sideways scroll is never a swipe back", p["followsTheMac"] is False, p)
    sv.quit(); time.sleep(0.5)
    sv.setup(**{"moyur.gestures": True}); sv.launch()
    t.ok("turned on, they stay on after a launch", moyur()["gestures"] is True)


def case_dial(t):
    """each stop of the dial sets the tools, their place, the bar and the fold"""
    sv.setup(); sv.launch()
    ui(sidebar=True, side="left")
    ui(dial="page"); time.sleep(1.2)
    p = moyur()
    t.ok("Just the Page folds the tabs away", p["folded"] and p["stop"] == "page", p)
    ui(dial="calm"); time.sleep(1.2)
    p = moyur()
    t.ok("Calm brings them back, four tools with the tabs",
         not p["folded"] and p["position"] == "tabs" and set(p["tools"]) == {"history", "focus", "theme", "shortcuts"}, p)
    ui(dial="balanced"); time.sleep(0.5)
    p = moyur()
    t.ok("Balanced adds reading and read aloud", {"reader", "readAloud"} <= set(p["tools"]), p)
    ui(dial="power"); time.sleep(0.5)
    p = moyur()
    # Every tool includes the VPN (0.3.0), shown once a configuration is
    # brought in (DockStore.Tool.offered); there is none here.
    t.ok("Power: every tool, a Dock away from the column, the bookmarks bar",
         len(p["tools"]) == 10 and {"todo", "notes", "vpn"} <= set(p["tools"]) and p["position"] == "right" and p["bookmarksBar"] and not p["labels"], p)
    ui(dial="everything"); time.sleep(0.5)
    p = moyur()
    t.ok("Everything: the same, with names", p["labels"] and p["position"] == "right", p)
    ui(side="right"); time.sleep(0.5)
    p = moyur()
    t.ok("a Dock on the column's own side goes in with the tabs", p["placement"] == "tabs", p)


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
    cases = [case_gestures, case_dial, case_focus, case_language, case_themes]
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
