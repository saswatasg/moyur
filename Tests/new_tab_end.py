"""New tab placement through the real browser in a hidden, isolated probe.

Build first (`./build.sh debug`), then `python3 Tests/new_tab_end.py`.
"""
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("new-tab-end")


def order(state=None):
    return [x["id"] for x in (state or sv.sp("state"))["tabs"]]


def loose(state, pins):
    return [tab for tab, group in zip(state["tabs"], state["groupIDs"])
            if not group and tab["id"] not in pins]


def run(t, place, sidebar=True):
    sv.setup(sidebar=sidebar, **{"tabs.groups": True, "splitView": True})
    if place != "next":
        subprocess.run(["defaults", "write", sv.SUITE, "tabs.newPlace", place], check=True)
    sv.launch()
    try:
        a = sv.page("a")
        b = sv.page("b")
        c = sv.page("c")
        sv.sp("select", id=a)
        d = sv.page("d")
        now = order()
        target = {"next": now.index(a) + 1, "top": 0, "end": len(now) - 1}[place]
        t.ok(f"{place}: opened page has the chosen position", now[target] == d, now)

        # One more each time, the window's first empty tab left where it is.
        blank = sv.sp("newTab")["activeID"]
        now = order()
        # ⌘T's tab goes to the end unless Top is chosen: After current is for
        # links, as before the choice had a top. Moyur: with the tabs down the
        # side, New tab is at the top of the column, and After current puts
        # ⌘T's tab just under it (Browser.placeForFront).
        front = "top" if place == "top" or (place == "next" and sidebar) else "end"
        target = {"next": len(now) - 1, "top": 0, "end": len(now) - 1}[place]
        if front == "top": target = 0
        t.ok(f"{place}: a new tab has the chosen position", now[target] == blank, now)
        another = sv.sp("newTab")["activeID"]
        t.ok(f"{place}: a second new tab is another one, in its place", another != blank and len(order()) == len(now) + 1
             and order()[0 if front == "top" else -1] == another, order())
        sv.sp("closeTab", id=another)
        sv.cmd({"do": "go", "id": blank, "url": f"{sv.BASE}/filled"})
        time.sleep(0.7)
        fresh = sv.sp("newTab")["activeID"]
        now = order()
        target = 0 if front == "top" else len(now) - 1
        t.ok(f"{place}: fresh blank has the chosen position", fresh != blank and now[target] == fresh, now)

        if place != "top":
            # From either side of the row.
            for anchor in [a, c]:
                sv.sp("select", id=anchor)
                reused = sv.sp("newTab")["activeID"]
                now = order()
                target = 0 if front == "top" else len(now) - 1
                t.ok(f"{place}: another goes to the {front}", reused != fresh and now[target] == reused, now)
                sv.sp("closeTab", id=reused)
            sv.sp("select", id=a)
            private = sv.sp("private")["activeID"]
            now = order()
            target = 0 if front == "top" else len(now) - 1
            t.ok(f"{place}: fresh private tab goes to the {front}", now[target] == private, now)
            sv.sp("select", id=c)
            reused = sv.sp("private")["activeID"]
            now = order()
            target = 0 if front == "top" else len(now) - 1
            t.ok(f"{place}: another private tab goes to the {front}", reused != private and now[target] == reused, now)
            if place == "next":
                sv.sp("pair", id=b, **{"with": a, "side": "right"})
                for slot in [0, len(order()) - 1]:
                    sv.sp("move", id=fresh, to=slot)
                    sv.sp("select", id=a)
                    reused = sv.sp("newTab")["activeID"]
                    now = order()
                    t.ok(f"next: another goes to the {front}, a split on screen or not",
                         reused != fresh and now[0 if front == "top" else -1] == reused, now)
            sv.sp("select", id=d)
            sv.ev(d, "document.body.innerHTML = `<button id='go' onclick=\"window.open('/popup')\">Open</button>`")
            sv.cmd({"do": "tap", "id": d, "selector": "#go"})
            time.sleep(1)
            state = sv.sp("state")
            popup = next(tab["id"] for tab in state["tabs"] if tab["url"] == f"{sv.BASE}/popup")
            now = order(state)
            # After current: a page opened from a page goes right after it.
            target = now.index(d) + 1 if place == "next" else 0 if front == "top" else len(now) - 1
            t.ok(f"{place}: foreground popup goes " + ("after its page" if place == "next" else f"to the {front}"), now[target] == popup, now)
            return

        sv.cmd({"do": "pin", "id": a})
        sv.cmd({"do": "pin", "id": b, "listed": True})
        sv.sp("select", id=a)
        e = sv.page("after-pins")
        t.ok("top: square and row pins stay before a new page", order()[:3] == [a, b, e], order())
        more = sv.sp("newTab")["activeID"]
        t.ok("top: another new tab comes after the pins", order()[:3] == [a, b, more], order())

        # Explicit ordering is used by batches and extension API openings.
        first = sv.sp("open", url=f"{sv.BASE}/batch-1", atEnd=True)["resultID"]
        second = sv.sp("open", url=f"{sv.BASE}/batch-2", atEnd=True)["resultID"]
        t.ok("top: explicitly ordered openings still append", order()[-2:] == [first, second], order())
        sv.sp("select", id=c)
        background = sv.sp("open", url=f"{sv.BASE}/behind", foreground=False)["resultID"]
        t.ok("top: background link is first without taking focus", order()[2] == background and sv.sp("state")["activeID"] == c)

        state = sv.sp("group", id=c)
        group = state["groups"][0]["id"]
        grouped = sv.sp("open", url=f"{sv.BASE}/grouped", **{"from": c})["resultID"]
        state = sv.sp("state")
        members = [tab["id"] for tab, gid in zip(state["tabs"], state["groupIDs"]) if gid == group]
        t.ok("top: a grouped link is first in its original group", members == [grouped, c], members)

        sv.cmd({"do": "peek", "url": f"{sv.BASE}/kept-peek"})
        sv.cmd({"do": "ui", "peeklink": "keep"})
        state = sv.sp("state")
        kept = next(tab for tab, gid in zip(state["tabs"], state["groupIDs"]) if gid == group)
        t.ok("top: a kept peek is first in its original group", kept["url"] == f"{sv.BASE}/kept-peek")

        sv.sp("pair", id=second, **{"with": first, "side": "right"})
        paired = sv.sp("state")["splits"]
        sv.page("after-pair")
        now = order()
        t.ok("top: opening a page preserves the existing split", sv.sp("state")["splits"] == paired and now.index(second) == now.index(first) + 1)

        private = sv.sp("private")["activeID"]
        state = sv.sp("state")
        t.ok("top: new private blank is first below pins and groups",
             loose(state, [a, b])[0]["id"] == private and loose(state, [a, b])[0]["shy"])
        sv.sp("move", id=private, to=len(order()) - 1)
        sv.sp("select", id=c)
        state = sv.sp("private")
        t.ok("top: another private tab comes first", state["activeID"] != private and loose(state, [a, b])[0]["id"] == state["activeID"])
        state = sv.sp("newTab")
        front = next(tab for tab in state["tabs"] if tab["id"] == state["activeID"])
        t.ok("top: Cmd-T on a private tab stays private", front["shy"] and front["blank"], front)

        # A blank split half must stay in its pair when a private tab is requested.
        sv.cmd({"do": "go", "id": private, "url": f"{sv.BASE}/private"})
        time.sleep(0.7)
        state = sv.sp("start")
        private_pair = state["splits"][-1]
        state = sv.sp("private")
        t.ok("top: new private tab leaves a blank split half in its pair",
             private_pair in state["splits"] and state["activeID"] not in private_pair["tabs"])

        # Trusted native input exercises WebKit's foreground window.open path.
        sv.sp("select", id=d)
        sv.ev(d, "document.body.innerHTML = `<button id='go' onclick=\"window.open('/popup')\">Open</button>`")
        sv.cmd({"do": "tap", "id": d, "selector": "#go"})
        time.sleep(1)
        state = sv.sp("state")
        t.ok("top: foreground popup is first below pins and groups",
             loose(state, [a, b])[0]["url"] == f"{sv.BASE}/popup"
             and loose(state, [a, b])[0]["id"] == state["activeID"], loose(state, [a, b])[0])
    finally:
        sv.finish()


def main():
    t = sv.T()
    try:
        for sidebar in (True, False):
            for place in ("next", "end", "top"):
                run(t, place, sidebar=sidebar)
    finally:
        t.done()
    sys.exit(1 if t.failed else 0)


if __name__ == "__main__":
    main()
