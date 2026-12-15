#!/usr/bin/env python3
"""The Develop menu, Device Preview's sizes, Settings' nine pages, the
welcome's eight and the hints, in a hidden probe (Moyur 1.5).

Build first (`./build.sh`), then `python3 Tests/final_walk.py`. It runs in a
world of its own with split_view.py's harness: started hidden, everything
removed afterwards.

- the menu bar: a Develop menu with every developer tool on its ⌥⌘ key, and
  none of them left in View; no menu empty;
- the keys, pressed: ⌥⌘U opens the inspector, ⌥⌘E empties the caches,
  ⌥⌘P shows the devices beside the page and hides them, ⇧⌥⌘P closes
  every device;
- a device scaled as a photo is: half size, one step up and down, fit, and
  ⌘+ ⌘− ⌘0 on the device in front, its page the device's size throughout,
  in the page's own window;
- every Settings page, and every card's More, opens;
- every welcome page opens;
- a hint shows when it fits, once, and not at all with the switch off.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("final-walk")

DEVELOP = ["Web Inspector (⌥⌘I)", "JavaScript Console (⌥⌘J)", "Inspect Element (⌥⌘C)", "Page Source (⌥⌘U)",
           "Device Preview (⌥⌘P)", "Close All Devices (⌥⇧⌘P)", "Reload Page From Origin (⌥⌘R)",
           "Empty Caches (⌥⌘E)", "Developer Mode [off] (⌥⇧⌘I)"]
MOVED = ["Web Inspector", "JavaScript Console", "Inspect Element", "Device Preview", "Developer Mode",
         "Reload Page From Origin"]
# Key codes, US layout.
P, U, E, ZERO, EQUAL, MINUS = 35, 32, 14, 29, 24, 27


def press(code, chars, *mods):
    sv.cmd({"do": "press", "code": code, "chars": chars, "mods": list(mods)})
    time.sleep(0.6)


def develop(): return sv.cmd({"do": "develop"})
def devices(): return sv.cmd({"do": "devices", "action": "state"})["devices"]
def device(id): return next(d for d in devices() if d["id"] == id)
def size(id, value): return sv.cmd({"do": "devices", "action": "size", "id": id, "value": value})


def tab(name):
    """A page in a tab of its own, in front."""
    id = sv.cmd({"do": "open", "url": f"{sv.BASE}/{name}"})["id"]
    time.sleep(1)
    sv.cmd({"do": "select", "id": id})
    time.sleep(1)
    return id


def main():
    t = sv.T()
    try:
        sv.setup()
        sv.launch()

        # The menu bar.
        bar = {m["menu"]: m["items"] for m in sv.cmd({"do": "hints"})["menubar"]}
        t.ok("a Develop menu, after History", list(bar).index("Develop") == list(bar).index("History") + 1, list(bar))
        t.ok("every developer tool in it, on its key", bar.get("Develop") == DEVELOP, bar.get("Develop"))
        left = [i for i in bar["View"] if any(i.startswith(m) for m in MOVED)]
        t.ok("none of them still in View", not left, left)
        empty = [f"{m} › {i}" for m, items in bar.items() for i in items if "[empty]" in i and m != "Moyur"]
        t.ok("no menu empty", not empty, empty)

        # The keys, on a page.
        tab("long")
        press(U, "u", "cmd", "opt")
        time.sleep(1.5)
        t.ok("⌥⌘U opens the inspector, at the page's source", develop()["inspectorVisible"], develop())
        sv.cmd({"do": "press", "code": E, "chars": "e", "mods": ["cmd", "opt"]})
        said = []
        for _ in range(15):
            said.append(develop()["announcement"]); time.sleep(0.15)
        t.ok("⌥⌘E empties the caches, and says so", any(x.startswith("Caches emptied") for x in said), set(said))
        press(P, "p", "cmd", "opt")
        time.sleep(1.5)
        t.ok("⌥⌘P shows the devices beside the page", develop()["paneShown"], develop())
        press(P, "p", "cmd", "opt")
        time.sleep(1)
        t.ok("⌥⌘P again hides them", not develop()["paneShown"], develop())
        press(P, "p", "cmd", "opt")
        time.sleep(1.5)

        # A device, scaled. The pane reopens the ones last shown.
        for id in ["iphone-16", "ipad-mini"]:
            if not any(d["id"] == id for d in devices()):
                sv.cmd({"do": "devices", "action": "open", "id": id})
        time.sleep(3)
        first = device("iphone-16")
        t.ok("the device's page is its size", first["w"] == 393, first)
        t.ok("every device in the page's own window", all(d["inHost"] and not d["poppedOut"] for d in devices()), devices())
        half = size("iphone-16", "0.5")
        t.ok("half size", abs(half["scale"] - 0.5) < 0.001 and half["pageWhole"], half)
        t.ok("half size: the page the device's size still", device("iphone-16")["w"] == 393, device("iphone-16"))
        up = size("iphone-16", "bigger")
        t.ok("one step bigger: 67%", abs(up["scale"] - 0.67) < 0.001, up)
        down = size("iphone-16", "smaller")
        t.ok("one step smaller: back to 50%", abs(down["scale"] - 0.5) < 0.001, down)
        fit = size("iphone-16", "fit")
        t.ok("fit to the screen", device("iphone-16")["fitted"] and fit["pageWhole"], fit)
        t.ok("no smaller than a fifth", abs(size("iphone-16", "0.01")["scale"] - 0.2) < 0.001)
        t.ok("no bigger than twice", abs(size("iphone-16", "9")["scale"] - 2) < 0.001)
        size("iphone-16", "1")

        front = sv.cmd({"do": "devices", "action": "front", "id": "iphone-16"})
        t.ok("the device in front", front["key"] == "iphone-16", front)
        press(EQUAL, "+", "cmd", "shift")
        bigger = device("iphone-16")["scale"]
        t.ok("⌘+ on the device in front scales it up", bigger > 1.001, bigger)
        press(MINUS, "-", "cmd")
        press(MINUS, "-", "cmd")
        smaller = device("iphone-16")["scale"]
        t.ok("⌘− scales it down", smaller < 0.999, smaller)
        press(ZERO, "0", "cmd")
        t.ok("⌘0 is actual size", abs(device("iphone-16")["scale"] - 1) < 0.001, device("iphone-16"))
        t.ok("the other device kept its size", device("ipad-mini")["fitted"], device("ipad-mini"))
        t.ok("the page in the device still the device's size", device("iphone-16")["w"] == 393, device("iphone-16"))

        press(P, "p", "cmd", "shift", "opt")
        time.sleep(1)
        t.ok("⇧⌥⌘P closes every device", develop()["devices"] == [] and not develop()["paneShown"], develop())

        # Settings: every page, and every card's More.
        rooms = sv.cmd({"do": "settings"})["rooms"]
        t.ok("nine pages", len(rooms) == 9, [r["title"] for r in rooms])
        # A page is asked for by its section's name: Look's is "appearance".
        home = {"look": "appearance"}
        failed = []
        for room in rooms:
            page_name = home.get(room["id"], room["id"])
            for part in room["parts"]:
                try:
                    sv.cmd({"do": "ui", "settingstab": f"{page_name}/{part}+"})
                    time.sleep(0.15)
                    landed = sv.cmd({"do": "settings"})["settingsPage"]
                    if landed != page_name:
                        failed.append(f"{room['id']}/{part}: landed on {landed}")
                except RuntimeError as e:
                    failed.append(f"{room['id']}/{part}: {e}")
        t.ok("every page and every card's More opens there", not failed, failed)
        t.ok("still answering after them all", "rooms" in sv.cmd({"do": "settings"}))
        sv.cmd({"do": "ui", "settings": False})

        # The welcome, page by page.
        shown = []
        for n in range(8):
            sv.cmd({"do": "ui", "welcomepage": str(n)})
            time.sleep(1.6)
            shown.append(sv.cmd({"do": "icloud"}).get("welcoming"))
        t.ok("every welcome page opens", all(shown), shown)
        sv.cmd({"do": "ui", "welcome": False})

        # Hints.
        tab("twin")
        tab("twin")
        h = sv.cmd({"do": "hints", "reset": True})
        t.ok("a hint when it fits: two tabs on one page", h["shown"] == "duplicates", h)
        t.ok("never the same one twice", sv.cmd({"do": "hints"})["shown"] != "duplicates")
        sv.cmd({"do": "settings", "set": "hints.on", "value": False})
        off = sv.cmd({"do": "hints", "reset": True})
        t.ok("none with the switch off", off["shown"] == "" and off["on"] is False, off)
        sv.cmd({"do": "settings", "set": "hints.on", "value": True})
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
