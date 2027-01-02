#!/usr/bin/env python3
"""A link's small window comes alone, and only when asked for
(Little.swift, Preferences.settleLittleLinks), in a hidden probe.

Build first (`./build.sh`), then `python3 Tests/little_alone.py`. It uses the
split suite's harness in a world of its own (little-alone): started hidden,
no window shown, everything removed afterwards. Nothing here touches the
pasteboard.

- A launch made by a link (MOYUR_LINK, taken where the Apple Event would
  be): exactly one small window, and every browser window kept away and off
  screen — still so a few seconds on, after SwiftUI has done all it does at
  launch with its window.
- A link while the app is hidden, as ⌘H leaves it (a probe always starts
  hidden): its small window, and the browser's window kept away rather than
  shown again with it.
- Off, written down, for a new install (no line from an earlier launch) and
  for one from before (sv.setup writes "welcomed"): a link is a tab.
"""
import os
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("little-alone")
t = sv.T()


def windows(**f): return sv.cmd({"do": "windows", **f})
def setting(key):
    out = subprocess.run(["defaults", "read", sv.SUITE, key], capture_output=True, text=True)
    return out.stdout.strip() if out.returncode == 0 else None


def launch_with(link):
    """sv.launch, handed a link to launch with."""
    if os.path.exists(sv.SOCK): os.remove(sv.SOCK)
    before = sv.running()
    subprocess.run(["open", "-n", "-g", "-j", "--env", f"MOYUR_PROBE={sv.W}", "--env", f"MOYUR_LINK={link}", sv.APP])
    for _ in range(150):
        if os.path.exists(sv.SOCK): break
        time.sleep(0.1)
    time.sleep(2)
    sv.started.update((sv.running() - before) & sv.holding())


def alone(st, link):
    return st["littles"] == [link] and st["keptAway"] and st["windows"] \
        and all(w["away"] and not w["shown"] for w in st["windows"] if w["open"])


try:
    # A launch made by a link, with two windows saved from last time.
    sv.setup(**{"links.little": True}); sv.launch()
    windows(action="new"); time.sleep(1)
    sv.quit()
    launch_with(f"{sv.BASE}/cold")
    st = windows()
    t.ok("cold launch: one small window, the browser's kept away", alone(st, f"{sv.BASE}/cold"), st)
    time.sleep(4)
    st = windows()
    t.ok("and still so a few seconds on", alone(st, f"{sv.BASE}/cold"), st)
    sv.quit()

    # A plain launch, then a link while the app is hidden.
    sv.setup(**{"links.little": True}); sv.launch()
    st = windows()
    t.ok("a plain launch keeps nothing away", not st["keptAway"], st)
    windows(action="link", url=f"{sv.BASE}/hidden"); time.sleep(1)
    st = windows()
    t.ok("hidden: one small window, the browser's kept away", alone(st, f"{sv.BASE}/hidden"), st)
    sv.cmd({"do": "little", "what": "keep"}); time.sleep(1)
    st = windows()
    t.ok("Open in Moyur brings them back with the page",
         not st["keptAway"] and not any(w["away"] for w in st["windows"])
         and any(f"{sv.BASE}/hidden" in w["tabs"] for w in st["windows"]), st)
    sv.quit()

    # The default: off, for an install from before and for a new one.
    sv.setup(); sv.launch(); sv.quit()
    t.ok("an install from before: written down off", setting("links.little") == "0", setting("links.little"))
    sv.setup()
    subprocess.run(["defaults", "delete", sv.SUITE, "welcomed"], capture_output=True)
    sv.launch()
    windows(action="link", url=f"{sv.BASE}/new"); time.sleep(1)
    st = windows()
    t.ok("a new install: the link opens as a tab", not st["littles"] and any(f"{sv.BASE}/new" in w["tabs"] for w in st["windows"]), st)
    sv.quit()
    t.ok("written down off", setting("links.little") == "0", setting("links.little"))
    subprocess.run(["defaults", "write", sv.SUITE, "welcomed", "-bool", "true"])
    sv.launch(); sv.quit()
    t.ok("and still off at the next launch", setting("links.little") == "0", setting("links.little"))
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
