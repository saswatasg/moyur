"""Preview tabs on hover (PinPreview.swift, TabGlance): every tab has the
card in both layouts, the one in front has none, and the card is under a tab
across the top and beside one in the sidebar.

Build first (`./build.sh debug`), then `python3 Tests/tab_previews.py`.
"""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("tab-previews")


def layout(t, side):
    where = "sidebar" if side else "top"
    sv.cmd({"do": "ui", "sidebar": side})
    time.sleep(1)
    look = lambda id, **f: sv.cmd({"do": "pinpreview", "id": id, **f})
    a, b = [sv.sp("open", url=f"data:text/html,<title>{n}</title><body style='background:teal'>{n}")["resultID"] for n in ("One", "Two")]
    sv.sp("select", id=b)
    time.sleep(1)
    r = look(a)
    t.ok(f"{where}: no card while the window isn't in front", r["refusal"] == "window not in front", r["refusal"])
    at = [20, 200, 200, 38] if side else [300, 6, 160, 34]
    r = look(b, front=True, hover=True, at=at)
    t.ok(f"{where}: the tab in front has none", r["refusal"] == "the tab in front", r["refusal"])
    look(a, hover=True, at=at)
    time.sleep(1.4)
    r = look(a)
    t.ok(f"{where}: another tab has one, not only a pin", r["shown"], r)
    x, y, w, h = r["frame"] or [0, 0, 0, 0]
    if side:
        t.ok("sidebar: beside the tab, level with it", abs(x - 230) < 2 and abs(y - 196) < 3, r["frame"])
    else:
        t.ok("top: under the tab, from its left edge", abs(x - 300) < 2 and abs(y - 46) < 2, r["frame"])
    t.ok(f"{where}: the page is not brought forward for it", look(b)["refusal"] == "the tab in front")
    look(a, hover=False)
    time.sleep(0.5)
    t.ok(f"{where}: gone as the pointer leaves", not look(a)["shown"])
    look(a, front=False)


def main():
    t = sv.T()
    try:
        sv.setup()
        sv.launch()
        layout(t, False)
        layout(t, True)
    finally:
        sv.finish()
    t.done()


if __name__ == "__main__":
    main()
