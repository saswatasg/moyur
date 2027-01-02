#!/usr/bin/env python3
"""The welcome's five steps and "Get to know Moyur" (Moyur 1.9), in a hidden
probe, with a Chrome of the test's own to bring things from.

Build first (`./build.sh debug`), then `python3 Tests/welcome_steps.py`.

- hello first; the second step brings what is ticked, and stays to say so;
- the second step isn't there with no other browser on the Mac;
- the button goes on through the rest and starts browsing;
- leaving puts the list on a new tab, with what was brought ticked;
- each Show me does the thing and ticks it; the last one puts the list away;
- an update alone never brings the list up, and its new welcome brings
  nothing over again unless asked.
"""
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402
import imported_autofill as chrome  # noqa: E402

sv.use("welcome-steps")


def press(): sv.cmd({"do": "ui", "welcomepress": True}); time.sleep(1.2)
def up(): return sv.cmd({"do": "icloud"})["welcoming"]
def step(): return sv.cmd({"do": "icloud"})["welcome"]
def guide(): return sv.cmd({"do": "today"})["guide"]


def main():
    t = sv.T()
    try:
        sv.setup()
        chrome.chromium_profile(Path(sv.SUPPORT) / "Import/Google/Chrome", "chrome-key", [
            ("https://example.org/login", "https://example.org/", "me@example.org", "Pw-1")])
        sv.launch()
        sv.sp("newTab"); time.sleep(0.8)
        t.ok("no list for someone who only updated", guide()["on"] is False and guide()["rows"] == 0, guide())
        # An update's new welcome, for someone who was here before it: their
        # things came over long ago, so the button only goes on.
        sv.cmd({"do": "ui", "welcomepage": "0"}); time.sleep(3)
        press(); press()
        t.ok("here before: nothing brought again unless asked", up() and step()["page"] == 2 and not step()["brought"], step())
        for _ in range(3): press()
        sv.sp("newTab"); time.sleep(1)
        t.ok("…and no list put back", not up() and guide()["on"] is False, guide())
        sv.quit(); time.sleep(0.8)

        # A new install.
        subprocess.run(["defaults", "write", sv.SUITE, "welcomed", "-bool", "false"])
        sv.launch()
        sv.cmd({"do": "ui", "welcomepage": "0"}); time.sleep(3)
        t.ok("the welcome is up", up())
        t.ok("…at hello, five steps", step()["page"] == 0 and step()["steps"] == [0, 1, 2, 3, 4], step())
        press()
        t.ok("then what to bring", step()["page"] == 1, step())
        press(); time.sleep(3)
        t.ok("Bring them over brings Chrome's password, and stays to say so", up() and step()["page"] == 1 and "1 password" in step()["brought"], step())
        for n in (2, 3, 4):
            press()
            t.ok(f"on to step {n + 1}", up() and step()["page"] == n, step())
        press(); time.sleep(1)
        t.ok("Open Moyur leaves it", not up())
        sv.sp("newTab"); time.sleep(1)
        g = guide()
        t.ok("the list is on a new tab", g["on"] and g["rows"] == 5, g)
        t.ok("…with what was brought ticked", "bring" in g["done"], g)

        sv.page("a"); sv.sp("newTab"); time.sleep(0.8)
        sv.cmd({"do": "ui", "primershow": "split"}); time.sleep(1)
        s = sv.sp("state")
        t.ok("Show me: the page beside a new one", len(s["splits"]) == 1, s["splits"])
        sv.sp("newTab"); time.sleep(0.8)
        sv.cmd({"do": "ui", "primershow": "fold"}); time.sleep(1)
        sv.sp("newTab"); time.sleep(0.8)
        t.ok("both ticked", {"split", "fold"} <= set(guide()["done"]), guide())
        sv.cmd({"do": "ui", "primershow": "ask"}); time.sleep(1)
        t.ok("the chat opens", sv.cmd({"do": "ai", "action": "chat", "to": "state"})["here"] == "Moyur")
        sv.quit(); time.sleep(0.8); sv.launch()
        sv.sp("newTab"); time.sleep(1)
        t.ok("kept across a relaunch", guide()["on"] and {"bring", "split", "fold"} <= set(guide()["done"]), guide())
        sv.cmd({"do": "ui", "primer": False}); time.sleep(0.5)
        t.ok("hidden, it takes no room", guide()["rows"] == 0)
        sv.quit()

        # A Mac with no other browser: nothing to bring, no step for it.
        shutil.rmtree(Path(sv.SUPPORT) / "Import", ignore_errors=True)
        sv.launch()
        sv.cmd({"do": "ui", "welcomepage": "0"}); time.sleep(1.5)
        t.ok("no other browser: four steps", step()["steps"] == [0, 2, 3, 4], step())
        press()
        t.ok("…from hello to where the tabs go", step()["page"] == 2, step())
    finally:
        sv.finish()
    return t


if __name__ == "__main__":
    t = main()
    t.done()
    sys.exit(1 if t.failed else 0)
