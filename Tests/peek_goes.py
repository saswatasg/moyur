#!/usr/bin/env python3
"""A peek belongs to the tab it was opened from: another tab puts it away.

Build first (`./build.sh`), then `python3 Tests/peek_goes.py`.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("peek-goes")
t = sv.T()


def state(): return sv.cmd({"do": "probe"})
def open_peek():
    sv.cmd({"do": "peek", "url": f"{sv.BASE}/peeked"})
    for _ in range(20):
        if state().get("peekShown"): return True
        time.sleep(0.1)
    return False


try:
    sv.setup(splitView=True); sv.launch()
    a, b = sv.page("a"), sv.page("b")
    t.ok("a peek opens over its tab", open_peek(), state().get("peekShown"))
    sv.sp("select", id=a); time.sleep(0.5)
    t.ok("another tab puts it away", not state().get("peekShown"))
    sv.sp("select", id=b); time.sleep(0.5)
    t.ok("and coming back doesn't bring it back", not state().get("peekShown"))
    sv.sp("pair", id=b, **{"with": a, "side": "right"}); time.sleep(0.6)
    open_peek()
    sv.sp("focus", id=b if sv.sp("state")["activeID"] == a else a); time.sleep(0.5)
    t.ok("so does the other page of a split", not state().get("peekShown"))
    sv.sp("select", id=a); time.sleep(0.3)
    open_peek()
    sv.sp("closeTab", id=sv.sp("state")["activeID"]); time.sleep(0.5)
    t.ok("and closing its tab", not state().get("peekShown"))
finally:
    t.done(); sv.finish()
sys.exit(1 if t.failed else 0)
