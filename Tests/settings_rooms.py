#!/usr/bin/env python3
"""Settings as nine plain pages (Moyur 1.4.1), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/settings_rooms.py`.

- nine pages, in order: Basics, How it looks, Tabs and windows, Browsing
  the web, Privacy and passwords, Sync and backup, Tools, Keyboard and
  mouse, Agents;
- every setting is on one of them, and every group of settings has a place;
- what the menu bar sets (each item with a tick, and each choice in a
  submenu of choices) is in Settings by the same words: Find a setting
  finds it by its menu title.
"""
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("settings-rooms")

ROOMS = ["Basics", "How it looks", "Tabs and windows", "Browsing the web", "Privacy and passwords",
         "Sync and backup", "Tools", "Keyboard and mouse", "Agents"]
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
        t.ok("nine pages, in order", [r["title"] for r in rooms] == ROOMS, [r["title"] for r in rooms])
        parts = {p for r in rooms for p in r["parts"]}
        items = [i for i in s["items"] if not i.get("findOnly")]
        lost = [i["id"] for i in items if i.get("room") not in [r["id"] for r in rooms]]
        t.ok("every setting is on one of them", not lost, lost)
        groups = {i["group"] for i in items}
        homeless = sorted(g for g in groups if g not in parts and f"more.{g}" not in parts and g != "theme")
        t.ok("every group has a place", not homeless, homeless)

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
