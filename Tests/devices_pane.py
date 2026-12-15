#!/usr/bin/env python3
"""Device Preview in the window (Moyur 1.5), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/devices_pane.py`. It runs in
a world of its own with split_view.py's harness: started hidden, everything
removed afterwards.

- ⌥⌘P shows the pane beside the page in the same window, with the device
  it had; again, and it goes; again, and the same devices come back;
- the devices share the pane's room, each page its device's size;
- a device playing a sound and closed goes quiet at once, and so do the
  devices of a pane put away;
- a device's inspector docks along the bottom of the pane, in the window,
  the page left whole; one device's at a time;
- a tab's inspector docks in its window too;
- a device scales as a photo does, within half size and twice; Smallest,
  Fit and 100% under it; fitting an iPad into a narrow pane stops at half
  size, the pane scrolling to the rest;
- a device popped out has a window of its own that stays with the
  browser's (a child of it, in its full screen), and so does its
  inspector's; put back, it is in the pane again;
- another tab in front: the devices follow it;
- ⇧⌥⌘P closes every device and the pane.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("devices-pane")
P, I, EQUAL, MINUS, ZERO = 35, 34, 24, 27, 29


def press(code, chars, *mods):
    sv.cmd({"do": "press", "code": code, "chars": chars, "mods": list(mods)})
    time.sleep(0.8)


def develop(): return sv.cmd({"do": "develop"})
def state(): return sv.cmd({"do": "devices", "action": "state"})
def devices(): return state()["devices"]
def device(id): return next(d for d in devices() if d["id"] == id)
def act(action, id=None, **more):
    request = {"do": "devices", "action": action, **more}
    if id: request["id"] = id
    return sv.cmd(request)


def tab(name):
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
        tab("tone")

        # The pane.
        press(P, "p", "cmd", "opt")
        time.sleep(2.5)
        s = state()
        t.ok("⌥⌘P shows the pane in this window", s["paneShown"], s)
        t.ok("with a device in it", [d["id"] for d in s["devices"]] == ["iphone-16"], s)
        first = device("iphone-16")
        t.ok("in the browser's own window, not one of its own", first["inHost"] and not first["poppedOut"], first)
        t.ok("its page the device's size", first["w"] == 393, first)
        press(P, "p", "cmd", "opt")
        t.ok("⌥⌘P again puts it away", not state()["paneShown"] and devices() == [], state())
        press(P, "p", "cmd", "opt")
        time.sleep(2)
        t.ok("and again brings the same device back", [d["id"] for d in devices()] == ["iphone-16"], devices())
        act("open", "ipad-mini")
        time.sleep(2.5)
        both = devices()
        width = state()["paneWidth"]
        t.ok("two devices share the pane's room", all(abs(d["room"][0] - both[0]["room"][0]) < 1 for d in both)
             and both[0]["room"][0] <= width / 2 + 1, both)
        t.ok("each page its device's size", device("iphone-16")["w"] == 393 and device("ipad-mini")["w"] == 744, both)

        # Sound, and closing.
        heard = act("audio", "iphone-16")
        t.ok("a device plays a sound", heard["playing"], heard)
        act("open", "iphone-16")  # its ✕: open again closes it
        time.sleep(1.5)
        quiet = act("closed")
        t.ok("closed, the device goes quiet at once", quiet["playing"] == 0, quiet)
        t.ok("only the other device left", [d["id"] for d in devices()] == ["ipad-mini"], devices())
        heard = act("audio", "ipad-mini")
        t.ok("the other plays", heard["playing"], heard)
        press(P, "p", "cmd", "opt")
        time.sleep(1.5)
        quiet = act("closed")
        t.ok("the pane put away: its devices quiet too", quiet["playing"] == 0, quiet)
        press(P, "p", "cmd", "opt")
        time.sleep(2.5)
        t.ok("and back with the device it had", [d["id"] for d in devices()] == ["ipad-mini"], devices())
        act("open", "iphone-16")
        time.sleep(2.5)

        # The inspector, docked, even from a pane left narrow.
        sv.cmd({"do": "devices", "action": "width", "value": 320})
        look = act("inspect", "iphone-16")
        t.ok("a device's inspector opens", look["visible"], look)
        t.ok("docked in the pane, in the same window", look["docked"] and not look["inspectorWindow"], look)
        t.ok("along the bottom, with room", look["dockHeight"] > 100, look)
        t.ok("leaving most of the pane to the devices",
             look["dockHeight"] <= max(250, look["dockTall"] * 0.4) + 1, look)
        t.ok("the device's page whole beside it", look["pageWhole"], look)
        other = act("inspect", "ipad-mini")
        t.ok("another device's docks in its place", other["visible"] and other["docked"], other)
        gone = act("inspect", "iphone-16", console=True)
        t.ok("one at a time: the first's could come back", gone["visible"], gone)
        act("inspect", "iphone-16")
        time.sleep(1)

        press(I, "i", "cmd", "opt")
        time.sleep(2)
        d = develop()
        t.ok("⌥⌘I on the tab: its inspector", d["inspectorVisible"], d)
        t.ok("docked in the tab's window", d["inspectorDocked"], d)
        press(I, "i", "cmd", "opt")

        # Scaling.
        def size(value): return act("size", "iphone-16", value=value)
        half = size("0.5")
        t.ok("half size, the page whole", abs(half["scale"] - 0.5) < 0.001 and half["pageWhole"], half)
        t.ok("half size: the page the device's size still", device("iphone-16")["w"] == 393, device("iphone-16"))
        up, down = size("bigger"), size("smaller")
        t.ok("a step bigger, a step smaller", abs(up["scale"] - 0.67) < 0.001 and abs(down["scale"] - 0.5) < 0.001, (up, down))
        size("fit")
        t.ok("fit to its room", device("iphone-16")["fitted"], device("iphone-16"))
        t.ok("no smaller than half, where a phone's page still draws true", abs(size("0.01")["scale"] - 0.5) < 0.001)
        least = size("least")
        t.ok("Smallest: half size", abs(least["scale"] - 0.5) < 0.001 and least["pageWhole"], least)
        t.ok("no bigger than twice", abs(size("9")["scale"] - 2) < 0.001)
        sv.cmd({"do": "devices", "action": "width", "value": 320})
        act("size", "ipad-mini", value="fit")
        time.sleep(1)
        tablet = device("ipad-mini")
        t.ok("an iPad fitted to a narrow pane stops at half size", tablet["fitted"] and abs(tablet["scale"] - 0.5) < 0.001
             and tablet["least"] == 0.5, tablet)
        t.ok("its page still the iPad's size", tablet["w"] == 744, tablet)
        size("fit")
        front = act("front", "iphone-16")
        press(EQUAL, "+", "cmd", "shift")
        t.ok("⌘+ on the device with the keyboard scales it", device("iphone-16")["scale"] > device("ipad-mini")["scale"] or not device("iphone-16")["fitted"], (front, devices()))
        press(ZERO, "0", "cmd")
        t.ok("⌘0 is actual size", abs(device("iphone-16")["scale"] - 1) < 0.001, device("iphone-16"))
        size("fit")

        # Popped out, and back.
        out = act("popout", "iphone-16")
        t.ok("popped out: a window of its own", out["poppedOut"] and out["window"], out)
        t.ok("that stays with the browser's window, in its full screen", out["child"] and out["auxiliary"], out)
        t.ok("out of the pane", out["inPane"] == ["ipad-mini"], out)
        t.ok("its page the device's size", device("iphone-16")["w"] == 393, device("iphone-16"))
        look = act("inspect", "iphone-16")
        t.ok("its inspector in a window kept with the browser's, in its full screen", look["visible"] and look["withBrowser"], look)
        t.ok("the device's page whole", look["pageWhole"], look)
        act("inspect", "iphone-16")
        back = act("putback", "iphone-16")
        t.ok("put back: in the pane again", not back["poppedOut"] and not back["window"]
             and sorted(back["inPane"]) == ["ipad-mini", "iphone-16"], back)
        time.sleep(1)
        t.ok("in the browser's window", device("iphone-16")["inHost"], device("iphone-16"))

        # Following the tab in front.
        tab("long")
        time.sleep(2)
        t.ok("another tab in front: the devices follow it", all(d["url"].endswith("/long") for d in devices()), devices())

        press(P, "p", "cmd", "shift", "opt")
        time.sleep(1.5)
        s = state()
        t.ok("⇧⌥⌘P closes every device and the pane", s["devices"] == [] and not s["paneShown"], s)
        t.ok("nothing left playing", act("closed")["playing"] == 0)
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
