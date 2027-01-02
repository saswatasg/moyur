#!/usr/bin/env python3
"""Settings as fifteen plain pages (Moyur 1.9), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/settings_rooms.py`.

- fifteen pages, in order, each with its small pages behind a ›;
- every setting is on one of them, or on a small page behind one;
- Back from a small page is its page, and from there where you came from;
- what the menu bar sets (each item with a tick, and each choice in a
  submenu of choices) is in Settings by the same words: Find a setting
  finds it by its menu title.
"""
import re
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("settings-rooms")

ROOMS = ["You and Moyur", "Passwords and autofill", "Privacy and security", "Appearance", "Search",
         "Tabs and startup", "Performance", "AI and agents", "Downloads", "Languages and typing",
         "Pages and video", "Keyboard and mouse", "Extensions", "Advanced", "About Moyur"]
# Ticks that are not settings: which window, tab, space or profile is in
# front, and lists of what is open.
NOT_SETTINGS = re.compile(r"^(Window|History|Bookmarks|Spaces|Profiles|Tab) › |› (Window|Spaces?|Profiles?) › ")
# Beside them, items that do something once rather than set anything: a
# panel opened, a check run, a page of choices.
ACTIONS = re.compile(r"› (Show (Substitutions|Spelling and Grammar)|Check Document Now|Make Your Own Theme|More Themes|Customise|Customize|Edit )")


def main():
    t = sv.T()
    try:
        sv.setup()
        sv.launch()
        s = sv.cmd({"do": "settings"})
        rooms = s["rooms"]
        t.ok("fifteen pages, in order", [r["title"] for r in rooms] == ROOMS, [r["title"] for r in rooms])
        paths = {r["id"] for r in rooms} | {f"{r['id']}/{x}" for r in rooms for x in r["subs"]}
        items = [i for i in s["items"] if not i.get("findOnly")]
        lost = [i["id"] for i in items if i.get("place") not in paths]
        t.ok("every setting is on one of them", not lost, lost)
        crowded = {r["id"]: n for r in rooms if (n := sum(i["place"] == r["id"] for i in items) + len(r["subs"])) > 13}
        t.ok("no page is a wall of rows", not crowded, crowded)

        # A small page is a step in: Back is its page, never the web page
        # or the page before.
        def here(): return next((x["internal"] for x in sv.sp("state")["tabs"] if x["internal"].startswith("moyur://settings")), None)
        sv.cmd({"do": "ui", "show": "moyur://settings/privacy"}); time.sleep(0.8)
        sv.cmd({"do": "ui", "show": "moyur://settings/privacy/permissions"}); time.sleep(0.8)
        t.ok("a small page has an address of its own", here() == "moyur://settings/privacy/permissions", here())
        sv.cmd({"do": "ui", "show": "moyur://settings/look"}); time.sleep(0.6)
        sv.cmd({"do": "ui", "settingsgo": "look/window"}); time.sleep(0.6)
        t.ok("a row with a › goes in", here() == "moyur://settings/look/window", here())
        tab = next(x for x in sv.sp("state")["tabs"] if x["internal"].startswith("moyur://settings"))
        t.ok("…with a step back", tab["canBack"], tab)
        sv.cmd({"do": "press", "code": 33, "chars": "[", "mods": ["cmd"]}); time.sleep(0.8)
        now = sv.cmd({"do": "settings"})["settingsPage"]
        t.ok("Back is its page, and Settings follows", (here(), now) == ("moyur://settings/look", "look"), (here(), now))
        for old, new in {"appearance": "look", "tools": "look/buttons", "shortcuts": "keyboard/shortcuts", "agents": "ai/agents"}.items():
            sv.cmd({"do": "ui", "show": f"moyur://settings/{old}"}); time.sleep(0.5)
            now = sv.cmd({"do": "settings"})["settingsPage"]
            t.ok(f"moyur://settings/{old} still opens, at {new}", now == new, now)

        m = sv.cmd({"do": "menus", "ticks": True})
        ticks = [x for x in m["ticks"] + m["besides"] if not NOT_SETTINGS.search(x) and not ACTIONS.search(x)]
        print("   set from the menu bar:", ticks)
        missing = []
        for path in ticks:
            # A theme's item reads "Name · what it is": the name is what Settings has.
            # A language's item starts with an invisible left-to-right mark.
            title = path.split(" › ")[-1].split(" · ")[0].rstrip("…").strip("\u200e\u200f")
            found = sv.cmd({"do": "settings", "find": title}).get("found", [])
            if not found:
                missing.append(path)
        t.ok("what the menu bar sets is in Settings by its name", not missing, missing)
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
