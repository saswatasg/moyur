#!/usr/bin/env python3
"""Moyur's desk, checked in a hidden probe: Todo and Notes in the Dock's
tools, their keys in the menu bar (⌘E, ⌘U, ⌘J, ⇧⌘E), the side panel they
open in, a to-do's day read from its words, and a note kept.

Build first (`./build.sh`), then `python3 Tests/moyur_desk.py`. It uses
split_view.py's harness in a world of its own: started hidden, driven
through ./bench's socket, everything removed afterwards. Todo is the
stand-in list on a test run, never your Reminders.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("bld-desk")


def desk(**f): return sv.cmd({"do": "desk", **f})


def case_tools(t):
    """Todo and Notes are in the ⋮ menu from the start"""
    sv.setup(); sv.launch()
    p = desk()
    items = sv.cmd({"do": "moremenu"})["items"]
    t.ok("Todo and Notes are in the ⋮ menu from the start", any(i.startswith("Todo") for i in items) and "Notes" in items, items)
    t.ok("nothing open yet", p["panel"] == "none" and not p["quickAdding"], p)


def case_keys(t):
    """each key is a menu item, and pressing it does what it says"""
    sv.setup(); sv.launch()
    p = desk(press="u")
    t.ok("⌘U is Todo, in the menu bar", p["item"] == "Todo" and p["took"], p)
    t.ok("…and opens Todo beside the page", p["panel"] == "todo", p)
    p = desk(press="j")
    t.ok("⌘J is Notes and switches the panel to it", p["item"] == "Notes" and p["panel"] == "notes", p)
    p = desk(press="j")
    t.ok("⌘J again closes it", p["panel"] == "none", p)
    p = desk(press="e")
    t.ok("⌘E is New To-do or Note…", p["item"].startswith("New To-do or Note") and p["quickAdding"], p)
    p = desk(press="e")
    t.ok("⌘E again puts the card away", not p["quickAdding"], p)
    p = desk(press="e", mods=["shift"])
    t.ok("⇧⌘E is Clip Selection to a Note", p["item"] == "Clip Selection to a Note", p)


def case_todo(t):
    """a to-do's day comes out of its words"""
    sv.setup(); sv.launch()
    p = desk(todo="Call the bank tomorrow")
    t.ok("added, its day taken from the words",
         any(x["title"] == "Call the bank" and x["due"] == "Tomorrow" for x in p["todos"]), p)
    t.ok("one left", p["left"] == 1, p)
    p = desk(todo="Buy bread")
    t.ok("one without a day comes after one with", [x["title"] for x in p["todos"]] == ["Call the bank", "Buy bread"], p)


def case_notes(t):
    """a note is kept, opened in Notes, and comes back after a relaunch"""
    sv.setup(); sv.launch()
    desk(run="view.notes")
    p = desk(note="Puri trip\npack the camera")
    t.ok("a new note opens for writing", p["editing"] != "" and p["panel"] == "notes", p)
    t.ok("its first line is its title", [n["title"] for n in p["notes"]] == ["Puri trip"], p)
    p = desk(closeNote=True)
    t.ok("back to the list", p["editing"] == "", p)
    sv.quit(); time.sleep(1.0)
    sv.launch()
    p = desk()
    t.ok("kept across a relaunch", [n["title"] for n in p["notes"]] == ["Puri trip"], p)


def main():
    t = sv.T()
    try:
        for case in [case_tools, case_keys, case_todo, case_notes]:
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
