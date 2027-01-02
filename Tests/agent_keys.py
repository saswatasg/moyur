#!/usr/bin/env python3
"""A coding agent's keys, and a button that changes its name, go through the
same yes as a click. In a hidden probe; build first (`./build.sh`).

Tab to a Buy button and then Space or Enter asks first, as clicking it does;
a letter pressed into a password box is refused, as typing into it is; a
return typed as "\\r" counts as Enter; and a button read as "More" that says
"Delete account" by the time it is pressed is asked about by that name.
"""
import os
import sys
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import split_view as sv  # noqa: E402

sv.use("agent-keys")
sys.argv = sys.argv[:1]
PAGE = b"""<!doctype html><title>Shop</title><h1>Shop</h1>
<button id=show onclick="document.title='shown'">Show sizes</button>
<button id=buy onclick="document.title='bought'">Buy now</button>
<label>Password <input id=pw type=password></label>
<form action=/sent><label>Note <input id=note name=note></label><button>Send</button></form>
<button id=swap onclick="document.title='swapped'">More</button>
<p>
<button onclick="show.focus()">To sizes</button> <button onclick="buy.focus()">To the first</button>
<button onclick="pw.focus()">To the box</button> <button onclick="note.focus()">To the line</button>
<button onclick="swap.textContent='Delete account'">Later</button>"""


class Page(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Content-Length", str(len(PAGE)))
        self.end_headers()
        self.wfile.write(PAGE)

    def log_message(self, *a):
        pass


server = ThreadingHTTPServer(("127.0.0.1", 0), Page)
threading.Thread(target=server.serve_forever, daemon=True).start()
BASE = f"http://127.0.0.1:{server.server_port}"
t = sv.T()


def agents(action="state", **f):
    return sv.cmd({"do": "agents", "action": action, **f})


def pending(within=6):
    end = time.time() + within
    while time.time() < end:
        asked = agents("asked").get("pending")
        if asked:
            return asked
        time.sleep(0.15)
    return None


def main():
    import agent_control as ac  # its client only; its own probe isn't run
    sv.use("agent-keys")
    client = None
    try:
        sv.setup(agents=True)
        sv.launch()
        client = ac.Client("claude-code")
        n = client.send("tools/call", {"name": "open_tab", "arguments": {"url": f"{BASE}/"}})
        for _ in range(60):
            if agents().get("state") == "asking":
                break
            time.sleep(0.1)
        agents("allow")
        ac.said("open_tab", {}, client.answer(n))
        shop = lambda: next(x for x in sv.cmd({"do": "tabs"})["tabs"] if x["url"].startswith(BASE))

        def title():
            return shop()["title"]

        def focus(button):
            read, _ = client.tool("read_page", page="p1")
            client.tool("click", element=ac.node(read, "button", button)["element"])

        def asks(tool, **args):
            """The tool called, whether you were asked, and by what name."""
            box = {}
            thread = threading.Thread(target=lambda: box.update(out=client.tool(tool, page="p1", **args) if tool == "press"
                                                                else client.tool(tool, **args)))
            thread.start()
            asked = pending(3)
            if asked:
                agents("ask-no")
            thread.join(30)
            return asked, *box.get("out", ({}, True))

        for key in ("Space", "Enter"):
            focus("To the first")
            asked, out, err = asks("press", key=key)
            t.ok(f"{key} on Buy now waits for your yes", asked and asked.get("label") == "Buy now", asked)
            t.ok(f"…and refused, nothing is bought", err and ac.code(out) == "declined" and title() == "Shop", (out, title()))
        focus("To sizes")
        asked, out, err = asks("press", key="Space")
        t.ok("Space on Show sizes needs none", not asked and not err, (asked, out))
        focus("To the box")
        asked, out, err = asks("press", key="x")
        t.ok("a letter into the password is refused", err and ac.code(out) == "secret_field", out)
        focus("To the line")
        asked, out, err = asks("press", key="x")
        t.ok("and into a note is not", not err, out)
        asked, out, err = asks("press", key="shift+Enter")
        t.ok("⇧Enter in the form's field asks too", asked and asked.get("label") == "Send", asked)
        read, _ = client.tool("read_page", page="p1")
        note = ac.node(read, "textbox", "Note")["element"]
        asked, out, err = asks("type", element=note, text="hi\r", keys=True)
        t.ok("a return typed as \\r asks", asked and asked.get("label") == "Send", asked)
        asked, out, err = asks("type", element=note, text="hi\t ", keys=True)
        t.ok("a tab typed as keys can't go on to the button", err and ac.code(out) == "bad_text", out)
        more = ac.node(read, "button", "More")["element"]
        client.tool("click", element=ac.node(read, "button", "Later")["element"])
        asked, out, err = asks("click", element=more)
        t.ok("a button renamed since is asked about by its name now", asked and asked.get("label") == "Delete account", (asked, out))
        t.ok("…and isn't pressed", title() != "swapped", title())
    finally:
        if client:
            client.close()
        sv.finish()
        server.shutdown()
        t.done()


if __name__ == "__main__":
    main()
